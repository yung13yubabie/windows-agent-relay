# Windows Agent Relay

Run existing Claude Code and Codex CLI installations concurrently from PowerShell. Windows Agent Relay is a small, dependency-free coordination layer: it persists tasks, outputs, and audit records inside the target project instead of requiring tmux, WSL, or a server.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+
- Git (only required when agents edit code)
- Authenticated `claude` and `codex` CLIs on `PATH`

No package, service, WSL distribution, or terminal multiplexer is installed by this repository.

## Quick start

From this repository:

```powershell
.\agent-relay.ps1 init -ProjectPath C:\src\my-project
.\agent-relay.ps1 check

.\agent-relay.ps1 dispatch `
  -ProjectPath C:\src\my-project `
  -ClaudePrompt 'Review the proposed authentication change. Do not edit files; return acceptance criteria and risks.' `
  -CodexPrompt 'Independently inspect the authentication tests. Do not edit files; return missing cases and relevant files.'

.\agent-relay.ps1 collect -ProjectPath C:\src\my-project
```

## One-window workspace

Windows Terminal is optional but supported when already installed. This opens one terminal window with a Claude coordinator pane, a Codex CLI pane, and a relay-results pane:

```powershell
.\agent-relay.ps1 workspace -ProjectPath C:\src\my-project
```

Use the Claude Host pane as the only user-facing conversation. It is pre-instructed to call `agent-relay.ps1 ask -Agent codex ...` itself whenever it needs an independent worker response. The Codex pane is for observation or manual intervention; automatic delegation remains file-backed and does not inject text into an interactive pane.

`dispatch` starts both command-line agents in parallel, stores their prompts and outputs under `<project>\.agent-relay\`, and waits for both to finish. `collect` reads the resulting records without running an agent again.

## Memory between dispatches

Agent conversations are not the source of truth. Put durable project facts in `<project>\.agent-relay\MEMORY.md` and, when present, the project's `.ai/` collaboration files. Every worker is told to read those files before source code; completed dispatches retain task and result records under `.agent-relay/`.

Claude's JSON output provides a session ID. The relay saves its latest ID at `.agent-relay\sessions\claude.json`; add `-ResumeClaude` to continue that Claude conversation on the next dispatch:

```powershell
.\agent-relay.ps1 dispatch `
  -ProjectPath C:\src\my-project `
  -ResumeClaude `
  -ClaudePrompt 'Continue the architecture review using current project memory.' `
  -CodexPrompt 'Read relay memory and independently re-check the current test risks.'
```

Codex is deliberately started as a fresh sandboxed worker. Its `exec resume` subcommand does not accept the relay sandbox option, so the relay relies on durable project files instead of resuming Codex with a potentially different permission policy.

## Safe editing workflow

The default mode is `review`, which invokes both agents read-only. To permit an agent to edit, choose `implement` for that agent:

```powershell
.\agent-relay.ps1 dispatch `
  -ProjectPath C:\src\my-project `
  -ClaudeMode review `
  -CodexMode implement `
  -ClaudePrompt 'Review the token refresh change after Codex completes. Do not edit files.' `
  -CodexPrompt 'Implement only the token refresh fix and its regression tests. Report changed files and tests run.'
```

Two agents are deliberately blocked from writing to the same working directory in one dispatch. Use separate Git worktrees and pass `-ClaudePath` / `-CodexPath` when both agents need to implement:

```powershell
git -C C:\src\my-project worktree add ..\my-project-claude -b relay/claude
git -C C:\src\my-project worktree add ..\my-project-codex -b relay/codex

.\agent-relay.ps1 dispatch `
  -ProjectPath C:\src\my-project `
  -ClaudePath C:\src\my-project-claude -ClaudeMode implement `
  -CodexPath C:\src\my-project-codex -CodexMode implement `
  -ClaudePrompt 'Implement the API validation change only.' `
  -CodexPrompt 'Implement the UI validation change only.'
```

Review and merge the two branches manually after their tests pass.

## Storage contract

The relay creates only these runtime files in the target project (they are safe to add to that project's `.gitignore`):

```text
.agent-relay/
├── tasks/       Immutable task records
├── results/     Exit status and output pointers
├── logs/        stdout and stderr per agent
└── artifacts/   Codex final messages and future large handoffs
```

Task and result files are JSON, so a human or another tool can inspect them without the relay. Prompts always tell each agent its assigned role, mode, working directory, and where to write its human-readable conclusion.

## Security notes

- `review` uses Claude's `plan` permission mode and Codex's `read-only` sandbox.
- `implement` uses Claude's `acceptEdits` mode and Codex's `workspace-write` sandbox. Treat it as permission to change the selected working directory.
- Do not run this against an untrusted repository: Claude's non-interactive mode skips the workspace trust dialog.
- The relay never enables either CLI's dangerous bypass options.

## Verification

The smoke test uses a local fake agent; it never calls Claude or Codex and needs no credentials:

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\smoke.ps1
```

## License

MIT
