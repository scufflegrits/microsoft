---
Title: PowerShell Profile Cheat Sheet
Version: r1.3.0
Updated: 2026-12-11
Reference build: PowerShell 7.7.1 and Windows PowerShell 5.1.26100, Windows 11 24H2 (build 26100)
Scope: Install, commands, keys, and everyday tasks for the annotated profile.ps1 in this folder
Companion: powershell-profile-guide
Topics: PowerShell profile, Install-Profile.ps1, aliases, functions, grep, git shortcuts, tab completion, PSReadLine keys, history, tests, troubleshooting
---

# PowerShell Profile Cheat Sheet

> Quick reference for [`profile.ps1`](profile.ps1) in this folder. For why
> each piece works the way it does, see the
> [PowerShell Profile Guide](powershell-profile-guide.md). For where the
> ideas came from, see the [README](README.md#credits). Every command
> below works in both PowerShell 7 and Windows PowerShell 5.1.

## Contents

- [Install](#install)
- [Files and search](#files-and-search)
- [System](#system)
- [Network and history](#network-and-history)
- [Git](#git)
- [Prompt](#prompt)
- [Tab completion](#tab-completion)
- [Basics](#basics)
- [Keys (PSReadLine)](#keys-psreadline)
- [Profile housekeeping](#profile-housekeeping)
- [Quick fixes](#quick-fixes)

______________________________________________________________________

## Install

From a checkout of this folder, in PowerShell 7 or 5.1:

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser   # once per edition, if scripts are blocked
.\Install-Profile.ps1 -WhatIf                         # preview
.\Install-Profile.ps1                                 # install or update
.\Install-Profile.ps1 -Uninstall                      # undo the latest install or update
```

The installer backs up existing scripts as needed, installs the shared profile
and completion script, copies the local-settings example, writes the 5.1 loader,
and builds the completion cache. For a ZIP download, run
`Get-ChildItem -Recurse | Unblock-File` in the extracted folder first.
`-Uninstall` goes back one step at a time; to remove everything, see
[the guide](powershell-profile-guide.md#removing-the-profile-completely).
To keep a profile you already have, load this one from it instead
([how](powershell-profile-guide.md#keeping-your-own-profile)).

In a new tab, `$PROFILE.CurrentUserAllHosts` names this edition's startup
file. PowerShell 7 uses `Documents\PowerShell\profile.ps1`. Windows
PowerShell 5.1 uses `Documents\WindowsPowerShell\profile.ps1` to load that
same shared file. `$ProfileSource` shows the shared file in either edition.
The host-specific profile loads afterward and can override the prompt.
`$ProfileLoadMs` shows the profile's own startup timing on your machine.
[Installed paths](README.md#files-installed-on-windows) ·
[Install options and manual setup](powershell-profile-guide.md#5-install-the-profile).

______________________________________________________________________

## Files and search

| Command | bash | Example |
| -- | -- | -- |
| `grep PATTERN FILE...` | `grep -i` | `grep error *.log` |
| `grep -r PATTERN [DIR]` | `grep -ri` | `grep -r TODO .` |
| `grep -v` / `-s` | `-v` / case-sensitive | `grep -s ERROR app.log` |
| `... \| grep PATTERN` | `\| grep` | `Get-Service \| grep sql` (matches the displayed lines) |
| `ff NAME [DIR]` | `find . -iname '*NAME*'` | `ff .conf C:\ProgramData` |
| `lt` | `ls -lt` | `lt *.log` |
| `head [-n N] FILE` | `head` | `head -n 5 app.log` · `Get-Process \| head` |
| `tail [-n N] [-f] FILE` | `tail`, `tail -f` | `tail -f C:\logs\app.log` (Ctrl+C stops) |
| `wc FILE...` | `wc` | `wc a.txt b.txt` · `Get-Content x \| wc` |
| `du [DIR]` | `du -sh * \| sort -hr` | `du C:\Users\me\Downloads` (sorted by bytes, displayed in MB) |
| `open [PATH\|URL]` | `xdg-open` | `open .` (Explorer) · `open https://example.com` |

`grep` uses regular expressions and ignores case unless you add `-s`. Its
output is `Select-String` matches; add `| ForEach-Object Line` to get plain
text. Use `Get-Content app.log -Wait | grep ERROR` to follow matching lines live.

______________________________________________________________________

## System

| Command | bash | Notes |
| -- | -- | -- |
| `df` | `df -h` | Drive, label, size, free, Use%. Display only; use `Get-Volume` in scripts |
| `uptime` | `uptime` | Time now, days and hours since boot, and boot time |
| `pgrep NAME` | `pgrep` | Substring match: `pgrep ssh` |
| `pkill NAME` | `pkill` | Exact name, wildcards OK. **Asks first**; `-WhatIf` previews, `-Confirm:$false` skips the question |
| `env` | `env` | All environment variables, sorted |
| `path` | `echo $PATH \| tr : '\n'` | One entry per line; `Exists` is `False` for folders that don't exist |
| `export NAME=value ...` | `export` | `export HTTPS_PROXY=http://proxy:8080 NO_PROXY=localhost`. This session only |
| `admin` | n/a | New elevated Windows Terminal in the current folder (UAC prompt) |
| `sudo <command>` | `sudo` | Windows' own `sudo.exe` (Settings → System → For developers), not part of the profile |

______________________________________________________________________

## Network and history

| Command | bash | Notes |
| -- | -- | -- |
| `ports` | `ss -tlnp` | Listening TCP ports with process names |
| `ipa` | `ip -br a` | Addresses per interface, as `address/prefix` |
| `tn HOST [PORT]` | `nc -zv` | `tn 10.0.0.5 443`. Look at `TcpTestSucceeded`. An `~/.ssh/config` alias works too: `tn web1` uses its HostName and Port (default 22) |
| `flushdns` | `resolvectl flush-caches` | Needs an elevated session |
| `hist TEXT` | `history \| grep` | Searches the saved history from **every** session, 5.1 and 7. The last 30 matches |
| `hist` | `history 30` | The last 30 saved lines |
| `h` / `r N` | `history` / `!N` | Built in: this session's history, and run entry N again |
| ` command` (leading space) | `HISTCONTROL=ignorespace` | Not saved to the history file. In 7, Up-arrow still finds it until the tab closes |

______________________________________________________________________

## Git

Each one passes extra arguments through to git.

| Command | Runs | Example |
| -- | -- | -- |
| `gs` | `git status -sb` |  |
| `ga` | `git add` | `ga -p` |
| `gd` | `git diff` | `gd --staged` |
| `gb` | `git branch` | `gb -a` |
| `gsw` | `git switch` | `gsw -c feature/x` |
| `glog` | `git log --oneline --graph --decorate -20` | `glog -50 --all` |
| `gpl` | `git pull` |  |
| `gpu` | `git push` | `gpu -u origin feature/x` |

`gl`, `gp`, and `gc` are **not** git shortcuts here. They are PowerShell's
built-in `Get-Location`, `Get-ItemProperty`, and `Get-Content`, and can't be
overridden with a function
([why](powershell-profile-guide.md#choosing-names-that-dont-clash)).

______________________________________________________________________

## Prompt

```text
(.venv) user@HOST ~\src\app (main) 12s 1 job [1]>
```

Each part after the path appears only when it applies
([guide §12](powershell-profile-guide.md#12-the-prompt)).

| Part | Shown when |
| -- | -- |
| `user@HOST` in red | The last command failed |
| `(.venv)` | A Python virtual environment is active |
| `(main)` | Inside a Git repository; `Get-PromptGitBranch` returns the same name |
| `12s` | The last command took 2 seconds or more |
| `1 job` | Background jobs are running |
| `[1]` | A native program failed with that exit code |
| `#` instead of `>` | The session is elevated (`$ProfileIsAdmin`) |
| `~ >` | A space keeps ligature fonts from drawing `~>` as an arrow |

| Task | Command |
| -- | -- |
| Shorten long paths to the last 3 folders | `$ProfilePromptPathDepth = 3` in `profile.d\90-local.ps1` |
| New tab or pane in the current folder (Windows Terminal) | `Ctrl+Shift+D` or `Alt+Shift+D` |

______________________________________________________________________

## Tab completion

| Type, then `Tab` | Offers |
| -- | -- |
| `ssh ` · `sftp ` · `ssh user@` · `ssh -J ` | Hosts from `~/.ssh/config` (and its `Include` files) |
| `scp ` | `host:`, then type the remote path |
| `tn ` · `Test-NetConnection -ComputerName ` · `Enter-PSSession -HostName ` | The same hosts |
| `git ` | Subcommands and your git aliases |
| `git switch ` · `gsw ` | Local branches, plus remote ones without `origin/` |
| `git checkout ` · `git merge ` · `glog ` · `gd ` | Local and remote branches |
| `git push ` · `gpu ` · `gpl ` | Remotes, then branches |
| `pkill ` · `pgrep ` | Running process names |
| `wsl -d ` | Registered WSL distributions |
| `winget ` · `dotnet ` · `pip ` | The tool's own subcommands, options, packages |
| `gh ` · `kubectl ` · `helm ` · `docker ` · `starship ` · `uv ` · `rustup ` | Everything the tool knows (after `Update-ProfileCompletion`) |

Nothing to offer? PowerShell falls back to file names.

| Task | Command |
| -- | -- |
| Cache completions after installing or upgrading gh, kubectl, ... | `Update-ProfileCompletion` (then open a new tab) |
| Add another tool (in a `profile.d` snippet) | `$ProfileCompletionTools['tool'] = @('completion', 'powershell')` |
| See your ssh hosts as the completer reads them | `Get-SshConfigHost \| Format-Table` |
| Test a completion without pressing Tab | `(TabExpansion2 'git switch ' 11).CompletionMatches.CompletionText` |

______________________________________________________________________

## Basics

| Command | bash | Notes |
| -- | -- | -- |
| `ll` | `ls -la` | Includes hidden and system files; takes `Get-ChildItem` parameters |
| `..` / `...` | `cd .. && ls` / `cd ../.. && ls` | List the folder they reach, like `cd` |
| `cd DIR` | `cd DIR && ls` | Lists the folder after changing to it, only when typed at the prompt; `$ProfileCdList = $false` turns it off |
| `mkcd DIR` / `mcd DIR` | `mkdir -p DIR && cd DIR` | `mkcd 'build[1]'` treats brackets literally |
| `touch FILE...` | `touch` | Creates the file, or updates its timestamp |
| `rm [-r] [-f] PATH...` | `rm` | `-r` folders and their contents, `-f` hidden and read-only files, `-rf` both; plain `rm` asks before deleting a non-empty folder |
| `which NAME` | `which` / `type` | Alias for `Get-Command`; shows aliases, functions, and programs |
| `np FILE` | n/a | Notepad |
| `curl` | `curl` | The real `curl.exe` (the profile removes 5.1's `Invoke-WebRequest` alias) |

`rm` takes GNU flags as well as PowerShell's: `rm -rf DIR`, `rm -fr DIR`,
`rm -r -f DIR`, and `rm -r -fo DIR` all delete a folder and everything in it,
hidden and read-only files included. Plain `rm DIR` still asks first when the
folder isn't empty. Add `-WhatIf` to see what would go.
The other built-in aliases (`ls`, `cat`, `cp`, `mv`, `ps`, `kill`) take
PowerShell parameters only.

______________________________________________________________________

## Keys (PSReadLine)

Emacs edit mode, the same as bash's default:

| Keys | Action |
| -- | -- |
| Type a prefix, then `Up` / `Down` | Steps through history lines that **start with** the prefix |
| `Ctrl+R` / `Ctrl+S` | Search history backward / forward |
| `Tab` | Shows a menu of completions; `Tab` again cycles through them |
| `Right` or `End` | Accepts the grey history suggestion (PowerShell 7 only) |
| `Ctrl+A` / `Ctrl+E` | Start / end of line |
| `Ctrl+K` / `Ctrl+U` | Delete to the end / start of the line |
| `Ctrl+W` / `Alt+D` | Delete the previous / next word |
| `Alt+B` / `Alt+F` | Back / forward one word |
| `Ctrl+Y` | Paste the last deleted text |
| `Ctrl+L` | Clear the screen |
| `Ctrl+D` | Exit (on an empty line) |
| `Ctrl+Alt+?` | Show every key binding |

______________________________________________________________________

## Profile housekeeping

| Task | Command |
| -- | -- |
| Edit the profile | `Edit-Profile` (uses `$env:EDITOR`, including options such as `code --wait`) |
| Reload after editing | `. $PROFILE.CurrentUserAllHosts` (a new tab is cleaner) |
| See which file loaded | `$ProfileSource` |
| How long it took | `$ProfileLoadMs` |
| Which revision is installed | `$ProfileVersion` (compare with the guide's `Version`) |
| Update to the repository's copy | `.\Install-Profile.ps1` (says `up to date` if nothing changed) |
| Run the tests | `.\tests\Invoke-Tests.ps1`, in `pwsh` and in `powershell` (needs Pester 5+) |
| Start without any profile | `pwsh -NoProfile` / `powershell -NoProfile` |
| Machine-only settings | Copy `profile.d\90-local.ps1.example` to `90-local.ps1` and edit it; every `profile.d\*.ps1` loads in name order |
| All four profile paths | `$PROFILE \| Select-Object *Host* \| Format-List` |
| Scripts and scheduled tasks | Run them with `pwsh -NoProfile -File ...` |

______________________________________________________________________

## Quick fixes

| You see | Do this |
| -- | -- |
| `running scripts is disabled on this system` | `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` in **that** edition |
| `... is not digitally signed` | `Unblock-File $PROFILE.CurrentUserAllHosts` |
| A command is missing over SSH or in a script | Part 2 only loads in interactive sessions. Use `ssh -t`, or check with `$ProfileLoadMs` |
| `gl` lists the current folder | It's the built-in `Get-Location`. Use `glog` |
| Red `NativeCommandError` from git in 5.1 | Only when output is redirected (`2>&1`). Harmless; PowerShell 7 doesn't do it |
| Prompt isn't `user@HOST ~\path>` | A prompt tool set up in `Microsoft.PowerShell_profile.ps1` replaced the profile's; remove its line and open a new tab |
| Duplicate tab opens in the home folder | The tab runs an older profile or another prompt; check `$ProfileVersion`, then open a new tab |
| `ssh <Tab>` or `gh <Tab>` offers files | No hosts in `~/.ssh/config`; or run `Update-ProfileCompletion` for gh and friends (no help under `AllSigned`, which refuses the unsigned cached scripts) |
| `gh <Tab>` works in 7, not in 5.1 | Something set `$ErrorActionPreference = 'Stop'`; leave it at `Continue` |
| `Install-Profile.ps1 ... is not digitally signed` | The folder came from a ZIP: `Get-ChildItem -Recurse \| Unblock-File` |
| Installer lists a tool as `failed` | Its previous cache is preserved. Retry with `Update-ProfileCompletion`, then open a new tab. |
| A new tab opens slowly | Check `$ProfileLoadMs`, then the `profile.d` snippets ([guide §14](powershell-profile-guide.md#14-startup-time)) |
