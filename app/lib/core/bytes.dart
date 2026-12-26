import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

/// Writes numbers and text the way `core/src/wire.rs` reads them.
class ByteWriter {
  final _bytes = BytesBuilder();

  void byte(int value) => _bytes.addByte(value);

  void flag(bool value) => byte(value ? 1 : 0);

  /// Seven bits per byte. There are no shifts here, because in a browser they only work for small
  /// numbers.
  void number(int value) {
    while (value >= 128) {
      byte(value % 128 + 128);
      value ~/= 128;
    }
    byte(value);
  }

  /// The same for numbers around zero: 0, -1, 1, -2, 2 ...
  void integer(int value) => number(value < 0 ? -2 * value - 1 : 2 * value);

  /// The core counts in eighths of a pixel.
  void point(Offset point) {
    integer((point.dx * 8).round().clamp(-0x7fffffff, 0x7fffffff));
    integer((point.dy * 8).round().clamp(-0x7fffffff, 0x7fffffff));
  }

  void text(String text) {
    final bytes = utf8.encode(text);
    number(bytes.length);
    raw(bytes);
  }

  void raw(List<int> bytes) => _bytes.add(bytes);

  Uint8List take() => _bytes.takeBytes();
}

/// The way back.
class ByteReader {
  ByteReader(this._bytes);

  final Uint8List _bytes;
  int _at = 0;

  int byte() => _bytes[_at++];

  bool flag() => byte() == 1;

  int number() {
    var value = 0;
    for (var factor = 1; ; factor *= 128) {
      final next = byte();
      value += next % 128 * factor;
      if (next < 128) return value;
    }
  }

  int integer() {
    final value = number();
    return value.isEven ? value ~/ 2 : -(value + 1) ~/ 2;
  }

  Offset point() => Offset(integer() / 8, integer() / 8);

  String text() => utf8.decode(raw(number()));

  Uint8List raw(int count) {
    if (count > _bytes.length - _at) throw RangeError.range(count, 0, _bytes.length - _at);
    return Uint8List.sublistView(_bytes, _at, _at += count);
  }

  Uint8List rest() => Uint8List.sublistView(_bytes, _at);
}
