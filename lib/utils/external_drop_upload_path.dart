/// Use the folder visible when the drop occurred, not the folder selected
/// later while an external file path is still being read. Other tabs upload
/// to the Files root as before.
String externalDropUploadBasePath({
  required bool filesTabActive,
  required String currentPath,
}) {
  if (!filesTabActive || currentPath.isEmpty) return '/RemoteSend/Files';
  return '/RemoteSend/Files/$currentPath';
}
