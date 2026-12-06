# build 22 双端发布前检查

## 结论

**发布就绪结论已撤回：后续功能/业务逻辑审查复现了数据丢失、上传串服务器和队列收尾等 P1 问题，build 22 暂不应直接正式发布。** 详见 [功能审查报告](../reviews/functional-audit-build22.md)。以下仍保留真实的构建/签名/安装等工程检查记录，但这些通过不等于功能完整或所有异常分支正确。

- 程序构建来源：`c62d883`；主版本 `1.2.0`，构建号 `22`。
- 用户已确认手机候选安装成功、显示版本 22、原服务器配置与文件保留、文本和文件基本收发正常。
- 手机证据是用户手动确认，不是 ADB/自动化结果。用户选择直接安装 APK；**Android 软件内自动检查→下载→提示→系统安装全链路未做真机验收**，不能与手动覆盖安装混称。
- 未执行正式发布：线上仍为 Windows `1.2.0.19`、Android `1.2.0.15`；用户正在运行的 Windows 未被关闭、替换或重启。未推送代码/标签。

上述功能缺陷现已在 `1.2.0+23` 源码中修复，详见 [逐项修复记录](../reviews/functional-fixes-build23.md)。原候选 22 字节未修改，本记录中的工程验收不能套用于尚未构建的 23 包。

## 通过项

| 检查 | 结果 |
| --- | --- |
| Flutter 全量测试 | 377 项通过 |
| Python 发布/打包/下载页/恢复等工具测试 | 50 项通过 |
| Windows Rust 原生测试 | 5 项通过，包含 OLE 懒读取回归 |
| Android JVM 原生测试 | 20 项通过 |
| Android Release Lint | 通过，无 Kotlin 元数据不匹配诊断 |
| Dart 分析 | 0 错误、0 警告；28 项旧 API 弃用 info，非本轮阻断项 |
| Windows 真实完整 UI 验收 | 空白首启、原 v19 客户端按钮更新到 v22、旧版正常关闭恢复、已停止旧安装覆盖，共 4 场景通过 |
| Windows 退出/数据 | 原 v19 隔离 AOT 保留原更新实现；退出码 0、正常 WER 无错误、配置/窗口/下载保留 |
| Windows 正式包 | 显式 `lib/main.dart` 构建；37 个程序文件、x64、运行库、CRC/版本/SHA 全通过，无测试 AOT/用户数据 |
| Android 正式候选 | 包名 `com.remotesend.remote_send`，versionName `1.2.0`，versionCode `22`，Release 不可调试 |
| Android ABI / 原生布局 | libapp/libflutter 仅 arm64；全部 5 个 arm64 ELF LOAD 与未压缩 ZIP 项均满足 16KB |
| Android 安装兼容 | v2 签名有效，与旧 v15 / 候选 v20、v21 同证书，版本递增 |
| 双平台更新清单 | 本机生成并校验 Ed25519 签名、大小、SHA；未切换线上清单 |
| 敏感信息 | 已跟踪源码及最终两个包未检出本机实际令牌/密码值或私钥；无配置、窗口状态、下载、转储入包 |
| 下载页 | Windows 完整包与 Android `remote_send.apk` 链接契约回归通过，本地干净浏览器预览通过；线上页面修正待正式发布同步 |
| 开发机清理 | Flutter build-dir 恢复 `build`，临时 Gradle 本地仓库 init 已移除；既有未跟踪 `nul` 未动 |

## 本轮修正

1. 修正下载页 Android 文件名错误，避免 `app-update.apk` 404，改为与签名清单一致的 `remote_send.apk`。
2. 仅排除生成目录的分析噪音，移除未使用方法、补齐控制流括号；不在发布前冒险重构设置界面。
3. 修正 irondash 原生库 4KB ELF 页布局：构建参数仅作用于 Android 子进程，不修改 Pub 缓存或系统 SDK；发布器独立检查所有 arm64 库和 ZIP 布局，不再只看 APK 能否构建。
4. 对齐 AGP `8.13.0`、Kotlin `2.2.10`、Gradle `8.14.3`；插件 compileSdk 仅提升到宿主水平，不改 minSdk/targetSdk，Release Lint / JVM 重新通过。
5. 构建器拒绝“Gradle 返回零但输出 Kotlin 元数据不兼容错误”这种伪通过。

候选 v20 / v21 不作为最终发布包。已安装这些候选的设备不要卸载，使用同证书更高构建号覆盖。Android 继续使用历史安装证书保持兼容；虽然 Gradle 历史配置名为 debug，最终 APK 不可调试。更换签名密钥须另定迁移方案，不在本次擅自处理。

## 最终产物（RemoteSend 上传已完成）

### Windows

- 大小：`14768131` 字节
- SHA-256：`f275e33e56a580bd32829349e083e64add577e41db9c5c52a77b624d67cf7b5b`
- `/RemoteSend/Files/RemoteSend-Windows-v1.2.0-build22-release-candidate-b5c662fa-46e2-459d-9cc7-390256784986.zip`

### Android

- 大小：`23266531` 字节
- SHA-256：`f8fc43332e07460fd0011692ef13f5da173cf29559d7911920f4208aa40b9bd5`
- 安装证书 SHA-256：`fca8f79fd1b208deaff37258ea89cde1ab7f2a1d1ffc5c2f5f69657ee81f2df3`
- `/RemoteSend/Files/RemoteSend-Android-v1.2.0-build22-release-candidate-arm64-489f47b2-3796-4ce0-9431-4c126bab1ad7.apk`

## 原正式发布计划已撤回

以上 build 22 字节仅作历史候选和验收归档，不能直接上线，也不能覆盖重打冒充已验收载荷。后续若获正式发布指令，须从修复后的更高构建号源码重新构建并完成产物/安装验收，再沿用“归档旧版本 → 新包上传并核对完整 SHA/大小 → 下载页同步 → **签名清单最后切换** → 两入口复核”的发布顺序。本轮未执行这些上线动作。

本机详细报告在忽略的 `build/artifacts/final_build22_preflight_report.json`；保留用户手动确认与自动化证据的区别，不把另一安装目录或替换新版 AOT 的结果当旧客户端实机证据。
