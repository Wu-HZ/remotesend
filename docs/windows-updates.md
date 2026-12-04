# Windows ZIP 软件内更新

RemoteSend **只更新现有 Windows ZIP**，不引入安装版、提权或 GitHub Releases。Android 更新不受此功能影响。已发布 Windows ZIP `1.2.0+16`，线上签名清单版本为 `1.2.0.16`；旧 v9、v10、v13、v14、v15 ZIP 与清单已在 MeshCentral 的 `archive/` 中保留。v16 修复更新或关闭时旧 Flutter 进程显示“已停止工作”的原生销毁顺序：退出消息循环后先销毁派生窗口与引擎，再释放 COM，销毁时先清空控制器并注销桥接回调，避免半析构状态下重入。**从 v14／v15 首次升级到 v16 时，旧进程仍使用旧退出代码，可能再报错一次，但更新助手仍能完成替换；修复从已安装的 v16 起生效。**Android 保持 v15。v15 是双端最小更新验收版；v14 修复 Windows PowerShell 5.1 更新脚本的 UTF-8 BOM 丢失、脱离进程启动及未确认接管就退出的问题。v13 的剪贴板开关修复也已包含；旧版已经关闭的记录需升级后手动开启一次，不擅自恢复可能是用户主动关闭的状态。

**v13 及以前的 Windows 版本需手工修复一次**：旧版写出的更新助手可能在执行前就解析／启动失败，不能依赖旧版“安装并重启”按钮安装本次修复。请从 RemoteSend 文件页取得 v14 或更高版本的 ZIP，退出软件后只替换程序文件，保留原目录的 `config.json`、`window_state.json`、下载及其他用户文件；之后的更新才能由修好的客户端交接。失败现场原程序通常未被替换，重新启动原 EXE 仍可使用。首次使用本功能的用户仍需手工取得包含更新器的 ZIP；老版本在无法访问更新源时，设置页会报告清单不可用，不影响文件传输。

## 客户端

- 只读取与用户配置的 WebDAV 文件服务器**无关**的 HTTPS 清单，默认依次尝试 `https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/app-update.json` 和 `https://172.16.100.250:8443/updates/remotesend/app-update.json`。只有连接或 HTTP 错误才尝试下一地址；签名、身份或格式无效时直接拒绝。默认 MeshCentral 私有证书仅在上述两台主机的 8443 端口例外接受；自定义地址必须正常通过系统 TLS 验证。设置页可以指定单个 HTTPS 清单来源或恢复默认。
- 清单必须含 `schemaVersion: 1`、`appId: "remotesend"`、`platform: "windows"`、`version: "1.2.0.16"`、`url: "remote_send.zip"`、`sha256`、`size`、`notes` 与 `signature`。内置 Ed25519 公钥验证清单的版本、ZIP 名、哈希、大小及说明文字；**只接受与清单同目录的 `remote_send.zip`**，禁止重定向和降级。下载后复验大小及 SHA-256，限流解包，只允许程序目录中的 EXE、DLL、`native_assets.json` 和 `data/` 文件。
- 启动、窗口重新获得焦点或运行每 15 分钟检查一次；也可手动检查。自动检查不打断已经准备好安装的包。默认自动在后台下载并校验新版本 ZIP（设置页可关闭自动下载，失败后保留手动重试入口）；当前台空闲且文件队列无等待中/正在传输的任务时，弹出一次明确的安装确认。选择“稍后”本次运行不再打扰，可到设置页手动安装，重新启动后仍会提醒。只有用户确认且传输仍为空闲时，才会启动外部 PowerShell 更新进程。v14 写盘脚本强制带 UTF-8 BOM，先用同一个文件执行只读预检，再通过隐藏的 Windows 启动引导创建独立助手；主程序只有收到匹配随机 launchToken、版本及 helper PID 的 waiting 确认才退出。预检、启动或接管失败时保留主程序，提示错误，不把“已创建进程”等同于“可以退出”。交接期间新来的传输或窗口关闭失败会取消等待中的助手。不会静默安装或自动重启。
- 更新进程等待原程序退出，验证 ZIP 内 `remote_send.exe` 的 Windows FileVersion 与签名清单版本一致；只备份/替换 ZIP 明确列出的程序文件。保留安装目录中的 `config.json`、`window_state.json`、`Downloads/` 及任何未列出的用户文件。保持 exe 路径不变；替换失败时反向恢复所修改文件并尝试重启旧版本。更新状态写到系统应用支持目录，供下一次启动显示。相邻的 `update-status.log` 记录接管、替换、启动、回滚及清理异常；暂存目录的 `launch-error.log` 记录主程序的启动／预检失败。成功更新后的暂存清理失败只记警告，不会回滚正在正常运行的新版本。
- 安装前会先探测目标目录是否可写，不可写时保持应用运行并提示手动更新。之后若文件被占用、存在重解析点或另一个进程仍在使用程序，更新进程会中止/回滚而不提权；这时应关闭程序或从可信源手工更新。安装结果如果晚于新/旧应用重启写入，客户端仍会在后台轮询并显示最终结果。非便携模式的 SharedPreferences、下载缓存元数据等仍处于系统用户目录；**不要把仅有 config.json 便携解读为所有应用状态均已便携化**。切换关闭便携模式时，如无法删除旧 config.json，会报告失败，因为它下次启动仍会优先于系统配置。移动程序目录不会自动迁移已下载文件，原有绝对路径缓存可能失效。

## 发布流程（仅有授权的维护者）

1. 把 `pubspec.yaml` 递增 build number，运行 Flutter/Android 测试并构建 Windows Release；打 ZIP 时使用 `build/windows/x64/runner/Release` 的**全部原生输出**（含 `data/`），不包含 `config.json`、`window_state.json`、`Downloads/`、临时文件或本机令牌。逐项比对 ZIP 与 Release 的程序文件。若需交付 APK，按项目的 RemoteSend 上传规则另行构建并上传。
2. 用已验证的 ZIP 本机生成清单。需要 Python `cryptography`（安装于**发布机**，不随 App 打包）；Ed25519 PEM 私钥只能位于仓库及打包目录以外，应备份到受保护的位置并限制读取权限，**不写进源代码、日志或构建命令正文**。通过环境变量 `REMOTESEND_UPDATE_SIGNING_KEY` 或 `--key` 传入**路径**：

   ```sh
   python tools/create_windows_update.py build/artifacts/RemoteSend-Windows-v1.2.0-build16.zip --version 1.2.0.16 --notes "本版更新说明" --output build/artifacts/app-update.json
   ```

   发布器检查 ZIP 文件名、路径、安全目录、CRC 和 EXE 的真实 Windows FileVersion，再对版本、哈希、大小和说明签名；版本不一致不能发布。**签名私钥丢失时不能再发布可供旧客户端验证的更新**，必须单独进行可信新版本的人工分发。
3. 将 ZIP 以固定文件名 `remote_send.zip` 上传到 MeshCentral 两个入口映射的 `/updates/remotesend/`，在服务端逐字节核对 SHA-256 及文件大小，保证两个入口返回相同内容。再临时上传清单并本机验证签名、URL 及下载哈希，最后以原子重命名更新 `app-update.json`；**清单始终最后发布**。不要让客户端在旧清单指向新 ZIP 时直接执行安装（哈希不一致会拒绝，但会暂时无法更新）。如果发布两个入口不能原子切换，应先确认正在运行的老版本的兼容性，选择合适的维护窗口。
4. 在便携与非便携目录上验收安装、回滚、配置保留；检查无本机用户数据流入发行 ZIP。应用包通过 RemoteSend 分发，本工具不负责自动上传 MeshCentral，**未经明确批准不推送代码、不创建标签或公开新的更新清单**。

清单签名规范见 `lib/services/windows_update_manifest.dart` 的 `signedMessage` 和发布器的 `signature_message`；以 `test/fixtures/windows_update_signed_manifest.json` 验证两者的互通。测试命令：`flutter test test/windows_update_manifest_test.dart test/windows_update_service_test.dart test/windows_update_installer_test.dart test/windows_update_provider_test.dart`。PowerShell 可以用 `-ValidateOnly` 只检查 staging 文件及目标目录，不会触碰原安装；但它不能代替实际交接测试。`test/windows_update_handoff_test.dart` 在隔离的中文／空格／引号路径下编译无联网、无用户配置访问的 PE 替身，实际执行写盘助手、隐藏引导、PID 退出、安装／取消／失败回滚／重启和清理占用测试，不使用用户真实安装目录。不要对用户实际目录使用脚本实验。

### 原生退出回归（真实 Flutter runner）

助手的 PE 替身只能验证安装／回滚，不能验证原 Flutter 进程的销毁。另以 `test/fixtures/windows_exit_probe.dart` 为显式入口，在独立构建目录构建真实 Windows Release，再用 `python tools/test_windows_exit.py --bundle <该目录的 runner/Release> --runs 3` 验证 `destroy`、`close` 和关闭前原生通道轮询。工具只复制程序文件到临时目录，不加载用户配置、上传 API、剪贴板正文或同步保险库，且会拒绝没有探针标识的生产 AOT；默认只对测试子进程抑制崩溃弹框，`--report-errors` 可在修复后开启正常 WER 验证。旧路径实测 `destroy` 返回 `0xc000041d`，修复后 16 次真实退出均返回 0，其中 4 次开启正常 WER，无新增错误事件。

测试后恢复原 `build-dir`；**发行包必须以 `--target=lib/main.dart` 重新构建**，不得打包探针构建目录。发布器会拒绝包含探针标识的 AOT。
