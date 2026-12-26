import 'dart:math';
import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' hide View;

import '../board/board.dart';
import '../board/item.dart';
import 'theme.dart';
import 'view.dart';

/// How the text of a note is laid out. The text field uses the same, so nothing jumps when somebody
/// starts to write.
class NoteText {
  NoteText(this.text, Size note) : width = max(1, note.width - 2 * padding) {
    // The biggest letters with which everything fits.
    for (final size in const [28.0, 24.0, 21.0, 18.0, 16.0, 14.0, 12.0, 10.0]) {
      painter
        ..text = TextSpan(
          text: text,
          style: Letters.note.copyWith(fontSize: size),
        )
        ..layout(minWidth: width, maxWidth: width);
      this.size = size;
      final words = text.split(RegExp(r'\s+'));
      if (painter.height <= note.height - 2 * padding && !_breaksWords(words, size)) break;
    }
  }

  static const padding = 9.0;

  final String text;
  final double width;
  late double size;
  final painter = TextPainter(textDirection: TextDirection.ltr, textAlign: TextAlign.center);

  bool _breaksWords(List<String> words, double size) {
    final longest = words.fold('', (longest, word) => word.length > longest.length ? word : longest);
    final word = TextPainter(
      text: TextSpan(
        text: longest,
        style: Letters.note.copyWith(fontSize: size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final fits = word.width <= width;
    word.dispose();
    return !fits;
  }
}

/// Draws a board and everybody who is at it.
class BoardPainter extends CustomPainter {
  BoardPainter(this.board, this.view, {required Listenable repaint}) : super(repaint: repaint);

  final Board board;
  final View view;

  static final _notes = Expando<NoteText>();

  static NoteText textOf(Item item) => _notes[item] ??= NoteText(item.text, item.rect.size);

  @override
  void paint(Canvas canvas, Size size) {
    _paintDots(canvas, size);
    canvas
      ..save()
      ..translate(view.middle.dx, view.middle.dy)
      ..scale(view.scale);
    for (final item in board.items) {
      final glow = board.glow[item.at];
      if (glow != null) _paintGlow(canvas, item, glow);
      paintItem(canvas, item, writes: board.writing == item.at);
    }
    canvas.restore();

    for (final person in board.people.values) {
      final item = board.items.where((item) => item.id == person.item).firstOrNull;
      if (item != null) _paintFrame(canvas, item, people[person.color], 2);
    }
    final selected = board.item(board.selected);
    if (selected != null) {
      _paintFrame(canvas, selected, people[board.color], 2);
      if (!board.showsPointer) _paintHandles(canvas, selected, people[board.color]);
    }
    for (final person in board.people.values) {
      final at = person.shown;
      if (at != null) _paintPointer(canvas, view.toScreen(at), people[person.color], person.name);
    }
    final at = board.pointer;
    if (board.showsPointer && at != null) {
      _paintPointer(canvas, view.toScreen(at), people[board.color], board.name);
    }
  }

  void _paintDots(Canvas canvas, Size size) {
    var step = 28 * view.scale;
    while (step < 16) {
      step *= 2;
    }
    final (left, top) = (view.middle.dx % step, view.middle.dy % step);
    canvas.drawPoints(
      PointMode.points,
      [
        for (var y = top; y < size.height; y += step)
          for (var x = left; x < size.width; x += step) Offset(x, y),
      ],
      Paint()
        ..color = Coat.dots
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  static void paintItem(Canvas canvas, Item item, {bool writes = false}) {
    final ink = inks[item.color];
    final line = Paint()
      ..color = ink.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = ink.paper.withValues(alpha: 0.35);
    switch (item.kind) {
      case Kind.pen:
        canvas
          ..save()
          ..translate(item.place.dx, item.place.dy)
          ..drawPath(item.line, line)
          ..restore();
      case Kind.box:
        final box = RRect.fromRectAndRadius(item.rect, const Radius.circular(8));
        canvas
          ..drawRRect(box, fill)
          ..drawRRect(box, line);
      case Kind.circle:
        canvas
          ..drawOval(item.rect, fill)
          ..drawOval(item.rect, line);
      case Kind.arrow:
        _paintArrow(canvas, item.place, item.place + item.size, line);
      case Kind.note:
        _paintNote(canvas, item, ink.paper, writes);
    }
  }

  static void _paintArrow(Canvas canvas, Offset from, Offset to, Paint line) {
    final way = to - from;
    final length = min(16.0, way.distance / 2);
    canvas.drawLine(from, to, line);
    for (final turn in const [2.6, -2.6]) {
      canvas.drawLine(to, to + Offset.fromDirection(way.direction + turn, length), line);
    }
  }

  /// A piece of paper whose lower edge stands away from the board a little.
  static void _paintNote(Canvas canvas, Item item, Color paper, bool writes) {
    final rect = item.rect;
    final shadow = Path()
      ..moveTo(rect.left + 5, rect.bottom - 12)
      ..lineTo(rect.right - 5, rect.bottom - 12)
      ..lineTo(rect.right - 1, rect.bottom + 5)
      ..quadraticBezierTo(rect.center.dx, rect.bottom - 1, rect.left + 1, rect.bottom + 5)
      ..close();
    canvas
      ..drawPath(shadow, Paint()..color = const Color(0x4014213D))
      ..drawRect(rect, Paint()..color = paper);
    if (writes || item.text.isEmpty) return;
    final text = textOf(item).painter;
    canvas
      ..save()
      ..clipRect(rect);
    text.paint(canvas, Offset(rect.left + NoteText.padding, rect.center.dy - text.height / 2));
    canvas.restore();
  }

  void _paintGlow(Canvas canvas, Item item, double light) {
    final glow = Paint()
      ..color = Coat.yellow.withValues(alpha: Curves.easeOut.transform(light))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 18;
    if (item.kind == Kind.pen) {
      canvas
        ..save()
        ..translate(item.place.dx, item.place.dy)
        ..drawPath(item.line, glow)
        ..restore();
    } else if (item.kind == Kind.arrow) {
      canvas.drawLine(item.place, item.place + item.size, glow);
    } else if (item.kind == Kind.circle) {
      canvas.drawOval(item.rect, glow);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(item.rect, const Radius.circular(6)), glow);
    }
  }

  void _paintFrame(Canvas canvas, Item item, Color color, double width) {
    if (item.kind == Kind.arrow) return;
    final rect = Rect.fromPoints(view.toScreen(item.rect.topLeft), view.toScreen(item.rect.bottomRight));
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(item.hasCorners ? 3 : 8), const Radius.circular(5)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  void _paintHandles(Canvas canvas, Item item, Color color) {
    for (final handle in item.handles) {
      final at = view.toScreen(handle);
      canvas
        ..drawCircle(at, 7, Paint()..color = color)
        ..drawCircle(at, 4.5, Paint()..color = Coat.lining);
    }
  }

  static void _paintPointer(Canvas canvas, Offset at, Color color, String name) {
    final arrow = Path()
      ..moveTo(at.dx, at.dy)
      ..relativeLineTo(1, 21)
      ..relativeLineTo(5.6, -5.4)
      ..relativeLineTo(8, -0.6)
      ..close();
    final text = TextPainter(
      text: TextSpan(text: name, style: Letters.tag),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 160);
    final tag = (at + const Offset(12, 21)) & Size(text.width + 16, text.height + 5);
    canvas
      ..drawPath(
        arrow,
        Paint()
          ..color = Coat.lining
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 4,
      )
      ..drawPath(arrow, Paint()..color = color)
      ..drawRRect(RRect.fromRectAndRadius(tag, const Radius.circular(6)), Paint()..color = color);
    text
      ..paint(canvas, tag.topLeft + const Offset(8, 2.5))
      ..dispose();
  }

  /// What a screen reader says.
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (final item in board.items)
          CustomPainterSemantics(
            // A line that has just begun has no size yet.
            rect: Rect.fromPoints(
              view.toScreen(item.rect.topLeft),
              view.toScreen(item.rect.bottomRight),
            ).inflate(lineWidth),
            properties: SemanticsProperties(label: describe(item), textDirection: TextDirection.ltr),
          ),
      ];

  static String describe(Item item) {
    final color = inks[item.color].name;
    return switch (item.kind) {
      Kind.pen => '$color drawing',
      Kind.note => item.text.isEmpty ? '$color note, empty' : '$color note: ${item.text}',
      Kind.box => '$color box',
      Kind.circle => '$color circle',
      Kind.arrow => '$color arrow',
    };
  }

  @override
  bool shouldRepaint(BoardPainter oldDelegate) => oldDelegate.board != board || oldDelegate.view != view;

  @override
  bool shouldRebuildSemantics(BoardPainter oldDelegate) => true;
}
