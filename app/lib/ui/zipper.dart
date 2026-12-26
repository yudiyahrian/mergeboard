import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'theme.dart';

/// Where the two sides of the zipper are. Everything here is told for a zipper that hangs down, one
/// that lies on its side is the same with x and y swapped.
class Seam {
  const Seam({required this.length, required this.width, required this.opened});

  /// From the top of the coat to the bottom.
  final double length;

  /// How wide the closed zipper is.
  final double width;

  /// 0 is closed and 1 is open.
  final double opened;

  static const _top = 26.0;
  static const _bottom = 74.0;

  /// The way of the slider.
  double get way => max(1, length - _top - _bottom);

  /// How far down the slider is.
  double get slider => _top + way * opened;

  /// How far a side is away from the middle. Above the slider the coat falls open.
  double gap(double y) => y >= slider ? 0 : widestGap(width) * (1 - exp((y - slider) / 70));

  /// Small screens have small zippers, and there the board needs the room.
  static double widestGap(double width) => width > 38 ? width * 0.8 : width * 0.5;

  /// The line of one side, from the top to the bottom.
  Path side(double sign, double away) {
    final line = Path()..moveTo(sign * (gap(0) + away), 0);
    for (var y = 6.0; y < slider; y += 6) {
      line.lineTo(sign * (gap(y) + away), y);
    }
    return line
      ..lineTo(sign * away, slider)
      ..lineTo(sign * away, length);
  }
}

/// A board ends where the zipper begins, also when that one is open.
class BoardShape extends CustomClipper<Path> {
  BoardShape({required this.slider, required this.zipper, required this.axis, required this.isFirst})
    : super(reclip: slider);

  static const radius = Radius.circular(20);

  final Animation<double> slider;

  /// How wide the zipper is.
  final double zipper;

  /// The direction of the zipper.
  final Axis axis;

  /// Whether the board is on the left, or above.
  final bool isFirst;

  @override
  Path getClip(Size size) {
    final isDown = axis == Axis.vertical;
    final seam = Seam(length: isDown ? size.height : size.width, width: zipper, opened: slider.value);
    // The middle of the zipper, from the corner of this board.
    final middle = isFirst ? (isDown ? size.width : size.height) + zipper / 2 : -zipper / 2;
    final sign = isFirst ? -1.0 : 1.0;
    final edge = seam.side(sign, zipper / 2)
      ..lineTo(sign * 9999, seam.length)
      ..lineTo(sign * 9999, 0)
      ..close();
    final outline = Path()
      ..addRRect(
        isDown
            ? RRect.fromRectAndCorners(
                Offset.zero & size,
                topLeft: isFirst ? radius : Radius.zero,
                bottomLeft: isFirst ? radius : Radius.zero,
                topRight: isFirst ? Radius.zero : radius,
                bottomRight: isFirst ? Radius.zero : radius,
              )
            : RRect.fromRectAndCorners(
                Offset.zero & size,
                topLeft: isFirst ? radius : Radius.zero,
                topRight: isFirst ? radius : Radius.zero,
                bottomLeft: isFirst ? Radius.zero : radius,
                bottomRight: isFirst ? Radius.zero : radius,
              ),
      );
    return Path.combine(PathOperation.intersect, outline, edge.transform(_place(axis, middle)));
  }

  @override
  bool shouldReclip(BoardShape oldClipper) =>
      oldClipper.zipper != zipper || oldClipper.axis != axis || oldClipper.isFirst != isFirst;
}

/// Moves something to the middle of the zipper, and lays it on its side if necessary.
Float64List _place(Axis axis, double middle) => axis == Axis.vertical
    ? (Matrix4.translationValues(middle, 0, 0)).storage
    : (Matrix4(0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, middle, 0, 1)).storage;

/// Connects the two boards. Closed means online.
class Zipper extends StatefulWidget {
  const Zipper({
    super.key,
    required this.slider,
    required this.axis,
    required this.width,
    required this.onPressed,
    required this.onLetGo,
  });

  final AnimationController slider;
  final Axis axis;
  final double width;

  /// Somebody wants it to go to the other end.
  final VoidCallback onPressed;

  /// Somebody has dragged it and lets go now.
  final VoidCallback onLetGo;

  @override
  State<Zipper> createState() => _ZipperState();
}

class _ZipperState extends State<Zipper> {
  bool _isHeld = false;

  void _drag(double way, double length) {
    final seam = Seam(length: length, width: widget.width, opened: 0);
    widget.slider.value += way / seam.way;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final isDown = widget.axis == Axis.vertical;
      final length = isDown ? space.maxHeight : space.maxWidth;
      void start(DragStartDetails _) => setState(() => _isHeld = true);
      void end([Object? _]) {
        setState(() => _isHeld = false);
        widget.onLetGo();
      }

      return AnimatedBuilder(
        animation: widget.slider,
        builder: (context, _) {
          final seam = Seam(length: length, width: widget.width, opened: widget.slider.value);
          final isClosed = widget.slider.value < 0.5;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _ZipperPainter(widget.slider, widget.axis, widget.width)),
                ),
              ),
              Positioned(
                left: isDown ? (space.maxWidth - 56) / 2 : seam.slider - 26,
                top: isDown ? seam.slider - 26 : (space.maxHeight - 56) / 2,
                width: isDown ? 56 : 100,
                height: isDown ? 100 : 56,
                child: GestureDetector(
                  onVerticalDragStart: isDown ? start : null,
                  onVerticalDragUpdate: isDown ? (drag) => _drag(drag.delta.dy, length) : null,
                  onVerticalDragEnd: isDown ? end : null,
                  onVerticalDragCancel: isDown && _isHeld ? end : null,
                  onHorizontalDragStart: isDown ? null : start,
                  onHorizontalDragUpdate: isDown ? null : (drag) => _drag(drag.delta.dx, length),
                  onHorizontalDragEnd: isDown ? null : end,
                  onHorizontalDragCancel: !isDown && _isHeld ? end : null,
                  child: Press(
                    label: isClosed ? 'Open the zipper to go offline' : 'Close the zipper to go online',
                    tip: isClosed ? 'Open to go offline' : 'Close to go online',
                    radius: 16,
                    onPressed: widget.onPressed,
                    builder: (context, isHovered) =>
                        CustomPaint(painter: _SliderPainter(widget.axis, isLight: isHovered || _isHeld)),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// The two bands with their teeth, and what one sees between them when the coat is open.
class _ZipperPainter extends CustomPainter {
  _ZipperPainter(this.slider, this.axis, this.width) : super(repaint: slider);

  final Animation<double> slider;
  final Axis axis;
  final double width;

  static const _pitch = 13.0;

  @override
  void paint(Canvas canvas, Size size) {
    final isDown = axis == Axis.vertical;
    final seam = Seam(length: isDown ? size.height : size.width, width: width, opened: slider.value);
    canvas
      ..save()
      ..clipRect(isDown ? Rect.fromLTRB(-999, 0, 999, size.height) : Rect.fromLTRB(0, -999, size.width, 999))
      ..transform(_place(axis, (isDown ? size.width : size.height) / 2));
    _paintShirt(canvas, seam);
    for (final sign in const [-1.0, 1.0]) {
      _paintSide(canvas, seam, sign);
    }
    canvas.restore();
  }

  void _paintShirt(Canvas canvas, Seam seam) {
    final opening = Path.combine(
      PathOperation.intersect,
      seam.side(-1, 2)
        ..lineTo(999, seam.length)
        ..lineTo(999, 0)
        ..close(),
      seam.side(1, 2)
        ..lineTo(-999, seam.length)
        ..lineTo(-999, 0)
        ..close(),
    );
    canvas
      ..save()
      ..clipPath(opening)
      ..drawRect(Rect.fromLTRB(-width * 2, 0, width * 2, seam.slider), Paint()..color = Coat.lining);
    final stripe = Paint()..color = Coat.shirt;
    for (var y = 9.0; y < seam.slider; y += 30) {
      canvas.drawRect(Rect.fromLTWH(-width * 2, y, width * 4, 13), stripe);
    }
    canvas.restore();
  }

  void _paintSide(Canvas canvas, Seam seam, double sign) {
    canvas.drawPath(
      seam.side(sign, width / 4),
      Paint()
        ..color = Coat.navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = width / 2 + 1,
    );
    final metal = Paint()..color = Coat.metal;
    for (var y = sign < 0 ? _pitch / 2 : _pitch; y < seam.length; y += _pitch) {
      final gap = seam.gap(y);
      final slope = atan((seam.gap(y + 1) - seam.gap(y - 1)) / 2);
      canvas
        ..save()
        ..translate(sign * gap, y)
        ..rotate(-sign * slope)
        ..drawRRect(
          RRect.fromRectAndRadius(
            // The teeth of both sides reach over the middle, that is why it holds.
            sign < 0 ? const Rect.fromLTRB(-8, -2.8, 5, 2.8) : const Rect.fromLTRB(-5, -2.8, 8, 2.8),
            const Radius.circular(2),
          ),
          metal,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ZipperPainter oldDelegate) =>
      oldDelegate.slider != slider || oldDelegate.axis != axis || oldDelegate.width != width;
}

class _SliderPainter extends CustomPainter {
  _SliderPainter(this.axis, {required this.isLight});

  final Axis axis;
  final bool isLight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.transform(_place(axis, (axis == Axis.vertical ? size.width : size.height) / 2));
    final line = Paint()
      ..color = Coat.navy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      ..moveTo(-17, 5)
      ..quadraticBezierTo(0, -1, 17, 5)
      ..lineTo(19, 18)
      ..lineTo(12, 42)
      ..lineTo(-12, 42)
      ..lineTo(-19, 18)
      ..close();
    final tab = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-10, 22, 10, 92), const Radius.circular(9)))
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-3.5, 66, 3.5, 84), const Radius.circular(4)));
    canvas
      ..drawPath(body, Paint()..color = Coat.metal)
      ..drawPath(body, line)
      ..drawPath(tab, Paint()..color = isLight ? const Color(0xFFFFE08A) : Coat.yellow)
      ..drawPath(tab, line)
      ..drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTRB(-6, 13, 6, 31), const Radius.circular(4)),
        Paint()..color = Coat.navy,
      );
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.isLight != isLight || oldDelegate.axis != axis;
}

/// The seam around a board: a dashed line on the coat, where the lining is sewn on.
class SeamPainter extends CustomPainter {
  const SeamPainter(this.outline);

  final RRect outline;

  @override
  void paint(Canvas canvas, Size size) {
    final thread = Paint()
      ..color = Coat.seam
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    for (final line in (Path()..addRRect(outline)).computeMetrics()) {
      final count = (line.length / 15).round();
      for (var n = 0; n < count; n++) {
        final start = line.length * n / count;
        canvas.drawPath(line.extractPath(start, start + 8), thread);
      }
    }
  }

  @override
  bool shouldRepaint(SeamPainter oldDelegate) => oldDelegate.outline != outline;
}
