#Requires -Version 7.4
<#
.SYNOPSIS
    Kills running installers and races several at once, then checks recovery.
.DESCRIPTION
    Run by hand on Windows after changing Install-Profile.ps1. It takes about
    15 minutes and depends on timing, so it isn't part of Invoke-Tests.ps1 or
    CI. Everything happens in a temporary folder with made-up scripts; the
    installed profile is never touched.

    1. Planned kills: a temporary copy of the installer pauses at each step
       and is killed there.
    2. Random kills: the installer itself, killed at random moments.
    3. Races: five installers released together on the same folder.

    After each kill, both scripts must have exactly their old or new contents.
    The next run must finish the work, and an uninstall must bring back the
    files from before the first install.

    Trials are logged as JSON lines. A failed trial's folder is kept.
.PARAMETER OutputPath
    Folder for trials.jsonl and summary.txt.
.PARAMETER Kills
    Random kills to confirm. A run that ended before its kill doesn't count.
.PARAMETER Races
    How many times to race five installers.
.PARAMETER Seed
    Repeats the same choices. Timing still varies.
.EXAMPLE
    pwsh -NoProfile -File .\tests\Stress-Installer.ps1 -OutputPath .\reports\stress
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputPath,
    [ValidateRange(0, 10000)][int]$Kills = 100,
    [ValidateRange(0, 1000)][int]$Races = 20,
    [int]$Seed = (Get-Random -Maximum 1000000),
    [switch]$SkipPlanned
)
$ErrorActionPreference = 'Stop'
$exe = (Get-Process -Id $PID).Path
$installer = Join-Path (Split-Path -Parent $PSScriptRoot) 'Install-Profile.ps1'
$leaves = 'profile.ps1', 'profile-completion.ps1'
$random = [Random]::new($Seed)
$root = Join-Path ([IO.Path]::GetTempPath()) "profile-stress-$([guid]::NewGuid().ToString('n'))"
$OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
[void][IO.Directory]::CreateDirectory($OutputPath)
[void][IO.Directory]::CreateDirectory($root)
$log = Join-Path $OutputPath 'trials.jsonl'
[IO.File]::WriteAllText($log, '')
$children = [Collections.Generic.List[Diagnostics.Process]]::new()
$tally = [ordered]@{}

# --- Fixtures -------------------------------------------------------------
# Distinct bytes per version and file. The padding makes copies take longer,
# so more random kills land inside the work.
function Set-Script($Dir, $Leaf, $Version) {
    [void][IO.Directory]::CreateDirectory($Dir)
    [IO.File]::WriteAllText("$Dir\$Leaf", "# $Version`0$Leaf`n" + ('#' + $Version) * 700000)
}
function Get-Hash($Path) { if ([IO.File]::Exists($Path)) { (Get-FileHash -LiteralPath $Path).Hash } else { 'absent' } }
function Get-Pair($Dir) { $pair = @{}; foreach ($leaf in $leaves) { $pair[$leaf] = Get-Hash "$Dir\$leaf" }; $pair }
function Test-Pair($Left, $Right) { -not ($leaves | Where-Object { $Left[$_] -ne $Right[$_] }) }

function Start-Child([string[]]$Arguments, [hashtable]$Environment = @{}) {
    $info = [Diagnostics.ProcessStartInfo]::new($exe)
    foreach ($argument in @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass') + $Arguments) { $info.ArgumentList.Add($argument) }
    foreach ($key in $Environment.Keys) { $info.Environment[$key] = $Environment[$key] }
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.CreateNoWindow = $true
    $child = [Diagnostics.Process]::Start($info)
    $children.Add($child)
    $child
}
function Get-Arguments($Mode, $Docs, $Package, $Script = $installer) {
    $common = '-File', $Script, '-DocumentsPath', $Docs
    if ($Mode -eq 'install') { $common + @('-Source', "$Package\profile.ps1", '-SkipCompletionCache') } else { $common + "-$Mode" }
}
function Wait-Child($Child) {
    $out = $Child.StandardOutput.ReadToEndAsync()
    $err = $Child.StandardError.ReadToEndAsync()
    if (-not $Child.WaitForExit(60000)) { $Child.Kill(); throw 'An installer did not finish within 60 seconds.' }
    $Child.WaitForExit()
    @{ Code = $Child.ExitCode; Text = ($out.Result + $err.Result) -replace '\x1b\[[0-9;]*m' }
}
function Invoke-Run($Mode, $Docs, $Package) { Wait-Child (Start-Child (Get-Arguments $Mode $Docs $Package)) }

# A history of two updates (A, then B), started from no files, one file, or both.
function New-Template($Prior, $Change) {
    $dir = "$root\template-$Prior-$Change"
    $live = "$dir\docs\PowerShell"
    [void][IO.Directory]::CreateDirectory($live)
    if ($Prior -ne 'none') { Set-Script $live 'profile.ps1' 'own' }
    if ($Prior -eq 'both') { Set-Script $live 'profile-completion.ps1' 'own' }
    $state = @{ Dir = $dir; Name = "$Prior-$Change"; Own = Get-Pair $live }
    foreach ($version in 'A', 'B', 'C') {
        Set-Script "$dir\$version" 'profile.ps1' $version
        # "one" leaves the completion script alone after the first install.
        Set-Script "$dir\$version" 'profile-completion.ps1' $(if ($Change -eq 'one') { 'A' } else { $version })
        $state[$version] = Get-Pair "$dir\$version"
    }
    foreach ($version in 'A', 'B') {
        $run = Invoke-Run install "$dir\docs" "$dir\$version"
        if ($run.Code -ne 0 -or -not (Test-Pair (Get-Pair $live) $state[$version])) { throw "Fixture failed: $($run.Text)" }
    }
    $state
}

# --- What is on disk ------------------------------------------------------
function Get-BackupState($Docs) {
    $result = [ordered]@{ Active = @(); Undone = @(); Cutoff = @(); Unfinished = @(); Debris = @(); Saved = @{} }
    foreach ($dir in Get-ChildItem -LiteralPath "$Docs\PowerShell\profile-backups" -Directory | Sort-Object Name) {
        $number = [int]($dir.Name -split '_')[0]
        $names = @(Get-ChildItem -LiteralPath $dir.FullName -Force -Name)
        if ('install.json' -in $names) { $result.Active += $number }
        elseif ('undone.json' -in $names) { $result.Undone += $number }
        else { $result.Unfinished += $number }
        if ('uninstalled' -in $names) { $result.Cutoff += $number }
        $result.Saved["$number"] = ($leaves | ForEach-Object { Get-Hash "$($dir.FullName)\$_" }) -join ','
        $result.Debris += @($names | Where-Object { $_ -in 'incoming', 'ready', 'staging.json' -or $_ -like '*.partial' } | ForEach-Object { "$number\$_" })
    }
    $result.Debris += @(Get-ChildItem -LiteralPath "$Docs\PowerShell" -File -Force -Filter '*.partial' | ForEach-Object Name)
    $result
}
function Get-Stage($Mode, $History, $Live, $Old, $New) {
    $committed = switch ($Mode) {
        install { 3 -in $History.Active }
        Undo { 2 -in $History.Undone }
        Uninstall { 2 -in $History.Cutoff }
    }
    if ($committed) { return 'committed' }
    if (Test-Pair $Live $New) { return 'both written' }
    if (-not (Test-Pair $Live $Old)) { return 'one written' }
    if ($History.Unfinished.Count -or $History.Debris.Count) { 'prepared' } else { 'untouched' }
}

# --- Timing ---------------------------------------------------------------
function Get-Stamp($Live) { foreach ($path in $Live, "$Live\profile-backups") { [IO.Directory]::GetLastWriteTimeUtc($path).Ticks } }
function Wait-Change($Child, $Live, $Stamps) {
    while (-not $Child.HasExited) {
        $now = Get-Stamp $Live
        if ($now[0] -ne $Stamps[0] -or $now[1] -ne $Stamps[1]) { return }
    }
}
# Milliseconds from launch to exit, and from the first change to exit. The
# shortest of three runs, so that most random kills come before the end.
function Measure-Mode($Mode, $Template) {
    $runs = foreach ($run in 1..3) {
        $dir = "$root\timing"
        Copy-Item -LiteralPath "$($Template.Dir)\docs" -Destination $dir -Recurse
        $stamps = Get-Stamp "$dir\PowerShell"
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $child = Start-Child (Get-Arguments $Mode $dir "$($Template.Dir)\C")
        Wait-Change $child "$dir\PowerShell" $stamps
        $first = $clock.ElapsedMilliseconds
        [void](Wait-Child $child)
        [pscustomobject]@{ Total = $clock.ElapsedMilliseconds; Work = $clock.ElapsedMilliseconds - $first }
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
    @{ Total = [int]($runs.Total | Measure-Object -Minimum).Minimum; Work = [int]($runs.Work | Measure-Object -Minimum).Minimum }
}

# --- One kill -------------------------------------------------------------
# Returns $true if the installer was confirmed killed while running.
function Invoke-KillTrial($Kind, $Template, $Mode, $Point, $Hit, $Script) {
    $dir = "$root\trial"
    Copy-Item -LiteralPath "$($Template.Dir)\docs" -Destination $dir -Recurse
    $live = "$dir\PowerShell"
    $old = $Template.B
    $new = switch ($Mode) { install { $Template.C } Undo { $Template.A } Uninstall { $Template.Own } }
    $package = "$($Template.Dir)\C"
    $before = Get-BackupState $dir
    $entry = [ordered]@{ Kind = $Kind; Fixture = $Template.Name; Mode = $Mode; Point = $Point; Hit = $Hit; Before = $before }
    $problems = [Collections.Generic.List[string]]::new()
    $killed = $false
    if ($Kind -eq 'planned') {
        $signal = "$root\signal"
        [IO.File]::Delete($signal)
        $child = Start-Child (Get-Arguments $Mode $dir $package $Script) @{ STRESS_POINT = $Point; STRESS_HIT = "$Hit"; STRESS_SIGNAL = $signal }
        $until = [datetime]::UtcNow.AddSeconds(30)
        while (-not [IO.File]::Exists($signal) -and -not $child.HasExited -and [datetime]::UtcNow -lt $until) { Start-Sleep -Milliseconds 10 }
        if (-not [IO.File]::Exists($signal)) { $problems.Add("never reached $Point") }
    }
    else {
        # A quarter from launch, the rest from the first change on disk.
        $fromLaunch = $random.Next(4) -eq 0
        $delay = $random.Next(0, $timing[$Mode][$(if ($fromLaunch) { 'Total' } else { 'Work' })])
        $entry.FromLaunch = $fromLaunch
        $entry.DelayMs = $delay
        $stamps = Get-Stamp $live
        $child = Start-Child (Get-Arguments $Mode $dir $package)
        if (-not $fromLaunch) { Wait-Change $child $live $stamps }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($clock.ElapsedMilliseconds -lt $delay -and -not $child.HasExited) { [Threading.Thread]::SpinWait(200) }
    }
    $entry.ChildId = $child.Id
    if (-not $child.HasExited) { $child.Kill() }
    $child.WaitForExit()
    # Kill gives -1. Any other code means that the installer ended by itself.
    $killed = $child.ExitCode -eq -1
    $entry.ExitCode = $child.ExitCode
    $entry.Killed = $killed

    $pair = Get-Pair $live
    $history = Get-BackupState $dir
    $entry.AfterKill = [ordered]@{ Live = $pair; History = $history }
    $stage = Get-Stage $Mode $history $pair $old $new
    $entry.Stage = $stage
    foreach ($leaf in $leaves) {
        if ($pair[$leaf] -notin $old[$leaf], $new[$leaf]) { $problems.Add("$leaf is neither the old nor the new file") }
    }
    # Another -Undo after a committed one would undo the update before it.
    if (-not ($Mode -eq 'Undo' -and $stage -eq 'committed')) {
        $retry = Invoke-Run $Mode $dir $package
        $entry.Retry = $retry
        if ($retry.Code -ne 0) { $problems.Add("retry exited $($retry.Code)") }
    }
    if (-not (Test-Pair (Get-Pair $live) $new)) { $problems.Add('wrong files after recovery') }
    $after = Get-BackupState $dir
    $entry.AfterRecovery = $after
    $expected = switch ($Mode) { install { '1,2,3||' } Undo { '1|2|' } Uninstall { '1,2||2' } }
    $actual = "$($after.Active -join ',')|$($after.Undone -join ',')|$($after.Cutoff -join ',')"
    if ($actual -ne $expected) { $problems.Add("history is $actual, expected $expected") }
    if ($after.Unfinished.Count -or $after.Debris.Count) { $problems.Add("left behind: $($after.Unfinished + $after.Debris -join ', ')") }
    foreach ($number in '1', '2') {
        if ($after.Saved[$number] -ne $before.Saved[$number]) { $problems.Add("backup $number changed") }
    }
    $final = Invoke-Run Uninstall $dir $package
    $entry.FinalCode = $final.Code
    if ($final.Code -ne 0 -or -not (Test-Pair (Get-Pair $live) $Template.Own)) { $problems.Add('uninstall did not restore the original files') }
    Complete-Trial $entry $problems $dir
    $key = "$Kind $Mode"
    if (-not $tally.Contains($key)) { $tally[$key] = [ordered]@{ confirmed = 0; missed = 0; failed = 0; stages = @{} } }
    if ($killed) { $tally[$key].confirmed++; $tally[$key].stages[$stage]++ } else { $tally[$key].missed++ }
    if ($problems.Count) { $tally[$key].failed++ }
    $killed
}
function Complete-Trial($Entry, $Problems, $Dir) {
    $Entry.Problems = @($Problems)
    [IO.File]::AppendAllText($log, (ConvertTo-Json -InputObject $Entry -Depth 6 -Compress) + "`n")
    if ($Problems.Count) {
        $kept = "$root\failed-$([guid]::NewGuid().ToString('n').Substring(0, 8))"
        Move-Item -LiteralPath $Dir -Destination $kept
        $script:keep = $true
        Write-Host "FAILED $($Entry.Kind) $($Entry.Mode) $($Entry.Point) $($Entry.Fixture): $($Problems -join '; ')  Kept: $kept"
    }
    else { Remove-Item -LiteralPath $Dir -Recurse -Force }
}

# --- The copy that pauses -------------------------------------------------
function New-PausingCopy {
    $text = [IO.File]::ReadAllText($installer).Replace("`r`n", "`n")
    $edits = @(
        , @("`$ErrorActionPreference = 'Stop'`n", @'
$ErrorActionPreference = 'Stop'
$script:stressHits = 0
function Suspend-Stress($Name) {
    if ($Name -ne $env:STRESS_POINT) { return }
    $script:stressHits++
    if ("$stressHits" -ne $env:STRESS_HIT) { return }
    [IO.File]::WriteAllText($env:STRESS_SIGNAL, $Name)
    [Threading.Thread]::Sleep(60000)
}

'@)
        , @("    `$null = New-Item -ItemType Directory -Path `$dir -Confirm:`$false`n", "<>    Suspend-Stress folder`n")
        , @("    Read-Record `$folder staging.json`n    [void]", "    Suspend-Stress staging`n<>")
        , @("    Publish-File `"`$dir\ready`"`n", "<>    Suspend-Stress ready`n")
        , @("            else { [IO.File]::Delete(`$path) }`n", "<>            Suspend-Stress write`n")
        , @("    Publish-File `"`$(`$Folder.Path)\install.json`" (ConvertTo-Json -InputObject `$rows)`n", "    Suspend-Stress before-receipt`n<>    Suspend-Stress after-receipt`n")
        , @("    Remove-OwnedFile `"`$dir\ready`"`n", "<>    Suspend-Stress cleanup`n")
        , @("    foreach (`$step in `$Plan.Actions) { Assert-Digest `$step.File.Path `$step.Prior }`n", "<>    Suspend-Stress verified`n")
        , @("        [IO.File]::Move(`"`$(`$folder.Path)\install.json`",`"`$(`$folder.Path)\undone.json`")`n", "<>        Suspend-Stress retired`n")
        , @("    [IO.File]::Move(`$temp, `$Path)`n", "    Suspend-Stress `"partial-`$(Split-Path -Leaf `$Path)`"`n<>")
        , @("        Publish-File `"`$(`$folder.Path)\uninstalled`"`n", "<>        Suspend-Stress cutoff`n")
    )
    foreach ($edit in $edits) {
        $count = [regex]::Matches($text, [regex]::Escape($edit[0])).Count
        if ($count -ne 1) { throw "Pause point found $count times, expected 1: $($edit[0])" }
        $text = $text.Replace($edit[0], $edit[1].Replace("`r`n", "`n").Replace('<>', $edit[0]))
    }
    $copy = "$root\Install-Pausing.ps1"
    [IO.File]::WriteAllText($copy, $text)
    $copy
}

# --- Five at once ---------------------------------------------------------
function Invoke-Race($Template, $Trial) {
    $dir = "$root\trial"
    Copy-Item -LiteralPath "$($Template.Dir)\docs" -Destination $dir -Recurse
    $before = Get-BackupState $dir
    $gate = "$root\gate"
    [IO.File]::Delete($gate)
    $body = "while (-not [IO.File]::Exists('$gate')) { [Threading.Thread]::Sleep(1) }; `$from = [datetime]::UtcNow.Ticks; " +
        "& '$installer' -DocumentsPath '$dir' -Source '$($Template.Dir)\C\profile.ps1' -SkipCompletionCache 6>&1 | Out-String -Width 400; " +
        "`$code = `$LASTEXITCODE; `"TIME `$from `$([datetime]::UtcNow.Ticks)`"; exit `$code"
    $racers = 1..5 | ForEach-Object { Start-Child '-Command', $body }
    Start-Sleep -Milliseconds 1500                     # let all five reach the gate
    [IO.File]::WriteAllText($gate, '')
    $runs = @($racers | ForEach-Object { Wait-Child $_ })
    $problems = [Collections.Generic.List[string]]::new()
    $kinds = foreach ($run in $runs) {
        if ($run.Code -eq 0 -and $run.Text -match 'profile\s+installed') { 'installed' }
        elseif ($run.Code -eq 0 -and $run.Text -match 'profile\s+up to date') { 'up to date' }
        elseif ($run.Code -eq 1 -and $run.Text -match 'Another profile installation') { 'refused' }
        else { $problems.Add("unexpected exit $($run.Code): $($run.Text)"); 'unexpected' }
    }
    $times = @(foreach ($run in $runs) { if ($run.Text -match 'TIME (\d+) (\d+)') { , @([long]$Matches[1], [long]$Matches[2]) } })
    $overlap = $times.Count -eq 5 -and ($times | ForEach-Object { $_[0] } | Measure-Object -Maximum).Maximum -lt ($times | ForEach-Object { $_[1] } | Measure-Object -Minimum).Minimum
    if (@($kinds | Where-Object { $_ -eq 'installed' }).Count -ne 1) { $problems.Add("installed by: $($kinds -join ', ')") }
    $after = Get-BackupState $dir
    if (($after.Active -join ',') -ne '1,2,3' -or $after.Unfinished.Count -or $after.Debris.Count) { $problems.Add("history: $($after | ConvertTo-Json -Compress)") }
    if (-not (Test-Pair (Get-Pair "$dir\PowerShell") $Template.C)) { $problems.Add('wrong files installed') }
    if ($after.Saved['3'] -ne (($leaves | ForEach-Object { $Template.B[$_] }) -join ',')) { $problems.Add('wrong backup') }
    $final = Invoke-Run Uninstall $dir ''
    if ($final.Code -ne 0 -or -not (Test-Pair (Get-Pair "$dir\PowerShell") $Template.Own)) { $problems.Add('uninstall did not restore the original files') }
    Complete-Trial ([ordered]@{ Kind = 'race'; Mode = 'install'; Point = "$Trial"; Fixture = $Template.Name; Outcomes = $kinds; AllOverlapped = $overlap; Times = $times; Before = $before; After = $after }) $problems $dir
    if (-not $tally.Contains('race')) { $tally.race = [ordered]@{ trials = 0; overlapped = 0; failed = 0; outcomes = @{} } }
    $tally.race.trials++
    if ($overlap) { $tally.race.overlapped++ }
    if ($problems.Count) { $tally.race.failed++ }
    foreach ($kind in $kinds) { $tally.race.outcomes[$kind]++ }
}

# --- Run ------------------------------------------------------------------
$keep = $false
$finished = $false
try {
    $identity = "seed $Seed; installer SHA256 $((Get-FileHash -LiteralPath $installer).Hash); PowerShell $($PSVersionTable.PSVersion)"
    Write-Host $identity
    $templates = foreach ($prior in 'both', 'none', 'profile') { foreach ($change in 'two', 'one') { New-Template $prior $change } }
    if (-not $SkipPlanned) {
        $copy = New-PausingCopy
        $points = @{
            install   = @('folder', 1), @('staging', 1), @('ready', 1), @('write', 1), @('write', 2), @('before-receipt', 1), @('after-receipt', 1), @('cleanup', 1)
            Undo      = @('write', 1), @('write', 2), @('verified', 1), @('retired', 1)
            Uninstall = @('write', 1), @('write', 2), @('verified', 1), @('partial-uninstalled', 1), @('cutoff', 1)
        }
        foreach ($template in $templates | Where-Object Name -like '*-two') {
            foreach ($mode in 'install', 'Undo', 'Uninstall') {
                foreach ($point in $points[$mode]) { [void](Invoke-KillTrial planned $template $mode $point[0] $point[1] $copy) }
            }
        }
        Write-Host 'Planned kills finished.'
    }
    $timing = @{}
    foreach ($mode in 'install', 'Undo', 'Uninstall') {
        $timing[$mode] = Measure-Mode $mode $templates[0]
        Write-Host "$mode takes $($timing[$mode].Total) ms, of which $($timing[$mode].Work) ms after its first change."
    }
    $confirmed = 0
    for ($try = 0; $confirmed -lt $Kills -and $try -lt $Kills * 4; $try++) {
        $mode = ('install', 'Undo', 'Uninstall')[$try % 3]
        if (Invoke-KillTrial random $templates[$random.Next($templates.Count)] $mode '' 0) {
            $confirmed++
            if ($confirmed % 25 -eq 0) { Write-Host "$confirmed random kills confirmed." }
        }
    }
    for ($trial = 1; $trial -le $Races; $trial++) { Invoke-Race $templates[$random.Next($templates.Count)] $trial }
    $finished = $true
}
finally {
    foreach ($child in $children) { if (-not $child.HasExited) { $child.Kill() } }
    if ($keep) { Write-Host "Kept for inspection: $root" } else { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
    $summary = @($identity) + @($tally.Keys | ForEach-Object { "$_`: $(ConvertTo-Json -InputObject $tally[$_] -Compress)" })
    $short = @()
    if (-not $finished) { $short += 'stopped early' }
    elseif ($confirmed -lt $Kills) { $short += "only $confirmed of $Kills random kills confirmed" }
    if ($Races -and $finished -and -not $tally.race.outcomes['refused']) { $short += 'no race was ever refused, so nothing proves that they overlapped' }
    $failed = ($tally.Values | ForEach-Object { $_.failed } | Measure-Object -Sum).Sum
    $missedPlanned = ($tally.Keys | Where-Object { $_ -like 'planned*' } | ForEach-Object { $tally[$_].missed } | Measure-Object -Sum).Sum
    if ($missedPlanned) { $short += "$missedPlanned planned kills missed" }
    $summary += "failed trials: $([int]$failed)$(if ($short) { '; ' + ($short -join '; ') })"
    [IO.File]::WriteAllLines((Join-Path $OutputPath 'summary.txt'), [string[]]$summary)
    $summary | Write-Host
}
exit $(if ($failed -or $short) { 1 } else { 0 })
