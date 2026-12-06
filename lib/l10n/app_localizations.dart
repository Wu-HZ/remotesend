import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'RemoteSend'**
  String get appTitle;

  /// No description provided for @gotifyTextServer.
  ///
  /// In en, this message translates to:
  /// **'Gotify · Live text'**
  String get gotifyTextServer;

  /// No description provided for @gotifyRegisterTextServer.
  ///
  /// In en, this message translates to:
  /// **'Register as a text server'**
  String get gotifyRegisterTextServer;

  /// No description provided for @gotifyRegisterTextHint.
  ///
  /// In en, this message translates to:
  /// **'Live text only. No files, history, or dates. Enable this option on both devices using compatible RemoteSend versions.'**
  String get gotifyRegisterTextHint;

  /// No description provided for @gotifySessionNotice.
  ///
  /// In en, this message translates to:
  /// **'This session is kept in memory only. No local history or offline delivery. Gotify may still retain message content on its server.'**
  String get gotifySessionNotice;

  /// No description provided for @gotifyRealtimeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No live text yet'**
  String get gotifyRealtimeEmpty;

  /// No description provided for @gotifyClearSession.
  ///
  /// In en, this message translates to:
  /// **'Clear current session'**
  String get gotifyClearSession;

  /// No description provided for @gotifyTextNotReady.
  ///
  /// In en, this message translates to:
  /// **'Gotify is disabled, unconfigured, or not connected yet.'**
  String get gotifyTextNotReady;

  /// No description provided for @gotifyTextEmpty.
  ///
  /// In en, this message translates to:
  /// **'Enter some text to send.'**
  String get gotifyTextEmpty;

  /// No description provided for @gotifyTextTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Text exceeds the 32 KiB UTF-8 limit or the server request limit.'**
  String get gotifyTextTooLarge;

  /// No description provided for @gotifyTextQueueFull.
  ///
  /// In en, this message translates to:
  /// **'The live text queue is full. Wait and retry; new text was not sent.'**
  String get gotifyTextQueueFull;

  /// No description provided for @gotifyTextSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not send to Gotify. Check the connection or credentials and retry.'**
  String get gotifyTextSendFailed;

  /// No description provided for @gotifyTextUncertain.
  ///
  /// In en, this message translates to:
  /// **'The request timed out. Gotify may have accepted it; retrying uses the same message ID.'**
  String get gotifyTextUncertain;

  /// No description provided for @gotifyTextCapabilityUnknown.
  ///
  /// In en, this message translates to:
  /// **'Live text support is unconfirmed. Check the version and registration on this device; WebDAV notifications are unaffected.'**
  String get gotifyTextCapabilityUnknown;

  /// No description provided for @gotifyTextSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get gotifyTextSending;

  /// No description provided for @gotifyTextSent.
  ///
  /// In en, this message translates to:
  /// **'Sent to Gotify'**
  String get gotifyTextSent;

  /// No description provided for @gotifyDroppedTexts.
  ///
  /// In en, this message translates to:
  /// **'{count} background messages expired or exceeded the memory limit.'**
  String gotifyDroppedTexts(int count);

  /// No description provided for @localUploadApiTitle.
  ///
  /// In en, this message translates to:
  /// **'Local upload API'**
  String get localUploadApiTitle;

  /// No description provided for @localUploadApiToggle.
  ///
  /// In en, this message translates to:
  /// **'Allow local scripts and AI to upload'**
  String get localUploadApiToggle;

  /// No description provided for @localUploadApiHint.
  ///
  /// In en, this message translates to:
  /// **'Desktop only while RemoteSend is running. Listens on 127.0.0.1. Anyone with the separate token can read and upload local files; only give it to trusted build scripts.'**
  String get localUploadApiHint;

  /// No description provided for @localUploadApiRunning.
  ///
  /// In en, this message translates to:
  /// **'Running: http://127.0.0.1:{port}'**
  String localUploadApiRunning(int port);

  /// No description provided for @localUploadApiStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get localUploadApiStopped;

  /// No description provided for @localUploadApiBindFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to start. Check whether local port 38764 is in use, then toggle this setting off and on.'**
  String get localUploadApiBindFailed;

  /// No description provided for @localUploadApiCopyToken.
  ///
  /// In en, this message translates to:
  /// **'Copy API token'**
  String get localUploadApiCopyToken;

  /// No description provided for @localUploadApiRotateToken.
  ///
  /// In en, this message translates to:
  /// **'Rotate token'**
  String get localUploadApiRotateToken;

  /// No description provided for @localUploadApiRotateConfirm.
  ///
  /// In en, this message translates to:
  /// **'The old token will stop working immediately; existing scripts must be updated. Continue?'**
  String get localUploadApiRotateConfirm;

  /// No description provided for @localUploadApiCopied.
  ///
  /// In en, this message translates to:
  /// **'Token copied. Clear the clipboard afterwards; do not commit it to a repository.'**
  String get localUploadApiCopied;

  /// No description provided for @localUploadApiTokenHint.
  ///
  /// In en, this message translates to:
  /// **'The token is saved in RemoteSend\'s settings. Keep it private after copying it to the clipboard.'**
  String get localUploadApiTokenHint;

  /// No description provided for @localUploadApiSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the local upload API setting.'**
  String get localUploadApiSaveFailed;

  /// No description provided for @autoClearTransferHistory.
  ///
  /// In en, this message translates to:
  /// **'Auto-clear successful transfers'**
  String get autoClearTransferHistory;

  /// No description provided for @autoClearTransferHistoryHint.
  ///
  /// In en, this message translates to:
  /// **'Keep successful records for 5 minutes, then clear when idle. Failed tasks and files are kept.'**
  String get autoClearTransferHistoryHint;

  /// No description provided for @openFileAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'Cannot read this file. Open it again from the source app and allow file access.'**
  String get openFileAccessDenied;

  /// No description provided for @openFileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The file is missing or the source app cannot provide it. Please select it again.'**
  String get openFileUnavailable;

  /// No description provided for @openFileImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not import the file. Check available storage and try again.'**
  String get openFileImportFailed;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get takePhoto;

  /// No description provided for @takeAnotherPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take another photo'**
  String get takeAnotherPhoto;

  /// No description provided for @addPendingFiles.
  ///
  /// In en, this message translates to:
  /// **'Add files'**
  String get addPendingFiles;

  /// No description provided for @sendToServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Tap to send to a server'**
  String get sendToServerLabel;

  /// No description provided for @cameraPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Camera access is unavailable. Allow camera access in system settings and try again.'**
  String get cameraPermissionDenied;

  /// No description provided for @cameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No camera or camera app is available on this device.'**
  String get cameraUnavailable;

  /// No description provided for @photoFileAccessFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the photo. Check available storage and try again.'**
  String get photoFileAccessFailed;

  /// No description provided for @cameraCaptureFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not take a photo. Please try again.'**
  String get cameraCaptureFailed;

  /// No description provided for @cameraRecoveryFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not recover the last photo. Please take it again.'**
  String get cameraRecoveryFailed;

  /// No description provided for @photoPreviewUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Preview unavailable. You can still send this image as a file.'**
  String get photoPreviewUnavailable;

  /// No description provided for @navText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get navText;

  /// No description provided for @navFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get navFiles;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @downloadAgain.
  ///
  /// In en, this message translates to:
  /// **'Download again'**
  String get downloadAgain;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @failedToLoadConfig.
  ///
  /// In en, this message translates to:
  /// **'Failed to load configuration:'**
  String get failedToLoadConfig;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @selectDate.
  ///
  /// In en, this message translates to:
  /// **'Select Date'**
  String get selectDate;

  /// No description provided for @previousDay.
  ///
  /// In en, this message translates to:
  /// **'Previous day'**
  String get previousDay;

  /// No description provided for @nextDay.
  ///
  /// In en, this message translates to:
  /// **'Next day'**
  String get nextDay;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @clearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get clearSelection;

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// No description provided for @selectedItems.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedItems(Object count);

  /// No description provided for @switchServer.
  ///
  /// In en, this message translates to:
  /// **'Switch server'**
  String get switchServer;

  /// No description provided for @configureWebDavToSync.
  ///
  /// In en, this message translates to:
  /// **'Configure WebDAV connection in Settings to sync'**
  String get configureWebDavToSync;

  /// No description provided for @notConnectedTestInSettings.
  ///
  /// In en, this message translates to:
  /// **'Not connected. Test connection in Settings'**
  String get notConnectedTestInSettings;

  /// No description provided for @configureWebDavToUseFileDepot.
  ///
  /// In en, this message translates to:
  /// **'Configure WebDAV connection in Settings to use File Depot'**
  String get configureWebDavToUseFileDepot;

  /// No description provided for @noMessagesYet.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noMessagesYet;

  /// No description provided for @noMessagesOnThisDay.
  ///
  /// In en, this message translates to:
  /// **'No messages on this day'**
  String get noMessagesOnThisDay;

  /// No description provided for @sendMessageToGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Send a message to get started'**
  String get sendMessageToGetStarted;

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// No description provided for @sendClipboardContent.
  ///
  /// In en, this message translates to:
  /// **'Send clipboard content'**
  String get sendClipboardContent;

  /// No description provided for @startClipboardAutoSend.
  ///
  /// In en, this message translates to:
  /// **'Temporarily auto-send clipboard text'**
  String get startClipboardAutoSend;

  /// No description provided for @stopClipboardAutoSend.
  ///
  /// In en, this message translates to:
  /// **'Auto-sending · Click to stop'**
  String get stopClipboardAutoSend;

  /// No description provided for @clipboardAutoSendHint.
  ///
  /// In en, this message translates to:
  /// **'Temporary auto-send is on for newly copied text only. Leaving the text page turns it off. On desktop, copy in any app; on mobile, return to this page.'**
  String get clipboardAutoSendHint;

  /// No description provided for @clipboardAutoSendReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Cannot read the clipboard. Auto-send stopped. Check clipboard access permissions.'**
  String get clipboardAutoSendReadFailed;

  /// No description provided for @clipboardAutoSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Sending failed. Auto-send stopped. Check the connection and retry manually.'**
  String get clipboardAutoSendFailed;

  /// No description provided for @messageMarkedForDeletion.
  ///
  /// In en, this message translates to:
  /// **'Message marked for deletion'**
  String get messageMarkedForDeletion;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @couldNotOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Could not open link'**
  String get couldNotOpenLink;

  /// No description provided for @errorOpeningLink.
  ///
  /// In en, this message translates to:
  /// **'Error opening link: {error}'**
  String errorOpeningLink(Object error);

  /// No description provided for @typeAMessage.
  ///
  /// In en, this message translates to:
  /// **'Type a message...'**
  String get typeAMessage;

  /// No description provided for @expandTextEditor.
  ///
  /// In en, this message translates to:
  /// **'Expand text editor'**
  String get expandTextEditor;

  /// No description provided for @restoreTextEditor.
  ///
  /// In en, this message translates to:
  /// **'Return to text editor'**
  String get restoreTextEditor;

  /// No description provided for @editText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get editText;

  /// No description provided for @sendText.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sendText;

  /// No description provided for @fileDepot.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get fileDepot;

  /// No description provided for @goBack.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get goBack;

  /// No description provided for @openDownloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Open download folder'**
  String get openDownloadFolder;

  /// No description provided for @downloadingFile.
  ///
  /// In en, this message translates to:
  /// **'Downloading: {fileName}'**
  String downloadingFile(Object fileName);

  /// No description provided for @downloadingFileWithProgress.
  ///
  /// In en, this message translates to:
  /// **'Downloading: {fileName} ({current}/{total})'**
  String downloadingFileWithProgress(
    Object fileName,
    Object current,
    Object total,
  );

  /// No description provided for @uploadingFile.
  ///
  /// In en, this message translates to:
  /// **'Uploading: {fileName} ({current}/{total})'**
  String uploadingFile(Object fileName, Object current, Object total);

  /// No description provided for @uploadingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Uploading...'**
  String get uploadingEllipsis;

  /// No description provided for @filesUploaded.
  ///
  /// In en, this message translates to:
  /// **'{completed}/{total} files uploaded'**
  String filesUploaded(Object completed, Object total);

  /// No description provided for @filesDownloaded.
  ///
  /// In en, this message translates to:
  /// **'{completed}/{total} files downloaded'**
  String filesDownloaded(Object completed, Object total);

  /// No description provided for @idle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get idle;

  /// No description provided for @connectToWebDavToViewFiles.
  ///
  /// In en, this message translates to:
  /// **'Connect to WebDAV to view files'**
  String get connectToWebDavToViewFiles;

  /// No description provided for @noFilesYet.
  ///
  /// In en, this message translates to:
  /// **'No files yet'**
  String get noFilesYet;

  /// No description provided for @emptyFolder.
  ///
  /// In en, this message translates to:
  /// **'Empty folder'**
  String get emptyFolder;

  /// No description provided for @tapFileOrFolderToUpload.
  ///
  /// In en, this message translates to:
  /// **'Tap the File or Folder button to upload'**
  String get tapFileOrFolderToUpload;

  /// No description provided for @thisFolderIsEmpty.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get thisFolderIsEmpty;

  /// No description provided for @folder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get folder;

  /// No description provided for @file.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get file;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @fileDropIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Some dropped files could not be read. No files were uploaded.'**
  String get fileDropIncomplete;

  /// No description provided for @shareFiles.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareFiles;

  /// No description provided for @shareFilesPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare {name} for sharing. No files were shared.'**
  String shareFilesPrepareFailed(String name);

  /// No description provided for @batchUploadPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare {name}. No files were added for upload.'**
  String batchUploadPrepareFailed(String name);

  /// No description provided for @downloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Download Folder'**
  String get downloadFolder;

  /// No description provided for @downloadSelectedItems.
  ///
  /// In en, this message translates to:
  /// **'Download Selected Items'**
  String get downloadSelectedItems;

  /// No description provided for @dragFilePrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare {name} for dragging.'**
  String dragFilePrepareFailed(String name);

  /// No description provided for @uploadToServer.
  ///
  /// In en, this message translates to:
  /// **'Upload to Server'**
  String get uploadToServer;

  /// No description provided for @selectTargetServer.
  ///
  /// In en, this message translates to:
  /// **'Select target server'**
  String get selectTargetServer;

  /// No description provided for @uploadingToServer.
  ///
  /// In en, this message translates to:
  /// **'Uploading {name} to {server}'**
  String uploadingToServer(Object name, Object server);

  /// No description provided for @uploadedToServer.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {name} to {server}'**
  String uploadedToServer(Object name, Object server);

  /// No description provided for @uploadedItemsToServer.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {count} items to {server}'**
  String uploadedItemsToServer(Object count, Object server);

  /// No description provided for @uploadToServerFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not upload to {server}'**
  String uploadToServerFailed(Object server);

  /// No description provided for @moveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Move to Folder'**
  String get moveToFolder;

  /// No description provided for @moveHere.
  ///
  /// In en, this message translates to:
  /// **'Move Here'**
  String get moveHere;

  /// No description provided for @filesRoot.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get filesRoot;

  /// No description provided for @noSubfolders.
  ///
  /// In en, this message translates to:
  /// **'No subfolders'**
  String get noSubfolders;

  /// No description provided for @moved.
  ///
  /// In en, this message translates to:
  /// **'Moved: {name}'**
  String moved(Object name);

  /// No description provided for @failedToMoveFile.
  ///
  /// In en, this message translates to:
  /// **'Failed to move item'**
  String get failedToMoveFile;

  /// No description provided for @draggingItemsSuffix.
  ///
  /// In en, this message translates to:
  /// **'and {count} items'**
  String draggingItemsSuffix(Object count);

  /// No description provided for @movedItems.
  ///
  /// In en, this message translates to:
  /// **'Moved {count} items'**
  String movedItems(Object count);

  /// No description provided for @movedItemsPartialFailure.
  ///
  /// In en, this message translates to:
  /// **'Moved {moved} items; {failed} could not be moved'**
  String movedItemsPartialFailure(int moved, int failed);

  /// No description provided for @createFolder.
  ///
  /// In en, this message translates to:
  /// **'Create Folder'**
  String get createFolder;

  /// No description provided for @folderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a folder name'**
  String get folderNameHint;

  /// No description provided for @folderNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a folder name'**
  String get folderNameRequired;

  /// No description provided for @folderNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Folder name cannot contain path separators'**
  String get folderNameInvalid;

  /// No description provided for @folderCreated.
  ///
  /// In en, this message translates to:
  /// **'Folder created: {name}'**
  String folderCreated(Object name);

  /// No description provided for @failedToCreateFolder.
  ///
  /// In en, this message translates to:
  /// **'Failed to create folder'**
  String get failedToCreateFolder;

  /// No description provided for @todayTime.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String todayTime(Object time);

  /// No description provided for @yesterdayTime.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String yesterdayTime(Object time);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days} days ago'**
  String daysAgo(Object days);

  /// No description provided for @couldNotAccessFiles.
  ///
  /// In en, this message translates to:
  /// **'Could not access files'**
  String get couldNotAccessFiles;

  /// No description provided for @pasteClipboardFiles.
  ///
  /// In en, this message translates to:
  /// **'Paste and send images or files'**
  String get pasteClipboardFiles;

  /// No description provided for @clipboardUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Clipboard is unavailable'**
  String get clipboardUnavailable;

  /// No description provided for @clipboardNoFilesOrImages.
  ///
  /// In en, this message translates to:
  /// **'No sendable images or files found in the clipboard'**
  String get clipboardNoFilesOrImages;

  /// No description provided for @addedFilesToQueue.
  ///
  /// In en, this message translates to:
  /// **'Added {count} file(s) to upload queue'**
  String addedFilesToQueue(Object count);

  /// No description provided for @selectFolderToUpload.
  ///
  /// In en, this message translates to:
  /// **'Select folder to upload'**
  String get selectFolderToUpload;

  /// No description provided for @addedFolderToQueue.
  ///
  /// In en, this message translates to:
  /// **'Added folder \"{name}\" to upload queue'**
  String addedFolderToQueue(Object name);

  /// No description provided for @downloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded: {name}'**
  String downloaded(Object name);

  /// No description provided for @downloadedStatus.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get downloadedStatus;

  /// No description provided for @alreadyDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Already downloaded: {name}'**
  String alreadyDownloaded(Object name);

  /// No description provided for @openFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get openFolder;

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get downloadFailed;

  /// No description provided for @apkInstallPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Install permission is off. Allow RemoteSend to install unknown apps, then tap the APK again.'**
  String get apkInstallPermissionDenied;

  /// No description provided for @apkInstallerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not open the system installer.'**
  String get apkInstallerUnavailable;

  /// No description provided for @apkInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this APK for installation.'**
  String get apkInstallFailed;

  /// No description provided for @filePreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not preview this file. Check the connection or download it.'**
  String get filePreviewFailed;

  /// No description provided for @filePreviewTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file exceeds the {limit} preview limit. Download it instead.'**
  String filePreviewTooLarge(String limit);

  /// No description provided for @filePreviewTextEncoding.
  ///
  /// In en, this message translates to:
  /// **'Only UTF-8 or UTF-16 text can be previewed. Download this file instead.'**
  String get filePreviewTextEncoding;

  /// No description provided for @downloadedFolderWithCount.
  ///
  /// In en, this message translates to:
  /// **'Downloaded folder \"{name}\" ({count} files)'**
  String downloadedFolderWithCount(Object name, Object count);

  /// No description provided for @deleteFile.
  ///
  /// In en, this message translates to:
  /// **'Delete File'**
  String get deleteFile;

  /// No description provided for @deleteFileConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{name}\"?\n\nThis cannot be undone.'**
  String deleteFileConfirm(Object name);

  /// No description provided for @deleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted: {name}'**
  String deleted(Object name);

  /// No description provided for @failedToDeleteFile.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete file'**
  String get failedToDeleteFile;

  /// No description provided for @deleteItems.
  ///
  /// In en, this message translates to:
  /// **'Delete Selected Items'**
  String get deleteItems;

  /// No description provided for @deleteItemsConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete all {count} selected items? This cannot be undone.'**
  String deleteItemsConfirm(int count);

  /// No description provided for @deletedItems.
  ///
  /// In en, this message translates to:
  /// **'Deleted {count} items'**
  String deletedItems(int count);

  /// No description provided for @deleteItemsPartialFailure.
  ///
  /// In en, this message translates to:
  /// **'Deleted {deleted} items; {failed} could not be deleted'**
  String deleteItemsPartialFailure(int deleted, int failed);

  /// No description provided for @renameFile.
  ///
  /// In en, this message translates to:
  /// **'Rename File'**
  String get renameFile;

  /// No description provided for @renameFileHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a new name'**
  String get renameFileHint;

  /// No description provided for @renameFileNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get renameFileNameRequired;

  /// No description provided for @renameFileNameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Name cannot contain path separators'**
  String get renameFileNameInvalid;

  /// No description provided for @renamed.
  ///
  /// In en, this message translates to:
  /// **'Renamed: {name}'**
  String renamed(Object name);

  /// No description provided for @failedToRenameFile.
  ///
  /// In en, this message translates to:
  /// **'Failed to rename file'**
  String get failedToRenameFile;

  /// No description provided for @transferQueue.
  ///
  /// In en, this message translates to:
  /// **'Transfer Queue'**
  String get transferQueue;

  /// No description provided for @retryFailed.
  ///
  /// In en, this message translates to:
  /// **'Retry failed'**
  String get retryFailed;

  /// No description provided for @clearCompleted.
  ///
  /// In en, this message translates to:
  /// **'Clear completed'**
  String get clearCompleted;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// No description provided for @transferQueueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Transfer queue is empty'**
  String get transferQueueEmpty;

  /// No description provided for @filesWillAppearHere.
  ///
  /// In en, this message translates to:
  /// **'Files will appear here when transferring'**
  String get filesWillAppearHere;

  /// No description provided for @uploadStatus.
  ///
  /// In en, this message translates to:
  /// **'Upload: {status}'**
  String uploadStatus(Object status);

  /// No description provided for @downloadStatus.
  ///
  /// In en, this message translates to:
  /// **'Download: {status}'**
  String downloadStatus(Object status);

  /// No description provided for @filesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} files'**
  String filesCount(Object count);

  /// No description provided for @filesProgress.
  ///
  /// In en, this message translates to:
  /// **'{completed}/{total} files'**
  String filesProgress(Object completed, Object total);

  /// No description provided for @elapsed.
  ///
  /// In en, this message translates to:
  /// **'Elapsed'**
  String get elapsed;

  /// No description provided for @duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get duration;

  /// No description provided for @remaining.
  ///
  /// In en, this message translates to:
  /// **'remaining'**
  String get remaining;

  /// No description provided for @statusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get statusPending;

  /// No description provided for @statusUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading'**
  String get statusUploading;

  /// No description provided for @statusDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get statusDownloading;

  /// No description provided for @statusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// No description provided for @statusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get statusFailed;

  /// No description provided for @statusIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get statusIdle;

  /// No description provided for @clearQueue.
  ///
  /// In en, this message translates to:
  /// **'Clear Queue'**
  String get clearQueue;

  /// No description provided for @clearQueueConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear the entire upload queue? This will cancel any ongoing uploads.'**
  String get clearQueueConfirm;

  /// No description provided for @openFileFolderNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Open folder not supported on this platform'**
  String get openFileFolderNotSupported;

  /// No description provided for @failedToOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Failed to open folder: {error}'**
  String failedToOpenFolder(Object error);

  /// No description provided for @fileNotFound.
  ///
  /// In en, this message translates to:
  /// **'File not found'**
  String get fileNotFound;

  /// No description provided for @openFileNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Open file not supported on this platform'**
  String get openFileNotSupported;

  /// No description provided for @failedToOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Failed to open file: {error}'**
  String failedToOpenFile(Object error);

  /// No description provided for @openFile.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get openFile;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @sectionConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get sectionConnection;

  /// No description provided for @sectionGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get sectionGeneral;

  /// No description provided for @sectionDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get sectionDownload;

  /// No description provided for @sectionOthers.
  ///
  /// In en, this message translates to:
  /// **'Others'**
  String get sectionOthers;

  /// No description provided for @configuredServers.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get configuredServers;

  /// No description provided for @longPressToEditDelete.
  ///
  /// In en, this message translates to:
  /// **'Long press to edit/delete'**
  String get longPressToEditDelete;

  /// No description provided for @noServersConfigured.
  ///
  /// In en, this message translates to:
  /// **'No servers configured'**
  String get noServersConfigured;

  /// No description provided for @addServer.
  ///
  /// In en, this message translates to:
  /// **'Add Server'**
  String get addServer;

  /// No description provided for @editServer.
  ///
  /// In en, this message translates to:
  /// **'Edit Server'**
  String get editServer;

  /// No description provided for @deleteServer.
  ///
  /// In en, this message translates to:
  /// **'Delete Server'**
  String get deleteServer;

  /// No description provided for @deleteServerConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{name}\"?'**
  String deleteServerConfirm(Object name);

  /// No description provided for @serverAdded.
  ///
  /// In en, this message translates to:
  /// **'Server added'**
  String get serverAdded;

  /// No description provided for @serverUpdated.
  ///
  /// In en, this message translates to:
  /// **'Server updated'**
  String get serverUpdated;

  /// No description provided for @serverDeleted.
  ///
  /// In en, this message translates to:
  /// **'Server deleted'**
  String get serverDeleted;

  /// No description provided for @failedToSaveServer.
  ///
  /// In en, this message translates to:
  /// **'Failed to save server'**
  String get failedToSaveServer;

  /// No description provided for @failedToDelete.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete'**
  String get failedToDelete;

  /// No description provided for @textLabel.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get textLabel;

  /// No description provided for @filesLabel.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get filesLabel;

  /// No description provided for @enabledLabel.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get enabledLabel;

  /// No description provided for @disabledLabel.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get disabledLabel;

  /// No description provided for @localName.
  ///
  /// In en, this message translates to:
  /// **'Local Name'**
  String get localName;

  /// No description provided for @localNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g., My Phone'**
  String get localNameHint;

  /// No description provided for @localNameDescription.
  ///
  /// In en, this message translates to:
  /// **'This name will be shown in Text Bridge messages sent from this device.'**
  String get localNameDescription;

  /// No description provided for @nameUpdated.
  ///
  /// In en, this message translates to:
  /// **'Name updated'**
  String get nameUpdated;

  /// No description provided for @failedToSave.
  ///
  /// In en, this message translates to:
  /// **'Failed to save'**
  String get failedToSave;

  /// No description provided for @portableMode.
  ///
  /// In en, this message translates to:
  /// **'Portable Mode'**
  String get portableMode;

  /// No description provided for @portableModeDescription.
  ///
  /// In en, this message translates to:
  /// **'Save config next to executable (for USB drives)'**
  String get portableModeDescription;

  /// No description provided for @portableModeConfig.
  ///
  /// In en, this message translates to:
  /// **'Config: {path}'**
  String portableModeConfig(Object path);

  /// No description provided for @portableModeEnabled.
  ///
  /// In en, this message translates to:
  /// **'Portable mode enabled'**
  String get portableModeEnabled;

  /// No description provided for @portableModeDisabled.
  ///
  /// In en, this message translates to:
  /// **'Portable mode disabled'**
  String get portableModeDisabled;

  /// No description provided for @portableModeDisableConfirm.
  ///
  /// In en, this message translates to:
  /// **'Disabling portable mode will store config in system directories instead.\n\nIt is recommended to keep it enabled (config stays next to the app).'**
  String get portableModeDisableConfirm;

  /// No description provided for @dataLocation.
  ///
  /// In en, this message translates to:
  /// **'Data location'**
  String get dataLocation;

  /// No description provided for @dataLocationSystem.
  ///
  /// In en, this message translates to:
  /// **'System directory'**
  String get dataLocationSystem;

  /// No description provided for @dataLocationPortable.
  ///
  /// In en, this message translates to:
  /// **'Portable'**
  String get dataLocationPortable;

  /// No description provided for @failedToChangePortableMode.
  ///
  /// In en, this message translates to:
  /// **'Failed to change portable mode'**
  String get failedToChangePortableMode;

  /// No description provided for @connectionStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connectionStatusConnected;

  /// No description provided for @connectionStatusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get connectionStatusConnecting;

  /// No description provided for @connectionStatusError.
  ///
  /// In en, this message translates to:
  /// **'Connection error'**
  String get connectionStatusError;

  /// No description provided for @connectionStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get connectionStatusDisconnected;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @startPage.
  ///
  /// In en, this message translates to:
  /// **'Startup page'**
  String get startPage;

  /// No description provided for @startPageDescription.
  ///
  /// In en, this message translates to:
  /// **'Applied the next time the app starts'**
  String get startPageDescription;

  /// No description provided for @startPageText.
  ///
  /// In en, this message translates to:
  /// **'Text page'**
  String get startPageText;

  /// No description provided for @startPageFiles.
  ///
  /// In en, this message translates to:
  /// **'Files page'**
  String get startPageFiles;

  /// No description provided for @dynamicColor.
  ///
  /// In en, this message translates to:
  /// **'Dynamic Color'**
  String get dynamicColor;

  /// No description provided for @dynamicColorDescription.
  ///
  /// In en, this message translates to:
  /// **'Use system accent color (Material You)'**
  String get dynamicColorDescription;

  /// No description provided for @usingSystemColor.
  ///
  /// In en, this message translates to:
  /// **'Using system color'**
  String get usingSystemColor;

  /// No description provided for @color.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get color;

  /// No description provided for @chooseColor.
  ///
  /// In en, this message translates to:
  /// **'Choose Color'**
  String get chooseColor;

  /// No description provided for @colorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get colorBlue;

  /// No description provided for @colorRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get colorRed;

  /// No description provided for @colorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get colorGreen;

  /// No description provided for @colorOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get colorOrange;

  /// No description provided for @colorPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get colorPurple;

  /// No description provided for @colorCyan.
  ///
  /// In en, this message translates to:
  /// **'Cyan'**
  String get colorCyan;

  /// No description provided for @colorPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get colorPink;

  /// No description provided for @colorTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get colorTeal;

  /// No description provided for @colorIndigo.
  ///
  /// In en, this message translates to:
  /// **'Indigo'**
  String get colorIndigo;

  /// No description provided for @colorYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get colorYellow;

  /// No description provided for @colorBrown.
  ///
  /// In en, this message translates to:
  /// **'Brown'**
  String get colorBrown;

  /// No description provided for @colorBlueGrey.
  ///
  /// In en, this message translates to:
  /// **'Blue Grey'**
  String get colorBlueGrey;

  /// No description provided for @colorCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get colorCustom;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese (Simplified)'**
  String get languageChinese;

  /// No description provided for @autoDownload.
  ///
  /// In en, this message translates to:
  /// **'Auto-download'**
  String get autoDownload;

  /// No description provided for @autoDownloadDescription.
  ///
  /// In en, this message translates to:
  /// **'Automatically download new files when detected'**
  String get autoDownloadDescription;

  /// No description provided for @downloadLocation.
  ///
  /// In en, this message translates to:
  /// **'Download location'**
  String get downloadLocation;

  /// No description provided for @androidFolderOpener.
  ///
  /// In en, this message translates to:
  /// **'App for opening download folders'**
  String get androidFolderOpener;

  /// No description provided for @androidFolderOpenerSystem.
  ///
  /// In en, this message translates to:
  /// **'System chooser (default)'**
  String get androidFolderOpenerSystem;

  /// No description provided for @androidFolderOpenerHint.
  ///
  /// In en, this message translates to:
  /// **'Open directly in this app instead of asking Android every time.'**
  String get androidFolderOpenerHint;

  /// No description provided for @androidFolderOpenerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No app found for this folder. Check that MT Manager is installed.'**
  String get androidFolderOpenerEmpty;

  /// No description provided for @androidFolderOpenerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The selected app cannot open this folder. Choose another app in Settings → Downloads.'**
  String get androidFolderOpenerUnavailable;

  /// No description provided for @systemDownloadsOption.
  ///
  /// In en, this message translates to:
  /// **'System Downloads (default)'**
  String get systemDownloadsOption;

  /// No description provided for @portableDownloadsOption.
  ///
  /// In en, this message translates to:
  /// **'Downloads next to app (USB-friendly)'**
  String get portableDownloadsOption;

  /// No description provided for @customDownloadsOption.
  ///
  /// In en, this message translates to:
  /// **'Custom folder'**
  String get customDownloadsOption;

  /// No description provided for @effectiveDownloadPath.
  ///
  /// In en, this message translates to:
  /// **'Current download path'**
  String get effectiveDownloadPath;

  /// No description provided for @downloadServerSubdirectoryNote.
  ///
  /// In en, this message translates to:
  /// **'Files are stored in a subfolder for each server. Changing location does not move existing downloads.'**
  String get downloadServerSubdirectoryNote;

  /// No description provided for @portableDownloadsHint.
  ///
  /// In en, this message translates to:
  /// **'Enable Portable Mode too, so this setting travels with the app.'**
  String get portableDownloadsHint;

  /// No description provided for @systemDefault.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get systemDefault;

  /// No description provided for @downloadLocationUpdated.
  ///
  /// In en, this message translates to:
  /// **'Download location updated'**
  String get downloadLocationUpdated;

  /// No description provided for @selectDownloadLocation.
  ///
  /// In en, this message translates to:
  /// **'Select download location'**
  String get selectDownloadLocation;

  /// No description provided for @showNotification.
  ///
  /// In en, this message translates to:
  /// **'Show notification'**
  String get showNotification;

  /// No description provided for @showNotificationDescription.
  ///
  /// In en, this message translates to:
  /// **'Notify when download completes'**
  String get showNotificationDescription;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @aboutDescription.
  ///
  /// In en, this message translates to:
  /// **'RemoteSend v1.1.0'**
  String get aboutDescription;

  /// No description provided for @aboutLegalese.
  ///
  /// In en, this message translates to:
  /// **'© 2026 Wu-HZ'**
  String get aboutLegalese;

  /// No description provided for @aboutAppDescription.
  ///
  /// In en, this message translates to:
  /// **'A lightweight, portable app to transfer text and files between devices using WebDAV.'**
  String get aboutAppDescription;

  /// No description provided for @sourceCode.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get sourceCode;

  /// No description provided for @sourceCodeUrl.
  ///
  /// In en, this message translates to:
  /// **'github.com/Wu-HZ/remotesend'**
  String get sourceCodeUrl;

  /// No description provided for @openGitHub.
  ///
  /// In en, this message translates to:
  /// **'Open GitHub'**
  String get openGitHub;

  /// No description provided for @donation.
  ///
  /// In en, this message translates to:
  /// **'Donation'**
  String get donation;

  /// No description provided for @donationDescription.
  ///
  /// In en, this message translates to:
  /// **'Support the development'**
  String get donationDescription;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @changelog.
  ///
  /// In en, this message translates to:
  /// **'Changelog'**
  String get changelog;

  /// No description provided for @changelog_1_1_0_1.
  ///
  /// In en, this message translates to:
  /// **'Adaptive icon (SVG design, fills tablet icon area)'**
  String get changelog_1_1_0_1;

  /// No description provided for @changelog_1_1_0_2.
  ///
  /// In en, this message translates to:
  /// **'Settings page footer logo with theme tint'**
  String get changelog_1_1_0_2;

  /// No description provided for @changelog_1_1_0_3.
  ///
  /// In en, this message translates to:
  /// **'Auto-sync persistence (survives app restart)'**
  String get changelog_1_1_0_3;

  /// No description provided for @changelog_1_1_0_4.
  ///
  /// In en, this message translates to:
  /// **'Own messages on left layout option'**
  String get changelog_1_1_0_4;

  /// No description provided for @changelog_1_1_0_5.
  ///
  /// In en, this message translates to:
  /// **'Portable mode as data-location picker dialog'**
  String get changelog_1_1_0_5;

  /// No description provided for @changelog_1_1_0_6.
  ///
  /// In en, this message translates to:
  /// **'Full English localization (no hardcoded Chinese left)'**
  String get changelog_1_1_0_6;

  /// No description provided for @changelog_1_1_0_7.
  ///
  /// In en, this message translates to:
  /// **'Content max-width 700px, pending page same constraint'**
  String get changelog_1_1_0_7;

  /// No description provided for @changelog_1_1_0_8.
  ///
  /// In en, this message translates to:
  /// **'NavigationRail adapts to screen width (tablet landscape)'**
  String get changelog_1_1_0_8;

  /// No description provided for @changelog_1_1_0_9.
  ///
  /// In en, this message translates to:
  /// **'APK slimmed to 19.5MB (arm64 only + minify)'**
  String get changelog_1_1_0_9;

  /// No description provided for @changelog_1_1_0_10.
  ///
  /// In en, this message translates to:
  /// **'Settings entry row height unified'**
  String get changelog_1_1_0_10;

  /// No description provided for @changelog_1_1_0_11.
  ///
  /// In en, this message translates to:
  /// **'Config import/export (JSON sharing)'**
  String get changelog_1_1_0_11;

  /// No description provided for @changelog_1_1_0_12.
  ///
  /// In en, this message translates to:
  /// **'Storage usage widget with clear button'**
  String get changelog_1_1_0_12;

  /// No description provided for @changelog_1_1_0_13.
  ///
  /// In en, this message translates to:
  /// **'Server enable/disable toggle'**
  String get changelog_1_1_0_13;

  /// No description provided for @changelog_1_1_0_14.
  ///
  /// In en, this message translates to:
  /// **'Server emoji icon picker'**
  String get changelog_1_1_0_14;

  /// No description provided for @changelog_1_1_0_15.
  ///
  /// In en, this message translates to:
  /// **'Drag & drop with instant/pending modes'**
  String get changelog_1_1_0_15;

  /// No description provided for @changelog_1_1_0_16.
  ///
  /// In en, this message translates to:
  /// **'Upload failure auto-fallback to pending page'**
  String get changelog_1_1_0_16;

  /// No description provided for @changelog_1_1_0_17.
  ///
  /// In en, this message translates to:
  /// **'Error messages show HTTP status, URL, auth details'**
  String get changelog_1_1_0_17;

  /// No description provided for @changelog_1_1_0_18.
  ///
  /// In en, this message translates to:
  /// **'Serialized init to avoid concurrent PROPFIND'**
  String get changelog_1_1_0_18;

  /// No description provided for @changelog_1_0_0_1.
  ///
  /// In en, this message translates to:
  /// **'WebDAV-based text bridge with chat interface'**
  String get changelog_1_0_0_1;

  /// No description provided for @changelog_1_0_0_2.
  ///
  /// In en, this message translates to:
  /// **'File depot with folder navigation & multi-file upload'**
  String get changelog_1_0_0_2;

  /// No description provided for @changelog_1_0_0_3.
  ///
  /// In en, this message translates to:
  /// **'Multi-server support with separate text/files selection'**
  String get changelog_1_0_0_3;

  /// No description provided for @changelog_1_0_0_4.
  ///
  /// In en, this message translates to:
  /// **'Upload/download queue with progress tracking'**
  String get changelog_1_0_0_4;

  /// No description provided for @changelog_1_0_0_5.
  ///
  /// In en, this message translates to:
  /// **'Auto-pull for new messages'**
  String get changelog_1_0_0_5;

  /// No description provided for @changelog_1_0_0_6.
  ///
  /// In en, this message translates to:
  /// **'Theme mode, color picker, dynamic color (Material You)'**
  String get changelog_1_0_0_6;

  /// No description provided for @changelog_1_0_0_7.
  ///
  /// In en, this message translates to:
  /// **'English/Chinese localization'**
  String get changelog_1_0_0_7;

  /// No description provided for @changelog_1_0_0_8.
  ///
  /// In en, this message translates to:
  /// **'Window size/position remembered on desktop'**
  String get changelog_1_0_0_8;

  /// No description provided for @changelog_1_0_0_9.
  ///
  /// In en, this message translates to:
  /// **'Portable mode (config.json next to executable)'**
  String get changelog_1_0_0_9;

  /// No description provided for @changelog_1_0_0_10.
  ///
  /// In en, this message translates to:
  /// **'Original app icon design'**
  String get changelog_1_0_0_10;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'{feature} - coming soon'**
  String comingSoon(Object feature);

  /// No description provided for @serverName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get serverName;

  /// No description provided for @serverNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g., Home NAS'**
  String get serverNameHint;

  /// No description provided for @serverNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get serverNameRequired;

  /// No description provided for @serverUrl.
  ///
  /// In en, this message translates to:
  /// **'WebDAV Server URL'**
  String get serverUrl;

  /// No description provided for @serverUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/webdav'**
  String get serverUrlHint;

  /// No description provided for @serverUrlRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a server URL'**
  String get serverUrlRequired;

  /// No description provided for @serverUrlInvalid.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid URL'**
  String get serverUrlInvalid;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @usernameRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a username'**
  String get usernameRequired;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @passwordRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a password'**
  String get passwordRequired;

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test Connection'**
  String get testConnection;

  /// No description provided for @testConnectionSuccess.
  ///
  /// In en, this message translates to:
  /// **'Success! Connection established.'**
  String get testConnectionSuccess;

  /// No description provided for @testConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {error}'**
  String testConnectionFailed(Object error);

  /// No description provided for @error.
  ///
  /// In en, this message translates to:
  /// **'Error: {message}'**
  String error(Object message);

  /// No description provided for @dropFilesToUpload.
  ///
  /// In en, this message translates to:
  /// **'Drop files here to upload'**
  String get dropFilesToUpload;

  /// No description provided for @chatOwnMessageLeftLabel.
  ///
  /// In en, this message translates to:
  /// **'Show own messages on left'**
  String get chatOwnMessageLeftLabel;

  /// No description provided for @chatOwnMessageLeftDescription.
  ///
  /// In en, this message translates to:
  /// **'Place your own messages on the left side like remote messages'**
  String get chatOwnMessageLeftDescription;

  /// No description provided for @connectToWebDavFirst.
  ///
  /// In en, this message translates to:
  /// **'Connect to WebDAV first'**
  String get connectToWebDavFirst;

  /// No description provided for @goToSettingsToConfigureConnection.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings to configure connection'**
  String get goToSettingsToConfigureConnection;

  /// No description provided for @connectToWebDavFirstToUploadFiles.
  ///
  /// In en, this message translates to:
  /// **'Connect to WebDAV first to upload files'**
  String get connectToWebDavFirstToUploadFiles;

  /// No description provided for @addedFilesAndFolders.
  ///
  /// In en, this message translates to:
  /// **'Added {files} file(s) and {folders} folder(s) to upload queue'**
  String addedFilesAndFolders(Object files, Object folders);

  /// No description provided for @addedFolders.
  ///
  /// In en, this message translates to:
  /// **'Added {count} folder(s) to upload queue'**
  String addedFolders(Object count);

  /// No description provided for @sectionTransferSetting.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get sectionTransferSetting;

  /// No description provided for @sectionDataSetting.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get sectionDataSetting;

  /// No description provided for @dragModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Drag & drop mode'**
  String get dragModeLabel;

  /// No description provided for @dragModeInstant.
  ///
  /// In en, this message translates to:
  /// **'Instant upload'**
  String get dragModeInstant;

  /// No description provided for @dragModeInstantDesc.
  ///
  /// In en, this message translates to:
  /// **'Upload files immediately to current server'**
  String get dragModeInstantDesc;

  /// No description provided for @dragModePending.
  ///
  /// In en, this message translates to:
  /// **'Pending page'**
  String get dragModePending;

  /// No description provided for @dragModePendingDesc.
  ///
  /// In en, this message translates to:
  /// **'Select a server after dropping files'**
  String get dragModePendingDesc;

  /// No description provided for @importConfig.
  ///
  /// In en, this message translates to:
  /// **'Import config'**
  String get importConfig;

  /// No description provided for @exportConfig2.
  ///
  /// In en, this message translates to:
  /// **'Export config'**
  String get exportConfig2;

  /// No description provided for @selectFile.
  ///
  /// In en, this message translates to:
  /// **'Select file'**
  String get selectFile;

  /// No description provided for @exportButton.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportButton;

  /// No description provided for @exportConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'Export configuration'**
  String get exportConfigTitle;

  /// No description provided for @exportConfigWarning.
  ///
  /// In en, this message translates to:
  /// **'The exported file contains server passwords and Gotify tokens in plaintext. Keep it safe.'**
  String get exportConfigWarning;

  /// No description provided for @continueExport.
  ///
  /// In en, this message translates to:
  /// **'Continue export'**
  String get continueExport;

  /// No description provided for @configExported.
  ///
  /// In en, this message translates to:
  /// **'Config exported'**
  String get configExported;

  /// No description provided for @configExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String configExportFailed(Object error);

  /// No description provided for @configFileExported.
  ///
  /// In en, this message translates to:
  /// **'Config file exported'**
  String get configFileExported;

  /// No description provided for @invalidConfigFile.
  ///
  /// In en, this message translates to:
  /// **'Invalid config file'**
  String get invalidConfigFile;

  /// No description provided for @noServersFoundInConfig.
  ///
  /// In en, this message translates to:
  /// **'No servers found (duplicate URL check)'**
  String get noServersFoundInConfig;

  /// No description provided for @importedServers.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} servers'**
  String importedServers(Object count);

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String importFailed(Object error);

  /// No description provided for @remoteSendConfig.
  ///
  /// In en, this message translates to:
  /// **'RemoteSend config'**
  String get remoteSendConfig;

  /// No description provided for @pendingUploadTitle.
  ///
  /// In en, this message translates to:
  /// **'Pending upload'**
  String get pendingUploadTitle;

  /// No description provided for @selectedFilesLabel.
  ///
  /// In en, this message translates to:
  /// **'Selected files'**
  String get selectedFilesLabel;

  /// No description provided for @fileCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Files: {count}'**
  String fileCountLabel(Object count);

  /// No description provided for @totalSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Size: {size}'**
  String totalSizeLabel(Object size);

  /// No description provided for @selectServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Select server'**
  String get selectServerLabel;

  /// No description provided for @dropFilesToStart.
  ///
  /// In en, this message translates to:
  /// **'Drop files to start'**
  String get dropFilesToStart;

  /// No description provided for @currentServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Current server'**
  String get currentServerLabel;

  /// No description provided for @expandText.
  ///
  /// In en, this message translates to:
  /// **'Expand ↓'**
  String get expandText;

  /// No description provided for @collapseText.
  ///
  /// In en, this message translates to:
  /// **'Collapse ↑'**
  String get collapseText;

  /// No description provided for @openLink.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openLink;

  /// No description provided for @storageUsed.
  ///
  /// In en, this message translates to:
  /// **'Used space'**
  String get storageUsed;

  /// No description provided for @clearStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm deletion'**
  String get clearStorageTitle;

  /// No description provided for @clearStorageConfirm.
  ///
  /// In en, this message translates to:
  /// **'This will delete {description}. This cannot be undone.'**
  String clearStorageConfirm(Object description);

  /// No description provided for @deleteLabel.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteLabel;

  /// No description provided for @deleteFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Delete failed, please retry'**
  String get deleteFailedRetry;

  /// No description provided for @portableConfigPathFallback.
  ///
  /// In en, this message translates to:
  /// **'config.json next to app'**
  String get portableConfigPathFallback;

  /// No description provided for @emojiHint.
  ///
  /// In en, this message translates to:
  /// **'Only one emoji (Win+.)'**
  String get emojiHint;

  /// No description provided for @clearAllFiles.
  ///
  /// In en, this message translates to:
  /// **'All files on {name}'**
  String clearAllFiles(Object name);

  /// No description provided for @clearAllTexts.
  ///
  /// In en, this message translates to:
  /// **'All texts on {name}'**
  String clearAllTexts(Object name);

  /// No description provided for @gotifySection.
  ///
  /// In en, this message translates to:
  /// **'Gotify real-time events'**
  String get gotifySection;

  /// No description provided for @gotifyEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable Gotify'**
  String get gotifyEnabled;

  /// No description provided for @gotifyConfigure.
  ///
  /// In en, this message translates to:
  /// **'Gotify connection'**
  String get gotifyConfigure;

  /// No description provided for @gotifyServerUrl.
  ///
  /// In en, this message translates to:
  /// **'Gotify server URL'**
  String get gotifyServerUrl;

  /// No description provided for @gotifyServerUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://gotify.example.com'**
  String get gotifyServerUrlHint;

  /// No description provided for @gotifyAppToken.
  ///
  /// In en, this message translates to:
  /// **'Application token'**
  String get gotifyAppToken;

  /// No description provided for @gotifyClientToken.
  ///
  /// In en, this message translates to:
  /// **'Client token'**
  String get gotifyClientToken;

  /// No description provided for @gotifyTokenStorageNotice.
  ///
  /// In en, this message translates to:
  /// **'Tokens are displayed and stored in plaintext in the app configuration.'**
  String get gotifyTokenStorageNotice;

  /// No description provided for @gotifyStatusDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get gotifyStatusDisabled;

  /// No description provided for @gotifyStatusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get gotifyStatusConnecting;

  /// No description provided for @gotifyStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get gotifyStatusConnected;

  /// No description provided for @gotifyStatusReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting...'**
  String get gotifyStatusReconnecting;

  /// No description provided for @gotifyStatusError.
  ///
  /// In en, this message translates to:
  /// **'Connection error'**
  String get gotifyStatusError;

  /// No description provided for @gotifyPendingEvents.
  ///
  /// In en, this message translates to:
  /// **'{count} event(s) waiting to be sent'**
  String gotifyPendingEvents(Object count);

  /// No description provided for @gotifyTextLatency.
  ///
  /// In en, this message translates to:
  /// **'Last text event: total {total} ms · WebDAV {webdav} ms'**
  String gotifyTextLatency(Object total, Object webdav);

  /// No description provided for @gotifyFileLatency.
  ///
  /// In en, this message translates to:
  /// **'Last file event: total {total} ms · WebDAV list {webdav} ms'**
  String gotifyFileLatency(Object total, Object webdav);

  /// No description provided for @gotifyTest.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get gotifyTest;

  /// No description provided for @gotifyTestSuccess.
  ///
  /// In en, this message translates to:
  /// **'Gotify connection succeeded'**
  String get gotifyTestSuccess;

  /// No description provided for @gotifyTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Gotify connection failed: {error}'**
  String gotifyTestFailed(Object error);

  /// No description provided for @gotifyCredentialsRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the server URL, application token, and client token'**
  String get gotifyCredentialsRequired;

  /// No description provided for @gotifyHistoryLookback.
  ///
  /// In en, this message translates to:
  /// **'Reconnect message lookback'**
  String get gotifyHistoryLookback;

  /// No description provided for @gotifyAutoCopyText.
  ///
  /// In en, this message translates to:
  /// **'Copy newest received text'**
  String get gotifyAutoCopyText;

  /// No description provided for @gotifyReceiveTextInBackground.
  ///
  /// In en, this message translates to:
  /// **'Receive text in background'**
  String get gotifyReceiveTextInBackground;

  /// No description provided for @gotifyReceiveFilesInBackground.
  ///
  /// In en, this message translates to:
  /// **'Receive files in background'**
  String get gotifyReceiveFilesInBackground;

  /// No description provided for @gotifyHistoryLookbackMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String gotifyHistoryLookbackMinutes(Object count);

  /// No description provided for @gotifyTargets.
  ///
  /// In en, this message translates to:
  /// **'Default receiving devices'**
  String get gotifyTargets;

  /// No description provided for @gotifyAllDevices.
  ///
  /// In en, this message translates to:
  /// **'All other devices'**
  String get gotifyAllDevices;

  /// No description provided for @gotifyNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No other RemoteSend devices discovered yet'**
  String get gotifyNoDevices;

  /// No description provided for @gotifyDeviceDiscoveryHint.
  ///
  /// In en, this message translates to:
  /// **'Open RemoteSend on another configured device to discover it.'**
  String get gotifyDeviceDiscoveryHint;

  /// No description provided for @autoDownloadWifiOnly.
  ///
  /// In en, this message translates to:
  /// **'Only on Wi-Fi or Ethernet'**
  String get autoDownloadWifiOnly;

  /// No description provided for @autoDownloadLimit.
  ///
  /// In en, this message translates to:
  /// **'Auto-download size limit'**
  String get autoDownloadLimit;

  /// No description provided for @autoDownloadUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get autoDownloadUnlimited;

  /// No description provided for @countdownSeconds.
  ///
  /// In en, this message translates to:
  /// **'s'**
  String get countdownSeconds;

  /// No description provided for @clipboardSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Clipboard sync'**
  String get clipboardSyncTitle;

  /// No description provided for @clipboardSyncHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Clipboard sharing history'**
  String get clipboardSyncHistoryTitle;

  /// No description provided for @clipboardSyncHistoryLocalOnly.
  ///
  /// In en, this message translates to:
  /// **'History files and archives stay on this device and are never uploaded to Gotify or WebDAV. Sync text still passes through Gotify temporarily and deletion is requested. After 30 days records are archived by month, not deleted.'**
  String get clipboardSyncHistoryLocalOnly;

  /// No description provided for @clipboardSyncHistoryRecent.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get clipboardSyncHistoryRecent;

  /// No description provided for @clipboardSyncHistoryArchive.
  ///
  /// In en, this message translates to:
  /// **'Monthly archive'**
  String get clipboardSyncHistoryArchive;

  /// No description provided for @clipboardSyncHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No clipboard sharing records'**
  String get clipboardSyncHistoryEmpty;

  /// No description provided for @clipboardSyncHistorySent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get clipboardSyncHistorySent;

  /// No description provided for @clipboardSyncHistoryReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get clipboardSyncHistoryReceived;

  /// No description provided for @clipboardSyncHistoryClear.
  ///
  /// In en, this message translates to:
  /// **'Clear all records'**
  String get clipboardSyncHistoryClear;

  /// No description provided for @clipboardSyncHistoryClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'This deletes recent records and all local archives. This cannot be undone.'**
  String get clipboardSyncHistoryClearConfirm;

  /// No description provided for @clipboardSyncHistoryOpen.
  ///
  /// In en, this message translates to:
  /// **'View local sharing history'**
  String get clipboardSyncHistoryOpen;

  /// No description provided for @clipboardSyncNotice.
  ///
  /// In en, this message translates to:
  /// **'Global clipboard sync uses your existing Gotify connection and target-device setting.'**
  String get clipboardSyncNotice;

  /// No description provided for @clipboardSyncStart.
  ///
  /// In en, this message translates to:
  /// **'Start sync'**
  String get clipboardSyncStart;

  /// No description provided for @clipboardSyncStop.
  ///
  /// In en, this message translates to:
  /// **'Stop sync'**
  String get clipboardSyncStop;

  /// No description provided for @clipboardSyncStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get clipboardSyncStopped;

  /// No description provided for @clipboardSyncConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting / requesting Root'**
  String get clipboardSyncConnecting;

  /// No description provided for @clipboardSyncWaiting.
  ///
  /// In en, this message translates to:
  /// **'Connected; waiting for peer handshake'**
  String get clipboardSyncWaiting;

  /// No description provided for @clipboardSyncRunning.
  ///
  /// In en, this message translates to:
  /// **'Synchronization running'**
  String get clipboardSyncRunning;

  /// No description provided for @clipboardSyncReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Disconnected; reconnecting (no replay)'**
  String get clipboardSyncReconnecting;

  /// No description provided for @clipboardSyncPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused while device is locked'**
  String get clipboardSyncPaused;

  /// No description provided for @clipboardSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Synchronization stopped with an error'**
  String get clipboardSyncFailed;

  /// No description provided for @clipboardSyncCounts.
  ///
  /// In en, this message translates to:
  /// **'Ready peers: {peers} · Sent: {sent} · Applied: {received}'**
  String clipboardSyncCounts(int peers, int sent, int received);

  /// No description provided for @clipboardSyncNotification.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications so the ongoing sync service and Stop action stay visible.'**
  String get clipboardSyncNotification;

  /// No description provided for @clipboardSyncError.
  ///
  /// In en, this message translates to:
  /// **'Sync issue ({code}). Check the Gotify connection and Android Root authorization.'**
  String clipboardSyncError(String code);

  /// No description provided for @clipboardSyncExclusive.
  ///
  /// In en, this message translates to:
  /// **'Global clipboard sync is enabled. Stop it before using temporary auto-send.'**
  String get clipboardSyncExclusive;

  /// No description provided for @clipboardSyncSimpleNotice.
  ///
  /// In en, this message translates to:
  /// **'Turn this on on both devices. It reuses RemoteSend’s existing Gotify text channel and receiving-device setting—no extra key or pairing. Clipboard text is sent in plain text to Gotify; the server can read and retain it. Use HTTPS.'**
  String get clipboardSyncSimpleNotice;

  /// No description provided for @clipboardSyncUsesGotifyTargets.
  ///
  /// In en, this message translates to:
  /// **'Using the existing Gotify receiving-device setting:'**
  String get clipboardSyncUsesGotifyTargets;

  /// No description provided for @clipboardSyncWindowsRemembered.
  ///
  /// In en, this message translates to:
  /// **'Windows remembers this switch across restarts. Connection failures and receiving-device changes do not turn it off; synchronization resumes while RemoteSend is running.'**
  String get clipboardSyncWindowsRemembered;

  /// No description provided for @clipboardSyncConnectionChanged.
  ///
  /// In en, this message translates to:
  /// **'The Gotify server, credentials, or device identity changed. Turn sync on again to confirm the new connection.'**
  String get clipboardSyncConnectionChanged;

  /// No description provided for @clipboardSyncNeedsGotify.
  ///
  /// In en, this message translates to:
  /// **'Sync is paused. Enable Gotify and check its connection settings; your sync choice is retained.'**
  String get clipboardSyncNeedsGotify;

  /// No description provided for @rootClipboardTitle.
  ///
  /// In en, this message translates to:
  /// **'Root clipboard diagnostics'**
  String get rootClipboardTitle;

  /// No description provided for @rootClipboardNotice.
  ///
  /// In en, this message translates to:
  /// **'Experimental bridge only, not cross-device sync. Nothing is uploaded or saved. Root authorization is requested only when you start. Leaving this page stops the bridge; switching to another app keeps this test session running while RemoteSend stays alive.'**
  String get rootClipboardNotice;

  /// No description provided for @rootClipboardSteps.
  ///
  /// In en, this message translates to:
  /// **'1. Start and authorize in your root manager.\n2. Copy text in another app, then return and check the change count.\n3. Read metadata, or write a test and paste it in another app. Also test lock/unlock. Clipboard contents are never displayed here.'**
  String get rootClipboardSteps;

  /// No description provided for @rootClipboardUnsupported.
  ///
  /// In en, this message translates to:
  /// **'These diagnostics are available on Android only.'**
  String get rootClipboardUnsupported;

  /// No description provided for @rootClipboardStart.
  ///
  /// In en, this message translates to:
  /// **'Authorize and start'**
  String get rootClipboardStart;

  /// No description provided for @rootClipboardStop.
  ///
  /// In en, this message translates to:
  /// **'Stop bridge'**
  String get rootClipboardStop;

  /// No description provided for @rootClipboardRead.
  ///
  /// In en, this message translates to:
  /// **'Read metadata'**
  String get rootClipboardRead;

  /// No description provided for @rootClipboardProbe.
  ///
  /// In en, this message translates to:
  /// **'Write test text'**
  String get rootClipboardProbe;

  /// No description provided for @rootClipboardProbeConfirm.
  ///
  /// In en, this message translates to:
  /// **'This replaces your phone\'s clipboard, then reads it back to verify a fixed test containing spaces and a newline. The previous contents are not restored. Continue?'**
  String get rootClipboardProbeConfirm;

  /// No description provided for @rootClipboardIdle.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get rootClipboardIdle;

  /// No description provided for @rootClipboardStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting or stopping… Root authorization may take up to 60 seconds.'**
  String get rootClipboardStarting;

  /// No description provided for @rootClipboardActive.
  ///
  /// In en, this message translates to:
  /// **'Bridge connected (not network sync)'**
  String get rootClipboardActive;

  /// No description provided for @rootClipboardChanges.
  ///
  /// In en, this message translates to:
  /// **'Observed changes: {count}'**
  String rootClipboardChanges(int count);

  /// No description provided for @rootClipboardEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Android API {sdk} · UID {uid} · user {user}\nInterface: {api}'**
  String rootClipboardEnvironment(int sdk, int uid, int user, String api);

  /// No description provided for @rootClipboardMetadata.
  ///
  /// In en, this message translates to:
  /// **'{kind} · {bytes} bytes · {origin}'**
  String rootClipboardMetadata(String kind, String bytes, String origin);

  /// No description provided for @rootClipboardKindText.
  ///
  /// In en, this message translates to:
  /// **'Plain text'**
  String get rootClipboardKindText;

  /// No description provided for @rootClipboardKindEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty text'**
  String get rootClipboardKindEmpty;

  /// No description provided for @rootClipboardKindOther.
  ///
  /// In en, this message translates to:
  /// **'Non-text content skipped'**
  String get rootClipboardKindOther;

  /// No description provided for @rootClipboardKindSensitive.
  ///
  /// In en, this message translates to:
  /// **'Sensitive content skipped'**
  String get rootClipboardKindSensitive;

  /// No description provided for @rootClipboardKindLarge.
  ///
  /// In en, this message translates to:
  /// **'Text over 32 KiB skipped'**
  String get rootClipboardKindLarge;

  /// No description provided for @rootClipboardKindUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Empty or currently unreadable (for example, locked)'**
  String get rootClipboardKindUnavailable;

  /// No description provided for @rootClipboardOriginBridge.
  ///
  /// In en, this message translates to:
  /// **'Bridge-originated write'**
  String get rootClipboardOriginBridge;

  /// No description provided for @rootClipboardOriginOther.
  ///
  /// In en, this message translates to:
  /// **'Other source'**
  String get rootClipboardOriginOther;

  /// No description provided for @rootClipboardProbePassed.
  ///
  /// In en, this message translates to:
  /// **'Test write/read matched exactly, including whitespace.'**
  String get rootClipboardProbePassed;

  /// No description provided for @rootClipboardProbeFailed.
  ///
  /// In en, this message translates to:
  /// **'The test did not match, or the clipboard changed before verification.'**
  String get rootClipboardProbeFailed;

  /// No description provided for @rootClipboardError.
  ///
  /// In en, this message translates to:
  /// **'Bridge error ({code}). Check root authorization and system compatibility. You can retry after a timeout.'**
  String rootClipboardError(String code);

  /// No description provided for @searchFiles.
  ///
  /// In en, this message translates to:
  /// **'Search files'**
  String get searchFiles;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @closeSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get closeSearch;

  /// No description provided for @noSearchResults.
  ///
  /// In en, this message translates to:
  /// **'No matching files found'**
  String get noSearchResults;

  /// No description provided for @windowsUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Windows updates'**
  String get windowsUpdateTitle;

  /// No description provided for @windowsUpdateCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current version: {version}'**
  String windowsUpdateCurrent(String version);

  /// No description provided for @windowsUpdateSource.
  ///
  /// In en, this message translates to:
  /// **'Update source: {host}'**
  String windowsUpdateSource(String host);

  /// No description provided for @windowsUpdateLastChecked.
  ///
  /// In en, this message translates to:
  /// **'Last checked: {time}'**
  String windowsUpdateLastChecked(String time);

  /// No description provided for @windowsUpdateEditSource.
  ///
  /// In en, this message translates to:
  /// **'Change update source'**
  String get windowsUpdateEditSource;

  /// No description provided for @windowsUpdateSourceHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank for MeshCentral (Tailscale, then LAN)'**
  String get windowsUpdateSourceHint;

  /// No description provided for @windowsUpdateInvalidSource.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTPS URL ending in /updates/remotesend/app-update.json, without credentials or query parameters.'**
  String get windowsUpdateInvalidSource;

  /// No description provided for @windowsUpdateResetSource.
  ///
  /// In en, this message translates to:
  /// **'Use default'**
  String get windowsUpdateResetSource;

  /// No description provided for @windowsUpdateNotes.
  ///
  /// In en, this message translates to:
  /// **'What\'s new: {notes}'**
  String windowsUpdateNotes(String notes);

  /// No description provided for @windowsUpdateAutoDownload.
  ///
  /// In en, this message translates to:
  /// **'Automatically download verified updates'**
  String get windowsUpdateAutoDownload;

  /// No description provided for @windowsUpdateAutoDownloadDescription.
  ///
  /// In en, this message translates to:
  /// **'Downloads in the background; installation always asks you first.'**
  String get windowsUpdateAutoDownloadDescription;

  /// No description provided for @windowsUpdateReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Update {version} is ready'**
  String windowsUpdateReadyTitle(String version);

  /// No description provided for @windowsUpdateLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get windowsUpdateLater;

  /// No description provided for @windowsUpdateCheck.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get windowsUpdateCheck;

  /// No description provided for @windowsUpdateDownload.
  ///
  /// In en, this message translates to:
  /// **'Download update'**
  String get windowsUpdateDownload;

  /// No description provided for @windowsUpdateInstall.
  ///
  /// In en, this message translates to:
  /// **'Install and restart'**
  String get windowsUpdateInstall;

  /// No description provided for @windowsUpdateInstallConfirm.
  ///
  /// In en, this message translates to:
  /// **'RemoteSend will close to replace its program files, then restart. Config, window state, and Downloads will be preserved. Continue?'**
  String get windowsUpdateInstallConfirm;

  /// No description provided for @androidUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Android updates'**
  String get androidUpdateTitle;

  /// No description provided for @androidUpdateInvalidSource.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTPS URL ending in /updates/remotesend/android/app-update.json, without credentials or query parameters.'**
  String get androidUpdateInvalidSource;

  /// No description provided for @androidUpdateInstall.
  ///
  /// In en, this message translates to:
  /// **'Open system installer'**
  String get androidUpdateInstall;

  /// No description provided for @androidUpdateInstallConfirm.
  ///
  /// In en, this message translates to:
  /// **'The update package has been verified. Android\'s installer will open; you may need to allow installations from this app and confirm installation in the system dialog. Existing app data will be preserved.'**
  String get androidUpdateInstallConfirm;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
