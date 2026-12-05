$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
[Windows.Forms.Application]::EnableVisualStyles()
$title='RemoteSend 更新助手'
$progress=$null
try {
  $package=Join-Path $PSScriptRoot 'remote_send.zip'
  $manifest=Join-Path $PSScriptRoot 'app-update.json'
  $repair=Join-Path $PSScriptRoot 'RemoteSendUpdateRepair.exe'
  foreach($file in @($package,$manifest,$repair)) { if(-not [IO.File]::Exists($file)) { throw '更新文件不完整，请重新取得完整更新包。' } }
  $running=@(Get-Process remote_send -ErrorAction SilentlyContinue | Where-Object {$_.Path})
  if($running.Count -eq 1) {
    $install=[IO.Path]::GetDirectoryName($running[0].Path)
  } else {
    $browser=New-Object Windows.Forms.FolderBrowserDialog
    $browser.Description='选择原 RemoteSend 软件目录（包含 remote_send.exe）'
    if($browser.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { exit 0 }
    $install=$browser.SelectedPath
  }
  $selected=Join-Path $install 'remote_send.exe'
  if(-not [IO.File]::Exists($selected)) { throw '所选目录没有 remote_send.exe。' }
  $version=[Diagnostics.FileVersionInfo]::GetVersionInfo($selected)
  $build=$version.FilePrivatePart
  if($version.FileMajorPart -ne 1 -or $version.FileMinorPart -ne 2 -or $version.FileBuildPart -ne 0 -or $build -lt 1) { throw '所选程序不是受支持的 RemoteSend 安装。' }
  if($build -ge 16) {
    [Windows.Forms.MessageBox]::Show('此安装已具有修复后的更新器。请在软件中检查更新；兼容模式不会关闭或替换它。',$title) | Out-Null
    exit 0
  }
  $target=@($running | Where-Object {[IO.Path]::GetFullPath($_.Path) -eq [IO.Path]::GetFullPath($selected)})
  if($target.Count -gt 1) { throw '此目录有多个运行实例，请先保存工作并只保留一个实例。' }
  $question="将校验官方签名更新，备份原程序和配置，保留下载文件，然后安装并重新启动。`r`n`r`n如果旧程序正在运行，将由独立助手关闭，不再调用有缺陷的旧退出流程。`r`n`r`n请确认：工作已保存，所有传输已结束。现在继续？"
  $answer=[Windows.Forms.MessageBox]::Show($question,$title,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
  if($answer -ne [Windows.Forms.DialogResult]::Yes) { exit 0 }
  $temporary=Join-Path $env:LOCALAPPDATA ('RemoteSend\repair-ui\'+[Guid]::NewGuid().ToString('N'))
  [IO.Directory]::CreateDirectory($temporary) | Out-Null
  $out=Join-Path $temporary 'result.json';$err=Join-Path $temporary 'error.log'
  $arguments=@('--package',('"'+$package+'"'),'--manifest',('"'+$manifest+'"'),'--install-dir',('"'+$install+'"'),'--confirm-idle-close')
  if($target.Count -eq 1) { $arguments+=@('--pid',[string]$target[0].Id) } else { $arguments+='--offline' }
  $progress=New-Object Windows.Forms.Form
  $progress.Text=$title;$progress.Width=440;$progress.Height=130;$progress.StartPosition='CenterScreen';$progress.UseWaitCursor=$true
  $label=New-Object Windows.Forms.Label;$label.Left=20;$label.Top=20;$label.Width=390;$label.Height=50;$label.Text='正在校验签名、备份并安装，请稍候……'
  $progress.Controls.Add($label);$progress.Show();[Windows.Forms.Application]::DoEvents()
  $process=Start-Process -FilePath $repair -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
  while(-not $process.WaitForExit(100)) { [Windows.Forms.Application]::DoEvents() }
  if($process.ExitCode -ne 0) { throw ('更新未执行或失败。'+[IO.File]::ReadAllText($err,[Text.Encoding]::UTF8)) }
  $result=[IO.File]::ReadAllText($out,[Text.Encoding]::UTF8) | ConvertFrom-Json
  if($result.status -eq 'handoff-ready') {
    $status=Join-Path $result.recoveryDirectory 'update-status.json'
    $limit=[DateTime]::UtcNow.AddSeconds(90)
    do {
      [Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 100
      if([IO.File]::Exists($status)) {
        try { $state=[IO.File]::ReadAllText($status,[Text.Encoding]::UTF8)|ConvertFrom-Json } catch { $state=$null }
        if($null -ne $state -and $state.status -in @('completed','completed_with_exit_error','failed','cancelled')) { break }
      }
    } while([DateTime]::UtcNow -lt $limit)
    if($null -eq $state -or $state.status -ne 'completed' -or $state.previousExitCode -ne 0) { throw ('安装未能确认正常完成，请保留诊断目录：'+$result.recoveryDirectory) }
  } elseif($result.status -ne 'completed') { throw '安装未能确认正常完成。' }
  $progress.Close();$progress=$null
  [Windows.Forms.MessageBox]::Show('更新完成，软件已重新启动。原配置和下载文件已保留。',$title) | Out-Null
} catch {
  if($null -ne $progress) { $progress.Close() }
  [Windows.Forms.MessageBox]::Show($_.Exception.Message,$title,[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Error) | Out-Null
  exit 1
}
