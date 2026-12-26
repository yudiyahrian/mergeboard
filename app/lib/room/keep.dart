import 'dart:typed_data';

export 'keep_none.dart' if (dart.library.js_interop) 'keep_web.dart' show openKeep;

/// Where a board stays when the page is closed.
abstract interface class Keep {
  Uint8List? read();

  void write(Uint8List board);
}
