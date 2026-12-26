<#
.SYNOPSIS
  Universal Game Mode - a small, reversible "before gaming" script for Windows 10 and 11.
.DESCRIPTION
  Start   : closes background apps you list, switches to the High performance power plan and
            pauses a few background services. What it changed is saved first.
  Restore : puts back the power plan and the services that Start changed.
  Status  : shows whether Game Mode is on. Changes nothing.
  It does not touch games, anti-cheat, drivers, Windows Defender or the registry.
.EXAMPLE
  .\GameMode.ps1 -Action Start -DryRun
#>
[CmdletBinding()]
param(
  [ValidateSet('Start','Restore','Status','PauseServices','ResumeServices')][string]$Action = 'Start',
  [string]$ConfigFile = '',   # default: config.json next to this script
  [string]$StateFile  = '',   # default: %LOCALAPPDATA%\UniversalGameMode\state.json
  [string]$Services   = '',   # internal: used by the elevated copy of this script
  [switch]$DryRun,            # show what would happen, change nothing
  [switch]$Yes                # do not ask before closing apps
)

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

function Say([string]$Text, [string]$Color = 'Gray') { Write-Host $Text -ForegroundColor $Color }

# ---------- elevated part: only stops or starts allowed services, then exits ----------
if ($Action -eq 'PauseServices' -or $Action -eq 'ResumeServices') {
  foreach ($name in ($Services -split ',')) {
    if (-not $AllowedServices.Contains($name)) { continue }
    try {
      if ($Action -eq 'PauseServices') { Stop-Service -Name $name -ErrorAction Stop }
      else { Start-Service -Name $name -ErrorAction Stop }
    } catch { Say "  $name : $($_.Exception.Message)" Yellow }
  }
  exit 0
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
  $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Action $Mode -Services $($Names -join ',')"
  $options = @{ FilePath = $exe; ArgumentList = $arguments; Wait = $true; WindowStyle = 'Hidden'; ErrorAction = 'Stop' }
  if (-not (Test-Admin)) { $options.Verb = 'RunAs'; Say '  Windows will ask for permission. Click Yes.' Yellow }
  try { Start-Process @options; return $true }
  catch { Say '  Permission was not given, so services were left alone.' Yellow; return $false }
}

function Get-PowerPlan {
  if ((powercfg /getactivescheme | Out-String) -match '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}') { $Matches[0].ToLower() }
}

function Read-State {
  if (-not (Test-Path -LiteralPath $StateFile)) { return $null }
  Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
}

function Save-State([string]$Plan, [string[]]$Paused, [string]$StartedAt) {
  $folder = Split-Path -Parent $StateFile
  if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null }
  [pscustomobject]@{ startedAt = $StartedAt; previousPowerPlan = $Plan; pausedServices = @($Paused | Where-Object { $_ }) } |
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

try { $state = Read-State }
catch { Say "The saved state file cannot be read: $StateFile" Red; Say 'Check it, or delete it and set your power plan by hand.'; exit 1 }

Say ''
Say '=========== UNIVERSAL GAME MODE ===========' Cyan

# ==================== STATUS ====================
if ($Action -eq 'Status') {
  if ($state) {
    Say "Game Mode is ON since $($state.startedAt)" Green
    if ($state.previousPowerPlan) { Say "  Power plan to restore: $($state.previousPowerPlan)" }
    if (@($state.pausedServices).Count) { Say "  Services to restore: $(@($state.pausedServices) -join ', ')" }
  } else { Say 'Game Mode is OFF' }
  exit 0
}

# ==================== RESTORE ====================
if ($Action -eq 'Restore') {
  if (-not $state) { Say 'Nothing to restore. Game Mode is not on.'; exit 0 }
  $planLeft = ''; $servicesLeft = @()

  if ($state.previousPowerPlan) {
    if ((Get-PowerPlan) -ne $HighPerformance) { Say 'Power plan: you changed it since, so it was left alone.' }
    elseif ($DryRun) { Say "Would restore power plan $($state.previousPowerPlan)" Yellow }
    else {
      powercfg /setactive $state.previousPowerPlan
      if ($LASTEXITCODE -eq 0) { Say 'Power plan: restored' Green } else { $planLeft = $state.previousPowerPlan; Say 'Power plan: could not be restored' Red }
    }
  }

  $saved   = @($state.pausedServices | Where-Object { $_ -and $AllowedServices.Contains($_) })
  $running = @(Get-RunningService $saved)
  $stopped = @($saved | Where-Object { $running -notcontains $_ })
  $disabled = @($stopped | Where-Object { (Get-Service -Name $_ -ErrorAction SilentlyContinue).StartType -eq 'Disabled' })
  foreach ($s in $disabled) { Say "Service: $($AllowedServices[$s]) was disabled since, so it was left alone" Yellow }
  $stopped = @($stopped | Where-Object { $disabled -notcontains $_ })
  if ($stopped.Count) {
    if ($DryRun) { Say "Would start: $($stopped -join ', ')" Yellow }
    else {
      [void](Invoke-ServiceAction 'ResumeServices' $stopped)
      $running = @(Get-RunningService $stopped)
      foreach ($s in $stopped) {
        if ($running -contains $s) { Say "Service: $($AllowedServices[$s]) is running again" Green }
        else { $servicesLeft += $s; Say "Service: $($AllowedServices[$s]) did not start" Red }
      }
    }
  }

  if ($DryRun) { Say 'Dry run: nothing was changed.' Yellow; exit 0 }
  if ($planLeft -or $servicesLeft.Count) {
    Save-State $planLeft $servicesLeft $state.startedAt
    Say 'Not everything was restored. Run Restore again, or restart the PC to bring services back.' Yellow
    exit 1
  }
  Remove-Item -LiteralPath $StateFile
  Say 'Everything was restored.' Green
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

# ---------- 1. apps ----------
Say ''; Say '[1/3] Background apps' Cyan
$protected = @(Get-AncestorName) + @('explorer','dwm','csrss','smss','wininit','winlogon','services','fontdrvhost','sihost','MsMpEng','lsass','svchost','System','audiodg','vgc','vgtray')
$found = @()
foreach ($app in @($config.apps)) {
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
Say ''; Say '[2/3] Power plan' Cyan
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

# ---------- 3. services ----------
Say ''; Say '[3/3] Background services' Cyan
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
  # Saved before the change, so Restore still works if this window is closed halfway.
  Save-State $oldPlan @($paused + $targets | Select-Object -Unique) $startedAt
  [void](Invoke-ServiceAction 'PauseServices' $targets)
  $stillRunning = @(Get-RunningService $targets)
  foreach ($s in $targets) {
    if ($stillRunning -contains $s) { Say "  Still running: $($AllowedServices[$s])" Yellow }
    else { $paused += $s; Say "  Paused: $($AllowedServices[$s])" Green }
  }
  $paused = @($paused | Select-Object -Unique)
  if ($oldPlan -or $paused.Count) { Save-State $oldPlan $paused $startedAt }
  elseif (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile }
}

Say ''
if ($DryRun) { Say 'Dry run finished. Nothing was changed.' Yellow; exit 0 }
Say "Free RAM: $ramBefore -> $(Get-FreeRam)" Cyan
if ($config.launch) {
  try {
    $launch = @{ FilePath = [Environment]::ExpandEnvironmentVariables($config.launch); ErrorAction = 'Stop' }
    if ($config.launchArguments) { $launch.ArgumentList = $config.launchArguments }
    if (Test-Path -LiteralPath $launch.FilePath -PathType Leaf) { $launch.WorkingDirectory = Split-Path -Parent $launch.FilePath }
    Start-Process @launch; Say 'Game started.' Green
  } catch { Say "The game could not be started: $($_.Exception.Message)" Red }
}
Say 'Ready. Run "Restore.cmd" when you finish playing.' Green
exit 0
