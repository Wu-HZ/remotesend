# Windows ZIP 软件内更新

RemoteSend **只更新现有 Windows ZIP**，不引入安装版、提权或 GitHub Releases。Windows 当前为 `1.2.0+17`，Android 保持 v15。v17 以完整应用界面更新验收为标准：真实按钮确认、旧进程正常退出、新进程启动、无 Windows 崩溃提示，并保留配置、窗口状态及下载。不能用“新版最终启动”替代这组标准。

v16 已修正原生窗口／Flutter 引擎／COM 的销毁顺序；v17 进一步固定父进程句柄并记录其退出码。旧进程异常退出会明确显示更新异常，不再标成无异常成功。**1.2.0 build 15 及以前的安装不要再使用有缺陷的旧安装按钮**，改用下文的兼容更新助手；它自动识别版本，在确认保存工作且传输空闲后独立迁移，不要求用户接受一次崩溃。旧包和签名清单继续保存在 MeshCentral `archive/`。

## 客户端

- 只读取与用户配置的 WebDAV 文件服务器**无关**的 HTTPS 清单，默认依次尝试 `https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/app-update.json` 和 `https://172.16.100.250:8443/updates/remotesend/app-update.json`。只有连接或 HTTP 错误才尝试下一地址；签名、身份或格式无效时直接拒绝。默认 MeshCentral 私有证书仅在上述两台主机的 8443 端口例外接受；自定义地址必须正常通过系统 TLS 验证。设置页可以指定单个 HTTPS 清单来源或恢复默认。
- 清单必须含 `schemaVersion: 1`、`appId: "remotesend"`、`platform: "windows"`、`version: "1.2.0.17"`、`url: "remote_send.zip"`、`sha256`、`size`、`notes` 与 `signature`。内置 Ed25519 公钥验证清单的版本、ZIP 名、哈希、大小及说明文字；**只接受与清单同目录的 `remote_send.zip`**，禁止重定向和降级。下载后复验大小及 SHA-256，限流解包，只允许程序目录中的 EXE、DLL、`native_assets.json` 和 `data/` 文件。
- 启动、窗口重新获得焦点或运行每 15 分钟检查一次；也可手动检查。自动检查不打断已经准备好安装的包。默认自动在后台下载并校验新版本 ZIP（设置页可关闭自动下载，失败后保留手动重试入口）；当前台空闲且文件队列无等待中/正在传输的任务时，弹出一次明确的安装确认。选择“稍后”本次运行不再打扰，可到设置页手动安装，重新启动后仍会提醒。只有用户确认且传输仍为空闲时，才会启动外部 PowerShell 更新进程。v14 写盘脚本强制带 UTF-8 BOM，先用同一个文件执行只读预检，再通过隐藏的 Windows 启动引导创建独立助手；主程序只有收到匹配随机 launchToken、版本及 helper PID 的 waiting 确认才退出。预检、启动或接管失败时保留主程序，提示错误，不把“已创建进程”等同于“可以退出”。交接期间新来的传输或窗口关闭失败会取消等待中的助手。不会静默安装或自动重启。
- 更新进程等待原程序退出，验证 ZIP 内 `remote_send.exe` 的 Windows FileVersion 与签名清单版本一致；只备份/替换 ZIP 明确列出的程序文件。保留安装目录中的 `config.json`、`window_state.json`、`Downloads/` 及任何未列出的用户文件。保持 exe 路径不变；替换失败时反向恢复所修改文件并尝试重启旧版本。更新状态写到系统应用支持目录，供下一次启动显示。相邻的 `update-status.log` 记录接管、旧进程退出码、替换、启动、回滚及清理异常；暂存目录的 `launch-error.log` 记录主程序的启动／预检失败。状态中的 `previousExitCode` 应为 0；非零或无法观察的旧进程退出不能作为正常完成，新客户端会把 `completed_with_exit_error` 显示为异常。成功更新后的暂存清理失败只记警告，不会回滚正在正常运行的新版本。
- 安装前会先探测目标目录是否可写，不可写时保持应用运行并提示手动更新。之后若文件被占用、存在重解析点或另一个进程仍在使用程序，更新进程会中止/回滚而不提权；这时应关闭程序或从可信源手工更新。安装结果如果晚于新/旧应用重启写入，客户端仍会在后台轮询并显示最终结果。非便携模式的 SharedPreferences、下载缓存元数据等仍处于系统用户目录；**不要把仅有 config.json 便携解读为所有应用状态均已便携化**。切换关闭便携模式时，如无法删除旧 config.json，会报告失败，因为它下次启动仍会优先于系统配置。移动程序目录不会自动迁移已下载文件，原有绝对路径缓存可能失效。

## 旧安装的兼容迁移

提供单独的兼容更新包，内含已签名的 `remote_send.zip`、`app-update.json`、无需安装 Python 的 `RemoteSendUpdateRepair.exe` 和图形入口 `开始更新.cmd`。入口自动发现运行中的安装或提示选择原目录，不要求用户分辨技术版本。

- 先验 Ed25519 签名、完整大小／SHA-256、ZIP 路径、EXE 版本及目标进程完整路径；先备份程序与配置，再由签名包内的独立助手接管。
- 只有用户明确确认“工作已保存、传输已空闲”后，才通过固定 Win32 句柄受控关闭已知旧版进程，退出码为 0，不执行有缺陷的原生析构。无 DLL 注入、不改 WER、不提权，也不按进程名批量结束。
- 程序未运行时支持离线校验／备份／替换／启动；GUI 等到最终 `completed` 且退出码为 0 才报告成功。CLI 的 `handoff-ready` 只是交接，不等于安装完成。
- build 16 及以上拒绝兼容强制关闭，应使用正常的软件内确认。出错保留 `%LOCALAPPDATA%/RemoteSend/recovery/` 下的备份与日志。

维护者也可使用 `tools/repair_legacy_windows_update.py`（需要 Python + cryptography）：运行中显式传 `--pid`，已停止传 `--offline`，均须 `--confirm-idle-close`。默认只信任内置生产公钥，CLI 不提供替换信任密钥的选项。

## 发布流程（仅有授权的维护者）

1. 把 `pubspec.yaml` 递增 build number，运行 Flutter/Android 测试并构建 Windows Release；打 ZIP 时使用 `build/windows/x64/runner/Release` 的**全部原生输出**（含 `data/`），不包含 `config.json`、`window_state.json`、`Downloads/`、临时文件或本机令牌。逐项比对 ZIP 与 Release 的程序文件。若需交付 APK，按项目的 RemoteSend 上传规则另行构建并上传。
2. 用已验证的 ZIP 本机生成清单。需要 Python `cryptography`（安装于**发布机**，不随 App 打包）；Ed25519 PEM 私钥只能位于仓库及打包目录以外，应备份到受保护的位置并限制读取权限，**不写进源代码、日志或构建命令正文**。通过环境变量 `REMOTESEND_UPDATE_SIGNING_KEY` 或 `--key` 传入**路径**：

   ```sh
   python tools/create_windows_update.py build/artifacts/RemoteSend-Windows-v1.2.0-build17.zip --version 1.2.0.17 --notes "本版更新说明" --output build/artifacts/app-update.json
   ```

   发布器检查 ZIP 文件名、路径、安全目录、CRC 和 EXE 的真实 Windows FileVersion，再对版本、哈希、大小和说明签名；版本不一致不能发布。**签名私钥丢失时不能再发布可供旧客户端验证的更新**，必须单独进行可信新版本的人工分发。
3. 将 ZIP 以固定文件名 `remote_send.zip` 上传到 MeshCentral 两个入口映射的 `/updates/remotesend/`，在服务端逐字节核对 SHA-256 及文件大小，保证两个入口返回相同内容。再临时上传清单并本机验证签名、URL 及下载哈希，最后以原子重命名更新 `app-update.json`；**清单始终最后发布**。不要让客户端在旧清单指向新 ZIP 时直接执行安装（哈希不一致会拒绝，但会暂时无法更新）。如果发布两个入口不能原子切换，应先确认正在运行的老版本的兼容性，选择合适的维护窗口。
4. 在便携与非便携目录上验收安装、回滚、配置保留；检查无本机用户数据流入发行 ZIP。应用包通过 RemoteSend 分发，本工具不负责自动上传 MeshCentral，**未经明确批准不推送代码、不创建标签或公开新的更新清单**。

清单签名规范见 `lib/services/windows_update_manifest.dart` 的 `signedMessage` 和发布器的 `signature_message`；以 `test/fixtures/windows_update_signed_manifest.json` 验证两者的互通。测试命令：`flutter test test/windows_update_manifest_test.dart test/windows_update_service_test.dart test/windows_update_installer_test.dart test/windows_update_provider_test.dart`。PowerShell 可以用 `-ValidateOnly` 只检查 staging 文件及目标目录，不会触碰原安装；但它不能代替实际交接测试。`test/windows_update_handoff_test.dart` 在隔离的中文／空格／引号路径下编译无联网、无用户配置访问的 PE 替身，实际执行写盘助手、隐藏引导、PID 退出、安装／取消／失败回滚／重启和清理占用测试，不使用用户真实安装目录。不要对用户实际目录使用脚本实验。

### 原生退出回归（真实 Flutter runner）

助手的 PE 替身只能验证安装／回滚，不能验证原 Flutter 进程的销毁。另以 `test/fixtures/windows_exit_probe.dart` 为显式入口，在独立构建目录构建真实 Windows Release，再用 `python tools/test_windows_exit.py --bundle <该目录的 runner/Release> --runs 3` 验证 `destroy`、`close` 和关闭前原生通道轮询。工具只复制程序文件到临时目录，不加载用户配置、上传 API、剪贴板正文或同步保险库，且会拒绝没有探针标识的生产 AOT；默认只对测试子进程抑制崩溃弹框，`--report-errors` 可在修复后开启正常 WER 验证。旧路径实测 `destroy` 返回 `0xc000041d`，修复后 16 次真实退出均返回 0，其中 4 次开启正常 WER，无新增错误事件。

### 完整界面更新验收

以 `test/fixtures/windows_update_app_driver.dart` 为测试入口，运行完整的生产 `RemoteSendApp`、真实更新提示和更新 provider。只隔离 SharedPreferences／配置路径／同步保险库与网络测试信任；剪贴板正文为合成常量，实际控制器、同步引擎、本机 WebSocket 和原生通道轮询保持活动，不读取真实用户剪贴板。HTTPS、Ed25519、下载和哈希校验都由生产 Dart 客户端执行；受限测试网络使用只允许目标 MeshCentral 的本机 CONNECT 隧道，不模拟 TLS 或更新包。

`tools/test_windows_update_e2e.py` 使用真实发布 v16/v15 的 EXE、插件和资产，测试驱动仅替换 AOT 以隔离存储。通过真实渲染按钮坐标发送 Flutter HWND 指针事件，**不直接调用 install() 或 onPressed**，执行 v16→v17 的完整界面更新；再验证 v15 运行中受控迁移和已停止的离线迁移。三条路径均检查退出码 0、最终新版本、文件哈希、配置／窗口状态／下载保留，以及正常 WER 下没有 Application Error。

测试后恢复原 `build-dir`；**发行包必须以 `--target=lib/main.dart` 重新构建**，不得打包探针／驱动构建目录。发布器和正式迁移工具拒绝生产密钥签名的测试驱动 AOT。
