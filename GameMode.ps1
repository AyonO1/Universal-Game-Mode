<#
.SYNOPSIS
  Universal Game Mode - a small, reversible "before gaming" script for Windows 10 and 11.
.DESCRIPTION
  Start   : closes background apps you list, switches to the High performance power plan and
            pauses a few background services. What it changed is saved first.
  Restore : puts back the power plan and the services that Start changed.
  Status  : shows whether Game Mode is on. Changes nothing.
  SetupRawAccel : optional, for people who already use Raw Accel. Asks for mouse DPI and
            in-game sensitivity and makes a separate gaming profile from them.
  UpdateRawAccel : optional. Checks the official Raw Accel page for a newer version and installs it
            after you agree. Restore does the same check if Raw Accel is set up.
  It does not touch games, anti-cheat, Windows Defender or the registry. The only driver it can
  update is Raw Accel, and only if you already have it. That uses Raw Accel's own installer.
.EXAMPLE
  .\GameMode.ps1 -Action Start -DryRun
#>
[CmdletBinding()]
param(
  [ValidateSet('Start','Restore','Status','SetupRawAccel','UpdateRawAccel','PauseServices','ResumeServices')][string]$Action = 'Start',
  [string]$ConfigFile = '',   # default: config.json next to this script
  [string]$StateFile  = '',   # default: %LOCALAPPDATA%\UniversalGameMode\state.json
  [string]$Services   = '',   # internal: used by the elevated copy of this script
  [string]$RawAccelPath = '',   # only for UpdateRawAccel: the folder that holds rawaccel.exe
  [switch]$DryRun,            # show what would happen, change nothing
  [switch]$Yes                # do not ask before closing apps (Start) or updating (UpdateRawAccel)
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

# Starting point, not a perfect answer: fast players get slower small aim, slow players keep theirs.
function Get-RawAccelMultiplier([double]$Cm) { if ($Cm -lt 25) { 0.70 } elseif ($Cm -le 45) { 0.85 } else { 1.00 } }

function New-RawAccelProfile($Settings, [double]$Dpi, [double]$Multiplier) {
  # Raw Accel measures speed in counts/ms, which grows with DPI. Scaling keeps the same feel in the hand.
  $scale = $Dpi / 1600
  $rap = @($Settings.profiles)[0]
  $rap.'Output DPI' = [math]::Round(1000 * $Multiplier, 1)
  foreach ($part in 'Whole or horizontal accel parameters', 'Vertical accel parameters') {
    $a = $rap.$part
    $a.mode = 'natural'; $a.'Gain / Velocity' = $true
    $a.inputOffset = [math]::Round(2.0 * $scale, 3); $a.decayRate = [math]::Round(0.05 / $scale, 5); $a.limit = 1.5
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
  if (-not (Test-RawAccelDriver)) {
    Say 'Raw Accel is not installed on this PC, and Game Mode works fine without it.' Yellow
    Say 'If you want it, get it only from https://github.com/RawAccelOfficial/rawaccel/releases'
    Say 'Run its installer.exe, restart the PC, open rawaccel.exe once, then run this setup again.'
    return
  }
  $old = Read-RawAccelSetup
  $folder = ''
  $process = Get-Process -Name rawaccel -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1
  if ($old -and $old.folder -and (Test-Path -LiteralPath (Join-Path $old.folder 'writer.exe'))) { $folder = $old.folder }
  elseif ($process) { $folder = Split-Path -Parent $process.Path }
  if (-not $folder) {
    $text = "$(Read-Host 'Drag rawaccel.exe into this window and press Enter')".Trim().Trim('&').Trim().Trim('"', "'")
    if (-not $text) { throw 'No folder was given.' }
    $folder = if (Test-Path -LiteralPath $text -PathType Leaf) { Split-Path -Parent $text } else { $text }
  }
  $folder = [IO.Path]::GetFullPath($folder)
  $settingsFile = Join-Path $folder 'settings.json'
  if (-not (Test-Path -LiteralPath (Join-Path $folder 'writer.exe'))) { throw "writer.exe was not found in $folder" }
  if (-not (Test-Path -LiteralPath $settingsFile)) { throw 'settings.json was not found. Open rawaccel.exe once and click Apply, then try again.' }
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
  elseif ($custom) {
    Say ''; Say 'You already have your own Raw Accel settings.'
    Say '  1 = keep using them (recommended if your aim feels good)'
    Say '  2 = make a new gaming profile from your DPI and sensitivity'
    $choice = Read-Number 'Choose 1 or 2' 1 2
  }
  if ($choice -lt 2) {
    Save-RawAccelSetup @{ enabled = $true; mode = 'existing'; folder = $folder }
    Say 'Saved. Game Mode will apply your own Raw Accel settings.' Green
    return
  }

  Say ''
  for ($ask = 0; ; $ask++) {
    if ($ask -ge 3) { throw 'The numbers still looked unusual. Check your DPI and sensitivity, then run setup again.' }
    $dpi = Read-Number 'Your mouse DPI (for example 800)' 100 32000
    Say '  1 = Valorant   2 = CS2 or Apex Legends   3 = Overwatch 2   4 = another game'
    $game = [int][math]::Floor((Read-Number 'Which game is your sensitivity from?' 1 4))
    if ($game -eq 4) { $sens = 0; $cm = Read-Number 'How many cm do you move the mouse for a full 360 turn? (press Enter if unsure)' 3 300 35 }
    else {
      $sens = Read-Number 'Your in-game sensitivity (for example 0.4)' 0.001 100
      $yaw = @(0, 0.07, 0.022, 0.0066)[$game]   # degrees turned per mouse count at sensitivity 1
      $cm = 360 / ($yaw * $sens * $dpi) * 2.54
    }
    if ($cm -ge 5 -and $cm -le 150) { break }
    Say ('  That means {0:N1} cm of mouse movement for a full turn, which is very unusual. Was there a typing mistake?' -f $cm) Yellow
    if ((Read-Host '  Are your DPI and sensitivity correct? (Y = yes, N = type them again)') -match '^\s*y') { break }
  }
  $multiplier = Get-RawAccelMultiplier $cm
  Say ''
  Say ('Your 360 turn: about {0:N1} cm' -f $cm) Cyan
  Say ('Suggested sens multiplier: {0:N2}' -f $multiplier) Cyan
  Say ('  Small, slow aim : {0:N0}% of your speed without Raw Accel' -f (100 * $multiplier))
  Say ('  Fast flicks     : up to {0:N0}% of your speed without Raw Accel' -f (150 * $multiplier))
  $multiplier = Read-Number 'Press Enter to accept, or type another multiplier (0.3 to 1.5)' 0.3 1.5 $multiplier

  $new = New-RawAccelProfile $settings $dpi $multiplier
  Save-RawAccelSetup @{ enabled = $true; mode = 'profile'; folder = $folder; dpi = $dpi; sensitivity = $sens; cmPer360 = [math]::Round($cm, 1); multiplier = $multiplier }
  $new | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $RawAccelProfileFile -Encoding UTF8 -ErrorAction Stop
  Say 'Saved. Start will apply it, and Restore will bring your normal settings back.' Green
  Say 'Do not change your DPI or in-game sensitivity. This is a starting point, so run setup again to adjust it.'
}

# ---------- Raw Accel updates (optional) ----------
$RawAccelUpdateFile = Join-Path (Split-Path -Parent $StateFile) 'rawaccel-update.json'
$RawAccelDriverFile = Join-Path $env:SystemRoot 'System32\drivers\rawaccel.sys'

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

# Returns nothing. Any problem before the last step leaves the old version as it was.
function Invoke-RawAccelUpdate([string]$Folder, [switch]$Manual, [switch]$NoQuestion) {
  if (-not (Test-RawAccelDriver)) { if ($Manual) { Say 'Raw Accel is not installed on this PC.' Yellow }; return }
  if (-not $Folder -or -not (Test-Path -LiteralPath (Join-Path $Folder 'rawaccel.exe'))) { if ($Manual) { Say 'rawaccel.exe was not found in that folder.' Yellow }; return }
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
  if ($NoQuestion -and ([datetime]$release.published_at).ToUniversalTime() -gt [datetime]::UtcNow.AddDays(-7)) { Say '  It is less than 7 days old, so it will be installed later.' Yellow; return }
  if (-not $NoQuestion -and (Read-Host '  Update it now? Do not do this just before a match. (Y/N)') -notmatch '^\s*y') {
    Save-RawAccelUpdate $Folder "$($saved.installed)" $release.tag_name
    Say '  Skipped. Run RawAccel-Update.cmd if you change your mind.'; return
  }
  if (Get-Process -Name rawaccel -ErrorAction SilentlyContinue) { Say '  Close the Raw Accel window first, then run RawAccel-Update.cmd.' Yellow; return }

  $work = Join-Path (Split-Path -Parent $StateFile) ('rawaccel-download-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $backup = Join-Path (Split-Path -Parent $StateFile) ('rawaccel-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  $driverChanged = $false; $replacing = $false
  try {
    # 1. download, and check it against the checksum GitHub publishes
    $asset = @($release.assets | Where-Object { $_.name -match '^RawAccel_v[\d.]+\.zip$' })[0]
    if (-not $asset -or $asset.browser_download_url -notlike 'https://github.com/RawAccelOfficial/rawaccel/releases/download/*') { throw 'the official download was not found' }
    if ("$($asset.digest)" -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'the download has no checksum to compare with' }
    $expected = $Matches[1]
    New-Item -ItemType Directory -Path $work -Force -ErrorAction Stop | Out-Null
    $zip = Join-Path $work 'rawaccel.zip'
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UserAgent 'UniversalGameMode' -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) { throw 'the download is damaged or was changed' }
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $work 'files') -ErrorAction Stop
    $exe = @(Get-ChildItem -LiteralPath (Join-Path $work 'files') -Recurse -Filter rawaccel.exe)[0]
    if (-not $exe) { throw 'the download does not contain rawaccel.exe' }
    $new = $exe.DirectoryName; $driver = Join-Path $new 'driver\rawaccel.sys'
    foreach ($f in 'writer.exe', 'installer.exe', 'driver\rawaccel.sys') { if (-not (Test-Path -LiteralPath (Join-Path $new $f))) { throw "the download does not contain $f" } }
    $signature = Get-AuthenticodeSignature -LiteralPath $driver
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'the driver is not signed by Microsoft' }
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
    Say '  If you use a gaming profile, run RawAccel-Setup.cmd again.'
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
    if ($driverChanged) { Say '  The new driver is installed but the program is not. Run RawAccel-Update.cmd again before you restart.' Red }
  } finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

function Read-State {
  if (-not (Test-Path -LiteralPath $StateFile)) { return $null }
  Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
}

function Save-State([string]$Plan, [string[]]$Paused, [string]$StartedAt) {
  $folder = Split-Path -Parent $StateFile
  if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null }
  [pscustomobject]@{ startedAt = $StartedAt; previousPowerPlan = $Plan; pausedServices = @($Paused | Where-Object { $_ }); rawAccelFolder = $script:rawAccelFolder } |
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

# ==================== RAW ACCEL SETUP ====================
if ($Action -eq 'SetupRawAccel') {
  try { Invoke-RawAccelSetup; exit 0 } catch { Say "Setup stopped: $($_.Exception.Message)" Red; Say 'Nothing was changed.'; exit 1 }
}

# ==================== RAW ACCEL UPDATE ====================
if ($Action -eq 'UpdateRawAccel') {
  if (-not $RawAccelPath) { $RawAccelPath = "$((Read-RawAccelSetup).folder)" }
  if (-not $RawAccelPath -and (Test-RawAccelDriver) -and -not $Yes) {
    $text = "$(Read-Host 'Drag rawaccel.exe into this window and press Enter')".Trim().Trim('&').Trim().Trim('"', "'")
    if ($text) { $RawAccelPath = if (Test-Path -LiteralPath $text -PathType Leaf) { Split-Path -Parent $text } else { $text } }
  }
  Invoke-RawAccelUpdate $RawAccelPath -Manual -NoQuestion:$Yes
  exit 0
}

# ==================== STATUS ====================
if ($Action -eq 'Status') {
  if ($state) {
    Say "Game Mode is ON since $($state.startedAt)" Green
    if ($state.previousPowerPlan) { Say "  Power plan to restore: $($state.previousPowerPlan)" }
    if (@($state.pausedServices).Count) { Say "  Services to restore: $(@($state.pausedServices) -join ', ')" }
    if ($state.rawAccelFolder) { Say '  Raw Accel: gaming profile is active' }
  } else { Say 'Game Mode is OFF' }
  exit 0
}

# ==================== RESTORE ====================
if ($Action -eq 'Restore') {
  if (-not $state) { Say 'Nothing to restore. Game Mode is not on.'; exit 0 }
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

  if ($state.rawAccelFolder) {
    $rawFiles = @('writer.exe', 'settings.json' | Where-Object { Test-Path -LiteralPath (Join-Path $state.rawAccelFolder $_) })
    if (-not (Test-RawAccelDriver) -or $rawFiles.Count -lt 2) { Say 'Raw Accel: it was moved or removed. If you still use it, open rawaccel.exe and click Apply.' Yellow }
    elseif ($DryRun) { Say 'Would restore your normal Raw Accel settings.' Yellow }
    elseif (Invoke-RawAccel $state.rawAccelFolder (Join-Path $state.rawAccelFolder 'settings.json')) { Say 'Raw Accel: your normal settings are back' Green }
    else { $script:rawAccelFolder = $state.rawAccelFolder; Say 'Raw Accel: could not be restored. Open rawaccel.exe and click Apply.' Red }
  }

  if ($DryRun) { Say 'Dry run: nothing was changed.' Yellow; exit 0 }
  if ($planLeft -or $servicesLeft.Count -or $script:rawAccelFolder) {
    Save-State $planLeft $servicesLeft $state.startedAt
    Say 'Not everything was restored. Run Restore again, or restart the PC to bring services back.' Yellow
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

# First use on a PC that has Raw Accel: offer the setup once.
if (-not $DryRun -and -not $Yes -and (Test-RawAccelDriver) -and -not (Test-Path -LiteralPath $RawAccelSetupFile)) {
  Say ''
  if ((Read-Host 'Raw Accel was found. Set it up for Game Mode now? (Y/N)') -match '^\s*y') {
    try { Invoke-RawAccelSetup } catch { Say "Raw Accel setup stopped: $($_.Exception.Message)" Yellow }
  } else { Save-RawAccelSetup @{ enabled = $false }; Say 'Skipped. Run RawAccel-Setup.cmd if you change your mind.' }
}

# ---------- 1. apps ----------
Say ''; Say '[1/4] Background apps' Cyan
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
  # Saved before the change, so Restore still works if this window is closed halfway.
  Save-State $oldPlan @($paused + $targets | Select-Object -Unique) $startedAt
  [void](Invoke-ServiceAction 'PauseServices' $targets)
  $stillRunning = @(Get-RunningService $targets)
  foreach ($s in $targets) {
    if ($stillRunning -contains $s) { Say "  Still running: $($AllowedServices[$s])" Yellow }
    else { $paused += $s; Say "  Paused: $($AllowedServices[$s])" Green }
  }
  $paused = @($paused | Select-Object -Unique)
  if ($oldPlan -or $paused.Count -or $script:rawAccelFolder) { Save-State $oldPlan $paused $startedAt }
  elseif (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile }
}

# ---------- 4. Raw Accel (optional) ----------
Say ''; Say '[4/4] Raw Accel' Cyan
$rawSetup = Read-RawAccelSetup
if (-not $rawSetup -or $rawSetup.enabled -ne $true) { Say '  Not set up. This step is optional.' }
elseif (-not (Test-RawAccelDriver)) { Say '  Skipped: the Raw Accel driver is not installed.' Yellow }
elseif ($rawSetup.mode -eq 'existing') {
  if ($DryRun) { Say '  Would apply your own Raw Accel settings.' Yellow }
  elseif (Invoke-RawAccel $rawSetup.folder (Join-Path $rawSetup.folder 'settings.json')) { Say '  Your own settings were applied.' Green }
  else { Say '  Your settings could not be applied. Open rawaccel.exe and click Apply.' Yellow }
}
elseif (-not (Test-Path -LiteralPath $RawAccelProfileFile)) { Say '  Skipped: run RawAccel-Setup.cmd again.' Yellow }
elseif ($DryRun) { Say "  Would apply your gaming profile (DPI $($rawSetup.dpi), multiplier $($rawSetup.multiplier))." Yellow }
else {
  $script:rawAccelFolder = $rawSetup.folder
  Save-State $oldPlan $paused $startedAt
  if (Invoke-RawAccel $rawSetup.folder $RawAccelProfileFile) { Say "  Gaming profile applied (DPI $($rawSetup.dpi), multiplier $($rawSetup.multiplier))." Green }
  else { Say '  The profile could not be applied. Restore will load your normal settings.' Yellow }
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
