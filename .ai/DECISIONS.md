# Decisions

## 2026-08-23 - Use PowerShell and project-local JSON records

### Decision

Implement the relay with built-in Windows PowerShell capabilities and project-local JSON task/result files.

### Rationale

The target environment already has Claude Code, Codex CLI, Git, and PowerShell. A file-based contract avoids requiring tmux, WSL, a server, or a package installation.

### Impact

The relay is inspectable and portable within Windows environments, but it does not provide an interactive terminal multiplexer.

## 2026-08-23 - Default to read-only parallel work

### Decision

Run both agents in read-only/review modes by default and reject concurrent writes to one working directory.

### Rationale

Parallel agents can overwrite one another's work or invalidate test results. Existing CLI sandbox and permission modes support safer review work.

### Impact

Parallel implementation requires separate Git worktrees or a deliberate explicit override in a future release.

## 2026-08-23 - Persist project facts outside model conversations

### Decision

Use `.agent-relay/MEMORY.md`, `.ai/` documents, and task/result records as the durable coordination memory. Save Claude session IDs only as an optional conversation continuation aid.

### Rationale

CLI conversations can expire, compact, or be unavailable to the other agent. Files are inspectable by both agents and the user. Codex resume cannot retain the relay's sandbox option.

### Impact

Users maintain current project facts in files, while `-ResumeClaude` can provide continuity for Claude-specific follow-up work.
