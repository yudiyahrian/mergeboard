import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mergeboard/board/board.dart';
import 'package:mergeboard/board/item.dart';
import 'package:mergeboard/board/person.dart';
import 'package:mergeboard/board/zip.dart';
import 'package:mergeboard/demo/example.dart';

/// Everything one can see, in order.
List<Object> look(Board board) => [
  for (final item in board.items)
    (item.id, item.kind, item.color, item.place, item.size, item.text, item.path.length),
];

void main() {
  late Board sari, bima;
  late Zip zip;

  setUp(() {
    final example = Example.make();
    sari = Board(name: 'Sari', color: 0)..load(example);
    bima = Board(name: 'Bima', color: 1)..load(example);
    zip = Zip(sari, bima);
  });

  tearDown(() {
    zip.dispose();
    sari.dispose();
    bima.dispose();
  });

  Item find(Board board, String text) => board.items.firstWhere((item) => item.text == text);

  test('the example is the same for both, and nobody can undo it', () {
    expect(look(sari), look(bima));
    expect(sari.items.length, 13);
    expect([sari.canUndo, bima.canUndo, sari.waiting, bima.waiting], [false, false, 0, 0]);
  });

  test('while the zipper is closed, the other one sees everything at once', () {
    final box = sari.add(Kind.box, 4, const Offset(1, 2), const Offset(30, 40));
    expect(look(sari), look(bima));
    expect(bima.items.last.kind, Kind.box);
    sari
      ..finishStep()
      ..paint(box, 1);
    expect(bima.items.last.color, 1);
    sari.undo();
    expect(bima.items.last.color, 4);
    sari.undo();
    expect(bima.items.length, 13);
    sari.redo();
    expect(look(sari), look(bima));
    expect([sari.canRedo, bima.canUndo], [true, false]);
  });

  test('what happens on both sides of an open zipper comes together', () {
    zip.open();
    final question = find(sari, Example.question);
    sari.place(question.at, const Offset(5, 6));
    bima.paint(find(bima, Example.question).at, 3);
    sari.write(find(sari, Example.soup).at, 6, 0, 'hot ');
    bima.write(find(bima, Example.soup).at, 10, 0, ' and bread');
    expect([sari.waiting, bima.waiting], [2, 2]);
    expect(find(sari, Example.question).color, 2);

    zip.close();
    expect(look(sari), look(bima));
    expect([sari.waiting, bima.waiting], [0, 0]);
    final merged = find(bima, Example.question);
    expect((merged.place, merged.color), (const Offset(5, 6), 3));
    expect(find(sari, 'Bring hot soup and bread').kind, Kind.note);
    expect(zip.last!.things, 4);
    expect(zip.last!.bytes, inInclusiveRange(60, 400));
    // Both light up what is new for them.
    expect(sari.glow.length, 2);
    expect(bima.glow.length, 2);
  });

  test('if both change the same thing, both agree on one of them', () {
    zip.open();
    sari.paint(find(sari, Example.soup).at, 1);
    bima.paint(find(bima, Example.soup).at, 5);
    zip.close();
    expect(look(sari), look(bima));
    expect(find(sari, Example.soup).color, isIn([1, 5]));
  });

  test('everybody sees the pointer of the other one, but only online', () {
    sari
      ..pointer = const Offset(10, 20)
      ..selected = find(sari, Example.soup).at;
    final seen = bima.people[sari.me]!;
    expect((seen.name, seen.color, seen.pointer), ('Sari', 0, const Offset(10, 20)));
    expect(seen.item, find(bima, Example.soup).id);
    zip.open();
    expect(bima.people, isEmpty);
    sari.pointer = const Offset(30, 40);
    expect(bima.people, isEmpty);
    zip.close();
    expect(bima.people[sari.me]!.pointer, const Offset(30, 40));
  });

  test('people who look the same choose something else', () {
    const names = ['Mango', 'Papaya', 'Salak', 'Durian', 'Guava', 'Lychee', 'Kiwi', 'Melon'];
    // Ids are random, so every order comes up. There are fewer colors than people in the last round.
    for (final count in [for (var n = 0; n < 40; n++) 2 + n % 4, 8]) {
      final boards = [for (var n = 0; n < count; n++) Board(name: 'Mango', color: 3)];
      var isCalm = false;
      for (var turn = 0; !isCalm; turn++) {
        expect(turn, lessThan(12), reason: 'They have to come to an end.');
        // Everybody hears about everybody before anybody answers.
        final said = [for (final board in boards) board.aboutMe()];
        for (final board in boards) {
          for (final person in said.map(Person.read)) {
            if (person.id != board.me) board.people[person.id] = person;
          }
        }
        final before = [for (final board in boards) (board.name, board.color)];
        for (final board in boards) {
          board.standOut(names: names, colors: 6);
        }
        isCalm = listEquals(before, [for (final board in boards) (board.name, board.color)]);
      }
      expect({for (final board in boards) board.name}, hasLength(count));
      expect({for (final board in boards) board.color}, hasLength(min(count, 6)));
      for (final board in boards) {
        board.dispose();
      }
    }
  });

  test('a pointer follows smoothly and then comes to rest', () {
    sari.pointer = Offset.zero;
    sari.pointer = const Offset(100, 0);
    final person = bima.people[sari.me]!;
    expect(person.shown, Offset.zero);
    expect(bima.animate(0.016), isTrue);
    expect(person.shown!.dx, inExclusiveRange(10, 90));
    for (var n = 0; n < 60; n++) {
      bima.animate(0.016);
    }
    expect(person.shown, const Offset(100, 0));
    expect(bima.animate(0.016), isFalse);
  });

  test('a saved board is the same board', () {
    sari
      ..add(Kind.circle, 5, Offset.zero, const Offset(50, 50))
      ..write(find(sari, Example.soup).at, 0, 0, '🍜 ');
    final copy = Board(name: 'Copy', color: 2)..load(sari.save());
    expect(look(copy), look(sari));
    expect(find(copy, '🍜 Bring soup').color, 4);
    copy.dispose();
  });

  test('the front and the back are the same for everybody', () {
    final first = sari.items.first;
    sari.toFront(first.at);
    expect(sari.items.last.id, first.id);
    expect(bima.items.last.id, first.id);
  });

  test('nonsense from others changes nothing', () {
    final before = look(sari);
    expect(sari.hear(bima.save()), Heard.broken);
    expect(look(sari), before);
  });
}
