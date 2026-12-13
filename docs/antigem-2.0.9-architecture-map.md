# AntiGem 2.0.9 — Architecture Map from `mapping.txt`

**Source:** `AntiGem-v2.0.9-beta.3-chroot-mapping.zip` (uploaded, opened read-only).
The zip contains **only `mapping.txt`** (351 MB), an R8/ProGuard de-obfuscation map.
No APK, DEX, Kotlin source, resources or assets are inside.

This document records what that map reveals: **which features exist, where they live,
what data they exchange, and how the pieces connect**. Behaviour is inferred from class,
method and field names plus model shapes — not from decompiled code.

- Parsed classes under `ai.antigem.*`: **7,530**
- Original method entries (excluding line-number noise): **1,012,567**
- Own methods after removing inlined third-party targets: **22,927**
- Own fields: **36,239**
- Packages (level 4): **82**

Machine-readable inventory and the raw per-area dumps are appended under
[`docs/antigem/`](antigem/) (`inventory-evidence.txt`, `chroot.txt`, `agent.txt`,
`parse_mapping.py`).

---

## 1. What can and cannot be learned from an R8 map

| Learnable | Not learnable |
|---|---|
| Every class, its package and nesting (`$`) | Method bodies, algorithms, control flow |
| Original file name (`# sourceFile`) | Constants, literals, prompts, SQL strings |
| Method names + full JVM signatures | Resources, layouts, strings, themes |
| Field names + declared types | `AndroidManifest.xml`, permissions, services |
| Request/response/state model shapes | Gradle dependencies and exact library versions |
| Which layers call which (via client/manager names) | Whether a code path is live, dead or feature-flagged |
| Protocol frames, JSON keys, config keys | Runtime ordering and error handling details |

The map is nevertheless extremely informative: AntiGem uses descriptive Kotlin names,
so `ChrootManager.runCtlStreaming`, `BridgeFrame.seq`, `MiniAppPermissions.checkLoopback`
or `ProjectCheckpoints.beforeTurn` already state the design.

---

## 2. The big picture

AntiGem is a **Compose UI over a Kotlin "manager" layer that talks to a local Go bridge
running inside a Linux environment**, plus optional cloud (Google Antigravity Hub) and
remote-PC links.

```
┌──────────────────────────────────────────────────────────────────────┐
│ Compose UI (ui.*)                                                    │
│  chat · ide · browser · settings · teams · jarvis · miniapps · ...   │
└───────────────┬──────────────────────────────────────────────────────┘
                │ StateFlow / ViewModel
┌───────────────▼──────────────────────────────────────────────────────┐
│ Managers & backends (data.*)                                         │
│  ChatViewModel → Claude/Codex/OpenCode/Agy/Dsh ChatBackend            │
│  ChrootManager · LocalEnvironmentManager · LocalTerminalManager       │
│  NetcapManager · MiniApps · PrivateSpace · ProjectCheckpoints · ...   │
└───────┬───────────────────────────────┬──────────────────────────────┘
        │ OkHttp / WebSocket            │ MethodChannel / assets
┌───────▼─────────────────────┐  ┌──────▼──────────────────────────────┐
│ Go "bridge" binary          │  │ Android native layer                │
│ inside Termux/chroot        │  │ VPN, Accessibility, Shizuku, ADB,   │
│ agents, files, git, tmux,   │  │ WebView, foreground services, SAF   │
│ memory, checkpoints, MCP    │  │ VScreen hidden-API display          │
└───────┬─────────────────────┘  └─────────────────────────────────────┘
        │ localhost HTTP/WS
┌───────▼─────────────────────┐  ┌─────────────────────────────────────┐
│ AndroidLocalBridgeServer    │  │ Cloud: Antigravity Hub              │
│ MCP JSON-RPC + terminal REST│  │ projects, cascades, plugins, voice  │
└─────────────────────────────┘  └─────────────────────────────────────┘
```

**Startup / runtime sequence (inferred):**

1. `AntiGemApplication` boots Compose and initialises managers.
2. `LocalEnvironmentManager` ensures the Termux bootstrap/glibc packages and
   Claude/OpenCode wrapper scripts exist.
3. `LocalServerManager` unpacks the bundled bridge binary, picks **Termux vs chroot**
   mode, starts it, health-checks and auto-restarts it.
4. `ChrootManager` probes installed chroots, activates the selected one
   (`probe → activate → mount/bind → DNS → runCtl`).
5. Agent backends connect to the bridge over loopback HTTP/WS.
6. `IdeDaemonManager` + `IdeApiClient` expose the IDE file/tree/save surface and
   `GitApiClient` the stage/log surface.
7. Optional: `RemoteServerManager` SSH/tunnel to a PC, `HubWebSocket` to the cloud,
   `AndroidLocalBridgeServer` for MCP/terminal access from outside.

---

## 3. Local Linux engine (the "engine")

Key classes in `ai.antigem.data.local` (+ `chroot`):

| Class | Role (from names/signatures) |
|---|---|
| `LocalEnvironmentManager` | Termux bootstrap install, glibc, wrapper scripts (`ensureClaudeWrapper`, `ensureOpenCodeWrapper`), `executeCommand`, dirs (`getPrefixDir`, `getHomeDir`, `getProjectsDir`), package repair, directory size |
| `LocalServerManager` | Extract/start/stop the Go bridge; Termux **or** chroot server mode; restart, health, save binary to Downloads |
| `ChrootManager` | Installed-chroot registry (`installs` StateFlow), `activate`, `probe`, `execAsRoot`, `runCtl`/`runCtlStreaming`, `mountsEverywhere`, `refreshDns`, `refreshStatus/Usage`, `exportCleanImage`, `stop`, `unmount`, `killProcess`, `backup` |
| `ChrootInstaller` | Download/decompress/extract rootfs, SHA-256 verification, bundles, extra packages, user/password, progress state |
| `ChrootConfig` / models | `binds`, `dnsMode` (AUTO/CUSTOM), `nsMode`, `mountSdcard`, `mountStorage`, `sdcardReadOnly`, `shmMb`; `ChrootBind`, `ChrootInstall`, `ChrootFound`, `ChrootExitBehavior` (KEEP_RUNNING/STOP_ALL) |
| `TermuxRelocation` | Patches hardcoded `/data/data/com.termux` paths, `dpkg` wrapper, package hooks, re-links |
| `RootfsMirror` | Mirrors rootfs files/assets into the environment |
| `LocalTerminalManager` | PTY session registry, tmux sync, create/close/rename/select, save active tmux index |
| `LocalPtySession` | Writes bytes to terminal emulator, resize, cursor style, ANSI stripping, early-output buffer, title/copy/paste callbacks |
| `LocalTerminalBridge` | Session REST: create/close/list, send command, control key, read transcript, last execution |
| `TerminalExtraKeys` | Default extra-key bar (Ctrl/Alt/Fn/navigation), key codes and aliases |

`ChrootManager` constants (`PLAIN_PATH`, `USER_NAME`, `INSTALL_NAME`, `DNS`,
`CHROOT_SYSTEM_DIRS`, `CHROOT_NO_BIND_TOPS`) show it validates paths/users/install
names and decides which host directories are **not** bind-mounted.

**Read:** the engine is not magic. It is Termux bootstrap + optional chroot, a bridge
binary, a control CLI (`runCtl`) and state persisted in prefs + manifests.

---

## 4. Agent engines

Five backends share one UI contract (`ChatViewModel`, `ChatFeedCache`, transcripts):

| Backend | Bridge client | Distinctive surface |
|---|---|---|
| **Claude** (`Agent · claude`, 432 classes) | `ClaudeBridgeClient` | Streaming frames (`BridgeFrame{type,event,state,data,seq,exit_code}`), sessions with replay buffers, MCP servers, providers, plugins, rewind, sandbox, auto-memory |
| **Codex** (127 classes) | `CodexBridgeClient` | JSON-RPC (`rpc`, `rpcSized`), threads/turns, approvals (`CodexPending`), providers, title generation |
| **OpenCode** (109 classes) | `OpenCodeBridgeClient` | HTTP+SSE, agents, models, OAuth credentials, custom providers, MCP, slash commands |
| **Agy** (110 classes, Google Antigravity) | `AgyHubClient` | Cloud projects, cascade trajectories/steps, plugins, media artifacts, auth, voice calls |
| **Dsh** (176 classes) | `DshBridgeClient` | Sessions, plugin install/uninstall, approvals, event stream |

Shared patterns visible in the map:

- **Transcripts** (`ClaudeTranscript`, `CodexTranscript`, `OpenCodeTranscript`,
  `DshTranscript`) parse CLI output, tool calls, diffs and token usage into chat feed
  items. Each has fingerprinting/caching and "live vs stored" application.
- **Approvals**: `approveAndExecuteTerminalTool`, `approve/deny`, `permissionOf`,
  `replyPermission` — tool execution is mediated by the UI.
- **Checkpoints**: every backend exposes `checkpointKey`/`createdSnapshot`, and
  `ProjectCheckpoints.beforeTurn` snapshots the workspace before a turn.
- **Attachments**: `IMAGE_TYPES`, `attachmentInput`, `cloudFileMedia`, upload copies.
- **Older history**: `hasOlderHistory`, `loadOlder`, `applyHistory` pagination.

**Agent runtime flow:** user message → `ChatViewModel` picks `backendOf(agent)` →
`executeStream` → bridge → CLI in Termux/chroot → streamed frames → transcript parser
→ feed items → tool approval (if needed) → checkpoint/memory/usage updates.

---

## 5. Feature areas, where they live, how they work

### 5.1 Chat & IDE
`ui.chat` (234 classes), `ui.ide` (123), `data.daemon` (71), `domain.model` (80).

- `ChatScreen` / `ChatViewModel` / `ChatFeedCache` / `StepGroups` / `PromptNavigator`.
- `CodeEditorView` (syntax highlighting via `UniversalCodeLanguage`), `IdeFileTreeState`
  (lazy tree, etags, refresh), `HtmlPreviewClient`, `BinaryWarningTab`.
- `IdeDaemonManager`: open tabs, active project, diff tabs, disk-stamp conflict
  detection (`diskConflict`, `diskContentOnConflict`), save tracking.
- `IdeApiClient` REST: `listTreeLevel`, `readFile`, `readFileLimited`,
  `saveFileDetailed`, `getMcpConfig`, `saveMcpConfig`.
- `GitApiClient`: `stage`, `getLog`.

### 5.2 Web browser + browser MCP
`ui.browser` (260 classes), 85-tool `BrowserMcp`.

- `BrowserSessionManager`: multi-tab WebView, console logs, network errors,
  screenshots, JS eval, taps/keys, zoom, file chooser, LAN certs.
- `BrowserTabSession`: per-tab agent lock, AI-busy state, loading watchdog,
  progress, desktop mode, pending dialogs.
- `BrowserMcp`: ref-based page control — `find`, `computer` actions, `formInput`,
  `getByRef`, frames, dialog guard, `captureRaw`, `fit`.
- `CdpBrowserMux`: exposes the WebView tabs as **Chrome DevTools Protocol** targets
  so external MCP/REA tools can attach.
- `BrowserExtensionManager`: installs WebView extensions, runs an extension host,
  exposes their MCP tools; `WebViewExtensionDeveloper` scaffolds/installs plugins;
  `PluginRepositories` / `PluginBridge` handle plugin repos and zip packages.

### 5.3 Network capture / API client
`data.netcap` (127), `ui.netcap` (304).

- Two capture engines: `NetcapVpnService` (VpnService, per-app, DNS servers, stats,
  `waitForVpnNetwork`) and `NetcapRootCapture` (root iptables/nfqueue preview/start/stop,
  watchdog).
- `NetcapManager`: downloads/ensures engine binary, port/control socket, proxy MCP,
  `dataDir`, `lastLogLines`.
- `NetcapCert`: CA generation/install for system, user and browsers (system store via
  root), `isTrusted`, `installedThisBoot`, module scripts.
- `NetStore` rows/filter/sort/pause/frozen state; `NetRule` rules by phase/priority.
- `ApiClient`/`ApiDraft`/`ApiRow`: a full Postman-like request model — method, URL,
  auth (bearer/basic/oauth2/token), body modes (raw/json/file), GraphQL, scripts,
  TLS verify, timeout, docs, tests.

### 5.4 Mini apps
`data.miniapps` (65), `ui.miniapps` (131).

- `MiniApps`: scan local + dev folders, parse `manifest`, permissions, icons, shared data.
- `MiniAppInstaller`/`MiniAppSigning`: zip package, PBKDF2 key wrapping, SHA-256,
  fingerprint, versionCode, verify/install/uninstall.
- `MiniAppRuntime`: WebView pages, event queue, KV store, IndexedDB bridge.
- `MiniAppPermissions`: file/network grants, loopback/blocked-port policy, symlink and
  protected-path checks, `sharedRoot`, startup paths.
- `MiniAppScheduler`: AlarmManager tasks/reminders (time-of-day/day rules, exact alarms,
  WorkManager for tasks).
- `MiniAppNet`: scoped HTTP client with cookies/UA and SSRF guard.
- `MiniAppNotify`, `MiniAppMcpAccess` (which MCP tools a mini app may call),
  `MiniAppIdb` (page-side IndexedDB transaction protocol).

### 5.5 Private space
`data.privatespace` (47), `ui.privatespace` (65).

- `PrivateSpace`: encrypted vault items, biometric + PIN unlock, auto-lock timers,
  quick-unlock notices, recovery key, clipboard auto-clear, device binding.
- `SpaceCrypto`: Argon2id parameters (iterations/memory/parallelism/salt), HKDF,
  AES seal/open, recovery-key normalisation.
- `SpaceModel`: items/fields (TEXT, SECRET, MULTILINE, SECRET_MULTILINE, TOTP, URL),
  history, trash, favourites, merge/import.
- `PasswordTools`: generator + strength scoring (master password, PIN).

### 5.6 Local LLM
`data.localllm` (46).

- `LocalLlmBridgeClient`: install/remove llama.cpp runtime, download models from
  Hugging Face (token support), custom model registration, status.
- `LocalLlmEngine`: slot-based engines (model + context + backend), generate with
  images/thinking/max tokens, idle unload.

### 5.7 Checkpoints
`data.checkpoint` (50), `ui.checkpoint` (18).

- `ProjectCheckpoints`: `beforeTurn` snapshot per project/chat, history/preview/diff,
  restore, delete, project state (`isGit`, `mode`, `shouldAsk`), settings
  (retention days, max file/project MB, max per chat).
- `CheckpointPreview`: files changed/kept/recreated, later chats that would be affected.

### 5.8 Files
`data.files` (92), `ui.files` (138).

- `AntiGemDocumentsProvider`: SAF `DocumentsProvider` exposing both phone storage and
  chroot home; search, thumbnails, copy/delete/create, bridge GET/POST.
- `FileExplorerApi`: list/stat/read/write/copy/move/rename/delete/search,
  chmod, compress/extract, batch, transfer (large-file endpoint), roots.
- Sources: `PhoneSource`, `BridgeSource` (chroot/bridge), `RootfsMirror`.
- `AttachedFiles` + `ImageShrinker`: upload copies, MIME/size handling, downscaling.

### 5.9 Skills & MCP
`data.skills` (34), plus `AgentSkillsClient` REST.

- Per-agent skill list/install/update/remove/enable, repo inspection (`RepoSkillsInspect`),
  Agy plugin enable/disable, install progress events.

### 5.10 Remote PC, hub and MCP server
`data.remote` (655 classes — the largest non-agent package).

- `RemoteServerManager`: SSH connection, tunnels, bind/ports, bridge pattern, supervisor,
  extension host, remote control session, agent binaries (`claude/codex/opencode/agy`).
- `HubWebSocket`: cloud socket with dial/backoff/inspector.
- `AndroidLocalBridgeServer`: local HTTP server exposing **MCP JSON-RPC** and
  **terminal REST** (`handleMcpHttp`, `handleTerminalRest`, `executeMcpToolCall`).
- `AdbTunnel`: wireless ADB pairing/forwarding between phone and PC.
- `AgyHubClient`: Antigravity cloud API (projects, conversations, cascade steps,
  plugins, media, auth, audio sessions).
- `HubMediaResolver`, `BridgeInfo` (bridge/agy version checks and updates).

### 5.11 Device control: ADB, Shizuku, root, automation, virtual display
`data.adb` (75), `data.automation` (26), `data.vscreen` (29), `data.x11` (18).

- `AdbConnectManager`: wireless ADB, pairing service, tcpip ports, auto-reconnect,
  APK install, shell, chroot shell, secure-settings grant.
- `ShizukuShell`: binds Shizuku user services (shell + VScreen helper).
- `DeviceAccess`: one facade over `shizuku / root / adb / chroot` modes; scripts,
  `screencapPng`, `installApk`.
- `RootShell`, `DeviceShellService` (in-process shell service).
- `AndroidAutomation` + `AutomationAccessibilityService`: list/launch apps, foreground
  app, element tree, tap/gesture, screenshots, phone keys.
- `VScreen` family: creates a **virtual display** via hidden APIs/Shizuku, launches apps
  on it, injects input, streams frames — background automation without occupying the
  main screen. `VScreenService` runs it, `VScreenBinderProvider` exposes a binder.

### 5.12 Jarvis (voice manager), teams, voice calls
`data.jarvis` (164), `data.teams` (135), `data.voice` (54), `ui.jarvis` (77),
`ui.voice` (59).

**Jarvis** — a voice-first manager of sub-agents:
- `JarvisController` (163 methods): wake/listen, phrase parsing, TTS replies, timers,
  tasks, permissions per agent (`claudePerms`, `codexPerms`, `agyPerms`), risk checks,
  carrying context, announce summaries.
- `JarvisTasks`: spawns real agent chats/tasks, tracks progress, follow-ups, reports.
- `JarvisManagers`: manager profiles (name, role, mission, model, project, autopilot).
- `JarvisMcp`: exposes Jarvis/app settings/tasks as MCP tools for other agents.
- `JarvisDriver`: drives Claude/Codex/Dsh/OpenCode backends directly.
- `JarvisPhrases`: send/cancel/shortcut phrases; `JarvisVoice`: TTS + media focus;
  `JarvisService`: foreground service + headset clicks;
  `AndroidSpeechTranscriber`: on-device speech recognition.

**Teams** — persistent multi-agent company:
- `TeamCore` (members, roles, DMs, team files, health), `TeamsDb` (SQLite schema,
  chats, routines, tasks, activity, growth, "life"/signals).
- `TaskEngine`: task tree with dependencies, requester/reviewer, retries, reviews.
- `ChatEngine`: round-robin multi-agent conversation, addressed/everyone/hops.
- `EngineRunner`: starts real backends per member with persona/rules/tools.
- `Growth`: lessons, feedback, journal per member.
- `Scheduler`/`RoutineSchedule`/`TeamNotifier`: recurring routines, quiet hours, digests.

**Voice calls** — `AgyVoiceCall` is a WebSocket realtime voice session to the cloud:
frames in/out, mic/speaker levels, languages/voices, captions, call records, a
foreground `AgyVoiceCallService`, launcher and quick-settings tile.

### 5.13 REA (reverse-engineering analysis)
`data.rea` (36), `ui.settings/ReaScreen`.

- `ReaManager`: installs tool + setup files, chroot support, tool groups, web tools,
  update checks, logs, PID.
- `ReaWebBridge`: tokenised local web bridge, DevTools connection, page piping and
  "answer with drawing" (annotated screenshots).
- `ReaSetupTerminal`: runs setup steps in a terminal session and tails output.

### 5.14 EGM, GitHub, Run, notes, misc
- `EgmManager` (16): multi-model "planner / reviewers / rounds / parallel / checkpoints"
  experiment harness with templates for chat and Jarvis.
- `GitHubManager` (23): installs `git`/`gh`, login flow, repo list/create/clone.
- `RunManager` (12): runs commands with exit markers, captures output, kill process tree,
  wake lock; `RunTemplates` detects Android/Gradle projects.
- `data.notes` (10), `data.audio` (21), `data.attention` (19), `data.debug` (26),
  `data.updater` (22), `crash` (13).
- `data.androiddev` (22): Android project build/install helpers.
- `data.audio`: playback/recording helpers used by voice and previews.

### 5.15 UI shell, theme, i18n
- `ui.components` (649) is the shared design system.
- `ui.settings` (634) — one huge settings surface (agents, chroot, MCP, permissions,
  backup, appearance, about), including `ChrootFoldersEditor`, `DeveloperLogScreen`,
  `DeveloperRuntimeScreen`, `GemVault` mini-game, `PetStore`.
- `ui.homescreen` (66): app widgets (`ACTIONS`, `CHATS`, `SCRIPTS`), shortcuts,
  widget config activity.
- `i18n` (403 classes) — large localisation set; `theme` (61) — theme system.

---

## 6. Protocols and data shapes visible in the map

- **Bridge frames:** `BridgeFrame{type, event, state, data, error, seq, exit_code}`,
  `BridgeConfigFrame{model, effort, thinking, permission_mode, cwd, crew, fork_from}`,
  `BridgeSessionState{busy, live, history_offset, next_seq, pending_turns,
  buffer_start_seq}` → resume/replay-capable streaming sessions.
- **Codex:** JSON-RPC style (`rpc`, `rpcSized`, `reply`, `turnsMeta`, approvals keyed by
  `threadId/turnId/itemId`).
- **OpenCode:** REST + SSE; models carry `context_length`, `max_output_tokens`,
  `images`, `reasoning`, `no_tools`.
- **Dsh:** sessions + plugins + approvals (`DshPending{callId, planReview, toolName}`).
- **Agy:** projects, cascade trajectories/steps, plugin install, media artifacts,
  voice (`AgyVoice{core, deep, glint, name, tone}`).
- **Checkpoints:** `CheckpointFileChange{path, change, added, removed, binary}`.
- **Netcap rules:** `NetRule{type, match, phase, priority, enabled, hits}`.
- **Mini apps:** `MiniAppPermissions` grants; `KNOWN_PERMISSIONS`; blocked ports.
- **Private space:** `SpaceFieldKind{TEXT, SECRET, MULTILINE, SECRET_MULTILINE, TOTP, URL}`.

---

## 7. What this means for CodePulse

The map is enough to **reimplement behaviour and interfaces**, but not to copy
implementation. For CodePulse the practical reading is:

| AntiGem area | CodePulse status | Next step |
|---|---|---|
| Git tools (IDE/daemon) | ✅ v2.7.0 agent git tools + git service | add stage/commit UI, diff viewer |
| Terminal PTY/tmux | ✅ v2.8.0 tmux-backed PTY tab | multi-window manager, direct PTY stream |
| Chroot engine | ❌ blocked | needs AntiGem source/APK (map alone insufficient) |
| Agent backends (Claude/Codex/OpenCode) | Go bridge exists (`claude`, `codex`, `opencode`) | align stream frames with `BridgeFrame` |
| Checkpoints | partial (checkpoint package in bridge) | per-turn snapshot + restore UI |
| Browser MCP/CDP | partial (WebView + preview) | tab model, refs, CDP mux |
| Netcap/API client | ❌ | VPN/root capture + cert install |
| Mini apps | ❌ | manifest/permissions/signing/runtime |
| Private space | ❌ | Argon2id vault |
| Local LLM | bridge package exists | runtime/model manager UI |
| Teams/Jarvis/voice | ❌ | out of current scope |
| Remote PC/ADB/Shizuku | partial (`adb` in bridge) | unify device access facade |

Full gap list and priorities: [`docs/antigem-2.0.9-feature-gap.md`](antigem-2.0.9-feature-gap.md).

---

## 8. Reproduce this analysis

```bash
python3 docs/antigem/parse_mapping.py \
  "/path/to/AntiGem-v2.0.9-beta.3-chroot-mapping.zip"

# raw dumps used in this document
python3 docs/antigem/build_evidence.py   # writes inventory-evidence.txt
```

`parse_mapping.py` streams `unzip -p ... mapping.txt` (never extracts or modifies the
zip), handles `# sourceFile` metadata lines, strips R8 line-number prefixes and ignores
synthetic lambdas.

---

## 9. Honest limits

1. **No method bodies** — "how" here means inputs/outputs and wiring, not algorithms.
2. **No resources** — UI copy, layouts, icons, manifest permissions are absent.
3. **No dependency graph** — libraries are recognisable from package names
   (`kotlinx.coroutines`, `okhttp`, `compose`), versions are not.
4. **Names can lie** — a few obfuscated/inlined helpers (`0E7RQCE`, `yxL6bBk`) and
   `$ExternalSyntheticLambda` classes are noise.
5. **Feature flags unknown** — some paths may be experimental or disabled in beta.3.

For byte-exact porting of the chroot engine, the AntiGem **source or APK/AAB** is
required. The map alone supports architecture-level reimplementation only.
