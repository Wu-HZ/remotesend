// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'RemoteSend';

  @override
  String get gotifyTextServer => 'Gotify · 实时文本';

  @override
  String get gotifyRegisterTextServer => '注册为文本服务器';

  @override
  String get gotifyRegisterTextHint => '仅实时文本，不支持文件、历史和日期。两端均需升级到支持版本，并开启此开关。';

  @override
  String get gotifySessionNotice =>
      '仅保留本次运行的内存会话，无本地历史和离线投递；Gotify 服务端仍可能留存文本。';

  @override
  String get gotifyRealtimeEmpty => '暂无实时文本';

  @override
  String get gotifyClearSession => '清空当前会话';

  @override
  String get gotifyTextNotReady => 'Gotify 未启用、未配置或尚未连接。';

  @override
  String get gotifyTextEmpty => '请输入要发送的文本。';

  @override
  String get gotifyTextTooLarge => '文本超过 32 KiB UTF-8 上限，或超出服务端请求限制。';

  @override
  String get gotifyTextQueueFull => '实时文本队列已满，请稍后重试；新文本尚未发送。';

  @override
  String get gotifyTextSendFailed => '发送至 Gotify 失败，请检查连接或令牌后重试。';

  @override
  String get gotifyTextUncertain => '请求超时，Gotify 可能已经接收；重试将复用原消息 ID。';

  @override
  String get gotifyTextCapabilityUnknown =>
      '尚未确认支持实时文本，请检查该设备的版本与注册开关；WebDAV 通知不受影响。';

  @override
  String get gotifyTextSending => '发送中…';

  @override
  String get gotifyTextSent => '已发送至 Gotify';

  @override
  String gotifyDroppedTexts(int count) {
    return '有 $count 条后台消息已过期或超过内存上限。';
  }

  @override
  String get localUploadApiTitle => '本机上传 API';

  @override
  String get localUploadApiToggle => '允许本机脚本和 AI 上传';

  @override
  String get localUploadApiHint =>
      '仅桌面端运行时开放 127.0.0.1 接口；调用者需持有专用令牌，可读取并上传本机文件。请仅交给可信的构建脚本。';

  @override
  String localUploadApiRunning(int port) {
    return '运行中：http://127.0.0.1:$port';
  }

  @override
  String get localUploadApiStopped => '已停止';

  @override
  String get localUploadApiBindFailed => '启动失败；请检查本机端口 38764 是否被占用，修复后重新开关此功能。';

  @override
  String get localUploadApiCopyToken => '复制 API 令牌';

  @override
  String get localUploadApiRotateToken => '重置令牌';

  @override
  String get localUploadApiRotateConfirm => '重置后旧令牌立即失效，已有脚本需更新令牌。确定继续？';

  @override
  String get localUploadApiCopied => '令牌已复制；使用后请清除剪贴板，勿提交到代码仓库。';

  @override
  String get localUploadApiTokenHint => '令牌保存在 RemoteSend 配置中；复制到剪贴板后请妥善保管。';

  @override
  String get localUploadApiSaveFailed => '无法保存本机上传 API 设置。';

  @override
  String get autoClearTransferHistory => '自动清理成功记录';

  @override
  String get autoClearTransferHistoryHint =>
      '成功记录保留 5 分钟，队列空闲时清理；失败任务保留，不删除文件。';

  @override
  String get openFileAccessDenied => '无法读取此文件。请在来源应用中重新选择打开方式，并允许文件访问。';

  @override
  String get openFileUnavailable => '文件已不存在或来源应用无法提供文件，请重新选择文件。';

  @override
  String get openFileImportFailed => '无法导入文件，请检查剩余存储空间后重试。';

  @override
  String get takePhoto => '拍照';

  @override
  String get takeAnotherPhoto => '继续拍照';

  @override
  String get addPendingFiles => '添加文件';

  @override
  String get sendToServerLabel => '点击发送到对应服务器';

  @override
  String get cameraPermissionDenied => '无法使用相机，请在系统设置中允许相机访问后重试。';

  @override
  String get cameraUnavailable => '当前设备没有可用的相机应用或相机。';

  @override
  String get photoFileAccessFailed => '无法保存拍摄的照片，请检查可用存储空间后重试。';

  @override
  String get cameraCaptureFailed => '拍照失败，请重试。';

  @override
  String get cameraRecoveryFailed => '未能恢复上次拍摄的照片，请重新拍摄。';

  @override
  String get photoPreviewUnavailable => '无法预览此图片，仍可作为文件发送。';

  @override
  String get navText => '文本';

  @override
  String get navFiles => '文件';

  @override
  String get navSettings => '设置';

  @override
  String get retry => '重试';

  @override
  String get downloadAgain => '重新下载';

  @override
  String get cancel => '取消';

  @override
  String get save => '保存';

  @override
  String get delete => '删除';

  @override
  String get rename => '重命名';

  @override
  String get edit => '编辑';

  @override
  String get add => '添加';

  @override
  String get clear => '清除';

  @override
  String get close => '关闭';

  @override
  String get open => '打开';

  @override
  String get confirm => '确认';

  @override
  String get failedToLoadConfig => '加载配置失败：';

  @override
  String get today => '今天';

  @override
  String get yesterday => '昨天';

  @override
  String get selectDate => '选择日期';

  @override
  String get previousDay => '前一天';

  @override
  String get nextDay => '后一天';

  @override
  String get refresh => '刷新';

  @override
  String get clearSelection => '清除选择';

  @override
  String get selectAll => '全选';

  @override
  String selectedItems(Object count) {
    return '已选择 $count 项';
  }

  @override
  String get switchServer => '切换服务器';

  @override
  String get configureWebDavToSync => '请在设置中配置WebDAV连接以同步';

  @override
  String get notConnectedTestInSettings => '未连接，请在设置中测试连接';

  @override
  String get configureWebDavToUseFileDepot => '请在设置中配置WebDAV连接以使用文件仓库';

  @override
  String get noMessagesYet => '暂无消息';

  @override
  String get noMessagesOnThisDay => '当天没有消息';

  @override
  String get sendMessageToGetStarted => '发送一条消息开始吧';

  @override
  String get copiedToClipboard => '已复制到剪贴板';

  @override
  String get sendClipboardContent => '发送剪贴板内容';

  @override
  String get startClipboardAutoSend => '临时自动发送剪贴板文本';

  @override
  String get stopClipboardAutoSend => '正在自动发送 · 点击停止';

  @override
  String get clipboardAutoSendHint =>
      '已开启临时自动发送，仅发送新复制的文本。离开文本页自动关闭；桌面可切到其他应用复制，手机需返回本页。';

  @override
  String get clipboardAutoSendReadFailed => '无法读取剪贴板，自动发送已停止。请检查剪贴板访问权限。';

  @override
  String get clipboardAutoSendFailed => '发送失败，自动发送已停止。请检查连接后手动重试。';

  @override
  String get messageMarkedForDeletion => '消息已标记删除';

  @override
  String get undo => '撤销';

  @override
  String get couldNotOpenLink => '无法打开链接';

  @override
  String errorOpeningLink(Object error) {
    return '打开链接时出错：$error';
  }

  @override
  String get typeAMessage => '输入消息...';

  @override
  String get expandTextEditor => '全屏编辑文本';

  @override
  String get restoreTextEditor => '返回文本编辑';

  @override
  String get editText => '编辑文本';

  @override
  String get sendText => '发送';

  @override
  String get fileDepot => '文件';

  @override
  String get goBack => '返回';

  @override
  String get openDownloadFolder => '打开下载文件夹';

  @override
  String downloadingFile(Object fileName) {
    return '正在下载：$fileName';
  }

  @override
  String downloadingFileWithProgress(
    Object fileName,
    Object current,
    Object total,
  ) {
    return '正在下载：$fileName（$current/$total）';
  }

  @override
  String uploadingFile(Object fileName, Object current, Object total) {
    return '正在上传：$fileName（$current/$total）';
  }

  @override
  String get uploadingEllipsis => '正在上传...';

  @override
  String filesUploaded(Object completed, Object total) {
    return '已上传 $completed/$total 个文件';
  }

  @override
  String filesDownloaded(Object completed, Object total) {
    return '已下载 $completed/$total 个文件';
  }

  @override
  String get idle => '空闲';

  @override
  String get connectToWebDavToViewFiles => '连接WebDAV以查看文件';

  @override
  String get noFilesYet => '暂无文件';

  @override
  String get emptyFolder => '空文件夹';

  @override
  String get tapFileOrFolderToUpload => '点击文件或文件夹按钮上传';

  @override
  String get thisFolderIsEmpty => '此文件夹为空';

  @override
  String get folder => '文件夹';

  @override
  String get file => '文件';

  @override
  String get download => '下载';

  @override
  String get fileDropIncomplete => '部分拖入的文件无法读取，本次没有上传任何文件。';

  @override
  String get shareFiles => '分享';

  @override
  String shareFilesPrepareFailed(String name) {
    return '无法准备“$name”以供分享，本次未分享任何文件。';
  }

  @override
  String batchUploadPrepareFailed(String name) {
    return '无法准备“$name”，本次没有添加任何文件上传。';
  }

  @override
  String get downloadFolder => '下载文件夹';

  @override
  String get downloadSelectedItems => '下载所选项目';

  @override
  String dragFilePrepareFailed(String name) {
    return '无法准备拖出的文件“$name”。';
  }

  @override
  String get uploadToServer => '上传到服务器';

  @override
  String get selectTargetServer => '选择目标服务器';

  @override
  String uploadingToServer(Object name, Object server) {
    return '正在将$name上传到$server';
  }

  @override
  String uploadedToServer(Object name, Object server) {
    return '已将$name上传到$server';
  }

  @override
  String uploadedItemsToServer(Object count, Object server) {
    return '已将$count个项目上传到$server';
  }

  @override
  String uploadToServerFailed(Object server) {
    return '无法上传到$server';
  }

  @override
  String get moveToFolder => '移动到文件夹';

  @override
  String get moveHere => '移动到此处';

  @override
  String get filesRoot => '文件根目录';

  @override
  String get noSubfolders => '没有子文件夹';

  @override
  String moved(Object name) {
    return '已移动：$name';
  }

  @override
  String get failedToMoveFile => '移动失败';

  @override
  String draggingItemsSuffix(Object count) {
    return '等$count个文件';
  }

  @override
  String movedItems(Object count) {
    return '已移动 $count 项';
  }

  @override
  String movedItemsPartialFailure(int moved, int failed) {
    return '已移动 $moved 项，$failed 项移动失败';
  }

  @override
  String get createFolder => '新建文件夹';

  @override
  String get folderNameHint => '输入文件夹名称';

  @override
  String get folderNameRequired => '请输入文件夹名称';

  @override
  String get folderNameInvalid => '文件夹名称不能包含路径分隔符';

  @override
  String folderCreated(Object name) {
    return '文件夹已创建：$name';
  }

  @override
  String get failedToCreateFolder => '创建文件夹失败';

  @override
  String todayTime(Object time) {
    return '今天 $time';
  }

  @override
  String yesterdayTime(Object time) {
    return '昨天 $time';
  }

  @override
  String daysAgo(Object days) {
    return '$days天前';
  }

  @override
  String get couldNotAccessFiles => '无法访问文件';

  @override
  String get pasteClipboardFiles => '粘贴发送图片或文件';

  @override
  String get clipboardUnavailable => '剪贴板不可用';

  @override
  String get clipboardNoFilesOrImages => '剪贴板中没有可发送的图片或文件';

  @override
  String addedFilesToQueue(Object count) {
    return '已添加 $count 个文件到上传队列';
  }

  @override
  String get selectFolderToUpload => '选择要上传的文件夹';

  @override
  String addedFolderToQueue(Object name) {
    return '已添加文件夹 $name 到上传队列';
  }

  @override
  String downloaded(Object name) {
    return '已下载：$name';
  }

  @override
  String get downloadedStatus => '已下载';

  @override
  String alreadyDownloaded(Object name) {
    return '已下载：$name';
  }

  @override
  String get openFolder => '打开文件夹';

  @override
  String get downloadFailed => '下载失败';

  @override
  String get apkInstallPermissionDenied =>
      '安装权限未开启。请允许 RemoteSend 安装未知应用后，再点按 APK。';

  @override
  String get apkInstallerUnavailable => '无法启动系统安装器。';

  @override
  String get apkInstallFailed => '无法打开此 APK 安装。';

  @override
  String get filePreviewFailed => '无法预览此文件，请检查连接或下载后查看。';

  @override
  String filePreviewTooLarge(String limit) {
    return '文件超过 $limit 的预览上限，请下载后查看。';
  }

  @override
  String get filePreviewTextEncoding => '仅支持预览 UTF-8 或 UTF-16 文本，请下载后查看。';

  @override
  String downloadedFolderWithCount(Object name, Object count) {
    return '已下载文件夹 $name（$count个文件）';
  }

  @override
  String get deleteFile => '删除文件';

  @override
  String deleteFileConfirm(Object name) {
    return '确定要删除 $name 吗？\n\n此操作无法撤销。';
  }

  @override
  String deleted(Object name) {
    return '已删除：$name';
  }

  @override
  String get failedToDeleteFile => '删除文件失败';

  @override
  String get deleteItems => '删除所选项目';

  @override
  String deleteItemsConfirm(int count) {
    return '确定删除选中的 $count 项吗？此操作无法撤销。';
  }

  @override
  String deletedItems(int count) {
    return '已删除 $count 项';
  }

  @override
  String deleteItemsPartialFailure(int deleted, int failed) {
    return '已删除 $deleted 项，$failed 项删除失败';
  }

  @override
  String get renameFile => '重命名文件';

  @override
  String get renameFileHint => '输入新的名称';

  @override
  String get renameFileNameRequired => '请输入名称';

  @override
  String get renameFileNameInvalid => '名称不能包含路径分隔符';

  @override
  String renamed(Object name) {
    return '已重命名：$name';
  }

  @override
  String get failedToRenameFile => '重命名文件失败';

  @override
  String get transferQueue => '传输队列';

  @override
  String get retryFailed => '重试失败项';

  @override
  String get clearCompleted => '清除已完成';

  @override
  String get clearAll => '清除全部';

  @override
  String get transferQueueEmpty => '传输队列为空';

  @override
  String get filesWillAppearHere => '传输文件时会显示在这里';

  @override
  String uploadStatus(Object status) {
    return '上传：$status';
  }

  @override
  String downloadStatus(Object status) {
    return '下载：$status';
  }

  @override
  String filesCount(Object count) {
    return '$count 个文件';
  }

  @override
  String filesProgress(Object completed, Object total) {
    return '$completed/$total 个文件';
  }

  @override
  String get elapsed => '已用时间';

  @override
  String get duration => '总时长';

  @override
  String get remaining => '剩余';

  @override
  String get statusPending => '等待中';

  @override
  String get statusUploading => '上传中';

  @override
  String get statusDownloading => '下载中';

  @override
  String get statusCompleted => '已完成';

  @override
  String get statusFailed => '失败';

  @override
  String get statusIdle => '空闲';

  @override
  String get clearQueue => '清空队列';

  @override
  String get clearQueueConfirm => '确定要清空整个上传队列吗？这将取消所有正在进行的上传。';

  @override
  String get openFileFolderNotSupported => '此平台不支持打开文件夹';

  @override
  String failedToOpenFolder(Object error) {
    return '打开文件夹失败：$error';
  }

  @override
  String get fileNotFound => '文件未找到';

  @override
  String get openFileNotSupported => '此平台不支持打开文件';

  @override
  String failedToOpenFile(Object error) {
    return '打开文件失败：$error';
  }

  @override
  String get openFile => '打开文件';

  @override
  String get settings => '设置';

  @override
  String get sectionConnection => '连接';

  @override
  String get sectionGeneral => '通用';

  @override
  String get sectionDownload => '下载';

  @override
  String get sectionOthers => '其他';

  @override
  String get configuredServers => '服务器';

  @override
  String get longPressToEditDelete => '长按编辑/删除';

  @override
  String get noServersConfigured => '未配置服务器';

  @override
  String get addServer => '添加服务器';

  @override
  String get editServer => '编辑服务器';

  @override
  String get deleteServer => '删除服务器';

  @override
  String deleteServerConfirm(Object name) {
    return '确定要删除 $name 吗？';
  }

  @override
  String get serverAdded => '服务器已添加';

  @override
  String get serverUpdated => '服务器已更新';

  @override
  String get serverDeleted => '服务器已删除';

  @override
  String get failedToSaveServer => '保存服务器失败';

  @override
  String get failedToDelete => '删除失败';

  @override
  String get textLabel => '文本';

  @override
  String get filesLabel => '文件';

  @override
  String get enabledLabel => '已启用';

  @override
  String get disabledLabel => '已禁用';

  @override
  String get localName => '本地名称';

  @override
  String get localNameHint => '例如：我的手机';

  @override
  String get localNameDescription => '此名称将显示在从该设备发送的文本消息中。';

  @override
  String get nameUpdated => '名称已更新';

  @override
  String get failedToSave => '保存失败';

  @override
  String get portableMode => '便携模式';

  @override
  String get portableModeDescription => '将配置保存在程序旁边（用于U盘）';

  @override
  String portableModeConfig(Object path) {
    return '配置：$path';
  }

  @override
  String get portableModeEnabled => '便携模式已启用';

  @override
  String get portableModeDisabled => '便携模式已禁用';

  @override
  String get portableModeDisableConfirm =>
      '关闭便携模式后，配置将保存到系统目录。\n\n建议保持开启（配置文件放在软件目录下）。';

  @override
  String get dataLocation => '数据位置';

  @override
  String get dataLocationSystem => '系统目录';

  @override
  String get dataLocationPortable => '便携模式';

  @override
  String get failedToChangePortableMode => '更改便携模式失败';

  @override
  String get connectionStatusConnected => '已连接';

  @override
  String get connectionStatusConnecting => '连接中...';

  @override
  String get connectionStatusError => '连接错误';

  @override
  String get connectionStatusDisconnected => '未连接';

  @override
  String get theme => '主题';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get startPage => '启动页';

  @override
  String get startPageDescription => '将在下次启动应用时生效';

  @override
  String get startPageText => '文本页';

  @override
  String get startPageFiles => '文件页';

  @override
  String get dynamicColor => '动态颜色';

  @override
  String get dynamicColorDescription => '使用系统强调色（Material You）';

  @override
  String get usingSystemColor => '使用系统颜色';

  @override
  String get color => '颜色';

  @override
  String get chooseColor => '选择颜色';

  @override
  String get colorBlue => '蓝色';

  @override
  String get colorRed => '红色';

  @override
  String get colorGreen => '绿色';

  @override
  String get colorOrange => '橙色';

  @override
  String get colorPurple => '紫色';

  @override
  String get colorCyan => '青色';

  @override
  String get colorPink => '粉色';

  @override
  String get colorTeal => '蓝绿色';

  @override
  String get colorIndigo => '靛蓝色';

  @override
  String get colorYellow => '黄色';

  @override
  String get colorBrown => '棕色';

  @override
  String get colorBlueGrey => '蓝灰色';

  @override
  String get colorCustom => '自定义';

  @override
  String get language => '语言';

  @override
  String get languageEnglish => '英语';

  @override
  String get languageChinese => '简体中文';

  @override
  String get autoDownload => '自动下载';

  @override
  String get autoDownloadDescription => '检测到新文件时自动下载';

  @override
  String get downloadLocation => '下载位置';

  @override
  String get androidFolderOpener => '打开下载文件夹的应用';

  @override
  String get androidFolderOpenerSystem => '系统选择（默认）';

  @override
  String get androidFolderOpenerHint => '选定后直接用该应用打开，不再弹出系统打开方式。';

  @override
  String get androidFolderOpenerEmpty => '未找到能打开此文件夹的应用。请确认 MT 管理器已安装。';

  @override
  String get androidFolderOpenerUnavailable => '所选应用无法打开下载文件夹，请到设置 → 下载中重新选择。';

  @override
  String get systemDownloadsOption => '系统下载文件夹（默认）';

  @override
  String get portableDownloadsOption => '程序旁的 Downloads（适合 U 盘）';

  @override
  String get customDownloadsOption => '自定义文件夹';

  @override
  String get effectiveDownloadPath => '当前实际下载位置';

  @override
  String get downloadServerSubdirectoryNote =>
      '文件将保存在所选位置的服务器子目录中；切换位置不会移动已有文件。';

  @override
  String get portableDownloadsHint => '请同时启用便携模式，让此设置随程序一起移动。';

  @override
  String get systemDefault => '系统默认';

  @override
  String get downloadLocationUpdated => '下载位置已更新';

  @override
  String get selectDownloadLocation => '选择下载位置';

  @override
  String get showNotification => '显示通知';

  @override
  String get showNotificationDescription => '下载完成时通知';

  @override
  String get about => '关于';

  @override
  String get aboutDescription => 'RemoteSend v1.1.0';

  @override
  String get aboutLegalese => '© 2026 Wu-HZ';

  @override
  String get aboutAppDescription => '一款轻量级、便携的应用，用于通过WebDAV在设备之间传输文本和文件。';

  @override
  String get sourceCode => '源代码';

  @override
  String get sourceCodeUrl => 'github.com/Wu-HZ/remotesend';

  @override
  String get openGitHub => '打开GitHub';

  @override
  String get donation => '捐赠';

  @override
  String get donationDescription => '支持开发';

  @override
  String get privacyPolicy => '隐私政策';

  @override
  String get changelog => '更新日志';

  @override
  String get changelog_1_1_0_1 => '自适应图标（SVG 设计，平板填满图标区）';

  @override
  String get changelog_1_1_0_2 => '设置页底部 Logo，随主题着色';

  @override
  String get changelog_1_1_0_3 => '自动同步开关持久化（重启保持）';

  @override
  String get changelog_1_1_0_4 => '自己的消息可放到左侧显示';

  @override
  String get changelog_1_1_0_5 => '便携模式改为数据位置二选一弹窗';

  @override
  String get changelog_1_1_0_6 => '完整英文翻译（不再出现中文）';

  @override
  String get changelog_1_1_0_7 => '内容最大宽度 700px，待传页同样约束';

  @override
  String get changelog_1_1_0_8 => '导航栏按屏幕宽度自适应（平板横屏）';

  @override
  String get changelog_1_1_0_9 => 'APK 瘦身至 19.5MB（仅 arm64 + 代码压缩）';

  @override
  String get changelog_1_1_0_10 => '设置页行高统一';

  @override
  String get changelog_1_1_0_11 => '配置导入/导出（JSON 文件分享）';

  @override
  String get changelog_1_1_0_12 => '存储用量显示 + 清空按钮';

  @override
  String get changelog_1_1_0_13 => '服务器启用/禁用开关';

  @override
  String get changelog_1_1_0_14 => '服务器 emoji 图标选择';

  @override
  String get changelog_1_1_0_15 => '拖拽上传，支持直接/待传两种模式';

  @override
  String get changelog_1_1_0_16 => '上传失败自动兜底到待传页面';

  @override
  String get changelog_1_1_0_17 => '错误提示显示 HTTP 状态码、URL、认证详情';

  @override
  String get changelog_1_1_0_18 => '串行初始化避免并发 PROPFIND 请求';

  @override
  String get changelog_1_0_0_1 => '基于 WebDAV 的文本桥接，聊天式界面';

  @override
  String get changelog_1_0_0_2 => '文件仓库，支持文件夹导航与多文件上传';

  @override
  String get changelog_1_0_0_3 => '多服务器支持，文本/文件可分别选服务器';

  @override
  String get changelog_1_0_0_4 => '上传/下载队列，进度跟踪';

  @override
  String get changelog_1_0_0_5 => '新消息自动拉取';

  @override
  String get changelog_1_0_0_6 => '主题模式、颜色选择、动态颜色（Material You）';

  @override
  String get changelog_1_0_0_7 => '中英文界面';

  @override
  String get changelog_1_0_0_8 => '桌面端记住窗口大小和位置';

  @override
  String get changelog_1_0_0_9 => '便携模式（配置文件放在软件目录）';

  @override
  String get changelog_1_0_0_10 => '原始图标设计';

  @override
  String comingSoon(Object feature) {
    return '$feature - 即将推出';
  }

  @override
  String get serverName => '名称';

  @override
  String get serverNameHint => '例如：家庭NAS';

  @override
  String get serverNameRequired => '请输入名称';

  @override
  String get serverUrl => 'WebDAV服务器URL';

  @override
  String get serverUrlHint => 'https://example.com/webdav';

  @override
  String get serverUrlRequired => '请输入服务器URL';

  @override
  String get serverUrlInvalid => '请输入有效的URL';

  @override
  String get username => '用户名';

  @override
  String get usernameRequired => '请输入用户名';

  @override
  String get password => '密码';

  @override
  String get passwordRequired => '请输入密码';

  @override
  String get testConnection => '测试连接';

  @override
  String get testConnectionSuccess => '成功！已建立连接。';

  @override
  String testConnectionFailed(Object error) {
    return '失败：$error';
  }

  @override
  String error(Object message) {
    return '错误：$message';
  }

  @override
  String get dropFilesToUpload => '拖放文件到此处上传';

  @override
  String get chatOwnMessageLeftLabel => '自己消息显示在左侧';

  @override
  String get chatOwnMessageLeftDescription => '将自己的消息也放在左侧，与远程消息对齐';

  @override
  String get connectToWebDavFirst => '请先连接WebDAV';

  @override
  String get goToSettingsToConfigureConnection => '前往设置配置连接';

  @override
  String get connectToWebDavFirstToUploadFiles => '请先连接WebDAV以上传文件';

  @override
  String addedFilesAndFolders(Object files, Object folders) {
    return '已添加 $files 个文件和 $folders 个文件夹到上传队列';
  }

  @override
  String addedFolders(Object count) {
    return '已添加 $count 个文件夹到上传队列';
  }

  @override
  String get sectionTransferSetting => '传输';

  @override
  String get sectionDataSetting => '数据';

  @override
  String get dragModeLabel => '拖拽上传模式';

  @override
  String get dragModeInstant => '直接上传';

  @override
  String get dragModeInstantDesc => '拖入文件后立即传输到当前服务器';

  @override
  String get dragModePending => '待传页面';

  @override
  String get dragModePendingDesc => '拖入后选择服务器再传输';

  @override
  String get importConfig => '导入配置';

  @override
  String get exportConfig2 => '导出配置';

  @override
  String get selectFile => '选择文件';

  @override
  String get exportButton => '导出';

  @override
  String get exportConfigTitle => '导出配置';

  @override
  String get exportConfigWarning => '配置文件包含服务器密码和 Gotify 令牌（明文），请妥善保管。';

  @override
  String get continueExport => '继续导出';

  @override
  String get configExported => '配置已导出';

  @override
  String configExportFailed(Object error) {
    return '导出失败：$error';
  }

  @override
  String get configFileExported => '配置文件已导出';

  @override
  String get invalidConfigFile => '文件格式不对';

  @override
  String get noServersFoundInConfig => '没有找到服务器数据（URL 重复检查）';

  @override
  String importedServers(Object count) {
    return '已导入 $count 个服务器';
  }

  @override
  String importFailed(Object error) {
    return '导入失败：$error';
  }

  @override
  String get remoteSendConfig => 'RemoteSend 配置';

  @override
  String get pendingUploadTitle => '待传页面';

  @override
  String get selectedFilesLabel => '已选文件';

  @override
  String fileCountLabel(Object count) {
    return '文件：$count';
  }

  @override
  String totalSizeLabel(Object size) {
    return '大小：$size';
  }

  @override
  String get selectServerLabel => '选择服务器';

  @override
  String get dropFilesToStart => '拖入文件开始';

  @override
  String get currentServerLabel => '当前服务器';

  @override
  String get expandText => '展开 ↓';

  @override
  String get collapseText => '收起 ↑';

  @override
  String get openLink => '打开';

  @override
  String get storageUsed => '已用空间';

  @override
  String get clearStorageTitle => '确认删除';

  @override
  String clearStorageConfirm(Object description) {
    return '此操作将删除 $description，不可恢复。';
  }

  @override
  String get deleteLabel => '删除';

  @override
  String get deleteFailedRetry => '删除失败，请重试';

  @override
  String get portableConfigPathFallback => '软件目录/config.json';

  @override
  String get emojiHint => '仅支持一个表情 (Win+.)';

  @override
  String clearAllFiles(Object name) {
    return '$name上的所有文件';
  }

  @override
  String clearAllTexts(Object name) {
    return '$name上的所有文本';
  }

  @override
  String get gotifySection => 'Gotify 实时通信';

  @override
  String get gotifyEnabled => '启用 Gotify';

  @override
  String get gotifyConfigure => 'Gotify 连接';

  @override
  String get gotifyServerUrl => 'Gotify 服务器地址';

  @override
  String get gotifyServerUrlHint => 'https://gotify.example.com';

  @override
  String get gotifyAppToken => '应用令牌';

  @override
  String get gotifyClientToken => '客户端令牌';

  @override
  String get gotifyTokenStorageNotice => '令牌会以明文显示并保存到应用配置中。';

  @override
  String get gotifyStatusDisabled => '已关闭';

  @override
  String get gotifyStatusConnecting => '连接中...';

  @override
  String get gotifyStatusConnected => '已连接';

  @override
  String get gotifyStatusReconnecting => '正在重连...';

  @override
  String get gotifyStatusError => '连接错误';

  @override
  String gotifyPendingEvents(Object count) {
    return '有 $count 个事件等待发送';
  }

  @override
  String gotifyTextLatency(Object total, Object webdav) {
    return '最近文本事件：总响应 $total ms · WebDAV $webdav ms';
  }

  @override
  String gotifyFileLatency(Object total, Object webdav) {
    return '最近文件事件：总响应 $total ms · WebDAV 列表 $webdav ms';
  }

  @override
  String get gotifyTest => '测试';

  @override
  String get gotifyTestSuccess => 'Gotify 连接成功';

  @override
  String gotifyTestFailed(Object error) {
    return 'Gotify 连接失败：$error';
  }

  @override
  String get gotifyCredentialsRequired => '请输入服务器地址、应用令牌和客户端令牌';

  @override
  String get gotifyHistoryLookback => '上线消息回溯期';

  @override
  String get gotifyAutoCopyText => '自动复制最新接收文本';

  @override
  String get gotifyReceiveTextInBackground => '后台接收文本';

  @override
  String get gotifyReceiveFilesInBackground => '后台接收文件';

  @override
  String gotifyHistoryLookbackMinutes(Object count) {
    return '$count 分钟';
  }

  @override
  String get gotifyTargets => '默认接收设备';

  @override
  String get gotifyAllDevices => '所有其他设备';

  @override
  String get gotifyNoDevices => '尚未发现其他 RemoteSend 设备';

  @override
  String get gotifyDeviceDiscoveryHint => '请在另一台已配置的设备上打开 RemoteSend 以完成发现。';

  @override
  String get autoDownloadWifiOnly => '仅限 Wi-Fi 或有线网络';

  @override
  String get autoDownloadLimit => '自动下载大小上限';

  @override
  String get autoDownloadUnlimited => '不限大小';

  @override
  String get countdownSeconds => '秒';

  @override
  String get clipboardSyncTitle => '剪贴板同步';

  @override
  String get clipboardSyncHistoryTitle => '剪贴板共享记录';

  @override
  String get clipboardSyncHistoryLocalOnly =>
      '共享记录文件和归档仅保存在本机，不会上传到 Gotify 或 WebDAV。同步文本仍会临时经过 Gotify，并请求服务端删除。30 天后按月归档，不自动删除。';

  @override
  String get clipboardSyncHistoryRecent => '最近 30 天';

  @override
  String get clipboardSyncHistoryArchive => '按月归档';

  @override
  String get clipboardSyncHistoryEmpty => '暂无共享记录';

  @override
  String get clipboardSyncHistorySent => '发送';

  @override
  String get clipboardSyncHistoryReceived => '接收';

  @override
  String get clipboardSyncHistoryClear => '清空所有记录';

  @override
  String get clipboardSyncHistoryClearConfirm => '将删除本机最近记录和全部归档，无法恢复。';

  @override
  String get clipboardSyncHistoryOpen => '查看本机共享记录';

  @override
  String get clipboardSyncNotice => '全局剪贴板同步复用现有 Gotify 连接和接收设备设置。';

  @override
  String get clipboardSyncStart => '开启同步';

  @override
  String get clipboardSyncStop => '停止同步';

  @override
  String get clipboardSyncStopped => '已停止';

  @override
  String get clipboardSyncConnecting => '连接中／等待 Root 授权';

  @override
  String get clipboardSyncWaiting => '已连接，等待对端握手';

  @override
  String get clipboardSyncRunning => '同步运行中';

  @override
  String get clipboardSyncReconnecting => '连接中断，正在重连（不补发）';

  @override
  String get clipboardSyncPaused => '设备已锁屏，暂停访问剪贴板';

  @override
  String get clipboardSyncFailed => '同步因错误停止';

  @override
  String clipboardSyncCounts(int peers, int sent, int received) {
    return '就绪对端：$peers · 已发出：$sent · 已写入：$received';
  }

  @override
  String get clipboardSyncNotification => '请允许通知，以便显示常驻同步服务及停止入口。';

  @override
  String clipboardSyncError(String code) {
    return '同步异常（$code）。请检查 Gotify 连接和 Android Root 授权。';
  }

  @override
  String get clipboardSyncExclusive => '全局剪贴板同步已开启，停止后才能使用临时自动发送。';

  @override
  String get clipboardSyncSimpleNotice =>
      '两台设备都打开此开关即可。同步复用 RemoteSend 现有的 Gotify 文本通道和接收设备设置，无需额外密钥或配对。剪贴板正文会明文发送到 Gotify，服务器可以读取并保留；请使用 HTTPS。';

  @override
  String get clipboardSyncUsesGotifyTargets => '沿用 Gotify 中现有的接收设备设置：';

  @override
  String get clipboardSyncWindowsRemembered =>
      'Windows 会记住此开关并在重启软件后恢复。连接失败、调整接收设备不会关闭它；软件运行时会自动尝试恢复同步。';

  @override
  String get clipboardSyncConnectionChanged =>
      'Gotify 服务器、凭据或设备身份已改变。请重新开启同步，确认使用新的连接。';

  @override
  String get clipboardSyncNeedsGotify =>
      '同步已暂停。请启用 Gotify 并检查连接设置；剪贴板同步开关的选择会保留。';

  @override
  String get rootClipboardTitle => 'Root 剪贴板诊断';

  @override
  String get rootClipboardNotice =>
      '当前仅为桥接验证，尚未接入跨设备同步。不上传、不保存正文，仅在点击启动时申请 Root。返回退出本页会停止桥接；切换到其他应用时，只要 RemoteSend 进程仍在，测试会话会继续运行。';

  @override
  String get rootClipboardSteps =>
      '1. 启动并在 Root 管理器中授权。\n2. 切到其他应用复制文本，再回来查看变更次数。\n3. 读取元数据，或写入测试文本后到其他应用粘贴。也请测试锁屏和解锁。本页始终不展示剪贴板正文。';

  @override
  String get rootClipboardUnsupported => '此诊断仅支持 Android。';

  @override
  String get rootClipboardStart => '授权并启动';

  @override
  String get rootClipboardStop => '停止桥接';

  @override
  String get rootClipboardRead => '读取元数据';

  @override
  String get rootClipboardProbe => '写入测试文本';

  @override
  String get rootClipboardProbeConfirm =>
      '这会覆盖手机当前剪贴板，随后读取并核对包含换行和空格的固定测试文本。不会恢复之前的内容，是否继续？';

  @override
  String get rootClipboardIdle => '已停止';

  @override
  String get rootClipboardStarting => '正在启动或停止… Root 授权最长等待 60 秒。';

  @override
  String get rootClipboardActive => '桥接已连接（非网络同步）';

  @override
  String rootClipboardChanges(int count) {
    return '已观察到 $count 次变更';
  }

  @override
  String rootClipboardEnvironment(int sdk, int uid, int user, String api) {
    return 'Android API $sdk · UID $uid · 用户 $user\n接口：$api';
  }

  @override
  String rootClipboardMetadata(String kind, String bytes, String origin) {
    return '$kind · $bytes 字节 · $origin';
  }

  @override
  String get rootClipboardKindText => '纯文本';

  @override
  String get rootClipboardKindEmpty => '空文本';

  @override
  String get rootClipboardKindOther => '已跳过非文本内容';

  @override
  String get rootClipboardKindSensitive => '已跳过敏感内容';

  @override
  String get rootClipboardKindLarge => '已跳过超过 32 KiB 的文本';

  @override
  String get rootClipboardKindUnavailable => '空剪贴板或暂不可读（例如锁屏）';

  @override
  String get rootClipboardOriginBridge => '桥接自身写入';

  @override
  String get rootClipboardOriginOther => '其他来源';

  @override
  String get rootClipboardProbePassed => '测试写入与读回完全一致，空格和换行均已保留。';

  @override
  String get rootClipboardProbeFailed => '测试内容不一致，或校验前剪贴板已被更改。';

  @override
  String rootClipboardError(String code) {
    return '桥接失败（$code）。请检查 Root 授权与系统兼容性；启动超时可重试。';
  }

  @override
  String get searchFiles => '搜索文件';

  @override
  String get clearSearch => '清空搜索';

  @override
  String get closeSearch => '关闭搜索';

  @override
  String get noSearchResults => '没有找到匹配的文件';

  @override
  String get windowsUpdateTitle => 'Windows 软件更新';

  @override
  String windowsUpdateCurrent(String version) {
    return '当前版本：$version';
  }

  @override
  String windowsUpdateSource(String host) {
    return '更新源：$host';
  }

  @override
  String windowsUpdateLastChecked(String time) {
    return '上次检查：$time';
  }

  @override
  String get windowsUpdateEditSource => '修改更新来源';

  @override
  String get windowsUpdateSourceHint => '留空使用 MeshCentral（先 Tailscale，后局域网）';

  @override
  String get windowsUpdateInvalidSource =>
      '请输入以 /updates/remotesend/app-update.json 结尾且无凭据、查询参数的 HTTPS 地址。';

  @override
  String get windowsUpdateResetSource => '恢复默认';

  @override
  String windowsUpdateNotes(String notes) {
    return '更新内容：$notes';
  }

  @override
  String get windowsUpdateAutoDownload => '自动下载已校验的更新';

  @override
  String get windowsUpdateAutoDownloadDescription => '后台下载；安装前始终需要你确认。';

  @override
  String windowsUpdateReadyTitle(String version) {
    return '更新 $version 已准备就绪';
  }

  @override
  String get windowsUpdateLater => '稍后';

  @override
  String get windowsUpdateCheck => '检查更新';

  @override
  String get windowsUpdateDownload => '下载更新';

  @override
  String get windowsUpdateInstall => '安装并重启';

  @override
  String get windowsUpdateInstallConfirm =>
      'RemoteSend 将退出，替换程序文件后重新启动；配置、窗口状态及 Downloads 不会被覆盖。确定继续吗？';

  @override
  String get androidUpdateTitle => 'Android 软件更新';

  @override
  String get androidUpdateInvalidSource =>
      '请输入以 /updates/remotesend/android/app-update.json 结尾且无凭据、查询参数的 HTTPS 地址。';

  @override
  String get androidUpdateInstall => '打开系统安装器';

  @override
  String get androidUpdateInstallConfirm =>
      '已验证更新包。将打开 Android 系统安装器；首次安装可能需要允许此来源安装应用，并在系统安装页确认。现有应用数据不会被覆盖。';
}
