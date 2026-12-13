#!/usr/bin/env python3
"""Extract an AntiGem class/method inventory from an R8 mapping zip.

Usage:
    python3 parse_mapping.py /path/to/*-mapping.zip [out_dir]

The zip is only read through `unzip -p`; it is never extracted or modified.
Outputs (in out_dir, default: this directory):
    antigem_inventory.json  {class: {src, methods, fields}}
    antigem_pkgs.json       package-level class/method counts
"""
import json
import os
import re
import subprocess
import sys

SRC = sys.argv[1] if len(sys.argv) > 1 else ""
OUT_DIR = sys.argv[2] if len(sys.argv) > 2 else os.path.dirname(os.path.abspath(__file__))

if not SRC:
    sys.exit(__doc__)

class_re = re.compile(r"^(\S+) -> (\S+):\s*$")
member_re = re.compile(r"^(.*?) -> (\S+)\s*$")
source_re = re.compile(r'"id":"sourceFile","fileName":"([^"]+)"')
line_method_re = re.compile(r"^\d+:\d+:(.*?):\d+(?::\d+)?$")


def method_token(sig):
    before = sig.split("(", 1)[0].strip()
    if not before:
        return None
    token = before.split()[-1]
    bare = "<init>" if token.startswith("<init>") else token.split(".")[-1]
    return token, bare


proc = subprocess.Popen(
    ["unzip", "-p", SRC, "mapping.txt"],
    stdout=subprocess.PIPE,
    text=True,
    errors="replace",
    bufsize=1024 * 1024,
)

classes = {}
cur = None

for raw in proc.stdout:
    line = raw.rstrip("\n")
    if not line.strip():
        continue
    # R8 metadata lines ("# {...}") may appear at any indentation and must not
    # end the current class block.
    if line.lstrip().startswith("#"):
        sm = source_re.search(line)
        if sm and cur is not None and cur["source"] is None:
            cur["source"] = sm.group(1)
        continue
    if not line[0].isspace():
        m = class_re.match(line)
        if m:
            orig, obf = m.group(1), m.group(2)
            if orig.startswith("ai.antigem."):
                cur = {
                    "obf": obf,
                    "source": None,
                    "methods": set(),
                    "fields": set(),
                }
                classes[orig] = cur
            else:
                cur = None
        else:
            cur = None
        continue
    if cur is None:
        continue
    mm = member_re.match(line.lstrip())
    if not mm:
        continue
    sig = mm.group(1).strip()
    lm = line_method_re.match(sig)
    if lm:
        sig = lm.group(1).strip()
    if "(" in sig:
        cur["methods"].add(sig)
    else:
        cur["fields"].add(sig)

proc.wait()

inventory = {}
pkg_stats = {}

for cls, info in classes.items():
    methods = set()
    for sig in info["methods"]:
        parsed = method_token(sig)
        if not parsed:
            continue
        token, bare = parsed
        # Keep only members declared by this class or its nested classes;
        # everything else is an inlined third-party target.
        if "." in token and not (token == cls or token.startswith(cls + "$")):
            continue
        methods.add(bare)

    fields = set()
    for f in info["fields"]:
        fields.add(f.split()[-1].split(".")[-1] if f.split() else f)

    pkg = cls.rsplit(".", 1)[0]
    inventory[cls] = {
        "src": info["source"],
        "methods": sorted(methods),
        "fields": sorted(fields),
    }
    st = pkg_stats.setdefault(pkg, {"classes": 0, "methods": 0, "fields": 0})
    st["classes"] += 1
    st["methods"] += len(methods)
    st["fields"] += len(fields)

os.makedirs(OUT_DIR, exist_ok=True)
with open(os.path.join(OUT_DIR, "antigem_inventory.json"), "w") as f:
    json.dump(inventory, f, separators=(",", ":"))

level4 = {}
for pkg, st in pkg_stats.items():
    key = ".".join(pkg.split(".")[:4])
    agg = level4.setdefault(key, {"classes": 0, "methods": 0})
    agg["classes"] += st["classes"]
    agg["methods"] += st["methods"]

with open(os.path.join(OUT_DIR, "antigem_pkgs.json"), "w") as f:
    json.dump(
        {
            "packages": dict(
                sorted(pkg_stats.items(), key=lambda kv: -kv[1]["classes"])
            ),
            "level4": dict(
                sorted(level4.items(), key=lambda kv: -kv[1]["classes"])
            ),
        },
        f,
        separators=(",", ":"),
    )

print(
    f"classes: {len(inventory)}  own methods: "
    f"{sum(len(v['methods']) for v in inventory.values())}  fields: "
    f"{sum(len(v['fields']) for v in inventory.values())}",
    file=sys.stderr,
)
print(f"written to {OUT_DIR}", file=sys.stderr)
