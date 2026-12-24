# tabglow-hook (prototype)

**Experimental. Not part of the profile, not installed by `Install-Profile.ps1`
and not covered by the test suite.** It may change or be removed.

When an AI coding agent (Claude Code or Devin CLI) finishes its turn in a
Windows Terminal tab you aren't looking at, this hook colors that tab so you
notice. Sending your next message clears the color, and so does ending the
session.

## How it works

The agents run hooks: commands started at set moments, with details of the
moment as JSON on stdin. `tabglow-hook.ps1` reads the event name and writes
Windows Terminal's tab-color code:

| Event | Effect |
| -- | -- |
| `Stop` (the agent finished its turn) | Tab turns cyan |
| `Notification` (Claude Code only: a permission question, or idle for a minute) | Tab turns cyan |
| `PermissionRequest` (Devin CLI) | Tab turns cyan (untested; see Limits) |
| `UserPromptSubmit` (you sent a message) | Color cleared |
| `SessionEnd` | Color cleared |

The agents start hooks in a hidden console of their own, so a hook's output
never reaches the tab. The script attaches to the console of the agent that
started it: the first parent process that isn't a shell (`bash`, `sh`,
`cmd`, `pwsh`, `powershell`, `conhost`, `env`). It needs no agent name, so it
works for both agents and survives a rename. Run by hand from a tab, it
colors that tab.

The script prints nothing and always exits 0, so it never blocks or answers
anything for the agent. Each run adds a line to `%TEMP%\tabglow-hook.log`:
the event, how long it took, which process it attached to and the parent
chain (process names and numbers).

## Requirements

Windows Terminal, PowerShell 7 (`pwsh`), and Claude Code or Devin CLI.

## Try it

1. Note where this folder is, for example the clone at
   `C:\src\microsoft\powershell\experimental\tabglow-hook`. In the settings
   below, replace `C:/Tools/tabglow-hook` with that path, keeping forward
   slashes.
2. Check the script by hand in a Windows Terminal tab:

   ```powershell
   '{"hook_event_name":"Stop"}' | pwsh -NoLogo -NoProfile -File .\tabglow-hook.ps1
   ```

   The tab should turn cyan. Clear it and read the log:

   ```powershell
   '{"hook_event_name":"UserPromptSubmit"}' | pwsh -NoLogo -NoProfile -File .\tabglow-hook.ps1
   Get-Content $env:TEMP\tabglow-hook.log -Tail 2
   ```

   Both lines should say `wrote`. An execution-policy error means policy
   blocks unsigned scripts on that machine.
3. Use a throwaway project folder, so the hooks apply only there.

### Devin CLI

Copy [`hooks.v1.json`](hooks.v1.json) to `.devin\hooks.v1.json` in the
throwaway folder, fix the paths, start `devin` there and type `/hooks`: it
should list `Stop`, `UserPromptSubmit` and `SessionEnd`.

Devin CLI has no `Notification` event and reports it as invalid, so don't
use the Claude Code settings below for Devin. Devin also reads
`.claude\settings.json`, so don't try both agents in the same folder.

### Claude Code

Create `.claude\settings.json` in the throwaway folder. Each event takes a
list; a single object is rejected at startup.

```json
{
  "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/tabglow-hook/tabglow-hook.ps1 Stop" } ] } ],
    "Notification": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/tabglow-hook/tabglow-hook.ps1 Notification" } ] } ],
    "UserPromptSubmit": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/tabglow-hook/tabglow-hook.ps1 UserPromptSubmit" } ] } ],
    "SessionEnd": [ { "hooks": [ { "type": "command", "command": "pwsh -NoLogo -NoProfile -File C:/Tools/tabglow-hook/tabglow-hook.ps1 SessionEnd" } ] } ]
  }
}
```

### What to check

1. Ask something short, such as "Reply with just the word OK.", then switch
   to another tab at once.
2. When the agent finishes, its tab turns cyan (dim, because Terminal draws
   background tabs' colors at 30%).
3. Switch back: still cyan. Nothing clears it when the tab is selected.
4. Send another message: the color clears.
5. Exit the agent: the tab returns to normal.
6. Read the end of `%TEMP%\tabglow-hook.log`. `attached to ...` names the
   agent's process. `no agent found` or `AttachConsole ... failed` means the
   console couldn't be reached.

To undo, delete the throwaway folder; the hooks live only there.

## Limits

- **A tint, not a glow:** a background tab's color is drawn at 30%, so it
  stands out only if no other tab uses a similar color.
- **No clearing on focus:** the color stays until you send a message or end
  the session. Answering a permission question doesn't clear it either.
- **About a second per run** (`pwsh` startup and compiling a small helper).
  The agent waits for `UserPromptSubmit` before handling a message, so each
  message starts about a second later.
- **Depends on how agents start hooks.** If an agent update changes that, the
  color can stop appearing; nothing breaks otherwise.
- **`PermissionRequest` is untested.** In Devin CLI that hook can approve or
  block a tool. The script answers nothing, but Devin's documentation doesn't
  say what an empty answer means, so it is left out of `hooks.v1.json`. Try it
  only in a throwaway folder with a harmless command, and confirm the agent
  still asks you.

## Tested

Claude Code 2.1.357 on Windows 11 with Windows Terminal 1.25.3131.0 and
PowerShell 7.7.1, December 2026: the tab turned cyan on `Stop` and on
`Notification` (a permission question, and an idle wait of about a minute),
cleared on `UserPromptSubmit` and `SessionEnd`, and the script attached to
`claude.exe` without being given its name. Devin CLI is not tested yet; its hooks are
taken from its documentation.
