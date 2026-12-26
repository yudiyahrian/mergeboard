import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../board/board.dart';
import '../board/item.dart';
import 'board_painter.dart';
import 'theme.dart';

/// Where somebody writes in a note. Others can write in the same note at the same time.
class NoteField extends StatefulWidget {
  const NoteField({super.key, required this.board, required this.item});

  static const mostLetters = 300;

  final Board board;
  final Item item;

  @override
  State<NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<NoteField> {
  late final _field = TextEditingController(text: widget.item.text);
  final _focus = FocusNode();

  /// What the field contained the last time.
  late TextEditingValue _last;

  Board get _board => widget.board;

  @override
  void initState() {
    super.initState();
    _field.selection = TextSelection.collapsed(offset: _field.text.length);
    _last = _field.value;
    _tellCursor(_last);
    _field.addListener(_onField);
    _board.addListener(_onBoard);
    _focus
      ..addListener(_onFocus)
      ..requestFocus();
  }

  @override
  void dispose() {
    _board.removeListener(_onBoard);
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus && _board.writing == widget.item.at) _board.stopWriting();
  }

  /// Unicode characters up to a place in a text. Dart counts an emoji twice, the core does not.
  static int _count(String text, int end) => text.substring(0, end).runes.length;

  /// The opposite: the place after so many Unicode characters.
  static int _place(String text, int count) => String.fromCharCodes(text.runes.take(count)).length;

  void _tellCursor(TextEditingValue value) {
    final (text, cursor) = (value.text, value.selection);
    if (!cursor.isValid) return;
    _board.setCursor(widget.item.at, _count(text, cursor.baseOffset), _count(text, cursor.extentOffset));
  }

  /// I have written something, or moved the cursor.
  void _onField() {
    final (old, now) = (_last, _field.value);
    if (old == now) return;
    _last = now;
    if (old.text != now.text) {
      final (at, cut, text) = difference(old.text, now.text, now.selection.extentOffset);
      _board.write(widget.item.at, _count(old.text, at), old.text.substring(at, at + cut).runes.length, text);
      // Every word can be undone on its own.
      if (text.contains(RegExp(r'\s'))) _board.finishStep();
    }
    _tellCursor(now);
  }

  /// Something on the board is new. If somebody else has written in this note, the core knows where
  /// my cursor is now.
  void _onBoard() {
    final item = _board.item(widget.item.at);
    if (item == null || item.text == _field.text) return;
    final (from, to) = item.cursor ?? (0, 0);
    _last = TextEditingValue(
      text: item.text,
      selection: TextSelection(baseOffset: _place(item.text, from), extentOffset: _place(item.text, to)),
    );
    _field.value = _last;
  }

  void _undo(VoidCallback undo) {
    _board.finishStep();
    undo();
  }

  @override
  Widget build(BuildContext context) {
    final rect = widget.item.rect;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _board.stopWriting,
        // The browser would undo what others have written, too.
        for (final mac in [false, true]) ...{
          SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac): () => _undo(_board.undo),
          SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac, shift: true): () =>
              _undo(_board.redo),
          SingleActivator(LogicalKeyboardKey.keyY, control: !mac, meta: mac): () => _undo(_board.redo),
        },
      },
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: NoteText.padding),
          child: Center(
            child: TextField(
              controller: _field,
              focusNode: _focus,
              style: Letters.note.copyWith(fontSize: NoteText(widget.item.text, rect.size).size),
              strutStyle: StrutStyle.disabled,
              textAlign: TextAlign.center,
              maxLines: null,
              cursorColor: people[_board.color],
              decoration: const InputDecoration.collapsed(hintText: 'Write'),
              inputFormatters: [LengthLimitingTextInputFormatter(NoteField.mostLetters)],
            ),
          ),
        ),
      ),
    );
  }
}

/// What has to be done to turn one text into the other: where, how many letters go, and what comes
/// instead. If a letter was typed twice, only the [cursor] tells which of them is the new one.
(int, int, String) difference(String old, String now, int cursor) {
  bool isPair(String text, int at) => at > 0 && at < text.length && (text.codeUnitAt(at) & 0xfc00) == 0xdc00;

  final after = cursor < 0 ? now.length : now.length - cursor;
  var end = 0;
  while (end < after &&
      end < old.length &&
      old.codeUnitAt(old.length - 1 - end) == now.codeUnitAt(now.length - 1 - end)) {
    end++;
  }
  while (end > 0 && (isPair(old, old.length - end) || isPair(now, now.length - end))) {
    end--;
  }
  var start = 0;
  while (start < old.length - end &&
      start < now.length - end &&
      old.codeUnitAt(start) == now.codeUnitAt(start)) {
    start++;
  }
  while (isPair(old, start) || isPair(now, start)) {
    start--;
  }
  return (start, old.length - end - start, now.substring(start, now.length - end));
}
