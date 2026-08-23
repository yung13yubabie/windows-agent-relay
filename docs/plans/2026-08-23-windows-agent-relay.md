# Windows Agent Relay Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and publish a Windows-native PowerShell relay that runs installed Claude Code and Codex CLIs concurrently with auditable task/result files.

**Architecture:** A PowerShell module creates project-local task records and starts two independent CLI processes in background jobs. The wrapper provides the command interface, while a smoke test replaces both model CLIs with a harmless local script.

**Tech Stack:** Windows PowerShell 5.1, Git, Claude Code CLI, Codex CLI, JSON files.

---

### Task 1: Scaffold public project documentation

**Files:**
- Create: `README.md`
- Create: `LICENSE`
- Create: `.gitignore`
- Create: `.ai/spec-kit.md`
- Create: `.ai/CURRENT_STATE.md`
- Create: `.ai/TASKS.md`
- Create: `.ai/DECISIONS.md`
- Create: `.ai/HANDOFF.md`

- [x] **Step 1: State the no-extra-install scope and the CLI prerequisites.**
- [x] **Step 2: Document default read-only coordination and worktree-based parallel editing.**
- [x] **Step 3: Add minimal collaboration documents without inferring unrelated project state.**

### Task 2: Implement the relay module and command wrapper

**Files:**
- Create: `src/Relay.psm1`
- Create: `agent-relay.ps1`

- [ ] **Step 1: Write a smoke test that dispatches two fake agents and expects two completed JSON results.**
- [ ] **Step 2: Run the smoke test and confirm it fails before the module exists.**
- [ ] **Step 3: Add project-local task storage, prerequisite checks, safe dispatch, and result collection.**
- [ ] **Step 4: Run the smoke test and confirm it passes.**

### Task 3: Verify and publish

**Files:**
- Modify: `.ai/TASKS.md`
- Modify: `.ai/CURRENT_STATE.md`
- Modify: `.ai/HANDOFF.md`

- [ ] **Step 1: Run the PowerShell smoke test.**
- [ ] **Step 2: Run the real prerequisite check without invoking paid agent work.**
- [ ] **Step 3: Commit verified files and create the public GitHub repository.**
