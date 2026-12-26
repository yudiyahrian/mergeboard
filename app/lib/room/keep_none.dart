import 'dart:typed_data';

import 'keep.dart';

/// Only a browser has a place for this so far.
Keep openKeep(String room) => _NoKeep();

class _NoKeep implements Keep {
  @override
  Uint8List? read() => null;

  @override
  void write(Uint8List board) {}
}
