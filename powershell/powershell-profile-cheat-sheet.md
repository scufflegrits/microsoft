---
Title: PowerShell Profile Cheat Sheet
Version: r2.4.5
Updated: 2026-12-21
Reference build: PowerShell 7.7.1, Windows 11 24H2 (build 26100)
Scope: Install, commands, keys, and everyday tasks for the annotated profile.ps1 in this folder
Companion: powershell-profile-guide
Topics: PowerShell profile, Install-Profile.ps1, aliases, functions, grep, git shortcuts, tab completion, PSReadLine keys, history, tests, troubleshooting
---

# PowerShell Profile Cheat Sheet

> Quick reference for [`profile.ps1`](profile.ps1) in this folder. For why
> each piece works the way it does, see the
> [PowerShell Profile Guide](powershell-profile-guide.md). For where the
> ideas came from, see the [README](README.md#credits). Every command
> below assumes PowerShell 7.6 or later.

## Contents

- [Help](#help)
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

## Help

After installing the profile, open a new interactive tab.

| Type | Result |
| -- | -- |
| `h` or `aliashelp` | Menu, profile commands and settings |
| `filehelp` or `h file` | Folders, files and search |
| `syshelp` or `h sys` | Processes, environment and system |
| `nethelp` or `h net` | Network and history |
| `sshhelp` or `h ssh` | SSH keys, `sshconfig`, PuTTY sessions and SSH config hosts |
| `githelp` or `h git` | Git shortcuts |
| `termhelp` or `h term` | Keys, Tab completion, prompt, tab color and title |
| `h grep`, `h 'git switch'`, `h '-r'` | Find literal text anywhere in the topics or Profile section |
| `h '$Profile'` | Find profile variables and settings |
| `h \| grep git` | Filter just the menu |
| `$lines = h -Plain`, `h git -Plain > git.txt` | Capture text without terminal colors |

If the right border wraps at 80 columns, use `(h | grep git).Line`.

Use `history -Count 5` for the last five commands. To restore the old
`h` shortcut, put `Set-Alias h Get-History` in `profile.d\90-local.ps1`.
Use `aliashelp` to reach the menu afterward.

______________________________________________________________________

## Install

From a checkout of this folder, in PowerShell 7.6 or later:

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser   # if your policy allows it
.\Install-Profile.ps1 -WhatIf                         # preview
.\Install-Profile.ps1                                 # install or update
.\Install-Profile.ps1 -Undo                           # reverse one install or update
.\Install-Profile.ps1 -Uninstall                      # restore the pre-install files
```

Both commands keep `Documents\PowerShell\profile-backups`. Add `-WhatIf`
to preview either command. If recovery reports an edit, move the edited
file somewhere safe and retry. See [recovery and cleanup](powershell-profile-guide.md#removing-the-profile-completely).
For a ZIP download, review the scripts and run
`Get-ChildItem -Recurse | Unblock-File` in the extracted folder first.
To keep a profile you already have, load this one from it instead
([how](powershell-profile-guide.md#keeping-your-own-profile)).

In a new tab, `$PROFILE.CurrentUserAllHosts` names this edition's startup
file. `$ProfileSource` shows the profile loaded from `Documents\PowerShell\profile.ps1`.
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
| `open [PATH\|URL]` | `xdg-open` | `open .` (Explorer) · `open https://example.com` · `open ms-settings:display` |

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
| `path` | `echo $PATH \| tr : '\n'` | One entry per line, with `Scope` (Machine, User, or Session for added since the tab opened), `Exists` and `Duplicate`. `-Machine`, `-User` |
| `sysinfo` | `hostnamectl` | Windows build, uptime, restart pending, hardware, disks, addresses, shell versions. Under a second; runs no programs |
| `sysinfo -Tools` | | Adds Python, pip, uv, Git, Node.js, .NET SDK, gh and winget versions |
| `export NAME=value ...` | `export` | `export HTTPS_PROXY=http://proxy:8080 NO_PROXY=localhost`. This session only |
| `admin` | n/a | New elevated Windows Terminal in the current folder (UAC prompt) |
| `color [NAME\|reset]` | n/a | Color this Windows Terminal tab for the session: `color blue`, `color 1565C0`. `quake`, `matrix`, `amber` and `c64` also recolor the pane. `color reset` undoes it all, and `color` lists the names. Help: `h color` |
| `tabglow [off]` | n/a | Highlight this tab in amber until the prompt after the next command; `off` clears it. To glow after long commands, set `$ProfileTabAlertSeconds = 15` in `90-local.ps1` (also `$ProfileTabAlertOnFailure`, `$ProfileTabAlertOnInput`, `$ProfileTabAlertBell`). Help: `h tabglow` |
| `title [TEXT\|reset]` | n/a | Name this tab for the session: `title web01 patching`. `title` alone asks for the name and takes any characters; inline, quote text with `; & # ( ) $`. With a color: `title web01; color red`. Undo both: `title reset; color reset`. Help: `h title` |
| `psmodules [NAME] [-All]` | `pip list` | Installed modules: newest version, how many versions, folder, which PowerShell loads it, repository. `-BuiltIn` adds Windows' own |
| `promptstyle [NAME]` | `PS1=...` | Show the prompt styles, or use one for this session: `classic`, `framework`, `minimal`, `off` ([Prompt](#prompt)) |
| `psdefault [5\|7]` | `update-alternatives` | Show or choose what `powershell` starts at a PowerShell 7 prompt. `powershell.exe` is always 5.1 ([guide §6](powershell-profile-guide.md#6-windows-powershell-51)) |
| `sudo <command>` | `sudo` | Windows' own `sudo.exe` (Settings → System → For developers), not part of the profile |

______________________________________________________________________

## Network and history

| Command | bash | Notes |
| -- | -- | -- |
| `ports` | `ss -tlnp` | Listening TCP ports with process names |
| `ipa` | `ip -br a` | Addresses per interface, as `address/prefix` |
| `tn HOST [PORT]` | `nc -zv` | `tn 10.0.0.5 443`. Look at `TcpTestSucceeded`. An `~/.ssh/config` alias works too: `tn web1` uses the host name and port `ssh web1` would (default 22) |
| `flushdns` | `resolvectl flush-caches` | Needs an elevated session |
| `sshcopyid [user@]HOST ...` | `ssh-copy-id` | Asks which key, copies it to Linux hosts, checks a key login, then offers a `~/.ssh/config` entry. `-Key NAME`, `-Port N`, `-NoConfig`. Also `ssh-copy-id` |
| `sshkeys` | `ssh-keygen -l` | Your public keys with type, comment and SHA256 fingerprint |
| `puttysessions` | | PuTTY's saved sessions: host, port, user, protocol, key file. `-Config` prints `Host` entries to add yourself; `.ppk` keys need converting in PuTTYgen |
| `sshconfig` | `$EDITOR ~/.ssh/config` | Opens it (creating it if missing) after checking permissions and syntax. `-Check` only checks; `-Fix` repairs permissions |
| `hist TEXT` | `history \| grep` | Searches the saved history from **every** session. The last 30 matches |
| Up arrow / `Ctrl+R` | `PROMPT_COMMAND='history -a'` | All tabs share one history file. Up arrow: this tab's commands, plus the file as it was when the tab opened. `Ctrl+R` and `hist` also find commands from other open tabs |
| `hist` | `history 30` | The last 30 saved lines |
| `history` / `r N` | `history` / `!N` | Built in: this session's history, and run entry N again |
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
(.venv) user@HOST ~\src\app (main) 12s 1 job [1] >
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
| `> ` at the start of a line | The command above isn't finished; `Ctrl+C` cancels it |

| Task | Command |
| -- | -- |
| Shorten long paths to the last 3 folders | `$ProfilePromptPathDepth = 3` in `profile.d\90-local.ps1` |
| See the prompt styles, or use one now | `promptstyle`, `promptstyle framework` (also `classic`, `minimal`, `off`). Help: `h promptstyle` |
| Keep a prompt style | `$ProfilePromptStyle = 'framework'` in `profile.d\90-local.ps1` |
| New tab or pane in the current folder (Windows Terminal) | `Ctrl+Shift+D` or `Alt+Shift+D` |

______________________________________________________________________

## Tab completion

| Type, then `Tab` | Offers |
| -- | -- |
| `ssh ` · `sftp ` · `ssh user@` · `ssh -J ` | Literal aliases from `~/.ssh/config` and its includes. Aliases containing spaces are skipped |
| `scp ` | `host:`, then type the remote path |
| `tn ` · `Test-NetConnection -ComputerName ` · `Enter-PSSession -HostName ` · `sshcopyid ` | The same hosts |
| `sshcopyid -Key ` | Key names from `~/.ssh` |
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
| `rm [-r] [-f] PATH...` | `rm` | `-r` folders and their contents, `-f` hidden and read-only files, `-rf` both; plain `rm` asks before deleting a non-empty folder. As in bash, `[` `]` in a name are a wildcard: `rm -LiteralPath 'a[1].txt'` deletes that exact name |
| `which NAME` | `which` / `type` | Alias for `Get-Command`; shows aliases, functions, and programs |
| `np FILE` | n/a | Notepad |
| `curl` | `curl` | The real `curl.exe` |

`rm` takes GNU flags as well as PowerShell's: `rm -rf DIR`, `rm -fr DIR`,
`rm -r -f DIR`, and `rm -r -fo DIR` all delete a folder and everything in it,
hidden and read-only files included. Plain `rm DIR` still asks first when the
folder isn't empty. Add `-WhatIf` to see what would go.
Separate several names with spaces or commas. Quote a name that contains a
space: `rm -rf My Folder` deletes `My` and `Folder`. An unknown option stops
`rm` before it deletes anything. With `-Filter`, `-Include`, or `-Exclude`, use
commas.
The other built-in aliases (`ls`, `cat`, `cp`, `mv`, `ps`, `kill`) take
PowerShell parameters only.

______________________________________________________________________

## Keys (PSReadLine)

Emacs edit mode, the same as bash's default:

| Keys | Action |
| -- | -- |
| Type a prefix, then `Up` / `Down` | Steps through history lines that **start with** the prefix |
| `Ctrl+R` / `Ctrl+S` | Search history backward / forward |
| `Tab` | Completes the longest common prefix; press again to list or cycle matches |
| `Ctrl+Spacebar` | Opens the selectable completion menu |
| `F2` | Switches suggestions between the list and gray inline text |
| `Right` or `End` | Accepts the gray inline suggestion |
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
| Edit the profile | `Edit-Profile` (uses `$env:EDITOR`, including options such as `code --wait`). An update replaces `profile.ps1`, so keep your own settings in `profile.d\90-local.ps1` |
| Refresh cached completions | `Update-ProfileCompletion`, then open a new tab |
| Choose completion generators | Edit `$ProfileCompletionTools` in a local snippet |
| Suggest parameters and paths as you type | `installdeps` (installs Microsoft's CompletionPredictor; `-WhatIf` previews) |
| Suggest a winget package for missing commands | `installdeps CommandNotFound` ([guide §8](powershell-profile-guide.md#8-psreadline-the-inputrc-of-powershell)) |
| Settings below | Put them in `profile.d\90-local.ps1` so updates keep them |
| Disable automatic listings | `$ProfileCdList = $false` |
| Shorten the prompt path | `$ProfilePromptPathDepth = 3` (0 shows the whole path) |
| Prompt style | `$ProfilePromptStyle = 'framework'` (`classic`, `framework`, `minimal`, `off`) |
| Keep progress bars off the tab and taskbar | `$PSStyle.Progress.UseOSCIndicator = $false` |
| Set help width | `$ProfileHelpWidth = 60` (0 detects the window) |
| Reload after editing | `. $PROFILE.CurrentUserAllHosts` (a new tab is cleaner) |
| See which file loaded | `$ProfileSource` |
| How long it took | `$ProfileLoadMs` |
| Which revision is installed | `$ProfileVersion` (compare with the guide's `Version`) |
| Update to the repository's copy | `.\Install-Profile.ps1` (says `up to date` if nothing changed) |
| Run the tests | `.\tests\Invoke-Tests.ps1`, in `pwsh` 7.6 or later (needs Pester 6.3.0+) |
| Start without any profile | `pwsh -NoProfile` / `powershell -NoProfile` |
| Machine-only settings | Copy `profile.d\90-local.ps1.example` to `90-local.ps1` and edit it. Updates never touch it, and it isn't in git. Every `profile.d\*.ps1` loads in name order. All settings: [guide §13](powershell-profile-guide.md#13-profiled-snippets) |
| All four profile paths | `$PROFILE \| Select-Object *Host* \| Format-List` |
| Scripts and scheduled tasks | Run them with `pwsh -NoProfile -File ...` |

______________________________________________________________________

## Quick fixes

| You see | Do this |
| -- | -- |
| `running scripts is disabled on this system` | `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser` in **that** edition |
| `... is not digitally signed` | `Unblock-File $PROFILE.CurrentUserAllHosts` |
| `profile.ps1 cannot be run because it contained a "#requires" statement` | `powershell` is 5.1; run scripts with `pwsh`. Rename the old r1 loader ([guide §6](powershell-profile-guide.md#6-windows-powershell-51)) |
| A command is missing over SSH or in a script | Part 2 only loads in interactive sessions. Use `ssh -t`, or check with `$ProfileLoadMs` |
| `gl` lists the current folder | It's the built-in `Get-Location`. Use `glog` |
| Prompt isn't `user@HOST ~\path >` | `promptstyle` shows the style in use; `promptstyle classic` switches back. Otherwise a prompt tool set up in `Microsoft.PowerShell_profile.ps1` replaced the profile's; remove its line and open a new tab |
| Duplicate tab opens in the home folder | The tab runs an older profile or another prompt; check `$ProfileVersion`, then open a new tab |
| `color blue` doesn't change the tab | A color picked from the tab's right-click menu takes precedence; reset it there |
| `title a;b` runs `b` as a command | `;` ends a command. Type `title` alone and answer the question, or quote: `title 'a;b'` |
| `title web01` doesn't rename the tab | A name typed in the tab takes precedence (rename it to nothing), and `suppressApplicationTitle` keeps a profile's title fixed |
| `sshcopyid`: server must run sh | Its login shell isn't sh-compatible, or it's a Windows server; add the key by hand |
| `sshcopyid`: key login failed | A key with a passphrase needs `ssh-add` first; then `ssh -i KEY HOST` |
| `Bad owner or permissions` on the SSH config | Others can write to it or own it: `sshconfig -Fix` |
| Config entry `Not added` | An earlier `Host *` sets the same option; put the printed lines above it |
| `ssh <Tab>` or `gh <Tab>` offers files | Check `Get-SshConfigHost` for SSH. For cached tools, run `Update-ProfileCompletion -Verbose`, then open a new tab. `AllSigned` refuses unsigned scripts |
| `Install-Profile.ps1 ... is not digitally signed` | The folder came from a ZIP: `Get-ChildItem -Recurse \| Unblock-File` |
| Installer lists a tool as `failed` | Its previous cache is preserved. Retry with `Update-ProfileCompletion`, then open a new tab. |
| A new tab opens slowly | Check `$ProfileLoadMs`, then the `profile.d` snippets ([guide §14](powershell-profile-guide.md#14-startup-time)) |
