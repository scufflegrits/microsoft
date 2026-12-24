---
Title: Changelog — PowerShell Profile Guide
Updated: 2026-12-21
Companion: powershell-profile-guide
---

# Changelog — PowerShell Profile Guide

Changes to `powershell-profile-guide.md`, `profile.ps1`, `Install-Profile.ps1`,
`tests/`, and `README.md`, newest first.
Each entry says what changed, the evidence, and what was not verified. Sources
are collected in [References](#references).

## Unreleased

- Fixed the prompt's branch in a repository that uses Git's reftable format:
  it showed `.invalid`, the stand-in reftable leaves in `.git\HEAD`. There
  the prompt now asks `git branch --show-current`, keeps `$LASTEXITCODE`, and
  shows nothing without `git`; that adds about 0.1 s per prompt in such a
  repository (median 95 ms of 30). Found on the lab host with Git 2.56.1. §12 also
  lists what branch detection doesn't handle (bare repositories, `GIT_DIR`).
- `tn` now uses the host name and port from `ssh -G`, so `Host *` defaults
  and `Match` blocks apply as they do for `ssh`; without `ssh` it reads the
  config as before.
- More `rm` tests: `-Confirm` is passed on, piped names together with typed
  names delete nothing, and brackets in a name are a wildcard, as in bash
  (`-LiteralPath` takes the exact name). The cheat sheet says so.
- §10 explains why cached completion scripts aren't hash-checked. A comment in
  `Install-Profile.ps1` explains that planning after an interrupted install
  uses the expected hashes, and that each write checks the disk first.
- These came from an outside review; the tests were written first, and the
  reftable and `tn` tests failed before the change.
- §13 now explains, in plain language, why your own settings belong in
  `profile.d\90-local.ps1` (updates replace `profile.ps1` but never touch
  your snippets; the file is per machine and not in git), how to create it
  from the example, and lists every `$Profile*` setting with its default.
  The README has a short "Your settings" section with the same steps, `h`
  lists the file in its Profile section, and the example file says updates
  keep it. A test checks that every setting the profile defines is in the §13
  table, and that the README section exists.
- Added prompt styles (§12): `$ProfilePromptStyle` chooses `classic` (the
  default, unchanged), `framework` (a two-line prompt in the layout and 256
  colors of a bash and zsh prompt), `minimal` or `off` (PowerShell's own), and
  `promptstyle` draws a sample of each or switches the session. Every style
  keeps the tab highlight, the folder report and PSReadLine's red ending;
  `framework` also sets `ExtraPromptLineCount` to 1. The Pester tests were
  written first and failed before the change. Tested on the Windows lab host
  (PowerShell 7.7.1, PSReadLine 2.4.5, Windows Terminal 1.25.3131.0) in a real
  Terminal tab from screenshots: each style with a venv, a branch, a failed
  program, and an unfinished line in red; for `framework`, `Ctrl+L`, the
  completion menu opening and closing, and a continued command. The box
  characters and `⎇` drew in Cascadia Mono. Each style rendered in 1 to 3 ms
  (median of 300). Not checked by eye: an elevated tab's red frame (covered by
  the tests). The command inventory, the setup checklist and the
  troubleshooting row for an unexpected prompt mention the styles.
- §9 `tabglow` now explains when to use `color` and when to use `tabglow`,
  that running `color` replaces a highlight, and how the highlight works: the
  tab changes only when `tabglow` runs or the prompt returns, so a bell or a
  running program never makes it glow.
- Added `tabglow`, which highlights the Windows Terminal tab in amber (cyan
  when `color` already chose that amber) until the prompt after the next
  command; `tabglow off` clears it. Settings in `profile.d\90-local.ps1` add
  the highlight after long commands (`$ProfileTabAlertSeconds`), only failed
  ones (`$ProfileTabAlertOnFailure`), while `sshcopyid` asks for a config name
  (`$ProfileTabAlertOnInput`), and a bell (`$ProfileTabAlertBell`); all are off
  by default, and unusable values fall back to off. `color` remembers its tab
  color so the highlight can restore it, and shares one OSC formatter with
  `tabglow`. Highlights are written by the prompt, only in Windows Terminal and
  not in VS Code's terminal, and never in nested prompts. The Pester tests
  were written first from the specification and failed before the change.
  Tested on the Windows lab host (PowerShell 7.7.1, PSReadLine 2.4.5, Windows
  Terminal 1.25.3131.0) in real Terminal tabs by reading screen pixels: the
  manual highlight and its clearing, long commands, an empty Enter clearing
  without reactivating, `Ctrl+C` during a command (history status `Stopped`,
  no highlight), native exit 1, a later successful command masking it,
  `Write-Error` and `throw`, history ids continuing after `Clear-History`, the
  cyan fallback, restoring a blue tab, nested prompts, and the `sshcopyid`
  question highlighted through a retry and restored by a real `Ctrl+C` with
  nothing written. With PSReadLine, `Ctrl+C` while typing and `Ctrl+L` run the
  prompt again and so clear a highlight. Claude Code 2.1.353 waiting at its
  folder question and at its input box left the tab unlit; the prompt after
  it exited glowed. Startup over 30 alternating fresh starts: median
  `$ProfileLoadMs` 199 to 203 ms (p95 213 to 219), dot-sourcing 264.3 to
  271.9 ms (p95 280.0 to 289.4); the prompt took 0.13 ms more per call with
  highlights off and 0.31 ms more with them on. Not verified: PowerShell
  7.6.x, how BEL shows in Terminal, light themes, split panes, unfocused
  windows and Starship.
- Removed `Powershell-Script-Guide.md`. Its content moved to the PowerShellAI
  repository (`reference/powershell-scripting-gotchas.md`), rechecked on the
  Windows lab host with Windows PowerShell 5.1 and PowerShell 7. Two claims
  were corrected there: quotes added by hand to a native argument work in 5.1
  and break only in 7, and `Start-Process -ArgumentList` fails to quote in
  both editions, not just 5.1. The guide's companion links now point to
  PowerShellAI.
- Added `puttysessions`, which lists PuTTY's saved sessions and, with
  `-Config`, prints matching `~/.ssh/config` Host entries without writing
  them. Tested on the Windows lab host with PuTTY 0.85 (signed by Simon
  Tatham): the MSI install and the standalone `putty.exe` both saved sessions,
  entered and saved through PuTTY's own window, to
  `HKCU\Software\SimonTatham\PuTTY\Sessions` with URL-encoded names, kept
  a typed `user@host` in `HostName`, wrote no files, and stored an accepted
  host key under `SshHostKeys`. Windows `puttygen.exe` refused command-line
  options ("PuTTYgen command line error"), so the `.ppk` note gives its menu
  steps. Not verified: portable PuTTY builds.
- Added `sysinfo`, a summary of the machine read from the registry and CIM
  without elevation or running other programs, ending with a hint for
  `sysinfo -Tools`, which adds Python, pip, uv, Git, Node.js, .NET SDK, gh and
  winget versions. `path` now shows each entry's `Scope` (Machine, User or
  Session) and repeats, and takes `-Machine` and `-User`. On the Windows lab
  host `sysinfo` took 0.2 to 0.6 seconds once CIM queries asked only for the
  fields used (all of `Win32_Processor` took about a second), and
  `sysinfo -Tools` 1.5 seconds. In a non-elevated Windows Terminal tab it
  showed the Terminal version and, inside a `uv` virtual environment, that
  environment's Python.
- Added `psmodules`, which lists installed modules for PowerShell 7 and
  Windows PowerShell 5.1 with version, number of versions, folder, which
  PowerShell loads them and the repository. On the Windows lab host it listed
  11 installed modules in under a second; `-BuiltIn` adds about a hundred more
  in about 4 seconds.
- Added `sshconfig`, which opens `~/.ssh/config` in `$env:EDITOR` (creating
  it if missing) after reporting an owner or permissions Windows OpenSSH would
  refuse, and lines `ssh -G` can't read. `-Check` only checks; `-Fix` repairs
  the permissions. `Edit-Profile` and `sshconfig` now share one editor helper.
  Tested on the Windows lab host in a non-elevated Windows Terminal tab: write
  access for Users made `ssh` stop with `Bad owner or permissions`, `-Check`
  named Users, and after `-Fix` `ssh` read the file again. Probes there showed
  that read, delete and change-permissions access for others are accepted,
  that Windows OpenSSH 9.5 reads a config with a byte-order mark (a code
  comment said otherwise and is corrected), and that it used private keys
  other users could read, so `sshkeys` doesn't warn about key permissions.
  Through pipes with no console, `ssh -G` waits forever after a config error,
  so the syntax check sends its output to files.
- Added a §9 note on history across tabs. Tested in PowerShell 7.7.1 with two
  live Windows Terminal tabs on the Windows lab host: after tab A ran a
  command, the Up arrow in tab B, opened earlier, recalled B's own command,
  while `Ctrl+R` found and ran A's. Not verified: Windows PowerShell 5.1.
- `sshcopyid` was tested live, from a Windows Terminal tab in PowerShell 7.7.1,
  against RHEL 8.10 (OpenSSH 8.0) and RHEL 10.2 (OpenSSH 9.9), both with
  SELinux enforcing, and Debian 13 (OpenSSH 10.0, `sh` is dash, no
  `restorecon`). On each: the key prompts, the key-only login check and the new
  `Host` entry worked; a second run changed nothing; a key added to an
  `authorized_keys` without a final newline left the previous line intact; and
  for a new user without `~/.ssh` it created the folder with mode 700 and the
  file with 600, labeled `ssh_home_t` on RHEL. Each server's `authorized_keys`
  was restored and checked against its starting hash, and the test user was
  removed. Not verified: login shells other than bash. Windows PowerShell 5.1
  isn't tested because the profile needs PowerShell 7.6 or later.

## r2.4.5 — 2026-12-21

- Added `sshcopyid` (and the alias `ssh-copy-id`), which copies a public key to
  Linux or other Unix servers, checks a key-only login, then offers a `Host`
  entry for `~/.ssh/config`. Existing entries are reported, never changed, and
  an entry that an earlier `Host *` would override isn't written. Added
  `sshkeys`, and a new help topic, `sshhelp` (`h ssh`), which now holds the
  `ssh, scp, sftp` Tab completion row. `Get-SshConfigHost` also returns each
  host's `IdentityFile` lines.
- The Windows lab host on PowerShell 7.7.1 passed all 415 tests with no skips or
  analyzer findings. Live, from a Windows Terminal tab to a RHEL 9.8 lab VM with
  SELinux enforcing: `sshcopyid` took the key choice, the new host key and the
  password at their prompts, added the key, checked a key-only login, and wrote a
  `Host` entry that `ssh NAME` then used. A second run reported the key and the
  entry as already there and wrote nothing. The command sent to the server was
  also checked from Windows PowerShell 5.1. Not verified: a server without
  `~/.ssh` yet, and login shells other than bash.

## r2.4.4 — 2026-12-20

- `title` alone asks for the new name and uses the answer exactly as typed, so
  names can contain `;`, `&`, `#`, parentheses and quotes. A script that calls
  `title` is never asked. Help, §9 notes and troubleshooting (§18) explain why
  `title a;b` runs `b`, and mention Terminal's Rename Tab.
- The Windows lab host on PowerShell 7.7.1 passed all 388 tests with no skips or
  analyzer findings. In a live Windows Terminal tab, answers typed at the question,
  `al;kjdf;lajfdl;ajsdf;` and `TESTING !@#$%^&*()`, became the tab's exact name,
  and Enter kept it.

## r2.4.3 — 2026-12-20

- Moved the `color` help from `syshelp` to `termhelp`, and added `h color` to the
  main help page.
- Added `title`, which names the current tab. `title web01; color red` sets the
  name and color together. `termhelp` and `h title` show how.
- Comments in `profile.ps1`, `profile-completion.ps1` and `Install-Profile.ps1`
  explain choices that reviewers had asked about.
- The Windows lab host on PowerShell 7.7.1 passed all 386 tests with no skips or
  analyzer findings. In a live Windows Terminal tab, `title` renamed the tab, kept
  the name after a program changed it, and `title reset` restored it.

## r2.4.2 — 2026-12-20

- Help lists every color name and full look. Try `h color`.
- Added `color` and tab progress to the setup checks (§17), and `color` to
  troubleshooting (§18).
- The Windows lab host on PowerShell 7.7.1 passed all 380 tests with no skips or
  analyzer findings.

## r2.4.1 — 2026-12-20

- Added the full looks `color matrix`, `color amber` and `color c64`.
- `Write-Progress` bars also show on the Windows Terminal tab and taskbar button.
- The Windows lab host on PowerShell 7.7.1 passed all 379 tests with no skips or
  analyzer findings. In a live Windows Terminal 1.25 window there, Terminal
  reported every color of each look as set, and the original colors after
  `color reset`. The tab's progress ring appeared, and cleared at the next prompt
  after a command that finished and one that failed. The taskbar button and
  Ctrl+C were not checked.

## r2.4.0 — 2026-12-19

- Added `color`, which colors the current Windows Terminal tab for the session.
  It takes a name, a hex color or `reset`, and Tab completes the names.
  `color quake` also changes the pane's text, background, cursor and selection
  colors. `color reset` restores them.
- The Windows lab host on PowerShell 7.7.1 passed all 373 tests with no skips or
  analyzer findings. In a live Windows Terminal 1.25 window there, `color blue`,
  `color quake`, a hex color and `color reset` changed the tab as expected, and a
  color set with `wt --tabColor` took precedence. Terminal reported every
  `color quake` color as set, and the original colors after `color reset`.
  Terminal 1.24, split tabs and colors picked from the right-click menu were
  checked only in Terminal's source code.

## r2.3.1 — 2026-12-18

- `rm a b` deletes both. It used to fail unless the names were separated by
  commas. An unknown option, such as `-Exlude`, still deletes nothing.
- `tn` and SSH host completion read `HostName`, `Port` and `User` without quotes
  and trailing comments. `Port 2222 # bastion` made `tn` fail.
- The Windows lab host on PowerShell 7.7.1 passed all 359 tests with no skips or
  analyzer findings. `rm` was also checked in a live terminal.

## r2.3.0 — 2026-12-18

- Added `installdeps CommandNotFound`, which installs Microsoft's WinGet Command
  Not Found module. Missing commands then get a `winget install` suggestion. The
  profile loads it on another thread. `installdeps` checks the signature of every
  code file but not the module's catalog.
- The profile tests no longer load modules that `installdeps` put on the PC. With
  CompletionPredictor installed, four Tab completion tests failed. Tab completion
  itself worked.
- The Windows lab host on PowerShell 7.7.1 passed all 336 tests with no skips or
  analyzer findings. Live terminals there on 7.7.1 and 7.6.11 showed the hint for
  `jq`. Median startup in a terminal, against r2.2.0, was 289 ms and 284 ms
  without the module, and 311 ms and 292 ms with it. Skipping the load when
  `$PROFILE` imports the module was tested with a stand-in module, not with
  PowerToys.

## r2.2.0 — 2026-12-18

- Added `psdefault`, which shows or changes whether `powershell` starts 5.1 or 7
  at a PowerShell 7 prompt. It is off by default and remembered per machine.
- Added `installdeps`, which installs Microsoft's CompletionPredictor module.
  When it is installed, the profile suggests parameters and paths as you type.
  It doesn't suggest command names; Tab completes those.
- The Windows lab host on PowerShell 7.7.1 passed all 322 tests with no skips or
  analyzer findings. In a live terminal there, `installdeps` installed the
  module and `Get-Process -Na` suggested `-Name`. Median startup in a terminal
  was 187 ms for r2.1.2, 197 ms for this version and, in a separate run, 242 ms
  with the module. Syncing the module through OneDrive remains unverified.

## r2.1.2 — 2026-12-18

- The installer refuses a junction, symbolic link or unknown reparse point at
  `Documents\PowerShell`, and an install also refuses one at `profile.d`.
  Before, writes could follow such a link out of the Documents folder.
- A broken snippet no longer ends the load when the caller sets
  `$WarningPreference = 'Stop'`. A stop through `$ProfileFailFast` removes the
  helper variables and clears `$ProfileLoadMs`.
- `open` passes URIs without `//`, such as `mailto:` and `ms-settings:`, to
  their handlers. PowerShell drive and provider paths still open as paths.
- `-WhatIf` lists the completion cache step. Folders named `*.ps1` in
  `profile.d` or the completion cache are ignored. Help for `git switch`
  mentions remote branches.
- The installer warns when the r1 loader for Windows PowerShell 5.1 is still in
  `Documents\WindowsPowerShell`, where it makes `powershell` report a
  `#requires` error. It prints a rename command and leaves the file alone.
- Documented that the installer runs local snippets to find completion tools.
- Tests fail when a child process exits with an error. The process tests use a
  unique name and wait for the process instead of a fixed time. The job test
  reports jobs that don't start.
- The analyzer and the parse checks find scripts by themselves instead of using
  a fixed list, and the runner prints the files it analyzed. The SSH wrapper
  copies every script in this folder.
- The Windows lab host on PowerShell 7.7.1 passed 304 tests with four skips and
  no analyzer findings. The installer recovered from 151 kills and 20 races of
  five installers. Forty fresh starts each of the old and new profile had
  medians of 220 ms and 222 ms. Windows CI on 7.6.11 passed 294 tests with three
  skips before the loader warning and the script discovery were added. Recovery
  with OneDrive itself remains unverified.

## r2.1.1 — 2026-12-16

- Preserved completed installer steps in the console report when a later
  step fails under `pwsh -File`. Added coverage for stopping on the first
  snippet error with `$ProfileFailFast`.
- Enabled list view for PSReadLine history predictions where supported.
- Used portable recursive copying in the Windows test wrapper.
- Fixed first Tab after a space and preserved absolute cursor positions.
  Refresh now scopes helpers using parsed declarations and recognizes more
  registration forms. SSH completion skips invalid multiword aliases and
  prefers literal bracketed paths. Added regression tests for these cases,
  shell state and failed cache loads. Installed-tool tests skip missing tools.

- Bound Tab to PSReadLine's Bash-style `Complete` function, which fills an
  unambiguous prefix before listing matches. Ctrl+Spacebar opens the selectable
  completion menu directly. An interactive PTY check on the Windows lab host completed
  `install-` on the first Tab and showed both matching files on the second.
  The Windows suite passed all 262 tests with no analyzer findings.
- Raised the test runner's minimum Pester version to 6.3.0, matching CI and
  the reference VM. The guide, cheat sheet, project instructions, and VM
  wrapper now state the same requirement. Pester 5 is no longer supported by
  the runner.
- Hardened portability and shell safety checks: T40 skips only symbolic-link
  cases when the host cannot create them; the SSH runner rejects unsupported
  verbosity values; and `path` suppresses access errors for inaccessible
  entries. History prediction tests now assert the profile's request without
  requiring a non-interactive console to enable prediction.
- Windows verification on the Windows lab host with PowerShell 7.7.1, Pester 6.3.0 and
  PSScriptAnalyzer 1.25.0 passed 262 tests with no skips or analyzer findings.
  Pester 5.9.2 was not tested; acquiring it from the VM's package source
  returned `Not Found`.
- Extended syntax checks to the test runner, installer stress script and
  analyzer settings. Failures identify the file, line and column.
- The test runner now fails when Pester discovers zero tests. An
  all-skipped suite still succeeds if no other check fails.
- Fixed JUnit output when the caller’s directory or a report folder
  contains brackets. Relative paths still start at the caller’s location.
- Added R1–R12 to exercise the runner in disposable processes, including
  exit codes, analyzer failures, report handling and PSReadLine isolation.
- Added a [review and release checklist](powershell-profile-guide.md#review-and-release-records)
  to §16 and checked it against the r2.1.0 release records.
- Documented the optional local PowerShellAI review. The existing CI
  workflows and required analyzer settings stay unchanged.
- Windows verification on PowerShell 7.6.10 and 7.7.1 passed the same 260
  tests on each engine with no skips or analyzer findings. A malformed
  stress script failed the new check. These earlier checks preceded the
  completion fixes. Before the version bump, Windows CI on PowerShell
  7.6.10 passed 275 tests with three skips and no analyzer findings.
  The Windows lab covered the missing WSL, Starship and uv cases.

## r2.1.0 — 2026-12-12

- **Interactive `h` now opens profile help.** Try `h git`, `h grep` or
  `h -Plain`. Use `$ProfileHelpWidth` to override automatic layout.
  `h 5` searches for 5 and `h -Count 5` gives a parameter error.
  Use `history -Count 5` for the last five commands or `history 5` for
  entry 5. To keep the old shortcut, add `Set-Alias h Get-History` to
  `profile.d\90-local.ps1` and use `aliashelp` for the menu.

- **PowerShell 7.6 or later is required.** Microsoft's support for 7.4 and 7.5
  ended on 2026-11-10. On those versions, update PowerShell first; the
  installer refuses to run and changes nothing. If you update the profile
  while an older PowerShell 7 is still installed, that one starts with an
  error instead of the profile. `profile-r2.0.1` is the last release for 7.4
  and 7.5.
- **The prompt always has a space before `>` or `#`**: `~\src >`, not
  `~\src>`. Fonts with ligatures, such as JetBrains Mono, could still join the
  ending to the path, for example `C##` in an elevated prompt.
- **An elevated prompt keeps its `#` while you type.** PSReadLine redrew it as
  `>` whenever the command was unfinished or had a syntax error, so in the
  home folder `~#` turned into the `~>` arrow.
- **A command that continues on the next line shows `> `**, like bash, instead
  of `>>`, which those fonts also join. A `profile.d` snippet can change it.
- **Two installers can no longer change the same folder from different
  sessions**, such as SSH and the desktop. The second one stops and changes
  nothing.
- **An interrupted install can be finished or undone after OneDrive has synced
  its files.** The installer took such cloud files for links and refused to
  run.
- The installer refuses unknown kinds of links in its backup folder and
  temporary files. It could write through them or delete them before.
- `-Undo -WhatIf` and `-Uninstall -WhatIf` say "already restored" for a file
  that needs no change, instead of "would already restored".

### Verified

- The release candidate passed all 245 tests on Windows 11 with PowerShell
  7.7.1. On PowerShell 7.6.10, CI passed 242 and skipped three because
  the runner lacked a WSL distribution, Starship and uv. PSScriptAnalyzer
  reported no findings in either run.
- Checked help at 60, 80 and 120 columns and inspected the borders in
  Windows Terminal with JetBrains Mono. At 80 columns, use
  `(h | grep git).Line` to keep the right border on the same line.

- The final installer stress run covered 151 forced interruptions and
  20 five-process races with no failures. Cross-session checks covered
  both SSH and desktop lock holders.
- Tested Windows Cloud Files placeholders in a disposable sync root.
  Recovery worked with locally available files. The installer stopped
  safely when required files were online-only.

### Not verified

- A signed-in OneDrive account, on-demand downloads, redirected Documents
  and synchronization during writes were outside the test setup.
- The prompt checks covered PSReadLine redraws and a local continuation
  override. The JetBrains Mono screenshot did not capture a continued line.

## r2.0.1 — 2026-12-12

- **The installer's report is back when it runs with `pwsh -File`.** In
  r2.0.0, `-Undo` and its preview printed nothing that way, and an install
  printed only its last line. The work itself was done. Running
  `.\Install-Profile.ps1` at a prompt was not affected.
- **`-Undo -WhatIf` and `-Uninstall -WhatIf` say "nothing to undo" or
  "nothing to restore"** when all they would do is discard an unused backup
  folder, as the real run does.
- With `pwsh -File`, a run that fails still prints its warning and exits 1,
  but may not list the steps it finished before the failure.

### Verified

- PowerShell 7.7.1 on Windows 11 passed all 201 tests with zero analyzer
  findings. The new tests for both fixes failed against r2.0.0 first.
- The Windows CI run on PowerShell 7.6.10 passed 198 tests with zero
  analyzer findings. Three tests were skipped, as for r2.0.0.

### Not verified

The r2.0.0 gaps remain. The fixes were not rerun on PowerShell 7.4.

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

## r1.4.0 — 2026-12-11

Linux habits at the prompt (`cd` lists, `rm -rf` works), an uninstall that
protects your edits, and Tab completion that leaves the session alone.

### Changed behavior

- **`cd`, `..`, and `...` list the folder they enter** when typed at the
  prompt (`Enter-Location` and `Show-ProfileLocation`). Scripts and functions
  that use them stay quiet. `$ProfileCdList = $false` turns it off.
- **`rm` is a function** that takes GNU-style `-r`, `-f`, `-rf`, and `-fr` as
  well as `Remove-Item`'s usual parameters. Without those flags it behaves as
  plain `Remove-Item`, asking before deleting a non-empty folder. The
  built-in `rm` alias is removed for that; `del`, `ri`, `erase`, `rd`, and
  `rmdir` are unchanged.
- **Uninstall uses receipts.** Each install or update that changes a script
  writes `profile-install-NNNNNNNNNN.json` beside the profile, with the
  installed hashes and backup names. `-Uninstall` undoes the latest one. It
  restores a backup even if the installed file was deleted, and stops before
  changing anything if you edited a managed file. Without a receipt (an
  installation by r1.3.0 or earlier), it only restores missing files from
  their dated backups and leaves existing files alone.
- **Completion cache:** at startup, only cached scripts for tools in
  `$ProfileCompletionTools` are registered, after the `profile.d` snippets
  have run.

### Added

- `mcd`, an alias for `mkcd`.
- `$ProfileFailFast = $true` stops loading at the first `profile.d` snippet
  that fails. The installer sets it while building the completion cache.
- **Keeping your own profile:** §5 shows how to load this profile from an
  existing one instead of replacing it.
- `Invoke-Tests.ps1 -RequireAnalyzer` fails the run if PSScriptAnalyzer is
  missing, instead of skipping lint with a warning. CI and `run-on-vm.sh`
  use it.
- **CI:** `repository-checks.yml` checks the relative links in every Markdown
  file and runs `bash -n` and ShellCheck on the shell scripts.
- **Diagrams:** the README shows what the installer puts in place and what a
  session loads. §16 shows what runs each test and check.
- The repository has a license: [MIT](../LICENSE).

### Fixed

- **`profile.d` snippets:** one that throws or doesn't parse gives a warning
  with its filename, and later snippets still load.
- **Installer:** existing `profile.d\*.example` files are kept, including
  your notes in them; before, an update overwrote them. A script that is
  already current still has its Mark of the Web removed (`would unblock`
  with `-WhatIf`). Declining a backup stops the installation. Two runs for
  the same Documents folder can't overlap.
- **`Update-ProfileCompletion -WhatIf`** runs no generator and changes no
  files. It reports `would cache` or `would remove stale cache`.
- **Tab completion** no longer changes `$LASTEXITCODE`, which the prompt
  shows. The git completer asks for remotes and branches only for
  subcommands that take them, and a missing program gives no error.
- **Running the tests from your own prompt** no longer changes that session.
  Before, `Invoke-Tests.ps1` loaded the profile into it and left PSReadLine's
  history pointing at a deleted test folder. It now starts a fresh process
  when the session is interactive.
- **Docs:** §4 said that cached completion scripts aren't registered under
  `AllSigned`. They are; the first Tab for each tool is refused, and that tool
  completes file names for the rest of the session. §4, §18, and the cheat
  sheet no longer suggest `Update-ProfileCompletion` for this, which writes
  another unsigned script.
- **Docs:** the profile's prompt is described as the main prompt rather than
  a fallback for Starship, which stays in the repository only as a source of
  ideas. `Powershell-Script-Guide.md` (r1.6.1) says that its examples come
  from a backup script that isn't in this repository.

### Verified

- **win11lab** (PowerShell 7.7.1, Windows PowerShell 5.1.26100.10248,
  Pester 6.3.0, PSScriptAnalyzer 1.25.0): all 151 tests passed in each
  edition, with 0 analyzer findings, at this version.
- **Interactive sessions** on win11lab, in both editions: `cd`, `..`, `...`, `mcd`,
  and `rm -rf` typed at the prompt; `Invoke-Tests.ps1` run from the prompt left
  the history path and `PROFILE_COMPLETION_CACHE` unchanged.
- **`AllSigned`:** set for a test process after the profile had loaded. The
  unsigned cached script was refused on the first Tab and not tried again.
- **Diagrams:** rendered with Mermaid 12.3.0, under ELK and dagre, on light
  and dark backgrounds, with no crossings.

### Not verified

- Two installer runs at the same time, and declining a backup.
- `-Uninstall` on win11lab's real installation (the tests use scratch
  Documents folders).
- The diagrams as GitHub itself draws them.

## r1.3.0 — 2026-12-11

A richer fallback prompt, safer installer updates, test reports, and Windows
CI. Guide §12 (the prompt) and §16 (tests, CI, reports) changed the most.

### Added

- **Prompt** (`profile.ps1` section 2.11), ideas borrowed from Starship's
  modules, without starting a process on each prompt:
  - The Git branch, from `.git\HEAD` (worktrees, submodules, and a detached
    HEAD included), also available as `Get-PromptGitBranch`.
  - How long the last command took, from 2 seconds.
  - A failed native program's exit code.
  - An active Python virtual environment, first; the profile sets
    `VIRTUAL_ENV_DISABLE_PROMPT` so `Activate.ps1` doesn't add it again.
  - The number of running background jobs.
  - `$ProfilePromptPathDepth`, off by default, to show only the last folders
    of a long path.
  - Inside Windows Terminal, the current folder (OSC 9;9), so Duplicate tab
    and Duplicate pane open there.
  - `$ProfileIsAdmin`, elevation checked once at load.
- **Tests:** `Invoke-Tests.ps1 -ReportPath` and `run-on-vm.sh`
  `PROFILE_TEST_REPORT_DIR` write one JUnit XML report per edition.
- **CI:** `.github/workflows/powershell-tests.yml` runs the suite in both
  editions on GitHub's Windows runners for every change to `powershell\`.
- **`profile-completion.ps1`:** the Tab completion section moved out of
  `profile.ps1`; the installer places it beside the shared profile, and
  generated completers still load on first Tab (timings below).

### Fixed

- **Installer:** an update that failed partway left a half-updated set that
  a retry backed up, so `-Uninstall` restored the old profile with the new
  completion script. The installer now puts the previous files back before
  reporting the error. It also backs up the shared scripts and loader
  together for completion-only updates, a failed cache refresh keeps the
  working script, and failed tools are named.
- **Test runner:** a Pester run that returned no result (for example, an
  unwritable report) exited 0; it now fails. The exit code is capped at 255
  so 256 failures can't reach ssh as 0.
- **Prompt:** in ligature fonts such as JetBrains Mono, the home folder's
  `~>` showed as an arrow; a space now separates such pairs. Only the home
  directory and its children are abbreviated to `~`.
- **SSH host completion:** quoted include paths with spaces; repeated
  aliases share one record, so `tn` can use a hostname and port from
  separate files.
- **Commands:** `export` checks every assignment before changing the
  environment; `flushdns` reports success only when the cache clear
  succeeds; `open` treats paths literally (brackets); pipeline `grep`
  streams; `mkcd` handles bracketed names; `Edit-Profile` honors editor
  arguments and quoted paths; `du` sorts by bytes before rounding.
- **Completion:** pip restores its protocol environment variables and winget
  the console encodings after Tab.
- **Docs:** the README lists the installed paths, and the installed scripts
  explain loading, cache refresh, and local overrides.

### Verified

- **win11lab** (PowerShell 7.7.1, Windows PowerShell 5.1.26100.10248,
  Pester 6.3.0, PSScriptAnalyzer 1.25.0): all 133 tests passed in each
  edition, with 0 analyzer findings, at this version.
- **GitHub Actions** (windows-latest; PowerShell 7.6.10, Windows PowerShell
  5.1.26100.33822): 130 tests passed and 3 skipped (no WSL distribution,
  starship, or uv on the runner) in each edition, 0 analyzer findings, at
  commit `9bbd394`.
- **Prompt tests** cover both `>` and `#` by setting `$ProfileIsAdmin`. The
  non-elevated prompt also passed in the VM's desktop session.
- **Git branch** matched `git branch --show-current` and `git rev-parse
  --short=7` on the VM for a repository, a worktree, and a detached HEAD.
- **Prompt cost** on the VM: about 2.5 ms per render in PowerShell 7 and
  5 ms in 5.1 three folders deep in a repository, 2 to 3 ms outside one.
- **Windows Terminal** on the VM's desktop: Duplicate tab (`Ctrl+Shift+D`)
  opened in the reported folder in both editions; Duplicate pane did too in
  PowerShell 7; with JetBrains Mono the home prompt shows `~ >` without an
  arrow.
- **Virtual environment:** a real `python -m venv` `Activate.ps1` showed the
  name once in both editions, and `deactivate` kept the profile's prompt.
- **Installer rollback:** the failure, retry, and one `-Uninstall` restored
  every file's original hash in both editions; before the fix, it restored
  the new completion script.
- **At commit `26e3c53`** (before this release's prompt work), win11lab
  passed all 112 tests in each of PowerShell 7.7.0 and 5.1.26100.10248.

### Not verified

- The installer being killed partway through an update (only a failed file
  copy is tested).
- Duplicate pane in Windows PowerShell 5.1, and any terminal other than
  Windows Terminal for the folder report.
- Ligature fonts other than JetBrains Mono.
- Path depth on a real network share (only `\\localhost\C$` was tried).
- A `uv venv` environment's activate script (only `python -m venv`).

- **Startup:** r1.3.0 recorded 191–232 ms (7.7.1) and 248–269 ms (5.1) in
  `$ProfileLoadMs`, interactive sessions over `ssh -tt`, three each.
  Dot-sourced into a fresh `-NoProfile` session over `ssh -tt`, five runs
  each, the medians were 141, 144, and 150 ms in PowerShell 7 and 259, 271,
  and 277 ms in 5.1 for `fecf449` (r1.2.0 as imported), `082a048` (before
  the prompt work), and r1.3.0. Whole-session `Measure-Command` inside an SSH
  session: 497 ms without profiles and 973 ms with them (7), 412 and 957 ms
  (5.1), medians of five. The guide's earlier 250 and 630 ms came from a
  setup that also loaded Starship and wasn't recorded in detail.

### Completion split timings

Moved the interactive Tab completion section into `profile-completion.ps1`.
The installer places it beside the shared profile. Generated completers still
load on first Tab.

Median milliseconds on win11lab across nine fresh processes per edition and
layout, with PSReadLine imported before timing and three cached tools:

| Edition | Completion inline | Completion split | Whole profile inline | Whole profile split |
| --- | ---: | ---: | ---: | ---: |
| PowerShell 7.7.0 | 21.6 | 36.8 | 184.7 | 194.1 |
| Windows PowerShell 5.1 | 33.9 | 46.9 | 255.7 | 264.4 |

A stopwatch around the completion section includes opening the companion
script in the split layout. The whole-profile timer surrounds dot-sourcing
the profile, including parsing. Both timers exclude shell launch, PSReadLine
import, prompt rendering, and first Tab.

## r1.2.0 — 2026-12-10

Five improvements, made at the user's request: a test suite, an installer,
Tab completion, tests of the GUI-only commands' logic plus the symlink route,
and smaller additions (version stamp, `profile.d` example, history
ignore-space, signing, cross-links). Guide sections §10 (Tab completion) and
§16 (Test the profile) are new; old §10–§16 are now §11–§15 and §17–§18.

### Added

- **`profile.ps1`:**
  - `$ProfileVersion`.
  - Leading-space history exclusion (section 2.2).
  - Section 2.9, Tab completion: `Get-SshConfigHost`; host completion for
    ssh/scp/sftp/tn/Test-NetConnection/PowerShell SSH remoting; a git
    completer (also for gsw/gpu/gpl/gb/gd/glog); pkill/pgrep;
    `Get-WslDistribution` and wsl; pip; winget; dotnet;
    `Update-ProfileCompletion`, `Register-ProfileCachedCompletion`, and a
    shared load-on-first-Tab stand-in.
  - `tn` accepts ssh config aliases and defaults the port.
  - `profile.d` loads only exact `.ps1` files.
- **`Install-Profile.ps1`**: install/update/`-Uninstall` with dated backups,
  Mark-of-the-Web removal, the `profile.d` example, the 5.1 loader (now
  relative to its own folder: `Split-Path -Parent $PSScriptRoot`), and the
  completion cache.
- **`tests/`**: `Profile.Tests.ps1`, `Install-Profile.Tests.ps1`,
  `Invoke-Tests.ps1`, `PSScriptAnalyzerSettings.psd1`, `run-on-vm.sh`.
- **`profile.d/90-local.ps1.example`**.
- **Guide:**
  - §4: Signing the profile (AllSigned).
  - §5: rewritten around the installer, with "Installing by hand".
  - §6: the new loader.
  - §8: Keeping a line out of history.
  - §10: Tab completion.
  - §13: the example file and the `.ps1` extension check.
  - §14: new timings.
  - §15: symlink results.
  - §16: Test the profile.
  - §1: two new mapping rows; new checks in §17; new rows in §18.
  - Front matter: `Reference build`, `Topics`.

### Fixed

- **`touch a, b`** (one array argument) failed with "Cannot find path"; the
  arguments are now unrolled. Found by the new tests.
- **`grep` in pipeline mode** now trims trailing spaces. 5.1 pads formatted
  lines to the window width, so an anchored pattern such as `'log$'` missed.
- **Completers broke on an empty word.** With the cursor after a space
  (`git switch <Tab>`), the cursor lies past the command's extent, and the
  substring threw; PowerShell then offered file names.
  `Get-ProfileCompletionLine` handles it for every completer.

### Verified

On the Windows 11 test VM (7.7.0 and 5.1.26100). This session installed
on it: Pester 6.3.0 and PSScriptAnalyzer 1.25.0 (in
`C:\Program Files\WindowsPowerShell\Modules`), GitHub CLI 2.106.1 (WinGet),
WSL 3.0.5.0 (the GitHub-release MSI, after enabling the two Windows features
and rebooting), and an Alpine 3.25.0 distribution imported as
`alpine-test`.

- **Test suite:** 103 tests in each edition. Final run: everything passes in
  both, and PSScriptAnalyzer reports 0 findings. Getting there found the three
  bugs above, plus the gh, `$ErrorActionPreference`, `ErrorAction`, and
  `.Address` issues below.
- **Tab in a real terminal** (`ssh -tt`, both editions): `gh rep`,
  `starship comp`, and `git sw` completed to `gh repo`, `starship completions`, and `git switch`. gh's stderr status line didn't appear on
  screen.
- **gh's cached script in 5.1:** the second Tab failed (`__gh_debug`, then
  `__gh_escapeStringWithSpecialChars` not recognized) until
  `Update-ProfileCompletion` rewrote top-level `function`/`filter` as
  `global:`. Under `$ErrorActionPreference = 'Stop'` (set script-wide in an
  early `Invoke-Tests.ps1`), 5.1 returned no gh completions at all; with
  `Continue` it works. Documented in §10.
- **pip:** `pip completion --powershell` overrides `TabExpansion`, so it was
  replaced by a `PIP_AUTO_COMPLETE` completer; `pip ins` offers `install inspect`. winget: `winget ins` offers `install`.
- **WSL:** `wsl --install --no-distribution` and the WinGet `Microsoft.WSL`
  package both failed over SSH (no interactive session: 0x80070002, then
  0x80073d19). The MSI from the GitHub release installed. The imported
  distro's registry entry has the layout `Get-WslDistribution` reads, and
  `wsl -d al<Tab>` completes `alpine-test` (test suite).
- **Startup time** (`ssh -tt`, three runs each): r1.1.0 was 95–130 ms. The
  first completion section, which used `Get-ExecutionPolicy` plus one
  `GetNewClosure()` per cached tool, took 210–218 ms (7) and 251–281 ms
  (5.1). A section-by-section timing showed the cache block costing the
  most. With the shared stand-in and no policy check: 142–145 ms (7) and
  187–207 ms (5.1).
- **Signing:** done with a self-signed code-signing certificate in
  `Cert:\LocalMachine\My`, trusted in LocalMachine Root and TrustedPublisher,
  and removed afterwards. Creating it in `CurrentUser\My` over SSH failed
  with `NTE_PERM`.
  - A signed profile loaded under `-ExecutionPolicy AllSigned` in both
    editions, and the file stayed ASCII.
  - After appending a line, the status was `NotSigned` and the file was
    refused.
  - In 5.1, a signed loader plus a signed profile loaded fully (369 ms). An
    unsigned `profile.d` snippet was refused with the rest still loading,
    and loaded once signed.
  - With a signed profile and an unsigned cache, `gh <Tab>` returned
    nothing, printed nothing, and the git completer still worked.
  - PowerShell 7.7.0 from the Microsoft Store under `AllSigned` failed to
    load its own `.ps1xml` files from `WindowsApps`, so PSReadLine format
    data and `Get-ExecutionPolicy` were unavailable.
- **Symlink** (elevated SSH session, both editions): `$ProfileSource` and
  `$PSScriptRoot` are the link's path, and `profile.d` is read next to the
  link. A Mark of the Web on the target still blocks the profile.
- **Installer:** all `Install-Profile.Tests.ps1` cases. The real 5.1
  `powershell.exe` loaded the profile through the new loader from a scratch
  Documents folder.
- **Cited pages:** winget and dotnet completion docs, pip command
  completion, Pester, PSScriptAnalyzer, about_Signing,
  Register-ArgumentCompleter, TabExpansion2, and ssh_config(5) all loaded on
  2026-12-10. The winget and dotnet snippets match the published ones; the
  winget one differs only in variable names. ssh_config(5) states the
  first-value rule and documents `Include`. [R9]

### Not verified

- `open` and `admin` against a real GUI, and `tail -f` on a growing file.
  Pester mocks check that they call the right command with the right
  arguments.
- `kubectl`, `helm`, `docker`, `rustup`, and `dotnet` completion (not
  installed on the VM). Their commands come from each tool's documentation.
- PowerShell 7 from the MSI under `AllSigned`.
- OneDrive-redirected Documents with the new loader. It's relative to its
  own folder by design.

## r1.1.0 — 2026-12-10

`profile.ps1` gains 29 commands in four new sections (2.5–2.8), chosen from
community profiles at the user's request. The old sections 2.5–2.7 are now
2.9–2.11. New companion files: `README.md` (credits) and
`powershell-profile-cheat-sheet.md`.

### Added

- **`profile.ps1` 2.5 Files and search:** `grep`, `ff`, `lt`, `head`,
  `tail`, `wc`, `du`, `open`. **2.6 System:** `df`, `uptime`, `pgrep`,
  `pkill`, `env`, `path`, `export`, `admin`. **2.7 Network and history:**
  `ports`, `ipa`, `tn`, `flushdns`, `hist`. **2.8 Git:** `gs`, `ga`, `gd`,
  `gb`, `gsw`, `glog`, `gpl`, `gpu`.
- **Guide §9:** a table of every command; "Choosing names that don't clash"
  (command precedence, the built-in alias table, how to check a name); and
  notes on `grep`, `pkill`, `df`, `admin`, `hist`, and 5.1's
  `NativeCommandError` wrapping. [R7]
- **Guide §8:** 5.1 and 7 share `ConsoleHost_history.txt`.
- **Guide §15:** a check that the new functions resolve and `gl` is still
  `Get-Location`.
- **README.md:** credits for where each idea came from. The
  mikemaccana/powershell-profile and CrazyWolf13/unix-pwsh credits are
  checked against their READMEs, read on 2026-12-10. [R8]

### Verified

On the same VM, in PowerShell 7.7.0 and 5.1.26100, with the profile
dot-sourced after `Import-Module PSReadLine`, in a scratch folder and a
scratch git repository:

- **Names are free.** `Get-Command` in `-NoProfile` sessions of both
  editions: none of the 29 names existed. `gl`, `gp`, `gc`, `gm`, `gcm`, and
  `gsv` are ReadOnly aliases (AllScope too in 5.1), `gcb`/`h`/`r` are plain
  aliases, and `sudo` is `C:\WINDOWS\system32\sudo.exe`. After loading the
  profile, all 29 resolve as `Function`.
- **`grep`:** file mode, `-s`, `-v`, `-r` (found `sub\c.txt`), and pipeline
  mode (`Get-ChildItem | grep log`, `Get-Process | grep 'pwsh|powershell'`)
  gave the expected lines. `-v`, `-r`, and `-s` didn't conflict with
  common parameters.
- **`ff`, `lt`, `head`/`tail`** (file and pipeline, `-n`), **`wc`** (two
  files: 25/75/316 and 3/5/20; pipeline), **`du`** (a 3 MB file in `big`
  sorted first): all correct.
- **`df`, `uptime`, `pgrep sshd`, `env` (44 variables), `path`, `ports`
  (sshd on 22, System on 445), `ipa`, `tn 127.0.0.1 22` (`True`),
  `flushdns`:** all correct.
- **`pkill`:** with Notepad started, `pkill notepad -WhatIf` printed the
  `What if:` line, and `pkill notepad -Confirm:$false` stopped it.
- **`export FOO=bar BAZ="a b" X=1=2`** set `bar`, `a b`, and `1=2`.
- **`hist`:** in real-terminal sessions (`ssh -tt`) of both editions,
  `hist zzmarker` found the marker commands from both editions, and no
  longer lists its own `hist` lines.
- **Git:** `ga`, `gs`, `glog` after a commit, `gsw -c feature`, `gb`,
  `gd --stat`, and `gpl`/`gpu` (git's own "no tracking information" /
  "No configured push destination" errors, as expected without a remote).
  In 5.1, with the test's `2>&1`, git's stderr came back as
  `NativeCommandError` records. That's documented in §9.
- Profile load time with the new sections: 84 ms (7) and 132 ms (5.1);
  defining functions costs little. No `__profile*` variables leaked.
  `profile.ps1` is still pure ASCII.

### Not verified

- `open` and `admin` (they start GUI processes and UAC, which a
  non-interactive SSH session can't show), and `tail -f` (a plain
  pass-through to `Get-Content -Wait`).
- `grep` hiding Git for Windows' `grep.exe` (that `usr\bin` isn't on the
  VM's PATH).

## r1.0.0 — 2026-12-10

First version: the guide, plus `profile.ps1`, an annotated
CurrentUserAllHosts profile that works in Windows PowerShell 5.1 and
PowerShell 7.

Verified on the Windows 11 test VM: Windows 11 24H2 (build 26100), PowerShell
7.7.0 (Microsoft Store), Windows PowerShell 5.1.26100.10248, PSReadLine 2.4.5
(7) and 2.0.0 (5.1). Commands were run over SSH; interactive sessions used a
real pseudo-terminal (`ssh -tt`), so PSReadLine loaded as it does in a Windows
Terminal tab.

### Verified

- **§2 profile paths.** The `$PROFILE` output for both editions is copied
  from the VM, including the Store-install `WindowsApps` path for the AllUsers
  files. [R1]
- **§2 load order.** Probe profiles that log as they load showed
  CurrentUserAllHosts loading before CurrentUserCurrentHost in both editions.
  Starship's `prompt` from `Microsoft.PowerShell_profile.ps1` replaced the
  fallback prompt in 7. [R1]
- **§3 profiles run for non-interactive sessions.** A probe profile logged
  `pwsh -Command`, `pwsh -NonInteractive -Command`, `pwsh -File`,
  `pwsh script.ps1`, `powershell -Command`, and `powershell -File`. [R1] [R3]
- **§3 interactive check.** `Get-Module PSReadLine` during the profile:
  loaded for `pwsh`, `powershell`, and `pwsh -NoExit -Command` with a
  terminal; not loaded for every `-Command`/`-File` form above.
  `[Environment]::UserInteractive` was `False` in every case under sshd.
- **§3 `return`** ends only the current profile. The CurrentHost probe
  still logged afterwards.
- **§4 policies differ by edition.** `Get-ExecutionPolicy -List` showed 5.1
  `CurrentUser = RemoteSigned` and 7 `LocalMachine = RemoteSigned`. [R2]
- **§4 Mark of the Web.** With a `Zone.Identifier` stream (`ZoneId=3`) added
  to `profile.ps1`, a fresh `pwsh -Command` printed the "is not digitally
  signed" error quoted in the guide, still ran, and skipped the profile.
  After `Unblock-File`, only `:$DATA` remained and the profile loaded. A first
  attempt from a `-ExecutionPolicy Bypass` parent loaded the marked profile.
  That led to the note about `PSExecutionPolicyPreference` inheritance. [R2]
- **§5 and §6 install commands** were run as written (with `$source` pointing
  to a copy in the home folder). They made the backup, copied and unblocked
  the profile, and wrote the ASCII loader. `powershell -Command '$env:EDITOR'`
  then returned `code --wait`.
- **§8 PSReadLine differences.** In 5.1 (PSReadLine 2.0.0),
  `-PredictionSource` fails with the quoted parameter error. In 7,
  `-PredictionSource History` throws when output is redirected.
  `-MaximumHistoryCount 10000` alone showed 4096 in a live 5.1 session, and
  10000 once `$MaximumHistoryCount = 10000` was also set. [R4]
- **§9** `Set-Alias ll 'Get-ChildItem -Force'` fails with the quoted error in
  both editions. After the profile loads, `Get-Command curl` resolves to
  `C:\WINDOWS\system32\curl.exe` in both.
- **§13 timings.** `$ProfileLoadMs` was 92–115 ms. Three runs each of
  `pwsh -NoProfile -Command exit` and `pwsh -NoExit -Command exit` averaged
  about 250 ms and 630 ms.
- **§15 checklist.** In real-terminal sessions of both editions: EditMode
  `Emacs`, MaximumHistoryCount 10000, Up = `HistorySearchBackward`, Tab =
  `MenuComplete`, all functions and aliases present, console encoding
  `utf-8`, no `__profile*` variables left, `$ProfileSource` = the PowerShell 7
  `profile.ps1`, and `mkcd` + `touch` working. `pwsh -Command` showed no `ll`
  but did show `$env:EDITOR`.
- `profile.ps1` contains only ASCII characters (`grep -P '[^\x00-\x7F]'` finds
  nothing).

### Not verified

- §3: profiles not running in PowerShell remoting sessions (WinRM is not
  enabled on the VM). Taken from [R1].
- §7: `[Environment]::SetEnvironmentVariable(..., 'User')` and Windows
  Terminal reloading the environment for new tabs. Taken from [R6] and the
  Terminal documentation.
- §2: OneDrive-redirected Documents (not set up on the VM), and the VS Code
  and ISE host profile names. Taken from [R1].
- §8: sensitive-history filtering and the Ctrl+Alt+? key list. Taken from
  [R4].
- §14: the symbolic-link route.
- Up-arrow prefix search and the gray prediction were checked through
  `Get-PSReadLineKeyHandler` and `Get-PSReadLineOption`, not by typing into a
  Windows Terminal tab.

## References

- **[R1] about_Profiles.**
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_profiles>
- **[R2] about_Execution_Policies.**
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies>
- **[R3] about_pwsh.**
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_pwsh>
- **[R4] PSReadLine.**
  <https://learn.microsoft.com/powershell/module/psreadline/set-psreadlineoption>,
  <https://learn.microsoft.com/powershell/module/psreadline/about/about_psreadline>
- **[R5] about_Parameters_Default_Values.**
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_parameters_default_values>
- **[R6] Environment.SetEnvironmentVariable.**
  <https://learn.microsoft.com/dotnet/api/system.environment.setenvironmentvariable>
- **[R7] about_Command_Precedence.**
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_command_precedence>
- **[R9] Completion, signing, and testing references.**
  <https://learn.microsoft.com/windows/package-manager/winget/tab-completion>,
  <https://learn.microsoft.com/dotnet/core/tools/enable-tab-autocomplete>,
  <https://pip.pypa.io/en/stable/user_guide/#command-completion>,
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/register-argumentcompleter>,
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/tabexpansion2>,
  <https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_signing>,
  <https://pester.dev/docs/quick-start>,
  <https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/overview>,
  <https://man.openbsd.org/ssh_config>
- **[R8] Community profiles credited in README.md.**
  <https://github.com/mikemaccana/powershell-profile>,
  <https://github.com/CrazyWolf13/unix-pwsh>; the other credits are listed in
  README.md with their links.
