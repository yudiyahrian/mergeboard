import 'dart:math';

import 'package:flutter/widgets.dart';

/// Which part of the endless board is on the screen.
class View extends ChangeNotifier {
  static const smallest = 0.2;
  static const biggest = 4.0;

  double get scale => _scale;
  double _scale = 1;

  /// Where the middle of the board is on the screen.
  Offset get middle => _middle;
  Offset _middle = Offset.zero;

  Size? _size;
  EdgeInsets _covered = EdgeInsets.zero;

  /// Tells how much room there is, and how much of it lies under buttons. The first time, the
  /// [area] gets on the screen. Later, what is in the middle stays there.
  void fit(Size size, {required Rect area, required EdgeInsets covered}) {
    final old = _size;
    _size = size;
    _covered = covered;
    if (old == null) {
      _frame(area);
    } else if (old != size) {
      _middle += size.center(Offset.zero) - old.center(Offset.zero);
    }
  }

  /// Gets all of this on the screen, but not bigger than it is.
  void frame(Rect area) {
    if (_size == null) return;
    _frame(area);
    notifyListeners();
  }

  void _frame(Rect area) {
    final room = _covered.deflateRect(Offset.zero & _size!);
    _scale = max(smallest, [1.0, room.width / area.width, room.height / area.height].reduce(min));
    _middle = room.center - area.center * _scale;
  }

  /// Moves just as far as necessary to have all of this on the screen.
  void show(Rect rect) {
    final size = _size;
    if (size == null) return;
    final on = Rect.fromPoints(toScreen(rect.topLeft), toScreen(rect.bottomRight)).inflate(14);
    double way(double from, double to, double room) =>
        to - from > room ? (room - to - from) / 2 : max(0, -from) + min(0, room - to);
    final move = Offset(way(on.left, on.right, size.width), way(on.top, on.bottom, size.height));
    if (move != Offset.zero) pan(move);
  }

  Offset toBoard(Offset point) => (point - _middle) / _scale;

  Offset toScreen(Offset point) => point * _scale + _middle;

  void pan(Offset way) {
    _middle += way;
    notifyListeners();
  }

  /// The point under the pointer stays there.
  void zoom(Offset at, double factor) {
    final scale = (_scale * factor).clamp(smallest, biggest);
    _middle = at + (_middle - at) * (scale / _scale);
    _scale = scale;
    notifyListeners();
  }
}
