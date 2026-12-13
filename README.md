# CodePulse Studio

**Autonomous Multi-Provider AI Coding IDE & Agent Runtime** built with **Flutter** & **Material 3** (`com.codepulse.studio`).

## Features
- **Autonomous Coding Agent:** Multi-turn tool-calling engine (`read_file`, `write_file`, `edit_file`, `grep`, `glob`, `run_command`, `preview_check`, `todo_write`, `finish`) plus built-in **Git tools** (`git_status`, `git_diff`, `git_log`, `git_branch`, `git_config_get` read-only in every mode; `git_init`, `git_commit`, `git_config_set` gated in Plan and confirmed in Supervised) with **Build**, **Plan**, and **Supervised** modes.
- **Long-Task Engine:** Automatic 60% context compaction, truncated tool JSON repair, mid-plan stall & token-limit recovery, and inline Retry Input.
- **Live Task Details & Plan Tracker:** Real-time elapsed timer, streaming KB/line count, touched file chips, and step checklist.
- **105+ AI Providers + Custom Builder + MCP:** Pre-configured catalog (NVIDIA NIM, Google AI Studio, OpenRouter, OpenAI, Anthropic, Groq, DeepSeek, Mistral, Ollama, LM Studio, Token Harbor, and 95+ more) + encrypted `Android Keystore` vault + Streamable HTTP / Legacy SSE MCP servers.
- **Multi-Project File IDE:** Collapsible project dashboard with per-project sessions, 5 project templates (Blank Web, Landing Page, Dashboard, Empty, ZIP Import), cross-project Copy & Paste, syntax-highlighted code editor with undo/redo, unified Diff viewer, and 1-tap backup restore.
- **Persistent Tmux PTY Terminal:** Real interactive shell sessions inside the bundled Linux environment (tmux-backed), with pane capture, literal-safe input, quick keys (Ctrl-C/D/L, Tab, arrows), one-tap tmux install, and per-project session isolation.
- **Live WebView Preview & JS Console:** Local loopback HTTP server serving project files with real-time JavaScript console capture and viewport toggles.
- **Workspace Shell:** 17+ built-in inspection & lint commands (`commands`, `ls`, `tree`, `pwd`, `cat`, `head`, `tail`, `wc`, `grep`, `find`, `validate`, `check-html`, `check-css`, `check-js`, `check-json`).

## Build APK
```bash
flutter pub get
flutter build apk --release
```
Or push to GitHub to run the included `.github/workflows/build_apk.yml` workflow.
