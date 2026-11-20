package com.remotesend.remote_send

import android.content.Intent
import com.remotesend.remote_send.clipboard.RootClipboardHandler
import com.remotesend.remote_send.clipboard.ClipboardSyncChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var openedFiles: OpenedFileHandler? = null
    private var apkInstaller: ApkInstallerHandler? = null
    private var rootClipboard: RootClipboardHandler? = null
    private var clipboardSync: ClipboardSyncChannel? = null
    private var folderOpener: FolderOpenerHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        openedFiles = OpenedFileHandler(this, flutterEngine.dartExecutor.binaryMessenger)
        openedFiles?.receive(intent)
        apkInstaller = ApkInstallerHandler(this, flutterEngine.dartExecutor.binaryMessenger)
        rootClipboard = RootClipboardHandler(this, flutterEngine.dartExecutor.binaryMessenger)
        clipboardSync = ClipboardSyncChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        folderOpener = FolderOpenerHandler(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        apkInstaller?.onResume()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        openedFiles?.receive(intent)
    }

    override fun onDestroy() {
        apkInstaller?.dispose()
        apkInstaller = null
        folderOpener?.dispose()
        folderOpener = null
        clipboardSync?.dispose()
        clipboardSync = null
        rootClipboard?.dispose()
        rootClipboard = null
        openedFiles?.dispose()
        openedFiles = null
        super.onDestroy()
    }
}
