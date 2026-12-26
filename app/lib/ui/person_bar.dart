import 'package:material_ui/material_ui.dart';

import '../board/board.dart';
import 'buttons.dart';
import 'theme.dart';

/// Whose board this is, what they can take back, and how much waits for a connection.
class PersonBar extends StatelessWidget {
  const PersonBar({
    super.key,
    required this.board,
    required this.isOnline,
    this.isColumn = false,
    this.isMirrored = false,
  });

  /// How much room a column takes.
  static const columnWidth = 62.0;
  static const rowHeight = 44.0;

  final Board board;
  final bool isOnline;
  final bool isColumn;

  /// A row that starts on the right side.
  final bool isMirrored;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: board,
    builder: (context, _) {
      final waiting = board.waiting == 0 ? 'Offline' : '${board.waiting} waiting';
      final buttons = [
        IconPress(Icons.undo, label: 'Undo', onPressed: board.canUndo ? board.undo : null),
        IconPress(Icons.redo, label: 'Redo', onPressed: board.canRedo ? board.redo : null),
      ];
      final name = NameTag(board.name, color: board.color);
      final small = Letters.body.copyWith(fontSize: isColumn ? 14 : 15, height: 1.1);
      if (isColumn) {
        return SizedBox(
          width: columnWidth - 10,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              name,
              const SizedBox(height: 4),
              ...buttons,
              if (!isOnline) Text(waiting, style: small, textAlign: TextAlign.center),
            ],
          ),
        );
      }
      return Row(
        textDirection: isMirrored ? TextDirection.rtl : TextDirection.ltr,
        mainAxisSize: MainAxisSize.min,
        children: [
          name,
          const SizedBox(width: 4),
          Row(children: buttons),
          const SizedBox(width: 6),
          if (!isOnline) Text(waiting, style: small),
        ],
      );
    },
  );
}

class NameTag extends StatelessWidget {
  const NameTag(this.name, {super.key, required this.color});

  final String name;
  final int color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(9, 3, 9, 5),
    decoration: BoxDecoration(color: people[color], borderRadius: BorderRadius.circular(7)),
    child: Text(name, style: Letters.tag, maxLines: 1, softWrap: false),
  );
}
