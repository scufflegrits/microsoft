---
Title: Changelog — PowerShell Profile Cheat Sheet
Updated: 2026-12-12
Companion: powershell-profile-cheat-sheet
---

# Changelog — PowerShell Profile Cheat Sheet

Changes to `powershell-profile-cheat-sheet.md`, newest first. Sources are
collected in [References](#references).

## Unreleased

- The profile and installer now require PowerShell 7.4 or later. If upgrading
  from r1.4.0, remove `Documents\WindowsPowerShell\profile.ps1` only if it
  is this project's loader. Otherwise it would try to load the new profile
  in Windows PowerShell 5.1.
- Updates save both scripts in numbered `profile-backups` folders.
  `-Undo` reverses one update. `-Uninstall` restores the files from before
  the first active install and keeps the backups. Preview either with
  `-WhatIf`. Recovery stops when it detects an edit.
- **Upgrading from r1.4.0**. Keep your dated `*.bak` backups and
  `profile-install-*.json` receipts until you have checked for personal
  files you need. The new installer ignores them and any unreleased
  `*.profile-backup` copies. The first r2 update that changes a script
  saves the files it finds. Uninstall returns to those files, which may
  include r1. It cannot reconstruct the state before r1 was installed.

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
  start of the line. Accepting the grey suggestion with `Right`/`End` is from
  the PSReadLine documentation; prediction is off in 5.1. [R2]
- The Install commands are the guide's §5 and §6 commands, shortened (no
  dated backup). §5 and §6 themselves were run as written on the VM. [R1]

## References

- **[R1]** `powershell-profile-guide-CHANGELOG.md`, r1.0.0 and r1.1.0.
- **[R2]** PSReadLine key bindings:
  <https://learn.microsoft.com/powershell/module/psreadline/about/about_psreadline>
