---
Title: Changelog — PowerShell Profile Cheat Sheet
Updated: 2026-12-21
Companion: powershell-profile-cheat-sheet
---

# Changelog — PowerShell Profile Cheat Sheet

Changes to `powershell-profile-cheat-sheet.md`, newest first. Sources are
collected in [References](#references).

## Unreleased

- `tn` uses the host name and port `ssh` would; `rm` notes that brackets are a wildcard.
- Said that updates keep `profile.d\90-local.ps1`, and where the settings go.
- Added prompt styles: `promptstyle` and `$ProfilePromptStyle`.
- Added `tabglow` and its settings.
- Added `puttysessions`.
- Added `sysinfo` and `path` scopes.
- Added `psmodules`.
- Added `sshconfig`.
- Added how history is shared across tabs.

## r2.4.5 — 2026-12-21

- Added `sshcopyid`, `sshkeys` and the `sshhelp` topic.

## r2.4.4 — 2026-12-20

- `title` alone asks for the name. Added why `title a;b` runs `b`.

## r2.4.3 — 2026-12-20

- `termhelp` now covers tab colors and titles.
- Added `title`, alone and combined with `color`.

## r2.4.2 — 2026-12-20

- Added how to turn off tab progress and why `color` may not change the tab.

## r2.4.1 — 2026-12-20

- Added the `matrix`, `amber` and `c64` looks to `color`.

## r2.4.0 — 2026-12-19

- Added `color`.

## r2.3.1 — 2026-12-18

- Described `rm` with several names.

## r2.3.0 — 2026-12-18

- Added `installdeps CommandNotFound`.

## r2.2.0 — 2026-12-18

- Added `psdefault`, `installdeps` and the `F2` key.

## r2.1.2 — 2026-12-18

- Added a URI without `//` to the `open` examples.
- Added the `#requires` error from Windows PowerShell 5.1 to the fixes.

## r2.1.1 — 2026-12-16

- Clarified which SSH aliases appear and how to diagnose a failed cache refresh.

- Updated the PSReadLine key reference for Bash-style prefix completion on Tab
  and the selectable completion menu on Ctrl+Spacebar.

## r2.1.0 — 2026-12-12

- **Interactive `h` now opens profile help.** Try `h git`, `h grep` or
  `h -Plain`. Use `$ProfileHelpWidth` to override automatic layout.
  `h 5` searches for 5 and `h -Count 5` gives a parameter error.
  Use `history -Count 5` for the last five commands or `history 5` for
  entry 5. To keep the old shortcut, add `Set-Alias h Get-History` to
  `profile.d\90-local.ps1` and use `aliashelp` for the menu.

- PowerShell 7.6 or later is required. `profile-r2.0.1` is the last release
  for 7.4 and 7.5.
- The prompt always has a space before `>` or `#`, and a continued command
  shows `> ` instead of `>>`. An elevated prompt keeps its `#` while you type.

### Verified

- The release candidate passed all 245 tests on Windows 11 with PowerShell
  7.7.1. On PowerShell 7.6.10, CI passed 242 and skipped three because
  the runner lacked a WSL distribution, Starship and uv. PSScriptAnalyzer
  reported no findings in either run.
- Checked help at 60, 80 and 120 columns and inspected the borders in
  Windows Terminal with JetBrains Mono. At 80 columns, use
  `(h | grep git).Line` to keep the right border on the same line.

### Not verified

- A signed-in OneDrive account, on-demand downloads, redirected Documents
  and synchronization during writes were outside the test setup.
- The prompt checks covered PSReadLine redraws and a local continuation
  override. The JetBrains Mono screenshot did not capture a continued line.

## r2.0.0 — 2026-12-12

- The profile and installer require PowerShell 7.4 or later on Windows.
- Updates keep numbered copies in `Documents\PowerShell\profile-backups`.
  `-Undo` reverses one update. `-Uninstall` restores the files from before
  the first active install. Both keep the backups and stop on unexpected
  edits. Add `-WhatIf` to preview either command.
- Running the installer again after an interruption can finish the update
  from saved copies, even if the source checkout has moved.

### Upgrading from r1.4.0

Check `Documents\WindowsPowerShell\profile.ps1`. Remove it only if it is
this project's loader. Otherwise the loader would try to start the new
profile in Windows PowerShell 5.1.

Keep dated `*.bak` backups and `profile-install-*.json` receipts until
you have checked for personal files you need. The new installer ignores
them and any unreleased `*.profile-backup` copies. The first r2 update
that changes a script saves the files it finds. Uninstall returns to
those files, which may include r1. It cannot reconstruct the state before r1.

### Verified

- PowerShell 7.7.1 on Windows 11 passed all 197 tests with zero analyzer
  findings. Live checks covered interactive startup, undo, uninstall,
  reinstall, previews, edited files and restoration of a personal profile.
- PowerShell 7.4.22 passed startup, install, update, undo and uninstall
  checks in isolated folders. Windows PowerShell 5.1 refused both scripts.
- The Windows CI run on PowerShell 7.6.10 passed 194 tests with zero
  analyzer findings. Three tests needed a WSL distribution, Starship
  or uv and passed on the reference VM.

### Not verified

Simultaneous installers, killing a live installer, OneDrive redirection
and other PowerShell versions remain unverified. Interruption tests used
saved file states and injected failures.

## r1.3.0 — 2026-12-11

For `profile.ps1` r1.4.0.

- Basics: `cd`, `..`, and `...` list the folder they enter, and `mcd` is
  short for `mkcd`. `rm` accepts `-rf`, `-fr`, `-r -f`, and `-r -fo`; plain
  `rm` still asks before deleting a non-empty folder.
- Install: a link to the steps for keeping your own profile.
- Quick fixes: refreshing the completion cache doesn't help under
  `AllSigned`. The prompt row no longer treats Starship as the expected
  prompt; it names any prompt tool in the console-only profile.

## r1.2.0 — 2026-12-11

For `profile.ps1` r1.3.0.

- New Prompt section: each part of the prompt and when it appears,
  `Get-PromptGitBranch`, `$ProfileIsAdmin`, `$ProfilePromptPathDepth`, and
  duplicating a tab or pane in the current folder.
- Quick fixes: a duplicate tab that opens in the home folder.
- Clarified the shared profile and the 5.1 loader paths, linked the installed-file inventory, and documented cache refresh failures.
- Updated the examples for live log matching, literal directory names, byte-based size ordering, and editor arguments.
- Everything listed is covered by the r1.3.0 test suite, or was checked in
  Windows Terminal on the reference VM (see the guide's changelog, r1.3.0).

## r1.1.0 — 2026-12-10

For `profile.ps1` r1.2.0.

- Install: replaced the copy commands with `Install-Profile.ps1`
  (`-WhatIf`, install, `-Uninstall`), with the ZIP unblock step and new
  load-time figures.
- New Tab completion section: what each command completes, plus
  `Update-ProfileCompletion`, adding a tool, `Get-SshConfigHost`, and a
  `TabExpansion2` check.
- Network and history: `tn HOST [PORT]` with ssh config aliases, and the
  leading-space history rule.
- Profile housekeeping: `$ProfileVersion`, updating, running the tests, and
  the `profile.d` example.
- Quick fixes: completion and installer rows.
- Everything listed is covered by the r1.2.0 test suite or the real-terminal
  Tab checks in the guide's changelog. [R1]

## r1.0.0 — 2026-12-10

First version: a quick reference for `profile.ps1` r1.1.0 (see the guide's
changelog).

- Every command in the tables was run on the Windows 11 test VM in
  PowerShell 7.7.0 and Windows PowerShell 5.1.26100, with the results
  recorded in the guide's changelog, r1.1.0. Exceptions are listed under
  "Not verified" there (`open`, `admin`, `tail -f`). [R1]
- The Keys table was checked with `Get-PSReadLineKeyHandler -Bound` after
  loading the profile. All 19 keys listed are bound to the functions shown,
  in both editions. 5.1's PSReadLine 2.0.0 binds `Ctrl+U` to
  `BackwardKillLine` and 2.4.5 to `BackwardKillInput`; both delete to the
  start of the line. Accepting the gray suggestion with `Right`/`End` is from
  the PSReadLine documentation; prediction is off in 5.1. [R2]
- The Install commands are the guide's §5 and §6 commands, shortened (no
  dated backup). §5 and §6 themselves were run as written on the VM. [R1]

## References

- **[R1]** `powershell-profile-guide-CHANGELOG.md`, r1.0.0 and r1.1.0.
- **[R2]** PSReadLine key bindings:
  <https://learn.microsoft.com/powershell/module/psreadline/about/about_psreadline>
