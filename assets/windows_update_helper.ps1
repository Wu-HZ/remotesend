param(
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$StageDir,
  [Parameter(Mandatory=$true)][string]$Version,
  [Parameter(Mandatory=$true)][int]$ProcessIdToWait,
  [Parameter(Mandatory=$true)][string]$StatusFile,
  [switch]$ValidateOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$backup = Join-Path $StageDir 'backup'
$copied = New-Object 'System.Collections.Generic.List[string]'
$wasStopped = $false

function Write-UpdateStatus([string]$state, [string]$message) {
  $statusDir = [IO.Path]::GetDirectoryName($StatusFile)
  [IO.Directory]::CreateDirectory($statusDir) | Out-Null
  $json = @{ status = $state; version = $Version; message = $message } | ConvertTo-Json -Compress
  [IO.File]::WriteAllText($StatusFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Assert-OrdinaryPath([string]$path) {
  $current = $path
  while ($current) {
    if ([IO.File]::Exists($current) -or [IO.Directory]::Exists($current)) {
      if (([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw '符号链接或重解析点不允许作为更新目标'
      }
    }
    $parent = [IO.Path]::GetDirectoryName($current)
    if ($parent -eq $current) { break }
    $current = $parent
  }
}

try {
  if (-not [IO.Directory]::Exists($InstallDir) -or -not [IO.Directory]::Exists($StageDir)) {
    throw '安装目录或已下载的更新不存在'
  }
  $source = Join-Path $StageDir 'app'
  $exe = Join-Path $source 'remote_send.exe'
  if (-not [IO.File]::Exists($exe)) { throw '更新包缺少 remote_send.exe' }
  $expectedFileVersion = $Version -replace '^(\d+\.\d+\.\d+)\.(\d+)$','$1+$2'
  if ([Diagnostics.FileVersionInfo]::GetVersionInfo($exe).FileVersion -ne $expectedFileVersion) {
    throw '更新包内的程序版本与清单不一致'
  }
  [string[]]$files = Get-Content -LiteralPath (Join-Path $StageDir 'files.json') -Raw | ConvertFrom-Json
  if ($files.Count -eq 0 -or $files -notcontains 'remote_send.exe') {
    throw '更新文件列表无效'
  }
  $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  foreach ($relative in $files) {
    if ($relative -isnot [string] -or -not $seen.Add($relative) -or
        $relative.StartsWith('/') -or $relative.Contains('\') -or
        $relative.Contains(':') -or $relative.Split('/') -contains '..' -or
        ($relative -notmatch '^data/' -and $relative -ne 'remote_send.exe' -and
         $relative -ne 'native_assets.json' -and $relative -notmatch '^[^/]+\.dll$')) {
      throw '更新文件列表含非法路径'
    }
    if (-not [IO.File]::Exists((Join-Path $source $relative.Replace('/','\')))) {
      throw '已解压的更新文件不完整'
    }
  }
  Assert-OrdinaryPath $InstallDir
  if ($ValidateOnly) {
    Write-UpdateStatus 'validated' '更新包和安装目录有效；未修改程序'
    exit 0
  }
  Write-UpdateStatus 'waiting' '正在等待程序退出'
  for ($attempt = 0; $attempt -lt 180; $attempt++) {
    if (-not (Get-Process -Id $ProcessIdToWait -ErrorAction SilentlyContinue)) {
      $wasStopped = $true
      break
    }
    Start-Sleep -Milliseconds 500
  }
  if (-not $wasStopped) { throw '程序未在规定时间内退出，未安装更新' }
  # Avoid modifying an installation still in use by another RemoteSend instance.
  foreach ($process in @(Get-CimInstance Win32_Process -Filter "name='remote_send.exe'")) {
    if ($process.ExecutablePath -and [IO.Path]::GetFullPath($process.ExecutablePath) -eq
        [IO.Path]::GetFullPath((Join-Path $InstallDir 'remote_send.exe'))) {
      throw '另一个 RemoteSend 实例仍在运行，未安装更新'
    }
  }
  [IO.Directory]::CreateDirectory($backup) | Out-Null
  foreach ($relative in $files) {
    $windowsPath = $relative.Replace('/','\')
    $target = Join-Path $InstallDir $windowsPath
    Assert-OrdinaryPath $target
    if ([IO.File]::Exists($target)) {
      $previous = Join-Path $backup $windowsPath
      [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($previous)) | Out-Null
      [IO.File]::Copy($target, $previous, $true)
    }
  }
  Write-UpdateStatus 'installing' '正在替换程序文件'
  foreach ($relative in $files) {
    $windowsPath = $relative.Replace('/','\')
    $from = Join-Path $source $windowsPath
    $to = Join-Path $InstallDir $windowsPath
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)) | Out-Null
    [IO.File]::Copy($from, $to, $true)
    $copied.Add($relative)
  }
  $started = Start-Process -FilePath (Join-Path $InstallDir 'remote_send.exe') -WorkingDirectory $InstallDir -PassThru
  Start-Sleep -Seconds 4
  $started.Refresh()
  if ($started.HasExited) { throw '新版本未能启动，已恢复旧版本' }
  Write-UpdateStatus 'completed' '更新已安装并启动'
  [IO.Directory]::Delete($StageDir, $true)
} catch {
  $failure = $_.Exception.Message
  try {
    for ($i = $copied.Count - 1; $i -ge 0; $i--) {
      $relative = $copied[$i].Replace('/','\')
      $to = Join-Path $InstallDir $relative
      $previous = Join-Path $backup $relative
      if ([IO.File]::Exists($previous)) {
        [IO.File]::Copy($previous, $to, $true)
      } elseif ([IO.File]::Exists($to)) {
        [IO.File]::Delete($to)
      }
    }
    if ($wasStopped -and [IO.File]::Exists((Join-Path $InstallDir 'remote_send.exe'))) {
      Start-Process -FilePath (Join-Path $InstallDir 'remote_send.exe') -WorkingDirectory $InstallDir | Out-Null
    }
  } catch {
    $failure = "$failure；自动回滚失败，请从备份恢复：$backup"
  }
  Write-UpdateStatus 'failed' $failure
  exit 1
}
