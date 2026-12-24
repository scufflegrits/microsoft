# tabglow-hook (prototype)

**Experimental. Not part of the profile, not installed by `Install-Profile.ps1`
and not covered by the test suite.** It may change or be removed.

When an AI coding agent (Claude Code or Devin CLI) needs you in a Windows
Terminal tab you aren't looking at, this hook colors that tab so you notice:
cyan when it asks permission, green when it has finished. Selecting the tab
clears the color, and so does approving, sending a message or ending the
session. It clears only a color it set itself.

## How it works

The agents run hooks: commands started at set moments, with details of the
moment as JSON on stdin. `tabglow-hook.ps1` reads the event name and writes
Windows Terminal's tab-color code:

| Event | Effect |
| -- | -- |
| `Stop` (the agent finished its turn) | Tab turns green |
| `Notification` (Claude Code only: a permission question) | Tab turns cyan |
| `PermissionRequest` (Devin CLI: a permission question) | Tab turns cyan |
| `PostToolUse` (a tool finished, such as one you approved) | Color cleared, only if this script lit it |
| `UserPromptSubmit` (you sent a message) | Color cleared |
| `SessionEnd` | Color cleared |

The agents start hooks in a hidden console of their own, so a hook's output
never reaches the tab. The script attaches to the console of the agent that
started it: the first parent process that isn't a shell (`bash`, `sh`,
`cmd`, `pwsh`, `powershell`, `conhost`, `env`). It needs no agent name, so it
works for both agents and survives a rename. Run by hand from a tab, it
colors that tab.

Claude Code's other `Notification`, a reminder after a minute idle, is
ignored: `Stop` already lit the tab.

Terminal doesn't tell programs when a tab is selected. So lighting a tab also
starts a hidden watcher: the same script with `-Watch`, in its own hidden
console. Twice a second it asks Windows (UI Automation) which tab is selected
in the Terminal window in front. When that tab's title matches the agent's
tab, it clears the color and exits. The agent's status symbol at the start of
the title is ignored, since it changes as the agent works. The watcher also
exits when anything else clears the color, when the agent exits, or after 12
hours. A marker file in `%TEMP%\tabglow-lit` per agent records that the
script lit the tab, so it never clears a color you set yourself.

The script prints nothing and always exits 0, so it never blocks or answers
anything for the agent. Each run adds a line to `%TEMP%\tabglow-hook.log`:
the event, how long it took, which process it attached to and the parent
chain (process names and numbers).

## Requirements

Windows Terminal, PowerShell 7 (`pwsh`), and Claude Code or Devin CLI.

## Try it

1. Copy the script to `C:\Tools\devin\hooks\tabglow-hook`, the path the
   settings below use. `C:\Tools\devin\hooks` holds Devin hooks under
   development, one folder each. In PowerShell, from this folder:

   ```powershell
   New-Item -ItemType Directory C:\Tools\devin\hooks\tabglow-hook -Force | Out-Null
   Copy-Item .\tabglow-hook.ps1 C:\Tools\devin\hooks\tabglow-hook\ -Force
   Unblock-File C:\Tools\devin\hooks\tabglow-hook\tabglow-hook.ps1
   ```

   The hooks run this copy, not the file in your clone, so after a
   `git pull` that changes the script, run the `Copy-Item` line again. The
   settings write the path with forward slashes because the agents run hook
   commands through bash, where a backslash is an escape character.
2. Check the script by hand in a Windows Terminal tab:

   ```powershell
   '{"hook_event_name":"Stop"}' | pwsh -NoLogo -NoProfile -File C:\Tools\devin\hooks\tabglow-hook\tabglow-hook.ps1
   ```

   The tab should turn green. (Run by hand there is no agent, so no watcher:
   selecting the tab won't clear it.) Clear it and read the log:

   ```powershell
   '{"hook_event_name":"UserPromptSubmit"}' | pwsh -NoLogo -NoProfile -File C:\Tools\devin\hooks\tabglow-hook\tabglow-hook.ps1
   Get-Content $env:TEMP\tabglow-hook.log -Tail 2
   ```

   Both lines should say `wrote`. An execution-policy error means policy
   blocks unsigned scripts on that machine.
3. Use a throwaway project folder, so the hooks apply only there.

### Devin CLI

Save this as `.devin\hooks.v1.json` in the throwaway folder (the same as
[`hooks.v1.json`](hooks.v1.json) here):

```json
{
  "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 Stop", "timeout": 10 } ] } ],
  "PermissionRequest": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 PermissionRequest", "timeout": 10 } ] } ],
  "UserPromptSubmit": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 UserPromptSubmit", "timeout": 10 } ] } ],
  "PostToolUse": [ { "hooks": [ { "type": "command", "command": "for f in \"$TEMP\"/tabglow-lit/*; do [ -e \"$f\" ] && { pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 PostToolUse; exit 0; }; done; exit 0", "timeout": 10 } ] } ],
  "SessionEnd": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 SessionEnd", "timeout": 10 } ] } ]
}
```

Start `devin` there and type `/hooks`: it should list all five, under
Devin's own names (such as `stop` and `user_prompt`).

To check that the `PostToolUse` setting works with the bash that runs the
hooks (Devin may use Cygwin's, Git Bash or another), let the agent run a
hook once, then in PowerShell:

```powershell
$bash = (Select-String -Path $env:TEMP\tabglow-hook.log -Pattern 'shell=\[([^\]]+)\]' | Select-Object -Last 1).Matches.Groups[1].Value
"bash: $bash"
New-Item -ItemType Directory $env:TEMP\tabglow-lit -Force | Out-Null
Set-Content $env:TEMP\tabglow-lit\check 'x'
& $bash -c 'for f in "$TEMP"/tabglow-lit/*; do [ -e "$f" ] && { echo GUARD-OK; exit 0; }; done; echo GUARD-MISSES'
Remove-Item $env:TEMP\tabglow-lit\check
```

The log names the bash that started the hook, which may not be the first
`bash.exe` on your PATH. The test leaves a marker where the script would
and runs the same check as the setting. `GUARD-OK` means `PostToolUse` works.
`GUARD-MISSES` means that bash sees a different temp folder, so
`PostToolUse` does nothing; selecting the tab still clears the color. The
check uses only bash built-ins, since a bash started by an agent may have no
`ls` or other tools on its PATH.

Devin CLI has no `Notification` event and reports it as invalid, so don't
use the Claude Code settings below for Devin. Devin also reads
`.claude\settings.json`, so don't try both agents in the same folder.

### Claude Code

Create `.claude\settings.json` in the throwaway folder. Each event takes a
list; a single object is rejected at startup.

```json
{
  "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 Stop" } ] } ],
    "Notification": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 Notification" } ] } ],
    "PostToolUse": [ { "hooks": [ { "type": "command", "command": "for f in \"$TEMP\"/tabglow-lit/*; do [ -e \"$f\" ] && { pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 PostToolUse; exit 0; }; done; exit 0" } ] } ],
    "UserPromptSubmit": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 UserPromptSubmit" } ] } ],
    "SessionEnd": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/devin/hooks/tabglow-hook/tabglow-hook.ps1 SessionEnd" } ] } ]
  }
}
```

### What to check

1. Ask for something that needs your approval, such as "Create a file named
   test.txt containing hi", then switch to another tab at once.
2. When the agent asks, its tab turns cyan (dim, because Terminal draws
   background tabs' colors at 30%).
3. Select the tab: the color clears within about a second. Approve.
4. Switch to another tab again before the agent finishes. When it finishes,
   its tab turns green.
5. Select the tab: the color clears within about a second.
6. Read the end of `%TEMP%\tabglow-hook.log`. `attached to ...` names the
   agent's process. `no agent found` or `AttachConsole ... failed` means the
   console couldn't be reached.

To undo, delete the throwaway folder; the hooks live only there.

### What to report

When trying it for a new agent or machine, collect these after one run of
"What to check". Each item says what it shows.

1. **The bash check output** (Devin CLI only): the two lines the check above
   prints, `bash: ...` and `GUARD-OK` or `GUARD-MISSES`. This shows whether
   `PostToolUse` can work there.
2. **What you saw, step by step.** For each, yes or no:
   - The tab turned cyan while the agent asked.
   - Selecting it cleared the cyan.
   - The tab turned green when the agent finished.
   - Selecting it cleared the green.
   - Any window flashed or stayed open when the tab lit.
3. **The end of the log**, which shows the events, timing, process chain,
   and each watcher's result:

   ```powershell
   Get-Content $env:TEMP\tabglow-hook.log -Tail 15
   ```

4. **What is left running** afterward, once both colors have cleared. Both
   numbers should be 0; anything else means a watcher didn't exit:

   ```powershell
   "watchers: " + @(Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" | Where-Object CommandLine -match ' -Watch ').Count
   "markers: " + @(Get-ChildItem $env:TEMP\tabglow-lit -File -ErrorAction SilentlyContinue).Count
   ```

The log holds process names and numbers, folder paths and tab titles. Blank
out anything private before sharing it.

## Limits

- **A tint, not a glow:** a background tab's color is drawn at 30%, so it
  stands out only if no other tab uses a similar color.
- **Selecting the tab is matched by its title.** If two tabs have the same
  title, the watcher can't tell them apart and leaves the color until you
  approve, send a message or end the session. If the agent renames the tab
  while it's lit, likewise.
- **In front, it flashes.** When the agent finishes in the tab you're looking
  at, the tab turns green and clears about a second later.
- **One hidden `pwsh` per lit tab** while it waits, checking twice a second.
  It exits once the color clears.
- **`PostToolUse` runs after every tool.** It clears the color after you
  approve a tool if the watcher hasn't already. Starting `pwsh` each time would
  slow the agent down, so the setting runs a quick file check first: the
  script leaves a marker in `%TEMP%\tabglow-lit` while a tab is lit, and
  `pwsh` starts only when a marker exists. The check needs the agent to run
  hooks through a bash that sees the Windows temp folder (see the check under
  Devin CLI); without it, the click and your next message still clear the
  color.
- **Half a second to a second per run** (`pwsh` startup and compiling a
  small helper). The agent waits for `UserPromptSubmit` before handling a
  message, so each message starts that much later.
- **Depends on how agents start hooks.** If an agent update changes that, the
  color can stop appearing; nothing breaks otherwise.
- **`PermissionRequest` could answer for you.** In Devin CLI that hook can
  approve or block a tool by printing a decision or exiting with code 2. The
  script prints nothing and exits 0, and in testing Devin still asked. Keep
  it that way if you change the script.

## Tested

Claude Code 2.1.357 on Windows 11 with Windows Terminal 1.25.3131.0 and
PowerShell 7.7.1, December 2026: in a background tab, a permission question
turned the tab cyan and finishing turned it green; selecting the tab cleared
each within 0.9 to 1.4 seconds. It also cleared on `UserPromptSubmit`,
`SessionEnd` and, about 2 seconds after an approval, `PostToolUse`. The script
attached to `claude.exe` without being given its name, and no window
appeared for the watcher.

Devin CLI on Windows with Windows Terminal and PowerShell 7, December 2026,
before the two colors and the watcher: the tab turned cyan on `Stop` and on
`PermissionRequest` while Devin waited for approval, Devin still asked
before running the command, and the script attached to `devin-fed.exe`
without being given its name. Each run took 0.4 to 0.6 seconds. Devin, like
Claude Code, starts hooks through bash.
