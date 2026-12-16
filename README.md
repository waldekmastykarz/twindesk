# TwinDesk

A standalone macOS experiment built with SwiftUI and the [Microsoft Copilot SDK](https://github.com/microsoft/copilot-sdk). Every workspace session has two conversations. **Code** works on the project. **Learn** watches what happened, teaches one lesson after each turn, and remembers your follow-up questions. You never need to stop a lesson before sending the next coding prompt.

## Try it

1. Open **TwinDesk.app** directly (no unzipping or installer) and choose **Choose Workspace** (or press **⌘N**). Start with a disposable project: Code works on the actual folder, not a copy. Multiple sessions pointed at the same folder see the same files.
2. In **Code**, pick a starter prompt or try *“Add a small in-memory cache to this function, and test that repeated calls reuse the result.”* Tool calls collapse into a one-line summary per turn (*Read 2 · Edited 1 · Ran 1*, with failures flagged); expand it to see each file or command. Code defaults to **Ask first**. A permission request shows the exact command, diff or URL; choose **Allow once** or **Deny**. For a trusted session, choose **Allow all for this session** from the Code header menu or a permission request. Confirming from a pending request also approves that request.
3. Read the turn-numbered lesson in **Learn**. Lessons lead with an interactive flow: choose a normal or what-if scenario, then select steps to reveal their explanations. A short takeaway and question follow; the detailed Markdown remains available when a diagram is not useful or cannot be produced. Each turn divider in Code links to its **Lesson**, and each lesson has **Show in Code** to jump back to the turn it explains. Use the quick prompts (**Why this way?**, **Alternatives**, **Walk me through it**, **Quiz me**) or ask your own question. The twin can inspect the live workspace or revisit the original turn's tool calls without editing anything.
4. Return to **Code**. It sees only its own conversation. Sessions with unread lessons show a teal dot in the sidebar. Select a session to return to its two histories after restarting the app.

**Shortcuts:** **⌘N** new session · **⌘1** message Code · **⌘2** ask the twin · **⇧⌘L** show or hide Learn (lessons still run while it is hidden) · **Return** sends, **⌥Return** adds a line.

**Requirements:** The supplied build is for Apple silicon, macOS 14 or later. Node and the SDK runtime are inside the app; no local server is needed. Model requests require a network connection and a GitHub account with Copilot access. The app uses your existing Copilot sign-in; if none is available, use `copilot login` in the Copilot CLI and reopen TwinDesk. The prototype is locally signed, not notarized. Build the source on your Mac if your policy requires it.

**Cost and data:** Code requests, automatic lessons, and follow-up questions use Copilot. The tutor sees the main prompts, public assistant messages, tool arguments/results and recorded edits; workspace text it reads goes to Copilot too. A short recap prompt contains excerpts, with paged access to the full retained evidence. Choose a folder you are authorized to process. This is not an offline model.

**Tool permissions:** Allow all lets Code edit files and run shell commands without routine approval prompts. It uses the SDK's session permission mode, does not bypass managed policy, and grants no new tools to either pane. The choice follows that named session across restarts, not its folder or other sessions. Select **Allow all → Ask first** to restore prompts for future tool calls; this does not undo actions already taken.

## How the one-way boundary works

| | Code | Learn |
|---|---|---|
| Model conversation | Its own SDK session; receives only the coding prompt. | A separate SDK session per pair; receives code turn records, lessons and learner questions. |
| Tools | SDK coding tools for reading, searching, editing and running commands. | Only two host-defined tools: `read_turn` and `read_workspace`. No shell, writes, MCP, or session messaging. |
| State | Separate SDK config directory. | Separate SDK config directory. The host writes learning history outside the project. |

Cross-session memory, retrieval and the shared session store are disabled. The host subscribes to **public** main-session events, not private reasoning. Lessons distinguish an explicitly stated reason from a plausible engineering tradeoff. Historical evidence is turn-scoped; the workspace inspector reports current text, not a historical snapshot.

The host runs one coding turn per pair at a time. Lessons and questions use a separate ordered queue for that pair: a slow twin cannot hold up the next coding turn. If a lesson fails, its error appears in Learn and **Generate lesson** retries without resending the coding prompt. App journals live under `~/Library/Application Support/TwinDesk/`. There is no app-level sync or encryption. This is conversation isolation, **not an OS sandbox**: commands the developer authorizes in Code run as the local user.

## Build from source

On macOS, install the Xcode Command Line Tools and Node.js 22.12+ (or 20.19.x).

```sh
npm ci
npm test
npm run build
open dist/TwinDesk.app
```

The build packages the installed Node binary, its license, and the matching SDK runtime for the build machine's architecture. Use a self-contained Node distribution; if its license is not beside the distribution's `bin` directory, set `NODE_LICENSE` to the distribution's LICENSE file. The SDK version is pinned in the lockfile.

`macos/` is the native desktop UI: `App.swift` (commands), `TwinDesk.swift` (window, sidebar, welcome), `Conversation.swift` (the two panes, tool activity, permission card), `Markdown.swift` (message rendering) and `Desk.swift` (models and the worker bridge). It communicates with `bridge/worker.mjs` using private stdin/stdout pipes, not HTTP. `bridge/pair.mjs` owns session pairing, turn evidence, queues and journals. `bridge/sdk.mjs` owns SDK sessions and tool permissions. `scripts/icon.swift` draws the app icon during the build.

`npm test` exercises the one-way routing with an intentionally blocked twin, failed recap recovery, workspace confinement, permission-mode persistence and tool-activity records. `scripts/DiagramCheck.swift` checks valid diagram parsing and the malformed-block fallback. For an **opt-in, billable end-to-end check**, run `node scripts/smoke.mjs`. It creates a disposable synthetic project, makes a real edit, asks the twin to read a file and remember a random private label, and checks both conversations after a fresh process starts.
