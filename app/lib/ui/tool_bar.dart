import 'package:material_ui/material_ui.dart';

import '../board/tools.dart';
import 'buttons.dart';
import 'theme.dart';

/// How the tools and the colors are arranged.
enum BarShape { oneRow, twoRows, twoColumns }

/// The tools and the colors. [onColor] also paints whatever is selected.
class ToolBar extends StatelessWidget {
  const ToolBar({super.key, required this.tools, required this.shape, required this.onColor});

  final Tools tools;
  final BarShape shape;
  final ValueChanged<int> onColor;

  static (Widget Function(Color), String, String) _look(Tool tool) {
    Widget Function(Color) icon(IconData icon) =>
        (color) => Icon(icon, size: 24, color: color);
    return switch (tool) {
      Tool.select => (icon(Icons.near_me), 'Select', 'V'),
      Tool.pen => (icon(Icons.edit), 'Pen', 'P'),
      Tool.note => (icon(Icons.sticky_note_2), 'Note', 'N'),
      Tool.box => (icon(Icons.rectangle_outlined), 'Box', 'B'),
      Tool.circle => (icon(Icons.circle_outlined), 'Circle', 'C'),
      Tool.arrow => (icon(Icons.north_east), 'Arrow', 'A'),
      Tool.eraser => (
        (color) => CustomPaint(size: const Size.square(24), painter: _Eraser(color)),
        'Eraser',
        'E',
      ),
    };
  }

  /// How big a button is.
  Size get _button => switch (shape) {
    BarShape.oneRow => const Size(48, 48),
    BarShape.twoRows => const Size(46, 38),
    BarShape.twoColumns => const Size(44, 36),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tools,
    builder: (context, _) {
      final buttons = Tool.values.map(_tool).toList();
      final colors = [for (var color = 0; color < inks.length; color++) _color(color)];
      Widget share(Axis axis, List<Widget> children) => Flex(
        direction: axis,
        children: [for (final child in children) Expanded(child: Center(child: child))],
      );
      return Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Coat.navy, borderRadius: BorderRadius.circular(16)),
        child: switch (shape) {
          BarShape.oneRow => Row(
            mainAxisSize: MainAxisSize.min,
            children: [...buttons, const SizedBox(width: 14), ...colors],
          ),
          BarShape.twoRows => Column(
            mainAxisSize: MainAxisSize.min,
            children: [share(Axis.horizontal, buttons), share(Axis.horizontal, colors)],
          ),
          BarShape.twoColumns => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: _button.width, child: share(Axis.vertical, buttons)),
              SizedBox(width: _button.width, child: share(Axis.vertical, colors)),
            ],
          ),
        },
      );
    },
  );

  Widget _tool(Tool tool) {
    final (icon, name, key) = _look(tool);
    final isChosen = tools.tool == tool;
    return Press(
      label: name,
      tip: '$name ($key)',
      isChosen: isChosen,
      ring: Coat.yellow,
      onPressed: () => tools.tool = tool,
      builder: (context, isHovered) => Container(
        width: _button.width,
        height: _button.height,
        decoration: BoxDecoration(
          color: isChosen ? Coat.yellow : (isHovered ? Coat.navyLight : Coat.navy),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(child: icon(isChosen ? Coat.navy : Coat.lining)),
      ),
    );
  }

  Widget _color(int color) {
    final (:name, :line, :paper) = inks[color];
    final isChosen = tools.color == color;
    final size = isChosen ? 34.0 : 26.0;
    return Press(
      label: name,
      tip: name,
      isChosen: isChosen,
      radius: 22,
      ring: Coat.yellow,
      onPressed: () {
        tools.color = color;
        onColor(color);
      },
      builder: (context, isHovered) => SizedBox(
        width: 42,
        height: _button.height,
        child: Center(
          child: Container(
            width: isHovered && !isChosen ? 30 : size,
            height: isHovered && !isChosen ? 30 : size,
            decoration: BoxDecoration(
              color: paper,
              shape: BoxShape.circle,
              border: Border.all(color: isChosen ? Coat.yellow : Coat.navy, width: 3),
            ),
            child: Center(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: line, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Material has many icons, but no eraser.
class _Eraser extends CustomPainter {
  const _Eraser(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(10, 21), const Offset(21, 21), line)
      ..save()
      ..translate(11.5, 11.5)
      ..rotate(-0.8);
    final block = RRect.fromRectAndRadius(const Rect.fromLTRB(-9, -5, 9, 5), const Radius.circular(2.5));
    canvas
      ..drawRRect(block, line)
      ..clipRRect(block)
      ..drawRect(const Rect.fromLTRB(-2, -5, 9, 5), Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_Eraser oldDelegate) => oldDelegate.color != color;
}
