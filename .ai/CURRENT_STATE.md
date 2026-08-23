# Current State

Windows Agent Relay is a public PowerShell project that coordinates already-installed Claude Code and Codex CLIs on Windows without installing a terminal multiplexer, WSL distribution, package, or service.

The runtime model uses project-local task, result, log, and artifact files under `.agent-relay/`. The repository includes a PowerShell module, command wrapper, fake-agent smoke test, and a Windows Terminal workspace launcher. It defaults both agents to read-only work and blocks two implementation agents from sharing one working directory.

Claude Code 2.1.240 and Codex CLI 0.147.0 were confirmed locally to expose the non-interactive command shapes used by the relay. The fake-agent smoke test and local prerequisite check pass; compatibility with other versions remains a user-side prerequisite check.
