import 'dart:convert';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'keep.dart';

Keep openKeep(String room) => _BrowserKeep('mergeboard/$room');

class _BrowserKeep implements Keep {
  _BrowserKeep(this._name);

  final String _name;

  @override
  Uint8List? read() {
    try {
      final saved = web.window.localStorage.getItem(_name);
      return saved == null ? null : base64Decode(saved);
    } catch (_) {
      // Some people do not allow this. Then the server has the only copy.
      return null;
    }
  }

  @override
  void write(Uint8List board) {
    try {
      web.window.localStorage.setItem(_name, base64Encode(board));
    } catch (_) {
      // Not allowed, or full.
    }
  }
}
