#requires -Version 5.1
<#
.SYNOPSIS
  One-command bootstrapper for DrivePilot v4.4 on Windows PowerShell 5.1+.
.DESCRIPTION
  1. Resolves rclone.exe locally or on PATH (auto-downloads official Windows amd64 release if missing).
  2. Verifies the 'gdrive:' remote in rclone (launches interactive 'rclone config' unless -SkipConfig is set).
  3. Preserves existing DrivePilot.settings.json, or writes initial paths when -Source / -DriveFolderUrl are passed.
  4. Runs offline syntax and self-test checks to confirm readiness.
#>
param(
  [string]$Source = '',
  [string]$DriveFolderUrl = '',
  [string]$RcloneVersion = 'v1.75.2',
  [switch]$SkipConfig
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}

$script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:SettingsPath = Join-Path $script:Root 'DrivePilot.settings.json'

function Write-Step([string]$Step, [string]$Message, [string]$Color = 'Cyan') {
  Write-Host ("[{0}] {1}" -f $Step, $Message) -ForegroundColor $Color
}

function Normalize-RcloneVersion([string]$Ver) {
  $clean = $Ver.Trim()
  if ([string]::IsNullOrWhiteSpace($clean)) { $clean = 'v1.75.2' }
  if ($clean -notmatch '^v') { $clean = 'v' + $clean }
  if ($clean -notmatch '^v\d+\.\d+(?:\.\d+)?$') {
    throw "Invalid -RcloneVersion '$Ver'. Expected format like 'v1.75.2'."
  }
  return $clean
}

function Find-RcloneBinary([string]$NormalizedVersion) {
  $candidates = New-Object 'System.Collections.Generic.List[string]'
  [void]$candidates.Add((Join-Path $script:Root 'rclone.exe'))
  [void]$candidates.Add((Join-Path $script:Root ("rclone-{0}-windows-amd64\rclone.exe" -f $NormalizedVersion)))
  foreach ($dir in @(Get-ChildItem -LiteralPath $script:Root -Directory -Filter 'rclone-*-windows-amd64' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
    [void]$candidates.Add((Join-Path $dir.FullName 'rclone.exe'))
  }
  foreach ($item in $candidates) {
    if (Test-Path -LiteralPath $item -PathType Leaf) {
      return (Get-Item -LiteralPath $item).FullName
    }
  }
  $onPath = Get-Command 'rclone.exe' -ErrorAction SilentlyContinue
  if ($null -ne $onPath -and $onPath.Source -and (Test-Path -LiteralPath $onPath.Source -PathType Leaf)) {
    return $onPath.Source
  }
  return ''
}

function Install-PortableRclone([string]$NormalizedVersion) {
  $primaryUrl = "https://downloads.rclone.org/$NormalizedVersion/rclone-$NormalizedVersion-windows-amd64.zip"
  $fallbackUrl = 'https://downloads.rclone.org/rclone-current-windows-amd64.zip'
  $tempZip = Join-Path ([IO.Path]::GetTempPath()) ("rclone-setup-{0}.zip" -f [guid]::NewGuid().ToString('N'))
  try {
    $downloaded = $false
    try {
      Write-Step 'Step 1/4' "Downloading official rclone ($NormalizedVersion) from $primaryUrl ..." 'Yellow'
      Invoke-WebRequest -Uri $primaryUrl -OutFile $tempZip -UseBasicParsing
      $downloaded = $true
    } catch {
      Write-Host ("Primary download failed ({0}). Trying rclone-current fallback..." -f $_.Exception.Message) -ForegroundColor Yellow
    }
    if (-not $downloaded) {
      Write-Step 'Step 1/4' "Downloading official rclone fallback from $fallbackUrl ..." 'Yellow'
      Invoke-WebRequest -Uri $fallbackUrl -OutFile $tempZip -UseBasicParsing
    }
    if (-not (Test-Path -LiteralPath $tempZip -PathType Leaf)) {
      throw 'Download completed without producing a ZIP archive.'
    }
    Write-Step 'Step 1/4' "Extracting rclone archive into $script:Root ..." 'Cyan'
    Expand-Archive -LiteralPath $tempZip -DestinationPath $script:Root -Force
  } finally {
    if (Test-Path -LiteralPath $tempZip -PathType Leaf) {
      Remove-Item -LiteralPath $tempZip -Force -ErrorAction SilentlyContinue
    }
  }
}

function Normalize-DriveFolderUrl([string]$InputText) {
  $trimmed = $InputText.Trim()
  if ([string]::IsNullOrWhiteSpace($trimmed)) { return '' }
  if ($trimmed -match '^[A-Za-z0-9_-]{10,}$') {
    return ('https://drive.google.com/drive/folders/' + $trimmed)
  }
  $uri = $null
  if (-not [uri]::TryCreate($trimmed, [UriKind]::Absolute, [ref]$uri)) {
    throw "Invalid Google Drive folder URL: $trimmed"
  }
  if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'drive.google.com') {
    throw 'DriveFolderUrl must be https://drive.google.com/drive/folders/<FOLDER_ID> (or a bare folder ID).'
  }
  if ($uri.AbsolutePath -notmatch '^/drive(?:/u/\d+)?/folders/([A-Za-z0-9_-]{10,})/?$') {
    throw "URL is not a valid Google Drive folder link: $trimmed"
  }
  return $trimmed
}

function Normalize-SourceFolder([string]$Candidate) {
  $trimmed = $Candidate.Trim().Trim('"')
  if ([string]::IsNullOrWhiteSpace($trimmed)) { return '' }
  if (-not (Test-Path -LiteralPath $trimmed -PathType Container)) {
    throw "Source folder does not exist: $trimmed"
  }
  $full = [IO.Path]::GetFullPath((Get-Item -LiteralPath $trimmed -ErrorAction Stop).FullName).TrimEnd('\')
  $driveRoot = [IO.Path]::GetPathRoot($full).TrimEnd('\')
  if ($full -ieq $driveRoot) {
    throw "Drive root ($full) cannot be used directly as Source folder."
  }
  return $full
}

function Save-DrivePilotSettings([string]$NewSource, [string]$NewDriveUrl) {
  $payload = [ordered]@{
    SchemaVersion  = 1
    SourcePath     = $NewSource
    DriveFolderUrl = $NewDriveUrl
  }
  $json = ConvertTo-Json -InputObject $payload -Depth 3
  $settingsDir = Split-Path -Parent $script:SettingsPath
  $temp = Join-Path $settingsDir ('DrivePilot.settings.' + [guid]::NewGuid().ToString('N') + '.tmp')
  $backup = $script:SettingsPath + '.bak'
  try {
    [IO.File]::WriteAllText($temp, $json, ([Text.UTF8Encoding]::new($false)))
    if (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf) {
      [IO.File]::Replace($temp, $script:SettingsPath, $backup, $true)
    } else {
      [IO.File]::Move($temp, $script:SettingsPath)
    }
  } finally {
    if (Test-Path -LiteralPath $temp -PathType Leaf) {
      Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
  }
}

Write-Host '==========================================================================' -ForegroundColor DarkCyan
Write-Host '                    DrivePilot v4.4 - Quick Setup                         ' -ForegroundColor Cyan
Write-Host '==========================================================================' -ForegroundColor DarkCyan

# Step A: Resolve or download rclone.exe
$normVersion = Normalize-RcloneVersion $RcloneVersion
$rcloneExe = Find-RcloneBinary $normVersion
if (-not $rcloneExe) {
  Install-PortableRclone $normVersion
  $rcloneExe = Find-RcloneBinary $normVersion
  if (-not $rcloneExe) {
    throw 'Unable to locate rclone.exe after extraction. Place rclone.exe in project root or add it to PATH.'
  }
}
Write-Step 'Step 1/4' "rclone ready: $rcloneExe" 'Green'

# Step B: Check for 'gdrive:' remote unless -SkipConfig is specified
if ($SkipConfig) {
  Write-Step 'Step 2/4' "Skipping interactive rclone remote check (-SkipConfig)." 'DarkGray'
} else {
  $oldEap = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    $remoteLines = @(& $rcloneExe 'listremotes' 2>$null)
    $listExit = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $oldEap
  }
  $remotes = @($remoteLines | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
  if ($listExit -eq 0 -and ($remotes -contains 'gdrive:')) {
    Write-Step 'Step 2/4' "Remote 'gdrive:' is already configured." 'Green'
  } else {
    Write-Step 'Step 2/4' "Remote 'gdrive:' not found. Launching 'rclone config'..." 'Yellow'
    Write-Host '  Follow these 3 quick prompts in rclone:' -ForegroundColor Cyan
    Write-Host '    1) Press  n       -> New remote' -ForegroundColor Gray
    Write-Host '    2) Name:  gdrive  -> Exact remote name expected by DrivePilot' -ForegroundColor Gray
    Write-Host '    3) Type:  drive   -> Google Drive (keep defaults & sign in via browser)' -ForegroundColor Gray
    Write-Host ''
    $oldEap = $ErrorActionPreference
    try {
      $ErrorActionPreference = 'Continue'
      & $rcloneExe 'config'
    } finally {
      $ErrorActionPreference = $oldEap
    }
    $oldEap = $ErrorActionPreference
    try {
      $ErrorActionPreference = 'Continue'
      $afterRemotes = @(& $rcloneExe 'listremotes' 2>$null | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    } finally {
      $ErrorActionPreference = $oldEap
    }
    if ($afterRemotes -contains 'gdrive:') {
      Write-Step 'Step 2/4' "Remote 'gdrive:' configured successfully." 'Green'
    } else {
      Write-Host "WARNING: Remote 'gdrive:' is still not listed. Run 'rclone config' and name the remote 'gdrive' before uploading." -ForegroundColor Yellow
    }
  }
}

# Step C: Configure DrivePilot.settings.json safely (NEVER overwrite existing unless -Source or -DriveFolderUrl is explicitly passed)
$explicitSource = $PSBoundParameters.ContainsKey('Source') -and (-not [string]::IsNullOrWhiteSpace($Source))
$explicitDriveUrl = $PSBoundParameters.ContainsKey('DriveFolderUrl') -and (-not [string]::IsNullOrWhiteSpace($DriveFolderUrl))
$settingsExists = Test-Path -LiteralPath $script:SettingsPath -PathType Leaf

if ($explicitSource -or $explicitDriveUrl) {
  $existingSource = ''
  $existingUrl = ''
  if ($settingsExists) {
    try {
      $prev = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($script:SettingsPath, [Text.Encoding]::UTF8)) -ErrorAction Stop
      if ($null -ne $prev.SourcePath) { $existingSource = [string]$prev.SourcePath }
      if ($null -ne $prev.DriveFolderUrl) { $existingUrl = [string]$prev.DriveFolderUrl }
    } catch { }
  }
  $finalSource = if ($explicitSource) { Normalize-SourceFolder $Source } else { $existingSource }
  $finalUrl = if ($explicitDriveUrl) { Normalize-DriveFolderUrl $DriveFolderUrl } else { $existingUrl }
  Save-DrivePilotSettings $finalSource $finalUrl
  Write-Step 'Step 3/4' "Saved settings to $script:SettingsPath" 'Green'
} elseif ($settingsExists) {
  Write-Step 'Step 3/4' "Preserving existing local configuration: $script:SettingsPath" 'Green'
} elseif ($SkipConfig) {
  Write-Step 'Step 3/4' 'No existing DrivePilot.settings.json (skipped prompt due to -SkipConfig; use menu 14/15 on first launch).' 'DarkGray'
} else {
  Write-Step 'Step 3/4' 'Optional initial folder setup (press Enter to skip and set later via menu 14/15):' 'Cyan'
  $inputSource = (Read-Host '  Local source folder path (optional)').Trim()
  $inputUrl = (Read-Host '  Google Drive folder URL or ID (optional)').Trim()
  if ($inputSource -or $inputUrl) {
    $finalSource = if ($inputSource) { Normalize-SourceFolder $inputSource } else { '' }
    $finalUrl = if ($inputUrl) { Normalize-DriveFolderUrl $inputUrl } else { '' }
    Save-DrivePilotSettings $finalSource $finalUrl
    Write-Step 'Step 3/4' "Saved initial settings to $script:SettingsPath" 'Green'
  } else {
    Write-Step 'Step 3/4' 'Skipped initial folder paths (you can set them anytime in DrivePilot menu 14 & 15).' 'DarkGray'
  }
}

# Step D: Offline syntax & self-test verification
Write-Step 'Step 4/4' 'Running syntax validation and offline self-tests...' 'Cyan'
$syntaxChecker = Join-Path $script:Root 'Check-DrivePilot-Syntax.ps1'
$mainScript = Join-Path $script:Root 'DrivePilot.ps1'

if (-not (Test-Path -LiteralPath $syntaxChecker -PathType Leaf)) { throw "Missing $syntaxChecker" }
if (-not (Test-Path -LiteralPath $mainScript -PathType Leaf)) { throw "Missing $mainScript" }

& powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $syntaxChecker
if ($LASTEXITCODE -ne 0) {
  throw "Syntax check failed with exit code $LASTEXITCODE."
}

& powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $mainScript -SelfTest
if ($LASTEXITCODE -ne 0) {
  throw "DrivePilot offline self-test failed with exit code $LASTEXITCODE."
}

Write-Host ''
Write-Host 'Setup complete! Run .\Start-DrivePilot.cmd or .\DrivePilot.ps1' -ForegroundColor Green
exit 0
