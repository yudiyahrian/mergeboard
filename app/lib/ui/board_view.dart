import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Action, View;

import '../board/board.dart';
import '../board/item.dart';
import '../board/tools.dart';
import 'board_painter.dart';
import 'buttons.dart';
import 'note_field.dart';
import 'theme.dart';
import 'view.dart';

/// A board on the screen: everything one can see on it and do with it.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.board,
    required this.view,
    required this.tools,
    required this.area,
    this.covered = EdgeInsets.zero,
    this.onTouch,
  });

  final Board board;
  final View view;
  final Tools tools;

  /// What should be on the screen at the start.
  final Rect area;

  /// What is under the buttons.
  final EdgeInsets covered;

  /// Is called before anything is done here.
  final VoidCallback? onTouch;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier(0);
  Duration _last = Duration.zero;

  /// Where the fingers are, on the screen.
  final _fingers = <int, Offset>{};
  Action? _action;
  bool _pans = false;

  /// A note that was selected already before the touch. If the pointer does not move, one can write.
  int? _note;
  int? _shown;
  Size? _room;

  Board get _board => widget.board;
  View get _view => widget.view;

  @override
  void initState() {
    super.initState();
    _board.addListener(_onBoard);
  }

  @override
  void didUpdateWidget(BoardView old) {
    super.didUpdateWidget(old);
    if (old.board == _board) return;
    old.board.removeListener(_onBoard);
    _board.addListener(_onBoard);
    _action = null;
  }

  @override
  void dispose() {
    _board.removeListener(_onBoard);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onBoard() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
    if (_board.writing != _shown) {
      _shown = _board.writing;
      _showNote();
    }
  }

  /// The note in which somebody writes has to be on the screen, also when a keyboard comes up.
  void _showNote() {
    if (!mounted) return;
    final note = _board.item(_board.writing);
    if (note != null) _view.show(note.rect);
  }

  void _onTick(Duration now) {
    final seconds = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (!_board.animate(seconds)) _ticker.stop();
    _frame.value++;
  }

  // ---- pointers

  /// Fingers are bigger than the tip of a mouse pointer.
  double _reach(PointerEvent event) => (event.kind == PointerDeviceKind.touch ? 14 : 6) / _view.scale;

  void _onDown(PointerDownEvent event) {
    widget.onTouch?.call();
    _fingers[event.pointer] = event.localPosition;
    if (_fingers.length > 1) {
      _action?.cancel();
      _action = null;
      _board.pointer = null;
      return;
    }
    _pans = event.buttons & kMiddleMouseButton != 0;
    if (event.buttons & kPrimaryButton == 0) return;
    final at = _view.toBoard(event.localPosition);
    final before = _board.selected;
    _board.pointer = at;
    final action = _action = Action.start(_board, widget.tools, at, _reach(event));
    _pans = action is Nothing;
    final selected = _board.item(_board.selected);
    _note = action is Move && selected?.at == before && selected?.kind == Kind.note ? before : null;
  }

  void _onMove(PointerMoveEvent event) {
    final old = _fingers[event.pointer];
    if (old == null) return;
    if (_fingers.length > 1) {
      _pinch(event.pointer, event.localPosition);
      return;
    }
    _fingers[event.pointer] = event.localPosition;
    final at = _view.toBoard(event.localPosition);
    _board.pointer = at;
    if (_pans) {
      _view.pan(event.localPosition - old);
    } else {
      _action?.move(at);
    }
  }

  /// With two fingers the board follows both of them.
  void _pinch(int finger, Offset to) {
    final (Offset middle, double distance) before = _spread();
    _fingers[finger] = to;
    final after = _spread();
    _view
      ..pan(after.$1 - before.$1)
      ..zoom(after.$1, max(1, after.$2) / max(1, before.$2));
  }

  (Offset, double) _spread() {
    final [first, second, ...] = _fingers.values.toList();
    return ((first + second) / 2, (first - second).distance);
  }

  void _onUp(PointerEvent event) {
    if (_fingers.remove(event.pointer) == null || _fingers.isNotEmpty) return;
    final (action, note) = (_action, _note);
    _action = _note = null;
    event is PointerCancelEvent ? action?.cancel() : action?.end();
    if (note != null && action is Move && action.isStill) _board.startWriting(note);
    if (event.kind == PointerDeviceKind.touch) _board.pointer = null;
  }

  /// If nobody takes the wheel, the browser does something with it. A swipe to the side would even
  /// leave the page.
  void _onSignal(PointerSignalEvent event) =>
      GestureBinding.instance.pointerSignalResolver.register(event, _onWheel);

  void _onWheel(PointerSignalEvent event) {
    if (event is PointerScaleEvent) {
      _view.zoom(event.localPosition, event.scale);
    } else if (event is PointerScrollEvent) {
      final keys = HardwareKeyboard.instance;
      if (keys.isControlPressed || keys.isMetaPressed) {
        _view.zoom(event.localPosition, exp(-event.scrollDelta.dy / 400));
      } else {
        _view.pan(-event.scrollDelta);
      }
    }
  }

  MouseCursor get _cursor => switch (widget.tools.tool) {
    Tool.select => SystemMouseCursors.basic,
    Tool.eraser => SystemMouseCursors.cell,
    _ => SystemMouseCursors.precise,
  };

  // ---- the picture

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final room = space.biggest;
      if (room != _room) {
        _room = room;
        WidgetsBinding.instance.addPostFrameCallback((_) => _showNote());
      }
      _view.fit(room, area: widget.area, covered: widget.covered);
      return ListenableBuilder(
        listenable: Listenable.merge([_board, _view, widget.tools]),
        builder: (context, _) {
          final note = _board.item(_board.writing);
          final selected = _board.item(_board.selected);
          return MouseRegion(
            cursor: _cursor,
            onHover: (event) {
              if (!_board.showsPointer) _board.pointer = _view.toBoard(event.localPosition);
            },
            onExit: (_) {
              if (!_board.showsPointer) _board.pointer = null;
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onDown,
                    onPointerMove: _onMove,
                    onPointerUp: _onUp,
                    onPointerCancel: _onUp,
                    onPointerSignal: _onSignal,
                    // This changes whenever a pointer moves, but the rest of the page does not.
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: BoardPainter(
                          _board,
                          _view,
                          repaint: Listenable.merge([_board, _view, _frame]),
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
                if (note != null)
                  Positioned.fromRect(
                    rect: _view.toScreen(note.rect.topLeft) & note.rect.size,
                    child: Transform.scale(
                      scale: _view.scale,
                      alignment: Alignment.topLeft,
                      child: NoteField(key: ValueKey((_board, note.at)), board: _board, item: note),
                    ),
                  ),
                if (selected != null && _action == null && !_board.showsPointer) _menu(selected, room),
              ],
            ),
          );
        },
      );
    },
  );

  /// What one can do with the selected thing.
  Widget _menu(Item item, Size room) {
    const size = Size(76, 40);
    final rect = Rect.fromPoints(_view.toScreen(item.rect.topLeft), _view.toScreen(item.rect.bottomRight));
    final isAbove = rect.top - size.height - 14 >= 0;
    final top = isAbove ? rect.top - size.height - 14 : rect.bottom + 14;
    double inside(double at, double most) => at.clamp(6, max(6, most));
    return Positioned(
      left: inside(rect.center.dx - size.width / 2, room.width - size.width - 6),
      top: inside(top, room.height - size.height - 6),
      width: size.width,
      height: size.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Coat.lining,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Coat.navy, width: 2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconPress(
              Icons.flip_to_front,
              label: 'Bring to front',
              onPressed: () {
                _board
                  ..finishStep()
                  ..toFront(item.at)
                  ..finishStep();
              },
            ),
            IconPress(
              Icons.delete_outline,
              label: 'Delete',
              onPressed: () {
                _board
                  ..finishStep()
                  ..remove(item.at)
                  ..finishStep();
              },
            ),
          ],
        ),
      ),
    );
  }
}
