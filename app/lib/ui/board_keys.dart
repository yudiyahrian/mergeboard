import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../board/board.dart';
import '../board/item.dart';
import '../board/tools.dart';

/// Everything that also works with the keyboard.
class BoardKeys extends StatelessWidget {
  const BoardKeys({
    super.key,
    required this.focus,
    required this.board,
    required this.tools,
    required this.onSpace,
    required this.child,
  });

  final FocusNode focus;

  /// The board that was used last.
  final ValueGetter<Board> board;
  final Tools tools;
  final VoidCallback onSpace;
  final Widget child;

  static final _tools = {
    LogicalKeyboardKey.keyV: Tool.select,
    LogicalKeyboardKey.keyP: Tool.pen,
    LogicalKeyboardKey.keyN: Tool.note,
    LogicalKeyboardKey.keyB: Tool.box,
    LogicalKeyboardKey.keyC: Tool.circle,
    LogicalKeyboardKey.keyA: Tool.arrow,
    LogicalKeyboardKey.keyE: Tool.eraser,
  };

  static final _ways = {
    LogicalKeyboardKey.arrowLeft: const Offset(-8, 0),
    LogicalKeyboardKey.arrowRight: const Offset(8, 0),
    LogicalKeyboardKey.arrowUp: const Offset(0, -8),
    LogicalKeyboardKey.arrowDown: const Offset(0, 8),
  };

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final board = this.board();
    // Letters belong to the note while somebody is writing.
    if (event is KeyUpEvent || board.writing != null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keys.isControlPressed || keys.isMetaPressed) {
      if (key == LogicalKeyboardKey.keyZ) {
        keys.isShiftPressed ? board.redo() : board.undo();
      } else if (key == LogicalKeyboardKey.keyY) {
        board.redo();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed) return KeyEventResult.ignored;

    if (_tools[key] case final tool?) {
      tools.tool = tool;
      return KeyEventResult.handled;
    }
    // The other keys belong to a button, if one was reached with Tab.
    if (!focus.hasPrimaryFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) onSpace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      tools.tool = Tool.select;
      board.selected = null;
      return KeyEventResult.handled;
    }
    final item = board.item(board.selected);
    if (item == null) return KeyEventResult.ignored;
    if (_ways[key] case final way?) {
      if (event is KeyDownEvent) board.finishStep();
      board.place(item.at, item.place + way);
    } else if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      board
        ..finishStep()
        ..remove(item.at)
        ..finishStep();
    } else if (key == LogicalKeyboardKey.enter && item.kind == Kind.note) {
      board.startWriting(item.at);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: focus, autofocus: true, onKeyEvent: _onKey, child: child);
}
