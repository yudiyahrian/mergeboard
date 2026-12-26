import 'dart:math';
import 'dart:ui';

import '../core/bytes.dart';

/// The same order as in `core/src/item.rs`.
enum Kind { pen, note, box, circle, arrow }

/// How wide a pen and an outline are, in board pixels.
const lineWidth = 3.5;

/// Something on the board, as the core described it the last time.
class Item {
  Item({
    required this.at,
    required this.id,
    required this.kind,
    this.isGone = false,
    this.color = 0,
    this.order = 0,
    this.time = 0,
    this.place = Offset.zero,
    this.size = Offset.zero,
    this.path = const [],
    this.text = '',
    this.cursor,
  });

  factory Item.read(ByteReader from) {
    final at = from.number();
    final time = from.number();
    return Item(
      at: at,
      time: time,
      id: '$time ${personName(from.raw(8))}',
      kind: Kind.values[from.byte()],
      isGone: from.flag(),
      color: from.byte(),
      order: from.integer(),
      place: from.point(),
      size: from.point(),
      path: List.generate(from.number(), (_) => from.point(), growable: false),
      text: from.text(),
      cursor: from.flag() ? (from.number(), from.number()) : null,
    );
  }

  /// Its number on this board. On another board the same thing has another one.
  final int at;

  /// Its name for everybody.
  final String id;
  final Kind kind;
  final bool isGone;
  final int color;
  final int order;
  final int time;
  final Offset place;

  /// For an arrow, the way from its start to its tip. A pen has none.
  final Offset size;

  /// The points of a pen, seen from [place].
  final List<Offset> path;
  final String text;

  /// Where I am writing, in Unicode characters.
  final (int, int)? cursor;

  bool get hasCorners => kind == Kind.note || kind == Kind.box || kind == Kind.circle;

  late final Rect rect = kind == Kind.pen
      ? path.fold(place & Size.zero, (rect, point) => rect.expandToInclude((place + point) & Size.zero))
      : Rect.fromPoints(place, place + size);

  /// The corners that can be dragged. An arrow has two ends.
  late final List<Offset> handles = switch (kind) {
    Kind.pen => const [],
    Kind.arrow => [place, place + size],
    _ => [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft],
  };

  /// A smooth line through the points.
  late final Path line = () {
    final line = Path();
    if (path.isEmpty) return line;
    line.moveTo(path.first.dx, path.first.dy);
    // A single point is a dot.
    if (path.length == 1) line.lineTo(path.first.dx + 0.01, path.first.dy);
    for (var n = 1; n < path.length - 1; n++) {
      final middle = (path[n] + path[n + 1]) / 2;
      line.quadraticBezierTo(path[n].dx, path[n].dy, middle.dx, middle.dy);
    }
    if (path.length > 1) line.lineTo(path.last.dx, path.last.dy);
    return line;
  }();

  /// Whether a pointer is on it. [reach] is how far away it may be.
  bool isAt(Offset point, double reach) {
    if (!rect.inflate(reach + lineWidth).contains(point)) return false;
    final from = point - place;
    return switch (kind) {
      Kind.note || Kind.box => rect.inflate(reach / 2).contains(point),
      Kind.circle => () {
        final away = point - rect.center;
        final (x, y) = (away.dx / (rect.width / 2 + reach / 2), away.dy / (rect.height / 2 + reach / 2));
        return x * x + y * y <= 1;
      }(),
      Kind.arrow => _distance(from, Offset.zero, size) <= reach + lineWidth,
      Kind.pen =>
        path.length == 1 ||
            [for (var n = 1; n < path.length; n++) _distance(from, path[n - 1], path[n])]
                .any((distance) => distance <= reach + lineWidth),
    };
  }

  /// From the back to the front, the same for everybody.
  static int byDepth(Item a, Item b) {
    if (a.order != b.order) return a.order.compareTo(b.order);
    return a.time != b.time ? a.time.compareTo(b.time) : a.id.compareTo(b.id);
  }
}

/// From a point to a straight line between two others.
double _distance(Offset point, Offset from, Offset to) {
  final way = to - from;
  final length = way.distanceSquared;
  if (length == 0) return (point - from).distance;
  final along = ((point - from).dx * way.dx + (point - from).dy * way.dy) / length;
  return (point - from - way * min(1, max(0, along))).distance;
}

/// The number of a person is too long for JavaScript, so it is a text here. The highest digits come
/// first, and names compare like the numbers do.
String personName(List<int> bytes) =>
    bytes.reversed.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
