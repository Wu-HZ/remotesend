# Native drag-and-drop patches

Local copies of `super_drag_and_drop` and `super_native_extensions` 0.9.1 (their original licenses are retained). The Windows-only patches are necessary for RemoteSend's lazy WebDAV file drags:

- `super_drag_and_drop/lib/src/drag_internal.dart`: delay Windows desktop drag recognition until a long hold. A short mouse drag is available to the file list for vertical scrolling. Other desktop platforms keep upstream immediate recognition.
- `super_native_extensions/rust/src/win32/drop.rs`: do not enumerate `CF_HDROP` when the dragged items already have local data. Even enumerating the Windows reader eagerly resolves our lazy WebDAV file URI; externally initiated drops continue to be enumerated.

After an upstream upgrade, re-check both behaviors before dropping the overrides. A Windows build of the modified Rust crate needs an installed Rust MSVC toolchain (`rustup`, `cargo`, target `x86_64-pc-windows-msvc`). Regression checks: `flutter test`, `cargo test --locked --lib reader_items_tests` inside the vendored Rust crate, and a Windows Release build. Real dragging into Explorer/terminals still merits manual acceptance testing.
