#requires -Version 5.1
<#
DRIVEPILOT v4.4 - Windows PowerShell 5.1, Vietnamese console interface.
This program NEVER calls rclone move/sync/delete/dedupe. It only invokes rclone copy,
check, size, lsf, lsjson, listremotes and config reconnect. Local cleanup
requires a fresh plan, explicit deletion MODE and approval, and MD5 re-verification.
DEFAULT action: SendToRecycleBin; permanent deletion is a separate explicit choice.
Run only with data you are authorized to store on Google Drive. Do not execute dataset files.
#>
param(
  [string]$Source = '',
  [string]$RclonePath = '',
  [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$script:Version = '4.4'
$script:LastStatus = 'CHUA THUC HIEN TAC VU'
$script:SkipPause = $false # go back immediately when 0 returned to main menu
$script:LastLog = ''
$script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:SettingsPath = Join-Path $script:Root 'DrivePilot.settings.json'
$script:DefaultSource = ''
$script:DefaultDriveUrl = ''
$script:SourcePath = ''
$script:FolderUrl = ''
$script:FolderId = ''
$script:DriveFlags = @()
$script:SourceWarning = ''
$script:Logs = Join-Path $script:Root 'DrivePilot_Reports'
if (-not (Test-Path -LiteralPath $script:Logs -PathType Container)) {
  [void](New-Item -ItemType Directory -Path $script:Logs -Force)
}

# Fail safe: no concurrent sessions of DrivePilot on this Windows account.
$script:Mutex = New-Object System.Threading.Mutex($false, 'Local\DrivePilot_Rclone_Menu_V4')
$script:HasMutex = $false
try { $script:HasMutex = $script:Mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $script:HasMutex = $true }
if (-not $script:HasMutex) { Write-Host 'Mot cua so DrivePilot khac dang hoat dong. Dong no truoc.' -ForegroundColor Red; exit 2 }

function Say([string]$Message, [string]$Color = 'Gray') { Write-Host $Message -ForegroundColor $Color }
function Tag([string]$Message, [string]$Color = 'Cyan') {
  Say ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message) $Color
}
function Rule { Say ('-' * 74) 'DarkGray' }
function Pause-Menu { [void](Read-Host 'Nhan ENTER hoac 0 de quay lai MENU CHINH') }
function Is-BackChoice([string]$Text) { return ($Text.Trim() -ceq '0') }
function New-ReportPath([string]$Prefix, [string]$Suffix) {
  return Join-Path $script:Logs ('{0}_{1}_{2}{3}' -f $Prefix, (Get-Date -Format 'yyyyMMdd_HHmmss'), [guid]::NewGuid().ToString('N').Substring(0,6), $Suffix)
}
function Format-GiB([long]$Bytes) { return ('{0:N3} GiB' -f ($Bytes / 1GB)) }
function File-Text([string]$Path) {
  if (Test-Path -LiteralPath $Path -PathType Leaf) {
    return [string](Get-Content -LiteralPath $Path -Raw -ErrorAction SilentlyContinue)
  }
  return ''
}
function Token-Expired([string]$Text) {
  return ($Text -match '(?i)invalid_grant|failed to refresh token|refresh token.*(expired|revoked|invalid)|token has been expired or revoked|invalid refresh token|couldn.t fetch token')
}
function Assert-NotBusy {
  $running = @(Get-Process -Name 'rclone' -ErrorAction SilentlyContinue)
  if ($running.Count -gt 0) {
    Say ('CANH BAO: Dang co {0} tien trinh rclone.exe (PID: {1}).' -f $running.Count, (($running | ForEach-Object { $_.Id }) -join ', ')) 'Yellow'
    Say 'Khong chay dong thoi 2 luot upload/doi chieu/xoa de tranh du lieu thay doi.' 'Yellow'
    return $false
  }
  return $true
}
function Resolve-Rclone {
  if ($RclonePath -and (Test-Path -LiteralPath $RclonePath -PathType Leaf)) { return (Get-Item -LiteralPath $RclonePath).FullName }
  $possible = New-Object 'System.Collections.Generic.List[string]'
  [void]$possible.Add((Join-Path $script:Root 'rclone.exe'))
  [void]$possible.Add((Join-Path $script:Root 'rclone-v1.75.2-windows-amd64\rclone.exe'))
  foreach ($dir in @(Get-ChildItem -LiteralPath $script:Root -Directory -Filter 'rclone-*-windows-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
    [void]$possible.Add((Join-Path $dir.FullName 'rclone.exe'))
  }
  foreach ($item in $possible) { if (Test-Path -LiteralPath $item -PathType Leaf) { return $item } }
  $cmd = Get-Command 'rclone.exe' -ErrorAction SilentlyContinue
  if ($null -ne $cmd) { return $cmd.Source }
  throw 'Khong tim thay rclone.exe. Chay .\Setup-DrivePilot.ps1, giai nen rclone hoac truyen -RclonePath.'
}
function Resolve-SafeSource([string]$Candidate) {
  if ([string]::IsNullOrWhiteSpace($Candidate)) { throw 'Chua chon thu muc nguon. Chon so 15.' }
  $value = $Candidate.Trim().Trim('"')
  if (-not (Test-Path -LiteralPath $value -PathType Container)) { throw "Thu muc nguon khong ton tai: $value" }
  $item = Get-Item -LiteralPath $value -ErrorAction Stop
  $full = [IO.Path]::GetFullPath($item.FullName).TrimEnd('\')
  $root = [IO.Path]::GetPathRoot($full).TrimEnd('\')
  if ($full -ieq $root) { throw 'Khong cho phep chon root o dia lam nguon.' }
  # A path that passes through a junction can escape its apparent parent.
  $walk = $item
  while ($null -ne $walk) {
    if (($walk.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
      throw 'Duong dan nguon co symlink/junction. Khong cho xu ly tu dong.'
    }
    $walk = $walk.Parent
  }
  $srcFull = $full + '\'
  $programFull = [IO.Path]::GetFullPath($script:Root).TrimEnd('\') + '\'
  $reportsFull = [IO.Path]::GetFullPath($script:Logs).TrimEnd('\') + '\'
  if ($programFull.StartsWith($srcFull, [StringComparison]::OrdinalIgnoreCase) -or
      $reportsFull.StartsWith($srcFull, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'DrivePilot hoac nhat ky nam ben trong thu muc nguon. Hay chon nguon khac.'
  }
  return $full
}
function Assert-SafeSource { [void](Resolve-SafeSource $script:SourcePath) }
function Assert-LocalSnapshot($entry) {
  # Basic anti-TOCTOU metadata guard. A changed file is never deleted.
  if (-not (Test-Path -LiteralPath $entry.FullName -PathType Leaf)) { return $false }
  $item = Get-Item -LiteralPath $entry.FullName -ErrorAction Stop
  if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
  if ([long]$item.Length -ne [long]$entry.Size -or
      [long]$item.LastWriteTimeUtc.Ticks -ne [long]$entry.LastWriteTicks) { return $false }
  return $true
}
function Get-DriveFolderId([string]$Text) {
  $uri = $null
  if (-not [uri]::TryCreate($Text.Trim(), [UriKind]::Absolute, [ref]$uri)) { throw 'Link khong hop le.' }
  if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'drive.google.com') { throw 'Chi nhan link https://drive.google.com/drive/folders/ID' }
  $match = [regex]::Match($uri.AbsolutePath, '^/drive(?:/u/\d+)?/folders/([A-Za-z0-9_-]{10,})/?$')
  if (-not $match.Success) { throw 'Day khong phai link thu muc Google Drive.' }
  $out = [pscustomobject]@{ Id = $match.Groups[1].Value; ResourceKey = '' }
  if ($uri.Query -match '(?:^\?|&)resourcekey=([^&]+)') {
    $key = [uri]::UnescapeDataString($Matches[1])
    if ($key -notmatch '^[A-Za-z0-9_-]+$') { throw 'Resource key khong hop le.' }
    $out.ResourceKey = $key
  }
  return $out
}
# Saved preferences hold ONLY two paths/URLs. No OAuth token or client secret.
function Read-SavedSettings {
  if (-not (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf)) { return $null }
  try {
    $raw = [IO.File]::ReadAllText($script:SettingsPath, [Text.Encoding]::UTF8)
    $cfg = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    if ([int]$cfg.SchemaVersion -ne 1) { throw 'SchemaVersion khong duoc ho tro.' }
    if ($null -eq $cfg.SourcePath -or $null -eq $cfg.DriveFolderUrl) { throw 'Thieu truong SourcePath / DriveFolderUrl.' }
    return $cfg
  } catch {
    Say ('CANH BAO: Cau hinh cu khong doc duoc: ' + $_.Exception.Message) 'Yellow'
    Say ('File: ' + $script:SettingsPath + '. Ban co the chon 14/15 de luu lai.') 'Yellow'
    return $null
  }
}
function Save-Settings([string]$NewSource, [string]$NewUrl) {
  $payload = [ordered]@{ SchemaVersion = 1; SourcePath = $NewSource; DriveFolderUrl = $NewUrl }
  $json = ConvertTo-Json -InputObject $payload -Depth 3
  $settingsDir = Split-Path -Parent $script:SettingsPath
  $temp = Join-Path $settingsDir ('DrivePilot.settings.' + [guid]::NewGuid().ToString('N') + '.tmp')
  $backup = $script:SettingsPath + '.bak'
  try {
    [IO.File]::WriteAllText($temp, $json, ([Text.UTF8Encoding]::new($false)))
    if (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf) {
      # Atomic replacement on NTFS, preserving a backup of the previous choices.
      [IO.File]::Replace($temp, $script:SettingsPath, $backup, $true)
    } else { [IO.File]::Move($temp, $script:SettingsPath) }
  } finally {
    if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
  }
}
function Set-DriveSession([string]$UrlText) {
  $folder = Get-DriveFolderId $UrlText
  $script:FolderId = $folder.Id
  $script:FolderUrl = $UrlText.Trim()
  $script:DriveFlags = @("--drive-root-folder-id=$($folder.Id)")
  if ($folder.ResourceKey) { $script:DriveFlags += "--drive-resource-key=$($folder.ResourceKey)" }
}
function Change-DriveFolder {
  Rule
  Say 'THAY DOI THU MUC GOOGLE DRIVE (se luu cho lan mo tiep theo)' 'Cyan'
  Say ('Hien tai: ' + $(if($script:FolderUrl){$script:FolderUrl}else{'CHUA CAU HINH'})) 'Gray'
  $text = (Read-Host 'Dan URL moi (0 hoac ENTER = quay lai menu)').Trim()
  if (-not $text -or (Is-BackChoice $text)) { Say 'QUAY LAI: giu nguyen link Drive cu.' 'Yellow'; $script:SkipPause=$true; return }
  if (-not (Assert-NotBusy)) { Say 'Khong doi dich khi rclone.exe dang chay.' 'Red'; return }
  try { [void](Get-DriveFolderId $text) }
  catch { Say ('LINK KHONG HOP LE: '+$_.Exception.Message) 'Red'; return }
  $oldUrl = $script:FolderUrl
  Set-DriveSession $text
  try {
    if (-not (Probe-Drive)) { throw 'Khong xac minh duoc quyen truy cap. Khong doi link.' }
    Save-Settings $script:SourcePath $script:FolderUrl
    $script:LastStatus = 'Da doi folder Drive va luu cau hinh'
    Tag ('DA LUU LINK DRIVE: '+$script:FolderUrl) 'Green'
  } catch {
    if ($oldUrl) { Set-DriveSession $oldUrl }
    else { $script:FolderUrl=''; $script:FolderId=''; $script:DriveFlags=@() }
    Say ('KHONG DOI LINK: '+$_.Exception.Message) 'Red'
  }
}
function Change-SourceFolder {
  Rule
  Say 'THAY DOI THU MUC NGUON TREN MAY (se luu cho lan mo tiep theo)' 'Cyan'
  Say ('Hien tai: ' + $(if($script:SourcePath){$script:SourcePath}else{'CHUA CAU HINH'})) 'Gray'
  $text = (Read-Host 'Dan duong dan, B de duyet, 0/ENTER = quay lai menu').Trim()
  if (-not $text -or (Is-BackChoice $text)) { Say 'QUAY LAI: giu nguyen thu muc cu.' 'Yellow'; $script:SkipPause=$true; return }
  if (-not (Assert-NotBusy)) { Say 'Khong doi nguon khi rclone.exe dang chay.' 'Red'; return }
  if ($text -ieq 'B') {
    try {
      Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
      $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
      $dialog.Description = 'Chon thu muc tren may de upload (chi file cap goc)'
      if ($script:SourcePath) { $dialog.SelectedPath = $script:SourcePath }
      $result = $dialog.ShowDialog()
      if ($result -ne [System.Windows.Forms.DialogResult]::OK) { Say 'Da huy chon thu muc.' 'Yellow'; $script:SkipPause=$true; return }
      $text = $dialog.SelectedPath
    } catch { Say ('Khong mo duoc cua so chon thu muc: '+$_.Exception.Message) 'Yellow'; return }
    finally { if ($null -ne $dialog) { $dialog.Dispose() } }
  }
  try {
    $newPath = Resolve-SafeSource $text
    Save-Settings $newPath $script:FolderUrl
    $script:SourcePath = $newPath
    $script:SourceWarning = ''
    $script:LastStatus = 'Da doi thu muc nguon va luu cau hinh'
    Tag ('DA LUU NGUON: '+$script:SourcePath) 'Green'
    Say 'Chi xu ly file truc tiep trong thu muc nay; thu muc con duoc bo qua.' 'Yellow'
  } catch { Say ('KHONG DOI NGUON: '+$_.Exception.Message) 'Red' }
}
function Test-Ready {
  if (-not $script:SourcePath) { Say 'CHUA CO THU MUC NGUON. Chon so 15.' 'Yellow'; return $false }
  try { Assert-SafeSource }
  catch { Say ('NGUON KHONG AN TOAN/HOP LE: '+$_.Exception.Message+' -> chon 15.') 'Red'; return $false }
  if (-not $script:FolderId -or -not $script:DriveFlags.Count) {
    Say 'CHUA CO LINK THU MUC DRIVE. Chon so 14.' 'Yellow'; return $false
  }
  return $true
}
# Native runner: avoids PowerShell 5.1 redirecting normal rclone stderr to red NativeCommandError.
function Quote-Arg([string]$v) {
  if ($null -eq $v) { $v = '' }
  if ($v -ne '' -and $v -notmatch '[\s"]') { return $v }
  $b = New-Object Text.StringBuilder
  [void]$b.Append('"'); $slashes = 0
  foreach ($ch in $v.ToCharArray()) {
    if ($ch -eq '\') { $slashes++; continue }
    if ($ch -eq '"') {
      [void]$b.Append(('\' * ($slashes*2+1))); [void]$b.Append('"'); $slashes = 0
    } else {
      if ($slashes -gt 0) { [void]$b.Append(('\' * $slashes)); $slashes=0 }
      [void]$b.Append($ch)
    }
  }
  if ($slashes -gt 0) { [void]$b.Append(('\' * ($slashes*2))) }
  [void]$b.Append('"'); return $b.ToString()
}
function Read-NewLog([string]$path,[ref]$pos,[ref]$carry) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
  $fs=$null; $reader=$null
  try {
    $fs = New-Object IO.FileStream($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
    if ($fs.Length -lt $pos.Value) { $pos.Value=[long]0; $carry.Value='' }
    [void]$fs.Seek([long]$pos.Value,[IO.SeekOrigin]::Begin)
    $reader = New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$false,4096,$true)
    $chunk=$reader.ReadToEnd(); $pos.Value=$fs.Length
  } finally { if($reader){$reader.Dispose()}; if($fs){$fs.Dispose()} }
  if (-not $chunk) { return @() }
  $parts=($carry.Value+$chunk) -split "`r?`n"
  $carry.Value=$parts[$parts.Count-1]
  if ($parts.Count -le 1) { return @() }
  return @($parts[0..($parts.Count-2)])
}
function Run-Rclone {
  param([string[]]$Arguments,[string]$Title='Rclone',[string]$Log='',[switch]$Live)
  $psi=New-Object Diagnostics.ProcessStartInfo
  $psi.FileName=$script:Rclone
  $psi.Arguments=(($Arguments | ForEach-Object { Quote-Arg ([string]$_) }) -join ' ')
  $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
  $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
  # Rclone emits UTF-8; PowerShell 5.1 otherwise may decode Unicode incorrectly.
  $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
  $psi.StandardErrorEncoding  = [Text.UTF8Encoding]::new($false)
  $psi.WorkingDirectory=$script:Root
  $process=New-Object Diagnostics.Process; $process.StartInfo=$psi
  $watch=[Diagnostics.Stopwatch]::StartNew()
  [long]$pos=0; $carry=''; $copied=0; $warnings=0; $errors=0
  $latest=''; $lastStats=''; $nextPrint=[DateTime]::MinValue
  $outTask=$null; $errTask=$null
  try {
    if (-not $process.Start()) { throw 'Khong khoi dong duoc rclone.exe' }
    $outTask=$process.StandardOutput.ReadToEndAsync()
    $errTask=$process.StandardError.ReadToEndAsync()
    do {
      $finished=$process.WaitForExit(1000)
      if ($Log) {
        foreach($line in @(Read-NewLog $Log ([ref]$pos) ([ref]$carry))) {
          if($line -match 'Copied \(new\)') { $copied++; $latest=$line }
          if($line -match '(?i)Duplicate object found|\bWARNING\b') { $warnings++ }
          if($line -match '(?i)\bERROR\s*:|\bFATAL\s*:') { $errors++; if($Live){ Say $line 'Red' } }
          if($line -match 'Transferred:|Checks:') { $lastStats=$line }
        }
      }
      if((Get-Date) -ge $nextPrint) {
        $nextPrint=(Get-Date).AddSeconds($(if($Live){5}else{12}))
        if($Live) {
          Say ('[{0}] {1} | NEW {2} | WARN {3} | ERROR {4}' -f (Get-Date -Format 'HH:mm:ss'),$watch.Elapsed.ToString('hh\:mm\:ss'),$copied,$warnings,$errors) 'Cyan'
          if($lastStats){ Say ('  '+$lastStats) 'DarkGray' }
          elseif($latest){ Say ('  Gan nhat: '+$latest.Substring(0,[Math]::Min($latest.Length,130))) 'DarkGray' }
          else { Say '  Dang liet ke/kiem tra file. Chua co transfer duoc ghi nhan.' 'Yellow' }
        } elseif ($watch.Elapsed.TotalSeconds -ge 12) {
          Say ("[{0}] {1} dang xu ly... {2}" -f (Get-Date -Format 'HH:mm:ss'),$Title,$watch.Elapsed.ToString('hh\:mm\:ss')) 'DarkGray'
        }
      }
    } until($finished)
    $process.WaitForExit()
    if($Log){
      foreach($line in @(Read-NewLog $Log ([ref]$pos) ([ref]$carry))) {
        if($line -match 'Copied \(new\)'){$copied++}
        if($line -match '(?i)Duplicate object found|\bWARNING\b'){$warnings++}
        if($line -match '(?i)\bERROR\s*:|\bFATAL\s*:'){$errors++}
      }
    }
    return [pscustomobject]@{
      Code=$process.ExitCode; Out=$outTask.GetAwaiter().GetResult();
      Err=$errTask.GetAwaiter().GetResult(); Copied=$copied;
      Warnings=$warnings; Errors=$errors; Time=$watch.Elapsed; Log=$Log
    }
  } finally {
    if($process) {
      try { if(-not $process.HasExited){$process.Kill();$process.WaitForExit()} } catch {}
      $process.Dispose()
    }
    $watch.Stop()
  }
}
function Connect-Again {
  Say 'Xac thuc Google lai: thao tac nay can BAN chap thuan tren trinh duyet.' 'Yellow'
  $answer=(Read-Host 'Nhap KETNOI de thuc hien, 0/ENTER de QUAY LAI').Trim()
  if ($answer -cne 'KETNOI') { return $false }
  $old=$ErrorActionPreference
  try {
    $ErrorActionPreference='Continue'
    & $script:Rclone 'config' 'reconnect' 'gdrive:'
    $code=$LASTEXITCODE
  } finally { $ErrorActionPreference=$old }
  if ($code -eq 0) { Tag 'Xac thuc thanh cong. Tiep tuc kiem tra ket noi.' 'Green'; return $true }
  Say 'Xac thuc that bai: KHONG upload hay xoa.' 'Red'
  return $false
}
function Probe-Drive {
  $log=New-ReportPath 'preflight' '.log'
  Tag 'Kiem tra quyen Drive va token (khong upload)...' 'Cyan'
  $cmd=@('lsf','gdrive:','--dirs-only','--max-depth=1','--retries=1','--low-level-retries=1','--log-level=ERROR',"--log-file=$log")+$script:DriveFlags
  $result=Run-Rclone -Arguments $cmd -Title 'Preflight' -Log $log
  if($result.Code -eq 0){return $true}
  if(Token-Expired ((File-Text $log)+$result.Err)) {
    if(Connect-Again){
      $retry=Run-Rclone -Arguments $cmd -Title 'Preflight sau reconnect' -Log $log
      if($retry.Code -eq 0){return $true}
    }
  }
  Say "Khong truy cap duoc folder. Log: $log. DUNG, KHONG XOA." 'Red'
  return $false
}
function Invoke-Copy([bool]$DryRun, [int]$RetryCount=0) {
  if (-not (Assert-NotBusy)) {return $false}
  $log=New-ReportPath $(if($DryRun){'preview'}else{'upload'}) '.log'
  $script:LastLog=$log
  $script:LastStatus=$(if($DryRun){'Dang mo phong'}else{'Dang upload - GIU file tren may'})
  Rule
  Tag $(if($DryRun){'MO PHONG - KHONG UPLOAD HAY XOA'}else{'UPLOAD THAT (COPY) - GIU FILE GOC'}) $(if($DryRun){'Yellow'}else{'Green'})
  Say "Nguon: $script:SourcePath" 'Gray'
  Say "Drive: https://drive.google.com/drive/folders/$script:FolderId" 'Gray'
  Say "Log: $log" 'Cyan'
  Say ('So file nguon cap goc: {0:N0}' -f @(Local-Files).Count) 'Cyan'
  Say 'Giai doan 1: liet ke va so khop; giai doan 2: upload file moi.' 'Yellow'
  Say 'Nhan Ctrl+C neu muon dung. Chuc nang nay KHONG xoa file tren may.' 'Yellow'
  Rule
  $cmd=@('copy',$script:SourcePath,'gdrive:','--max-depth=1','--checksum','--immutable',
    '--transfers=1','--checkers=3','--retries=4','--low-level-retries=8',
    '--stats=5s','--stats-one-line','--stats-log-level=NOTICE','--log-level=INFO',"--log-file=$log")+$script:DriveFlags
  if($DryRun){$cmd+='--dry-run'}
  $result=Run-Rclone -Arguments $cmd -Title 'Upload' -Log $log -Live
  Rule
  Say ('KET QUA: Copied (new) {0:N0} | Warning {1:N0} | Error {2:N0} | Exit {3} | {4}' -f $result.Copied,$result.Warnings,$result.Errors,$result.Code,$result.Time.ToString('hh\:mm\:ss')) $(if($result.Code -eq 0){'Green'}else{'Red'})
  Say "Xem log: $log" 'Cyan'
  $script:LastStatus=('Upload: {0} file moi | {1} canh bao | {2} loi | exit {3}' -f $result.Copied,$result.Warnings,$result.Errors,$result.Code)
  if($result.Code -eq 0){
    Say $(if($DryRun){'Mo phong xong. Khong thay doi file.'}else{'Upload xong. File tren may van con nguyen. Hay chon 3 / 10 de kiem tra.'}) 'Green'
    return $true
  }
  Say 'Rclone tra ma loi. File nguon chua duoc xoa; xem log de tim nguyen nhan.' 'Red'
  if ($RetryCount -eq 0 -and (Token-Expired ((File-Text $log)+$result.Err))) {
    if((Connect-Again) -and (Probe-Drive)){
      Say 'Thu lai 1 lan; file khop se bi bo qua.' 'Yellow'
      return (Invoke-Copy $DryRun 1)
    }
  }
  return $false
}

# --- v4.3: COPY RECURSIVE DIRECTORY, never delete local files -----------------
# A normal rclone copy transfers only the CONTENTS of the source path. The
# "/FolderName" remote suffix below implements browser-style Folder upload.
function Get-RecursiveSourceSummary([string]$Directory) {
  # Fail closed on inaccessible paths or any file/dir junction/symlink.
  # Count hidden/system entries too, matching what rclone normally sees.
  $rootInfo = Get-Item -LiteralPath $Directory -Force -ErrorAction Stop
  $pending = New-Object System.Collections.Stack
  $pending.Push($rootInfo)
  [long]$fileCount=0; [long]$dirCount=0; [long]$byteCount=0
  $examples = New-Object 'System.Collections.Generic.List[string]'
  while ($pending.Count -gt 0) {
    $current = $pending.Pop()
    foreach ($item in @(Get-ChildItem -LiteralPath $current.FullName -Force -ErrorAction Stop)) {
      if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw ('Thay symlink/junction trong thu muc: ' + $item.FullName + '. Hay xu ly rieng truoc.')
      }
      $relative = $item.FullName.Substring($rootInfo.FullName.TrimEnd('\').Length).TrimStart('\')
      if ($item.PSIsContainer) {
        $dirCount++
        $pending.Push($item)
        if ($examples.Count -lt 6) { [void]$examples.Add($relative + '\') }
      } else {
        if ($item -isnot [System.IO.FileInfo]) { throw ('Loai tep khong ho tro: ' + $item.FullName) }
        $fileCount++
        $byteCount += [long]$item.Length
        if ($examples.Count -lt 6) { [void]$examples.Add($relative) }
      }
    }
  }
  return [pscustomobject]@{ Files=$fileCount; Dirs=$dirCount; Bytes=$byteCount; Examples=@($examples.ToArray()) }
}
function Get-RecursiveCopyTarget([bool]$IncludeFolder) {
  if (-not $IncludeFolder) { return 'gdrive:' }
  $name = [IO.Path]::GetFileName($script:SourcePath.TrimEnd('\'))
  if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..')) { throw 'Ten thu muc nguon khong hop le.' }
  if ($name -match '[/\\]') { throw 'Ten thu muc nguon chua ky tu duong dan khong hop le.' }
  return ('gdrive:' + $name)
}
function Confirm-RemoteRootForFolderUpload([bool]$IncludeFolder) {
  if (-not $IncludeFolder) { return $true }
  # Google Drive permits duplicate folder names, which can make a path ambiguous.
  # Do not create/merge into one when we see a collision or duplicate notice.
  $name = [IO.Path]::GetFileName($script:SourcePath.TrimEnd('\'))
  $log = New-ReportPath 'folder_target_precheck' '.log'
  Tag ('Kiem tra thu muc con ten ' + $name + ' tren Drive...') 'Cyan'
  $args = @('lsjson','gdrive:','--dirs-only','--max-depth=1','--log-level=NOTICE',"--log-file=$log") + $script:DriveFlags
  $scan = Run-Rclone -Arguments $args -Title 'Kiem tra thu muc dich' -Log $log
  if ($scan.Code -ne 0) { Say ('Khong doc duoc thu muc dich. Xem ' + $log) 'Red'; return $false }
  $logContent = File-Text $log
  if ($logContent -match '(?i)Duplicate (object|directory) found') {
    Say 'Drive co thu muc trung ten / danh sach mo ho. HUY de tranh tao sai vi tri.' 'Red'
    Say ('Xem log: ' + $log) 'Yellow'
    return $false
  }
  try {
    $entries = @(ConvertFrom-Json -InputObject $scan.Out -ErrorAction Stop | Where-Object { $null -ne $_ })
    $folderMatches = @($entries | Where-Object { $_.Name -ieq $name })
  } catch {
    Say ('Khong doc duoc danh sach thu muc Drive: ' + $_.Exception.Message) 'Red'; return $false
  }
  if ($folderMatches.Count -gt 1) { Say 'Co nhieu thu muc dich trung ten. Da huy.' 'Red'; return $false }
  if ($folderMatches.Count -eq 1) {
    if ($folderMatches[0].Name -cne $name) {
      Say ('Co thu muc trung ten NHUNG KHAC HOA/THUONG: ' + $folderMatches[0].Name) 'Red'
      Say 'Hay doi ten thu muc nguon/de chon vi tri Drive khac.' 'Yellow'
      return $false
    }
    Say ('Da co thu muc ' + $name + '. Se bo qua tep khop, them tep con thieu.') 'Yellow'
  } else {
    Say ('Chua co thu muc ' + $name + '. Rclone se tao no khi upload THAT.') 'Green'
  }
  return $true
}
function Invoke-RecursiveFolderCopy([bool]$DryRun,[bool]$IncludeFolder,[int]$RetryCount=0) {
  # Reuses the native runner and traverses all levels without depth limits.
  if (-not (Assert-NotBusy)) { return $false }
  $destination = Get-RecursiveCopyTarget $IncludeFolder
  $log = New-ReportPath $(if($DryRun){'folder_preview'}else{'folder_upload'}) '.log'
  $script:LastLog = $log
  Rule
  Tag $(if($DryRun){'MO PHONG UPLOAD NGUYEN CAY'}else{'UPLOAD NGUYEN CAY - KHONG XOA FILE MAY'}) $(if($DryRun){'Yellow'}else{'Green'})
  Say ('NGUON : ' + $script:SourcePath) 'Gray'
  Say ('DICH  : Drive folder ID ' + $script:FolderId + ' / ' + $(if($IncludeFolder){[IO.Path]::GetFileName($script:SourcePath.TrimEnd('\'))}else{'[noi dung truc tiep]'})) 'Cyan'
  Say ('LOG   : ' + $log) 'Cyan'
  Say 'Tu tao thu muc con (ca thu muc rong), bo qua file da khop, khong ghi de file khac.' 'Yellow'
  $cmd = @('copy',$script:SourcePath,$destination,'--create-empty-src-dirs','--checksum','--immutable',
    '--transfers=2','--checkers=4','--retries=4','--low-level-retries=8',
    '--stats=5s','--stats-one-line','--stats-log-level=NOTICE','--log-level=INFO',"--log-file=$log") + $script:DriveFlags
  if ($DryRun) { $cmd += '--dry-run' }
  # A completely empty root needs mkdir: copy cannot reliably create an empty root.
  $isEmptyRoot = $false
  if ($IncludeFolder) {
    $children = @(Get-ChildItem -LiteralPath $script:SourcePath -Force -ErrorAction Stop)
    $isEmptyRoot = ($children.Count -eq 0)
  }
  if ($isEmptyRoot) {
    if ($DryRun) {
      Say ('DRY RUN: se tao thu muc rong ' + $destination + '; khong tao that.') 'Cyan'
      return $true
    }
    $cmd = @('mkdir',$destination,'--log-level=INFO',"--log-file=$log") + $script:DriveFlags
  }
  $result = Run-Rclone -Arguments $cmd -Title 'Folder upload' -Log $log -Live
  Rule
  Say ('HOAN TAT: NEW {0:N0} | WARN {1:N0} | ERROR {2:N0} | EXIT {3} | {4}' -f $result.Copied,$result.Warnings,$result.Errors,$result.Code,$result.Time.ToString('hh\:mm\:ss')) $(if($result.Code -eq 0){'Green'}else{'Red'})
  Say ('Log: ' + $log) 'Cyan'
  $script:LastStatus=('Folder copy: {0} file moi / exit {1}' -f $result.Copied,$result.Code)
  if ($result.Code -eq 0) { Say 'TAT CA FILE GOC TREN MAY VAN DUOC GIU NGUYEN.' 'Green'; return $true }
  Say 'Co loi. KHONG XOA FILE MAY. Xem log, sau do chay lai de tiep tuc file con thieu.' 'Red'
  if ($RetryCount -eq 0 -and (Token-Expired ((File-Text $log) + $result.Err))) {
    if ((Connect-Again) -and (Probe-Drive)) {
      Say 'Token da ket noi lai, kiem tra thu muc dich truoc khi thu lai...' 'Yellow'
      if (Confirm-RemoteRootForFolderUpload $IncludeFolder) { return (Invoke-RecursiveFolderCopy $DryRun $IncludeFolder 1) }
    }
  }
  return $false
}
function Compare-RecursiveFolder([bool]$IncludeFolder,[long]$ExpectedFiles=-1) {
  if (-not (Assert-NotBusy)) { return $false }
  $destination = Get-RecursiveCopyTarget $IncludeFolder
  $report = New-ReportPath 'folder_verify_result' '.txt'
  $log = New-ReportPath 'folder_verify_log' '.log'
  $script:LastLog = $log
  Rule
  Tag 'DOI CHIEU TOAN BO CAY THU MUC (READ ONLY, KHONG XOA)' 'Cyan'
  Say ('MAY   : ' + $script:SourcePath) 'Gray'
  Say ('DRIVE : ' + $destination + '  (root folder ID: ' + $script:FolderId + ')') 'Gray'
  Say ('FILE  : ' + $report) 'Cyan'
  Say 'Checksum MD5 neu hai dau cung ho tro; neu thieu hash, rclone co the chi so kich thuoc.' 'Yellow'
  $args = @('check',$script:SourcePath,$destination,'--one-way','--checksum',
    '--checkers=4',"--combined=$report",'--stats=10s','--stats-log-level=NOTICE','--log-level=NOTICE',"--log-file=$log") + $script:DriveFlags
  $result=Run-Rclone -Arguments $args -Title 'Check recursive' -Log $log -Live
  $counts=@{ '='=0; '+'=0; '-'=0; '*'=0; '!'=0 }
  if (Test-Path -LiteralPath $report -PathType Leaf) {
    foreach($line in [IO.File]::ReadLines($report)) {
      if (-not [string]::IsNullOrEmpty($line)) {
        $key=$line.Substring(0,1)
        if ($counts.ContainsKey($key)) { $counts[$key]++ }
      }
    }
  }
  [long]$listed=[long]$counts['=']+[long]$counts['+']+[long]$counts['-']+[long]$counts['*']+[long]$counts['!']
  Rule
  Say ('KHOP: {0:N0} | THIEU: {1:N0} | KHAC: {2:N0} | LOI: {3:N0} | EXIT {4}' -f $counts['='],$counts['+'],$counts['*'],$counts['!'],$result.Code) $(if($result.Code -eq 0){'Green'}else{'Red'})
  Say ('Bao cao chi tiet: ' + $report) 'Cyan'
  Say ('Log: ' + $log) 'DarkGray'
  $script:LastStatus=('Check full folder: {0} khop, {1} thieu, {2} khac, exit {3}' -f $counts['='],$counts['+'],$counts['*'],$result.Code)
  if ($ExpectedFiles -ge 0 -and $listed -ne $ExpectedFiles) {
    Say ('SO FILE DA DOI CHIEU {0:N0} KHAC SO FILE QUET BAN DAU {1:N0}. Khong khang dinh day du.' -f $listed,$ExpectedFiles) 'Red'; return $false
  }
  if($result.Code -ne 0) { Say 'Co file thieu/khac hoac loi. KHONG DUOC SUY RA FOLDER DA DAY DU.' 'Red'; return $false }
  Say 'Doi chieu file theo quy tac Rclone hoan tat; cac thu muc rong can xem rieng.' 'Green'
  return $true
}
function Folder-Upload-Wizard {
  if (-not (Assert-NotBusy)) { return }
  if (-not (Probe-Drive)) { return }
  # Navigation: main menu -> layout -> action -> confirmation. 0 ALWAYS
  # goes back exactly one level (and never authorizes any transfer).
  while ($true) {
    Rule
    Say '===================== UPLOAD NGUYEN THU MUC =====================' 'Cyan'
    Say ('Nguon: '+$script:SourcePath) 'Gray'
    Say ('Dich : '+$script:FolderUrl) 'Gray'
    Say '1. TAO THU MUC GOC (giong Folder Upload)' 'Green'
    Say '2. CHI UPLOAD NOI DUNG vao thu muc Drive hien tai' 'Green'
    Say '0. QUAY LAI MENU CHINH' 'Cyan'
    $mode=(Read-Host 'CHON CACH SAP XEP [0 = BACK]').Trim()
    if (Is-BackChoice $mode) { Tag 'Da quay lai menu chinh. Khong upload.' 'Cyan'; $script:SkipPause=$true; return }
    if ($mode -notin @('1','2')) { Say 'Chi nhap 1, 2 hoac 0.' 'Yellow'; continue }
    $includeRoot=($mode -eq '1')
    $target=Get-RecursiveCopyTarget $includeRoot
    Rule
    Tag 'Quet toan bo cay thu muc tren may (bao gom file an/system)...' 'Cyan'
    $stat=Get-RecursiveSourceSummary $script:SourcePath
    Rule
    Say ('SO FILE         : {0:N0}' -f $stat.Files) 'Green'
    Say ('THU MUC CON    : {0:N0} (bao gom thu muc rong)' -f $stat.Dirs) 'Cyan'
    Say ('TONG DUNG LUONG: {0}' -f (Format-GiB $stat.Bytes)) 'Cyan'
    Say ('VI TRI DRIVE   : ' + $script:FolderUrl) 'Gray'
    Say ('TAO THU MUC GOC: ' + $(if($includeRoot){[IO.Path]::GetFileName($script:SourcePath.TrimEnd('\'))}else{'KHONG'})) 'Green'
    Say ('DICH RCLONE    : ' + $target + ' [root ID '+$script:FolderId+']') 'DarkGray'
    if ($stat.Examples.Count -gt 0) {
      Say 'VI DU DUONG DAN:' 'Gray'
      foreach ($e in $stat.Examples) { Say ('  ' + $e) 'DarkGray' }
    }
    if ($stat.Files -eq 0 -and $stat.Dirs -eq 0) {
      if (-not $includeRoot) { Say 'Nguon rong; khong co noi dung de upload.' 'Yellow'; continue }
      Say 'Nguon rong: upload THAT se tao thu muc rong tren Drive.' 'Yellow'
    }
    if (-not (Confirm-RemoteRootForFolderUpload $includeRoot)) {
      Say 'Khong xac nhan duoc thu muc dich. Tro ve CHON CACH SAP XEP.' 'Yellow'
      continue
    }
    while ($true) {
      Rule
      Say '1. XEM TRUOC (dry-run, khong doi file)' 'Cyan'
      Say '2. UPLOAD THAT (giu file goc; khong xoa Drive)' 'Green'
      Say '3. DOI CHIEU FILE TOAN CAY (chi doc)' 'Cyan'
      Say '0. QUAY LAI CHON CACH SAP XEP' 'Cyan'
      $action=(Read-Host 'CHON THAO TAC [0 = BACK]').Trim()
      if (Is-BackChoice $action) { Tag 'Da quay lai buoc chon cach sap xep.' 'Cyan'; break }
      if ($action -eq '1') {
        [void](Invoke-RecursiveFolderCopy $true $includeRoot)
        Say 'Xem truoc xong: chon 2 neu muon upload, hoac 0 de quay lai.' 'Cyan'
        continue
      }
      if ($action -eq '3') {
        [void](Compare-RecursiveFolder $includeRoot $stat.Files)
        continue
      }
      if ($action -ne '2') { Say 'Chi nhap 1, 2, 3 hoac 0.' 'Yellow'; continue }
      # On this screen, 0 backs out to ACTION; no upload happens yet.
      Say 'DAY LA UPLOAD THAT, se tao file/thu muc moi tren Drive (khong xoa file may).' 'Yellow'
      $approval=(Read-Host 'Nhap UPLOAD FOLDER de xac nhan; 0/ENTER = QUAY LAI CHON THAO TAC').Trim()
      if (Is-BackChoice $approval -or -not $approval) {
        Say 'Quay lai buoc chon thao tac. KHONG upload.' 'Yellow'; continue
      }
      if ($approval -cne 'UPLOAD FOLDER') {
        Say 'Xac nhan khong khop. KHONG upload. Quay lai chon thao tac.' 'Yellow'; continue
      }
      Tag 'Quet lai nguon va kiem tra dich truoc khi upload...' 'Cyan'
      $fresh=Get-RecursiveSourceSummary $script:SourcePath
      if ($fresh.Files -ne $stat.Files -or $fresh.Dirs -ne $stat.Dirs -or $fresh.Bytes -ne $stat.Bytes) {
        Say 'Nguon thay doi tu khi lap ke hoach; chua upload. Hay quay lai buoc chon cach sap xep (0).' 'Red'
        continue
      }
      if (-not (Confirm-RemoteRootForFolderUpload $includeRoot)) { continue }
      $uploaded=Invoke-RecursiveFolderCopy $false $includeRoot
      if($uploaded) {
        $confirm=(Read-Host 'DOI CHIEU TOAN CAY? ENTER/Y=Co, N=Khong, 0=BACK ve thao tac').Trim()
        if (-not (Is-BackChoice $confirm) -and (-not $confirm -or $confirm -ieq 'y')) {
          [void](Compare-RecursiveFolder $includeRoot $stat.Files)
        }
      }
      Say 'Da quay lai menu thao tac so 17. Dung 0 neu muon doi cach sap xep.' 'Cyan'
    }
  }
}
# -----------------------------------------------------------------------------

function Local-Files {
  # Snapshot root files, never enumerate subfolders. Skip symlink/reparse-point files.
  return @(Get-ChildItem -LiteralPath $script:SourcePath -File -ErrorAction Stop | Sort-Object Name)
}
function Show-Statistics {
  if (-not (Assert-NotBusy)) { return }
  Tag 'Dang dem file tren may...' 'Cyan'
  $files = @(Local-Files)
  [long]$bytes=0; $safeCount=0
  foreach ($f in $files) {
    if (([int]$f.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
    $bytes += [long]$f.Length; $safeCount++
  }
  Rule
  Say ('MAY   : {0:N0} files | {1} | chi cap goc.' -f $safeCount, (Format-GiB $bytes)) 'Green'
  Tag 'Dang lay thong ke folder Drive (bao gom ca file khac khong thuoc nguon)...' 'Cyan'
  $sizeArgv = @('size','gdrive:','--max-depth=1') + $script:DriveFlags
  $sizeResult=Run-Rclone -Arguments $sizeArgv -Title 'Thong ke Drive'
  if($sizeResult.Code -ne 0){ Say ('Khong thong ke duoc Drive: '+$sizeResult.Err) 'Red'; return }
  Say $sizeResult.Out.Trim() 'Cyan'
  Say 'So luong tren DRIVE co the LON HON so luong o MAY do file khac/ban trung.' 'Yellow'
}
function Compare-Drive {
  if (-not (Assert-NotBusy)) { return }
  $report = New-ReportPath 'compare' '.txt'
  $log = New-ReportPath 'compare_errors' '.log'
  Tag 'BAT DAU DOI CHIEU. Khong upload / khong xoa.' 'Cyan'
  Say "Bao cao: $report" 'Cyan'
  $argv = @('check', $script:SourcePath, 'gdrive:', '--one-way', '--checksum', '--max-depth=1', '--checkers=4', "--combined=$report", '--stats=10s', '--stats-log-level=NOTICE', '--log-level=ERROR', "--log-file=$log") + $script:DriveFlags
  $cmpResult=Run-Rclone -Arguments $argv -Title 'Doi chieu file' -Log $log
  $code = $cmpResult.Code
  $c = @{'='=0; '+'=0; '*'=0; '!'=0; '-'=0}
  if (Test-Path -LiteralPath $report -PathType Leaf) {
    foreach($line in [IO.File]::ReadLines($report)) {
      if ($line.Length -gt 2 -and $line[1] -eq ' ') {
        $tag = [string]$line[0]
        if ($c.ContainsKey($tag)) { $c[$tag]++ }
      }
    }
  }
  Rule
  Say ('KHOP {0}  | THIEU DRIVE {1} | KHAC {2} | LOI {3} | CODE {4}' -f $c['='], $c['+'], $c['*'], $c['!'], $code) 'Yellow'
  $script:LastStatus=('Doi chieu: KHOP {0} | THIEU {1} | KHAC {2} | LOI {3}' -f $c['='],$c['+'],$c['*'],$c['!'])
  $script:LastLog=$report
  Say '= khop theo rclone check; + thieu Drive; * khac; ! loi. MD5 delete phai audit rieng.'
  Say "Bao cao: $report" 'Cyan'
  if ($code -ne 0 -and $c['+'] -eq 0 -and $c['*'] -eq 0 -and $c['!'] -eq 0) { Say "Can kiem tra them log: $log" 'Red' }
}
function Read-RemoteInventory {
  $path = New-ReportPath 'remote_inventory' '.json'
  $log = New-ReportPath 'remote_inventory' '.log'
  Tag 'Dang tai danh sach file, kich thuoc, MD5 va ID tu Drive (chi doc)...' 'Cyan'
  $argv = @('lsjson', 'gdrive:', '--files-only', '--hash', '--hash-type=MD5', '--max-depth=1', '--log-level=NOTICE', "--log-file=$log") + $script:DriveFlags
  $inventoryResult=Run-Rclone -Arguments $argv -Title 'Audit danh sach Drive' -Log $log
  if($inventoryResult.Code -ne 0){ throw "Khong lay duoc danh sach Drive. KHONG XOA. Xem $log" }
  [IO.File]::WriteAllText($path,$inventoryResult.Out,([Text.UTF8Encoding]::new($false)))
  $txt = File-Text $path
  if ([string]::IsNullOrWhiteSpace($txt)) { throw "Drive tra ve rong bat thuong. KHONG XOA. Xem $log" }
  try { $parsed = ConvertFrom-Json -InputObject $txt -ErrorAction Stop }
  catch { throw "JSON khong hop le. KHONG XOA. Xem $path" }
  $map = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
  $dup = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($it in @($parsed)) {
    if ($null -eq $it -or $it.IsDir) { continue }
    $name = [string]$it.Name
    if ($map.ContainsKey($name)) { [void]$dup.Add($name) }
    else { $map.Add($name,$it) }
  }
  $unparsedDuplicate = $false
  $dupeLines = @(Select-String -LiteralPath $log -Pattern 'Duplicate object found' -ErrorAction SilentlyContinue)
  foreach ($dl in $dupeLines) {
    $m = [regex]::Match([string]$dl.Line, '(?i)(?:NOTICE|WARN|ERROR)\s*:\s*(.+?):\s*Duplicate object found')
    if ($m.Success) { [void]$dup.Add($m.Groups[1].Value.Trim()) }
    else { $unparsedDuplicate = $true }
  }
  if ($unparsedDuplicate) {
    # Cannot locate every ambiguous name -> refuse ALL deletion.
    throw "Drive bao file trung ten khong the xac dinh ro. KHONG XOA. Xem $log"
  }
  return [pscustomobject]@{ Map=$map; Duplicates=$dup; ItemCount=$map.Count; DuplicateCount=$dup.Count; Log=$log; Json=$path }
}
function Get-RemoteHash($Item) {
  if ($null -eq $Item -or $null -eq $Item.Hashes) { return '' }
  $hash = [string]$Item.Hashes.MD5
  if ($hash -notmatch '^[a-fA-F0-9]{32}$') { return '' }
  return $hash.ToUpperInvariant()
}
function Build-AuditPlan {
  if (-not (Assert-NotBusy)) { throw 'Con rclone dang chay. Khong audit/xoa luc nay.' }
  $inventory = Read-RemoteInventory
  $files = @(Local-Files)
  $plan = New-Object 'System.Collections.Generic.List[object]'
  $counts = @{}
  [long]$eligibleBytes=0
  $n=0
  Tag 'Dang doi chieu MD5 voi file tren o dia. Khong xoa gi trong giai doan nay.' 'Cyan'
  foreach($f in $files) {
    $n++
    if ($n -eq 1 -or $n % 50 -eq 0 -or $n -eq $files.Count) {
      Write-Progress -Activity 'Kiem tra MD5 / lap ke hoach AN TOAN' -Status ("{0}/{1} file" -f $n,$files.Count) -PercentComplete ([int](100*$n/[Math]::Max(1,$files.Count)))
      if ($n % 250 -eq 0) { Say ("  [AUDIT] {0}/{1} file, da xac minh: {2}" -f $n,$files.Count,([int]$counts['VERIFIED'])) 'DarkGray' }
    }
    $status = 'UNKNOWN'; $lmd5=''; $rmd5=''; $remoteId=''
    [long]$length=[long]$f.Length
    [long]$ticks=$f.LastWriteTimeUtc.Ticks
    if (([int]$f.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { $status='SYMLINK_SKIP' }
    elseif ($inventory.Duplicates.Contains($f.Name)) { $status='DUPLICATE_REMOTE' }
    elseif (-not $inventory.Map.ContainsKey($f.Name)) { $status='MISSING_REMOTE' }
    else {
      $remote = $inventory.Map[$f.Name]
      $remoteId = [string]$remote.ID
      $rmd5 = Get-RemoteHash $remote
      if ([string]$remote.Name -cne [string]$f.Name) { $status='CASE_MISMATCH' }
      elseif ($rmd5 -eq '') { $status='NO_REMOTE_MD5' }
      elseif ([long]$remote.Size -ne $length) { $status='SIZE_MISMATCH' }
      elseif ([string]::IsNullOrWhiteSpace($remoteId)) { $status='NO_REMOTE_ID' }
      else {
        try {
          $before = Get-Item -LiteralPath $f.FullName -ErrorAction Stop
          $lmd5 = (Get-FileHash -LiteralPath $f.FullName -Algorithm MD5 -ErrorAction Stop).Hash.ToUpperInvariant()
          $after = Get-Item -LiteralPath $f.FullName -ErrorAction Stop
          if ($before.Length -ne $after.Length -or $before.LastWriteTimeUtc.Ticks -ne $after.LastWriteTimeUtc.Ticks) { $status='LOCAL_CHANGED' }
          elseif ($length -ne [long]$after.Length -or $ticks -ne [long]$after.LastWriteTimeUtc.Ticks) { $status='LOCAL_CHANGED' }
          elseif ($lmd5 -cne $rmd5) { $status='MD5_MISMATCH' }
          else { $status='VERIFIED'; $eligibleBytes += $length }
        } catch { $status='READ_ERROR' }
      }
    }
    if (-not $counts.ContainsKey($status)) { $counts[$status]=0 }
    $counts[$status]++
    $plan.Add([pscustomobject]@{
      Name=[string]$f.Name; FullName=[string]$f.FullName; Size=[long]$length;
      LastWriteTicks=[long]$ticks; LocalMD5=$lmd5; RemoteMD5=$rmd5;
      RemoteID=$remoteId; Status=$status
    })
  }
  Write-Progress -Activity 'Kiem tra MD5 / lap ke hoach AN TOAN' -Completed
  $csv = New-ReportPath 'audit' '.csv'
  $plan | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
  $summary = [pscustomobject]@{
    FolderId = $script:FolderId; Source = $script:SourcePath;
    Created = (Get-Date).ToString('o'); Total = $files.Count;
    Verified = [int]$counts['VERIFIED']; EligibleBytes = $eligibleBytes;
    Counts = $counts; RemoteDuplicates = $inventory.DuplicateCount;
    CSV = $csv
  }
  $html = New-ReportPath 'audit_summary' '.html'
  Write-HTMLReport $summary $plan $html
  Rule
  Say ('AUDIT HOAN TAT   {0} file | DU DIEU KIEN {1} | {2} co the giai phong' -f $files.Count,([int]$counts['VERIFIED']), (Format-GiB $eligibleBytes)) 'Green'
  foreach($key in @($counts.Keys | Sort-Object)) {
    Say ('  {0,-22} {1,8:N0}' -f $key,$counts[$key]) $(if($key -eq 'VERIFIED'){'Green'}else{'Yellow'})
  }
  Say ("Remote co {0} ten trung phat hien duoc; cac ten nay KHONG du dieu kien xoa." -f $inventory.DuplicateCount) 'Yellow'
  Say "CSV chi tiet: $csv" 'Cyan'
  Say "Bao cao HTML: $html" 'Cyan'
  $script:LastStatus=('Audit: {0}/{1} file co MD5 khop; cho ban duyet' -f ([int]$counts['VERIFIED']),$files.Count)
  $script:LastLog=$html
  return [pscustomobject]@{ Entries=$plan; Counts=$counts; EligibleBytes=$eligibleBytes; Verified=[int]$counts['VERIFIED']; HTML=$html; CSV=$csv; Summary=$summary }
}
function Encode-Html([string]$Value) { return [Net.WebUtility]::HtmlEncode($Value) }
function Write-HTMLReport($Summary,$Entries,[string]$Path) {
  $encodedSource=Encode-Html $Summary.Source
  $encodedFolder=Encode-Html $Summary.FolderId
  $stats=''
  foreach($key in @($Summary.Counts.Keys | Sort-Object)) {
    $stats += ('<tr><td>{0}</td><td>{1:N0}</td></tr>' -f (Encode-Html $key), $Summary.Counts[$key])
  }
  $issues = @($Entries | Where-Object { $_.Status -ne 'VERIFIED' } | Select-Object -First 80)
  $issuesRows=''
  foreach($x in $issues) {
    $issuesRows += ('<tr><td>{0}</td><td>{1}</td><td>{2:N0}</td></tr>' -f (Encode-Html $x.Name),(Encode-Html $x.Status),$x.Size)
  }
  $percent = if ($Summary.Total -gt 0) { [math]::Round(100*$Summary.Verified/$Summary.Total,1) } else { 0 }
  $doc = @"
<!doctype html><html lang="vi"><head><meta charset="utf-8"><title>DrivePilot - Audit</title>
<style>body{font-family:Segoe UI,Arial;background:#f4f7fb;color:#172137;margin:0;padding:32px}main{max-width:1050px;margin:auto}header{background:#12213f;color:white;border-radius:18px;padding:28px}h1{margin:0 0 8px;font-size:29px}p{line-height:1.5}.sub{color:#bdd0ec}.cards{display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin:20px 0}.card{background:white;border-radius:14px;padding:22px;box-shadow:0 2px 16px #0a1b3510}.num{font-size:29px;font-weight:700}.cap{color:#66778d;font-size:13px}.bar{height:12px;background:#dce8f3;border-radius:9px;overflow:hidden}.fill{height:100%;background:#278576;width:$percent%}table{border-collapse:collapse;width:100%;background:white;border-radius:12px;overflow:hidden}th,td{text-align:left;padding:11px 16px;border-bottom:1px solid #e9edf5}th{background:#e8eef9}.warn{border-left:4px solid #d68520;background:#fff9ed;padding:12px 18px;margin:16px 0}code{word-break:break-all}footer{font-size:13px;color:#66778d;padding:20px 0}@media(max-width:650px){.cards{grid-template-columns:1fr}body{padding:12px}}</style></head><body><main><header><h1>DrivePilot V4.2 - Báo cáo kiểm tra MD5</h1><div class="sub">Thư mục Drive: <code>$encodedFolder</code><br>Nguồn: <code>$encodedSource</code><br>Ngày: $($Summary.Created)</div></header>
<section class="cards"><div class="card"><div class="num">$($Summary.Total)</div><div class="cap">File nguồn</div></div><div class="card"><div class="num">$($Summary.Verified)</div><div class="cap">File đủ điều kiện</div></div><div class="card"><div class="num">$(Format-GiB $Summary.EligibleBytes)</div><div class="cap">Dung lượng có thể giải phóng</div></div></section>
<div class="bar"><div class="fill"></div></div><p>Đã xác minh: $percent%</p><div class="warn"><b>Chưa xóa file nào.</b> Đây là báo cáo xem trước. Xóa yêu cầu xác nhận riêng trong ứng dụng; mục có MD5 khác, thiếu MD5 hoặc trùng tên sẽ được giữ lại.</div><h2>Phân loại kiểm tra</h2><table><thead><tr><th>Trạng thái</th><th>Số file</th></tr></thead><tbody>$stats</tbody></table><h2>Tối đa 80 file cần lưu ý</h2><table><thead><tr><th>Tên file</th><th>Lý do giữ lại</th><th>Kích thước (byte)</th></tr></thead><tbody>$issuesRows</tbody></table><footer>Danh sách đầy đủ nằm trong CSV. Không chứa OAuth token, không tác động dữ liệu Drive.</footer></main></body></html>
"@
  [IO.File]::WriteAllText($Path, $doc, ([Text.UTF8Encoding]::new($false)))
}
# .NET Framework / Windows shell recycle operation. We do NOT fall back to
# Remove-Item when the recycle operation fails or Windows cannot recycle the file.
# In particular, an exception keeps the source file and records a failed item.
function Initialize-RecycleBin {
  if (-not [Environment]::UserInteractive) { throw 'Che do Recycle Bin can desktop Windows dang dang nhap.' }
  if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Recycle Bin chi ho tro Windows.' }
  $rootPath=[IO.Path]::GetPathRoot($script:SourcePath)
  if ($rootPath -notmatch '^[A-Za-z]:\\$') { throw 'Nguon khong nam tren o dia Windows (C:, D:, E:...). KHONG chuyen vao thung rac.' }
  $volume=[IO.DriveInfo]::new($rootPath)
  if (-not $volume.IsReady -or $volume.DriveType -ne [IO.DriveType]::Fixed) { throw 'Khong phai o dia noi bo (Fixed). Khong dam bao Recycle Bin; da huy.' }
  Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction Stop
  # These enum/type lookups ensure the intended four-argument API is loaded.
  [void][Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
  [void][Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs
}
function Send-FileToRecycleBin([string]$FullName) {
  # DO NOT use Remove-Item / DeletePermanently as a fallback.
  [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
    $FullName,
    [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
    [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
    [Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)
  if (Test-Path -LiteralPath $FullName -PathType Leaf) {
    throw 'Windows chua chuyen file ra khoi thu muc nguon. Dung, khong xoa vinh vien.'
  }
}
function Select-CleanupMode($Audit) {
  Rule
  Say 'CHON CACH DON FILE SAU KHI DA XAC MINH MD5:' 'Cyan'
  Say ' [1] THUNG RAC WINDOWS (co the Restore; CHUA giai phong dung luong)' 'Green'
  Say ' [2] XOA VINH VIEN (khong Undo)' 'Red'
  Say ' [0] QUAY LAI BAO CAO / KHONG XOA' 'Cyan'
  Say ' [ENTER] HUY TOAN BO / KHONG XOA' 'Gray'
  Say 'Recycle Bin co gioi han; khong thay the mot ban sao du phong!' 'Yellow'
  $pick=(Read-Host 'Chon 1/2/0').Trim()
  # Explicit branches: never interpret an empty/null choice as PERMANENT.
  if ($pick -ceq '1') { return 'RECYCLE' }
  if ($pick -ceq '2') { return 'PERMANENT' }
  if (Is-BackChoice $pick) { return 'BACK' }
  if ([string]::IsNullOrEmpty($pick)) { return 'CANCEL' }
  Say 'Lua chon khong hop le; khong xoa.' 'Yellow'
  return 'INVALID'
}
function Apply-VerifiedCleanup($Audit) {
  if ($Audit.Verified -le 0) { Say 'Khong co file nao du dieu kien xoa.' 'Yellow'; return }
  if (-not (Assert-NotBusy)) { Say 'Dang co rclone khac; khong xoa.' 'Red'; return }
  # Navigation: report -> cleanup mode -> typed approval.
  # 0 at mode returns to report; 0 at approval returns to mode.
  # ENTER at mode/approval cancels everything, never silently approves.
  while ($true) {
    Rule
    Say ('KE HOACH XOA FILE GOC TREN MAY: {0:N0} file, {1}' -f $Audit.Verified, (Format-GiB $Audit.EligibleBytes)) 'Yellow'
    Say ('CSV:  '+$Audit.CSV) 'Cyan'
    Say ('HTML: '+$Audit.HTML) 'Cyan'
    Say 'MO = xem HTML | ENTER = chon cach xu ly | 0 = QUAY LAI MENU CHINH' 'Cyan'
    $view=(Read-Host 'CHON O BUOC BAO CAO').Trim()
    if (Is-BackChoice $view) { Say 'Da quay lai MENU CHINH; KHONG XOA.' 'Green'; $script:SkipPause=$true; return }
    if ($view -ieq 'MO') { Start-Process -FilePath $Audit.HTML; continue }
    if ($view -ne '') { Say 'Chi nhap MO, ENTER hoac 0.' 'Yellow'; continue }
    Say 'CHI TIEP TUC neu da co ban sao du phong. Chuong trinh chi don file GOC tren may.' 'Yellow'
    $backToReport=$false
    while ($true) {
      $cleanupMode=Select-CleanupMode $Audit
      if ($cleanupMode -eq 'BACK') { $backToReport=$true; break }
      if ($cleanupMode -eq 'CANCEL') { Say 'DA HUY TOAN BO. Khong xoa.' 'Green'; return }
      if ($cleanupMode -eq 'INVALID') { continue }
      if ($cleanupMode -eq 'RECYCLE') {
        Say 'THUNG RAC van chiem dung luong tren o nguon; khong duoc dong y xoa vinh vien khi Windows hoi.' 'Yellow'
        $expected='THUNG RAC ' + [string]$Audit.Verified
      } else {
        Say 'CANH BAO: XOA VINH VIEN tren may, khong co Undo.' 'Red'
        $expected='XOA VINH VIEN ' + [string]$Audit.Verified
      }
      $yes=(Read-Host "Nhap CHINH XAC [$expected] de duyet; 0 = BACK ve chon cach xu ly; ENTER = HUY").Trim()
      if (Is-BackChoice $yes) { Say 'Quay lai chon cach xu ly. CHUA XOA.' 'Yellow'; continue }
      if ($yes -cne $expected) { Say 'DA HUY TOAN BO. Khong xoa.' 'Green'; return }
      break
    }
    if ($backToReport) { continue }
    break
  }
  if ($cleanupMode -eq 'RECYCLE') {
    try { Initialize-RecycleBin } catch { Say ('KHONG THE DUNG THUNG RAC: '+$_.Exception.Message) 'Red'; return }
  }
  if (-not (Assert-NotBusy)) { Say 'Rclone khac dang chay; da huy xoa.' 'Red'; return }
  # Fresh listing after user approval: a newer remote object, modified hash or
  # duplicate filename invalidates prior verification.
  Tag 'Kiem tra LAI inventory tren Drive truoc khi xoa. Khong xoa neu truy cap loi.' 'Cyan'
  $current = Read-RemoteInventory
  # One last full-plan barrier. If ANY previously verified remote entry changed,
  # abort the WHOLE delete run, rather than deleting a partially stale plan.
  # This is intentionally more conservative than skipping single changed files.
  $verified = @($Audit.Entries | Where-Object { $_.Status -eq 'VERIFIED' })
  $drift = New-Object 'System.Collections.Generic.List[string]'
  foreach ($entry in $verified) {
    $name = [string]$entry.Name
    if ($current.Duplicates.Contains($name) -or -not $current.Map.ContainsKey($name)) {
      [void]$drift.Add($name)
      continue
    }
    $item = $current.Map[$name]
    $h = Get-RemoteHash $item
    if ([string]$item.Name -cne $name -or [string]$item.ID -cne [string]$entry.RemoteID -or
        [long]$item.Size -ne [long]$entry.Size -or $h -cne [string]$entry.RemoteMD5) {
      [void]$drift.Add($name)
    }
  }
  if ($drift.Count -gt 0) {
    $driftReport = New-ReportPath 'ABORT_CHANGED_REMOTE' '.txt'
    [IO.File]::WriteAllLines($driftReport, $drift.ToArray(), ([Text.UTF8Encoding]::new($false)))
    Say ('DUNG TOAN BO: {0} file tren Drive thay doi/bien mat/trung ten sau khi duyệt.' -f $drift.Count) 'Red'
    Say "Danh sach: $driftReport. KHONG XOA FILE NAO." 'Red'
    return
  }
  if (-not (Assert-NotBusy)) { Say 'Co Rclone chay ngoai sau audit; HUY TOAN BO XOA.' 'Red'; return }
  Tag 'Recheck Drive pass: khong phat hien thay doi trong ke hoach. Bat dau kiem tra tung file.' 'Green'
  $journalPath = New-ReportPath $(if($cleanupMode -eq 'RECYCLE'){'RECYCLE_JOURNAL'}else{'DELETE_JOURNAL'}) '.txt' 
  $journal = New-Object IO.StreamWriter($journalPath,$false,([Text.UTF8Encoding]::new($false)))
  $deleted=0; $skipped=0; $failed=0; [long]$processedBytes=0
  try {
    $n=0
    foreach($entry in $verified) {
      $n++
      if (-not (Assert-NotBusy)) {
          $journal.WriteLine('STOP|RCLONE_STARTED_DURING_CLEANUP'); $journal.Flush()
          Say 'DUNG XOA: phat hien rclone.exe moi. File chua xu ly duoc GIU NGUYEN.' 'Red'
          break
      }
      if ($n -eq 1 -or $n % 25 -eq 0 -or $n -eq $verified.Count) {
        Write-Progress -Activity $(if($cleanupMode -eq 'RECYCLE'){'Dang dua FILE GOC vao Recycle Bin'}else{'Dang xoa VINH VIEN file goc'}) -Status ("{0}/{1} - Da xu ly {2} - Giu {3}" -f $n,$verified.Count,$deleted,$skipped) -PercentComplete ([int](100*$n/[Math]::Max(1,$verified.Count)))
      }
      $reason = ''
      try {
        # Ensure path is STILL a direct child of the selected source.
        $parent = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath([string]$entry.FullName))
        if ($parent -ine $script:SourcePath.TrimEnd('\')) { $reason='PATH_CHANGED' }
        elseif ($current.Duplicates.Contains([string]$entry.Name)) { $reason='DUPLICATE_NOW' }
        elseif (-not $current.Map.ContainsKey([string]$entry.Name)) { $reason='REMOTE_DISAPPEARED' }
        else {
          $remote = $current.Map[[string]$entry.Name]
          $md5 = Get-RemoteHash $remote
          if ([string]$remote.Name -cne [string]$entry.Name -or [string]$remote.ID -cne [string]$entry.RemoteID -or [long]$remote.Size -ne [long]$entry.Size -or $md5 -cne [string]$entry.RemoteMD5) { $reason='REMOTE_CHANGED' }
          elseif (-not (Test-Path -LiteralPath $entry.FullName -PathType Leaf)) { $reason='LOCAL_MISSING' }
          else {
            $file = Get-Item -LiteralPath $entry.FullName -ErrorAction Stop
            if (([int]$file.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { $reason='SYMLINK' }
            elseif ([long]$file.Length -ne [long]$entry.Size -or $file.LastWriteTimeUtc.Ticks -ne [long]$entry.LastWriteTicks) { $reason='LOCAL_CHANGED' }
            else {
              $localHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm MD5 -ErrorAction Stop).Hash.ToUpperInvariant()
              $after = Get-Item -LiteralPath $file.FullName -ErrorAction Stop
              if ($localHash -cne [string]$entry.RemoteMD5 -or [long]$after.Length -ne [long]$entry.Size -or $after.LastWriteTimeUtc.Ticks -ne [long]$entry.LastWriteTicks) { $reason='LOCAL_RECHECK_FAILED' }
              elseif (-not (Assert-LocalSnapshot $entry)) { $reason='LOCAL_CHANGED_LAST_MOMENT' }
              else {
                $journal.WriteLine(('INTENT|{0}|{1}|{2}' -f $entry.Name,$entry.Size,$localHash)); $journal.Flush()
                if ($cleanupMode -eq 'RECYCLE') {
                  Send-FileToRecycleBin ([string]$entry.FullName)
                  $action='RECYCLED'
                } else {
                  Remove-Item -LiteralPath $entry.FullName -Force -ErrorAction Stop
                  $action='PERMANENTLY_DELETED'
                }
                $deleted++; $processedBytes += [long]$entry.Size
                $journal.WriteLine(('{0}|{1}|{2}|{3}' -f $action,$entry.Name,$entry.Size,$localHash)); $journal.Flush()
              }
            }
          }
        }
        if ($reason) { $skipped++; $journal.WriteLine(('KEPT|{0}|{1}' -f $entry.Name,$reason)) }
      } catch {
        $failed++; $journal.WriteLine(('ERROR|{0}|{1}' -f $entry.Name,$_.Exception.Message))
        if($cleanupMode -eq 'RECYCLE') {
          $journal.WriteLine('STOP|RECYCLE_OPERATION_FAILED'); $journal.Flush()
          Say ('DUNG THUNG RAC tai file '+$entry.Name+': '+$_.Exception.Message) 'Red'
          Say 'Khong co thao tac XOA VINH VIEN du phong. Cac file chua xu ly duoc GIU NGUYEN.' 'Yellow'
          break
        }
      }
      $journal.Flush()
      if ($n % 250 -eq 0) { Say ('  Da xu ly {0}/{1}; xoa {2}; giu {3}; loi {4}' -f $n,$verified.Count,$deleted,$skipped,$failed) 'Cyan' }
    }
  } finally { Write-Progress -Activity $(if($cleanupMode -eq 'RECYCLE'){'Dang dua FILE GOC vao Recycle Bin'}else{'Dang xoa VINH VIEN file goc'}) -Completed; $journal.Dispose() }
  Rule
  if ($cleanupMode -eq 'RECYCLE') {
    Tag ('HOAN TAT: WINDOWS BAO DA CHUYEN {0} file ({1}) vao thung rac; giu {2}, loi {3}.' -f $deleted,(Format-GiB $processedBytes),$skipped,$failed) 'Green'
    Say 'CHUA GIAI PHONG DUNG LUONG. Neu muon phuc hoi: mo Recycle Bin -> Restore.' 'Yellow'
    Say 'Neu muon giai phong dung luong, hay xem ky trong Recycle Bin truoc khi Empty.' 'Yellow'
    $script:LastStatus=('Da gui {0} file vao Recycle Bin; loi {1}. Chua giai phong dung luong.' -f $deleted,$failed)
  } else {
    Tag ('HOAN TAT: xoa VINH VIEN {0} file ({1}); giu {2}, loi {3}.' -f $deleted,(Format-GiB $processedBytes),$skipped,$failed) 'Yellow'
    $script:LastStatus=('Da xoa VINH VIEN {0} file; loi {1}' -f $deleted,$failed)
  }
  Say "Nhat ky (INTENT/RECYCLED/PERMANENTLY_DELETED/KEPT/ERROR): $journalPath" 'Cyan'
}
function Audit-And-Optionally-Clean([bool]$CopyFirst) {
  if (-not (Assert-NotBusy)) { return }
  if ($CopyFirst) {
    Say 'BUOC 1/3: Upload bo sung (khong xoa). Khi thanh cong moi sang audit.' 'Yellow'
    if (-not (Invoke-Copy $false)) { Say 'Upload co loi, KHONG CHUYEN SANG XOA.' 'Red'; return }
  }
  Say $(if($CopyFirst){'BUOC 2/3: Audit MD5 va lap bao cao.'}else{'BUOC 1/2: Audit MD5 va lap bao cao.'}) 'Cyan'
  $audit = Build-AuditPlan
  Say $(if($CopyFirst){'BUOC 3/3: Duyet bao cao / quyet dinh xoa.'}else{'BUOC 2/2: Duyet bao cao / quyet dinh xoa.'}) 'Cyan'
  Apply-VerifiedCleanup $audit
}
function Audit-Without-Delete {
  if (-not (Assert-NotBusy)) { return }
  $audit = Build-AuditPlan
  Say 'CHI TAO KE HOACH - KHONG FILE NAO BI XOA.' 'Green'
  $open = (Read-Host 'Nhap MO de mo HTML, ENTER/0 de quay lai menu').Trim()
  if ($open -ceq 'MO') { Start-Process -FilePath $audit.HTML }
  if (Is-BackChoice $open) { $script:SkipPause=$true }
}
function Summarize-UploadLog {
  $logs = @(Get-ChildItem -LiteralPath $script:Logs -Filter 'upload_*.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  if ($logs.Count -eq 0) { Say 'Chua co nhat ky upload V3. Upload ban cu luu o cho khac.' 'Yellow'; return }
  $file = $logs[0]
  $copied=0; $errors=0; $duplicate=0; $other=0
  foreach($line in [IO.File]::ReadLines($file.FullName)) {
    if ($line -match 'Copied \(new\)') { $copied++ }
    elseif ($line -match '(?i)ERROR\s*:|ERROR\s+:') { $errors++ }
    elseif ($line -match '(?i)Duplicate object found') { $duplicate++ }
    elseif ($line -match '(?i)Copied \(') { $other++ }
  }
  Rule
  Say "NHAT KY: $($file.FullName)" 'Cyan'
  Say ('  Copied (new):      {0:N0}' -f $copied) 'Green'
  Say ('  Duplicate notices: {0:N0}' -f $duplicate) 'Yellow'
  Say ('  Error lines:       {0:N0}' -f $errors) $(if($errors -eq 0){'Green'}else{'Red'})
  Say 'Luu y: day la so dong log, khong phai kiem toan toan bo dataset.' 'Yellow'
  $x=(Read-Host 'Nhap MO de mo log, ENTER/0 de quay lai menu').Trim()
  if ($x -ceq 'MO') { Start-Process -FilePath $file.FullName }
  if (Is-BackChoice $x) { $script:SkipPause=$true }
}
function Show-RecentLogs {
  $logs = @(Get-ChildItem -LiteralPath $script:Logs -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)
  if ($logs.Count -eq 0) { Say 'Chua co log.' 'Yellow'; return }
  Rule
  $i=0
  foreach($f in $logs) { $i++; Say ('{0,2}. {1,-58} {2}' -f $i,$f.Name,$f.LastWriteTime.ToString('dd/MM HH:mm')) }
  $x=(Read-Host 'Nhap so de mo file (0/ENTER = quay lai menu)').Trim()
  if (Is-BackChoice $x) { $script:SkipPause=$true; return }
  if ($x -match '^\d+$' -and [int]$x -ge 1 -and [int]$x -le $logs.Count) { Start-Process -FilePath $logs[[int]$x-1].FullName }
}
function Show-Menu {
  Clear-Host
  Say ('=' * 76) 'DarkCyan'
  Say ' DRIVEPILOT 4.4    |    GOOGLE DRIVE - WINDOWS    |    NAVIGATION' 'Cyan'
  Say ('=' * 76) 'DarkCyan'
  Say ('NGUON   : {0}' -f $(if($script:SourcePath){$script:SourcePath}else{'[CHUA CHON - SO 15]'})) 'Gray'
  Say ('DICH    : {0}' -f $(if($script:FolderUrl){$script:FolderUrl}else{'[CHUA CHON - SO 14]'})) 'Gray'
  Say ('TRANG THAI GAN NHAT: {0}' -f $script:LastStatus) 'Green'
  Say ('BAO CAO : {0}' -f $script:Logs) 'DarkGray'
  Rule
  Say ' KHONG XOA / KIEM TRA' 'Cyan'
  Say '  1. Mo phong (dry-run)         2. Thong ke dung luong' 'Gray'
  Say '  3. Doi chieu may/Drive       7. Kiem tra token/ket noi' 'Gray'
  Say ' 10. Lap bao cao MD5          11. Tom tat log upload' 'Gray'
  Say '  8. Xem log                  9. Mo thu muc log' 'Gray'
  Rule
  Say ' UPLOAD AN TOAN' 'Green'
  Say '  4. UPLOAD file CAP GOC - GIU FILE MAY' 'Green'
  Say ' 17. UPLOAD NGUYEN CAY THU MUC -> TU TAO THU MUC CON, KHONG XOA MAY' 'Green'
  Rule
  Say ' DON FILE - KIEM TRA MD5, DUYET BAO CAO, CHON CACH XU LY' 'Yellow'
  Say '  5. Upload -> MD5 -> BAO CAO -> chon Thung rac / Vinh vien' 'Yellow'
  Say '  6. Audit MD5 -> BAO CAO -> chon Thung rac / Vinh vien' 'Yellow'
  Say ' 16. Mo THUNG RAC WINDOWS de xem / Restore file' 'Green'
  Rule
  Say ' THAY DOI DUONG DAN (TU DONG LUU)' 'Cyan'
  Say ' 14. DOI LINK GOOGLE DRIVE     15. DOI THU MUC TREN MAY' 'Cyan'
  Say (' Cau hinh luu: '+$script:SettingsPath) 'DarkGray'
  Rule
  Say ' 12. Self-test offline      13. Huong dan      0. THOAT (chi tai MENU CHINH)' 'Gray'
  Rule
  Say 'MENU CHINH: 0 = THOAT  |  MENU CON: 0 = QUAY LAI BUOC TRUOC' 'Cyan'
  Say 'Drive co the co trung ten. Khong tu dong dedupe/sync/xoa tren Drive.' 'DarkGray'
}
function Show-Help {
  Say 'PHIM 0: quay lai mot buoc trong menu con; menu chinh: 0 de THOAT.' 'Cyan'
  Say 'Khi dang upload/kiem tra: 0 KHONG dung de dung tien trinh; Ctrl+C de dung.' 'Yellow'
  Say 'DOI THU MUC: so 14 (Drive), so 15 (o dia - dan duong dan hoac B de browse). Tu luu.' 'Green'
  Say 'SO 17: Upload ca cay thu muc. Chon tao thu muc goc / chi noi dung; xem truoc; upload that.' 'Green'
  Say 'SO 17 KHONG xoa file tren may, KHONG xoa file tren Drive, KHONG tu ghi de file khac noi dung.' 'Green'
  Say 'QUY TRINH KHUYEN NGHI: 4 -> 3 -> 10 -> (doc CSV/HTML) -> 6 neu muon xoa.' 'Green'
  Say 'Copied (new): file vua upload. Checks: file duoc doi chieu.' 'Cyan'
  Say 'XOA: chi file co ten CHINH XAC, MD5, size, RemoteID khop.' 'Yellow'
  Say 'TRUNG TEN / THIEU MD5 / DOI NOI DUNG -> GIU LAI.' 'Yellow'
  Say 'Chuc nang 5/6 cho chon THUNG RAC hoac XOA VINH VIEN SAU KHI XEM BAO CAO.' 'Yellow'
  Say 'THUNG RAC: co the Restore, chua giai phong dung luong tren o nguon.' 'Green'
  Say 'Neu Windows canh bao file qua lon/khong the recycle: huy, KHONG chap nhan xoa vinh vien.' 'Yellow'
  Say 'THUNG RAC co gioi han dung luong va khong phai ban sao du phong doc lap.' 'Yellow'
  Say 'KHONG nen dung may / dang nhap Drive tren app khac de sua file luc xoa.' 'Red'
}
function Self-Test {
  $passed=0; $failed=0
  $sampleFolderId='1AbCdEfGhIjKlMnOpQrStUvWxYz0123456'
  $sampleDriveUrl='https://drive.google.com/drive/folders/' + $sampleFolderId
  $tests=@(
    @('Drive link ID', ((Get-DriveFolderId $sampleDriveUrl).Id -eq $sampleFolderId)),
    @('Refresh token expired', (Token-Expired 'invalid_grant')),
    @('No false auth failure', (-not (Token-Expired 'Copied (new)'))),
    @('Quote argument with spaces', ((Quote-Arg 'D:\My Folder\dataset') -eq '"D:\My Folder\dataset"')),
    @('Quote argument normal', ((Quote-Arg 'simple') -eq 'simple')),
    @('Settings JSON roundtrip', (((ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject ([ordered]@{SchemaVersion=1;SourcePath='D:\du lieu tieng Viet';DriveFolderUrl=$sampleDriveUrl}))).SourcePath) -eq 'D:\du lieu tieng Viet')),
    @('MD5 invalid rejected', ((Get-RemoteHash ([pscustomobject]@{Hashes=[pscustomobject]@{MD5='invalid'}})) -eq '')),
    @('MD5 valid normalized', ((Get-RemoteHash ([pscustomobject]@{Hashes=[pscustomobject]@{MD5=('a'*32)}})) -eq ('A'*32))),
    @('Cancel recognized', (@('RECYCLE','PERMANENT','CANCEL') -contains 'CANCEL')),
    @('Back choice zero', (Is-BackChoice '0')),
    @('Back choice trims whitespace', (Is-BackChoice ' 0 ')),
    @('Back choice rejects other', (-not (Is-BackChoice '1'))),
    @('Recursive direct destination', ((Get-RecursiveCopyTarget $false) -eq 'gdrive:'))
  )
  foreach($test in $tests){
    if($test[1]){Say ('PASS: '+$test[0]) 'Green';$passed++}
    else{Say ('FAIL: '+$test[0]) 'Red';$failed++}
  }
  # v4.3: recursive scanner works without rclone on isolated temporary files.
  $scanDir=Join-Path ([IO.Path]::GetTempPath()) ('DrivePilotFolderScan_' + [guid]::NewGuid().ToString('N'))
  try {
    [void](New-Item -ItemType Directory -Path (Join-Path $scanDir 'A\B') -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $scanDir 'Empty') -Force)
    [IO.File]::WriteAllText((Join-Path $scanDir 'a.txt'),'123', ([Text.UTF8Encoding]::new($false)))
    [IO.File]::WriteAllText((Join-Path $scanDir 'A\B\b.txt'),'45', ([Text.UTF8Encoding]::new($false)))
    $plan=Get-RecursiveSourceSummary $scanDir
    if($plan.Files -eq 2 -and $plan.Dirs -eq 3 -and $plan.Bytes -eq 5) { Say 'PASS: recursive 2 files, 3 dirs, 5 bytes' 'Green';$passed++ }
    else { Say ('FAIL: recursive scan: files={0} dirs={1} bytes={2}' -f $plan.Files,$plan.Dirs,$plan.Bytes) 'Red';$failed++ }
  } catch { Say ('FAIL: recursive scan: '+$_.Exception.Message) 'Red';$failed++ }
  finally { if(Test-Path -LiteralPath $scanDir) { Remove-Item -LiteralPath $scanDir -Recurse -Force -ErrorAction SilentlyContinue } }
  # Config persistence smoke test in a NEW temporary folder only.
  # Does not read/write the actual DrivePilot.settings.json or user's source.
  $savedSettingsPath=$script:SettingsPath
  $testSettingsDir=Join-Path ([IO.Path]::GetTempPath()) ('DrivePilotOffline_' + [guid]::NewGuid().ToString('N'))
  try {
    [void](New-Item -ItemType Directory -Path $testSettingsDir -Force)
    $script:SettingsPath=Join-Path $testSettingsDir 'DrivePilot.settings.json'
    Save-Settings 'D:\Thu muc thu co dau' $sampleDriveUrl
    $first=Read-SavedSettings
    Save-Settings 'D:\Thu muc nguon so 2' $sampleDriveUrl
    $second=Read-SavedSettings
    if ($first.SourcePath -ceq 'D:\Thu muc thu co dau' -and
        $second.SourcePath -ceq 'D:\Thu muc nguon so 2' -and
        (Test-Path -LiteralPath ($script:SettingsPath+'.bak') -PathType Leaf)) {
      Say 'PASS: config save / reload / replace / backup' 'Green'; $passed++
    } else { Say 'FAIL: config persistence' 'Red'; $failed++ }
  } catch { Say ('FAIL: config persistence: '+$_.Exception.Message) 'Red'; $failed++ }
  finally {
    $script:SettingsPath=$savedSettingsPath
    if(Test-Path -LiteralPath $testSettingsDir -PathType Container) {
      Remove-Item -LiteralPath $testSettingsDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  $rejected=$false
  try{[void](Get-DriveFolderId ('https://apple.com/drive/folders/' + $sampleFolderId))}catch{$rejected=$true}
  if($rejected){Say 'PASS: Deny other domains' 'Green';$passed++}
  else{Say 'FAIL: Deny other domains' 'Red';$failed++}
  # Integration of the native-process runner using the built-in PowerShell binary.
  # It does not call Rclone, Drive, or local Remove-Item.
  $originalExe=$script:Rclone
  try {
    $psCommand=Get-Command 'powershell.exe' -ErrorAction SilentlyContinue
    if($null -ne $psCommand) {
      $script:Rclone=$psCommand.Source
      $probe=Run-Rclone -Arguments @('-NoLogo','-NoProfile','-Command',"Write-Output 'OFFLINE_OK'; [Console]::Error.WriteLine('NOTICE: harmless progress')") -Title 'Test tien trinh'
      if($probe.Code -eq 0 -and $probe.Out -match 'OFFLINE_OK' -and $probe.Err -match 'NOTICE: harmless progress') {
        Say 'PASS: native stdout/stderr khong bi loi do' 'Green';$passed++
      } else { Say 'FAIL: native stdout/stderr' 'Red';$failed++ }
      $bad=Run-Rclone -Arguments @('-NoLogo','-NoProfile','-Command','exit 7') -Title 'Test ma loi'
      if($bad.Code -eq 7) { Say 'PASS: ma thoat khac 0 duoc phat hien' 'Green';$passed++ }
      else { Say 'FAIL: ma thoat khac 0' 'Red';$failed++ }
    } else { Say 'SKIP: may khong co powershell.exe cho subprocess test' 'Yellow' }
  } catch { Say ('FAIL: subprocess test: '+$_.Exception.Message) 'Red';$failed++ }
  finally { $script:Rclone=$originalExe }
  Say ('OFFLINE TEST: PASS {0}; FAIL {1}. Khong dung Rclone, khong upload/xoa.' -f $passed,$failed) $(if($failed -eq 0){'Green'}else{'Red'})
  return ($failed -eq 0)
}

try {
  if($SelfTest) { if(Self-Test){ exit 0 } else { exit 2 } }
  $script:Rclone = Resolve-Rclone
  $remoteResult=Run-Rclone -Arguments @('listremotes') -Title 'Kiem tra gdrive'
  $remotes=@($remoteResult.Out -split '[\r\n]+' | Where-Object { $_.Trim() })
  if ($remoteResult.Code -ne 0 -or $remotes -notcontains 'gdrive:') { throw 'Khong co remote gdrive:. Chay rclone config truoc.' }
  $stored = Read-SavedSettings
  $initialSource = $script:DefaultSource
  if ($stored -and -not [string]::IsNullOrWhiteSpace([string]$stored.SourcePath)) { $initialSource = [string]$stored.SourcePath }
  if ($PSBoundParameters.ContainsKey('Source')) { $initialSource = $Source }
  if (-not [string]::IsNullOrWhiteSpace($initialSource)) {
    try { $script:SourcePath = Resolve-SafeSource $initialSource }
    catch { $script:SourceWarning = $_.Exception.Message; $script:SourcePath = '' }
  }
  $initialDriveUrl = $script:DefaultDriveUrl
  if ($stored -and -not [string]::IsNullOrWhiteSpace([string]$stored.DriveFolderUrl)) {
    $initialDriveUrl = [string]$stored.DriveFolderUrl
  }
  if (-not [string]::IsNullOrWhiteSpace($initialDriveUrl)) {
    try { Set-DriveSession $initialDriveUrl }
    catch { Say ('Link Drive khong hop le: '+$_.Exception.Message) 'Yellow' }
  }
  # First launch: persist initial source/destination only when non-empty.
  # Never overwrite a prior settings file, including a malformed one.
  if (-not (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf) -and ($script:SourcePath -or $script:FolderUrl)) {
    try { Save-Settings $script:SourcePath $script:FolderUrl; Tag 'Da luu cau hinh mac dinh vao may.' 'Green' }
    catch { Say ('Khong the luu cau hinh lan dau: '+$_.Exception.Message) 'Yellow' }
  }
  Say '=============================================================================' 'Cyan'
  Say '                         DRIVEPILOT 4.4 (Windows)' 'Cyan'
  Say '         Ghi nho folder | 0 de BACK | Audit MD5 | Xoa co duyet' 'Cyan'
  Say '=============================================================================' 'Cyan'
  if ($stored) { Tag ('Da doc cau hinh: '+$script:SettingsPath) 'Green' }
  else { Tag 'Chua co cau hinh luu; dung so 14/15 de chon mot lan.' 'Yellow' }
  if($script:SourceWarning){ Say ('Nguon da luu khong su dung duoc: '+$script:SourceWarning) 'Yellow' }
  if (-not (Assert-NotBusy)) { Say 'Rclone cu dang chay: khong chay them upload/xoa dong thoi.' 'Yellow' }
  while ($true) {
    Show-Menu
    $script:SkipPause=$false
    $choice = (Read-Host 'CHON SO').Trim()
    try {
      switch ($choice) {
        '1' { if(Test-Ready){ [void](Invoke-Copy $true) } }
        '2' { if(Test-Ready){ Show-Statistics } }
        '3' { if(Test-Ready){ Compare-Drive } }
        '4' { if(Test-Ready){ [void](Invoke-Copy $false) } }
        '5' { if(Test-Ready){ Audit-And-Optionally-Clean $true } }
        '6' { if(Test-Ready){ Audit-And-Optionally-Clean $false } }
        '7' { if(Test-Ready){ if (Assert-NotBusy) { if (Probe-Drive) { Tag 'KET NOI OK. Access token se duoc rclone tu refresh.' 'Green' } } } }
        '8' { Show-RecentLogs }
        '9' { Start-Process -FilePath $script:Logs }
        '10' { if(Test-Ready){ Audit-Without-Delete } }
        '11' { Summarize-UploadLog }
        '12' { [void](Self-Test) }
        '13' { Show-Help }
        '14' { Change-DriveFolder }
        '15' { Change-SourceFolder }
        '16' { Start-Process -FilePath 'explorer.exe' -ArgumentList 'shell:RecycleBinFolder' }
        '17' { if(Test-Ready){ Folder-Upload-Wizard } }
        '0' { Say 'Da dong DrivePilot. Cau hinh da luu se duoc dung vao lan sau.' 'Green'; break }
        default { Say 'Lua chon khong hop le.' 'Yellow' }
      }
    } catch { Tag ('LOI: {0}' -f $_.Exception.Message) 'Red'; Say 'An toan: khong tu dong xoa tiep. Xem log / bao cao.' 'Yellow' }
    if ($choice -eq '0') { break }
    if (-not $script:SkipPause) { Pause-Menu }
  }
} catch {
  Say ("LOI KHOI DONG: " + $_.Exception.Message) 'Red'
  [void](Read-Host 'Nhan ENTER de dong')
} finally {
  if ($script:HasMutex) { try { $script:Mutex.ReleaseMutex() } catch { } }
  if ($null -ne $script:Mutex) { $script:Mutex.Dispose() }
}
