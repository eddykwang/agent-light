# Codex Support

Agent Light detects Codex sessions automatically from local rollout files.
Hooks are optional and supplement lifecycle tracking; rollouts confirm completion.
Yellow requires a confirmed user wait from the local Codex App Server or an
unanswered asynchronous question card recorded in the active turn.

## Setup

Open Agent Light to start automatic rollout detection. To add lifecycle
signals, open **Settings → Agents → Codex** and choose
**Install Hooks**.

Use Codex 0.169 or later; upgrade older CLI versions sharing the same Codex home
before installing hooks. Then review and trust the exact definitions in
**Codex Settings → Hooks**, or `/hooks` in Codex CLI. Repeat the review after
repairing hooks or moving Agent Light. Agent Light never grants trust;
**configured** does not mean trusted or prove runtime support.

The installer merges Agent Light entries into `~/.codex/hooks.json`, preserving
other hooks and settings. Choose **Repair Hooks** if the app path or event set
has changed, or **Remove Hooks** to return to rollout-only detection. Invalid
configuration is not overwritten.

`CODEX_HOME` changes the sessions and hook configuration root. Agent Light must
inherit the variable as well as Codex; see [custom configuration directories](usage.md#custom-configuration-directories).

## Optional hooks

The bundled `AgentCodexHook` observes session start, prompt submission, tool use,
permission requests, completion, interruption, and session end. It writes compact
state under `~/.agent-traffic-lights/codex-hooks/`.

- Prompt submission and tool activity report `working`.
- An approval hook or tool call alone does not turn the light yellow. Agent Light
  reads `waitingOnApproval` and `waitingOnUserInput` for monitored threads from the
  running local App Server, without subscribing to, resuming, or replying to them.
  Auto-review stays green, whether or not the thread has an active Goal.
- Desktop asynchronous question cards can appear while Codex still reports that
  it is working. Agent Light detects those structured cards from the rollout.
  A matching reply or the end of the turn clears the card's yellow state.
- Standalone CLI sessions and desktop sessions not hosted by the reachable local
  App Server may not expose a confirmed wait. Check those clients directly for
  questions and approval prompts; Agent Light does not guess.
- `Stop` reports `idle`. The final rollout record determines whether the turn
  completed successfully and may trigger a completion alert.
- `Interrupt` and `SessionEnd` report `idle` without creating completion alerts.

Child-scoped events cannot overwrite the main session. Duplicate or late tool
events do not undo completion. Model-request retries are not treated as terminal
failures. A final rollout outcome supersedes hook activity for the same turn.
Otherwise hook state takes priority over a lagging rollout for the same session.

The helper returns `{}` and never makes a permission decision or asks Codex to
continue. It stores status metadata, not prompts, tool arguments, or model
responses, and makes no network calls.

## Rollout detection

When the app launches, `AppDelegate` starts the collector. The collector scans
Codex rollout files under:

```text
~/.codex/sessions/**/rollout-*.jsonl
```

It classifies recent rollout events, confirms live Codex sessions by checking
open rollout file handles, and writes the shared status file:

```text
~/.agent-traffic-lights/status.json
```

The menu bar app reads that status file. Monitoring does not call Codex or a
model, or add anything to Codex context. The app's update checker separately
contacts GitHub for release information.

### Status mapping without hooks

Codex rollout files expose turn lifecycle events:

- latest lifecycle event `task_started` -> `working`
- latest lifecycle event `task_complete` with a terminal `error` -> `failed`
- latest lifecycle event `task_complete` without a terminal error -> `idle` and
  a completion marker when the record includes a timestamp
- latest lifecycle event `turn_aborted` -> `idle` without a completion alert
- no recognized lifecycle event -> `unknown`

The collector tracks user threads, ChatGPT handoffs, and known older CLI root
sessions, while filtering out Guardian and subagent rollouts.
Red requires a terminal error in the local rollout, as supported by recent Codex
versions. An older rollout without this field cannot confirm a failure.
Confirmed Codex approval and input waits require a reachable local App Server
that owns the monitored thread.

## Liveness

Codex keeps live rollout files open while the app server owns the thread. The
collector uses `lsof` against each rollout path and keeps a session while the
file is open, with a short recency fallback for transient checks.
