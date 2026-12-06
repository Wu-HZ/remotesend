# Android 软件内更新

Android 的更新源与用户的 WebDAV 文件服务器、Windows 更新源**完全独立**。首次具备本功能的是 `1.2.0+11` APK：旧 APK（包括 build 9）必须先从 RemoteSend 文件页手工安装一次；之后只要设备能访问 MeshCentral，应用运行时会检查和后台下载后续版本。当前签名清单已发布 `1.2.0+15`，是仅提升构建号的双端更新验证版，不增加功能。build 11／12 可以通过应用内更新到 build 15；直接手工安装 build 15 则须等更高版本发布后才会出现更新提示。

当前源码的双端正式候选为 `1.2.0+22`，不是已上线版本。build 20 候选因 irondash 原生库仅 4KB ELF 页对齐而撤出；build 21 已通过 16KB 检查，但继续完成 Kotlin/AGP 构建链对齐后统一使用更高版本 build 22，不覆盖已交付候选。已安装 build 20/21 的设备不卸载，使用同签名更高构建号保留数据升级。发布前须通过构建/验签/旧证书兼容性、所有 arm64 ELF/ZIP 的 16KB 页对齐和真机系统安装验收；未完成真机项不得宣称双端正式发布就绪。检查阶段保持线上 build 15 不变，不覆盖已发布 APK。

- 首选 `https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/android/app-update.json`，连接/HTTP 故障时改用 `https://172.16.100.250:8443/updates/remotesend/android/app-update.json`。自定义 HTTPS 地址须使用同样的 Android 专属清单路径且正常通过 TLS；仅两个内置 8443 私有证书入口允许私有 CA。独立于 Windows 的 `app-update.json` 和 `remote_send.zip`。
- 清单含固定 `appId=remotesend`、`platform=android`、`packageName=com.remotesend.remote_send`、`version=1.2.0.15`、`versionCode=15`、`url=remote_send.apk`、大小、SHA-256、说明和 Ed25519 签名。签名消息以 `RemoteSend-Android-update-v1` 作域隔离，与 Windows 清单不能互换。APK 必须与清单同目录，不接受重定向、跨目录 URL 或签名/版本伪造；下载限 1 GiB、文件落在应用专属目录并用大小和 SHA-256 复验。安装前再次验哈希，Android 原生代码还要求待装 APK 的包名、versionName、递增 versionCode 和**当前已安装应用的签名证书**一致。Android 系统安装器最终再次核验签名并要求用户确认。
- 启动、恢复前台和进程活跃期间每 15 分钟检查；自动下载可以在设置里关闭。只有前台、无其他界面遮挡且文件传输队列空闲时才弹出一次安装提示；“稍后”本次运行不反复打扰。确认后启动 Android 的系统安装界面，**不能静默安装**；首次可能需在系统设置中允许“安装未知应用”，随后仍需在系统安装器确认。用户拒绝/取消不会删除 APK，可以在设置页重试。不在后台保活，也不能保证被系统杀死后仍会定期检查或下载。安装失败由系统界面显示，App 不把“安装器已打开”冒充“安装成功”。
- 当前 Release APK 仍沿用以前构建的 debug 签名证书，以兼容已安装的 v9；在不同签名密钥构建或安装目录无法访问更新源时不能无损软件内升级。正式更换签名证书需要单独规划迁移；不要更改证书直接覆盖线上 APK。

## 发布流程（需明确授权）

1. 递增 `pubspec.yaml` build number，运行 Flutter 与 Android JVM 测试。构建使用 `python tools/build_android_release.py --output build/artifacts/RemoteSend-Android-arm64.apk --previous-apk <上一版APK>`；用 `aapt` 检查包名/versionName/versionCode，用 `apksigner verify` 检查 v2 签名和与之前版本相同的证书，并核对 `lib/arm64-v8a/libapp.so`。APK 必须通过 RemoteSend **完成**上传。
Android 构建链固定使用 AGP 8.13.0 / Kotlin 2.2.10 / Gradle 8.14.3，Release Lint 与 JVM 测试必须通过；插件只提升 compileSdk 到宿主水平，不改变 minSdk/targetSdk，也不修改 Pub 缓存。构建器对 Kotlin 元数据不兼容诊断即使 Gradle 返回零也拒绝报验证成功。

构建器只向本次 Android 子进程设置 `CARGO_ENCODED_RUSTFLAGS` 中的 `-Wl,-z,max-page-size=16384`，由各 Cargokit 库继承，不改 Pub 缓存或系统 SDK。发布器再次逐个核验 arm64 ELF LOAD 段及未压缩 ZIP 库的 16KB 对齐，缺任何一个库都不得签新清单；旧 APK 仅用于证书/递增版本比较，不因历史 4KB 对齐失去升级身份。

2. 在发布机用仓库外的 Ed25519 PEM 私钥文件路径设置环境变量 `REMOTESEND_UPDATE_SIGNING_KEY`。例：`python tools/create_android_update.py build/app/outputs/flutter-apk/app-release.apk --version 1.2.0.15 --previous-apk build/artifacts/上个版本.apk --notes "更新说明" --output build/artifacts/android-app-update.json`。发布器核对 APK 身份、递增版本、arm64、v2 签名及与上一版一致的安装证书，再生成签名清单。私钥不得入库或 APK。
3. 在 MeshCentral `/opt/meshcentral/meshcentral-web/public/updates/remotesend/android/` 先暂存 `remote_send.apk` 并在两个 HTTPS 入口核对大小及哈希，**最后**以原子替换发布 `app-update.json`；切换前保存旧 ZIP/APK 与清单。旧客户端不能安装比自己低的版本；已发布 build 15，现有 build 11／12 客户端应收到应用内更新。build 11／12 的 APK 和清单已保留在服务端 `android/archive/`。未发布清单之前不要让 Android 客户端误认为下载失败即更新不可用。

设备侧验收：旧版手工安装 build 11，在后续版本发布时完整走过“后台下载 → 前台传输空闲提示 → 手动确认 → Android 系统安装确认 → 应用数据保留”；不同 OEM 对安装未知来源可能另有安全弹窗。没有真实设备和权限时不能宣称已完成此步骤。
