import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import '../board/board.dart';
import '../board/item.dart';

/// What is on the board when the page opens: two friends plan a weekend outside.
abstract final class Example {
  static const area = Rect.fromLTRB(-256, -182, 256, 182);

  static const question = 'Camping on Saturday?';
  static const soup = 'Bring soup';

  /// Made by somebody who is not at the board anymore, so nobody can undo it.
  static Uint8List make() {
    final board = Board(name: '', color: 0);
    void draw(int color, List<Offset> points) => pen(board, color, points);
    void note(int color, Offset place, String text) {
      final item = board.add(Kind.note, color, place, const Offset(132, 132));
      board.write(item, 0, 0, text);
    }

    draw(3, line(const [Offset(-236, 150), Offset(-90, 146), Offset(60, 152), Offset(232, 146)]));
    draw(1, line(const [Offset(-208, 146), Offset(-108, 14), Offset(-101, 6)]));
    draw(1, line(const [Offset(-116, 6), Offset(-108, 14), Offset(-6, 147)]));
    draw(1, line(const [Offset(-108, 14), Offset(-128, 92), Offset(-146, 144)]));
    draw(1, line(const [Offset(-108, 14), Offset(-92, 90), Offset(-72, 144)]));
    draw(0, cloud(const Offset(150, 48)));
    for (final (x, y) in const [(118.0, 86.0), (142.0, 94.0), (166.0, 86.0), (188.0, 95.0)]) {
      draw(4, line([Offset(x, y), Offset(x - 7, y + 20)]));
    }
    note(2, const Offset(-240, -170), question);
    note(4, const Offset(104, -170), soup);
    board.add(Kind.arrow, 0, const Offset(92, -66), const Offset(-140, 84));

    final saved = board.save();
    board.dispose();
    return saved;
  }

  /// Draws everything at once.
  static void pen(Board board, int color, List<Offset> points) {
    final item = board.add(Kind.pen, color, points.first);
    board.draw(item, [for (final point in points) point - points.first]);
  }

  /// A line through some points, by a hand that is not quite steady.
  static List<Offset> line(List<Offset> corners) {
    final points = <Offset>[];
    var way = corners.first.dx;
    for (var n = 1; n < corners.length; n++) {
      final (from, to) = (corners[n - 1], corners[n]);
      final steps = max(1, (to - from).distance ~/ 9);
      for (var step = n == 1 ? 0 : 1; step <= steps; step++, way += 9) {
        points.add(Offset.lerp(from, to, step / steps)! + Offset(sin(way / 23), sin(way / 17 + 2)) * 0.9);
      }
    }
    return points;
  }

  /// The outline of some balls that lie on a table.
  static List<Offset> cloud(Offset middle) {
    const balls = [(Offset(-32, 4), 21.0), (Offset(-4, -10), 30.0), (Offset(33, 2), 23.0)];
    return [
      for (var part = 0.0; part <= 1.02; part += 1 / 72)
        () {
          final way = Offset.fromDirection(part * 2 * pi + pi / 2);
          var far = 0.0;
          for (final (at, radius) in balls) {
            final along = at.dx * way.dx + at.dy * way.dy;
            final rest = radius * radius - at.distanceSquared + along * along;
            if (rest > 0) far = max(far, along + sqrt(rest));
          }
          // The table.
          if (way.dy > 0 && (way.dx / way.dy * 22).abs() < 42) far = 22 / way.dy;
          return middle + way * far;
        }(),
    ];
  }

  static List<Offset> sun(Offset middle, double radius) => [
    for (var part = 0.0; part <= 1.04; part += 1 / 40)
      middle + Offset.fromDirection(part * 2 * pi - pi / 2, radius + sin(part * 40) * 0.8),
  ];

  /// The rays, one after the other.
  static List<List<Offset>> rays(Offset middle, double radius) => [
    for (var n = 0; n < 8; n++)
      line([
        middle + Offset.fromDirection(n * pi / 4 + 0.2, radius + 9),
        middle + Offset.fromDirection(n * pi / 4 + 0.2, radius + 22),
      ]),
  ];

  /// A fire: three flames in one line, and two logs.
  static List<List<Offset>> fire(Offset at) => [
    line([
      for (final (x, y) in const [
        (-20.0, 0.0),
        (-26.0, -22.0),
        (-14.0, -34.0),
        (-10.0, -22.0),
        (2.0, -54.0),
        (10.0, -24.0),
        (17.0, -36.0),
        (26.0, -18.0),
        (19.0, 0.0),
      ])
        at + Offset(x, y),
    ]),
    line([at + const Offset(-28, 4), at + const Offset(28, 14)]),
    line([at + const Offset(28, 3), at + const Offset(-28, 14)]),
  ];
}
