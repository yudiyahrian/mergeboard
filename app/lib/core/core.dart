import 'dart:typed_data';

export 'core_native.dart' if (dart.library.js_interop) 'core_web.dart' show loadCore, openCore;

/// The part that is written in Rust: one board, and everything that has to do with merging.
///
/// There is only one thing to do with it: ask. What can be asked is in `core/src/abi.rs`.
abstract interface class Core {
  Uint8List ask(Uint8List request);

  void close();
}
