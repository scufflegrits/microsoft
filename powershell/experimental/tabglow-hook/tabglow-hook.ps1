# tabglow-hook.ps1 - prototype, not part of the profile. See README.md.
#
# Colors this Windows Terminal tab when an AI agent (Claude Code or Devin CLI)
# needs you: cyan for a permission question, green when it has finished. The
# color clears when you select the tab, when the tool you approved finishes,
# when you send a message, or when the session ends.
#
# Agents start hooks in a hidden console of their own, so writing there would
# never reach the tab. This script attaches to the console of the agent that
# started it: the first parent process that isn't a shell. No agent name is
# needed, so it works for both agents and survives a rename.
#
# Terminal doesn't tell programs when a tab is selected, so lighting a tab also
# starts a hidden watcher (this script with -Watch). It checks twice a second,
# through UI Automation, whether the selected tab of the Terminal window in
# front has this tab's title, then clears the color and exits. It also exits
# as soon as anything else clears the color. It stays out of the agent's
# console until that one write: PowerShell fails if its console changes.
#
# Written for PowerShell 7 (pwsh). Prints nothing and always exits 0, so it
# never blocks or answers anything for the agent.
# Log: %TEMP%\tabglow-hook.log (one line per run).
param([string]$EventName, [int]$Watch, [string]$Token, [string]$TabTitle)

$started = [Diagnostics.Stopwatch]::StartNew()
$asking = '00/D7/FF'   # a permission question, as rgb:RR/GG/BB (cyan)
$done = '00/E6/76'     # finished or waiting for you (green)
$light = 'Stop', 'Notification', 'PermissionRequest'
$clear = 'UserPromptSubmit', 'SessionEnd'
# Runs after every tool, so it clears only a tab this script lit. The hook
# settings skip pwsh when no marker exists.
$ifLit = 'PostToolUse'
# A marker per agent process while its tab is lit; it holds the watcher's token.
$marks = Join-Path $env:TEMP 'tabglow-lit'
$shells = 'bash.exe', 'sh.exe', 'cmd.exe', 'pwsh.exe', 'powershell.exe', 'conhost.exe', 'env.exe'
# Past these there is no agent: the script was run by hand from a tab.
$hosts = 'windowsterminal.exe', 'openconsole.exe', 'explorer.exe', 'sshd.exe'
$log = Join-Path $env:TEMP 'tabglow-hook.log'
$e = [char]27
$reset = "$e]104;264$e\"

Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class TabGlowConsole {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sa, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool WriteFile(IntPtr h, byte[] b, int n, out int w, IntPtr o);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern uint GetConsoleTitleW(StringBuilder t, uint n);
  [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] l, uint n);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AttachConsole(uint pid);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  public static string Title() { var b = new StringBuilder(1024); GetConsoleTitleW(b, 1024); return b.ToString(); }
  // For the watcher: borrow the agent's console for one write, then let go.
  public static string WriteTo(uint pid, string text) {
    FreeConsole();
    if (!AttachConsole(pid)) return "AttachConsole failed " + Marshal.GetLastWin32Error();
    string r = Write(text); FreeConsole(); return r;
  }
  public static string Write(string text) {
    IntPtr h = CreateFileW("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h == new IntPtr(-1)) return "CreateFile failed " + Marshal.GetLastWin32Error();
    byte[] b = Encoding.UTF8.GetBytes(text); int w;
    bool ok = WriteFile(h, b, b.Length, out w, IntPtr.Zero); int err = Marshal.GetLastWin32Error(); CloseHandle(h);
    return ok ? "wrote " + w : "WriteFile failed " + err;
  }
}
'@

function Add-TabGlowLog([string]$Name, [string]$Note) {
    $line = '{0} {1} {2}ms {3}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff'), $Name, $started.ElapsedMilliseconds, $Note
    try { Add-Content -LiteralPath $log -Value $line } catch { $null = $_ }   # never fail the agent over the log
}

if ($Watch) {
    # The watcher: started hidden by a lighting event, with no console of its own.
    $mark = Join-Path $marks ([string]$Watch)
    $note = 'stopped'
    try {
        $title = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($TabTitle))
        # Agents put a status symbol in front of the title and change it as they
        # work (Claude Code: a spinner, then a star), so compare what follows.
        $plain = { param($t) ($t -replace '^[^\p{L}\p{N}]+', '').Trim() }
        $want = & $plain $title
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $A = [Windows.Automation.AutomationElement]
        $isWindow = New-Object Windows.Automation.PropertyCondition($A::ClassNameProperty, 'CASCADIA_HOSTING_WINDOW_CLASS')
        $isTab = New-Object Windows.Automation.PropertyCondition($A::ControlTypeProperty, [Windows.Automation.ControlType]::TabItem)
        $selected = [Windows.Automation.SelectionItemPattern]::Pattern
        $until = (Get-Date).AddHours(12)
        while ((Get-Date) -lt $until) {
            $now = try { Get-Content -LiteralPath $mark -Raw -ErrorAction Stop } catch { '' }
            if ($now.Trim() -ne $Token) { $note = 'color changed elsewhere'; return }
            if (-not (Get-Process -Id $Watch -ErrorAction SilentlyContinue)) {
                Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue; $note = 'agent gone'; return
            }
            # No window in front while switching windows or at the lock screen.
            $hwnd = [TabGlowConsole]::GetForegroundWindow()
            $front = if ($hwnd -ne [IntPtr]::Zero) { try { $A::FromHandle($hwnd) } catch { $null } }
            if ($front -and $front.Current.ClassName -eq 'CASCADIA_HOSTING_WINDOW_CLASS') {
                $tab = $front.FindAll([Windows.Automation.TreeScope]::Descendants, $isTab) |
                    Where-Object { try { $_.GetCurrentPattern($selected).Current.IsSelected } catch { $false } } |
                    Select-Object -First 1
                if ($tab -and $want -and (& $plain $tab.Current.Name) -eq $want) {
                    # Only if no other tab has the same title: it could be that one.
                    $same = 0
                    foreach ($w in $A::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $isWindow)) {
                        foreach ($t in $w.FindAll([Windows.Automation.TreeScope]::Descendants, $isTab)) { if ((& $plain $t.Current.Name) -eq $want) { $same++ } }
                    }
                    if ($same -eq 1) {
                        Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue
                        $note = "tab selected; $([TabGlowConsole]::WriteTo([uint32]$Watch, $reset))"; return
                    }
                }
            }
            Start-Sleep -Milliseconds 500
        }
        $note = 'gave up after 12 hours'
    }
    catch { $note = "error: $($_.Exception.Message)" }
    finally { Add-TabGlowLog "Watch($Watch)" "$note; title [$title]" }
    exit 0
}

$stdin = ''
try { $stdin = [Console]::In.ReadToEnd() } catch { $stdin = '' }   # no stdin: use the argument
# Both agents send the event name on stdin; the argument is a fallback.
if ($stdin -match '"hook_event_name"\s*:\s*"([^"]+)"') { $EventName = $Matches[1] }

$note = ''
try {
    $color = if ($EventName -eq 'PermissionRequest' -or $stdin -match '"notification_type"\s*:\s*"permission_prompt"') { $asking } else { $done }
    $text = if ($light -contains $EventName) { "$e]4;264;rgb:$color$e\" }
            elseif ($clear -contains $EventName -or $ifLit -contains $EventName) { $reset }
    if (-not $text) { $note = 'event ignored'; return }
    # Claude Code's reminder after a minute idle: Stop already lit the tab, and
    # if you have seen it since, lighting it again would only be noise.
    if ($stdin -match '"notification_type"\s*:\s*"idle_prompt"') { $note = 'idle reminder ignored'; return }

    # The parent chain, from one process query.
    $all = @{}
    Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, ExecutablePath | ForEach-Object { $all[[int]$_.ProcessId] = $_ }
    $chain = @(); $target = $null; $shell = $null
    $id = [int]$all[$PID].ParentProcessId
    for ($i = 0; $i -lt 10 -and $all.ContainsKey($id); $i++) {
        $p = $all[$id]
        $chain += "$($p.Name)($id)"
        $name = $p.Name.ToLowerInvariant()
        if ($hosts -contains $name) { break }
        if (-not $target -and $shells -notcontains $name) { $target = $p }
        # The shell the agent started this hook with, for the log.
        if (-not $shell -and $name -in 'bash.exe', 'sh.exe') { $shell = $p.ExecutablePath }
        $id = [int]$p.ParentProcessId
    }
    # The hand-run case has no agent, so no marker and no watcher.
    $mark = if ($target) { Join-Path $marks ([string]$target.ProcessId) }
    if ($ifLit -contains $EventName -and -not ($mark -and (Test-Path -LiteralPath $mark))) {
        $note = 'not lit; nothing to clear'; return
    }
    $list = New-Object 'uint32[]' 16
    $before = [TabGlowConsole]::GetConsoleProcessList($list, 16)

    $attach = 'no agent found; writing to own console'
    if ($target) {
        $null = [TabGlowConsole]::FreeConsole()
        $attach = if ([TabGlowConsole]::AttachConsole([uint32]$target.ProcessId)) { "attached to $($target.Name)($($target.ProcessId))" }
                  else {
                      $err = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                      # Back to the parent's console, so the write still goes somewhere sane.
                      $back = [TabGlowConsole]::AttachConsole([uint32]::MaxValue)
                      "AttachConsole($($target.Name)($($target.ProcessId))) failed $err, parent console $back"
                  }
    }
    # The marker first: a new token makes any older watcher for this tab exit
    # before it could clear the new color.
    $token = [guid]::NewGuid().ToString('n')
    if ($mark -and $light -contains $EventName) {
        $null = New-Item -ItemType Directory -Path $marks -Force
        Set-Content -LiteralPath $mark -Value $token
    }
    $note = "consoleProcsBefore=$before $attach; $([TabGlowConsole]::Write($text)) chain=$($chain -join '<') shell=[$shell]"
    if ($mark) {
        if ($light -contains $EventName) {
            # The tab's title, as the agent set it, tells the watcher which tab
            # is this one.
            $title = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([TabGlowConsole]::Title()))
            $run = Start-Process -FilePath (Get-Process -Id $PID).Path -WindowStyle Hidden -PassThru -ArgumentList @(
                '-NoLogo', '-NoProfile', '-NonInteractive', '-File', "`"$PSCommandPath`"",
                '-Watch', $target.ProcessId, '-Token', $token, '-TabTitle', $title)
            $note += " watcher=$($run.Id)"
        }
        else { Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue }
    }
}
catch { $note = "error: $($_.Exception.Message)" }
finally { Add-TabGlowLog $EventName $note }
exit 0
