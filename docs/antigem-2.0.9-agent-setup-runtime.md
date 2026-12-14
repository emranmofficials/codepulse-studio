# AntiGem 2.0.9 — Agent Setup & Runtime

**Source:** `AntiGem-v2.0.9-beta.3-chroot-mapping.zip` (opened read-only).
The zip contains only `mapping.txt` (351 MB), an R8/ProGuard map. It has no
APK, DEX, Kotlin source, scripts or assets. Everything below is inferred from
class names, method signatures, fields, source-file names and protocol/model
shapes. Exact shell commands, URLs and prompts are **not** in the map.

This document goes one level deeper than
[`antigem-2.0.9-architecture-map.md`](antigem-2.0.9-architecture-map.md):
it follows the agent setup pipeline and the runtime message path end to end.

---

## 1. Six agent kinds

`ai.antigem.domain.model.AgentKind` has exactly six values:

| Kind | What it is | Runs where |
|---|---|---|
| `CLAUDE` | Anthropic Claude Code CLI | Termux / Linux chroot on device |
| `CODEX` | OpenAI Codex CLI | Termux / Linux chroot on device |
| `OPENCODE` | OpenCode CLI server | Termux / Linux chroot on device |
| `DSH` | DeepSeek Harness (i18n strings call it "Deepseek Harness") | Termux / Node on device |
| `AGY` | AntiGem's cloud agent — Google Antigravity Hub ("cascades") | Cloud over WebSocket/gRPC |
| `LOCAL` | On-device local LLM chat | App process + local LLM runtime |

The first four share a **CLI + bridge** pattern. `AGY` talks to a remote hub.
`LOCAL` uses `LocalChatBackend` + `LocalLlmBridgeClient` and needs no CLI.

---

## 2. Setup pipeline

### 2.1 First run / onboarding

`ui.onboarding.FirstSetup` tracks three setup areas and exposes
`getLinux()`, `getAgents()`, `getSafety()` plus `done` / `menuTip` state.
`AuthPreferences` persists the progress flags (`HAS_COMPLETED_SECURITY_REVIEW`,
`IS_LOCAL_TOOLS_INSTALLED`, `LOCAL_TOOLS_VERSION`, `ENVIRONMENT_TYPE`, agent
binary paths, bridge URLs, approval defaults).

The agent screen (`ui.agents`):

- `AgentsSetupUi` — `AgentSelector`, `AgentOption{agent,title,description}`,
  `Unavailable`, `AgentsSettingsPage`.
- `AgentStatusUi` — status dot, `AgentActionPill`, `AgentSetupPrompt`.
- `AgentUninstallUi` — `AgentUninstallCard` / `AgentUninstallDialog`, backed by
  `AgentUninstallInfo{binary_paths,binary_bytes,data_paths,data_bytes,method}`.
- `AgentApprovalPanel`, `AgentQuestionPanel` — tool approvals and questions.

So setup is not hidden: there is a per-agent card with install, login, start,
stop, update, uninstall and status actions.

### 2.2 Linux environment install

`LocalEnvironmentManager.launchInstall(context, AuthPreferences, BootstrapSource)`
is the entry point. `BootstrapSource` has these variants:

| Variant | Meaning |
|---|---|
| `Auto(Default, mirror)` | Download the rootfs automatically from GitHub or Hugging Face |
| `BaseMinimum` | Install only the Termux bootstrap (~35 MB) |
| `LocalZipUri(uri)` | Install from a user-picked ZIP |

`RootfsMirror` has `GITHUB` and `HUGGING_FACE` values. The same class owns:

- `resolveBootstrapUrls(...)` — mirror fallback list.
- `validateArchiveIntegrity(...)` — checksum verification.
- extraction + `TermuxRelocation` — fixes hard-coded Termux paths.
- `configureEnvironmentFiles(...)` — writes shell/profile/env files.
- `ensureGlibcEnvironment(...)` / `extractGlibcMinAsset(...)` — glibc runtime
  needed by Node/CLI binaries on Android (Android uses bionic).
- `ensureClaudeWrapper(...)` / `ensureOpenCodeWrapper(...)` — writes the
  `claude` and `opencode` launcher scripts, with a Claude version check
  (`CLAUDE_VERSION_RE`) and the glibc loader.
- `ensureTermuxApiDispatcher(...)` — termux-api bridge.
- `ensureDefaultPackages(...)` — default tool packages.
- `repairIncompletePackages(...)` — recovery for half-finished installs.
- `getBinDir/getHomeDir/getProjectsDir/getPrefixDir/getEtcDir/getTmpDir`.
- `executeCommand(...)` — command runner used by agents/tools.

The wrappers are the key: the app does not execute the CLIs directly. It
writes small launcher scripts that set up PATH/glibc and then exec the real
Node CLI. This is why a plain `claude` binary from npm cannot simply be copied
into Android.

### 2.3 The bridge

`LocalServerManager` is the process manager between the app and the Linux
environment:

- `autoStartOnAppLaunch`, `startServer`, `restartServer`,
  `restartServerAndWait`, `stopServerCompletely`.
- `ensureBridgeBinary` — extracts the bundled bridge binary from assets.
- `resolveServerCommand` — chooses Termux vs chroot and the binary path from
  `AuthPreferences` (`AGY_BRIDGE_BINARY_PATH`, chroot variants, per-agent paths).
- `startChrootServer` / `stopChrootServer` — run the bridge inside the Ubuntu
  chroot through `ChrootManager.startBridge`.
- `bridgeHealthy`, `bridgeStillUp`, `requestBridgeShutdown`.
- `saveBridgeToDownloads` — exposes the bridge binary for debugging.
- `LocalServerStatus` StateFlow drives UI state.

`BridgeInfo` compares the bridge/CLI version with the app
(`compareBridgeToApp`, `compareVersions`, `refreshAgyCli`, `agyVersionOf`) and
can report `BRIDGE_OUTDATED` / `BRIDGE_OFFLINE`.

There are three runtime placements:

1. **Termux environment** — bridge and CLIs in the app's Linux prefix.
2. **Ubuntu chroot** — `ChrootManager.activate` (probe → mounts/binds → DNS →
   `runCtl`) then `startBridge` inside the chroot.
3. **Remote PC** — `RemoteServerManager` uses SSH (`com.jcraft.jsch`) and
   port-forward tunnels, with `attachToPc`, `exec`, `syncTunnels`, `plan`,
   `reconcileStatus`. The same app can therefore drive agents on a PC.

### 2.4 Agent binaries and login

`AuthPreferences` stores binary paths for the local agents and their chroot
counterparts (`CLAUDE_BINARY_PATH`, `CODEX_BINARY_PATH`, `OPENCODE_BINARY_PATH`,
`AGY_BINARY_PATH`, `AGY_BRIDGE_BINARY_PATH`, plus chroot variants). The bridge
reports per-agent install state:

- `ClaudeCliStatus{installed,version,bin_path,auth,auth_error}`.
- `CodexStatus{installed,running,version,binary,termux_package,logs}`.
- `OpenCodeStatus{installed,running,version,binary,logs}`.
- `DshStatus{installed,running,version,pinned_version,node,node_version,
  min_node_version,install_size_bytes,install_needed_bytes,free_bytes,...}`.

Install/update is done through bridge "CLI job" methods
(`startCliJob(command, ...)`, `cliJob`, `uninstallInfo`) and streamed back as
`CliJob{kind,log,running,exit_code}`. Uninstall returns binary and data paths
and sizes, so the UI can show exactly what will be deleted.

Login/auth is also bridge-mediated:

- **Claude** — `startLogin`, `submitLoginCode`, `cancelLogin`, `loginState`,
  `ClaudeAuthStatus{loggedIn,email,authMethod,subscriptionType}`.
- **Codex** — `CodexLogin`, `CodexAccount`, `refreshAccount`, ChatGPT/API
  account state.
- **OpenCode** — `credentials`, `startOAuth`, `completeOAuth`,
  `oauthStatus`, `connectKey`, `connectExternal`, `customProviders`.
- **DSH** — provider/key configuration, `has_key`, custom provider test.
- **AGY** — Google login through `AgyHubClient` / `AgyBridgeService`, account
  events and quota state.

### 2.5 MCP, skills and plugins

Each CLI agent has its own MCP surface:

- Claude: `addMcpServer`, `mcpServers`, `setMcpServerEnabled`, `ClaudeMcpAddRequest`.
- Codex: `addLocalMcp`, `addRemoteMcp`, `mcpList`, `removeMcp`, `writeMcp`.
- OpenCode: `addLocalMcp`, `addRemoteMcp`, `mcpList`, `mcpServers`,
  `setMcpEnabled`.
- DSH: `DshMcpServer`, `saveMcp`, plugins, `setPluginEnabled`.
- AGY: `AgyMcpManager`, `AgyPluginsManager`, cascade plugins.

`AgentSkillsClient` is the shared skill installer. It maps `AgentKind` to an
agent id, then supports `list`, `inspect`, `install`, `update`, `remove`,
`setEnabled`, and AGY-specific plugin state. Installation targets the agent's
own config/skills area, not CodePulse's own agent runtime.

### 2.6 Safety and approvals

Persisted policy fields:

- `DEFAULT_APPROVAL_SCOPE`
- `REQUIRE_APPROVAL_FOR_FILE_EDITS`
- `COMMAND_SANDBOX_ENABLED`
- `COMMAND_AUTO_EXECUTION_POLICY`

`teams.safety.Policy` owns `CLAUDE_ASK_RULES`, `OPENCODE_ASK_PREFIXES`,
`readTools`, `risky`, `compound`, `leadingCd`, `outward`, `outwardTool`.
Approval UI is `AgentApprovalPanel`; questions are `AgentQuestionPanel`.
Per-agent permission/plan modes are part of each backend
(`permissionMode`, `planMode`, `pendingPermissions`, `pendingApprovals`,
`approve`, `deny`, `respondTool`).

---

## 3. Runtime: how a message reaches an agent

```
User message
   │
   ▼
ChatViewModel ──► backendOf(AgentKind)
   │                 │
   │                 ├─ ClaudeChatBackend ──► ClaudeBridgeClient
   │                 ├─ CodexChatBackend  ──► CodexBridgeClient
   │                 ├─ OpenCodeChatBackend ─► OpenCodeBridgeClient
   │                 ├─ DshChatBackend    ──► DshBridgeClient
   │                 ├─ AgyChatBackend    ──► AgyHubClient (cloud WS/gRPC)
   │                 └─ LocalChatBackend  ──► LocalLlmBridgeClient
   │
   ▼
Bridge server (Termux / chroot / remote PC)
   │
   ▼
CLI process: claude / codex / opencode / dsh
   │
   ▼ streamed frames / events
Transcript parser → feed items → tool approval → UI
```

### 3.1 Common steps

1. `ChatViewModel` selects the backend for the active `AgentKind`.
2. The backend ensures the bridge is connected (`ensureConnected`,
   `AgyBridgeService.awaitBridgeReady`) and starts or resumes a session.
3. The prompt + config are sent to the bridge: cwd, model, effort, thinking,
   permission mode, MCP servers, persona/crew config.
4. The bridge spawns or talks to the CLI process and streams frames/events.
5. The transcript parser turns events into chat items: text, thinking, tool
   call, diff, terminal output, usage.
6. If a tool needs permission, the backend emits a pending request; the UI
   answers; the answer goes back through the control channel.
7. On turn finish: usage/cost, title generation, queued messages, checkpoint
   and memory updates.

### 3.2 Per-agent protocol

| Agent | Transport | Session model | Notable events |
|---|---|---|---|
| Claude | HTTP + WebSocket to bridge; CLI stream-json | `BridgeFrame{type,event,state,data,seq,exit_code}`, replay buffer, `resume_session_at` | `ClaudeAssistantEvent`, `ClaudeSystemEvent`, `ClaudeResultEvent`, control requests for tool permission |
| Codex | JSON-RPC (`rpc`, `rpcSized`) over bridge | threads/turns, `CodexTurnMeta`, `CodexPending` approvals | plan mode, turn approvals, provider tests, title schema |
| OpenCode | HTTP + SSE | server sessions, agent/model/provider APIs | OAuth credentials, custom providers, MCP, slash commands, permission replies |
| DSH | JSON-RPC (`rpc`) over bridge | sessions, config, approvals, plugins | Node/npm checks, pinned version, web port, transcript pagination |
| AGY | WebSocket/gRPC to Antigravity Hub | cloud projects + cascade trajectories | auth, quotas, artifacts/media, cascade tool steps, voice |
| LOCAL | Local HTTP bridge to LLM runtime | local chat sessions | model download, runtime install, context/back-end selection |

#### Claude specifics

`BridgeConfigFrame{crew,cwd,effort,fork_from,model,permission_mode,
resume_session_at,thinking,type}` is the launch configuration.
`CrewSpawnFrame{allowed_tools,ask_tools,disallowed_tools,mcp_servers,
append_system_prompt,...}` is used by Teams to spawn a Claude member with a
restricted tool set. The bridge also supports rewind, fork, archive, sandbox,
auto-memory, provider management and settings import/export.

#### Codex specifics

`CodexChatBackend` keeps `planMode`, `pendingApprovals`, `lastPlan`,
`rateLimits`, `skills`, `mcp` and per-thread metadata. `startReview`,
`compact`, `forkConversation`, `revertTo` and `switchThread` are exposed.

#### OpenCode specifics

The bridge exposes OpenCode's own HTTP API (`api`, `get`, `post`, `getSized`)
and OAuth flow. The backend has `agents`, `modelVariants`, `permissionOf`,
`replyPermission`, `sessionRules`, `teamAgent` and slash-command refresh.

#### DSH specifics

`DshStatus` is the most environment-aware status: it reports Node presence and
version, minimum Node version, install size, free bytes, pinned version,
update availability, `reinstall_needed`, `restart_pending`, profile/provider,
web port and pending requests. The i18n strings confirm the product name
"Deepseek Harness".

#### AGY specifics

`AgyChatBackend` holds hub auth, model quotas, conversation sync, artifacts and
voice state. `AgyHubClient` covers projects, cascades, plugins, skills, media,
audio sessions and Google-plugin downloads. `AgyBridgeService` opens the
WebSocket/gRPC connection and tracks `connectionState` / `hubStatus`.
The agent itself runs in the cloud; local tools/files can still be attached
through the bridge (`EngineRunner.ensureAgyTools`).

#### LOCAL specifics

`LocalChatBackend` handles local conversations, compaction, attachments and
streaming. `LocalLlmBridgeClient` installs/removes the runtime, downloads
models, sets the backend/context and exposes status. No CLI or cloud login.

### 3.3 Transcripts, history and checkpoints

Each backend has a transcript parser (`ClaudeTranscript`, `CodexTranscript`,
`OpenCodeTranscript`, `DshTranscript`) with fingerprints and caching. Common
behavior:

- `hasOlderHistory`, `loadOlder`, `trimToNewest` — paginated history.
- `checkpointKey`, `createdSnapshot`, `revertTo` — per-chat checkpoints.
- `ProjectCheckpoints.beforeTurn` — snapshots the project before a turn.
- attachment upload + media types.
- queued messages while a turn is running.
- token usage, context window, rate limits, cost.

---

## 4. Teams and Jarvis

`EngineRunner` is the multi-agent factory. `start(AgentKind, Setup, ...)`
creates an `EngineSession` from a `Setup` containing access/key/token, base
URL, folder, model, effort, persona and session id. It then:

- creates the right backend (`newClaude`, `newCodex`, `newOpenCode`, `newDsh`),
- applies agent-specific setup (`claudeSetup`, `codexSetup`,
  `applyOpenCodeAgent`),
- injects persona/rules (`personaInMessage`, `rule`),
- ensures MCP tools (`ensureAgyTools`, `ensureDshTools`),
- attaches the session to the team chat.

`JarvisDriver` is the voice-first manager: `agentOf`, `send`, `stop`,
`runningTool`, `lastReply`, `liveMessages`, `onScreen`. `JarvisTasks` spawns
real agent chats/tasks and tracks progress. `JarvisMcp` exposes app settings,
tasks and tools as MCP tools to other agents. Teams add `ChatEngine`
(round-robin/addressed conversations), `ChatRouter`, `Member` and per-agent
permissions.

---

## 5. Evidence map

| Claim | Class / method evidence |
|---|---|
| Six agent kinds | `domain.model.AgentKind{AGY,CLAUDE,CODEX,DSH,LOCAL,OPENCODE}` |
| Linux install + wrappers | `LocalEnvironmentManager.launchInstall`, `ensureClaudeWrapper`, `ensureOpenCodeWrapper`, `ensureGlibcEnvironment`, `configureEnvironmentFiles` |
| Bootstrap sources | `BootstrapSource$Auto`, `$BaseMinimum`, `$LocalZipUri`; `RootfsMirror{GITHUB,HUGGING_FACE}` |
| Bridge lifecycle | `LocalServerManager.autoStartOnAppLaunch`, `ensureBridgeBinary`, `startChrootServer`, `bridgeHealthy`, `BridgeInfo.compareBridgeToApp` |
| Remote PC mode | `RemoteServerManager.attachToPc`, `exec`, `syncTunnels`, `plan` (JSch SSH) |
| Chroot mode | `ChrootManager.activate`, `startBridge`, `probe`, `runCtl`, `ChrootInstaller.run` |
| Per-agent binaries | `AuthPreferences` binary-path fields; `LocalServerManager.resolveServerCommand` |
| Agent status | `ClaudeCliStatus`, `CodexStatus`, `OpenCodeStatus`, `DshStatus` |
| Login | `ClaudeBridgeClient.startLogin/submitLoginCode`, `CodexLogin`, OpenCode OAuth, AGY hub auth |
| MCP/skills | per-agent MCP methods, `AgentSkillsClient` |
| Streamed protocols | `BridgeFrame`, `ClaudeControlRequest`, Codex `rpc`, OpenCode HTTP+SSE, DSH `rpc`, AGY hub WS |
| Approvals/safety | `PermissionResult`, `pendingPermissions`, `pendingApprovals`, `teams.safety.Policy` |
| Orchestration | `EngineRunner.start/attach`, `JarvisDriver`, `ChatEngine`, `JarvisMcp` |

---

## 6. What this means for CodePulse

CodePulse already has the lower half of this stack:

- Linux environment download/install (`LinuxEnvService`,
  `LocalEnvironmentEngine.kt`), SHA-256 verification, Termux base/full rootfs.
- Persistent terminal via tmux (`TmuxService`).
- Agent Git tools through the Linux env.
- Native agent runtime/providers/tool loop.

What is still missing for an AntiGem-style agent layer:

1. **Bridge protocol** — a local server that owns CLI processes, streams
   JSON events and exposes session/approval/MCP endpoints. Without it, a
   Flutter app cannot reliably stream a CLI's stdout/stderr and keep sessions
   alive across UI rebuilds.
2. **Wrapper scripts** — glibc/Node launchers for `claude`, `codex`,
   `opencode` and `dsh` inside the installed environment.
3. **Chat backends per agent** — message queue, stream parser, tool approval,
   history pagination, model/provider lists, auth.
4. **MCP/skills plumbing** — per-agent config files, install/enable/disable,
   skill repository inspection.
5. **Teams/Jarvis** — session factory, persona injection, safety rules,
   task tracking and cross-agent MCP.

A pragmatic adoption order:

| Phase | Work | Reuses |
|---|---|---|
| 1 | Local bridge + Claude/OpenCode wrappers and stream protocol | existing Linux env, tmux, process runner |
| 2 | Codex/DSH backends + login/status/uninstall | phase-1 bridge |
| 3 | approvals, plan mode, checkpoints, transcripts | existing agent runtime |
| 4 | MCP/skills manager | phase-1 bridge |
| 5 | Teams/Jarvis/cloud/local agents | phases 1–4 |

The mapping gives enough to design the protocols and UI contracts. It does not
give the bridge's exact JSON schema, prompts or install commands; those need
the AntiGem APK/source or a clean-room protocol design.
