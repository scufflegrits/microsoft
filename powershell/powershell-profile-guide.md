---
Title: PowerShell Profile Guide — .bashrc and .profile for Windows
Version: r1.4.0
Updated: 2026-12-11
Scope: Windows 11, Windows PowerShell 5.1 and PowerShell 7
Reference build: PowerShell 7.7.1 (Microsoft Store), Windows PowerShell 5.1.26100.10248, PSReadLine 2.4.5 and 2.0.0, Windows 11 24H2 (build 26100), Pester 6.3.0, PSScriptAnalyzer 1.25.0, gh 2.106.1, WSL 3.0.5
Companion: powershell-profile-cheat-sheet, Powershell-Script-Guide, starship-powershell-guide, ms-terminal-json-settings
Topics: $PROFILE, profile scopes, load order, execution policy, Mark of the Web, environment variables, PATH, PSReadLine, aliases, functions, $PSDefaultParameterValues, prompt, profile.d, startup time, non-interactive sessions, Linux-style commands, git shortcuts, tab completion, Install-Profile.ps1, Pester tests, PSScriptAnalyzer, code signing, AllSigned, symbolic links
---

# PowerShell Profile Guide — .bashrc and .profile for Windows

> PowerShell's version of `~/.bashrc` and `~/.profile` is a script named by
> `$PROFILE`. This guide maps the bash startup files to PowerShell's profile
> files, explains when each one runs, and walks through `profile.ps1`, the
> annotated profile beside this guide. That file works in both Windows
> PowerShell 5.1 and PowerShell 7. For a one-page list of its commands, see
> the [cheat sheet](powershell-profile-cheat-sheet.md). Where its ideas came
> from is in the [README](README.md#credits).

## Table of Contents

- [1. Bash startup files and their PowerShell equivalents](#1-bash-startup-files-and-their-powershell-equivalents)
- [2. The four profile files](#2-the-four-profile-files)
- [3. When profiles run (and when they don't)](#3-when-profiles-run-and-when-they-dont)
- [4. Execution policy and blocked profiles](#4-execution-policy-and-blocked-profiles)
- [5. Install the profile](#5-install-the-profile)
- [6. One profile for 5.1 and 7](#6-one-profile-for-51-and-7)
- [7. Environment variables and PATH](#7-environment-variables-and-path)
- [8. PSReadLine: the .inputrc of PowerShell](#8-psreadline-the-inputrc-of-powershell)
- [9. Aliases and functions](#9-aliases-and-functions)
- [10. Tab completion](#10-tab-completion)
- [11. Default parameter values](#11-default-parameter-values)
- [12. The prompt](#12-the-prompt)
- [13. profile.d snippets](#13-profiled-snippets)
- [14. Startup time](#14-startup-time)
- [15. Keep the profile in git](#15-keep-the-profile-in-git)
- [16. Test the profile](#16-test-the-profile)
- [17. Verify the setup](#17-verify-the-setup)
- [18. Troubleshooting](#18-troubleshooting)
- [References](#references)

______________________________________________________________________

## 1. Bash startup files and their PowerShell equivalents

| bash | PowerShell | Notes |
| -- | -- | -- |
| `/etc/profile`, `/etc/bash.bashrc` | AllUsersAllHosts (`$PSHOME\profile.ps1`) | Needs admin rights. Read-only when PowerShell 7 is installed from the Microsoft Store (§2). |
| `~/.profile`, `~/.bash_profile` | CurrentUserAllHosts (`profile.ps1`), Part 1 | PowerShell has no separate login shell on Windows. `pwsh -Login` exists only on Linux and macOS. |
| `~/.bashrc` | CurrentUserAllHosts, Part 2 (after the interactive check) | `profile.ps1` uses one file with an early `return` instead of two files (§3). |
| `~/.bashrc.d/*.sh` | `profile.d\*.ps1`, dot-sourced by `profile.ps1` | A convention used in this guide, not a built-in feature (§13). |
| `~/.inputrc` | `Set-PSReadLineOption` and `Set-PSReadLineKeyHandler` in the profile | §8 |
| `alias ll='ls -la'` | `function ll { Get-ChildItem -Force @args }` | An alias can't include arguments (§9). |
| `export NAME=value` | `$env:NAME = 'value'` | Only affects the current session and the processes it starts (§7). |
| `PS1=...` | `function prompt { ... }` | §12 |
| `source ~/.bashrc` | `. $PROFILE.CurrentUserAllHosts` | Dot-sourcing (`.`), as in bash. |
| `bash --norc` | `pwsh -NoProfile` |  |
| `HISTCONTROL=ignorespace` | `AddToHistoryHandler` in the profile | Start a line with a space to keep it out of the history file (§8). |
| `/usr/share/bash-completion` | `Register-ArgumentCompleter` | Completers for ssh hosts, git branches, and tools (§10). |

The biggest difference is in §3: PowerShell runs profiles for
`pwsh -Command` and `pwsh -File` too.

______________________________________________________________________

## 2. The four profile files

Every PowerShell host checks four profile paths. `$PROFILE` on its own is the
last one, CurrentUserCurrentHost. To see all four:

```powershell
$PROFILE | Select-Object AllUsersAllHosts, AllUsersCurrentHost, CurrentUserAllHosts, CurrentUserCurrentHost | Format-List
```

On the reference VM, PowerShell 7.7.0 (Microsoft Store install) shows:

```text
AllUsersAllHosts       : C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.0.0_x64__8wekyb3d8bbwe\profile.ps1
AllUsersCurrentHost    : C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.0.0_x64__8wekyb3d8bbwe\Microsoft.PowerShell_profile.ps1
CurrentUserAllHosts    : C:\Users\sysadmin\Documents\PowerShell\profile.ps1
CurrentUserCurrentHost : C:\Users\sysadmin\Documents\PowerShell\Microsoft.PowerShell_profile.ps1
```

And Windows PowerShell 5.1 shows:

```text
AllUsersAllHosts       : C:\Windows\System32\WindowsPowerShell\v1.0\profile.ps1
AllUsersCurrentHost    : C:\Windows\System32\WindowsPowerShell\v1.0\Microsoft.PowerShell_profile.ps1
CurrentUserAllHosts    : C:\Users\sysadmin\Documents\WindowsPowerShell\profile.ps1
CurrentUserCurrentHost : C:\Users\sysadmin\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1
```

What these paths mean in practice:

- **5.1 and 7 use different folders:** `Documents\WindowsPowerShell` and
  `Documents\PowerShell`. Neither reads the other's profile. §6 shows how to
  maintain just one.
- **The AllUsers paths follow `$PSHOME`.** In a Microsoft Store install,
  `$PSHOME` is inside `C:\Program Files\WindowsApps`, which nobody can write
  to, and the path changes with every update. The MSI and WinGet installs use
  `C:\Program Files\PowerShell\7`.
- **The host decides which CurrentHost file loads.** The console host
  (`$Host.Name` is `ConsoleHost`) reads `Microsoft.PowerShell_profile.ps1`.
  Windows Terminal is not a PowerShell host: it runs `pwsh.exe`, which is the
  console host. The VS Code PowerShell extension reads
  `Microsoft.VSCode_profile.ps1`, and the ISE reads
  `Microsoft.PowerShellISE_profile.ps1`. Only the AllHosts files load in every
  host.
- **OneDrive can move Documents.** With OneDrive folder backup enabled, the
  profile lives under `C:\Users\<you>\OneDrive\Documents\...`, gets synced,
  and may be offline-only. Always check `$PROFILE`; don't assume the path.

They load from the most general to the most specific (AllUsersAllHosts,
AllUsersCurrentHost, CurrentUserAllHosts, CurrentUserCurrentHost), so a later
file can override an earlier one. On the reference VM,
`Documents\PowerShell\profile.ps1` ran before `Microsoft.PowerShell_profile.ps1`
in both versions.

**This guide's choice:** put everything in **CurrentUserAllHosts**
(`profile.ps1`), so the console, Windows Terminal, and VS Code all get it,
prompt included (§12). Use the CurrentHost file only for things that belong
to one host. It loads last, so anything there that sets a prompt replaces
the profile's.

______________________________________________________________________

## 3. When profiles run (and when they don't)

bash reads `~/.bashrc` only for interactive shells: `bash -c '...'` and
`bash script.sh` skip it. **PowerShell runs the profiles for every session
started without `-NoProfile`**, scripts included. Tested on the reference VM:
the profile ran for all of these:

```powershell
pwsh -Command '1'
pwsh -NonInteractive -Command '2'
pwsh -File .\t.ps1
pwsh .\t.ps1
powershell -Command '1'      # 5.1
```

So a scheduled task or a script runner that calls `pwsh -File` without
`-NoProfile` also runs your profile, along with anything in it that is slow,
prints output, or prompts for input. Two rules follow from this:

1. **Launch automation with `-NoProfile`.** It's the reliable fix, and it
   protects you from profiles you didn't write.
1. **Keep the interactive parts behind a check.** `profile.ps1` splits into
   Part 1 (environment, always runs) and Part 2 (interactive only), with this
   check between them:

```powershell
if (-not (Get-Module -Name PSReadLine)) {
    return   # ends this script only; later profiles still run
}
```

The console host imports PSReadLine *before* it runs the profiles, but only
when it will show a prompt. That makes a loaded PSReadLine a dependable sign
of an interactive session. Measured on the reference VM, in both 5.1 and 7:

| Started as | PSReadLine loaded during profile |
| -- | -- |
| `pwsh` (Windows Terminal tab, or `ssh host` with pwsh as the shell) | Yes |
| `pwsh -NoExit -Command ...` | Yes |
| `pwsh -Command ...`, `pwsh -NonInteractive -Command ...` | No |
| `pwsh -File script.ps1`, `pwsh script.ps1` | No |

Avoid `[Environment]::UserInteractive`: it returned `False` even in an
interactive SSH session, because sshd runs as a service.

**Profiles never run in PowerShell remoting sessions** (`Enter-PSSession`,
`Invoke-Command -ComputerName`/`-HostName`). Plain `ssh host` with PowerShell
as the remote shell is not remoting: it starts an ordinary console session,
and the profile runs. Remoting behavior is from `about_Profiles` and was not
tested here.

`return` at the top level of the profile ends only that file. In the test,
`Microsoft.PowerShell_profile.ps1` still ran afterwards.

______________________________________________________________________

## 4. Execution policy and blocked profiles

A profile is a script, so execution policy applies to it. Windows client
editions default to `Restricted`, which blocks all scripts, profiles included.
Check the effective policy and where it comes from:

```powershell
Get-ExecutionPolicy -List
```

`RemoteSigned` is the usual setting for an admin workstation: local scripts
run, and downloaded scripts must be signed. Set it once **per edition**,
because 5.1 and 7 keep separate settings. On the reference VM, 5.1 had
`CurrentUser = RemoteSigned` and 7 had `LocalMachine = RemoteSigned`, with
neither visible to the other:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

If Group Policy sets `MachinePolicy` or `UserPolicy`, that setting wins and
`Set-ExecutionPolicy` can't change it.

### Mark of the Web

A file saved from a browser, email, or Teams carries a `Zone.Identifier`
stream that marks it as downloaded. Under `RemoteSigned`, PowerShell treats
such a profile as remote and refuses to load it unless it's signed. The
session still starts, but without your profile. Reproduced on the reference
VM:

```text
.: File C:\Users\sysadmin\Documents\PowerShell\profile.ps1 cannot be loaded. The file
C:\Users\sysadmin\Documents\PowerShell\profile.ps1 is not digitally signed. You cannot
run this script on the current system.
```

Remove the mark (after reading the file):

```powershell
Unblock-File -Path $PROFILE.CurrentUserAllHosts
Get-Item $PROFILE.CurrentUserAllHosts -Stream *   # only :$DATA should remain
```

> [!NOTE]
> `-ExecutionPolicy Bypass` on a parent process is passed to its child
> processes through `$env:PSExecutionPolicyPreference`. A test run from a
> bypassed shell can therefore load a blocked profile that a fresh Windows
> Terminal tab rejects. Test from a new tab.

### Signing the profile (AllSigned)

Some hardened machines (STIG baselines, for example) set `AllSigned`: every
script, profiles included, must carry a valid signature from a publisher in
the Trusted Publishers store. From PowerShell 7, sign the shared profile, its completion script, and the 5.1 loader with a
code-signing certificate:

```powershell
$cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Select-Object -First 1
Set-AuthenticodeSignature -FilePath $PROFILE.CurrentUserAllHosts -Certificate $cert
Set-AuthenticodeSignature -FilePath (Join-Path (Split-Path $PROFILE.CurrentUserAllHosts) 'profile-completion.ps1') -Certificate $cert
Set-AuthenticodeSignature -FilePath (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\profile.ps1') -Certificate $cert
Get-AuthenticodeSignature $PROFILE.CurrentUserAllHosts    # Status should be Valid
```

Tested on the reference VM with a self-signed code-signing certificate
trusted in the machine's Root and TrustedPublisher stores:

- **A signed profile loads under `AllSigned`** in both editions. The
  signature block it adds is plain ASCII, so the file stays 5.1-safe.
  Checking signatures raised 5.1's `$ProfileLoadMs` from about 120 ms to
  about 370 ms.
- **Any edit invalidates the signature.** After appending one line,
  `Get-AuthenticodeSignature` reported `NotSigned` and the profile was refused.
  Re-sign after every edit, including after `Install-Profile.ps1` updates it.
- **Every `profile.d` snippet must be signed too.** An unsigned one is
  refused with `is not digitally signed`; the rest of the profile still loads.
- **Cached completion scripts are refused under `AllSigned`.** They are
  generated, unsigned files. The profile still registers them at startup, but
  the first Tab for a tool can't load its script, so that tool completes file
  names for the rest of the session, with no message (§10).
  `Update-ProfileCompletion` doesn't help: it writes another unsigned file.
  The other completers are defined in the signed scripts and still work.
- **The Microsoft Store build of PowerShell 7 doesn't work under
  `AllSigned`.** On the reference VM (7.7.0 from the Store), even
  `-NoProfile` sessions failed to load built-in format and type files from
  `C:\Program Files\WindowsApps`, and `Get-ExecutionPolicy` became
  unavailable. Use the MSI or WinGet install of PowerShell 7 on `AllSigned`
  machines. (The MSI build under `AllSigned` was not tested here.)

Creating a certificate in `Cert:\CurrentUser\My` from an SSH session failed
with `Access denied` (`NTE_PERM`): key creation needs an interactive logon.
Request or create the certificate at the desktop.

______________________________________________________________________

## 5. Install the profile

`Install-Profile.ps1`, next to `profile.ps1`, does the whole install and can
undo it. Run it from a checkout of this folder, in either edition:

```powershell
Set-Location C:\path\to\microsoft\powershell
.\Install-Profile.ps1 -WhatIf      # shows each step, changes nothing
.\Install-Profile.ps1              # installs or updates
```

It reports one line per step:

```text
Item              Action                        Path
----              ------                        ----
completion script installed                     C:\Users\you\Documents\PowerShell\profile-completion.ps1
profile           installed r1.4.0              C:\Users\you\Documents\PowerShell\profile.ps1
profile.d example copied                        C:\Users\you\Documents\PowerShell\profile.d\90-local.ps1.example
5.1 loader        written                       C:\Users\you\Documents\WindowsPowerShell\profile.ps1
completion cache  cached: gh, starship, uv
```

What it does, in order:

1. **Checks the execution policy** and warns if it would block an unsigned
   profile (§4). It doesn't change the policy: that's your decision.
1. **Installs `profile-completion.ps1`** beside the shared profile, backing up a different copy and unblocking the installed file.
1. **Copies `profile.ps1`** to `$PROFILE.CurrentUserAllHosts` (PowerShell 7),
   after making a dated backup (`profile.ps1.yyyyMMdd-HHmmss.profile-backup`) of any
   different file already there, and removes the Mark of the Web. If either installed script already matches its source, the installer
   removes any remaining Mark of the Web without copying the file or creating
   a backup. With `-WhatIf`, it reports `would unblock` and leaves the mark in place.
1. **Copies missing `profile.d\*.example`** next to it (§13). It preserves existing examples, including any notes you added. It never touches a real
   `profile.d\*.ps1`.
1. **Writes the 5.1 loader** (§6), backing up any other file it replaces.
   `-SkipLoader` leaves 5.1 alone.
1. **Builds the completion cache** (§10) by running `Update-ProfileCompletion`
   in a fresh `pwsh -NoProfile` process. `-SkipCompletionCache` skips this.

When only completion changes, the installer also backs up the shared profile
and its existing managed loader so that rollback restores a working set.

If copying the files fails partway, for example after the new completion
script is in place but before the new profile is, the installer moves that
run's backups back, removes any file the run created, and reports the
error. The previous installation stays intact, so a retry backs up that
installation rather than a mix of old and new files, and one `-Uninstall`
after a successful retry restores it. Steps 2 to 5 (the scripts, the
examples, and the loader) are covered; examples already copied stay. A
failure while building the completion cache comes after the files are in
place and doesn't undo them.

To undo: `.\Install-Profile.ps1 -Uninstall`. It undoes the latest recorded install or
update. Keep the `profile-install-*.json` receipts beside the installed profile
with its dated backups. Uninstall restores a backup even if the installed file
was deleted. It removes a file created by the installer if its contents still
match. If you edited a managed file, uninstall stops before changing
anything and exits with code 1. Move your edited copy somewhere safe and retry.
For older installations without a receipt, uninstall restores missing files
from dated backups, leaves existing files in place, and names them in a
warning. Examples and the completion cache stay. Add `-WhatIf` to see what
would happen to each file.

#### Removing the profile completely

Each `-Uninstall` goes back **one** install or update, so after several updates
it brings back an older copy of this profile, not an empty folder.

1. To get back a profile you had before this one, run `-Uninstall` again until
   the warning says that no install record is left.
1. Open the files it names. If they are still this project's, delete them:
   `Documents\PowerShell\profile.ps1`,
   `Documents\PowerShell\profile-completion.ps1`, and
   `Documents\WindowsPowerShell\profile.ps1` (the 5.1 loader). Your own
   earlier profile may be in the oldest backup beside them.
1. Optionally delete the leftovers:
   - The installer's backups in both folders: `*.profile-backup`. Through
     r1.4.0 they ended in `.bak`, with a date, as in
     `profile.ps1.20261211-183615.bak`; `.bak` files without one aren't the
     installer's.
   - `Documents\PowerShell\profile.d`, after checking it for your own snippets.
   - The completion cache, `%LOCALAPPDATA%\PowerShellProfile`.

New tabs then start without the profile.

If the folder came from a ZIP download rather than `git clone`, the scripts
carry the Mark of the Web, and `RemoteSigned` refuses to run the installer.
Read them, then unblock the folder first:
`Get-ChildItem -Recurse | Unblock-File`.

Leave `Microsoft.PowerShell_profile.ps1` as it is. If it holds settings that
should apply in every host, move them into `profile.ps1` or a `profile.d`
snippet. Then open a new Windows Terminal tab and run the checks in §17.

### Installing by hand

The same steps without the script, in PowerShell 7:

```powershell
$source = 'C:\path\to\microsoft\powershell\profile.ps1'
$target = $PROFILE.CurrentUserAllHosts
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
if (Test-Path -LiteralPath $target) {
    Copy-Item -LiteralPath $target -Destination "$target.$(Get-Date -Format yyyyMMdd-HHmmss).profile-backup"
}
$completionSource = Join-Path (Split-Path -Parent $source) 'profile-completion.ps1'
$completionTarget = Join-Path (Split-Path -Parent $target) 'profile-completion.ps1'
if (Test-Path -LiteralPath $completionTarget) {
    Copy-Item -LiteralPath $completionTarget -Destination "$completionTarget.$(Get-Date -Format yyyyMMdd-HHmmss).profile-backup"
}
Copy-Item -LiteralPath $completionSource -Destination $completionTarget
Unblock-File -LiteralPath $completionTarget
Copy-Item -LiteralPath $source -Destination $target
Unblock-File -Path $target
```

Then write the 5.1 loader (§6) and, in a new tab, run
`Update-ProfileCompletion` (§10). To turn the profile off without deleting
it, rename it, or start a session with `pwsh -NoProfile`.

### Keeping your own profile

The installer replaces `profile.ps1` (after a backup). If you already have a
profile you want to keep, don't run the installer. Load this one from a
checkout instead, with one line at the **top** of your own
`$PROFILE.CurrentUserAllHosts`:

```powershell
. 'C:\path\to\microsoft\powershell\profile.ps1'
```

- **Your settings win**, because the rest of your file runs afterward: your
  own `ll`, prompt, or PSReadLine options replace the ones from here. An
  *alias* from here still beats your *function* of the same name (§9). For
  `cd`, for example, put `Set-Alias cd Set-Location -Option AllScope -Force`
  below the line to get the built-in one back.
- **For 5.1**, add the same line to its own profile,
  `Documents\WindowsPowerShell\profile.ps1`.
- Machine-only snippets (§13) go in the checkout's `profile.d` folder, where
  Git ignores them.
- In a new tab, run `Update-ProfileCompletion` once (§10).
- `git pull` updates it. To stop using it, delete the line.

Keep the checkout on a local drive: the files are read each time a tab opens.

______________________________________________________________________

## 6. One profile for 5.1 and 7

Rather than maintaining two copies, make the 5.1 CurrentUserAllHosts profile
a short loader that dot-sources the PowerShell 7 file. `Install-Profile.ps1`
writes this one:

```powershell
# Loader written by Install-Profile.ps1: Windows PowerShell 5.1 uses the
# PowerShell 7 profile. See powershell-profile-guide.md, section 6.
$__profileShared = Join-Path (Split-Path -Parent $PSScriptRoot) 'PowerShell\profile.ps1'
if (Test-Path -LiteralPath $__profileShared) { . $__profileShared }
Remove-Variable -Name __profileShared -ErrorAction SilentlyContinue
```

`$PSScriptRoot` is the loader's own folder (`Documents\WindowsPowerShell`),
so its parent is whatever Documents folder the loader is in. That includes a
OneDrive-redirected one, so it never has to look the path up. (Hard-coding
`"$HOME\Documents"` would break under OneDrive.) The installer records the hash of the loader it writes for uninstall.

To create it by hand, in either edition:

```powershell
$loader = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\profile.ps1'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $loader) | Out-Null
Set-Content -LiteralPath $loader -Encoding ascii -Value @'
# Loader written by Install-Profile.ps1: Windows PowerShell 5.1 uses the
# PowerShell 7 profile. See powershell-profile-guide.md, section 6.
$__profileShared = Join-Path (Split-Path -Parent $PSScriptRoot) 'PowerShell\profile.ps1'
if (Test-Path -LiteralPath $__profileShared) { . $__profileShared }
Remove-Variable -Name __profileShared -ErrorAction SilentlyContinue
'@
```

For the shared file to work in both editions, it has to follow some rules.
`profile.ps1` already does:

- **5.1 syntax only.** No `??`, `?:`, `&&`/`||` pipeline chains, or
  `-Parallel`.
- **Check the version before using features from only one edition**
  (`$PSVersionTable.PSVersion.Major -lt 6`, or the PSReadLine version in §8).
- **Use only ASCII characters.** 5.1 reads a script that has no byte order
  mark in the system ANSI code page, so an em dash or `✓` in a string can come
  out garbled. Find any non-ASCII lines with
  `Select-String -Path $PROFILE.CurrentUserAllHosts -Pattern '[^\x00-\x7F]'`.
- **Use `$PSCommandPath` / `$PSScriptRoot` to find files next to the
  profile.** Through the loader, `$PROFILE.CurrentUserAllHosts` in 5.1 points
  to the loader, not to the file that is actually running. That's why
  `Edit-Profile` opens `$ProfileSource` (set from `$PSCommandPath`) and
  `profile.d` is found relative to `$PSScriptRoot`.

______________________________________________________________________

## 7. Environment variables and PATH

`$env:NAME = 'value'` sets a variable for the current process and anything it
starts. It does the same job as `export` in a startup file, and setting it in
the profile makes it effectively permanent for your shells:

```powershell
$env:EDITOR = 'code --wait'
```

`Edit-Profile` passes the configured options to the editor and appends the
shared profile path as one argument. Quote an executable path containing
spaces when supplying options, for example `'"C:\Program Files\MyEditor\editor.exe" --wait'`.

The `profile.ps1` PATH block adds `$HOME\bin` at the front, but only if the
folder exists and isn't already listed, so reloading the profile doesn't keep
growing PATH:

```powershell
$__profileBin = Join-Path $HOME 'bin'
if ((Test-Path -LiteralPath $__profileBin) -and
    (($env:PATH -split ';') -notcontains $__profileBin)) {
    $env:PATH = $__profileBin + ';' + $env:PATH
}
```

The Windows PATH separator is `;`, not `:`. In code that also has to run on
Linux, use `[IO.Path]::PathSeparator`.

To make a variable available to *every* program (Explorer, GUI apps,
services that run as you), not just PowerShell sessions, store it in the
registry instead. That's closer to `~/.config/environment.d` than to
`.profile`:

```powershell
[Environment]::SetEnvironmentVariable('EDITOR', 'code --wait', 'User')   # HKCU\Environment
[Environment]::SetEnvironmentVariable('EDITOR', $null, 'User')           # remove
```

Processes already running, including the current session, don't see the
change. Start a new shell to pick it up. Current Windows Terminal versions
re-read the environment for each new tab (the
`compatibility.reloadEnvironmentVariables` setting, on by default). If a new
tab still shows the old value, open a new Terminal window. Don't
use this to edit PATH: `GetEnvironmentVariable('PATH','User')` and
`$env:PATH` are different values (the process PATH is machine + user merged,
with variables expanded), and writing one back as the other damages it.
(These registry-scope behaviors come from the .NET and Windows Terminal
documentation and were not tested here.)

______________________________________________________________________

## 8. PSReadLine: the .inputrc of PowerShell

PSReadLine handles line editing, history, and completion in the console,
much as readline does for bash. Its settings go in the profile:

```powershell
Set-PSReadLineOption -EditMode Emacs -BellStyle None -HistoryNoDuplicates `
    -MaximumHistoryCount 10000 -HistorySearchCursorMovesToEnd
Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete
```

| Setting | bash equivalent |
| -- | -- |
| `-EditMode Emacs` | readline's default emacs mode: Ctrl+A/E/K/U/W, Alt+F/B, Ctrl+R. The Windows default is `Windows` mode (Ctrl+C/V/Z). |
| `-HistoryNoDuplicates` | `HISTCONTROL=ignoredups` |
| `-MaximumHistoryCount 10000` | `HISTSIZE=10000` |
| `HistorySearchBackward` on Up | `"\e[A": history-search-backward` in `~/.inputrc` |
| `MenuComplete` on Tab | `TAB: menu-complete` |

History is saved across sessions in `(Get-PSReadLineOption).HistorySavePath`,
one file per host, like `~/.bash_history`. The file is named after the host
(`ConsoleHost_history.txt`), not the edition, so 5.1 and 7 share it. Since 2.2, PSReadLine leaves out of
that file any line that looks like it holds a secret (`password`, `token`,
`apikey`, `-AsPlainText`, and so on).

### Keeping a line out of history

`profile.ps1` adds bash's `HISTCONTROL=ignorespace`: **start a command with
a space**, and it is not written to the history file. It's an easy way to
keep a one-off secret off disk:

```powershell
 $env:API_TOKEN = 'abc123'     # leading space: not saved to ConsoleHost_history.txt
```

With PSReadLine 2.2 and later (PowerShell 7), the line stays in this
session's memory, so Up-arrow still finds it until you close the tab, and
PSReadLine's built-in secret filter still applies to every other line. 5.1's
PSReadLine 2.0.0 can only keep or drop a line, so there the line is dropped
completely. Both behaviors were checked by calling the installed
`AddToHistoryHandler` on the reference VM.

### Version differences found on the reference VM

|  | 5.1 | 7.7 |
| -- | -- | -- |
| PSReadLine loaded | 2.0.0 (built in) | 2.4.5 (built in) |
| `-PredictionSource History` | Fails: `A parameter cannot be found that matches parameter name 'PredictionSource'` | Works. Throws when output is redirected or the console has no VT support. |
| `-MaximumHistoryCount 10000` | Reset to 4096 at the first prompt unless `$MaximumHistoryCount = 10000` is also set | Works |

`profile.ps1` handles all three: it sets the history count both ways, and
turns on prediction only for PSReadLine 2.1 or later, inside `try`. You can
also run `Install-Module PSReadLine -Scope CurrentUser` from 5.1 to get the
current PSReadLine there, which removes the first two differences.

To list every key binding: `Get-PSReadLineKeyHandler`. Pressing Ctrl+Alt+? in
the console also shows the bindings.

______________________________________________________________________

## 9. Aliases and functions

A PowerShell alias is an alternative **name for one command, with no
arguments**. This looks like the bash version, but fails when you use it:

```powershell
Set-Alias ll 'Get-ChildItem -Force'
ll
# The term 'Get-ChildItem -Force' is not recognized as a name of a cmdlet, ...
```

Use `Set-Alias` only for a plain rename, and write a function for everything
else. `@args` passes through whatever was typed after the function name:

```powershell
Set-Alias -Name which -Value Get-Command
function ll { Get-ChildItem -Force @args }
function .. { Set-Location .. }
function mkcd {
    param([Parameter(Mandatory)][string]$Path)
    New-Item -ItemType Directory -Force -Path $Path -ErrorAction Stop | Out-Null
    Set-Location -LiteralPath $Path -ErrorAction Stop
}
Set-Alias -Name mcd -Value mkcd
```

`profile.ps1` defines these, grouped as in the file. The
[cheat sheet](powershell-profile-cheat-sheet.md) shows how to use each one.

| Group (profile section) | Commands |
| -- | -- |
| Basics (2.3, 2.4) | `which`, `np`, `ll`, `..`, `...`, `mkcd` (and `mcd`), `cd` (`..`, `...`, and `cd` list the folder), `touch`, `rm` (takes `-rf`), `Edit-Profile` |
| Files and search (2.5) | `grep`, `ff`, `lt`, `head`, `tail`, `wc`, `du`, `open` |
| System (2.6) | `df`, `uptime`, `pgrep`, `pkill`, `env`, `path`, `export`, `admin` |
| Network and history (2.7) | `ports`, `ipa`, `tn`, `flushdns`, `hist` |
| Git (2.8) | `gs`, `ga`, `gd`, `gb`, `gsw`, `glog`, `gpl`, `gpu` |

### Choosing names that don't clash

PowerShell decides which command a name runs in this order: **alias, then
function, then cmdlet, then external program**. A function with the same name
as a built-in alias is never called, and you get no warning. Many shared
profiles copy the zsh git shortcuts `gl`, `gp`, and `gc` and hit exactly
this: on both editions they are built-in **ReadOnly** aliases. Built-in
aliases that matter here, checked on the reference VM:

| Name | Built-in meaning | Options |
| -- | -- | -- |
| `gl` | `Get-Location` | ReadOnly (5.1 also AllScope) |
| `gp` | `Get-ItemProperty` | ReadOnly |
| `gc` | `Get-Content` | ReadOnly |
| `gm` | `Get-Member` | ReadOnly |
| `gcm` | `Get-Command` | ReadOnly |
| `gsv` | `Get-Service` | ReadOnly |
| `gcb` | `Get-Clipboard` | None |
| `h`, `r` | `Get-History`, `Invoke-History` | None |
| `sudo` | `C:\WINDOWS\system32\sudo.exe` (Windows 11 24H2 Sudo for Windows) | Application |

Before adding a name, check it with `Get-Command <name>` in
`pwsh -NoProfile` **and** `powershell -NoProfile`. You *can* remove a
ReadOnly alias (`Remove-Item Alias:gl -Force`), but scripts and habits that
expect `gl` to mean `Get-Location` will break. `profile.ps1` uses
`glog`, `gpl`, and `gpu` instead.

### cd that lists the folder

In bash, `cd() { builtin cd "$@" && ls; }` lists each folder you enter.
`profile.ps1` does the same: `cd` runs `Enter-Location`, which calls
`Set-Location` and then lists the new folder. `cd` is a built-in alias with
the AllScope option but not ReadOnly, so on both editions it can be pointed
at a function (`Set-Alias cd Enter-Location -Option AllScope -Force`).
`Set-Location` and its other alias, `sl`, are unchanged. `..` and `...`
list the folder they reach in the same way. All three share
`Show-ProfileLocation`, which does the listing.

- It lists only when you type `cd`, `..`, or `...` at the prompt. PowerShell marks such a
  call with `$MyInvocation.CommandOrigin` `Runspace`; a call from a script,
  a function, or a script block is `Internal`, so scripts that use them
  change folders without printing.
- It lists only after a successful change into a file-system folder, and it
  writes the listing to the screen, so `cd .. -PassThru` still outputs just
  the location.
- `cd -LiteralPath`, `cd -PassThru`, and `Get-Item folder | cd` work as with
  `Set-Location`. `cd` with no argument does what `Set-Location` does: home
  in PowerShell 7, nothing in 5.1.
- In a folder with thousands of files the listing scrolls the screen. Set
  `$ProfileCdList = $false` (for example, in `profile.d\90-local.ps1`) to
  turn it off.

`mcd` is an alias for `mkcd`: it creates the folder, with any missing parent
folders, and changes to it. A new folder is empty, so it lists nothing.

### Notes on the new commands

- **`grep`** takes files (`grep error *.log`, `grep -r TODO`) or pipeline
  input. Objects piped to it are matched against their *displayed* lines
  (`Get-Service | grep sql`), the way bash's `grep` sees text. Output is
  `Select-String` match objects, so the match is highlighted in 7.
  `-v`/`-r`/`-s` are short for `-NotMatch`/`-Recurse`/`-CaseSensitive`.
  For a live log, `Get-Content app.log -Wait | grep ERROR` emits matching text
  as it arrives. Matching is case-insensitive by default, like `grep -i`. If Git for
  Windows' `usr\bin` is on your PATH, this function hides its `grep.exe`;
  call `grep.exe` to get that one.
- **`du`** sorts entries by byte count before rounding the displayed size to
  one decimal place in MB.
- **`pkill`** asks before stopping each process (`ConfirmImpact = 'High'`)
  and matches the exact process name (wildcards allowed), unlike bash's
  substring match. Use `-WhatIf` to preview and `-Confirm:$false` to skip the
  question. `pgrep` matches substrings because it only lists processes.
- **`df`** returns formatted table output, not objects. Use `Get-Volume` in
  scripts.
- **`admin`** opens an elevated Windows Terminal in the current folder
  (through UAC). It's separate from `sudo`, which runs one command elevated
  if Sudo for Windows is enabled in Settings.
- **`hist`** searches the saved history file, so it finds commands from
  every past session of both editions. `Get-History` (`h`) only sees the
  current session.
- **Git shortcuts in 5.1, when redirected:** with `2>&1` or in a captured
  job, Windows PowerShell 5.1 wraps git's stderr messages (such as
  "Switched to a new branch") in red `NativeCommandError` records. At the
  prompt they print normally. PowerShell 7 doesn't do this.

Built-in aliases that surprise people coming from bash:

- `ls`, `cat`, `cp`, `mv`, `ps`, `kill` are aliases for cmdlets on
  Windows. They take PowerShell parameters, not GNU flags.
- `rm` is an alias for `Remove-Item` too, and on its own `rm -rf` fails
  (no `-rf` parameter) and `rm -r -f` is ambiguous (`-Filter` or `-Force`).
  `profile.ps1` removes the alias and defines an `rm` function that also
  takes `-r`, `-f`, `-rf`, and `-fr`, mapped to `-Recurse` and `-Force`.
  Without those flags it is plain `Remove-Item`: it asks before deleting a
  folder that isn't empty, refuses hidden and read-only files, and reports
  a missing path. Its other parameters (`-Recurse`, `-Force`, `-r -fo`,
  `-LiteralPath`, `-WhatIf`, `-Confirm`, `-Filter`, `-Include`, `-Exclude`)
  and pipeline input work as with `Remove-Item`. `del`, `ri`, `erase`, `rd`,
  and `rmdir` are unchanged. A script run in the session that uses `rm` with
  another `Remove-Item` parameter, such as `-Stream`, needs `Remove-Item`.
- In **5.1**, `curl` and `wget` are aliases for `Invoke-WebRequest`. They hide
  `curl.exe`, which ships with Windows. `profile.ps1` removes those two
  aliases in 5.1. PowerShell 7 has no such aliases, and `Get-Command curl`
  returns `C:\WINDOWS\system32\curl.exe` in both editions once the profile
  has loaded.
- `sc` is `Set-Content` in 5.1, not `sc.exe`. Type `sc.exe` to be safe.

There's no function to reload the profile. Dot-sourcing inside a function
loads everything into that function's scope, which is thrown away when the
function returns. Reload it from the prompt:

```powershell
. $PROFILE.CurrentUserAllHosts
```

Re-running is safe: the PATH block checks for duplicates, and everything else
just overwrites itself. Removing something from the profile doesn't remove it
from sessions that are already open. Open a new tab for a clean result.

______________________________________________________________________

## 10. Tab completion

bash gets completion from `/usr/share/bash-completion`. PowerShell completes
cmdlet parameters by itself, but for external programs (`ssh`, `git`, `gh`)
it can only offer file names unless a **completer** is registered with
`Register-ArgumentCompleter`. Section 2.9 of the interactive profile loads [profile-completion.ps1](profile-completion.ps1), which registers the following completers.

| Type `<Tab>` after | You get | How |
| -- | -- | -- |
| `ssh`, `sftp`, `ssh -J`, `ssh user@` | `Host` names from `~/.ssh/config`, including `Include`d files | Own completer (`Get-SshConfigHost`) |
| `scp` | `host:`, so you can type the remote path next | Same, with a `:` added |
| `tn`, `Test-NetConnection -ComputerName`, `Enter-PSSession`/`New-PSSession`/`Invoke-Command -HostName` | The same host names | Same |
| `git` | Subcommands and your own `git config alias.*` names; then branches, remotes, or remote branches depending on the subcommand | Own completer |
| `gsw`, `gpu`, `gpl`, `gb`, `gd`, `glog` | What the matching git subcommand would get | Same completer |
| `pkill`, `pgrep` | Running process names | Own completer |
| `wsl -d` (also `--terminate`, `--unregister`, `--export`, `--set-default`) | Registered WSL distributions, read from the registry | Own completer (`Get-WslDistribution`) |
| `pip`, `pip3` | Subcommands and options | pip's own completion protocol |
| `winget`, `dotnet` | Subcommands, options, package IDs | The tools' own `complete` commands, as Microsoft documents |
| `gh`, `kubectl`, `helm`, `docker`, `starship`, `uv`, `rustup` | Everything the tool knows | The tool's own generated completion script, cached (below) |

When a completer has nothing to offer (for example `scp ./lo<Tab>`), PowerShell
falls back to completing file names, as bash does.

### Hosts from ~/.ssh/config

On Windows, put host aliases in `%USERPROFILE%\.ssh\config`.
`Get-SshConfigHost` reads `~/.ssh/config` the way ssh does: case-insensitive
keywords, `Key value` or `Key=value`, `Include` with wildcards (relative to
`~/.ssh`), and quoted include paths containing spaces. Repeated literal host aliases
share one record. The first value for each of `HostName`, `Port`, and `User` wins. Patterns such as
`Host *.example.com` or `!bad` aren't hosts and aren't offered. It returns
objects, so you can use it on its own:

```powershell
Get-SshConfigHost | Format-Table Host, HostName, Port, User
```

`tn` uses the same data: `tn web1` tests the `HostName` and `Port` that
`web1` maps to (port 22 if the config has none). `ssh -J <Tab>` offers hosts
for the jump host, but after options that take a file or number (`-i`, `-F`,
`-p`, `-L`...), completion is left to PowerShell's file names.

### Cached completion scripts

Many tools print a PowerShell completion script (`gh completion -s powershell`). The usual advice, `gh completion -s powershell | Out-String | Invoke-Expression` in the profile, starts the tool on **every** new tab. And
some scripts are large: on the reference VM, `uv`'s is 750 KB and takes 110 ms
(5.1) to 200 ms (7) just to load.

`profile.ps1` does it in two steps instead:

1. **`Update-ProfileCompletion`** runs each tool in
   `$ProfileCompletionTools` that's installed and saves its script to
   `%LOCALAPPDATA%\PowerShellProfile\completions\<tool>.ps1`. The installer
   runs it once. Run it again after installing or upgrading one of those
   tools:

   ```text
   PS> Update-ProfileCompletion
   Tool     Status        File
   ----     ------        ----
   gh       cached        C:\Users\you\AppData\Local\PowerShellProfile\completions\gh.ps1
   kubectl  not installed C:\Users\you\AppData\Local\PowerShellProfile\completions\kubectl.ps1
   ...
   ```

   Use `Update-ProfileCompletion -WhatIf` to preview a refresh. It reports
   `would cache` for installed tools and `would remove stale cache` for an
   absent tool with a cached file. The preview skips generators and leaves
   the cache directory and its contents as they are.

   A failed refresh keeps the previous cached script. The installer lists each
   failed tool. Run `Update-ProfileCompletion -Verbose` to retry. A refresh
   removes the cached script when its tool is no longer installed.

1. **At startup**, the profile registers a shared *stand-in* completer for
   cached tools listed in `$ProfileCompletionTools`, after loading local
   `profile.d` snippets. Other cache files are left inactive. No tool runs
   and no script is read. On the first
   `gh <Tab>` of a session, the stand-in loads `gh.ps1`, which replaces the
   stand-in with gh's real completer, and the line is completed again. So the
   first Tab is slightly slower and every later one is direct.

To add a tool, put a line in a `profile.d` snippet, then run
`Update-ProfileCompletion`:

```powershell
$ProfileCompletionTools['terraform-docs'] = @('completion', 'powershell')
```

Generated completion scripts are PowerShell code that runs on first Tab. Trust
the installed tool that generates each script and the cache directory, including
any directory selected through `PROFILE_COMPLETION_CACHE`. Removing a tool from
`$ProfileCompletionTools` stops its cached script from loading in new sessions.

Things found while building this, all on the reference VM:

- **pip's own script doesn't work in modern PowerShell.** `pip completion --powershell` overrides the old `TabExpansion` function, which PowerShell 5
  and later no longer use for completion. The profile instead talks to pip
  the way pip's bash completion does (`PIP_AUTO_COMPLETE`), so it isn't in
  the cached list.
- **Generated scripts can define helpers that 5.1 then can't find.** gh's
  script defines `__gh_debug` and a `filter` at its top level. Loaded from
  inside a completer, these weren't visible to gh's completer on the second
  Tab in 5.1. `Update-ProfileCompletion` therefore rewrites top-level
  `function`/`filter` definitions as `global:` when it saves a script.
- **`$ErrorActionPreference = 'Stop'` breaks gh's completion in 5.1.** gh
  writes a status line to stderr during completion. Under `Stop`, 5.1 turns
  that line into a terminating error inside gh's completer, and you get no
  completions. The console default, `Continue`, works. If you set `Stop`
  globally in a snippet, expect this.
- **cobra-based tools (gh, kubectl, helm, docker) add a space after each
  completed word**, as bash does. That's their design, not a bug.
- **Under `AllSigned`** the cached files (generated, unsigned) are refused on
  the first Tab, and those tools fall back to file names for the rest of the
  session. Nothing prints, and the script isn't tried again. The
  other completers are part of the signed profile and keep working (§4).

### Checking a completer

`TabExpansion2` is what Tab calls, so you can test any line without
pressing keys:

```powershell
(TabExpansion2 -inputScript 'git switch ' -cursorColumn 11).CompletionMatches.CompletionText
```

The test suite (§16) uses this to check every completer above.

______________________________________________________________________

## 11. Default parameter values

`$PSDefaultParameterValues` supplies a parameter automatically every time a
cmdlet runs. The key is `'Cmdlet:Parameter'`, and wildcards are allowed:

```powershell
$PSDefaultParameterValues['Export-Csv:NoTypeInformation'] = $true
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'          # 5.1 only
```

These two bring 5.1 closer to 7. By default, 5.1's `Export-Csv` writes a
`#TYPE` first line and `Out-File` (and `>`) writes UTF-16. In 5.1, `utf8`
means UTF-8 *with* a BOM; in 7 it means no BOM. To see what is set:
`$PSDefaultParameterValues`. To turn the defaults off for one session:
`$PSDefaultParameterValues['Disabled'] = $true`.

______________________________________________________________________

## 12. The prompt

The prompt is a function named `prompt`, and PowerShell prints whatever string
it returns. The one in `profile.ps1` shows `user@HOST ~\path> `. The
`user@HOST` part turns red after a failed command (`$?`), and the prompt ends
in `#` instead of `>` when the session is elevated, much like bash's `\u@\h \w\$`.

The prompt abbreviates the home directory and its children. For a user whose
home is `C:\Users\sam`, the sibling `C:\Users\samuel` keeps its full path.

The prompt checks elevation once, when the profile loads, and keeps the
answer in `$ProfileIsAdmin`; a session's elevation can't change.

Fonts with programming ligatures, such as JetBrains Mono, draw some character
pairs as one symbol: `~>` becomes a squiggly arrow, so the home folder's
prompt looked like part of the path. The prompt keeps a space in those
pairs: `~ >` in the home folder, and the same after a path or part ending in
`-`, `=`, `+`, `$`, or `:` (`->`, `=>`). An elevated prompt keeps `] #`
apart after an exit code. Every other prompt is unchanged, and the font keeps
its ligatures everywhere else. In Windows Terminal, the different colors of
the path and `>` don't prevent the ligature.

More parts appear only when they apply, borrowed from Starship's `python`,
`git_branch`, `cmd_duration`, `jobs`, and `status` modules (see the
[Starship guide](../terminal/starship-powershell-guide.md)):

```text
(.venv) sam@WIN11 ~\src\app (main) 12s 1 job [1]>
```

| Part | Shown when | Source |
| -- | -- | -- |
| `(.venv)` | A Python virtual environment is active | `$env:VIRTUAL_ENV_PROMPT`, or the folder name in `$env:VIRTUAL_ENV` |
| `(main)` | Inside a Git repository or worktree | `.git\HEAD`, read directly; a detached HEAD shows 7 hex digits |
| `12s`, `3m5s`, `1h2m` | The last command took 2 seconds or more | The last `Get-History` entry |
| `1 job`, `2 jobs` | Background jobs are still running (`Start-Job`, `Start-ThreadJob`, or a trailing `&`) | `Get-Job -State Running` |
| `[1]` | The last command failed and a native program's exit code is nonzero | `$LASTEXITCODE` |

A venv's `Activate.ps1` normally puts `(.venv) ` in front of the prompt
itself. The profile sets `$env:VIRTUAL_ENV_DISABLE_PROMPT = '1'` so that
the name appears once. Child processes inherit the variable, so a
`cmd.exe` started from this shell also leaves its prompt alone when it runs
`activate.bat`.

Long paths can be shortened to their last folders, like Starship's
`truncation_length`. It's off by default; to turn it on, set it in
`profile.d\90-local.ps1` (§13):

```powershell
$ProfilePromptPathDepth = 3   # C:\src\team\app\lib\util shows as ...\app\lib\util
```

The count starts after the root (`~`, `C:`, or `\\server\share`), and a
path with that many folders or fewer is shown whole.

Inside Windows Terminal (`$env:WT_SESSION` is set), the prompt also tells
Terminal the current folder with the escape sequence `ESC ] 9 ; 9 ; "path" ESC \`,
as Terminal's documentation shows. **Duplicate tab** (`Ctrl+Shift+D`) and
**Duplicate pane** then open in that folder instead of the profile's starting
directory. The sequence is invisible, is part of the returned string rather
than `Write-Host`, and is sent only for file-system locations, not `Env:` or
the registry. A prompt engine that replaces this function, such as Starship,
replaces this too.

`Get-PromptGitBranch` finds the branch the way `git branch --show-current`
would, without starting `git`: it looks for `.git` in the current folder and
each parent, and follows the `gitdir:` line of a `.git` file in a worktree
or submodule. It shows only the branch. Starship's dirty and ahead/behind
markers need `git status`, which is slow in large repositories. On the
reference VM, the whole prompt takes about 2.5 ms per render in PowerShell 7
and 5 ms in 5.1 three folders deep in a repository, and 2 to 3 ms
outside one. A virtual environment and a path depth add less than 0.5 ms.

Two limits:

- Pressing Enter on an empty line runs no command, so the duration and exit
  code of the previous command stay, as the red `user@HOST` does.
- PowerShell keeps `$LASTEXITCODE` until the next native program runs. A
  failed cmdlet after a failed program therefore shows the program's code.
  Starship's `status` module has the same behavior.

Two traps:

- `$?` must be read on the **first line** of `prompt`. Any command before it
  overwrites it.
- Anything printed with `Write-Host` doesn't count as the prompt. Only the
  returned string does, so the function must return something (here `'> '`).

This is the profile's own prompt and doesn't need Starship or any other
tool: it works the same in 5.1, 7, and VS Code. A prompt engine set up in a
later file, such as Starship in `Microsoft.PowerShell_profile.ps1`, replaces
the whole function, including the folder report to Windows Terminal above.

______________________________________________________________________

## 13. profile.d snippets

`profile.ps1` dot-sources every `*.ps1` file in a `profile.d` folder next to
it, in name order, like a `~/.bashrc.d/` loop:

```text
Documents\PowerShell\
├── profile.ps1              shared, kept in git
├── profile.d\
│   ├── 10-git.ps1           shared snippets
│   └── 90-local.ps1         this machine only, not in git
└── Microsoft.PowerShell_profile.ps1
```

Use it for machine-specific values (proxy settings, a work-only module), and
for anything you'd rather not commit. Snippets only run in interactive
sessions, because they load in Part 2. Through the §6 loader, 5.1 reads the
same folder. If a snippet contains a syntax error or throws a terminating
error, the profile warns with its filename and continues with the next snippet.
Any changes the snippet made before it failed stay in the session. To stop
on the first such error, set `$ProfileFailFast = $true` before loading the
profile or in an earlier snippet. The installer uses this setting when it
loads the profile to build the completion cache.

The installer copies `profile.d\90-local.ps1.example`, a commented starting
point (proxy variables, a work module, an extra cached completion, a jump-host
shortcut). Copy it to `90-local.ps1` and edit it. The `.example` extension
keeps it from loading, and in this repository only `*.example` files under
`profile.d` are tracked.

The profile loads files whose extension is exactly `.ps1`. That check matters
on Windows: `-Filter *.ps1` also matches `*.ps1xml` and other longer
extensions that begin with `.ps1`.

______________________________________________________________________

## 14. Startup time

The profile runs before the first prompt in every new tab, so a slow profile
means slow tabs. `profile.ps1` records its own load time:

```powershell
$ProfileLoadMs
```

For r1.3.0 on the reference VM, interactive sessions over `ssh -tt`
recorded **191–232 ms** in PowerShell 7.7.1 and **248–269 ms** in Windows
PowerShell 5.1 (three new sessions each, three cached completion tools).

Numbers like these depend on the machine and on how the session starts, so
compare versions in the same kind of session. Dot-sourcing each version into
a fresh `-NoProfile` session, five runs each, gave these medians:

| Profile version | PowerShell 7 | Windows PowerShell 5.1 |
| -- | --: | --: |
| r1.2.0 as first committed | 141 ms | 259 ms |
| r1.3.0 | 150 ms | 277 ms |

The prompt additions in r1.3.0 cost about 6 ms of that; runs vary by 10 to
20 ms. In r1.2.0, timing each section showed PSReadLine's own setup
(section 2.2 of the file) as the largest single part, about 85 ms. Earlier
figures and their methods are in the
[changelog](powershell-profile-guide-CHANGELOG.md), with each release.

To compare whole-session startup with and without profiles:

```powershell
Measure-Command { pwsh -NoProfile -Command exit } | Select-Object TotalMilliseconds
Measure-Command { pwsh -NoExit -Command exit }   | Select-Object TotalMilliseconds
```

`-NoExit` is included because Part 2 runs only when PSReadLine loads (§3).
The difference includes loading PSReadLine and both profile files. Run both
a few times in the terminal you use: inside an SSH session on the reference
VM the medians were 497 ms and 973 ms in PowerShell 7 (412 ms and 957 ms in
5.1), while a local Windows Terminal tab is typically faster.
Common reasons for a slow profile:

- `Import-Module` of large modules (Az, Microsoft.Graph). Leave them out.
  PowerShell auto-loads a module the first time one of its commands is used.

- Running external programs at load (`git`, `oh-my-posh`, `conda`, `winget`).
  Each one starts a process. Starship's `starship init` is fast, but measure
  it anyway.

- `Get-ChildItem` over network shares or OneDrive placeholders.

- `Update-Help`, update checks, or anything that uses the network.

- Completion scripts loaded at startup (`... completion powershell | Invoke-Expression`): see §10 for the cached, load-on-first-Tab approach.
  An early version of `profile.ps1` checked `Get-ExecutionPolicy` and built a
  closure per cached tool at startup, which cost about 65 ms. Both were
  removed.

The quake window profile in the Windows Terminal guide starts
`pwsh -NoProfile` on purpose, so it opens instantly.

______________________________________________________________________

## 15. Keep the profile in git

Treat `profile.ps1` like a dotfile. This repository's copy is the master.
Two ways to use it:

- **Copy** (what §5 does): simple, and works with OneDrive Documents. After
  editing the master, copy it again.
- **Symbolic link**: the profile path points into a git checkout.
  `New-Item -ItemType SymbolicLink` needs Developer Mode or an elevated
  session:

```powershell
New-Item -ItemType SymbolicLink -Path $PROFILE.CurrentUserAllHosts `
    -Target 'C:\path\to\microsoft\powershell\profile.ps1'
New-Item -ItemType SymbolicLink -Path (Join-Path (Split-Path $PROFILE.CurrentUserAllHosts) 'profile-completion.ps1') `
    -Target 'C:\path\to\microsoft\powershell\profile-completion.ps1'
```

A file checked out by git has no Mark of the Web, so `RemoteSigned` accepts
it. Tested on the reference VM (elevated session), in both editions:

- `$ProfileSource` and `$PSScriptRoot` are the **link's** path, not the
  target's. `profile.d` is therefore read from `Documents\PowerShell\profile.d`,
  next to the link, not from the checkout. `Edit-Profile` opens the link,
  and editors follow it to the checkout file.
- A Mark of the Web on the **target** still blocks the profile under
  `RemoteSigned`, even when it's loaded through the link.

If you use the symlink route with OneDrive Documents, OneDrive syncs the
link, not the file it points to (not tested here). `Install-Profile.ps1`
copies; it doesn't create links.

______________________________________________________________________

## 16. Test the profile

`tests\` holds a Pester test suite for the shared profile, its completion
script, and the installer. Run it after every change, in
**both** editions:

```powershell
pwsh -NoProfile -File .\tests\Invoke-Tests.ps1
powershell -NoProfile -File .\tests\Invoke-Tests.ps1
```

The same script runs the tests everywhere. A separate, quick check covers the
links and the shell script:

```mermaid
---
# Explicit class colors at the bottom supplement the theme; changing only
# the theme will not recolor those classes. Light default: export on white.
config:
  # The only built-in theme meant to be customized.
  theme: base
  # Stabilize the selector/shape contract; Mermaid 12 defaults to neo.
  look: classic
  # ELK is the default; also check a dagre copy, which Mermaid 11 hosts
  # without ELK draw instead. No curve is set: ELK ignores it.
  layout: elk
  # Hex colors are quoted: an unquoted # starts a YAML comment.
  # Set every variable the diagram relies on: hosts such as VS Code pass their
  # own theme colors, and front matter overrides only the keys it names.
  themeVariables:
    darkMode: false
    background: "#ffffff"
    primaryColor: "#eff6ff"
    primaryTextColor: "#0f172a"
    primaryBorderColor: "#2563eb"
    secondaryColor: "#f1f5f9"
    tertiaryColor: "#f8fafc"
    mainBkg: "#eff6ff"
    nodeBorder: "#2563eb"
    textColor: "#0f172a"
    titleColor: "#0f172a"
    lineColor: "#64748b"
    edgeLabelBackground: "#ffffff"
    clusterBkg: "#f8fafc"
    clusterBorder: "#64748b"
    noteBkgColor: "#fefce8"
    noteTextColor: "#0f172a"
    noteBorderColor: "#a16207"
  flowchart:
    nodeSpacing: 35
    rankSpacing: 55
    # The default, 200, breaks file names at their hyphens.
    wrappingWidth: 300
---
%% How changes are tested: three ways to start the profile tests, and the
%% separate repository check. Sources: the two files in .github/workflows,
%% tests/run-on-vm.sh, and tests/Invoke-Tests.ps1. Update it with them.
flowchart TB
  %% 0. White card behind everything, so the diagram reads on a dark page.
  subgraph SG_CARD[" "]
    direction TB

    %% 1. What starts a check.
    START_PROMPT_01["You, at a<br/>Windows prompt"]
    START_LINUX_01["You, on Linux"]
    START_PUSH_01["Push to main<br/>or pull request"]

    %% 2. What runs it. Untitled groups would add nothing: labels name the files.
    RUN_VM_01["run-on-vm.sh<br/>both editions over SSH"]
    RUN_WINDOWS_01["powershell-tests.yml<br/>both editions on GitHub"]
    RUN_REPO_01["repository-checks.yml<br/>Linux, on GitHub"]
    RUN_TESTS_01["Invoke-Tests.ps1<br/>one edition per run"]

    %% 3. The checks, and what each one reads.
    CHECK_PESTER_01["Pester<br/>profile and installer tests"]
    CHECK_LINT_01["PSScriptAnalyzer<br/>lint of the scripts"]
    CHECK_LINKS_01["check-links.py<br/>links in every Markdown file"]
    CHECK_SHELL_01["bash -n and ShellCheck<br/>run-on-vm.sh"]

    %% 4. Profile tests: every route runs the same script.
    START_PROMPT_01 edge_prompt_tests@--> RUN_TESTS_01
    START_LINUX_01 edge_linux_vm@--> RUN_VM_01
    RUN_VM_01 edge_vm_tests@--> RUN_TESTS_01
    START_PUSH_01 edge_push_windows@-->|"if powershell\ or<br/>this workflow changed"| RUN_WINDOWS_01
    RUN_WINDOWS_01 edge_windows_tests@--> RUN_TESTS_01
    RUN_TESTS_01 edge_tests_pester@--> CHECK_PESTER_01
    RUN_TESTS_01 edge_tests_lint@--> CHECK_LINT_01

    %% 5. Repository check: no Windows needed.
    START_PUSH_01 edge_push_repo@-->|"always"| RUN_REPO_01
    RUN_REPO_01 edge_repo_links@--> CHECK_LINKS_01
    RUN_REPO_01 edge_repo_shell@--> CHECK_SHELL_01
  end

  %% 6. Node roles: pale fill, dark text, mid-tone border (template colors).
  classDef nodeStart fill:#ecfeff,stroke:#0e7490,color:#164e63,stroke-width:2px
  classDef nodeScript fill:#eff6ff,stroke:#2563eb,color:#1e3a8a,stroke-width:2px
  classDef nodeCheck fill:#f0fdfa,stroke:#0f766e,color:#134e4a,stroke-width:2px
  classDef edgeFlow stroke:#64748b,stroke-width:2px
  classDef groupCard fill:#ffffff,stroke:none

  %% 7. Assignments: keep these synchronized when renaming elements.
  class START_PROMPT_01,START_LINUX_01,START_PUSH_01 nodeStart
  class RUN_VM_01,RUN_WINDOWS_01,RUN_REPO_01,RUN_TESTS_01 nodeScript
  class CHECK_PESTER_01,CHECK_LINT_01,CHECK_LINKS_01,CHECK_SHELL_01 nodeCheck
  class SG_CARD groupCard

  class edge_prompt_tests,edge_linux_vm,edge_vm_tests,edge_push_windows edgeFlow
  class edge_windows_tests,edge_tests_pester,edge_tests_lint edgeFlow
  class edge_push_repo,edge_repo_links,edge_repo_shell edgeFlow
```

**Legend:** cyan boxes start a check, blue boxes are the scripts and workflows
that run it, and green boxes are the checks, each with what it covers.

| File | What it checks |
| -- | -- |
| `tests\Profile.Tests.ps1` | ASCII-only and parse checks; prompt path abbreviation and depth, the space that stops `~>` and similar ligatures, virtual environment, Git branch (repository, worktree, detached HEAD), duration, running jobs, exit code, and the Windows Terminal folder report; `$ProfileVersion` equals the guide's `Version` and the changelog's top entry; the Part 1/Part 2 split in a fresh `-NoProfile` process; PSReadLine options and the history handler; every function name resolves and clashes with no built-in alias; each command's behavior in a scratch folder and git repository; `cd`, `..`, and `...` listing only when typed at the prompt, in a child process; `rm` with `-rf`, `-fr`, `-r -f`, `-r -fo`, `-WhatIf`, pipeline input, and plain `Remove-Item` behavior without flags, in a child process; every completer through `TabExpansion2`; `Update-ProfileCompletion` and the stand-in, for each installed tool; one refused attempt per session for an unsigned cached script under `AllSigned` |
| `tests\Install-Profile.Tests.ps1` | `-WhatIf` changes nothing; install, re-run (idempotent), backup and `-Uninstall` restore, a foreign loader, Mark of the Web removal, `-SkipLoader`, the loader working in real 5.1, building the completion cache, rollback after a completion-only update, rollback after a failed update and a retry, and preservation of working completions after a failed refresh |
| `tests\Invoke-Tests.ps1` | Runs both with Pester, then PSScriptAnalyzer over the scripts. The exit code is the number of failures plus findings, capped at 255. A Pester run that returns no result counts as a failure. `-ReportPath` also writes a JUnit XML report |
| `tests\PSScriptAnalyzerSettings.psd1` | The analyzer rules that are excluded, each with its reason |
| `tests\run-on-vm.sh` | From Linux: copies this folder to a Windows machine over SSH, runs `Invoke-Tests.ps1` in both editions, cleans up |

You can run `.\tests\Invoke-Tests.ps1` from your own prompt: in an
interactive session it starts a fresh `-NoProfile` process, so the tests don't
change that session's history path, keys, or completers. `Invoke-Pester` run
directly does load the profile into the current session; it puts back only the
history path and `PROFILE_COMPLETION_CACHE`.

Nothing in the tests touches your real profile, history, or cache. The
installer tests install into a scratch Documents folder (`-DocumentsPath`),
history goes to a scratch file, and the cache to
`$env:PROFILE_COMPLETION_CACHE`. Tests that need something missing
(`pip`, `gh`, a WSL distribution, admin rights for `flushdns`) are skipped,
not failed. Things the tests can't do for real (`open`, `admin`, `tail -f`,
`Edit-Profile`) are checked with Pester mocks: the right command is called
with the right arguments. A fixture editor also records the arguments passed
for quoted editor and profile paths.

**Requirements:** Pester 5 or later and PSScriptAnalyzer. If PSScriptAnalyzer
is missing, the runner warns and skips linting; with `-RequireAnalyzer`, which
CI and `run-on-vm.sh` use, that counts as a failure. Windows PowerShell
5.1 ships Pester 3.4, which is too old. Install both once, elevated, into the
folder both editions read:

```powershell
Save-PSResource -Name Pester, PSScriptAnalyzer -Path 'C:\Program Files\WindowsPowerShell\Modules' -TrustRepository
```

On the reference VM this installed Pester 6.3.0 and PSScriptAnalyzer 1.25.0.
Both load in 5.1 and 7.

From a Linux machine with SSH access to the Windows one:

```bash
PROFILE_TEST_VM=user@win11 tests/run-on-vm.sh            # Normal output
PROFILE_TEST_VM=user@win11 tests/run-on-vm.sh Detailed   # every test name
```

`PROFILE_TEST_SSH_OPTS` passes extra `ssh`/`scp` options (key file, known
hosts file). The script exits 0 only if both editions pass.

### Continuous integration

Every push and pull request that changes `powershell\` also runs the suite on
a GitHub-hosted Windows runner, once in PowerShell 7 and once in Windows
PowerShell 5.1
([`.github/workflows/powershell-tests.yml`](../.github/workflows/powershell-tests.yml)).
It installs the same Pester and PSScriptAnalyzer versions as the reference
VM and keeps each edition's JUnit report (see Test reports below) as a run
artifact. The runner's PowerShell 7 can be a different minor version from
the VM's, which is useful extra coverage.

The runner is elevated, and so are SSH sessions on the VM. The prompt tests
therefore don't rely on the session: they set `$ProfileIsAdmin` (§12) to
check both the `>` and the `#` prompt. Tools that aren't on the runner (WSL,
and some completion tools) are skipped, not failed. Windows Terminal isn't
available on the runner; the Duplicate tab behavior in §12 was checked by
hand on the reference VM.

A second, short workflow
([`.github/workflows/repository-checks.yml`](../.github/workflows/repository-checks.yml))
runs on every push and pull request. It checks that relative links in all
Markdown files, including `#section` links, lead to a tracked file and a real
heading, and runs `bash -n` and ShellCheck on `run-on-vm.sh`. To check the
links yourself, run `python3 .github/scripts/check-links.py` from the
repository root.

### Test reports

To keep a machine-readable record of a run, ask for a JUnit XML report. On
Windows, give `Invoke-Tests.ps1` a file path, relative to the current
directory:

```powershell
pwsh -NoProfile -File .\tests\Invoke-Tests.ps1 -ReportPath '.\reports\pwsh.xml'
```

From Linux, give the harness a local folder. It receives `pwsh.xml` for
PowerShell 7 and `powershell.xml` for Windows PowerShell 5.1:

```bash
PROFILE_TEST_VM=user@win11 PROFILE_TEST_REPORT_DIR='./private/test reports/run-01' tests/run-on-vm.sh Detailed
```

Reports are optional; without the option nothing changes. The harness
deletes earlier `pwsh.xml` and `powershell.xml` in the folder first, and
downloads each report to a temporary file before renaming it, so a file
under the final name always comes from this run. A report that can't be
written or downloaded counts as a failure, and the harness names the
edition. Pester returns no result at all when it can't write the report,
so that run fails even if every test passed.

The report holds only Pester's results. PSScriptAnalyzer findings appear in
the console (`PSScriptAnalyzer: N finding(s)`) and in the exit code, never
in the XML. A run that failed while its report shows no failures failed on
an analyzer finding.

The XML totals don't match the console summary one for one (Pester 6.3.0):

- Tests under a failed `BeforeAll` are failed test cases with the message
  "This test should run but it did not".
- A test file that fails to load gets its own `<testsuite>` with
  `errors="1"` and one failed test case named after the file, with no
  message; the cause is only in the console. Pester 5 leaves such a file
  out and only counts it in the root `errors`.
- Skipped tests are `skipped` on each `<testsuite>` and `disabled` on the
  root `<testsuites>`.
- Each `<testsuite>` is named after the full path of its test file; under
  the harness that includes the remote scratch folder.

Two lessons from writing the suite:

- **Don't set `$ErrorActionPreference = 'Stop'` script-wide in a test
  runner** that exercises completers: in 5.1 it changes how gh's completer
  behaves (§10).
- **On an array, `.Address` is a method.** `(ipa).Address` returned .NET's
  `Array.Address()` instead of each row's `Address` property. Use
  `ipa | ForEach-Object Address`. Member enumeration loses to the array's own
  members.

______________________________________________________________________

## 17. Verify the setup

In a new Windows Terminal tab (PowerShell 7), and again in Windows PowerShell
5.1 if you installed the loader:

- [ ] `Test-Path $PROFILE.CurrentUserAllHosts` returns `True`.
- [ ] `$ProfileSource` names the PowerShell 7 `profile.ps1`, in both
  editions.
- [ ] `$ProfileLoadMs` is set (Part 2 ran) and is a reasonable number.
- [ ] `Get-Command ll, mkcd, mcd, cd, touch, which, Edit-Profile` lists all seven, with `cd` pointing to `Enter-Location`.
- [ ] `Get-Command grep, df, ports, hist, glog` shows all five as
  `Function`, and `Get-Command gl` still shows the built-in `Get-Location`
  alias.
- [ ] `(Get-PSReadLineOption).EditMode` is `Emacs`, and
  `(Get-PSReadLineOption).MaximumHistoryCount` is `10000`.
- [ ] Typing `git` then Up arrow cycles only through history lines that
  start with `git`.
- [ ] `Get-Command curl` shows `curl.exe` (an `Application`), not an alias.
- [ ] `Get-Variable __profile*` returns nothing (no helper variables left
  behind).
- [ ] `pwsh -Command 'Get-Command ll -ErrorAction SilentlyContinue'` prints
  nothing: Part 2 is skipped for non-interactive sessions.
- [ ] `pwsh -Command '$env:EDITOR'` prints the editor: Part 1 still runs.
- [ ] `$ProfileVersion` matches the `Version` at the top of this guide.
- [ ] `git switch <Tab>` offers your branches, and `ssh <Tab>` your
  `~/.ssh/config` hosts.
- [ ] `Update-ProfileCompletion` lists each tool as `cached` or
  `not installed`, and `gh <Tab>` (if gh is installed) completes
  subcommands. If a tool reports `failed`, its last working cache is preserved.
- [ ] ` echo test` (with a leading space) doesn't appear at the end of
  `(Get-PSReadLineOption).HistorySavePath`.
- [ ] `.\tests\Invoke-Tests.ps1` passes in both editions (§16).

Results on the reference VM (both editions, through a real terminal over
SSH, and the full test suite) are in the changelog.

______________________________________________________________________

## 18. Troubleshooting

| Symptom | Likely cause | Fix |
| -- | -- | -- |
| `profile.ps1 cannot be loaded because running scripts is disabled` | Execution policy is `Restricted` for this edition | `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` in *this* edition (§4). |
| `profile.ps1 cannot be loaded ... is not digitally signed` | The file has the Mark of the Web | `Unblock-File $PROFILE.CurrentUserAllHosts` (§4). |
| Profile works in Terminal but not in VS Code, or the reverse | The setting is in a CurrentHost file | Move it to `profile.ps1` (CurrentUserAllHosts) (§2). |
| Profile works in 7 but not 5.1 | Different folder, or the 5.1 loader is missing | Check `$PROFILE.CurrentUserAllHosts` in 5.1, then add the loader (§6). |
| Garbled characters or parse errors only in 5.1 | Non-ASCII text in a BOM-less file | Remove the non-ASCII characters, or save the file as UTF-8 with BOM (§6). |
| A script or scheduled task behaves differently from the console | It runs your profile | Add `-NoProfile` to the command line; keep output out of Part 1 (§3). |
| `ll -Recurse` errors with "not recognized" | `ll` was defined with `Set-Alias` and arguments | Make it a function with `@args` (§9). |
| Prompt isn't `user@HOST ~\path>` | A prompt engine (Starship, Oh My Posh) set up in `Microsoft.PowerShell_profile.ps1`, which loads last | Remove its line from that file and open a new tab (§12). |
| `$env:` change not seen by another program | `$env:` is process-only | Use `[Environment]::SetEnvironmentVariable(..., 'User')` and open a new window (§7). |
| New tabs open slowly | Something heavy in the profile | Compare `$ProfileLoadMs` and the §14 timings; remove imports and external calls. |
| Removed something from the profile but it's still there | It's still defined in the open session | Open a new tab. Reloading doesn't remove definitions (§9). |
| `Install-Profile.ps1 cannot be loaded ... not digitally signed` | The folder came from a ZIP download (Mark of the Web) | Read the scripts, then `Get-ChildItem -Recurse \| Unblock-File` in the folder (§5). |
| `ssh <Tab>` offers files, not hosts | No `~/.ssh/config`, or only `Host *` patterns in it | `Get-SshConfigHost` shows what was found (§10). |
| `gh <Tab>` (or kubectl, uv...) offers files | Not cached yet | Run `Update-ProfileCompletion`, then open a new tab (§10). |
| `gh <Tab>` offers files, and `Get-ExecutionPolicy` says `AllSigned` | The cached script is unsigned, so it's refused | Expected. Refreshing the cache doesn't help (§4). |
| `gh <Tab>` works in 7 but not in 5.1 | `$ErrorActionPreference = 'Stop'` set somewhere | Leave it at `Continue` in interactive sessions (§10). |
| PowerShell 7 errors about format or type files under `AllSigned` | The Microsoft Store build of PowerShell 7 | Use the MSI or WinGet build on `AllSigned` machines (§4). |
| Profile refused after editing under `AllSigned` | The edit invalidated the signature | Sign it again with `Set-AuthenticodeSignature` (§4). |

______________________________________________________________________

## References

- [about_Profiles](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_profiles):
  profile paths, load order, `-NoProfile`, remote sessions.
- [about_Execution_Policies](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies):
  scopes, `RemoteSigned`, Mark of the Web, per-edition settings.
- [about_pwsh](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_pwsh):
  `-NoProfile`, `-Login` (Linux and macOS only), `-NoExit`.
- [PSReadLine: Set-PSReadLineOption](https://learn.microsoft.com/powershell/module/psreadline/set-psreadlineoption)
  and [about_PSReadLine](https://learn.microsoft.com/powershell/module/psreadline/about/about_psreadline):
  options, key handlers, history, and sensitive-history filtering.
- [about_Parameters_Default_Values](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_parameters_default_values)
- [Register-ArgumentCompleter](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/register-argumentcompleter)
  and [TabExpansion2](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/tabexpansion2):
  native and parameter completers, testing completion.
- [winget command-line completion](https://learn.microsoft.com/windows/package-manager/winget/tab-completion)
  and [dotnet tab completion](https://learn.microsoft.com/dotnet/core/tools/enable-tab-autocomplete):
  the documented completer snippets used in `profile.ps1`.
- [about_Signing](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_signing)
  and [Set-AuthenticodeSignature](https://learn.microsoft.com/powershell/module/microsoft.powershell.security/set-authenticodesignature):
  signing for `AllSigned`.
- [Pester](https://pester.dev/docs/quick-start) and
  [PSScriptAnalyzer](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/overview):
  the test suite (§16).
- [ssh_config(5)](https://man.openbsd.org/ssh_config): `Host`, `Include`, and
  first-value-wins, as `Get-SshConfigHost` reads them.
- [about_Command_Precedence](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_command_precedence):
  alias, function, cmdlet, external program.
- [about_Prompts](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_prompts)
- [Environment.SetEnvironmentVariable](https://learn.microsoft.com/dotnet/api/system.environment.setenvironmentvariable)
- Companion: [Starship prompt guide](../terminal/starship-powershell-guide.md),
  [Windows Terminal guide](../terminal/ms-terminal-json-settings.md),
  [PowerShell Script Guide](Powershell-Script-Guide.md).
