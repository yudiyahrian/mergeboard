import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide View;
import 'package:mergeboard/board/board.dart';
import 'package:mergeboard/board/item.dart';
import 'package:mergeboard/board/tools.dart';
import 'package:mergeboard/demo/demo_page.dart';
import 'package:mergeboard/demo/example.dart';
import 'package:mergeboard/main.dart';
import 'package:mergeboard/ui/board_view.dart';
import 'package:mergeboard/ui/buttons.dart';
import 'package:mergeboard/ui/tool_bar.dart';
import 'package:mergeboard/ui/zipper.dart';

const sizes = [
  Size(1920, 1080),
  Size(1280, 800),
  Size(1024, 600),
  Size(768, 1024),
  Size(600, 900),
  Size(390, 664),
  Size(320, 568),
  Size(750, 342),
  Size(568, 320),
];

extension on WidgetTester {
  Future<void> open([Size size = const Size(1280, 800)]) async {
    view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(view.reset);
    await pumpWidget(const Mergeboard(page: DemoPage()));
    await pump();
  }

  BoardView at(int side) =>
      widgetList<BoardView>(find.byType(BoardView, skipOffstage: false)).elementAt(side);

  Board board(int side) => at(side).board;

  Tools get tools => widget<ToolBar>(find.byType(ToolBar)).tools;

  Item item(int side, String text) => board(side).items.firstWhere((item) => item.text == text);

  /// Where something on a board is on the screen.
  Offset where(int side, Offset point) =>
      getTopLeft(find.byType(BoardView, skipOffstage: false).at(side)) + at(side).view.toScreen(point);

  Future<void> click(String label) async {
    // Both boards have an Undo, the first one belongs to Sari.
    await tap(find.byWidgetPredicate((widget) => widget is Press && widget.label == label).first);
    await pump();
  }

  /// Drags with a mouse over some places on a board.
  Future<void> stroke(int side, List<Offset> way) async {
    final mouse = await startGesture(where(side, way.first), kind: PointerDeviceKind.mouse);
    for (final point in way.skip(1)) {
      await mouse.moveTo(where(side, point));
      await pump(const Duration(milliseconds: 16));
    }
    await mouse.up();
    await pump();
  }

  void expectSame() {
    List<Object> look(int side) => [
      for (final item in board(side).items)
        (item.id, item.color, item.place, item.size, item.text, item.path.length),
    ];
    expect(look(0), look(1));
  }
}

Finder label(String text) =>
    find.byWidgetPredicate((widget) => widget is Press && widget.label.startsWith(text));

void main() {
  for (final size in sizes) {
    testWidgets('fits on a screen of ${size.width.round()} by ${size.height.round()}', (tester) async {
      await tester.open(size);
      tester.expectSame();
      // The whole example can be seen, and the buttons are big enough for a finger.
      for (final side in [0, 1]) {
        final room = tester.getRect(find.byType(BoardView).at(side));
        final area = Rect.fromPoints(
          tester.where(side, Example.area.topLeft),
          tester.where(side, Example.area.bottomRight),
        );
        expect(room.inflate(1).contains(area.topLeft) && room.inflate(1).contains(area.bottomRight), isTrue);
      }
      for (final press in tester.widgetList<Press>(find.byType(Press))) {
        final button = tester.getSize(find.byWidget(press));
        expect(button.shortestSide, greaterThanOrEqualTo(24), reason: press.label);
      }
      // Also when everything is as long as it gets.
      await tester.click('Open the zipper to go offline');
      await tester.pumpAndSettle();
      await tester.stroke(0, [const Offset(-160, -100), const Offset(-150, -60)]);
      expect([find.text('1 waiting'), find.text('Offline')], everyElement(findsOneWidget));
      await tester.click('Close the zipper to go online');
      await tester.pumpAndSettle();
      expect(find.textContaining('One change was merged with'), findsOneWidget);
      tester.expectSame();
    });
  }

  testWidgets('what one draws, the other sees while it is drawn', (tester) async {
    await tester.open();
    await tester.click('Pen');
    await tester.click('Green');
    final pen = await tester.startGesture(tester.where(0, const Offset(0, -20)));
    for (var n = 1; n < 10; n++) {
      await pen.moveTo(tester.where(0, Offset(n * 6, -20.0 + n * n)));
    }
    await tester.pump();
    final seen = tester.board(1).items.last;
    expect((seen.kind, seen.color, seen.path.length), (Kind.pen, 3, 10));
    await pen.up();
    await tester.pump();
    tester.expectSame();
    expect(tester.tools.tool, Tool.pen, reason: 'one often draws more than one line');
  });

  testWidgets('boxes, circles and arrows go from corner to corner', (tester) async {
    await tester.open();
    for (final (name, kind) in [('Box', Kind.box), ('Circle', Kind.circle), ('Arrow', Kind.arrow)]) {
      await tester.click(name);
      await tester.stroke(1, [const Offset(100, 40), const Offset(60, 10), const Offset(-20, -50)]);
      final item = tester.board(0).items.last;
      expect(item.kind, kind);
      expect(item.rect, within<Rect>(distance: 0.3, from: const Rect.fromLTRB(-20, -50, 100, 40)));
      expect(tester.tools.tool, Tool.select);
      expect(tester.board(1).selected, isNotNull);
    }
    // The arrow still knows where its tip is.
    expect(tester.board(0).items.last.size.dx, lessThan(0));
  });

  testWidgets('a corner can be dragged, the one across stays', (tester) async {
    await tester.open();
    final note = tester.item(0, Example.soup).rect;
    await tester.stroke(0, [note.center, note.center]);
    await tester.stroke(0, [
      note.topLeft,
      note.topLeft - const Offset(20, 10),
      note.topLeft - const Offset(40, 30),
    ]);
    expect(
      tester.item(1, Example.soup).rect,
      within<Rect>(
        distance: 0.3,
        from: Rect.fromLTRB(note.left - 40, note.top - 30, note.right, note.bottom),
      ),
    );
    // It cannot be turned inside out.
    await tester.stroke(0, [
      tester.item(0, Example.soup).rect.topLeft,
      note.bottomRight + const Offset(90, 90),
    ]);
    final small = tester.item(1, Example.soup).rect;
    expect(small.size, const Size(40, 40));
    expect(small.bottomRight, within<Offset>(distance: 0.3, from: note.bottomRight));
  });

  testWidgets('one can write a note, also with somebody else', (tester) async {
    await tester.open();
    await tester.click('Note');
    await tester.stroke(0, [const Offset(0, -80), const Offset(0, -80)]);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Socks');
    await tester.pump();
    expect(tester.board(1).items.last.text, 'Socks');

    // The other one writes in front of it. My cursor stays at the end.
    final seen = tester.board(1).items.last.at;
    tester.board(1).write(seen, 0, 0, 'Warm 🧦 ');
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(field.text, 'Warm 🧦 Socks');
    expect(field.selection, TextSelection.collapsed(offset: field.text.length));
    // Both at the same time.
    tester.board(1).write(seen, 0, 4, 'Dry');
    field.value = const TextEditingValue(
      text: 'Dry 🧦 Socks!',
      selection: TextSelection.collapsed(offset: 13),
    );
    await tester.pump();
    expect(tester.board(1).items.last.text, 'Dry 🧦 Socks!');

    // Undo takes back only what I did.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.board(1).items.last.text, 'Dry 🧦 ');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    tester.expectSame();
  });

  testWidgets('a click on a selected note starts to write in it', (tester) async {
    await tester.open();
    final middle = tester.item(0, Example.soup).rect.center;
    await tester.stroke(0, [middle, middle]);
    expect(tester.board(0).writing, isNull);
    await tester.stroke(0, [middle, middle + const Offset(30, 0)]);
    expect(tester.board(0).writing, isNull, reason: 'this moved it');
    await tester.stroke(0, [middle, middle]);
    expect(tester.board(0).writing, tester.item(0, Example.soup).at);
    // A click somewhere else ends it.
    await tester.stroke(0, [const Offset(0, -150), const Offset(0, -150)]);
    expect(tester.board(0).writing, isNull);
  });

  testWidgets('the keys do what the buttons do', (tester) async {
    await tester.open();
    for (final (key, tool) in [
      (LogicalKeyboardKey.keyP, Tool.pen),
      (LogicalKeyboardKey.keyE, Tool.eraser),
      (LogicalKeyboardKey.keyV, Tool.select),
    ]) {
      await tester.sendKeyEvent(key);
      expect(tester.tools.tool, tool);
    }
    final soup = tester.item(1, Example.soup);
    await tester.stroke(1, [soup.rect.center, soup.rect.center]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(tester.item(0, Example.soup).place, soup.place + const Offset(8, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(tester.board(0).items.length, 12);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tester.item(0, Example.soup).place, soup.place);
    tester.expectSame();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('Both are offline now'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('nothing to merge'), findsOneWidget);
  });

  testWidgets('the zipper can be pulled', (tester) async {
    await tester.open();
    final slider = tester.getCenter(label('Open the zipper'));
    final hand = await tester.startGesture(slider);
    for (var n = 1; n <= 20; n++) {
      await hand.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.textContaining('Both are offline now'), findsOneWidget);
    // Half open is not a place where it stays.
    await hand.moveBy(const Offset(0, 120));
    await hand.up();
    await tester.pumpAndSettle();
    expect(tester.widget<Zipper>(find.byType(Zipper)).slider.value, 1);

    tester.board(0).add(Kind.box, 1, Offset.zero, const Offset(50, 50));
    await tester.pump();
    expect(find.text('1 waiting'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    await tester.dragFrom(tester.getCenter(label('Close the zipper')), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.textContaining('One change was merged'), findsOneWidget);
    tester.expectSame();
  });

  testWidgets('a wheel moves the board, and with Ctrl it zooms', (tester) async {
    await tester.open();
    final view = tester.at(0).view;
    final at = tester.where(0, const Offset(30, 40));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
    final before = view.middle;
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
    expect(view.middle, before - const Offset(0, 50));
    final point = view.toBoard(at - tester.getTopLeft(find.byType(BoardView).first));
    await tester.sendEventToBinding(mouse.scale(1.5));
    expect(view.scale, 1.5);
    expect(tester.where(0, point), within<Offset>(distance: 0.01, from: at));
    expect(tester.at(1).view.scale, 1, reason: 'the other one looks at their own board');
  });

  testWidgets('two fingers zoom, and do not draw', (tester) async {
    await tester.open(const Size(390, 664));
    await tester.click('Pen');
    final view = tester.at(0).view;
    final (scale, middle) = (view.scale, tester.where(0, Offset.zero));
    final first = await tester.startGesture(middle - const Offset(40, 0));
    await first.moveBy(const Offset(4, 0));
    final second = await tester.startGesture(middle + const Offset(40, 0));
    await first.moveTo(middle - const Offset(80, 0));
    await second.moveTo(middle + const Offset(80, 0));
    await first.up();
    await second.up();
    await tester.pump();
    expect(view.scale / scale, closeTo(160 / 76, 0.01));
    expect(tester.board(0).items.length, 13);
    tester.expectSame();
  });

  testWidgets('a color is for the next thing and for the selected one', (tester) async {
    await tester.open();
    await tester.click('Purple');
    expect(tester.board(0).items.where((item) => item.color == 5), isEmpty);
    final middle = tester.item(1, Example.soup).rect.center;
    await tester.stroke(1, [middle, middle]);
    await tester.click('Red');
    expect(tester.item(0, Example.soup).color, 1);
    await tester.click('Undo');
    expect(tester.item(0, Example.soup).color, 1, reason: 'the first Undo belongs to Sari');
  });

  testWidgets('the show ends with one board, and a touch stops it', (tester) async {
    await tester.open();
    await tester.click('Show me');
    var seconds = 0.0;
    while (tester.board(0).showsPointer && seconds < 30) {
      await tester.pump(const Duration(milliseconds: 50));
      seconds += 0.05;
    }
    expect(seconds, inInclusiveRange(9, 16));
    await tester.pumpAndSettle();
    tester.expectSame();
    expect(tester.item(1, 'Bring hot soup and bread').color, 4);
    expect(tester.item(0, Example.question).color, 3);
    expect(tester.item(0, Example.question).place, const Offset(-94, -178));
    expect(find.textContaining('changes were merged with'), findsOneWidget);

    await tester.click('Show me');
    for (var n = 0; n < 80; n++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.board(0).showsPointer, isTrue);
    await tester.tapAt(tester.where(0, const Offset(0, 170)));
    await tester.pumpAndSettle();
    expect([tester.board(0).showsPointer, tester.board(1).showsPointer], [false, false]);
    expect(find.textContaining('Both are offline now'), findsOneWidget);
    // The page goes on from there.
    await tester.click('Close the zipper to go online');
    await tester.pumpAndSettle();
    tester.expectSame();
  });

  testWidgets('starting over brings the example back, also while somebody writes', (tester) async {
    await tester.open();
    await tester.click('Open the zipper to go offline');
    await tester.pumpAndSettle();
    await tester.click('Note');
    await tester.stroke(0, [const Offset(0, -80), const Offset(0, -80)]);
    await tester.enterText(find.byType(TextField), 'Socks');
    await tester.click('Start over');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.board(0).items.length, 13);
    expect(find.textContaining('Sari and Bima share this board'), findsOneWidget);
    tester.expectSame();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    expect(tester.tools.tool, Tool.pen);
  });

  testWidgets('a keyboard on the screen does not hide the note', (tester) async {
    await tester.open(const Size(390, 664));
    final middle = tester.item(1, Example.soup).rect.center;
    await tester.tapAt(tester.where(1, middle));
    await tester.pump();
    await tester.tapAt(tester.where(1, middle));
    await tester.pump();
    expect(tester.board(1).writing, isNotNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump();
    final field = tester.getRect(find.byType(TextField));
    expect(field.top > 12 && field.bottom < 364 - 12, isTrue, reason: '$field');
    expect(find.byType(BoardView), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bring a lot of soup');
    await tester.pump();
    expect(tester.board(0).items.any((item) => item.text == 'Bring a lot of soup'), isTrue);
    // Afterwards everything is back.
    tester.view.viewInsets = FakeViewPadding.zero;
    tester.board(1).stopWriting();
    await tester.pump();
    expect(find.byType(BoardView), findsNWidgets(2));
    expect(find.byType(ToolBar), findsOneWidget);
  });
}
