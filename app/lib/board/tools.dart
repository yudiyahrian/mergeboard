import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'board.dart';
import 'item.dart';

enum Tool { select, pen, note, box, circle, arrow, eraser }

/// What everybody at this screen has in their hand.
class Tools extends ChangeNotifier {
  Tool get tool => _tool;
  Tool _tool = Tool.select;
  set tool(Tool tool) {
    _tool = tool;
    notifyListeners();
  }

  int get color => _color;
  int _color = 2;
  set color(int color) {
    _color = color;
    notifyListeners();
  }
}

/// What a pointer does from the moment it touches the board until it lets go. All places are on the
/// board, not on the screen.
abstract class Action {
  Action(this.board);

  /// Picks the right one. [reach] is how far something may be away from the pointer.
  static Action start(Board board, Tools tools, Offset at, double reach) {
    final color = tools.color;
    switch (tools.tool) {
      case Tool.pen:
        return Draw(board, color, at);
      case Tool.eraser:
        return Erase(board, reach)..move(at);
      case Tool.note:
        return PutNote(board, tools, at);
      case Tool.box || Tool.circle || Tool.arrow:
        return Stretch(board, tools, at);
      case Tool.select:
        final selected = board.item(board.selected);
        if (selected != null) {
          // The corners first, they may lie outside of it.
          final corner = selected.handles.indexWhere((handle) => (handle - at).distance <= reach * 1.8);
          if (corner >= 0) return Resize(board, selected, corner);
        }
        final item = itemAt(board, at, reach);
        board.selected = item?.at;
        return item == null ? Nothing(board) : Move(board, item, at);
    }
  }

  static Item? itemAt(Board board, Offset at, double reach) =>
      board.items.reversed.where((item) => item.isAt(at, reach)).firstOrNull;

  final Board board;

  void move(Offset at) {}

  void end() => board.finishStep();

  /// Another finger came down, so this was not meant as a change.
  void cancel() => end();
}

class Nothing extends Action {
  Nothing(super.board);
}

class Move extends Action {
  Move(super.board, Item item, Offset at) : _item = item.at, _start = item.place, _grip = at - item.place {
    board.finishStep();
  }

  final int _item;
  final Offset _start;
  final Offset _grip;
  bool _moves = false;

  /// Whether this was only a click so far.
  bool get isStill => !_moves;

  @override
  void move(Offset at) {
    // A click is never quite still.
    if (!_moves && (at - _grip - _start).distance < 3) return;
    _moves = true;
    if (board.item(_item) != null) board.place(_item, at - _grip);
  }

  @override
  void cancel() {
    if (_moves && board.item(_item) != null) board.place(_item, _start);
    end();
  }
}

/// Drags a corner. The one across stays where it is.
class Resize extends Action {
  Resize(super.board, Item item, this._corner) : _item = item.at, _kind = item.kind, _handles = item.handles {
    board.finishStep();
  }

  static const smallest = 40.0;

  final int _item;
  final Kind _kind;
  final List<Offset> _handles;
  final int _corner;

  @override
  void move(Offset at) {
    if (board.item(_item) == null) return;
    if (_kind == Kind.arrow) {
      final (from, to) = _corner == 0 ? (at, _handles[1]) : (_handles[0], at);
      board.place(_item, from);
      board.resize(_item, to - from);
      return;
    }
    final across = _handles[(_corner + 2) % 4];
    double away(double from, double to, bool isHigher) =>
        isHigher ? max(to, from + smallest) : min(to, from - smallest);
    final corner = Offset(
      away(across.dx, at.dx, _handles[_corner].dx > across.dx),
      away(across.dy, at.dy, _handles[_corner].dy > across.dy),
    );
    final rect = Rect.fromPoints(across, corner);
    board.place(_item, rect.topLeft);
    board.resize(_item, rect.size.bottomRight(Offset.zero));
  }
}

class Draw extends Action {
  Draw(super.board, int color, Offset at) : _start = at, _last = at {
    board
      ..selected = null
      ..finishStep();
    _item = board.add(Kind.pen, color, at);
    board.draw(_item, const [Offset.zero]);
  }

  late final int _item;
  final Offset _start;
  Offset _last;

  @override
  void move(Offset at) {
    // Points that are closer than this cannot be seen, but they would have to be sent.
    if ((at - _last).distance < 2.5) return;
    _last = at;
    board.draw(_item, [at - _start]);
  }

  @override
  void cancel() {
    board
      ..remove(_item)
      ..finishStep();
  }
}

class PutNote extends Action {
  PutNote(super.board, this._tools, this._at);

  static const size = Offset(136, 136);

  final Tools _tools;
  final Offset _at;

  @override
  void end() {
    board.finishStep();
    final note = board.add(Kind.note, _tools.color, _at - size / 2, size);
    _tools.tool = Tool.select;
    board.startWriting(note);
  }

  @override
  void cancel() {}
}

/// Draws a box, a circle or an arrow from one corner to the other.
class Stretch extends Action {
  Stretch(super.board, this._tools, this._start) {
    board.selected = null;
  }

  final Tools _tools;
  final Offset _start;
  int? _item;

  @override
  void move(Offset at) {
    final way = at - _start;
    final item = _item;
    if (item == null) {
      if (way.distance < 6) return;
      board.finishStep();
      final kind = switch (_tools.tool) {
        Tool.box => Kind.box,
        Tool.circle => Kind.circle,
        _ => Kind.arrow,
      };
      _item = board.add(kind, _tools.color, _start, way);
    } else if (_tools.tool == Tool.arrow) {
      board.resize(item, way);
    } else {
      final rect = Rect.fromPoints(_start, at);
      board.place(item, rect.topLeft);
      board.resize(item, rect.size.bottomRight(Offset.zero));
    }
  }

  @override
  void end() {
    super.end();
    if (_item == null) return;
    _tools.tool = Tool.select;
    board.selected = _item;
  }

  @override
  void cancel() {
    if (_item != null) board.remove(_item!);
    board.finishStep();
  }
}

class Erase extends Action {
  Erase(super.board, this._reach) {
    board
      ..selected = null
      ..finishStep();
  }

  final double _reach;

  @override
  void move(Offset at) {
    final item = Action.itemAt(board, at, _reach);
    if (item != null) board.remove(item.at);
  }
}
