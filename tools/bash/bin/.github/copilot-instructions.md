# Bash Script Repository Instructions

## Scope and Purpose
- This repository contains Linux command-line utilities and desktop integration scripts under the workspace root.
- Keep scripts executable, portable across common Arch/Linux desktop environments, and usable directly from `~/tools/bin` or `$PATH`.
- Preserve each script's existing command-line interface unless the user requests a breaking change.

## Shell Conventions
- Use `#!/usr/bin/env bash` for new scripts unless a more specific interpreter is required.
- Prefer `[[ ... ]]`, `(( ... ))`, arrays, and safe parameter expansion over legacy Bash constructs.
- Quote variable expansions unless intentional word splitting is required.
- Use `set -euo pipefail` for new non-interactive scripts when error behavior permits it. Do not introduce it blindly into existing interactive scripts.
- Use lowercase for local/internal variables and uppercase for exported values, constants, and environment inputs.
- Prefer functions with focused responsibilities for argument parsing, validation, dependency checks, and primary actions.

## CLI Behavior
- Validate argument count and option values before changing the system or filesystem.
- Provide a concise `usage()` function for scripts with arguments, returning a nonzero status on invalid usage.
- Support `-h` and `--help` where practical.
- Send errors and diagnostics to stderr; reserve stdout for normal results and pipeline-friendly output.
- Check `command -v` before relying on external tools. Give an actionable installation/runtime error when a dependency is missing.
- Never claim success unless the underlying command completed successfully.

## Safety
- Do not run destructive commands, modify devices, mount filesystems, restore snapshots, alter credentials, or escalate with `sudo` merely as part of implementation or validation.
- Require explicit confirmation or an unambiguous flag for destructive/privileged operations.
- Validate paths before `rm`, mount, extract, archive, overwrite, or chmod operations. Prefer `mktemp` for temporary work and traps for cleanup.
- Never expose secrets in output, process arguments, source control, or logs. Keep credentials in protected files and validate their permissions when relevant.
- Treat command output and downloaded content as untrusted. Never use `eval`; sanitize application names and quote generated file paths.
- Avoid modifying `.bashrc`, desktop files, system configuration, or live wallpaper state during tests.

## Desktop and Linux Integration
- Honor XDG user directories and `$HOME`; do not hardcode user-specific home paths in new code.
- For `.desktop` files, escape desktop-entry values appropriately, create parent directories, and install them under `${XDG_DATA_HOME:-$HOME/.local/share}/applications` by default.
- Use `desktop-file-validate` when available to validate generated launchers.
- Resolve browser executables from `.desktop` entries or the user's default browser rather than assuming Chromium is installed.
- Keep GUI commands usable under the user's session and use `setsid`/`uwsm-app` only when the existing desktop environment requires it.

## Web App Utilities
- For `webapp` and `launch_webapp`, accept a readable app name and URL; normalize missing URL schemes to `https://`.
- Resolve icons from safe local names or HTTPS sources, verify downloads are nonempty, and store them in the XDG applications icon directory.
- Derive icon filenames from a sanitized app identifier rather than directly from arbitrary user input.
- Prefer existing desktop icons or the site's favicon; provide a clear fallback if retrieval fails.
- Generate launcher names and executable commands so they remain discoverable by the Linux application launcher.

## Testing and Validation
- Check edited scripts with `bash -n`.
- Run `shellcheck` when available and address relevant findings without adding broad suppressions.
- Test normal, missing-argument, invalid-input, and dependency-missing paths using harmless temporary inputs.
- Mock privileged, network, mounting, encryption, or GUI operations during validation instead of invoking them against the live system.
- Do not create permanent files outside the workspace during tests; clean temporary resources.

## Editing Guidelines
- Make the smallest focused change that satisfies the request.
- Preserve existing harmless behavior and comments; improve safety and correctness when touching nearby code.
- Keep scripts self-contained unless a shared helper is genuinely useful.
- Add comments only for non-obvious decisions, external command quirks, or safety constraints.
