<#
.SYNOPSIS
  Universal Game Mode - a small, reversible "before gaming" script for Windows 10 and 11.
.DESCRIPTION
  Menu    : the text version of the app. Shows if Game Mode is on and offers the actions below.
  Load    : only loads the functions. The app window (GameMode.UI.ps1) uses this.
  Start   : closes background apps you list, switches to the High performance power plan and
            pauses a few background services. What it changed is saved first.
  Restore : puts back the power plan and the services that Start changed.
  Status  : shows whether Game Mode is on. Changes nothing.
  SetupRawAccel : optional. Finds Raw Accel, or offers to install it. Asks for mouse DPI and
            in-game sensitivity and makes a separate gaming profile from them.
  UpdateRawAccel : optional. Checks the official Raw Accel page for a newer version and installs it
            after you agree. Restore does the same check if Raw Accel is set up.
  PauseAgain : pauses services again that Windows started while Game Mode was on.
  While Game Mode is on, Windows Search and the Print Spooler (if you pause them) are also set to
  Disabled, so nothing can start them again. Restore sets them back. If the PC restarts first, a
  one-time Windows task named "UniversalGameMode restore services" does it and removes itself.
  It does not touch games, anti-cheat or Windows Defender. The only driver it can
  install or update is Raw Accel, only if you say yes, with Raw Accel's own installer.
.EXAMPLE
  .\GameMode.ps1 -Action Start -DryRun
#>
[CmdletBinding()]
param(
  [ValidateSet('Load','Menu','Start','Restore','Status','SetupRawAccel','UpdateRawAccel','InstallRawAccel','PauseAgain','PauseServices','ResumeServices')][string]$Action = 'Start',
  [string]$ConfigFile = '',   # default: config.json next to this script
  [string]$StateFile  = '',   # default: %LOCALAPPDATA%\UniversalGameMode\state.json
  [string]$Services   = '',   # internal: used by the elevated copy of this script
  [string]$RawAccelPath = '',   # only for UpdateRawAccel: the folder that holds rawaccel.exe
  [string]$SkipApps   = '',   # apps from config.json to leave open, separated by |
  # These four answer the SetupRawAccel questions, so the app window can use a form instead.
  [ValidateSet('','existing','profile','off')][string]$RawAccelChoice = '',
  [double]$Dpi = 0, [int]$GameNumber = 0, [double]$Sensitivity = 0, [double]$TurnCm = 0,
  [switch]$Now,               # with UpdateRawAccel -Yes: you already agreed to this version, so do not wait a week
  [switch]$DryRun,            # show what would happen, change nothing
  [switch]$Yes                # do not ask before closing apps (Start) or updating (UpdateRawAccel)
)

$Version = '0.11.0'

# Set here, not in param(): Windows PowerShell 5.1 leaves $PSScriptRoot empty there.
if (-not $ConfigFile) { $ConfigFile = Join-Path $PSScriptRoot 'config.json' }
if (-not $StateFile)  { $StateFile  = Join-Path $env:LOCALAPPDATA 'UniversalGameMode\state.json' }

$HighPerformance = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$Ultimate        = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$UpdateServices  = @('wuauserv','UsoSvc')
# Only these services can ever be paused, whatever config.json says.
$AllowedServices = [ordered]@{
  WSearch  = 'Windows Search indexing'
  DoSvc    = 'Delivery Optimization (update downloads)'
  Spooler  = 'Print Spooler'
  wuauserv = 'Windows Update'
  UsoSvc   = 'Update Orchestrator'
}

# Only these are also blocked from starting again. Windows protects or repairs the other ones.
$BlockableServices = @('WSearch', 'Spooler')
$SafetyTask = 'UniversalGameMode restore services'
$ScExe = Join-Path $env:SystemRoot 'System32\sc.exe'

# The startup type in the words sc.exe uses, or nothing if it is disabled or unknown.
function Get-StartMode([string]$Name) {
  $key = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" -ErrorAction SilentlyContinue
  switch ($key.Start) { 2 { if ($key.DelayedAutostart -eq 1) { 'delayed-auto' } else { 'auto' } } 3 { 'demand' } }
}

# Puts blocked services back at the next start or sign-in, even if this folder was deleted. It runs only
# Windows' own sc.exe with fixed commands, then deletes itself. Returns $true if the task is in place.
function Register-SafetyTask([string]$Name, [string]$Mode) {
  try {
    $commands = @((Get-ScheduledTask -TaskName $SafetyTask -ErrorAction SilentlyContinue).Actions | Where-Object { $_.Execute -eq $ScExe } | ForEach-Object Arguments)
    $commands = @($commands | Where-Object { $_ -and $_ -notmatch "^(config|start) $Name( |$)" }) + "config $Name start= $Mode" + "start $Name"
    $actions = @($commands | ForEach-Object { New-ScheduledTaskAction -Execute $ScExe -Argument $_ })
    $actions += New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\schtasks.exe') -Argument "/delete /tn `"$SafetyTask`" /f"
    $options = @{
      TaskName = $SafetyTask; Action = $actions; Force = $true; ErrorAction = 'Stop'
      Trigger = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -AtLogOn))   # sign-in covers Fast Startup
      Principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
      Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
      Description = 'Universal Game Mode: puts paused services back if the PC restarts before Game Mode is turned off.'
    }
    [void](Register-ScheduledTask @options)
    [bool](Get-ScheduledTask -TaskName $SafetyTask -ErrorAction Stop)
  } catch { Say "  $($_.Exception.Message)" Yellow; $false }
}

function Say([string]$Text, [string]$Color = 'Gray') { Write-Host $Text -ForegroundColor $Color }

# ---------- elevated part: only changes allowed services, then exits ----------
# Each item is a service name. "name=block" also keeps it from starting again. "name=auto" and so on
# is the startup type to put back.
if ($Action -eq 'PauseServices' -or $Action -eq 'ResumeServices') {
  foreach ($item in ($Services -split ',')) {
    $name, $mode = $item -split '=', 2
    if (-not $AllowedServices.Contains($name)) { continue }
    try {
      if ($Action -eq 'PauseServices') {
        $old = if ($mode -eq 'block' -and $BlockableServices -contains $name) { Get-StartMode $name }
        # The safety task comes first. Without it, the service is only stopped.
        $blocked = $old -and (Register-SafetyTask $name $old)
        if ($blocked) { & $ScExe config $name start= disabled | Out-Null }
        try { Stop-Service -Name $name -Force:($name -eq 'Spooler') -ErrorAction Stop }
        catch { if ($blocked) { & $ScExe config $name start= $old | Out-Null }; throw }
      } else {
        if ($BlockableServices -contains $name -and @('auto', 'delayed-auto', 'demand') -contains $mode -and -not (Get-StartMode $name)) { & $ScExe config $name start= $mode | Out-Null }
        Start-Service -Name $name -ErrorAction Stop
      }
    } catch { Say "  $name : $($_.Exception.Message)" Yellow }
  }
  # The task is not needed once none of its services is blocked.
  $task = Get-ScheduledTask -TaskName $SafetyTask -ErrorAction SilentlyContinue
  if ($task) {
    $left = @($task.Actions | ForEach-Object { if ("$($_.Arguments)" -match '^config (\w+) ') { $Matches[1] } } | Where-Object { -not (Get-StartMode $_) })
    if (-not $left.Count) { Unregister-ScheduledTask -TaskName $SafetyTask -Confirm:$false -ErrorAction SilentlyContinue }
  }
  exit 0
}

function Test-Blocked([string]$Name) { (Get-Service -Name $Name -ErrorAction SilentlyContinue).StartType -eq 'Disabled' }

# Stops the services and blocks the ones that can be blocked. $script:blocked remembers their startup types.
function Invoke-Pause([string[]]$Names, [bool]$Keep) {
  $items = @($Names | ForEach-Object { if ($Keep -and $BlockableServices -contains $_) { "$_=block" } else { $_ } })
  [void](Invoke-ServiceAction 'PauseServices' $items)
  $script:blocked = @($script:blocked | Where-Object { $_ -and (Test-Blocked ($_ -split '=')[0]) })
}
# The startup types to remember, written down before anything changes.
function Add-BlockedMode([string[]]$Names, [bool]$Keep) {
  if (-not $Keep) { return }
  foreach ($n in $Names) { $mode = if ($BlockableServices -contains $n) { Get-StartMode $n }; if ($mode) { $script:blocked = @($script:blocked | Where-Object { $_ -and $_ -notlike "$n=*" }) + "$n=$mode" } }
}
function Get-RunningService([string[]]$Names) {
  @($Names | Where-Object { $_ } | Where-Object { (Get-Service -Name $_ -ErrorAction SilentlyContinue).Status -eq 'Running' })
}

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-ServiceAction([string]$Mode, [string[]]$Names) {
  $exe = (Get-Process -Id $PID).Path
  $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Action $Mode -Services ""$($Names -join ',')"""
  $options = @{ FilePath = $exe; ArgumentList = $arguments; Wait = $true; WindowStyle = 'Hidden'; ErrorAction = 'Stop' }
  if (-not (Test-Admin)) { $options.Verb = 'RunAs'; Say '  Windows will ask for permission. Click Yes.' Yellow }
  try { Start-Process @options; return $true }
  catch { Say '  Permission was not given, so services were left alone.' Yellow; return $false }
}

function Get-PowerPlan {
  if ((powercfg /getactivescheme | Out-String) -match '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}') { $Matches[0].ToLower() }
}

# Highest processor speed the active plan allows when plugged in, in percent. 0 = unknown.
# powercfg prints the current AC and DC values last, in every display language.
function Get-ProcessorLimit {
  $values = [regex]::Matches((powercfg /query SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX 2>$null | Out-String), '0x[0-9a-fA-F]{8}')
  if ($values.Count -lt 2) { return 0 }
  [Convert]::ToInt32($values[$values.Count - 2].Value, 16)
}

# ---------- Raw Accel (optional) ----------
$RawAccelSetupFile   = Join-Path (Split-Path -Parent $StateFile) 'rawaccel-setup.json'
$RawAccelProfileFile = Join-Path (Split-Path -Parent $StateFile) 'rawaccel-profile.json'
$script:rawAccelFolder = ''   # set while the gaming profile is active, so Restore can undo it

function Test-RawAccelDriver { [bool](Get-Service -Name rawaccel -ErrorAction SilentlyContinue) }

function Read-RawAccelSetup {
  if (-not (Test-Path -LiteralPath $RawAccelSetupFile)) { return $null }
  try { Get-Content -LiteralPath $RawAccelSetupFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { $null }
}

function Save-RawAccelSetup([hashtable]$Data) {
  $folder = Split-Path -Parent $RawAccelSetupFile
  if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null }
  [pscustomobject]$Data | ConvertTo-Json | Set-Content -LiteralPath $RawAccelSetupFile -Encoding UTF8 -ErrorAction Stop
}

# Raw Accel's own writer.exe loads a settings file into the driver.
function Invoke-RawAccel([string]$Folder, [string]$File) {
  try {
    $writer = Start-Process -FilePath (Join-Path $Folder 'writer.exe') -ArgumentList "`"$File`"" -WorkingDirectory $Folder -PassThru -ErrorAction Stop
    $null = $writer.Handle
    if (-not $writer.WaitForExit(20000)) { $writer.Kill(); return $false }
    return ($writer.ExitCode -eq 0)
  } catch { Say "  $($_.Exception.Message)" Yellow; return $false }
}

function Read-Number([string]$Prompt, [double]$Min, [double]$Max, [double]$Default = 0) {
  for ($try = 0; $try -lt 5; $try++) {
    $text = "$(Read-Host $Prompt)".Trim().Replace(',', '.'); $n = 0.0
    if (-not $text -and $Default) { return $Default }
    if ([double]::TryParse($text, 'Float', [Globalization.CultureInfo]::InvariantCulture, [ref]$n) -and $n -ge $Min -and $n -le $Max) { return $n }
    Say "  Please type a number from $Min to $Max." Yellow
  }
  throw 'No valid answer was given.'
}

# Yaw = degrees turned per mouse count at sensitivity 1. TypicalCm = mouse movement for a full turn that
# professional players of that game typically use (40 where no good data was found).
$Games = @(
  [pscustomobject]@{ Name = 'Valorant';          Yaw = 0.07;       TypicalCm = 50; Example = '0.4' }
  [pscustomobject]@{ Name = 'CS2';               Yaw = 0.022;      TypicalCm = 50; Example = '1.0' }
  [pscustomobject]@{ Name = 'Apex Legends';      Yaw = 0.022;      TypicalCm = 37; Example = '1.4' }
  [pscustomobject]@{ Name = 'Overwatch 2';       Yaw = 0.0066;     TypicalCm = 35; Example = '5' }
  [pscustomobject]@{ Name = 'Marvel Rivals';     Yaw = 0.0175;     TypicalCm = 35; Example = '1.6' }
  [pscustomobject]@{ Name = 'Fortnite';          Yaw = 0.005555;   TypicalCm = 40; Example = '6.5 for 6.5%' }
  [pscustomobject]@{ Name = 'Rainbow Six Siege'; Yaw = 0.00572958; TypicalCm = 40; Example = '10' }
  [pscustomobject]@{ Name = 'Call of Duty';      Yaw = 0.0066;     TypicalCm = 40; Example = '5' }
)

# Mouse movement in cm for a full 360 turn
function Get-TurnCm([double]$Dpi, [double]$Sens, [double]$Yaw) { 360 / ($Yaw * $Sens * $Dpi) * 2.54 }

function Limit([double]$Value, [double]$Min, [double]$Max) { [math]::Min($Max, [math]::Max($Min, $Value)) }

# Works out the whole curve from how far the mouse moves for a full turn. Smooth, so a small change in
# DPI or sensitivity gives a small change in feel. Ideas behind it:
#  - Slow aim moves a third of the way (on a log scale) towards what professionals use, so habits still
#    work. People who are already that slow keep their exact sensitivity.
#  - Fast flicks stay close to normal speed for fast players, and get a growing boost for slow players,
#    who otherwise run out of mousepad. A study by NVIDIA found 20 to 80 cm generally works best.
#  - Slow players move their hand faster for the same turn, so the boost starts at a higher hand speed.
function Get-RawAccelTuning([double]$Cm, [double]$TypicalCm = 40) {
  $slow = Limit ([math]::Pow($Cm / $TypicalCm, 1 / 3)) 0.5 1
  $fast = Limit (1.05 * [math]::Pow($Cm / 18, 0.3)) 1.05 1.6
  $hand = Limit ([math]::Sqrt($Cm / 18)) 0.7 2
  $slow = [math]::Round($slow, 2)
  [pscustomobject]@{
    Multiplier = $slow
    Limit      = [math]::Round($fast / $slow, 2)
    Offset     = 1.25 * $hand   # inches per second where the boost starts
    Decay      = 0.08 / $hand   # how quickly it grows, per inch per second
  }
}
function New-RawAccelProfile($Settings, [double]$Dpi, $Tuning) {
  # Raw Accel measures speed in counts/ms, which grows with DPI. Scaling keeps the same feel in the hand.
  $scale = $Dpi / 1000
  $rap = @($Settings.profiles)[0]
  $rap.'Output DPI' = [math]::Round(1000 * $Tuning.Multiplier, 1)
  foreach ($part in 'Whole or horizontal accel parameters', 'Vertical accel parameters') {
    $a = $rap.$part
    $a.mode = 'natural'; $a.'Gain / Velocity' = $true
    $a.inputOffset = [math]::Round($Tuning.Offset * $scale, 3); $a.decayRate = [math]::Round($Tuning.Decay / $scale, 5); $a.limit = $Tuning.Limit
  }
  $Settings.defaultDeviceConfig.disable = $false   # otherwise the profile would do nothing
  $Settings.defaultDeviceConfig.'DPI (normalizes input speed unit: counts/ms -> in/s)' = 0
  $Settings
}

# True if the person changed anything that affects how the mouse feels.
function Test-RawAccelCustom($Settings) {
  $rap = @($Settings.profiles)[0]; $device = $Settings.defaultDeviceConfig
  if ($rap.'Whole or horizontal accel parameters'.mode -ne 'noaccel' -or $rap.'Vertical accel parameters'.mode -ne 'noaccel') { return $true }
  $normal = @{
    'Output DPI' = 1000; 'Y/X output DPI ratio (vertical sens multiplier)' = 1; 'L/R output DPI ratio (left sens multiplier)' = 1
    'U/D output DPI ratio (up sens multiplier)' = 1; 'Degrees of rotation' = 0; 'Degrees of angle snapping' = 0; 'Input Speed Cap' = 0
  }
  foreach ($name in $normal.Keys) { if ($rap.PSObject.Properties[$name] -and $rap.$name -ne $normal[$name]) { return $true } }
  $device.disable -eq $true -or $device.'DPI (normalizes input speed unit: counts/ms -> in/s)' -gt 0
}

function Invoke-RawAccelSetup {
  $folder = Find-RawAccelFolder
  if (-not $folder -or -not (Test-RawAccelDriver)) {
    if ($RawAccelChoice) { throw 'Raw Accel is not installed' }
    if ($folder) { Say "The Raw Accel program is in $folder, but its driver is not installed." Yellow }
    $folder = Install-RawAccel
    if (-not $folder) { return }
  }
  $folder = [IO.Path]::GetFullPath($folder)
  $settingsFile = Join-Path $folder 'settings.json'
  if (-not (Test-Path -LiteralPath $settingsFile) -and -not (New-RawAccelSettings $folder)) { throw 'settings.json was not found. Open rawaccel.exe once and click Apply, then try again.' }
  Say "Raw Accel folder: $folder"
  $settings = Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json

  $rap = @($settings.profiles)[0]
  $known = $rap -and $rap.PSObject.Properties['Output DPI'] -and $rap.PSObject.Properties['Whole or horizontal accel parameters'] -and
    $rap.PSObject.Properties['Vertical accel parameters'] -and $settings.defaultDeviceConfig
  if (-not $known) { throw 'This Raw Accel version is not supported. Please use version 1.7 or newer.' }
  $special = @($settings.profiles).Count -gt 1 -or @($settings.devices | Where-Object { $_ }).Count -gt 0
  $custom  = Test-RawAccelCustom $settings

  $choice = 2
  if ($special) { Say 'You use several Raw Accel profiles or devices, so your own settings will be used unchanged.' Yellow; $choice = 1 }
  elseif ($RawAccelChoice) { $choice = if ($RawAccelChoice -eq 'existing') { 1 } else { 2 } }
  elseif ($custom) {
    Say ''; Say 'You already have your own Raw Accel settings.'
    Say '  1 = keep using them (recommended if your aim feels good)'
    Say '  2 = let Game Mode work out new ones from your DPI and sensitivity'
    $choice = Read-Number 'Choose 1 or 2' 1 2
  }
  if ($choice -lt 2) {
    Save-RawAccelSetup @{ enabled = $true; mode = 'existing'; folder = $folder }
    Say 'Saved. Game Mode will apply your own Raw Accel settings.' Green
    return
  }

  Say ''
  for ($ask = 0; ; $ask++) {
    if ($RawAccelChoice) {
      if ($Dpi -lt 100 -or $Dpi -gt 32000) { throw 'The mouse DPI must be from 100 to 32000' }
      $dpi = $Dpi
      if ($GameNumber -ge 1 -and $GameNumber -le $Games.Count) {
        if ($Sensitivity -lt 0.001 -or $Sensitivity -gt 100) { throw 'The sensitivity must be from 0.001 to 100' }
        $game = $Games[$GameNumber - 1].Name; $typical = $Games[$GameNumber - 1].TypicalCm; $sens = $Sensitivity
        $cm = Get-TurnCm $dpi $sens $Games[$GameNumber - 1].Yaw
      } else {
        if ($TurnCm -lt 3 -or $TurnCm -gt 300) { throw 'The turn distance must be from 3 to 300 cm' }
        $game = 'another game'; $typical = 40; $sens = 0; $cm = $TurnCm
      }
      break
    }
    if ($ask -ge 3) { throw'The numbers still looked unusual. Check your DPI and sensitivity, then run setup again.' }
    $dpi = Read-Number 'Your mouse DPI (for example 800)' 100 32000
    for ($i = 0; $i -lt $Games.Count; $i++) { Say ('  {0} = {1}' -f ($i + 1), $Games[$i].Name) }
    $other = $Games.Count + 1; Say "  $other = another game"
    $number = [int][math]::Floor((Read-Number 'Which game is your sensitivity from?' 1 $other))
    if ($number -eq $other) { $game = 'another game'; $typical = 40; $sens = 0; $cm = Read-Number 'How many cm do you move the mouse for a full 360 turn? (press Enter if unsure)' 3 300 35 }
    else {
      $game = $Games[$number - 1].Name; $typical = $Games[$number - 1].TypicalCm
      $sens = Read-Number "Your $game sensitivity (for example $($Games[$number - 1].Example))" 0.001 100
      $cm = Get-TurnCm $dpi $sens $Games[$number - 1].Yaw
    }
    if ($cm -ge 5 -and $cm -le 150) { break }
    Say ('  That means {0:N1} cm of mouse movement for a full turn, which is very unusual. Was there a typing mistake?' -f $cm) Yellow
    if ((Read-Host '  Are your DPI and sensitivity correct? (Y = yes, N = type them again)') -match '^\s*y') { break }
  }
  $tuning = Get-RawAccelTuning $cm $typical
  Say ''
  Say ('Your 360 turn: about {0:N1} cm. Typical for professionals: about {1} cm.' -f $cm, $typical) Cyan
  Say 'Your settings, worked out from that:' Cyan
  Say ('  Slow, careful aim : {0:N0}% of your normal speed' -f (100 * $tuning.Multiplier))
  Say ('  Fast flicks       : up to {0:N0}% of your normal speed' -f (100 * $tuning.Multiplier * $tuning.Limit))

  $new = New-RawAccelProfile $settings $dpi $tuning
  Save-RawAccelSetup @{ enabled = $true; mode = 'profile'; folder = $folder; game = $game; dpi = $dpi; sensitivity = $sens; cmPer360 = [math]::Round($cm, 1); multiplier = $tuning.Multiplier; limit = $tuning.Limit }
  $new | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $RawAccelProfileFile -Encoding UTF8 -ErrorAction Stop
  Say 'Saved. Start will apply it, and Restore will bring your normal settings back.' Green
  if (-not (Test-RawAccelRunning)) { Say 'RESTART THE PC first. Raw Accel works only after a restart.' Yellow }
  Say 'Keep your DPI and in-game sensitivity the same. Give it a few days, because a new feel takes practice.'
}

# ---------- Raw Accel updates (optional) ----------
$RawAccelUpdateFile = Join-Path (Split-Path -Parent $StateFile) 'rawaccel-update.json'
$RawAccelDriverFile = Join-Path $env:SystemRoot 'System32\drivers\rawaccel.sys'
$RawAccelHome = Join-Path $env:LOCALAPPDATA 'Programs\RawAccel'   # used only if Game Mode installs Raw Accel

# GitHub's normal page sends you on to the newest version. Unlike the API it has no small hourly
# limit, which people who share an internet address would often reach.
function Get-RawAccelLatestTag {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $request = [Net.WebRequest]::Create('https://github.com/RawAccelOfficial/rawaccel/releases/latest')
  $request.AllowAutoRedirect = $false; $request.Timeout = 8000; $request.UserAgent = 'UniversalGameMode'
  $response = $request.GetResponse()
  try { if ("$($response.Headers['Location'])" -match '/releases/tag/([^/]+)$') { $Matches[1] } } finally { $response.Close() }
}

function Get-RawAccelRelease {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  Invoke-RestMethod -Uri 'https://api.github.com/repos/RawAccelOfficial/rawaccel/releases/latest' -UserAgent 'UniversalGameMode' -TimeoutSec 8 -ErrorAction Stop
}

function ConvertTo-Version([string]$Text) { if ($Text -match '(\d+)\.(\d+)(?:\.(\d+))?') { [version]('{0}.{1}.{2}' -f $Matches[1], $Matches[2], [int]$Matches[3]) } }

function Read-RawAccelUpdate { try { Get-Content -LiteralPath $RawAccelUpdateFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { $null } }

function Save-RawAccelUpdate([string]$Folder, [string]$Installed, [string]$Skipped) {
  $parent = Split-Path -Parent $RawAccelUpdateFile
  if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null }
  [pscustomobject]@{ folder = $Folder; installed = $Installed; skipped = $Skipped } | ConvertTo-Json | Set-Content -LiteralPath $RawAccelUpdateFile -Encoding UTF8 -ErrorAction Stop
}

function Test-RawAccelVersion([string]$Folder, [version]$Latest, $Saved) {
  if ($Saved -and $Saved.folder -eq $Folder -and $Saved.installed -and (ConvertTo-Version $Saved.installed) -ge $Latest) { return $true }
  $version = ConvertTo-Version (Get-Item -LiteralPath (Join-Path $Folder 'rawaccel.exe')).VersionInfo.FileVersion
  [bool]($version -and $version -ge $Latest)
}

# Raw Accel 1.7.1 calls itself 1.7.0 inside, so the file date is compared with the release date too.
function Test-RawAccelDate([string]$Folder, $Release) {
  (Get-Item -LiteralPath (Join-Path $Folder 'rawaccel.exe')).LastWriteTimeUtc -gt ([datetime]$Release.published_at).ToUniversalTime().AddDays(-2)
}
function Test-SameFile([string]$A, [string]$B) {
  (Test-Path -LiteralPath $A) -and (Test-Path -LiteralPath $B) -and (Get-FileHash -LiteralPath $A).Hash -eq (Get-FileHash -LiteralPath $B).Hash
}

# The official installer always says it finished, so the driver file itself is checked afterwards.
function Install-RawAccelDriver([string]$Folder) {
  $options = @{ FilePath = (Join-Path $Folder 'installer.exe'); WorkingDirectory = $Folder; Wait = $true; ErrorAction = 'Stop' }
  if (-not (Test-Admin)) { $options.Verb = 'RunAs' }
  Say '  The official Raw Accel installer will open. Click Yes, wait for it to finish, then press a key in its window.' Yellow
  try { Start-Process @options } catch { Say '  Permission was not given.' Yellow; return $false }
  Test-SameFile (Join-Path $Folder 'driver\rawaccel.sys') $RawAccelDriverFile
}

function Test-RawAccelRunning { (Get-Service -Name rawaccel -ErrorAction SilentlyContinue).Status -eq 'Running' }

# Looks in the quick places first. Returns the folder that holds rawaccel.exe and writer.exe, or nothing.
function Find-RawAccelFolder {
  $good = { param($f) $f -and (Test-Path -LiteralPath (Join-Path $f 'rawaccel.exe')) -and (Test-Path -LiteralPath (Join-Path $f 'writer.exe')) }
  $quick = @("$((Read-RawAccelSetup).folder)", "$((Read-RawAccelUpdate).folder)")
  $quick += @(Get-Process -Name rawaccel -ErrorAction SilentlyContinue | Where-Object Path | ForEach-Object { Split-Path -Parent $_.Path })
  $quick += $RawAccelHome
  foreach ($f in $quick) { if (& $good $f) { return $f } }
  # many people start Raw Accel's writer.exe with a scheduled task
  $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | ForEach-Object { $_.Actions.Execute } | Where-Object { $_ -match '(rawaccel|writer)\.exe' })
  foreach ($t in $tasks) { $f = Split-Path -Parent ([Environment]::ExpandEnvironmentVariables($t).Trim('"')); if (& $good $f) { return $f } }
  Say 'Looking for Raw Accel on this PC...'
  $places = @([Environment]::GetFolderPath('Desktop'), (Join-Path $env:USERPROFILE 'Downloads'), [Environment]::GetFolderPath('MyDocuments'))
  $places += @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.Name })
  foreach ($place in $places) {
    if (-not $place -or -not (Test-Path -LiteralPath $place)) { continue }
    $exe = Get-ChildItem -LiteralPath $place -Directory -Recurse -Depth 2 -Filter '*raw*accel*' -ErrorAction SilentlyContinue |
      ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Recurse -Depth 2 -Filter rawaccel.exe -File -ErrorAction SilentlyContinue } |
      Where-Object { & $good $_.DirectoryName } |
      Sort-Object @{ Expression = { Test-Path -LiteralPath (Join-Path $_.DirectoryName 'settings.json') }; Descending = $true }, @{ Expression = 'LastWriteTimeUtc'; Descending = $true } | Select-Object -First 1
    if ($exe) { return $exe.DirectoryName }
  }
}

# Downloads the official ZIP into $Work, checks it, and returns the folder with the new files.
function Get-RawAccelFiles($Release, [string]$Work) {
  $asset = @($Release.assets | Where-Object { $_.name -match '^RawAccel_v[\d.]+\.zip$' })[0]
  if (-not $asset -or $asset.browser_download_url -notlike 'https://github.com/RawAccelOfficial/rawaccel/releases/download/*') { throw 'the official download was not found' }
  if ("$($asset.digest)" -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'the download has no checksum to compare with' }
  $expected = $Matches[1]
  New-Item -ItemType Directory -Path $Work -Force -ErrorAction Stop | Out-Null
  $zip = Join-Path $Work 'rawaccel.zip'
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UserAgent 'UniversalGameMode' -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
  if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) { throw 'the download is damaged or was changed' }
  Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $Work 'files') -ErrorAction Stop
  $exe = @(Get-ChildItem -LiteralPath (Join-Path $Work 'files') -Recurse -Filter rawaccel.exe)[0]
  if (-not $exe) { throw 'the download does not contain rawaccel.exe' }
  foreach ($f in 'writer.exe', 'installer.exe', 'driver\rawaccel.sys') { if (-not (Test-Path -LiteralPath (Join-Path $exe.DirectoryName $f))) { throw "the download does not contain $f" } }
  $signature = Get-AuthenticodeSignature -LiteralPath (Join-Path $exe.DirectoryName 'driver\rawaccel.sys')
  if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'the driver is not signed by Microsoft' }
  $exe.DirectoryName
}

# Raw Accel's own default settings: no acceleration, normal speed. Made by its own library, in a
# separate process so its files are not kept open. Fails if a Microsoft runtime is missing.
function New-RawAccelSettings([string]$Folder) {
  $safe = $Folder.Replace("'", "''")
  $code = "[void][Reflection.Assembly]::LoadFrom('$safe\Newtonsoft.Json.dll'); [void][Reflection.Assembly]::LoadFrom('$safe\wrapper.dll'); " +
    "[IO.File]::WriteAllText('$safe\settings.json', [DriverConfig]::GetDefault().ToJSON())"
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
  $errors = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded 2>&1
  if ($errors) { Write-Verbose "$errors" }
  Test-Path -LiteralPath (Join-Path $Folder 'settings.json')
}

# For people without Raw Accel. Asks first. Returns the folder, or nothing if it was not installed.
function Install-RawAccel([switch]$NoQuestion) {
  if (-not $NoQuestion) {
  Say ''; Say 'Raw Accel is not installed on this PC.' Cyan
  Say '  It is a free mouse acceleration driver by other developers. It makes slow aim slower and fast flicks faster.'
  Say '  Game Mode works fine without it. If you are happy with your aim, you can say no.'
  Say '  It needs a restart, and some games or tournaments may not allow mouse acceleration.'
  }
  if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { Say '  This PC is not supported by Raw Accel.' Yellow; return }
  if (-not $NoQuestion -and (Read-Host '  Download and install the official Raw Accel now? (Y/N)') -notmatch '^\s*y') { Say '  Not installed.'; return }
  $work = Join-Path (Split-Path -Parent $StateFile) ('rawaccel-download-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $created = $false; $aside = ''
  try {
    Say '  Downloading the official version from GitHub...'
    try { $release = Get-RawAccelRelease } catch { throw 'GitHub could not be reached or is busy. Try again in an hour' }
    $new = Get-RawAccelFiles $release $work
    Say '  Downloaded and checked.' Green
    if (Test-Path -LiteralPath $RawAccelHome) {
      # Raw Accel's uninstaller leaves its folder behind. Keep that folder under another name.
      if (-not (Test-Path -LiteralPath (Join-Path $RawAccelHome 'rawaccel.exe'))) { throw "this folder already exists: $RawAccelHome" }
      $old = "$RawAccelHome-old-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
      try { Move-Item -LiteralPath $RawAccelHome -Destination $old -ErrorAction Stop } catch { throw "an older copy is in use. Close Raw Accel and try again. Folder: $RawAccelHome" }
      $aside = $old
    }
    New-Item -ItemType Directory -Path $RawAccelHome -Force -ErrorAction Stop | Out-Null; $created = $true
    Get-ChildItem -LiteralPath $new -Force | Copy-Item -Destination $RawAccelHome -Recurse -Force -ErrorAction Stop
    if (-not (Test-Path -LiteralPath (Join-Path $RawAccelHome 'settings.json')) -and -not (New-RawAccelSettings $RawAccelHome)) {
      throw 'a Microsoft runtime is missing. Install https://aka.ms/vs/17/release/vc_redist.x64.exe and run setup again'
    }
    # The driver goes last, so a problem above leaves Windows as it was.
    if (-not (Test-RawAccelDriver) -or -not (Test-SameFile (Join-Path $RawAccelHome 'driver\rawaccel.sys') $RawAccelDriverFile)) {
      if (-not (Install-RawAccelDriver $RawAccelHome)) { throw 'the driver was not installed' }
    }
    Save-RawAccelUpdate $RawAccelHome $release.tag_name ''
    Say "  Raw Accel is installed in: $RawAccelHome" Green
    if ($aside) { Say "  Your older copy was kept in: $aside" }
    Say '  To remove it later, run uninstaller.exe in that folder and restart.'
    $RawAccelHome
  } catch {
    Say "  Raw Accel was not installed: $($_.Exception.Message)." Red
    if ($created) { Remove-Item -LiteralPath $RawAccelHome -Recurse -Force -ErrorAction SilentlyContinue }
    if ($aside) { try { Move-Item -LiteralPath $aside -Destination $RawAccelHome -ErrorAction Stop } catch { Say "  Your older copy is in: $aside" Yellow } }
  } finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# Returns nothing. Any problem before the last step leaves the old version as it was.
function Invoke-RawAccelUpdate([string]$Folder, [switch]$Manual, [switch]$NoQuestion) {
  if (-not (Test-RawAccelDriver)) { if ($Manual) { Say 'Raw Accel is not installed on this PC.' Yellow }; return }
  if (-not $Folder -or -not (Test-Path -LiteralPath (Join-Path $Folder 'rawaccel.exe'))) { if ($Manual) { Say 'the Raw Accel program was not found. Choose "Mouse settings" in the menu first.' Yellow }; return }
  $Folder = [IO.Path]::GetFullPath($Folder).TrimEnd('\')
  $saved = Read-RawAccelUpdate
  try { $tag = Get-RawAccelLatestTag } catch { Say 'Raw Accel: could not check for updates. Your version still works.' Yellow; return }
  $latest = ConvertTo-Version $tag
  if (-not $latest) { Say 'Raw Accel: the newest version number could not be read, so nothing was done.' Yellow; return }
  if (Test-RawAccelVersion $Folder $latest $saved) { Say 'Raw Accel: you have the newest version.' Green; return }
  if (-not $Manual -and $saved -and $saved.skipped -eq $tag) { return }
  try { $release = Get-RawAccelRelease } catch { Say "Raw Accel: $latest is the newest version, but GitHub is busy. Try again in an hour." Yellow; return }
  if ($release.tag_name -ne $tag) { Say 'Raw Accel: GitHub gave two different answers, so nothing was done. Try again later.' Yellow; return }
  if (Test-RawAccelDate $Folder $release) { Save-RawAccelUpdate $Folder $tag ''; Say 'Raw Accel: you have the newest version.' Green; return }
  Say ''; Say "Raw Accel $latest is available." Cyan
  Say "  What is new: https://github.com/RawAccelOfficial/rawaccel/releases"
  if ($DryRun) { Say '  Would offer to update it.' Yellow; return }
  # Without a question, wait a week so a faulty release is noticed first.
  if ($NoQuestion -and -not $Now -and ([datetime]$release.published_at).ToUniversalTime() -gt [datetime]::UtcNow.AddDays(-7)) { Say '  It is less than 7 days old, so it will be installed later.' Yellow; return }
  if (-not $NoQuestion -and (Read-Host '  Update it now? Do not do this just before a match. (Y/N)') -notmatch '^\s*y') {
    Save-RawAccelUpdate $Folder "$($saved.installed)" $release.tag_name
    Say '  Skipped. Choose "Check for Raw Accel updates" in the menu if you change your mind.'; return
  }
  if (Get-Process -Name rawaccel -ErrorAction SilentlyContinue) { Say '  Close the Raw Accel window first, then choose "Check for Raw Accel updates" in the menu.' Yellow; return }

  $work = Join-Path (Split-Path -Parent $StateFile) ('rawaccel-download-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $backup = Join-Path (Split-Path -Parent $StateFile) ('rawaccel-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  $driverChanged = $false; $replacing = $false
  try {
    # 1. download and check
    $new = Get-RawAccelFiles $release $work; $driver = Join-Path $new 'driver\rawaccel.sys'
    Say '  Downloaded and checked.' Green

    # 2. the driver, only if it is different
    if (-not (Test-SameFile $driver $RawAccelDriverFile)) {
      if (-not (Install-RawAccelDriver $new)) { throw 'the driver was not installed' }
      $driverChanged = $true; Say '  Driver installed.' Green
    }

    # 3. the program files. The folder, your settings and your own files stay.
    New-Item -ItemType Directory -Path $backup -Force -ErrorAction Stop | Out-Null
    Copy-Item -Path (Join-Path ([Management.Automation.WildcardPattern]::Escape($Folder)) '*') -Destination $backup -Recurse -Force -ErrorAction Stop
    $replacing = $true
    Get-ChildItem -LiteralPath $new -Force | Where-Object Name -ne 'settings.json' | Copy-Item -Destination $Folder -Recurse -Force -ErrorAction Stop
    $settings = Join-Path $Folder 'settings.json'
    if (-not $driverChanged -and (Test-Path -LiteralPath $settings) -and -not (Invoke-RawAccel $Folder $settings)) { throw 'the new version did not accept your settings' }
    Save-RawAccelUpdate $Folder $release.tag_name ''
    Say "  Raw Accel was updated to $latest. Your settings were kept." Green
    if ($driverChanged) { Say '  RESTART THE PC before you play. Raw Accel may not work until then.' Yellow }
    Say '  If you use a gaming profile, choose "Mouse settings" in the menu to make it again.'
    Say "  Your old version is saved in: $backup"
  } catch {
    Say "  Update stopped: $($_.Exception.Message)." Red
    if ($replacing) {
      # One stuck file must not stop the others, and files that are still the old ones are skipped.
      $failed = 0
      foreach ($old in Get-ChildItem -LiteralPath $backup -Recurse -File -Force) {
        $target = $Folder + $old.FullName.Substring($backup.Length)
        if (-not (Test-SameFile $old.FullName $target)) { try { Copy-Item -LiteralPath $old.FullName -Destination $target -Force -ErrorAction Stop } catch { $failed++ } }
      }
      if ($failed) { Say "  $failed file(s) could not be put back. Copy them by hand from: $backup" Red } else { Say '  Your old version was put back.' Yellow }
      if (-not $driverChanged -and (Test-Path -LiteralPath (Join-Path $Folder 'settings.json'))) { [void](Invoke-RawAccel $Folder (Join-Path $Folder 'settings.json')) }
    } elseif (-not $driverChanged) { Say '  Nothing was changed.' }
    if ($driverChanged) { Say '  The new driver is installed but the program is not. Choose "Check for Raw Accel updates" again before you restart.' Red }
  } finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

function Get-BootTime { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime() }

function Test-Restarted($Saved) {
  $boot = Get-BootTime
  # a few minutes of room, because Windows can correct its clock while it runs
  if ($Saved.bootTime) { return [math]::Abs((([datetime]$Saved.bootTime).ToUniversalTime() - $boot).TotalMinutes) -gt 5 }
  if ($Saved.startedAt) { return ([datetime]$Saved.startedAt).ToUniversalTime().AddMinutes(1) -lt $boot }
  $false
}

# What is still changed right now, or nothing if Game Mode is off. A restart brings paused services and
# Raw Accel back by itself, but the power plan stays until it is restored. Changes nothing.
function Get-CurrentState {
  $saved = Read-State
  if (-not $saved -or -not (Test-Restarted $saved)) { return $saved }
  $plan = if ($saved.previousPowerPlan -and (Get-PowerPlan) -eq $HighPerformance) { $saved.previousPowerPlan } else { '' }
  $stopped = @($saved.pausedServices | Where-Object { $_ -and $AllowedServices.Contains($_) } | Where-Object {
    $service = Get-Service -Name $_ -ErrorAction SilentlyContinue
    $name = $_
    $service -and (($service.Status -ne 'Running' -and $service.StartType -eq 'Automatic') -or ($service.StartType -eq 'Disabled' -and @($saved.blockedServices) -like "$name=*")) })
  if (-not $plan -and -not $stopped.Count) { return $null }
  [pscustomobject]@{ startedAt = $saved.startedAt; previousPowerPlan = $plan; pausedServices = $stopped; blockedServices = @($saved.blockedServices | Where-Object { $_ }); rawAccelFolder = ''; restarted = $true }
}

function Read-State {
  if (-not (Test-Path -LiteralPath $StateFile)) { return $null }
  Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
}

function Save-State([string]$Plan, [string[]]$Paused, [string]$StartedAt) {
  $folder = Split-Path -Parent $StateFile
  if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null }
  [pscustomobject]@{ startedAt = $StartedAt; bootTime = (Get-BootTime).ToString('o'); previousPowerPlan = $Plan; pausedServices = @($Paused | Where-Object { $_ }); blockedServices = @($script:blocked | Where-Object { $_ }); rawAccelFolder = $script:rawAccelFolder } |
    ConvertTo-Json | Set-Content -LiteralPath $StateFile -Encoding UTF8 -ErrorAction Stop
}

# This script's own parent programs (terminal, editor...) must never be closed.
function Get-AncestorName {
  $names = @(); $id = $PID
  for ($i = 0; $i -lt 15 -and $id; $i++) {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
    if (-not $p) { break }
    $names += [IO.Path]::GetFileNameWithoutExtension($p.Name); $id = $p.ParentProcessId
  }
  $names
}

function Get-AppProcess([string[]]$Names) {
  $session = (Get-Process -Id $PID).SessionId
  @(Get-Process -Name $Names -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session })
}

function Test-UpdateBusy {
  if (Get-Process -Name TiWorker, TrustedInstaller -ErrorAction SilentlyContinue) { return $true }
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
}

function Get-FreeRam { '{0:N1} GB' -f ((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB) }

# ---------- menu and desktop shortcut ----------
$ShortcutFile = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Universal Game Mode.lnk'
$MenuFile     = Join-Path (Split-Path -Parent $StateFile) 'menu.json'   # remembers that the shortcut question was asked

function New-GameModeShortcut {
  $target = Join-Path $PSScriptRoot 'Game Mode.cmd'
  try {
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($ShortcutFile)
    $link.TargetPath = $target; $link.WorkingDirectory = $PSScriptRoot; $link.Description = 'Turn Universal Game Mode on or off'
    $link.WindowStyle = 7   # the small launcher window starts minimized
    $icon = Join-Path $PSScriptRoot 'assets\icon.ico'
    $link.IconLocation = if (Test-Path -LiteralPath $icon) { "$icon,0" } else { "$env:SystemRoot\System32\main.cpl,0" }
    $link.Save()
    # Read it back: Windows cannot store every folder name this way.
    if ((New-Object -ComObject WScript.Shell).CreateShortcut($ShortcutFile).TargetPath -ne $target) { throw 'this folder name is not supported' }
    Say 'The shortcut "Universal Game Mode" is on your desktop. Do not move this folder, or make it again.' Green
  } catch { Say "The shortcut could not be made: $($_.Exception.Message)" Yellow; Say 'You can right-click "Game Mode.cmd" and choose Send to > Desktop instead.' }
}

# Each action runs as its own copy of this script, so the menu always returns.
function Invoke-MenuAction([string]$Name, [switch]$Preview) {
  $exe = (Get-Process -Id $PID).Path
  $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Action', $Name, '-ConfigFile', $ConfigFile, '-StateFile', $StateFile)
  if ($Preview) { $arguments += '-DryRun' }
  & $exe @arguments
}

function Show-Menu {
  if (-not (Test-Path -LiteralPath $MenuFile)) {
    Say ''; Say 'Welcome to Universal Game Mode!' Cyan
    $yes = (Read-Host 'Put a shortcut on your desktop, so it is easy to open? (Y/N)') -match '^\s*y'
    if ($yes) { New-GameModeShortcut }
    try {
      $folder = Split-Path -Parent $MenuFile
      if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null }
      '{ "shortcutAsked": true }' | Set-Content -LiteralPath $MenuFile -Encoding UTF8 -ErrorAction Stop
    } catch { Write-Verbose $_ }
  }
  for ($turn = 0; $turn -lt 50; $turn++) {
    # A file that cannot be read counts as ON, so turning it off explains the problem.
    try { $now = Get-CurrentState; $on = [bool]$now } catch { $now = $null; $on = $true }
    $back = @(Get-RunningService @($now.pausedServices))
    Say ''; Say '=========== UNIVERSAL GAME MODE ===========' Cyan
    if ($on) {
      Say ' Game Mode is ON' Green
      if ($now.restarted) { Say ' You restarted the PC, but some changes are left. Turn it OFF to undo them.' Yellow }
      foreach ($name in $back) { Say " Windows started this again: $($AllowedServices[$name])" Yellow }
      Say ''; Say ' Press Enter = Turn OFF (after playing)' White
    }
    else { Say ' Game Mode is OFF'; if (Test-Path -LiteralPath $StateFile) { Say ' (Restarting the PC turned it off.)' }; Say ''; Say ' Press Enter = Turn ON (before playing)' White }
    Say ''
    Say ' 2 = Mouse settings (Raw Accel, optional)'
    Say ' 3 = Preview (shows what it would do, changes nothing)'
    Say ' 4 = Check for Raw Accel updates'
    Say ' 5 = Put a shortcut on the desktop'
    Say ' 6 = Exit'
    if ($back.Count) { Say ' 7 = Pause those services again' }
    Say ''
    switch ("$(Read-Host ' Your choice')".Trim()) {
      { $_ -eq '' -or $_ -eq '1' } {
        if ($on) { Invoke-MenuAction 'Restore' } else { Invoke-MenuAction 'Start' }
        return
      }
      '2' { Invoke-MenuAction 'SetupRawAccel' }
      '3' { Invoke-MenuAction 'Start' -Preview }
      '4' { Invoke-MenuAction 'UpdateRawAccel' }
      '5' { New-GameModeShortcut }
      '6' { return }
      '7' { if ($back.Count) { Invoke-MenuAction 'PauseAgain' } else { Say ' Press Enter, or type a number from 2 to 6.' Yellow } }
      default { Say ' Press Enter, or type a number from 2 to 6.' Yellow }
    }
  }
}

if ($Action -eq 'Load') { return }
if ($Action -eq 'Menu') { Show-Menu; exit 0 }

try { $state = Get-CurrentState }
catch { Say "The saved state file cannot be read: $StateFile" Red; Say 'Check it, or delete it and set your power plan by hand. Restarting the PC brings paused services back.'; exit 1 }
$script:blocked = @($state.blockedServices | Where-Object { $_ })

Say ''
Say '=========== UNIVERSAL GAME MODE ===========' Cyan

# ==================== RAW ACCEL SETUP ====================
if ($Action -eq 'SetupRawAccel' -and $RawAccelChoice -eq 'off') {
  Save-RawAccelSetup @{ enabled = $false }
  Say 'Mouse settings are off. Your own Raw Accel settings were not changed.' Green; exit 0
}
if ($Action -eq 'SetupRawAccel') {
  try { Invoke-RawAccelSetup; exit 0 } catch { Say "Setup stopped: $($_.Exception.Message)" Red; Say 'Nothing was changed.'; exit 1 }
}

# ==================== RAW ACCEL INSTALL ====================
if ($Action -eq 'InstallRawAccel') {
  if ((Test-RawAccelDriver) -and (Find-RawAccelFolder)) { Say 'Raw Accel is already installed.' Green; exit 0 }
  if (Install-RawAccel -NoQuestion:$Yes) { exit 0 } else { exit 1 }
}

# ==================== RAW ACCEL UPDATE ====================
if ($Action -eq 'UpdateRawAccel') {
  if (-not $RawAccelPath -and (Test-RawAccelDriver)) { $RawAccelPath = Find-RawAccelFolder }
  Invoke-RawAccelUpdate $RawAccelPath -Manual -NoQuestion:$Yes
  exit 0
}

# ==================== PAUSE AGAIN ====================
if ($Action -eq 'PauseAgain') {
  $back = @(Get-RunningService @($state.pausedServices | Where-Object { $_ -and $AllowedServices.Contains($_) }))
  if (-not $back.Count) { Say 'Nothing to pause again.' Green; exit 0 }
  if ($DryRun) { Say "Would pause again: $($back -join ', ')" Yellow; exit 0 }
  $keep = $true
  try { $keep = (Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).keepServicesPaused -ne $false } catch { Write-Verbose $_ }
  $script:rawAccelFolder = $state.rawAccelFolder
  Add-BlockedMode $back $keep; Save-State "$($state.previousPowerPlan)" @($state.pausedServices) $state.startedAt
  Invoke-Pause $back $keep; Save-State "$($state.previousPowerPlan)" @($state.pausedServices) $state.startedAt
  $running = @(Get-RunningService $back)
  foreach ($name in $back) { if ($running -contains $name) { Say "Still running: $($AllowedServices[$name])" Yellow } else { Say "Paused again: $($AllowedServices[$name])" Green } }
  exit 0
}

# ==================== STATUS ====================
if ($Action -eq 'Status') {
  if ($state) {
    Say "Game Mode is ON since $($state.startedAt)" Green
    if ($state.restarted) { Say '  You restarted the PC since then, so only the changes below are left.' }
    $back = @(Get-RunningService $state.pausedServices)
    if ($back.Count) { Say "  Started again by Windows: $($back -join ', ')" Yellow }
    if ($state.previousPowerPlan) { Say "  Power plan to restore: $($state.previousPowerPlan)" }
    if (@($state.pausedServices).Count) { Say "  Services to restore: $(@($state.pausedServices) -join ', ')" }
    if ($state.rawAccelFolder) { Say '  Raw Accel: gaming profile is active' }
  } else { Say 'Game Mode is OFF' }
  exit 0
}

# ==================== RESTORE ====================
if ($Action -eq 'Restore') {
  if (-not $state) {
    if (-not $DryRun -and (Test-Path -LiteralPath $StateFile)) { Remove-Item -LiteralPath $StateFile }   # left over from before a restart
    Say 'Nothing to restore. Game Mode is not on.'; exit 0
  }
  $planLeft = ''; $servicesLeft = @()

  if ($state.previousPowerPlan) {
    if ((Get-PowerPlan) -ne $HighPerformance) { Say 'Power plan: you changed it since, so it was left alone.' }
    elseif ((powercfg /list | Out-String) -notmatch [regex]::Escape($state.previousPowerPlan)) { Say 'Power plan: your old plan no longer exists. Choose one in Windows power settings.' Yellow }
    elseif ($DryRun) { Say "Would restore power plan $($state.previousPowerPlan)" Yellow }
    else {
      powercfg /setactive $state.previousPowerPlan
      if ($LASTEXITCODE -eq 0) { Say 'Power plan: restored' Green } else { $planLeft = $state.previousPowerPlan; Say 'Power plan: could not be restored' Red }
    }
  }

  $saved   = @($state.pausedServices | Where-Object { $_ -and $AllowedServices.Contains($_) })
  $running = @(Get-RunningService $saved)
  $ours    = @($saved | Where-Object { (Test-Blocked $_) -and $script:blocked -like "$_=*" })   # blocked by Game Mode
  $stopped = @($saved | Where-Object { $running -notcontains $_ -or $ours -contains $_ })
  $disabled = @($stopped | Where-Object { $ours -notcontains $_ -and (Test-Blocked $_) })
  foreach ($s in $disabled) { Say "Service: $($AllowedServices[$s]) was disabled since, so it was left alone" Yellow }
  $stopped = @($stopped | Where-Object { $disabled -notcontains $_ })
  if ($stopped.Count) {
    if ($DryRun) { Say "Would start: $($stopped -join ', ')" Yellow }
    else {
      [void](Invoke-ServiceAction 'ResumeServices' @($stopped | ForEach-Object { if ($ours -contains $_) { @($script:blocked -like "$_=*")[0] } else { $_ } }))
      $running = @(Get-RunningService $stopped | Where-Object { -not (Test-Blocked $_) })
      foreach ($s in $stopped) {
        if ($running -contains $s) { Say "Service: $($AllowedServices[$s]) is running again" Green }
        else { $servicesLeft += $s; Say "Service: $($AllowedServices[$s]) did not start" Red }
      }
    }
  }

  if ($state.rawAccelFolder) {
    $rawFiles = @('writer.exe', 'settings.json' | Where-Object { Test-Path -LiteralPath (Join-Path $state.rawAccelFolder $_) })
    if (-not (Test-RawAccelDriver) -or $rawFiles.Count -lt 2) { Say 'Raw Accel: it was moved or removed. If you still use it, open rawaccel.exe and click Apply.' Yellow }
    elseif ($DryRun) { Say 'Would restore your normal Raw Accel settings.' Yellow }
    elseif (Invoke-RawAccel $state.rawAccelFolder (Join-Path $state.rawAccelFolder 'settings.json')) { Say 'Raw Accel: your normal settings are back' Green }
    else { $script:rawAccelFolder = $state.rawAccelFolder; Say 'Raw Accel: could not be restored. Open rawaccel.exe and click Apply.' Red }
  }

  if ($DryRun) { Say 'Dry run: nothing was changed.' Yellow; exit 0 }
  if ($planLeft -or $servicesLeft.Count -or $script:rawAccelFolder) {
    $script:blocked = @($script:blocked | Where-Object { $servicesLeft -contains ($_ -split '=')[0] })
    Save-State $planLeft $servicesLeft $state.startedAt
    Say 'Not everything was restored. Turn it OFF again, or restart the PC to bring services back.' Yellow
    exit 1
  }
  Remove-Item -LiteralPath $StateFile
  Say 'Everything was restored.' Green
  # After playing is the safe moment for this, because a driver update needs a restart.
  $rawSetup = Read-RawAccelSetup
  $updates = $true
  try { $updates = (Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).checkRawAccelUpdates -ne $false } catch { $updates = $false }
  if ($updates -and -not $Yes -and $rawSetup -and $rawSetup.enabled -eq $true) { Invoke-RawAccelUpdate $rawSetup.folder }
  exit 0
}

# ==================== START ====================
try { $config = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
catch { Say "config.json could not be read: $($_.Exception.Message)" Red; Say 'Nothing was changed.'; exit 1 }

if ($DryRun) { Say 'DRY RUN - nothing will be changed' Yellow }
$ramBefore = Get-FreeRam

# If Start runs twice, keep the ORIGINAL settings from the first run.
$startedAt = if ($state) { $state.startedAt } else { Get-Date -Format 'yyyy-MM-dd HH:mm' }
$oldPlan   = if ($state) { [string]$state.previousPowerPlan } else { '' }
[string[]]$paused = @($state.pausedServices | Where-Object { $_ })   # typed, so += always adds an item

if ($state -and $state.rawAccelFolder) { $script:rawAccelFolder = $state.rawAccelFolder }

# First use: offer the optional Raw Accel step once.
if (-not $DryRun -and -not $Yes -and -not (Test-Path -LiteralPath $RawAccelSetupFile)) {
  Say ''
  $question = if (Test-RawAccelDriver) { 'Raw Accel was found. Set it up for Game Mode now? (Y/N)' } else { 'Optional: do you want mouse acceleration (Raw Accel)? Most people can say no. (Y/N)' }
  if ((Read-Host $question) -match '^\s*y') {
    try { Invoke-RawAccelSetup } catch { Say "Raw Accel setup stopped: $($_.Exception.Message)" Yellow }
  }
  if (-not (Test-Path -LiteralPath $RawAccelSetupFile)) { Save-RawAccelSetup @{ enabled = $false }; Say 'Skipped. Choose "Mouse settings" in the menu if you change your mind.' }
}
# ---------- 1. apps ----------
Say ''; Say '[1/4] Background apps' Cyan
$protected = @(Get-AncestorName) + @('explorer','dwm','csrss','smss','wininit','winlogon','services','fontdrvhost','sihost','MsMpEng','lsass','svchost','System','audiodg','vgc','vgtray')
$found = @()
$skip = @($SkipApps -split '\|' | Where-Object { $_ })
foreach ($app in @($config.apps)) {
  if ($skip -contains ("$($app.name)" -replace '["|]', '')) { continue }
  $names = @($app.processes | ForEach-Object { "$_" -replace '\.exe$', '' } | Where-Object { $_ -and $_ -notmatch '[*?\[\]]' -and $protected -notcontains $_ })
  if (-not $names.Count) { continue }
  $processes = @(Get-AppProcess $names)
  if ($processes.Count) {
    $found += [pscustomobject]@{ Name = $app.name; Processes = $names; Force = ($app.force -eq $true); MB = [math]::Round(($processes | Measure-Object WorkingSet64 -Sum).Sum / 1MB) }
  }
}
if (-not $found.Count) { Say '  Nothing to close.' Green }
else {
  foreach ($f in $found) { Say ('  {0,-22} {1,6} MB' -f $f.Name, $f.MB) }
  if ($DryRun) { Say '  Would close the apps above.' Yellow }
  elseif (-not $Yes -and (Read-Host '  Save your work first. Close these apps? (Y/N)') -notmatch '^\s*y') { Say '  Apps were left open.' }
  else {
    foreach ($f in $found) {
      # Ask politely, as if you clicked X. Repeat for apps with several windows.
      for ($i = 0; $i -lt 6; $i++) {
        $windows = @(Get-AppProcess $f.Processes | Where-Object { $_.MainWindowHandle -ne 0 })
        if (-not $windows.Count) { break }
        foreach ($w in $windows) { try { [void]$w.CloseMainWindow() } catch { Write-Verbose $_ } }
        Start-Sleep -Milliseconds 500
      }
      if ($f.Force) { Get-AppProcess $f.Processes | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 300 }
      if (@(Get-AppProcess $f.Processes).Count) { Say "  $($f.Name): still running (unsaved work, or it runs in the background)" Yellow }
      else { Say "  $($f.Name): closed" Green }
    }
  }
}

# ---------- 2. power plan ----------
Say ''; Say '[2/4] Power plan' Cyan
$current = Get-PowerPlan
$onBattery = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Where-Object { $_.BatteryStatus -eq 1 }).Count -gt 0
if ($config.highPerformancePlan -ne $true) { Say '  Turned off in config.json.' }
elseif ($current -eq $HighPerformance -or $current -eq $Ultimate) { Say '  Already on a high performance plan.' Green }
elseif ($onBattery) { Say '  Skipped: this laptop is on battery.' Yellow }
elseif (-not $current -or (powercfg /list | Out-String) -notmatch $HighPerformance) { Say '  Skipped: this PC has no High performance plan.' Yellow }
elseif ($DryRun) { Say '  Would switch to High performance.' Yellow }
else {
  if (-not $oldPlan) { $oldPlan = $current }
  Save-State $oldPlan $paused $startedAt
  powercfg /setactive $HighPerformance
  if ($LASTEXITCODE -eq 0) { Say '  Switched to High performance.' Green } else { Say '  Windows refused the change.' Red }
}

$limit = Get-ProcessorLimit
if ($limit -gt 0 -and $limit -lt 100 -and -not $onBattery) {
  Say "  Note: this plan limits the processor to $limit%, which can turn Turbo Boost off and lower FPS." Yellow
  Say '  If you did not set that on purpose, see "Processor limit" in the README.' Yellow
}

# ---------- 3. services ----------
Say ''; Say '[3/4] Background services' Cyan
$wanted = @($config.pauseServices | Where-Object { $_ -and $UpdateServices -notcontains $_ })
foreach ($s in $wanted) { if (-not $AllowedServices.Contains($s)) { Say "  $s is not on the allowed list, so it was ignored." Yellow } }
if ($config.pauseWindowsUpdate -eq $true) {
  if (Test-UpdateBusy) { Say '  Windows Update is busy or waiting for a restart, so it was left alone.' Yellow }
  else { $wanted += $UpdateServices }
}
$targets = @(Get-RunningService @($wanted | Where-Object { $AllowedServices.Contains($_) } | Select-Object -Unique))
if (-not $targets.Count) { Say '  Nothing to pause.' Green }
elseif ($DryRun) { foreach ($s in $targets) { Say "  Would pause: $($AllowedServices[$s])" Yellow } }
else {
  $keep = $config.keepServicesPaused -ne $false
  # Saved before the change, so Restore still works if this window is closed halfway.
  Add-BlockedMode $targets $keep
  Save-State $oldPlan @($paused + $targets | Select-Object -Unique) $startedAt
  Invoke-Pause $targets $keep
  $stillRunning = @(Get-RunningService $targets)
  foreach ($s in $targets) {
    if ($stillRunning -contains $s) { Say "  Still running: $($AllowedServices[$s])" Yellow }
    else { $paused += $s; Say "  Paused: $($AllowedServices[$s])$(if (Test-Blocked $s) { ' (stays off until you turn Game Mode off)' })" Green }
  }
  $paused = @($paused | Select-Object -Unique)
  Save-State $oldPlan $paused $startedAt
}

# ---------- 4. Raw Accel (optional) ----------
Say ''; Say '[4/4] Raw Accel' Cyan
$rawSetup = Read-RawAccelSetup
if (-not $rawSetup -or $rawSetup.enabled -ne $true) { Say '  Not set up. This step is optional.' }
elseif (-not (Test-RawAccelDriver)) { Say '  Skipped: the Raw Accel driver is not installed.' Yellow }
elseif (-not (Test-RawAccelRunning)) { Say '  Skipped: restart the PC once to finish installing Raw Accel.' Yellow }
elseif ($rawSetup.mode -eq 'existing') {
  if ($DryRun) { Say '  Would apply your own Raw Accel settings.' Yellow }
  elseif (Invoke-RawAccel $rawSetup.folder (Join-Path $rawSetup.folder 'settings.json')) { Say '  Your own settings were applied.' Green }
  else { Say '  Your settings could not be applied. Open rawaccel.exe and click Apply.' Yellow }
}
elseif (-not (Test-Path -LiteralPath $RawAccelProfileFile)) { Say '  Skipped: choose "Mouse settings" in the menu again.' Yellow }
elseif ($DryRun) { Say "  Would apply your gaming profile (DPI $($rawSetup.dpi), multiplier $($rawSetup.multiplier))." Yellow }
else {
  $script:rawAccelFolder = $rawSetup.folder
  Save-State $oldPlan $paused $startedAt
  if (Invoke-RawAccel $rawSetup.folder $RawAccelProfileFile) { Say "  Gaming profile applied (DPI $($rawSetup.dpi), multiplier $($rawSetup.multiplier))." Green }
  else { Say '  The profile could not be applied. Restore will load your normal settings.' Yellow }
}

Say ''
if ($DryRun) { Say 'Dry run finished. Nothing was changed.' Yellow; exit 0 }
Save-State $oldPlan $paused $startedAt   # remembers that it is on, even if nothing had to change
Say "Free RAM: $ramBefore -> $(Get-FreeRam)" Cyan
if ($config.launch) {
  try {
    $launch = @{ FilePath = [Environment]::ExpandEnvironmentVariables($config.launch); ErrorAction = 'Stop' }
    if ($config.launchArguments) { $launch.ArgumentList = $config.launchArguments }
    if (Test-Path -LiteralPath $launch.FilePath -PathType Leaf) { $launch.WorkingDirectory = Split-Path -Parent $launch.FilePath }
    Start-Process @launch; Say 'Game started.' Green
  } catch { Say "The game could not be started: $($_.Exception.Message)" Red }
}
Say 'Ready. Open Game Mode again when you finish playing, and turn it OFF.' Green
exit 0
