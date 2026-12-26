import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Shows that something has the keyboard, and turns Enter and Space into a click.
class Press extends StatefulWidget {
  const Press({
    super.key,
    required this.label,
    required this.onPressed,
    required this.builder,
    this.isChosen,
    this.radius = 10,
    this.ring = Coat.navy,
    this.tip,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool isHovered) builder;

  /// Whether it is the chosen one of several, if it is one of several.
  final bool? isChosen;
  final double radius;
  final Color ring;
  final String? tip;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final isOn = widget.onPressed != null;
    final button = FocusableActionDetector(
      enabled: isOn,
      mouseCursor: isOn ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (value) => setState(() => _isHovered = value),
      onShowFocusHighlight: (value) => setState(() => _isFocused = value),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
      child: GestureDetector(
        onTap: widget.onPressed,
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: _isFocused
                ? Border.all(color: widget.ring, width: 3, strokeAlign: BorderSide.strokeAlignOutside)
                : null,
          ),
          child: widget.builder(context, _isHovered && isOn),
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: isOn,
      selected: widget.isChosen,
      label: widget.label,
      onTap: widget.onPressed,
      child: ExcludeSemantics(
        child: widget.tip == null ? button : Tooltip(message: widget.tip!, child: button),
      ),
    );
  }
}

/// A button with a word on it.
class WordButton extends StatelessWidget {
  const WordButton(this.word, {super.key, required this.onPressed, this.isMain = false});

  final String word;
  final VoidCallback? onPressed;
  final bool isMain;

  @override
  Widget build(BuildContext context) => Press(
    label: word,
    onPressed: onPressed,
    builder: (context, isHovered) => Container(
      height: 42,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: isMain
            ? (isHovered ? Coat.navyLight : Coat.navy)
            : Coat.navy.withValues(alpha: isHovered ? 0.1 : 0),
        borderRadius: BorderRadius.circular(10),
        border: isMain ? null : Border.all(color: Coat.navy, width: 2),
      ),
      child: Text(word, style: Letters.bold.copyWith(color: isMain ? Coat.lining : Coat.navy)),
    ),
  );
}

/// A small button with a picture on it.
class IconPress extends StatelessWidget {
  const IconPress(this.icon, {super.key, required this.label, required this.onPressed, this.size = 34});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => Press(
    label: label,
    tip: label,
    onPressed: onPressed,
    builder: (context, isHovered) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Coat.navy.withValues(alpha: isHovered ? 0.1 : 0),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 21, color: Coat.navy.withValues(alpha: onPressed == null ? 0.32 : 1)),
    ),
  );
}
