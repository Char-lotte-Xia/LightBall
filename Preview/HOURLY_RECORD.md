# Hourly Record

The floating preview now uses the real `HourlyTaskJournal` reader and shared
SwiftUI views for Record. Archive, Plan and Idea still start with sample rows,
but newly submitted items are written atomically to the preview's `saved-items.json`
and restored on restart. Archive stores the submitted URL without inventing a
page summary; fetching and nightly processing remain in the full app.
No LLM is called for the clock, task grouping, hourly progress or task board.

Save arrows show an 800 ms local confetti burst only after successful persistence.
Reduced Motion substitutes a static checkmark. Failed/invalid saves do not trigger
the effect. This preview storage is separate from the full app's SQLite database.

## Data and refresh policy

- Read local `~/.codex/sessions` and `archived_sessions` JSONL files, including
  rollover files. Filter messages/tool events by `[hourStart, hourEnd)` using
  event timestamps, not thread creation/update times. Stream complete files.
- Discard Guardian and exec probe sessions and injected context. Inherit task
  identity through forks or spawned-thread ancestry. The seven task families
  from the November 18 preview are seeded; otherwise keep independent threads
  separate. Shared folders or similar words alone do not authorize a merge.
- Select a short sentence from the latest assistant reply in that hour. A newer
  user request is prefixed as follow-up; tool-only activity reports execution
  without inventing completion. These are excerpts, not semantic AI summaries
  or independently verified outcomes. No historical progress is carried forward.
- IDs and tags are persisted. Colors are deterministic across hours/restarts.
- Opening repeatedly in the same hour does not rescan. A manual refresh reads
  new events. A lightweight timer checks for hour rollover once per minute.
- The task board takes the latest progress per task from closed/confirmed hours.
  It updates on startup, hour rollover, or explicit Save, not hover/clock ticks.
  This is the hourly-update option, not an additional nightly AI generation job.
- User edits autosave after 500 ms and survive scans. Save confirms the hour and
  updates the board. Atomic JSON writes preserve the original on failure; an
  unreadable archive is not overwritten.

Preview storage: `~/Library/Application Support/DayflowResearchPreview/hourly-task-journal.json`.
Full-app storage: `~/Library/Application Support/Dayflow/hourly-task-journal.json`.
This additive store does not alter the original SQLite hourly review records.
Preview data is isolated and is not automatically migrated to the full app.

Hour/day grouping follows the Mac timezone. The adjacent clock is explicitly
UTC+8 (no DST); it does not silently change existing calendar or reminder settings.
The board shows progress, not claimed human working hours or assistant runtime.

## Build and verification

`./Preview/build-preview.sh` prints a unique app bundle under `/private/tmp`.
Launch that exact path with macOS `open -n`; the preview requests graceful
termination of older instances with its own bundle ID. It never terminates Dayflow.
Do not execute the GUI binary from a restricted terminal. Unique bundles avoid
overwriting a running executable.

Compile the dependency-free regression runner with the same SDK/module cache as
the preview, passing `Core/HourlyReview/HourlyTaskJournal.swift` and
`Preview/Tests/HourlyTaskJournalChecks.swift` to `swiftc -parse-as-library`.
Run the result, optionally with `--live` to inspect the current local day.
Fixtures cover boundaries, history exclusion, fork grouping, color persistence,
noise filtering, edits, JSON roundtrip and UTC+8 date rollover.

The full app requires its Xcode/dependency environment. Building the preview
does not replace or certify the installed `/Applications/Dayflow.app`.
