param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Version
)
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^\d+\.\d+\.\d+\.\d+$') {
  throw 'Expected a four-segment numeric Windows version.'
}
$expectedFileVersion = $Version -replace '^(\d+\.\d+\.\d+)\.(\d+)$','$1+$2'
$actual = [Diagnostics.FileVersionInfo]::GetVersionInfo($Exe).FileVersion
if ($actual -ne $expectedFileVersion) {
  throw 'The Windows executable version does not match the signed manifest version.'
}
