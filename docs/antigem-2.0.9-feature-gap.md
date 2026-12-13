# AntiGem v2.0.9-beta.3 vs CodePulse Studio — Feature & Engine Gap Report

**Date:** 2026-12-13
**CodePulse baseline:** v2.8.0 (git tools + tmux PTY included)
**AntiGem source of evidence:** `AntiGem-v2.0.9-beta.3-chroot-mapping.zip`
**Deep-dive:** [`antigem-2.0.9-architecture-map.md`](antigem-2.0.9-architecture-map.md) —
feature-by-feature map of how AntiGem is wired.

## 0. What the zip actually contains (important limit)

The zip contains exactly **one file**: `mapping.txt` (351,030,247 bytes
uncompressed) — an **R8/ProGuard de-obfuscation mapping** for AntiGem
v2.0.9-beta.3 (`compiler_version: 9.5.29`, `min_api: 24`,
`pg_map_id: e335ef95c0683326054e2046c9b64bc9b032c2f7680bda70b9e66152adeae84f`).

It maps original Kotlin/Java names → obfuscated names. It contains **no
source code, no binary, and no engine implementation**. Therefore:

- ✅ This report can inventory **what exists** in AntiGem 2.0.9: **7,530
  `ai.antigem.*` classes** including nested/lambda classes (1,591 top-level,
  1,333 with a `.kt` source file), **22,927 own methods** and **36,239
  fields**, across 82 packages.
- ❌ The chroot engine (or any feature) **cannot be ported from mapping.txt
  alone**. Porting requires the AntiGem 2.0.9 source tree, or its APK/AAB/dex
  (which this mapping could then help de-obfuscate).

## 1. Summary table

| Area | AntiGem 2.0.9 (mapping evidence) | CodePulse today | Gap | Priority |
|---|---|---|---|---|
| Linux engine | **Chroot engine**: `data.local.chroot.*` (23 classes — Manager, Installer, Mount, Bind, Probe, Scripts, Setup, UbuntuRelease, Ns/Dns modes) + `LocalEnvironmentManager`, `RootfsMirror`, `TermuxRelocation` | Termux-prefix engine (`LocalEnvironmentEngine.kt`, `LinuxEnvService`) — runs commands in the app prefix, **no chroot** | 🔴 Major: different engine architecture | **P0** (needs source) |
| Terminal | `LocalTerminalBridge/Manager`, `LocalPtySession`, tmux (`TmuxControlParser`, `TmuxWindowInfo`), `TerminalActivity`, extra-keys | `terminal_screen.dart` + one-shot native command runner; **✅ tmux-backed persistent PTY tab** (`TmuxService`: new-session/capture-pane/send-keys/quick keys/install, per-project namespacing) | 🟡 Remaining: multi-window/session manager UI, direct PTY streaming, terminal extra-key bar | P1 |
| Agent backends | `AgentChatBackend` abstraction + Agy/Claude/Codex/OpenCode/Dsh backends, cloud preview, MCP/plugins/security managers (`data.agent.*`, 221 classes) | API-provider runtime + CLI agents (Claude/Codex/OpenCode via Go bridge) — no Agy backend, no unified backend interface | 🟠 Partial | P1 |
| Teams / Jarvis / Voice | `data.teams.*` (multi-agent teams, routines, mail scheduler), `data.jarvis.*` (voice assistant, tasks, MCP), `data.voice.*` (voice calls) | None (single-agent chat only) | 🔴 Missing | P2 |
| IDE daemon + Git API | `data.daemon.*`: `IdeDaemonManager`, `IdeApiClient`, rich Git models (`GitCommitLog`, `GitBranchInfo`, `GitConfig`, `GitDiffResponse`…) | Flutter IDE + `GitService` agent tools (`git_status/diff/init/commit/log/branch/config_get/config_set`); Go bridge has `pkg/git` | 🟠 Daemon IDE protocol parity (client tools now cover log/branch/config) | P1 |
| Browser | Browser MCP over CDP (`ui.browser.mcp.*`, `BrowserCdp`, `CdpSession/Tabs`), extensions + plugin repos, resource blocker, Eruda helper | Basic WebView browser screen; Eruda asset for preview console | 🔴 No CDP agent control / extensions | P2 |
| Mini-apps runtime | `data.miniapps.*` (25 classes): signing, key backup, scheduler, alarms, boot receiver, cookies/IDB/KV, MCP access, notifications | `mini_app_manager.dart` (basic) | 🟠 Runtime depth | P2 |
| Network capture | `data.netcap.*`: VPN capture service, MITM cert tasks, rules/scripts/paused flows, root capture | Passive API/state inspector (`NetworkInspectorService`) | 🔴 No VPN capture | P3 |
| Private space | `data.privatespace.*`: encrypted space, TOTP, hardware keys, clipboard-clear worker, backups | Biometric app lock + encrypted credential vault only | 🟠 Different scope | P2/P3 |
| Remote / Hub | `data.remote.*`: Agy hub WebSocket/proto transport, ADB tunnel, remote server manager, custom slash commands | Go bridge `pkg/hub` + bridge client (partial overlap) | 🟠 Protocol parity unknown | P2 |
| Local LLM | `data.localllm.*`: on-device engine, runtime, model download | Go bridge `pkg/localllm` exists; Flutter side is a status client for the bundled bridge | 🟡 Likely partial overlap — needs API comparison | P2 |
| Skills | Repo/installed skills client (`RepoSkillDto`, install responses) | Local SKILL.md loading only, no repo install | 🟡 Missing repo flow | P2 |
| Checkpoints | `data.checkpoint.*` project checkpoint models | Memory checkpoints screen + Go `pkg/checkpoint` | 🟢 Substantial overlap | P3 |

## 2. Engine detail — the biggest gap

AntiGem 2.0.9 replaced/extended the Termux-prefix approach with a real
**chroot engine** (`ai.antigem.data.local.chroot`):

`ChrootManager`, `ChrootInstaller`, `ChrootInstallRequest/State/Step`,
`ChrootConfig`, `ChrootMount`, `ChrootBind`, `ChrootProbe`, `ChrootScripts`,
`ChrootSetup`, `ChrootProcess`, `ChrootSource`, `ChrootStatus`, `ChrootTask`,
`ChrootUsage`, `ChrootFound`, `ChrootPackageBundle`, `UbuntuRelease`, plus
policy enums `ChrootDnsMode`, `ChrootNsMode`, `ChrootExitBehavior`.
Supporting classes: `LocalEnvironmentManager`, `RootfsMirror`,
`TermuxRelocation`, `BootstrapSource`, `LocalInstallerState`.

CodePulse's engine (`LocalEnvironmentEngine.kt`) instead:
installs a Termux bootstrap into the app prefix and runs `bash -c` there
(`executeCommand`). There is no chroot, no mount/bind management, no Ubuntu
rootfs probing, and no namespace/DNS mode handling.

**To adopt this engine, upload one of:**
1. AntiGem 2.0.9 Android source (`data/local/chroot/*` at minimum), or
2. The release APK/AAB (this mapping.txt can then de-obfuscate its dex).

## 3. Already overlapping (no action / verify only)

CodePulse's Go bridge (`go_bridge/pkg/`) already mirrors several AntiGem
daemon packages by name: `claude`, `codex`, `opencode`, `hub`, `localllm`,
`checkpoint`, `git`, `memory`, `ws`, `transcript`, `scanner`, `security`,
`relocate`, `androiddns`, `androidcerts`. Parity of APIs/behavior cannot be
confirmed from names alone — compare when source is available.

## 4. Recommended order

1. **P0 — Get the engine source/binary.** Without it, chroot adoption is
   impossible from mapping.txt alone.
2. **P1 — Expand CodePulse's own GitService** toward the daemon Git API
   surface (commit log, branch info, config, file-status models). This is
   implementable now, in CodePulse's own architecture, no AntiGem source needed.
   ✅ Done 2026-12-13: `git_log`, `git_branch`, `git_config_get`, `git_config_set`
   (identity-whitelisted) added with Plan/Supervised gating and tests.
3. **P1 — Terminal PTY/tmux** session model on the native side.
   ✅ Done 2026-12-13 (tmux-backed): `TmuxService` + "Tmux PTY" terminal tab with
   capture/send/keys/install and owned-session isolation. Next: multi-window UI.
4. **P2 — Browser CDP MCP**, mini-app signing/scheduler, skills repo install,
   teams/voice — large features; spec from AntiGem source when available.

## 5. Appendix — AntiGem 2.0.9 package inventory (from mapping.txt)

Unique `ai.antigem.*` classes: **1,591**. Largest packages:

| Package | Classes |
|---|---|
| `data.agent` | 221 |
| `ui.components` | 201 |
| `data.remote` | 180 |
| `ui.settings` | 91 |
| `data.teams` | 54 |
| `ui.netcap` | 48 |
| `ui.browser` | 45 |
| `data.local` | 43 |
| `ui.chat` | 35 |
| `domain.model` | 34 |
| `data.files` | 32 |
| `data.netcap` | 28 |
| `ui.ide` | 25 |
| `data.miniapps` | 25 |
| `data.daemon` | 24 |
| `data.local.chroot` | 23 |
| `ui.miniapps` | 23 |
| `ui.agents` | 21 |
| `data.privatespace` | 20 |
| `data.jarvis` | 19 |
| `ui.dsh` | 20 |
| `ui.codex` / `ui.opencode` / `ui.claude` | 13–14 |
| `data.voice` | 14 |
| `data.localllm` | 11 |
| `data.checkpoint` | 11 |

*Method: streamed `mapping.txt`, extracted unique top-level class names
matching `^ai.antigem.…`. Class-name presence proves a type exists in the
2.0.9 build; it does not by itself prove behavior, completeness, or that the
feature is user-facing.*
