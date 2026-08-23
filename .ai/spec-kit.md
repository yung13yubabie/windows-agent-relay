# Collaboration Spec Kit

## Purpose

This directory is the minimal coordination layer for contributors and CLI agents.

- `CURRENT_STATE.md` describes only the current, still-valid project state.
- `TASKS.md` tracks actionable work by status.
- `DECISIONS.md` records durable technical or process decisions and their reasons.
- `HANDOFF.md` records the current work round's handoff.

## Required reading order

Before working, every CLI, AI agent, or developer must read:

1. `.ai/spec-kit.md`
2. `.ai/CURRENT_STATE.md`
3. `.ai/TASKS.md`
4. `.ai/DECISIONS.md` when a decision may affect the task
5. `.ai/HANDOFF.md` when taking over existing work

Only then read task-relevant source files. Do not scan the whole repository or make broad changes before reading these documents.

## Update rules

- Update `CURRENT_STATE.md` when the current operating facts change.
- Move tasks between sections in `TASKS.md` as work starts, blocks, or completes.
- Add `DECISIONS.md` entries only for durable choices, not temporary progress.
- Update `HANDOFF.md` at the end of a work round with changed files, verification, remaining work, and the next recommended step.

## Handoff standard

A handoff states what changed, what was verified, what remains, any blockers or risks, and the next files to read. Do not present unverified assumptions as facts.

## Collaboration baseline

Keep task ownership explicit. Two agents must not edit the same working directory concurrently; use separate Git worktrees for parallel implementation. Preserve user changes and keep runtime credentials and generated relay records out of Git.
