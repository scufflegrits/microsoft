---
Title: PowerShell Profile Guide — .bashrc and .profile for Windows
Version: r2.4.5
Updated: 2026-12-21
Scope: Windows 11, PowerShell 7.6 or later
Reference build: PowerShell 7.7.1 (Microsoft Store), PSReadLine 2.4.5, Windows 11 24H2
Companion: powershell-profile-cheat-sheet, starship-powershell-guide, ms-terminal-json-settings
Topics: $PROFILE, profile scopes, load order, execution policy, Mark of the Web, environment variables, PATH, PSReadLine, aliases, functions, $PSDefaultParameterValues, prompt, profile.d, startup time, non-interactive sessions, Linux-style commands, git shortcuts, tab completion, Install-Profile.ps1, Pester tests, PSScriptAnalyzer, code signing, AllSigned, symbolic links
---

# PowerShell Profile Guide — .bashrc and .profile for Windows

> PowerShell's version of `~/.bashrc` and `~/.profile` is a script named by
> `$PROFILE`. This guide maps the bash startup files to PowerShell's profile
> files, explains when each one runs, and walks through `profile.ps1`, the
> annotated profile for PowerShell 7.6 or later. For a command list, see
> the [cheat sheet](powershell-profile-cheat-sheet.md). Where its ideas came
> from is in the [README](README.md#credits).

## Table of Contents

- [1. Bash startup files and their PowerShell equivalents](#1-bash-startup-files-and-their-powershell-equivalents)
- [2. The four profile files](#2-the-four-profile-files)
- [3. When profiles run (and when they don't)](#3-when-profiles-run-and-when-they-dont)
- [4. Execution policy and blocked profiles](#4-execution-policy-and-blocked-profiles)
- [5. Install the profile](#5-install-the-profile)
- [6. Windows PowerShell 5.1](#6-windows-powershell-51)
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

What these paths mean in practice:

- PowerShell 7 stores your profiles under `Documents\PowerShell`.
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
`Documents\PowerShell\profile.ps1` ran before `Microsoft.PowerShell_profile.ps1`.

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
of an interactive session. Measured on the reference VM, in PowerShell 7:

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
run, and downloaded scripts must be signed. To set it for your user in PowerShell 7, run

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
the Trusted Publishers store. Sign the profile and completion script with a
code-signing certificate:

```powershell
$cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Select-Object -First 1
Set-AuthenticodeSignature -FilePath $PROFILE.CurrentUserAllHosts -Certificate $cert
Set-AuthenticodeSignature -FilePath (Join-Path (Split-Path $PROFILE.CurrentUserAllHosts) 'profile-completion.ps1') -Certificate $cert
Get-AuthenticodeSignature $PROFILE.CurrentUserAllHosts    # Status should be Valid
```

Tested on the reference VM with a self-signed code-signing certificate
trusted in the machine's Root and TrustedPublisher stores:

- **A signed profile loads under `AllSigned`.**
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
  After correcting a load failure, open a fresh shell to retry. The other
  completers are defined in the signed scripts and still work.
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
undo it. Run it from a checkout of this folder, in PowerShell 7.6 or later:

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
profile           installed r2.4.5              C:\Users\you\Documents\PowerShell\profile.ps1
profile.d example copied                        C:\Users\you\Documents\PowerShell\profile.d\90-local.ps1.example
completion cache  cached: gh, starship, uv
```

The installer checks execution policy and warns if it could block the
profile. If you downloaded a ZIP, review its contents before unblocking the
scripts in the extracted folder with `Get-ChildItem -Recurse | Unblock-File`.

The installer manages `profile.ps1` and `profile-completion.ps1` together.
Keep both source files in the same folder. When either changes, the installer
saves the previous files in a numbered folder under
`Documents\PowerShell\profile-backups` and verifies the copies. It records
which files were absent. It installs the completion script first, then the
profile, and removes the Mark of the Web from the installed scripts.

If the files already match, running the installer again creates no backup.
It still unblocks marked scripts, copies missing `profile.d\*.example` files
and builds the completion cache in a fresh `pwsh` process. Existing examples,
your own snippets and `Microsoft.PowerShell_profile.ps1` stay in place.
`-SkipCompletionCache` skips the build. A cache error leaves the installation
in place. In a new tab, run `Update-ProfileCompletion` to retry that step.

#### Undo one update

```powershell
.\Install-Profile.ps1 -Undo -WhatIf
.\Install-Profile.ps1 -Undo
```

Each undo restores the state just before the latest active update. For
example, if you installed A, updated to B and then C, one undo takes you
back to B. A second takes you back to A. Undoing A restores the files that
were there before A, or removes the scripts if you started with none.

#### Removing the profile completely

Run `.\Install-Profile.ps1 -Uninstall` once. To preview it, add `-WhatIf`.
This restores the files present before the first installation in the
current history, even after several updates. If you started with a personal
profile, open a new tab to check that it loads. If you upgraded from r1,
the restored profile may be r1 itself. See the
[upgrade note](powershell-profile-guide-CHANGELOG.md#upgrading-from-r140).

Uninstall prints the backup path and keeps the numbered folders. A future
install starts a new history. Keep the folder intact while you need recovery.
After uninstall, you can optionally remove old backups, unused snippets in
`profile.d` and the cache under `%LOCALAPPDATA%\PowerShellProfile` after
checking for files you want to keep.

#### Edits and interrupted runs

Both recovery commands check both files and the required backups first.
If you edited a managed file, recovery stops with exit code 1. Move the edited
file somewhere safe and retry. A missing file can be restored. A file already
at the requested contents needs no further write. Recovery verifies the file
bytes and presence. It cannot guarantee restoration of every file attribute.

Only one installer at a time can change a Documents folder, even from another
session such as SSH. A second one stops and changes nothing.

If an update fails, the installer attempts to put the original files back.
If interrupted, run the same command again. The installer can discard an
unused backup or finish the interrupted installation from its saved copies.
If it finds an unexpected edit or damaged recovery data, it stops and names
the affected path. Preserve the files and the backup folder for inspection.

If OneDrive syncs your Documents folder, the installer works with files that
are on the PC. If it needs one that is online-only and can't be read, it stops
before changing anything: in File Explorer, choose **Always keep on this
device** for the `PowerShell` folder and run it again. This was tested with
files made through the Windows feature that OneDrive uses, not with OneDrive
itself. The installer refuses junctions, symbolic links and other links among
the files it manages and at the `PowerShell` folder itself. An install also
refuses a linked `profile.d`; undo and uninstall don't use that folder.

With `-Confirm`, settling an interrupted install and applying another update
are separate decisions. Declining the second leaves the first completed.
Even if the source checkout has moved, the interrupted step can finish.
The command then reports a missing source and exits 1 without another update.
Undo and uninstall need no checkout beyond the installer itself. Each checks
and confirms the interrupted step and recovery together. Use `-WhatIf` to
preview the outcome without changing files.

### Installing by hand

Manual copies stay in a separate `manual-<date-time>` folder. The installer
ignores these folders. Restore them by hand if needed.

```powershell
$source = 'C:\path\to\microsoft\powershell\profile.ps1'
$target = $PROFILE.CurrentUserAllHosts
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
$completionSource = Join-Path (Split-Path -Parent $source) 'profile-completion.ps1'
$completionTarget = Join-Path (Split-Path -Parent $target) 'profile-completion.ps1'
$manual = Join-Path (Split-Path -Parent $target) "profile-backups\manual-$(Get-Date -Format yyyyMMdd-HHmmss)"
New-Item -ItemType Directory -Path $manual -ErrorAction Stop | Out-Null
foreach ($path in $target, $completionTarget) {
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination $manual -ErrorAction Stop
    }
}
Copy-Item -LiteralPath $completionSource -Destination $completionTarget
Unblock-File -LiteralPath $completionTarget
Copy-Item -LiteralPath $source -Destination $target
Unblock-File -Path $target
```

In a new tab, run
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
- Machine-only snippets (§13) go in the checkout's `profile.d` folder, where
  Git ignores them.
- In a new tab, run `Update-ProfileCompletion` once (§10).
- `git pull` updates it. To stop using it, delete the line.

Keep the checkout on a local drive: the files are read each time a tab opens.

______________________________________________________________________

## 6. Windows PowerShell 5.1

Windows still includes `powershell.exe` for older administration tools and
modules. Its user profiles live in `Documents\WindowsPowerShell`. It uses
different execution policy settings and aliases such as `curl` for
`Invoke-WebRequest`.

Run `pwsh.exe` for this profile. If an older installation left a loader in
`Documents\WindowsPowerShell\profile.ps1`, check its contents and remove
it only if it is the loader this project installed. The installer warns when
it finds that loader and prints a command that renames it, but leaves the
file alone. The last release for 5.1 is `profile-r1.4.0`.

`powershell` always starts 5.1, even when PowerShell 7 is installed. Run
scripts that need 7 with `pwsh`:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\myscript.ps1
```

If you often type `powershell` out of habit, run `psdefault 7` once. At a
PowerShell 7 prompt, `powershell` then starts `pwsh`. Run `psdefault` to see
the current choice and `psdefault 5` to undo it. The details:

- It is an alias, so `powershell.exe` still starts 5.1.
- Command Prompt, the Run box, shortcuts, scheduled tasks and 5.1 prompts
  don't load this profile and still start 5.1.
- Scripts run from that prompt see the alias too.
- `pwsh` treats a bare argument as a file. Use `powershell -Command "Get-Date"`,
  not `powershell "Get-Date"`.
- The choice is the file `%LOCALAPPDATA%\PowerShellProfile\powershell-7`.

______________________________________________________________________

## 7. Environment variables and PATH

`$env:NAME = 'value'` sets a variable for the current process and anything it
starts. It does the same job as `export` in a startup file, and setting it in
the profile makes it effectively permanent for your shells:

```powershell
$env:EDITOR = 'code --wait'
```

`Edit-Profile` passes the configured options to the editor and appends the
profile path as one argument. Quote an executable path containing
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
Set-PSReadLineKeyHandler -Key Tab       -Function Complete
Set-PSReadLineKeyHandler -Key Ctrl+Spacebar -Function MenuComplete
```

| Setting | bash equivalent |
| -- | -- |
| `-EditMode Emacs` | readline's default emacs mode: Ctrl+A/E/K/U/W, Alt+F/B, Ctrl+R. The Windows default is `Windows` mode (Ctrl+C/V/Z). |
| `-HistoryNoDuplicates` | `HISTCONTROL=ignoredups` |
| `-MaximumHistoryCount 10000` | `HISTSIZE=10000` |
| `HistorySearchBackward` on Up | `"\e[A": history-search-backward` in `~/.inputrc` |
| `Complete` on Tab | `TAB: complete` |
| `MenuComplete` on Ctrl+Spacebar | Selectable completion menu |

On PSReadLine 2.1 and later, the profile also shows history predictions in
`ListView`. This keeps history suggestions visually separate from filename
completion. Tab uses Bash-style prefix completion; Ctrl+Space opens the
selectable completion menu.

**Optional: suggestions as you type.** `installdeps` installs Microsoft's
[CompletionPredictor](https://github.com/PowerShell/CompletionPredictor)
module for your user from the PowerShell Gallery, after checking its
signature. When it is installed, the profile adds its suggestions to the list:
`Get-Process -Na` suggests `Get-Process -Name`, and paths work too. It doesn't
suggest command names. For those, press Tab. `installdeps -WhatIf` previews the
step. The module goes in `Documents\PowerShell\Modules`, which OneDrive can
copy to your other PCs. To remove it, run
`Uninstall-PSResource CompletionPredictor` and open a new tab.

**Optional: winget hints for missing commands.** `installdeps CommandNotFound`
installs Microsoft's
[WinGet Command Not Found](https://github.com/microsoft/winget-command-not-found)
module. Typing `jq` when it isn't installed then shows
`winget install --id jqlang.jq` below the error. It only suggests; it never
installs the tool. The details:

- The profile loads it on another thread, so the prompt doesn't wait. A command
  typed in the first moments of a new tab can miss its hint.
- If `$PROFILE` already imports the module, as PowerToys can set up, the profile
  leaves the loading to that line.
- It takes about 51 MB in `Documents\PowerShell\Modules`, mostly for
  `Microsoft.WinGet.Client`. Consider that before using it where OneDrive syncs
  Documents.
- The strict signature check that `installdeps` uses for CompletionPredictor can
  refuse this module, because its catalog file is signed with a certificate
  Windows may not trust. Instead, every code file must have a valid signature
  from Microsoft, or from the .NET Foundation for `Newtonsoft.Json.dll`. The
  catalog and other data files aren't checked.
- To remove it, close other PowerShell windows, run
  `Uninstall-PSResource Microsoft.WinGet.CommandNotFound, Microsoft.WinGet.Client -Scope CurrentUser`
  in `pwsh -NoProfile`, and open a new tab. Leave out the second name if you use
  that module yourself.

History is saved across sessions in `(Get-PSReadLineOption).HistorySavePath`,
one file per host, like `~/.bash_history`. The file is named after the host
(`ConsoleHost_history.txt`). Since 2.2, PSReadLine leaves out of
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
PSReadLine's built-in secret filter still applies to every other line.
Older versions can only keep or drop a line, so the profile drops it.

The reference shell loaded PSReadLine 2.4.5, which PowerShell 7.6.10 also
includes. The profile checks the loaded version because
a user-installed module can override the bundled one. History prediction
requires 2.1 or later and can fail if output is redirected or the console
lacks virtual terminal support. The profile handles that failure. Engine
history and PSReadLine history each have a limit of 10,000 entries.

Prediction is a console feature: a non-interactive test process may not
support it, even when it imports PSReadLine and dot-sources the profile. In
that case the guarded setting leaves prediction disabled for that process.
Verify the configured `History` source and `ListView` style in an interactive
terminal; a PTY-backed SSH session is suitable for this check.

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
| System (2.6) | `sysinfo`, `df`, `uptime`, `pgrep`, `pkill`, `env`, `path`, `export`, `admin`, `color`, `tabglow`, `title`, `psdefault`, `psmodules`, `installdeps` |
| Network and history (2.7) | `ports`, `ipa`, `tn`, `flushdns`, `hist`, `sshkeys`, `sshcopyid` (and `ssh-copy-id`), `sshconfig`, `puttysessions` |
| Git (2.8) | `gs`, `ga`, `gd`, `gb`, `gsw`, `glog`, `gpl`, `gpu` |
| Prompt (2.11) | `promptstyle` |

### Built-in profile help

Type `h` at an interactive prompt. `aliashelp` and `Show-ProfileHelp` open the
same menu. Try `h file` for files and search, `h sys` for system commands,
`h net` for networking and history, `h ssh` for SSH keys, `h git` for Git or
`h term` for keys,
completion, the prompt, and the tab's color and title. You can also type `filehelp`,
`syshelp`, `nethelp`, `sshhelp`, `githelp` or `termhelp` directly. Names ignore case.

`h githelp` opens the Git topic. Other queries search the topics and the
menu's Profile section for literal text, ignoring case. Exact command
matches come first. For example, `h ..` puts the parent folder command
ahead of filenames ending in dots. Each matching row appears once.

```powershell
h grep                  # search commands and examples
h 'git switch'          # one quoted phrase
h '$Profile'            # keep the dollar sign literal
h '-r'                  # search for a flag
h | grep git            # filter the menu only
nethelp | grep ssh      # filter one topic
$lines = h -Plain       # capture without terminal colors
h git -Plain > git.txt
```

Use one query. `h git switch` has an extra argument. `githelp grep`
and even `githelp ''` are errors because topic shortcuts take no query.
An unquoted `-r` is an unknown parameter, `-o` is ambiguous and `-p` means
`-Plain`. For a variable, use `Show-ProfileHelp -Query $topic`. PowerShell
reports `&` as the invocation name for indirect calls like `& $name`,
so the function cannot identify a topic alias that way.

Pipelines receive plain strings. In an 80-column window the default display
of a `grep` match can wrap the right border. Use `(h | grep git).Line`
or `(nethelp | grep ssh).Line` to display the matched strings directly.

Include `-Plain` when assigning or
redirecting output because those calls can look like direct display.
At 80 columns or more the boxes are 80 columns wide. Narrower windows
get wrapped text with a minimum layout width of 20. The fallback is 60
if the host cannot supply a width. Set `$ProfileHelpWidth = 60` in
`profile.d\90-local.ps1` to fix the width. Zero or an invalid setting
restores automatic detection.

**History shortcut.** In interactive sessions `h 5` searches for 5 and
`h -Count 5` errors. Use `history 5` to see entry 5, `history -Count 5`
for the last five entries and `r N` to run entry N again. To keep `h` for
history, put `Set-Alias h Get-History` in `profile.d\90-local.ps1`.
`aliashelp` still works. Without PSReadLine the profile leaves `h` alone.

**Maintaining the table.** `Show-ProfileHelp` reads its pipe-delimited
table only when called. Add one line in the appropriate section. For
example, the two names for creating a folder share this row.

```text
file|Folders|Command|mkcd,mcd|mkcd / mcd DIR|Create a folder and enter it
```

The fields are topic, section, kind, command names, usage and description.
Double-quote fields containing a pipe. Allow 26 columns for usage and 49
for the description. Keep examples and optional completion tools separate
from commands. Add new functions to the test inventory and check alias
targets. Classify internal helpers explicitly. Cached suggestions require
installed tools and a refresh as described in §10.

### Choosing names that don't clash

PowerShell decides which command a name runs in this order: **alias, then
function, then cmdlet, then external program**. A function with the same name
as a built-in alias is never called, and you get no warning. Many shared
profiles copy the zsh git shortcuts `gl`, `gp`, and `gc` and hit exactly
this: they are built-in **ReadOnly** aliases. Built-in
aliases that matter here, checked on the reference VM:

| Name | Built-in meaning | Options |
| -- | -- | -- |
| `gl` | `Get-Location` | ReadOnly |
| `gp` | `Get-ItemProperty` | ReadOnly |
| `gc` | `Get-Content` | ReadOnly |
| `gm` | `Get-Member` | ReadOnly |
| `gcm` | `Get-Command` | ReadOnly |
| `gsv` | `Get-Service` | ReadOnly |
| `gcb` | `Get-Clipboard` | None |
| `h` | `Get-History` before the interactive profile redirects it to help | None |
| `history`, `r` | `Get-History`, `Invoke-History` | None |
| `sudo` | `C:\WINDOWS\system32\sudo.exe` (Windows 11 24H2 Sudo for Windows) | Application |

Before adding a name, check it with `Get-Command <name>` in
`pwsh -NoProfile`. You *can* remove a
ReadOnly alias (`Remove-Item Alias:gl -Force`), but scripts and habits that
expect `gl` to mean `Get-Location` will break. `profile.ps1` uses
`glog`, `gpl`, and `gpu` instead.

### cd that lists the folder

In bash, `cd() { builtin cd "$@" && ls; }` lists each folder you enter.
`profile.ps1` does the same: `cd` runs `Enter-Location`, which calls
`Set-Location` and then lists the new folder. `cd` is a built-in alias with
the AllScope option but not ReadOnly, so it can be pointed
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
  in PowerShell 7.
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
- **`psdefault`** shows what `powershell` starts when you type it at a
  PowerShell 7 prompt. `psdefault 7` makes it start `pwsh`, and `psdefault 5`
  changes it back. The choice applies at once and in new sessions, on this
  machine only (§6).
- **`color`** colors the current Windows Terminal tab: `color blue`,
  `color 1565C0` or `color '#1565C0'` (quote the `#`, which otherwise starts a
  comment). `quake`, `matrix`, `amber` and `c64` are full looks: they also change
  the current pane's background, text, cursor, selection and 16-color palette.
  Other colors change only the tab, so a later `color blue` keeps the look.
  `color reset` restores the Terminal profile's tab and pane colors, and `color`
  lists the names (`h color` describes them). Colors last for the session and
  don't change `settings.json`. A tab color picked from the right-click menu or
  set with `wt --tabColor` takes precedence. In a split tab, the active pane's
  color shows.
- **`title`** names the current tab: `title CHG0012345` or
  `title web01 patching`. Type `title` alone to see the current name and be
  asked for a new one. The answer is used exactly as typed, so it can contain
  any characters, such as `TESTING !@#$%^&*()`. Enter keeps the name. Typed
  after `title` on the same line, text with `;`, `&`, `|`, `#`, parentheses, `$`
  or quote marks needs quotes: `title 'R&D; phase 2'`. PowerShell reads the line
  before `title` runs, so `;` ends the title and starts the next command. That's
  what lets you combine it with a color: `title web01; color red`, then
  `title reset; color reset` to undo both. `title reset` restores the title from
  before the first `title`. A script that calls `title` alone gets the current
  name and is never asked. It lasts for the session. Terminal's own **Rename
  Tab** (right-click the tab, or `Ctrl+Shift+R` with this repository's Terminal
  settings) also takes any characters, and its name takes precedence over
  `title`. Terminal profiles with `suppressApplicationTitle` ignore `title`. In
  a split tab, the active pane's title shows.
- **`tabglow`** highlights the current Windows Terminal tab in amber, so you
  can find it again among other tabs. The highlight stays while the next
  command runs and clears when the prompt returns after it. `tabglow off`
  clears it at once.

  `color` and `tabglow` both change the tab, for different jobs. Use `color` to
  mark what a tab is for, such as `color red` for production: it stays until
  you change it. Use `tabglow` as a short "look here" signal: it always uses
  the same amber and clears itself. They work together. When a highlight
  clears, the tab returns to its `color` choice, not to Terminal's default. A
  tab colored with `color FFB000`, the same amber, glows cyan instead so the
  highlight still shows. Running `color` while the tab glows replaces the
  highlight with the new color.

  How it works: the profile changes the tab only at two moments, when you run
  `tabglow` and when the prompt returns. While a command or program runs, the
  profile isn't running, so it can't notice anything, including a bell.
  Terminal handles a bell by itself (a sound, a taskbar flash or a bell icon
  on the tab, depending on its `bellStyle` setting), and a bell never makes
  the tab glow. When the prompt returns, it clears an old highlight and, if
  you asked for it, checks the command that just finished: if it took long
  enough, or failed, the tab glows. `sshcopyid` is the one exception: it can
  light the tab while it waits for an answer.

  Nothing glows on its own unless you set it in
  `profile.d\90-local.ps1` (§13):

  ```powershell
  $ProfileTabAlertSeconds = 15      # after commands that took 15 seconds or more
  $ProfileTabAlertOnFailure = $true # ...but only when they failed
  $ProfileTabAlertOnInput = $true   # while sshcopyid asks for a config name
  $ProfileTabAlertBell = $true      # also ring Terminal's bell
  ```

  The threshold must be a number, such as `15` or `0.5`; text such as `'15'`
  and the switches set to anything but `$true` or `$false` are ignored. A
  command's time includes any time it spent waiting for you. Failure means
  `$?` was false when the prompt returned, so a command line whose last part
  succeeded doesn't count, and commands stopped with `Ctrl+C` never glow.
  `tabglow`, `tabglow off` and `color` decide the next prompt themselves: a
  long command ending in `tabglow off` doesn't glow. Any prompt, including one
  after an empty Enter, `Ctrl+L` or `Ctrl+C` while typing, clears an old
  highlight. A program running in the tab, such as `claude` or `ssh`, can't
  trigger it while it runs; a long session glows when it ends and the prompt
  returns. Highlights apply in Windows Terminal only, not in VS Code's
  terminal, and need this profile's prompt: with Starship or Oh My Posh,
  `tabglow` still works but nothing glows on its own. Like `color`, a color
  from the tab's right-click menu takes precedence.
- **`Write-Progress`** bars also show on the tab and the taskbar button in
  Windows Terminal, until the prompt returns. The profile turns on PowerShell's
  own option for this. To turn it off, put
  `$PSStyle.Progress.UseOSCIndicator = $false` in a
  [snippet](#13-profiled-snippets). Programs that draw their own progress
  aren't affected.
- **`sysinfo`** summarizes the machine, like `hostnamectl` or `fastfetch`:
  computer and domain, user (and whether elevated), Windows edition, version
  (24H2) and full build (26100.4061), install date, last boot and uptime,
  whether a restart is pending and why (Windows Update, component servicing,
  a computer rename), model, CPU, memory, disks, IPv4 addresses, PowerShell,
  Windows Terminal and profile versions, execution policy, and the active
  Python virtual or conda environment. It reads the registry and a few CIM
  classes, runs no other programs and needs no elevation, so it takes well
  under a second. The last line is a hint: `sysinfo -Tools` adds Python (the
  one `python` runs, and those the `py` launcher knows), pip, uv, Git,
  Node.js, the .NET SDK, gh and winget, by running each once; tools that
  aren't installed are left out, and the Microsoft Store's `python.exe`
  placeholder is reported rather than run, since it opens the Store. It
  returns one object, so `(sysinfo).Build` works in scripts. Windows' own
  `systeminfo.exe` takes several seconds and lists every update. A file
  rename list Windows keeps for restarts (`PendingFileRenameOperations`) isn't
  counted, because it's often filled when no restart is due.
- **`path`** lists PATH one folder per line with `Scope`: `Machine` or `User`
  for the saved settings, or `Session` for folders added since the tab
  started, by the profile, a script or an installer. `Exists` is `False` for
  a missing folder and `Duplicate` marks a repeat. `path -Machine` and
  `path -User` list a saved setting itself.
- **`psmodules`** lists installed PowerShell modules, like `pip list`: the
  newest version in each module folder, how many versions are there, the
  folder (`User, 7`, `All users, 7`, `User, 5.1`, `All users, 5.1`), which
  PowerShell loads it (`RunsIn`), and the repository it came from when
  PSResourceGet installed it. `psmodules az*` filters by name, `-All` lists
  every version, and `-BuiltIn` adds the hundred or so modules that come with
  Windows and PowerShell 7. Windows PowerShell 5.1 only looks in its own
  folders; PowerShell 7 also loads the 5.1 all-users modules, and Windows
  modules not marked for 7 load through Windows PowerShell compatibility
  (`5.1, 7 (compat)`).
- **`admin`** opens an elevated Windows Terminal in the current folder
  (through UAC). It's separate from `sudo`, which runs one command elevated
  if Sudo for Windows is enabled in Settings.
- **`sshcopyid`** (also `ssh-copy-id`, which Windows doesn't include) copies a
  public key to Linux or other Unix servers: `sshcopyid admin@web01`. It lists
  your `~/.ssh/*.pub` keys and asks which one to copy (`-Key id_ed25519` skips
  the question), then `ssh` asks for the password. On the server it creates
  `~/.ssh` with private permissions, adds the key only if it isn't there, keeps
  a final newline in `authorized_keys` and, where `restorecon` exists (RHEL with
  SELinux), fixes the security labels. It then logs in with the key alone, with
  password login turned off, to check that the key works. The server's login
  shell must be `sh`-compatible (bash, dash, zsh); Windows servers aren't
  supported. `-Port 2222` connects on another port. The command sent to the
  server uses single quotes only, because Windows PowerShell 5.1 drops double
  quotes inside arguments to programs.
- **SSH config entry**: after the key works, `sshcopyid` asks for a name and adds
  a `Host` entry with `HostName`, `User`, `Port` (if not 22) and `IdentityFile`
  to `~/.ssh/config`, so `ssh NAME` connects with that key. It suggests the first
  part of a DNS name (`web01` for `web01.lab.example`), or `web01-root` when
  `web01` already reaches that server as another user; an IP address gets no
  suggestion. Enter or `-` skips. Existing entries are never changed: if the
  name you used, or another name for the same server, user and port, is already
  there, it says so and shows the `IdentityFile` line to add yourself if that
  entry doesn't use the key. A name already used for another server is refused.
  Before writing, it checks with `ssh -G` that the new entry would really be
  used: `ssh` takes the first value it finds, so an earlier `Host *` that sets
  `User` would win; then nothing is written and it shows the lines to put above
  that entry. It backs up the file to `config.bak-DATE` first, keeps its line
  endings, and writes UTF-8 without a byte-order mark. `-NoConfig` skips this
  step, and `-Name web01` answers it without asking.
- **`sshkeys`** lists your public keys with their type, comment and SHA256
  fingerprint, as `ssh-keygen -l` shows them.
- **`sshconfig`** opens `~/.ssh/config` in your editor (`$env:EDITOR`, the
  same rule as `Edit-Profile`), creating an empty one if there's none. First it
  reports what would make `ssh` refuse the file. Windows OpenSSH stops with
  `Bad owner or permissions` when the owner isn't you, SYSTEM or
  Administrators, or when anyone else can write to it; others reading it is
  fine. It also reports lines `ssh` can't read, with the line number, by asking
  `ssh -G`. `sshconfig -Check` only checks; `sshconfig -Fix` leaves access to
  you, SYSTEM and Administrators only and makes you the owner if needed, which
  needs no elevation because the file is yours. With an editor that waits,
  such as `code --wait`, it checks again after you save and close; Notepad
  returns at once, so run `sshconfig -Check` after saving there.
- **`puttysessions`** lists PuTTY's saved sessions with host, port, user,
  protocol and key file. The installed PuTTY (MSI) and the standalone
  `putty.exe` both save sessions in the registry, under
  `HKCU\Software\SimonTatham\PuTTY\Sessions`, with URL-encoded names
  (`My Server` is `My%20Server`), and trusted host keys under `SshHostKeys`.
  A host typed as `user@host` is saved that way, so `puttysessions` splits off
  the user. `puttysessions -Config` prints a `Host` entry for each SSH session
  to add to `~/.ssh/config` yourself; it writes nothing, skips non-SSH
  sessions, and says when a session's server and user are already in the
  config or its name is taken. OpenSSH can't read PuTTY's `.ppk` keys: convert
  one in PuTTYgen (File > Load private key, then Conversions > Export OpenSSH
  key). Windows `puttygen.exe` has no command-line conversion. Portable builds
  that keep sessions in files aren't read.
- **`hist`** searches the saved history file, so it finds commands from
  every past session using the same history file. `Get-History` (`history`) only sees the
  current session.
- **History across tabs**: every tab adds each command to the same history
  file as soon as it runs. A new tab loads all of it. In a tab that's already
  open, the Up arrow recalls only that tab's own commands and what was in the
  file when the tab opened, so it stays predictable; `Ctrl+R` and `hist` also
  find commands just run in other open tabs. This is PSReadLine's default; the
  profile doesn't change it.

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
- `curl` runs the Windows executable. Use `Invoke-WebRequest` for the cmdlet.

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

Tab uses PSReadLine's `Complete` function: it fills the longest unambiguous
prefix, then shows matches when completion is ambiguous. Press Tab again to
cycle through matches. Use Ctrl+Spacebar to open the selectable menu directly.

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

For example, `Host "web1" "my host" web2` offers `web1` and `web2`.
Windows OpenSSH rejects a destination containing spaces, so the profile skips
the entire quoted alias. An unmatched quote ends parsing of that line.
Use UTF-8 with or without a BOM. The profile follows five levels of includes
below the main file. A literal file or directory takes precedence over a
bracket pattern. For example, `Include "conf [lab]/*.conf"` searches the
directory named `conf [lab]` if it exists. Otherwise bracket classes can
match other names. A `Match` line ends the current host block.

`tn web1` tests the host name and port that `ssh web1` would use. It asks
`ssh -G`, which also applies `Host *` defaults and `Match` blocks that the
completion's own reader skips. Without `ssh`, it uses the `HostName` and
`Port` from that reader (port 22 if the config has none). `ssh -J <Tab>` offers hosts
for the jump host, but after options that take a file or number (`-i`, `-F`,
`-p`, `-L`...), completion is left to PowerShell's file names.

### Cached completion scripts

Many tools print a PowerShell completion script (`gh completion -s powershell`). The usual advice, `gh completion -s powershell | Out-String | Invoke-Expression` in the profile, starts the tool on **every** new tab. And
some scripts are large. On the reference VM, `uv`'s is 750 KB and takes 200 ms to load.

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
   first Tab is slightly slower and every later one is direct. The replay
   uses the full input and cursor position, including a trailing space.
   A broken script gets one load attempt per session. Repair or refresh
   the cache and open a new shell to retry.

To add a tool, put a line in a `profile.d` snippet, then run
`Update-ProfileCompletion`:

```powershell
$ProfileCompletionTools['terraform-docs'] = @('completion', 'powershell')
```

Generated completion scripts are PowerShell code that runs on first Tab. Trust
the installed tool that generates each script and the cache directory, including
any directory selected through `PROFILE_COMPLETION_CACHE`. The scripts aren't
checked against stored hashes: anything that can change them can also change
`profile.ps1` itself, or the stored hashes, so a check wouldn't protect them. Removing a tool from
`$ProfileCompletionTools` stops its cached script from loading in new sessions.

Things found while building this, all on the reference VM:

- **pip's own script doesn't work in modern PowerShell.** `pip completion --powershell` overrides the old `TabExpansion` function, which PowerShell 5
  and later no longer use for completion. The profile instead talks to pip
  the way pip's bash completion does (`PIP_AUTO_COMPLETE`), so it isn't in
  the cached list.
- Refresh parses the script and adds `global:` to unqualified script-scope
  functions and filters, including declarations inside `if` or `try`.
  This keeps helpers available on subsequent Tab presses. Nested helpers,
  explicit scopes, comments and string contents keep their original text.
- Refresh looks for a literal `Register-ArgumentCompleter` command, including
  inside wrappers, as `Microsoft.PowerShell.Core\Register-ArgumentCompleter` or via
  `& 'Register-ArgumentCompleter'`. It also accepts a simple top-level
  `$cmd = 'Register-ArgumentCompleter'; & $cmd ...` with no other references
  to that variable. Computed names and ambiguous bindings can fail validation.
  Use `Update-ProfileCompletion -Verbose` to see why. Parsing does not run the
  generated script or prove the registration will work.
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
```

PowerShell 7 already omits the type header by default. Inspect the active options with
`$PSDefaultParameterValues`. To turn the defaults off for one session:
`$PSDefaultParameterValues['Disabled'] = $true`.

______________________________________________________________________

## 12. The prompt

The prompt is a function named `prompt`, and PowerShell prints whatever string
it returns. The one in `profile.ps1` shows `user@HOST ~\path > ` in its
default `classic` style; [Prompt styles](#prompt-styles) below shows the others. The
`user@HOST` part turns red after a failed command (`$?`), and the prompt ends
in `#` instead of `>` when the session is elevated, much like bash's `\u@\h \w\$`.

The prompt abbreviates the home directory and its children. For a user whose
home is `C:\Users\sam`, the sibling `C:\Users\samuel` keeps its full path.

The prompt checks elevation once, when the profile loads, and keeps the
answer in `$ProfileIsAdmin`; a session's elevation can't change.

Fonts with programming ligatures, such as JetBrains Mono, draw some character
pairs as one symbol: `~>` becomes a squiggly arrow, and `##`, in an elevated
prompt in a folder such as `C#`, becomes one sign. The ending would then look
like part of the path, so the prompt always has a space before `>` or `#`.
In Windows Terminal, the different colors of the path and `>` don't prevent
the ligature. Path and branch names are shown as they are, so `a--b` can still
be joined. To turn ligatures off completely, set `"calt": 0` in the
[Terminal settings](../terminal/ms-terminal-json-settings.md).

PSReadLine redraws the ending in red while a command is unfinished or has a
syntax error. Left alone, it draws `>` there even in an elevated prompt, so
`prompt` passes it the right ending with `Set-PSReadLineOption -PromptText`.

When a command continues on the next line, the line starts with `> `, like
bash's `PS2`. PSReadLine's default, `>>`, is also a ligature. To change it, put
`Set-PSReadLineOption -ContinuationPrompt '...'` in a `profile.d` snippet (§13).

More parts appear only when they apply, borrowed from Starship's `python`,
`git_branch`, `cmd_duration`, `jobs`, and `status` modules (see the
[Starship guide](../terminal/starship-powershell-guide.md)):

```text
(.venv) sam@WIN11 ~\src\app (main) 12s 1 job [1] >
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

### Prompt styles

The prompt above is the `classic` style. Three more are built in. `promptstyle`
draws a sample of each and marks the one in use. `promptstyle framework`
switches the current session; to keep a style, set it in
`profile.d\90-local.ps1` (§13):

```powershell
$ProfilePromptStyle = 'framework'
```

```text
classic     (.venv) sam@WIN11 ~\src\app (main) 12s 1 job [1] >
framework   ┌── ~\src\app @ WIN11 (sam) (.venv) on ⎇ main 12s 1 job
            └─[1]>
minimal     ~\src\app (main) [1] >
off         PS C:\Users\sam\src\app>
```

| Style | What it shows |
| -- | -- |
| `classic` | Everything in the table above, on one line. The default |
| `framework` | The same parts on two lines, in the layout and 256 colors of a two-line bash and zsh prompt, so all three shells can look alike: blue frame, green path, yellow host, cyan user. An elevated session turns the frame and user red, as bash does for root, and the line still ends in `>`. A failure shows in the arrow: `[1]` for a program's exit code, `[!]` for a failed command without one |
| `minimal` | The path, the branch and a failed program's exit code. The path turns red after a failure, and the line ends in `#` when elevated |
| `off` | PowerShell's own prompt, `PS path>`, with one more `>` in each nested prompt |

An unknown value draws `classic`. Every style keeps what the prompt does
besides drawing: the tab highlight (§9), the folder report to Windows
Terminal below, and the ending PSReadLine redraws in red. The `framework`
style also sets PSReadLine's `ExtraPromptLineCount` to 1, so `Ctrl+L` and the
completion menu keep its first line; the other styles set it back to 0.
The box characters and `⎇` need a font that has them, as Cascadia Mono does;
Windows Terminal borrows missing ones from other fonts. On the reference VM
each style takes 1 to 3 ms per render.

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
or submodule. It shows only the branch. A repository in Git's newer reftable
format keeps the branch where the prompt can't read it, so there the prompt
runs `git branch --show-current` instead, which adds about 0.1 seconds to
each prompt there on the reference VM. It shows no branch if `git` isn't
installed. Two cases show no branch, or the wrong one: a bare repository
(no `.git` folder), and the `GIT_DIR` and `GIT_WORK_TREE` environment
variables, which the prompt ignores. Starship's dirty and ahead/behind
markers need `git status`, which is slow in large repositories. On the
reference VM, the whole prompt takes about 2.5 ms per render in PowerShell 7
three folders deep in a repository, and 2 to 3 ms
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
  returned string does, so the function must return something (here `' > '`).

This is the profile's own prompt and doesn't need Starship or any other
tool: it works the same in PowerShell 7 and VS Code. A prompt engine set up in a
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

### Your settings: 90-local.ps1

Put your own changes in `profile.d\90-local.ps1`, not in `profile.ps1`:

- **Updates keep it.** `Install-Profile.ps1` replaces `profile.ps1` every time
  you update, so a change made there is lost (a copy stays in
  `profile-backups`). The installer never changes, replaces or removes your
  own `profile.d\*.ps1` files, and neither do `-Undo` and `-Uninstall`.
- **It belongs to one machine.** A work PC and a home PC can each have their
  own: a proxy and work modules at work, a different start folder at home.
- **It stays private.** Only the `*.example` files are in git, so server
  names, work paths and other details in it aren't shared. It's still a plain
  text file: don't put passwords in it.

The installer copies a commented starting point, `90-local.ps1.example`.
Make your own copy and open it:

```powershell
$dir = Join-Path (Split-Path $PROFILE.CurrentUserAllHosts) 'profile.d'
Copy-Item "$dir\90-local.ps1.example" "$dir\90-local.ps1"
notepad "$dir\90-local.ps1"
```

Remove the `#` in front of the lines you want, save, and open a new tab.
For example, to keep the two-line prompt:

```powershell
$ProfilePromptStyle = 'framework'
```

These settings change how the profile behaves. Each line shows the value
you get if you don't set it:

| Setting | Default | What it does |
| -- | -- | -- |
| `$ProfilePromptStyle` | `'classic'` | How the prompt looks: `classic`, `framework`, `minimal` or `off`. `promptstyle` shows them (§12) |
| `$ProfilePromptPathDepth` | `0` | Show only the last N folders of a long path; `0` shows the whole path (§12) |
| `$ProfileCdList` | `$true` | List the folder after `cd`, `..` and `...`; `$false` stops it (§9) |
| `$ProfileTabAlertSeconds` | `0` | Highlight the tab after commands that took at least this many seconds; `0` is off (§9) |
| `$ProfileTabAlertOnFailure` | `$false` | Highlight only after commands that failed |
| `$ProfileTabAlertOnInput` | `$false` | Highlight while `sshcopyid` waits for you to type a name |
| `$ProfileTabAlertBell` | `$false` | Also ring the terminal bell when highlighting |
| `$ProfileHelpWidth` | `0` | Width of `h` help in columns; `0` fits the window |
| `$ProfileCompletionTools` | The built-in list | Tools whose Tab completion is cached. Add one with `$ProfileCompletionTools['tool'] = @('completion', 'powershell')`, then run `Update-ProfileCompletion` (§10) |
| `$ProfileFailFast` | Not set | `$true` stops at the first broken snippet instead of warning and going on. Set it in a snippet that loads earlier, such as `10-first.ps1` |

Anything else PowerShell can run also works here, for example:

- environment variables, such as a proxy: `$env:HTTPS_PROXY = 'http://proxy:8080'`;
- modules for work: `Import-Module MyCompany.Tools`;
- your own functions and aliases: `function jump { ssh -J bastion @args }`;
- replacing a profile alias: `Set-Alias h Get-History`;
- PSReadLine options: `Set-PSReadLineOption -EditMode Vi`;
- a start folder for new tabs: `Set-Location D:\work`.

Snippets load after the rest of the profile, so a setting or alias here
replaces the profile's own.

### How snippets load

Snippets load in Part 2, so they run in
interactive sessions. They also run when the installer builds the completion
cache, because they can add completion tools. That process loads PSReadLine
but can't prompt, so a snippet shouldn't ask for input. If a snippet contains a syntax
error or throws a terminating
error, the profile warns with its filename and continues with the next snippet.
Any changes the snippet made before it failed stay in the session. To stop
on the first such error, set `$ProfileFailFast = $true` before loading the
profile or in an earlier snippet. The installer uses this setting when it
loads the profile to build the completion cache, so a broken snippet makes
that step fail. The installed files stay in place. After such a stop,
`$ProfileLoadMs` is empty.

The `.example` extension keeps the example from loading, and in this
repository only `*.example` files under `profile.d` are tracked.

The profile loads files, not folders, whose extension is exactly `.ps1`. That check matters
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
recorded **191–232 ms** in PowerShell 7.7.1 (three sessions with three cached tools).

Numbers like these depend on the machine and on how the session starts, so
compare versions in the same kind of session. Dot-sourcing each version into
a fresh `-NoProfile` session, five runs each, gave these medians:

| Profile version | PowerShell 7 |
| -- | --: |
| r1.2.0 as first committed | 141 ms |
| r1.3.0 | 150 ms |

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
VM the medians were 497 ms and 973 ms in PowerShell 7.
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
it. Tested on the reference VM (elevated session), in PowerShell 7:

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

`tests\` holds a Pester test suite for the profile, its completion
script, the installer and the test runner. Run it after every change with
PowerShell 7.6 or later.

```powershell
pwsh -NoProfile -File .\tests\Invoke-Tests.ps1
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
    RUN_VM_01["run-on-vm.sh<br/>PowerShell 7 over SSH"]
    RUN_WINDOWS_01["powershell-tests.yml<br/>PowerShell 7 on GitHub"]
    RUN_REPO_01["repository-checks.yml<br/>Linux, on GitHub"]
    RUN_TESTS_01["Invoke-Tests.ps1<br/>PowerShell 7"]

    %% 3. The checks, and what each one reads.
    CHECK_PESTER_01["Pester<br/>profile, installer and runner"]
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
| `tests\Profile.Tests.ps1` | Parse checks; prompt path abbreviation and depth, the space before `>` or `#`, the continuation prompt, the ending given to PSReadLine, virtual environment, Git branch (repository, worktree, detached HEAD), duration, running jobs, exit code, and the Windows Terminal folder report; `$ProfileVersion` equals the guide's `Version` and the changelog's top entry; the Part 1/Part 2 split in a fresh `-NoProfile` process; PSReadLine options and the history handler; every function name resolves and clashes with no built-in alias; each command's behavior in a scratch folder and git repository; `cd`, `..`, and `...` listing only when typed at the prompt, in a child process; `rm` with `-rf`, `-fr`, `-r -f`, `-r -fo`, `-WhatIf`, pipeline input, and plain `Remove-Item` behavior without flags, in a child process; every completer through `TabExpansion2`; `Update-ProfileCompletion` and the stand-in, for each installed tool; one refused attempt per session for an unsigned cached script under `AllSigned` |
| `tests\Profile.Tests.ps1` H1–H16 | Help inventory in both scripts, alias targets, topic routing, literal search, width and wrapping, plain capture, pipelines, history overrides, interactive startup and reloads |
| `tests\Install-Profile.Tests.ps1` | `-WhatIf` changes nothing; install, re-run (idempotent), numbered backups, `-Undo` and `-Uninstall`, interrupted writes and recovery, the lock against a second installer, links and cloud files, the warning about the r1 loader, Mark of the Web removal, minimum version enforcement, building the completion cache, rollback after a completion-only update, rollback after a failed update and a retry, and preservation of working completions after a failed refresh |
| `tests\Invoke-Tests.Tests.ps1` R1–R13 | Exit codes, discovery and setup failures, analyzer options and file discovery, JUnit reports, literal paths, empty suites and interactive isolation |
| `tests\Invoke-Tests.ps1` | Runs the three test files with Pester, then PSScriptAnalyzer over every `.ps1` in this folder and under `tests`, and lists the files it checked. It skips `profile.d`, which holds private snippets. The exit code is the number of failures plus findings, capped at 255. A Pester run that returns no result counts as a failure. `-ReportPath` also writes a JUnit XML report |
| `tests\ReparseFixture.cs` | Makes the cloud files and unknown link types for the installer tests |
| `tests\Stress-Installer.ps1` | Run by hand after changing the installer; takes about 15 minutes. Kills installers at each step and at random moments, and starts five at once, in a temporary folder. After each kill it checks that a rerun finishes the work and that an uninstall brings back the original files |
| `tests\PSScriptAnalyzerSettings.psd1` | The analyzer rules that are excluded, each with its reason |
| `tests\run-on-vm.sh` | From Linux: copies this folder to a Windows machine over SSH, runs `Invoke-Tests.ps1` in PowerShell 7, cleans up |

You can run `.\tests\Invoke-Tests.ps1` from your own prompt: in an
interactive session it starts a fresh `-NoProfile` process, so the tests don't
change that session's history path, keys, or completers. `Invoke-Pester` run
directly does load the profile into the current session; it puts back only the
history path and `PROFILE_COMPLETION_CACHE`.

The static checks parse every script in this folder and under `tests`, the
example snippet and the analyzer settings. A syntax error
identifies the file, line and column. Parsing the stress script does not
start the installer stress test.

The runner tests start disposable PowerShell processes. Each package contains
a copy of the runner, its settings and one generated test file. This keeps
the runner from discovering its own tests recursively. The fixtures include
deliberately failing tests and an analyzer violation. Only the outer suite
contributes to the published JUnit totals.

Nothing in the tests touches your real profile, history, or cache. The
installer tests install into a scratch Documents folder (`-DocumentsPath`),
history goes to a scratch file, and the cache to
`$env:PROFILE_COMPLETION_CACHE`. Tests that need something missing
(`pip`, `gh`, a WSL distribution, admin rights for `flushdns`) are skipped,
not failed. Things the tests can't do for real (`open`, `admin`, `tail -f`,
`Edit-Profile`) are checked with Pester mocks: the right command is called
with the right arguments. A fixture editor also records the arguments passed
for quoted editor and profile paths.

**Requirements:** Pester 6.3.0 or later and PSScriptAnalyzer. If PSScriptAnalyzer
is missing, the runner warns and skips linting; with `-RequireAnalyzer`, which
CI and `run-on-vm.sh` use, that counts as a failure. Install both from an elevated prompt.

```powershell
[IO.Directory]::CreateDirectory('C:\Program Files\PowerShell\Modules') | Out-Null
Save-PSResource -Name Pester -Version 6.3.0 -Path 'C:\Program Files\PowerShell\Modules' -TrustRepository
Save-PSResource -Name PSScriptAnalyzer -Version 1.25.0 -Path 'C:\Program Files\PowerShell\Modules' -TrustRepository
```

On the reference VM this installed Pester 6.3.0 and PSScriptAnalyzer 1.25.0.

From a Linux machine with SSH access to the Windows one:

```bash
PROFILE_TEST_VM=user@win11 tests/run-on-vm.sh            # Normal output
PROFILE_TEST_VM=user@win11 tests/run-on-vm.sh Detailed   # every test name
```

`PROFILE_TEST_SSH_OPTS` passes extra `ssh`/`scp` options (key file, known
hosts file). The optional verbosity argument accepts only `Normal` or
`Detailed`; other values are rejected before the wrapper connects. The script
exits 0 only if PowerShell 7 passes. T40 symbolic-link cases are skipped with
a reason when the VM cannot create symbolic links; junction cases still run.

### Continuous integration

Every push and pull request that changes `powershell\` also runs the suite on
a GitHub-hosted Windows runner using PowerShell 7
([`.github/workflows/powershell-tests.yml`](../.github/workflows/powershell-tests.yml)).
It installs the same Pester and PSScriptAnalyzer versions as the reference
VM and keeps the JUnit report (see Test reports below) as a run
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

From Linux, give the harness a local folder for `pwsh.xml`.

```bash
PROFILE_TEST_VM=user@win11 PROFILE_TEST_REPORT_DIR='./private/test reports/run-01' tests/run-on-vm.sh Detailed
```

The runner resolves the destination against the caller’s working directory
before Pester starts. Brackets in a report directory are literal. If the
caller’s directory contains wildcard characters, the runner temporarily
runs Pester from the tests directory and restores the caller’s location.

Reports are optional. The harness
deletes earlier `pwsh.xml` in the folder first, and
downloads each report to a temporary file before renaming it, so a file
under the final name always comes from this run. A report that can't be
written or downloaded counts as a failure, and the harness names the
edition. Pester returns no result at all when it can't write the report,
so that run fails even if every test passed.

The report holds only Pester's results. PSScriptAnalyzer findings appear in
the console (`PSScriptAnalyzer: N finding(s)`) and in the exit code, never
in the XML. Check the console and exit code even when XML reports no
failures. A required analyzer may be missing, or the runner may have found
no tests. Zero discovered tests now fail the run. A suite that discovers
tests and skips all of them is different and can still succeed. Discovery
and setup failures count even when no assertion ran.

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
  runner** that exercises completers. Test with the same defaults as a console.
- **On an array, `.Address` is a method.** `(ipa).Address` returned .NET's
  `Array.Address()` instead of each row's `Address` property. Use
  `ipa | ForEach-Object Address`. Member enumeration loses to the array's own
  members.

### Review and release records

For a review, record the commit and any uncommitted changes, the callers
affected and the behavior they rely on. State how to tell whether the change
works on Windows with PowerShell 7.6 and later. Include pipeline output,
warnings, errors, exit codes and changes to files or session state.

List confirmed defects in severity order. Keep risks, open questions and
style suggestions separate. Use one row per finding. The row below is a real
finding from r2.1.0, kept as a model; its line number refers to that release.

| Severity and file location | Observed behavior and impact | Proposed change | Regression check |
| --- | --- | --- | --- |
| Medium, `tests/Profile.Tests.ps1` line 59 in r2.1.0 | A missing brace in a scratch copy of the stress script passed static checks. The script could fail when first run. | Parse the script without running it. | Check that the malformed copy fails with its path and line, then that a valid copy passes without executing. |

The [optional local guide check](AGENTS.md#optional-local-guide-check)
can flag possible array growth in loops. Review the actual types and list
sizes before recommending a change. The profile, installer, test suite
and CI all work without PowerShellAI.

For a release, keep a dated record with evidence for each applicable item.
Mark skipped or unverified checks and explain why. Keep machine details,
receipts, logs and screenshots private.

- [ ] Record the tested commit, working tree state and release approval.
  Check that the profile version, guide and changelog agree.
- [ ] For the Windows VM and each CI run, record the commit, run ID where
  available, actual PowerShell, PSReadLine, Pester and PSScriptAnalyzer
  versions, exit code and findings. Reconcile JUnit with console totals
  and explain each skip. Identify the run that exercised 7.6.x.
- [ ] Check links, shell scripts and changed examples. Lint and render
  changed diagrams and inspect light and dark views.
- [ ] After approved publication, verify the remote annotated tag and the
  commit it resolves to against the tested commit.
- [ ] For an approved installation, record the active receipt before and
  after. Compare the SHA-256 of each installed script with its tagged
  bytes. Verify the host profile, snippets, Terminal settings, cache
  handling and a fresh interactive session.
- [ ] Confirm cleanup of temporary resources. List unresolved findings,
  remaining test gaps and the evidence needed to close them.

______________________________________________________________________

## 17. Verify the setup

Check the following in a new PowerShell 7 tab.

- [ ] `Test-Path $PROFILE.CurrentUserAllHosts` returns `True`.
- [ ] `$ProfileSource` names the PowerShell 7 `profile.ps1`.
- [ ] `$ProfileLoadMs` is set (Part 2 ran) and is a reasonable number.
- [ ] `Get-Command ll, mkcd, mcd, cd, touch, which, Edit-Profile` lists all seven, with `cd` pointing to `Enter-Location`.
- [ ] `Get-Command grep, df, ports, hist, glog` shows all five as
  `Function`, and `Get-Command gl` still shows the built-in `Get-Location`
  alias.
- [ ] `(Get-PSReadLineOption).EditMode` is `Emacs`, and
  `(Get-PSReadLineOption).MaximumHistoryCount` is `10000`.
- [ ] In an interactive terminal, `(Get-PSReadLineOption).PredictionSource`
  is `History` (`HistoryAndPlugin` after `installdeps`) and
  `(Get-PSReadLineOption).PredictionViewStyle` is `ListView`.
  Non-interactive test sessions may not support predictions.
- [ ] Typing `git` then Up arrow cycles only through history lines that
  start with `git`.
- [ ] `Get-Command curl` shows `curl.exe` (an `Application`), not an alias.
- [ ] `Get-Variable __profile*` returns nothing (no helper variables left
  behind).
- [ ] `pwsh -Command 'Get-Command ll -ErrorAction SilentlyContinue'` prints
  nothing: Part 2 is skipped for non-interactive sessions.
- [ ] `pwsh -Command '$env:EDITOR'` prints the editor: Part 1 still runs.
- [ ] `$ProfileVersion` matches the `Version` at the top of this guide.
- [ ] In Windows Terminal, `color blue` colors the tab, `color quake` also
  recolors the pane, and `color reset` restores both.
- [ ] In Windows Terminal, `tabglow` turns the tab amber until the prompt after
  the next command, and `tabglow off` clears it.
- [ ] `promptstyle` draws a sample of each style, `promptstyle framework`
  switches to the two-line prompt, and `promptstyle classic` switches back.
- [ ] `title web01; color red` names and colors the tab, and
  `title reset; color reset` undoes both. `title` alone asks for a name.
- [ ] In Windows Terminal, `$PSStyle.Progress.UseOSCIndicator` is `True`.
- [ ] `git switch <Tab>` offers your branches, and `ssh <Tab>` your
  `~/.ssh/config` hosts.
- [ ] `sshkeys` lists your keys, and `h ssh` opens the SSH help.
- [ ] `Update-ProfileCompletion` lists each tool as `cached` or
  `not installed`, and `gh <Tab>` (if gh is installed) completes
  subcommands. If a tool reports `failed`, its last working cache is preserved.
- [ ] ` echo test` (with a leading space) doesn't appear at the end of
  `(Get-PSReadLineOption).HistorySavePath`.
- [ ] `.\tests\Invoke-Tests.ps1` passes in PowerShell 7 (§16).

Results on the reference VM (interactive sessions over
SSH, and the full test suite) are in the changelog.

______________________________________________________________________

## 18. Troubleshooting

| Symptom | Likely cause | Fix |
| -- | -- | -- |
| `profile.ps1 cannot be loaded because running scripts is disabled` | Execution policy is `Restricted` for this edition | `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` in *this* edition (§4). |
| `profile.ps1 cannot be loaded ... is not digitally signed` | The file has the Mark of the Web | `Unblock-File $PROFILE.CurrentUserAllHosts` (§4). |
| `profile.ps1 cannot be run because it contained a "#requires" statement` | `powershell` started 5.1, and the r1 loader is still in `Documents\WindowsPowerShell` | Rename that loader, and run scripts with `pwsh` (§6). |
| Profile works in Terminal but not in VS Code, or the reverse | The setting is in a CurrentHost file | Move it to `profile.ps1` (CurrentUserAllHosts) (§2). |
| A script or scheduled task behaves differently from the console | It runs your profile | Add `-NoProfile` to the command line; keep output out of Part 1 (§3). |
| `ll -Recurse` errors with "not recognized" | `ll` was defined with `Set-Alias` and arguments | Make it a function with `@args` (§9). |
| Prompt isn't `user@HOST ~\path >` | `$ProfilePromptStyle` chooses another style, or a prompt engine (Starship, Oh My Posh) set up in `Microsoft.PowerShell_profile.ps1`, which loads last, replaced the prompt | `promptstyle` shows the style in use; `promptstyle classic` switches back. Otherwise remove the engine's line from that file and open a new tab (§12). |
| `$env:` change not seen by another program | `$env:` is process-only | Use `[Environment]::SetEnvironmentVariable(..., 'User')` and open a new window (§7). |
| `color blue` doesn't change the tab | A color from the tab's right-click menu, the `setTabColor` action or `wt --tabColor` takes precedence | Reset the color in the tab's right-click menu. For `wt --tabColor`, open the tab without it (§9). |
| `color reset` doesn't clear the tab color | It restores the Terminal profile's own `tabColor` | Expected. Change `tabColor` in Terminal's `settings.json` (§9). |
| The tab doesn't glow after a long command | Automatic highlights are off, the setting isn't a number or `$true`, the command ended in `tabglow off` or `color`, the tab is in VS Code, or another prompt engine replaced this profile's prompt | Set `$ProfileTabAlertSeconds` in `90-local.ps1` (§9). `tabglow` itself works with any prompt. |
| The glow disappeared before the next command | `Ctrl+L`, `Ctrl+C` while typing and an empty Enter also show a new prompt, which clears it | Expected. Run `tabglow` to show it again. |
| `title a;b` names the tab `a` and reports that `b` isn't recognized | PowerShell reads `;` as the end of a command before `title` runs | Type `title` alone and enter the name when asked, or quote it: `title 'a;b'`. |
| `title web01` doesn't rename the tab | A name typed in the tab takes precedence, and `suppressApplicationTitle` in the Terminal profile keeps its title fixed | Clear the typed name (rename the tab to nothing). For a fixed title, change the Terminal profile's `settings.json`. |
| New tabs open slowly | Something heavy in the profile | Compare `$ProfileLoadMs` and the §14 timings; remove imports and external calls. |
| Removed something from the profile but it's still there | It's still defined in the open session | Open a new tab. Reloading doesn't remove definitions (§9). |
| `Install-Profile.ps1 cannot be loaded ... not digitally signed` | The folder came from a ZIP download (Mark of the Web) | Read the scripts, then `Get-ChildItem -Recurse \| Unblock-File` in the folder (§5). |
| `sshcopyid` says the server must run sh | The server's login shell isn't `sh`-compatible, or it's a Windows server | Add the key by hand on that server. Windows servers keep keys in `administrators_authorized_keys` for administrators. |
| `sshcopyid` says the login with the key failed | The key has a passphrase that `ssh` can't ask for while checking, or the server refuses keys | Run `ssh-add` for the key, then `ssh -i KEY HOST`. On the server, check `PubkeyAuthentication` and the permissions of `~/.ssh`. |
| `Bad owner or permissions on ...ssh/config` | Someone other than you, SYSTEM or Administrators can write to the file, or owns it; common after copying it from another machine or a share | `sshconfig -Check` names who; `sshconfig -Fix` repairs it. |
| `Not added to ...config: an earlier entry ... takes precedence` | A `Host *` or other entry above sets the same option, and `ssh` uses the first value it finds | Put the printed lines above that entry, or remove the option from it. |
| `ssh <Tab>` offers files, not hosts | No usable literal aliases, or an Include matched unexpected files | `Get-SshConfigHost` shows what was found (§10). |
| `gh <Tab>` (or kubectl, uv...) offers files | Missing cache or failed first load | Check execution policy (§4), run `Update-ProfileCompletion -Verbose`, then open a new tab (§10). |
| `gh <Tab>` offers files, and `Get-ExecutionPolicy` says `AllSigned` | The cached script is unsigned, so it's refused | Expected. Refreshing the cache doesn't help (§4). |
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
  [Windows Terminal guide](../terminal/ms-terminal-json-settings.md).
- Scripting standards and gotchas (help that silently disappears, native
  argument quoting, reading a program's output as it arrives):
  [PowerShellAI scripting gotchas](https://github.com/scufflegrits/powershellai/blob/master/reference/powershell-scripting-gotchas.md).
