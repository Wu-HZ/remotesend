# Windows 完整便携版与软件内更新

## 用户只需要一个完整包

Windows 线上为 `1.2.0+19`，Android 线上为 v15；当前源码准备双端 `1.2.0+22` 正式候选，发布前检查阶段不切换线上清单。v19 已由用户在实际安装目录完成 v18→v19 软件内更新验收；v22 收敛下载页链接、Android 16KB 原生页兼容、Kotlin/AGP 构建工具兼容和静态检查问题，不引入新功能，不自动替用户安装。**新安装、手动覆盖、软件内更新使用同一个完整 ZIP**，不是补丁包，也不再另行分发兼容助手。

- 新用户：[下载页](https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/index.html)（[局域网入口](https://172.16.100.250:8443/updates/remotesend/index.html)）→ 下载 Windows 完整便携版 → 解压 → 运行 `remote_send.exe`。无需先安装 RemoteSend、Python 或开发工具，不提权。
- 已有用户：设置 → 检查更新 → 确认安装并重启。自动下载可以关闭；不会自动安装。
- 原更新功能不可用：仍下载上面同一个完整 ZIP，保存工作、等待传输结束并**正常关闭程序**后覆盖解压到原目录。不要删除 `config.json`、`window_state.json`、下载等用户文件。不需要判断技术版本或另选工具。

完整包包含 EXE、所有插件 DLL、Flutter 引擎、`data/` 资源与 app-local VC++ 运行库。旧包只有开发机上的系统 VC++ 库可用时可能掩盖缺失，v18 起在 CMake 的安装步骤收集工具链的可再分发运行库，打包器和发布器强制验证，不能再用缺运行库的“能更新”替代“新电脑能用”。支持 Windows 10/11 x64；系统自带的 Windows DLL/UCRT 不复制、不修改。下载站只需内网/Tailscale 可达，不依赖 WebDAV 账号或已安装的 RemoteSend。

## 更新契约与安全

- 更新源独立于用户的 WebDAV 服务器，默认依次尝试：
  - `https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/app-update.json`
  - `https://172.16.100.250:8443/updates/remotesend/app-update.json`
- 仅连接/HTTP 错误允许换备用入口。签名、身份或格式错误立即拒绝；禁止重定向、带凭据/查询参数的 URL 和降级。MeshCentral 现有私有证书仅在以上两个主机的 8443 端口例外接受，自定义源须正常通过系统 TLS。
- 清单包含 `schemaVersion:1`、`appId:remotesend`、`platform:windows`、四段版本、固定 `url:remote_send.zip`、`sha256`、`size`、`notes`、`signature`。内置 Ed25519 公钥验证版本、平台域、文件名、大小、SHA-256 和说明，包只能来自清单同目录。下载后复验大小/哈希，再限额解包并验证 EXE FileVersion。
- 启动、重新获得焦点及每 15 分钟检查；默认后台下载并校验，前台空闲时一次提示。选择“稍后”本次不再打扰，设置中仍能手动继续。传输忙时不安装，交接期间出现新传输也取消。
- 内部 PowerShell 助手强制 UTF-8 BOM，先执行实际写盘脚本预检并确认随机 token/版本/helper PID 的接管状态，主程序才走普通原生 `WM_CLOSE` 关闭。v16 的窗口/引擎/COM 退出顺序保护继续保留。助手是程序内部实现，不是用户需要单独下载的产品。
- 助手持有原进程句柄并记录真实退出码，等待其退出后，只备份/替换包内允许的程序文件，保留配置、窗口状态、下载和未列出的用户文件，保持原 EXE 路径。不提权；失败反向回滚并重启原程序，新进程立即退出也视为失败。健康进程启动后清理失败仅记警告。
- 状态在应用支持目录 `RemoteSend/updates/update-status.json`，相邻 `.log` 记录接管、退出码、复制、启动、回滚。`completed_with_exit_error` 或非零退出码不得标成干净成功；写盘/预检失败保留应用并记录暂存目录 `launch-error.log`。
- SharedPreferences、剪贴板保险库、下载缓存元数据仍可能位于系统用户目录，不能把 config.json 便携理解为所有状态便携。移动目录不会迁移绝对下载路径。发行包绝不包含本机这些数据。

## 维护者：可重复构建同一个完整包

```sh
flutter build windows --release --target=lib/main.dart
python tools/package_windows_release.py \
  --bundle build/windows/x64/runner/Release \
  --version 1.2.0.22 \
  --output build/artifacts/RemoteSend-Windows-v1.2.0-build22.zip \
  --report build/artifacts/windows-package-report.json
python tools/create_windows_update.py \
  build/artifacts/RemoteSend-Windows-v1.2.0-build22.zip \
  --version 1.2.0.22 --notes "本版更新说明" \
  --output build/artifacts/app-update.json
```

签名私钥在仓库/打包目录以外，只用 `REMOTESEND_UPDATE_SIGNING_KEY` 传入其路径，不能复制入源码、日志或包。`cryptography` 仅发布机需要，用户不需要 Python。

打包器逐个核对所有程序文件、x64 PE 架构、EXE 版本、ZIP CRC/哈希，强制 Flutter 资源、内部更新脚本和 VC++ DLL 存在；拒绝测试 AOT、链接/重解析点及把输出放进程序目录。只收集根目录程序文件和 data，不遍历下载或用户备份，不打包配置、窗口状态、日志、签名密钥、转储或单独的修复 EXE。MSVC 库由 `InstallRequiredSystemLibraries` 从编译器的 redist 目录取得，不从 System32 拷贝。

发布仍先归档旧 ZIP/清单，再上传完整 ZIP，核对服务端完整大小/SHA-256，验证 HTTPS 返回，**签名清单最后原子切换**。固定文件 `remote_send.zip` 同时是首装下载和软件内更新载荷；`tools/windows_download_page.html` 作为同目录 `index.html`，只提供这个完整包和现有 Android APK 的直接下载，不生成另一套更新包。应用产物经 RemoteSend 实际上传完成，不发布 GitHub 产物，不自动推送代码/标签，不替用户确认安装。

## 验收

### 先确认用户实际运行的是哪一份

同一台电脑可以存在多个便携副本。现场排查必须从实际进程的完整 EXE 路径、PE FileVersion 和本次 WER 的 AppPath/时间确定安装目录；程序已经退出时，先核对近期事件及暂存文件。**不能把项目的 build/windows/.../Release、新下载目录或另一份副本当作用户实际安装。** 确认前不改动或重启它。

历史坏更新器可能已经下载/解压了新版，但执行的仍是旧客户端自己写出的助手；助手解析失败、原进程崩溃时，原目录一个文件也可能没替换。仅看到暂存 EXE 是新版不能称更新完成，也不能让用户接受一次旧版崩溃。再次点击旧按钮不会改变它自身的代码。恢复须明确授权、备份并使用同一个已签名完整包，不再发另一套用户工具。

恢复/更新完成后，必须逐项核对**实际原目录**的程序哈希、真实新进程路径/版本、持续存活、用户数据保留及恢复后新的 WER 记录。CLI 的 handoff-ready、旧目录之外的新进程或隔离测试报告都不是当前安装已修复的证据。

### 分层回归

必须分别覆盖：

1. **新用户**：空目录、无 config/历史/凭据，解压同一个完整包，真实完整 RemoteSend UI 打开，安全默认配置自动创建；记录运行进程实际从包内加载 VC++ DLL，不能让开发机 System32 中的运行库掩盖遗漏。
2. **已有用户**：真实界面点击“安装并重启”，使用生产更新服务、HTTPS、Ed25519、下载/解包/助手，原进程真实退出码 0，新进程存活、文件匹配、配置/窗口/下载保留，正常 WER 下无 Application Error。
3. **旧安装恢复**：普通 WM_CLOSE 能真实退出而非 TerminateProcess(0) 伪造干净结束；已经停止的安装也能用相同完整包覆盖并保留用户数据。维护用 `tools/repair_legacy_windows_update.py` 只用于隔离回归/诊断，不再作为用户分发包。
4. 取消、预检/启动失败、传输竞态、文件占用、部分复制回滚、状态读锁和暂存清理失败均有回归。仅 ValidateOnly 或最终新版启动不能当完整验收。

旧客户端的软件内升级测试还必须使用该客户端原来的隔离 AOT/退出实现，不能只把新版驱动塞进旧 EXE，再宣称验证了原来的更新代码。若历史版本没有安全的原代码隔离构建，应明确证据边界，保留现场直接证据，不能把其他版本的通过结果套用到它。

`test/fixtures/windows_update_app_driver.dart` 运行真实生产 RemoteSendApp，仅隔离 SharedPreferences/保险库/正文/网络信任；`tools/test_windows_update_e2e.py` 使用真实发布程序与插件，临时测试密钥和独立 HTTPS e2e 源，点击真实渲染按钮，不直接调用 install()/onPressed。同步引擎/WebSocket/原生通道活动场景也须通过。测试不得碰用户当前安装。测试后恢复 build-dir，**以 lib/main.dart 显式重建正式包**，打包器/发布器拒绝测试驱动。

## 参考与取舍

本轮实际审阅 [SumatraPDF UpdateCheck.cpp](https://github.com/sumatrapdfreader/sumatrapdf/blob/master/src/UpdateCheck.cpp) 的“先验证/成功交接才退出”和便携分发流程，以及 [Velopack UpdateManager.cs](https://github.com/velopack/velopack/blob/develop/src/lib-csharp/UpdateManager.cs) 的 `WaitExitThenApplyUpdates` 和大小/哈希验证。只借鉴流程，不复制其源码，不引入其安装框架，也不照搬 Sumatra 的 ExitProcess 到 Flutter。

RemoteSend 保持一个完整便携包 + 一次程序内确认；修复退出顺序和完整性，不继续往用户面前叠加迁移产品。运行库安装参考 [CMake InstallRequiredSystemLibraries](https://cmake.org/cmake/help/latest/module/InstallRequiredSystemLibraries.html)。
