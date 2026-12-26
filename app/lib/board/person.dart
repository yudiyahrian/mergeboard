import 'dart:typed_data';
import 'dart:ui';

import '../core/bytes.dart';
import 'item.dart';

/// Where somebody else is right now. This is not a part of the board, and nobody remembers it.
class Person {
  Person({required this.id, required this.name, required this.color, this.pointer, this.item});

  /// The start of the message is made for `core/src/link.rs`, which only passes on the rest.
  factory Person.read(Uint8List message) {
    final from = ByteReader(message)..byte();
    return Person(
      id: personName(from.raw(8)),
      color: from.byte(),
      name: from.text(),
      pointer: from.flag() ? from.point() : null,
      item: from.flag() ? '${from.number()} ${personName(from.raw(8))}' : null,
    );
  }

  static Uint8List write({
    required Uint8List me,
    required String name,
    required int color,
    Offset? pointer,
    Item? item,
  }) {
    final to = ByteWriter()
      ..byte(3)
      ..raw(me)
      ..byte(color)
      ..text(name)
      ..flag(pointer != null);
    if (pointer != null) to.point(pointer);
    to.flag(item != null);
    if (item != null) {
      final person = item.id.split(' ').last;
      to
        ..number(item.time)
        ..raw([for (var n = 14; n >= 0; n -= 2) int.parse(person.substring(n, n + 2), radix: 16)]);
    }
    return to.take();
  }

  final String id;
  final String name;

  /// Which of [people] in the theme they are.
  final int color;
  final Offset? pointer;

  /// The [Item.id] of what they have in their hands.
  final String? item;

  /// Where the pointer is drawn. It follows [pointer] smoothly, because messages come in jumps.
  Offset? shown;

  /// Moves on for so many seconds. Returns whether there is still a way to go.
  bool follow(double seconds) {
    final (from, to) = (shown, pointer);
    if (from == null || to == null || (to - from).distance < 0.2) {
      shown = to;
      return false;
    }
    shown = Offset.lerp(from, to, (seconds * 28).clamp(0, 1));
    return true;
  }
}
