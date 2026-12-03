# Codex entry point for Dayflow

Installed on 2026-11-20 at `~/.local/bin/codex` (already included in the user's
login-shell PATH). Uses ChatGPT.app's bundled CLI; no second CLI download or
credential copy is needed. Normal terminal calls pass through unchanged.

## Diagnosed failures

1. A clean login shell could not find `codex`. ChatGPT currently bundles it at
   `Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex`, while this
   Dayflow version's fallback resolver only checks `Contents/Resources/codex`.
2. Dayflow passes `--ignore-user-config`, dropping the configured custom provider.
3. Its fixed text model `gpt-5.2` failed a real request; the user's configured
   `gpt-5.6-sol` succeeded with the same endpoint/authentication.

For isolated calls in `Dayflow/chatcli`, or the exact CLI options used by the
Dayflow connection test, the launcher restores only provider routing fields as
command-line overrides. It retains `--ignore-user-config`, authentication home,
session IDs, sandbox flags and caller prompts. It omits obsolete `rmcp_client`.
The default model and legacy `gpt-5.2` use the user's configured model; other
explicit models are preserved. No automatic provider or credential change occurs.

Uses Python's `tomllib`, or the already-installed CLT pip vendor `tomli` on
Python 3.9. Inline bearer tokens/custom static headers are rejected rather than
copied into process arguments. No credentials are read or logged by the launcher.
Custom provider fields outside the allowlist require separate support.

Run regression checks with:

```sh
/usr/bin/python3 tools/dayflow-codex/test_launcher.py
```

Installation (only after checking the target and obtaining write permission):

```sh
install -m 755 tools/dayflow-codex/codex-launcher.py "$HOME/.local/bin/codex"
```

To undo, move this installed launcher aside; the original ChatGPT CLI, Codex
configuration and auth file have not been changed. If Dayflow cached the old
environment, quit/relaunch its background process or retry provider detection.
No original Dayflow window is required for the CLI itself.

This fixes installed Dayflow's command entry without rebuilding its binary.
It does not install the new orb frontend into the original Dayflow app, and a
successful text probe does not certify screenshot analysis, notifications or
scheduled digests end-to-end.
