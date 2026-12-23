# tabglow-hook.ps1 - prototype, not part of the profile. See README.md.
#
# Colors this Windows Terminal tab when an AI agent (Claude Code or Devin CLI)
# finishes or needs you, and clears the color when you send a message.
#
# Agents start hooks in a hidden console of their own, so writing there would
# never reach the tab. This script attaches to the console of the agent that
# started it: the first parent process that isn't a shell. No agent name is
# needed, so it works for both agents and survives a rename.
#
# Written for PowerShell 7 (pwsh). Prints nothing and always exits 0, so it
# never blocks or answers anything for the agent.
# Log: %TEMP%\tabglow-hook.log (one line per run).
param([string]$EventName)

$started = [Diagnostics.Stopwatch]::StartNew()
$color = '00/D7/FF'   # the highlight, as rgb:RR/GG/BB (cyan)
$light = 'Stop', 'Notification', 'PermissionRequest'
$clear = 'UserPromptSubmit', 'SessionEnd'
$shells = 'bash.exe', 'sh.exe', 'cmd.exe', 'pwsh.exe', 'powershell.exe', 'conhost.exe', 'env.exe'
# Past these there is no agent: the script was run by hand from a tab.
$hosts = 'windowsterminal.exe', 'openconsole.exe', 'explorer.exe', 'sshd.exe'
$log = Join-Path $env:TEMP 'tabglow-hook.log'

$stdin = ''
try { $stdin = [Console]::In.ReadToEnd() } catch { $stdin = '' }   # no stdin: use the argument
# Both agents send the event name on stdin; the argument is a fallback.
if ($stdin -match '"hook_event_name"\s*:\s*"([^"]+)"') { $EventName = $Matches[1] }

$note = ''
try {
    $e = [char]27
    $text = if ($light -contains $EventName) { "$e]4;264;rgb:$color$e\" }
            elseif ($clear -contains $EventName) { "$e]104;264$e\" }
    if (-not $text) { $note = 'event ignored'; return }

    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class TabGlowConsole {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sa, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool WriteFile(IntPtr h, byte[] b, int n, out int w, IntPtr o);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] l, uint n);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AttachConsole(uint pid);
  public static string Write(string text) {
    IntPtr h = CreateFileW("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h == new IntPtr(-1)) return "CreateFile failed " + Marshal.GetLastWin32Error();
    byte[] b = Encoding.UTF8.GetBytes(text); int w;
    bool ok = WriteFile(h, b, b.Length, out w, IntPtr.Zero); int err = Marshal.GetLastWin32Error(); CloseHandle(h);
    return ok ? "wrote " + w : "WriteFile failed " + err;
  }
}
'@

    # The parent chain, from one process query.
    $all = @{}
    Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name | ForEach-Object { $all[[int]$_.ProcessId] = $_ }
    $chain = @(); $target = $null
    $id = [int]$all[$PID].ParentProcessId
    for ($i = 0; $i -lt 10 -and $all.ContainsKey($id); $i++) {
        $p = $all[$id]
        $chain += "$($p.Name)($id)"
        $name = $p.Name.ToLowerInvariant()
        if ($hosts -contains $name) { break }
        if (-not $target -and $shells -notcontains $name) { $target = $p }
        $id = [int]$p.ParentProcessId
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
    $note = "consoleProcsBefore=$before $attach; $([TabGlowConsole]::Write($text)) chain=$($chain -join '<')"
}
catch { $note = "error: $($_.Exception.Message)" }
finally {
    $line = '{0} {1} {2}ms {3}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff'), $EventName, $started.ElapsedMilliseconds, $note
    try { Add-Content -LiteralPath $log -Value $line } catch { $null = $_ }   # never fail the agent over the log
}
exit 0
