param(
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$StageDir,
  [Parameter(Mandatory=$true)][string]$Version,
  [Parameter(Mandatory=$true)][int]$ProcessIdToWait,
  [Parameter(Mandatory=$true)][string]$StatusFile,
  [string]$LaunchToken = '',
  [string]$HandoffFile = '',
  [switch]$ValidateOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$backup = Join-Path $StageDir 'backup'
$cancelFile = Join-Path $StageDir 'cancel-update'
$logFile = [IO.Path]::ChangeExtension($StatusFile, '.log')
$copied = New-Object 'System.Collections.Generic.List[string]'
$wasStopped = $false
$started = $null
$previousProcess = $null
$previousExitCode = $null

function Write-UpdateLog([string]$message) {
  try {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($logFile)) | Out-Null
    if ([IO.File]::Exists($logFile) -and (Get-Item -LiteralPath $logFile).Length -gt 1048576) {
      Move-Item -LiteralPath $logFile -Destination ($logFile + '.previous') -Force
    }
    $line = '{0:o} version={1} helper={2} launch={3} {4}' -f [DateTime]::UtcNow, $Version, $PID, $LaunchToken, $message
    [IO.File]::AppendAllText($logFile, $line + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false)))
  } catch { # Logging must not replace the actual update result.
  }
}

function Write-AtomicJson([string]$path, [string]$json) {
  [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
  $temporary = $path + '.' + $PID + '.tmp'
  [IO.File]::WriteAllText($temporary, $json, (New-Object System.Text.UTF8Encoding($false)))
  # A reader (including the freshly started app) can briefly hold a Windows
  # handle without FILE_SHARE_DELETE. Retry publishing instead of treating a
  # status-file sharing race as an installation failure and rolling back.
  for ($attempt = 0; $attempt -lt 40; $attempt++) {
    try {
      Move-Item -LiteralPath $temporary -Destination $path -Force
      return
    } catch {
      if ($attempt -eq 39) { throw }
      Start-Sleep -Milliseconds 25
    }
  }
}

function Write-UpdateStatus([string]$state, [string]$message) {
  Write-UpdateLog ($state + ': ' + $message)
  $json = @{
    status = $state; version = $Version; message = $message
    launchToken = $LaunchToken; helperPid = $PID
    previousProcessId = $ProcessIdToWait; previousExitCode = $previousExitCode
  } | ConvertTo-Json -Compress
  Write-AtomicJson $StatusFile $json
  if ($HandoffFile) { Write-AtomicJson $HandoffFile $json }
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

function Restart-OriginalApp {
  if ([IO.File]::Exists((Join-Path $InstallDir 'remote_send.exe'))) {
    $restored = Start-Process -FilePath (Join-Path $InstallDir 'remote_send.exe') -WorkingDirectory $InstallDir -PassThru
    Write-UpdateLog ('original-app-restarted pid=' + $restored.Id)
  }
}

try {
  Write-UpdateLog 'helper-started'
  if ($Version -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw '更新版本格式无效' }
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
  if ($files.Count -eq 0 -or $files -notcontains 'remote_send.exe') { throw '更新文件列表无效' }
  $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  Assert-OrdinaryPath $InstallDir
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
    Assert-OrdinaryPath (Join-Path $InstallDir $relative.Replace('/','\'))
  }
  if ($ValidateOnly) {
    Write-UpdateStatus 'validated' '更新包和安装目录有效；未修改程序'
    exit 0
  }
  # Hold the original process handle before acknowledging ownership. Looking
  # up only the PID after exit loses its exit code (and can observe PID reuse).
  $previousProcess = Get-Process -Id $ProcessIdToWait -ErrorAction SilentlyContinue
  if ($null -eq $previousProcess) { throw '无法确认待退出的程序，未修改文件' }
  $null = $previousProcess.Handle
  Write-UpdateStatus 'waiting' '更新助手已接管，正在等待程序退出'
  for ($attempt = 0; $attempt -lt 180; $attempt++) {
    if ([IO.File]::Exists($cancelFile)) {
      Write-UpdateStatus 'cancelled' '已取消更新，未修改程序'
      exit 0
    }
    if ($previousProcess.WaitForExit(0)) {
      $previousExitCode = $previousProcess.ExitCode
      Write-UpdateLog ('old-process-exited pid=' + $ProcessIdToWait + ' code=' + $previousExitCode)
      $wasStopped = $true
      break
    }
    Start-Sleep -Milliseconds 500
  }
  if (-not $wasStopped) { throw '程序未在规定时间内退出，未安装更新' }
  if ([IO.File]::Exists($cancelFile)) {
    Restart-OriginalApp
    Write-UpdateStatus 'cancelled' '已取消更新并恢复原程序'
    exit 0
  }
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
    $copied.Add($relative) # Also roll back a copy that partially writes then fails.
    [IO.File]::Copy($from, $to, $true)
  }
  $started = Start-Process -FilePath (Join-Path $InstallDir 'remote_send.exe') -WorkingDirectory $InstallDir -PassThru
  Write-UpdateLog ('new-app-started pid=' + $started.Id)
  Start-Sleep -Seconds 4
  $started.Refresh()
  if ($started.HasExited) { throw '新版本未能启动，正在恢复旧版本' }
  if ($null -eq $previousExitCode -or $previousExitCode -ne 0) {
    Write-UpdateStatus 'completed_with_exit_error' ('新版已安装，但旧进程异常退出，退出码：' + $previousExitCode)
  } else {
    Write-UpdateStatus 'completed' '更新已安装并启动'
  }
  # Antivirus or a locked staging file can prevent cleanup. This is not an
  # installation failure and must never roll back a healthy, running new app.
  try { [IO.Directory]::Delete($StageDir, $true) }
  catch { Write-UpdateLog ('cleanup-warning: ' + $_.Exception.Message) }
} catch {
  $failure = $_.Exception.Message
  Write-UpdateLog ('update-error: ' + $failure + ' location=' + $_.ScriptStackTrace)
  try {
    if ($null -ne $started) {
      $started.Refresh()
      if (-not $started.HasExited) {
        Stop-Process -Id $started.Id -Force
        $started.WaitForExit(5000) | Out-Null
      }
    }
    for ($i = $copied.Count - 1; $i -ge 0; $i--) {
      $relative = $copied[$i].Replace('/','\')
      $to = Join-Path $InstallDir $relative
      $previous = Join-Path $backup $relative
      if ([IO.File]::Exists($previous)) { [IO.File]::Copy($previous, $to, $true) }
      elseif ([IO.File]::Exists($to)) { [IO.File]::Delete($to) }
    }
    if ($wasStopped) { Restart-OriginalApp }
    Write-UpdateLog 'rollback-completed'
  } catch {
    $failure = "$failure；自动回滚失败，请从备份恢复：$backup"
    Write-UpdateLog ('rollback-error: ' + $_.Exception.Message)
  }
  Write-UpdateStatus 'failed' $failure
  exit 1
}
