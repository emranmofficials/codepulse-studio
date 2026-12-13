#!/usr/bin/env python3
"""Render a readable per-area class/method dump from antigem_inventory.json.

Usage:
    python3 build_evidence.py [inventory.json] [out.txt]

Default input: ./antigem_inventory.json
Default output: ./inventory-evidence.txt
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "antigem_inventory.json")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "inventory-evidence.txt")

inv = json.load(open(SRC))

areas = [
    ("Local env & chroot", "ai.antigem.data.local", 14, 40),
    ("Daemon / IDE API", "ai.antigem.data.daemon", 10, 40),
    ("Agent · agy", "ai.antigem.data.agent.agy", 8, 30),
    ("Agent · claude", "ai.antigem.data.agent.claude", 14, 40),
    ("Agent · codex", "ai.antigem.data.agent.codex", 8, 30),
    ("Agent · opencode", "ai.antigem.data.agent.opencode", 8, 30),
    ("Agent · dsh", "ai.antigem.data.agent.dsh", 8, 30),
    ("Teams", "ai.antigem.data.teams", 14, 35),
    ("Jarvis", "ai.antigem.data.jarvis", 12, 30),
    ("Voice", "ai.antigem.data.voice", 10, 30),
    ("Net capture", "ai.antigem.data.netcap", 10, 30),
    ("Mini apps", "ai.antigem.data.miniapps", 10, 30),
    ("Private space", "ai.antigem.data.privatespace", 10, 30),
    ("Local LLM", "ai.antigem.data.localllm", 8, 25),
    ("Checkpoints", "ai.antigem.data.checkpoint", 8, 30),
    ("Files", "ai.antigem.data.files", 8, 30),
    ("Skills", "ai.antigem.data.skills", 8, 25),
    ("Remote / Hub", "ai.antigem.data.remote", 12, 30),
    ("ADB", "ai.antigem.data.adb", 8, 25),
    ("Automation", "ai.antigem.data.automation", 6, 25),
    ("REA", "ai.antigem.data.rea", 6, 25),
    ("Memory", "ai.antigem.data.memory", 6, 25),
    ("VScreen / X11", "ai.antigem.data.vscreen", 6, 22),
    ("EGM", "ai.antigem.data.egm", 6, 25),
    ("GitHub", "ai.antigem.data.github", 6, 25),
    ("Browser UI", "ai.antigem.ui.browser", 10, 30),
    ("Chat UI", "ai.antigem.ui.chat", 8, 30),
    ("IDE UI", "ai.antigem.ui.ide", 10, 30),
    ("Settings UI", "ai.antigem.ui.settings", 8, 20),
    ("Home / Drawer", "ai.antigem.ui.homescreen", 6, 20),
    ("Run", "ai.antigem.data.run", 6, 20),
]

out = []
for title, prefix, limit, maxm in areas:
    rows = []
    for cls, info in inv.items():
        if not cls.startswith(prefix) or "$" in cls:
            continue
        methods = [m for m in info["methods"] if m != "<clinit>"]
        if not methods:
            continue
        rows.append((len(methods), cls, info["src"], methods, info["fields"]))
    rows.sort(key=lambda r: -r[0])
    out.append(
        f"\n===== {title} :: {prefix} "
        f"({len(rows)} non-nested classes with methods) ====="
    )
    for count, cls, src, methods, fields in rows[:limit]:
        out.append(f"## {cls.split('.')[-1]}  [{count}m]  src={src}")
        out.append("   M: " + ", ".join(methods[:maxm]))
        if fields:
            out.append("   F: " + ", ".join(fields[:10]))
    out.append("")

open(OUT, "w").write("\n".join(out))
print(f"written {OUT} ({len(out)} lines)")
