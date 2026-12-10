# Offline parser check. NO rclone, NO Google Drive, NO deletion.
$ErrorActionPreference = 'Stop'
$scripts = @('DrivePilot.ps1', 'Setup-DrivePilot.ps1', 'Check-DrivePilot-Syntax.ps1')
foreach ($scriptName in $scripts) {
  $path = Join-Path $PSScriptRoot $scriptName
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
  $tokens = $null
  $errors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
  if ($errors.Count -gt 0) {
    foreach ($e in $errors) { Write-Host ("PARSE ERROR [{0}] line {1}: {2}" -f $scriptName, $e.Extent.StartLineNumber, $e.Message) -ForegroundColor Red }
    exit 1
  }
}
Write-Host ('PASS: PowerShell syntax parse passed ({0}). This is NOT a live integration test.' -f ($scripts -join ', ')) -ForegroundColor Green
exit 0
