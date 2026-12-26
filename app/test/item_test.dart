import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:mergeboard/board/item.dart';
import 'package:mergeboard/ui/note_field.dart';

Item make(Kind kind, {Offset place = Offset.zero, Offset size = Offset.zero, List<Offset> path = const []}) =>
    Item(at: 0, id: '1 a', kind: kind, place: place, size: size, path: path);

void main() {
  test('a pointer finds things where they are', () {
    final box = make(Kind.box, place: const Offset(10, 10), size: const Offset(80, 40));
    expect([box.isAt(const Offset(50, 30), 6), box.isAt(const Offset(150, 30), 6)], [true, false]);

    final circle = make(Kind.circle, size: const Offset(100, 100));
    expect(circle.isAt(const Offset(50, 50), 6), isTrue);
    expect(circle.isAt(const Offset(5, 5), 6), isFalse, reason: 'the corner is outside');

    final arrow = make(Kind.arrow, place: const Offset(100, 100), size: const Offset(-100, -50));
    expect(arrow.isAt(const Offset(50, 76), 6), isTrue);
    expect(arrow.isAt(const Offset(20, 95), 6), isFalse);

    final line = make(
      Kind.pen,
      place: const Offset(5, 5),
      path: const [Offset.zero, Offset(50, 0), Offset(50, 50)],
    );
    expect(line.rect, const Rect.fromLTRB(5, 5, 55, 55));
    expect(line.isAt(const Offset(55, 30), 6), isTrue);
    expect(line.isAt(const Offset(20, 40), 6), isFalse, reason: 'inside, but not on the line');
  });

  test('the higher order is in front, and then the later one', () {
    Item at(int order, int time, String id) => Item(at: 0, id: id, kind: Kind.box, order: order, time: time);
    final items = [at(2, 1, 'a'), at(1, 9, 'b'), at(1, 9, 'a'), at(1, 3, 'c')]..sort(Item.byDepth);
    expect([for (final item in items) '${item.order}${item.time}${item.id}'], ['13c', '19a', '19b', '21a']);
  });

  group('the difference between two texts', () {
    void check(String old, String now, int cursor, (int, int, String) expected) {
      final (at, cut, text) = difference(old, now, cursor);
      expect((at, cut, text), expected);
      expect(old.replaceRange(at, at + cut, text), now);
    }

    test('is as small as possible', () {
      check('soup', 'hot soup', 4, (0, 0, 'hot '));
      check('hot soup', 'soup', 0, (0, 4, ''));
      check('hot soup', 'cold soup', 4, (0, 3, 'cold'));
      check('', 'a', 1, (0, 0, 'a'));
      check('same', 'same', 2, (2, 0, ''));
    });

    test('is where the cursor is, if a letter is there twice', () {
      check('hello', 'helllo', 3, (2, 0, 'l'));
      check('hello', 'helllo', 5, (4, 0, 'l'));
      check('aaa', 'aa', 1, (1, 1, ''));
    });

    test('never cuts an emoji in half', () {
      check('😀', '😁', 2, (0, 2, '😁'));
      check('a😀b', 'a😀😀b', 5, (3, 0, '😀'));
    });
  });
}
