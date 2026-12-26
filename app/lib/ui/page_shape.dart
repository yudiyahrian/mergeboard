import 'package:flutter/widgets.dart';

import 'person_bar.dart';
import 'tool_bar.dart';

/// Where everything goes on a screen of this size.
class PageShape {
  PageShape(this.size)
    : isWide = size.width > size.height,
      isSmall = size.width < 600,
      isLow = size.height < 520 && size.width > size.height;

  final Size size;
  final bool isWide;
  final bool isSmall;

  /// A phone that is held sideways. There the tools are at the side.
  final bool isLow;

  /// Whether the news get a line of their own.
  bool get hasTallHeader => !isLow && size.width < 960;

  BarShape get bar => isLow ? BarShape.twoColumns : (size.width < 680 ? BarShape.twoRows : BarShape.oneRow);

  double get edge => isSmall || isLow ? 14 : 26;

  double get headerHeight => isLow ? 46 : (hasTallHeader ? 88 : 68);

  /// Where the coat lies on the page.
  Rect get coat => Rect.fromLTRB(
    isLow ? 126 : edge,
    headerHeight + 12,
    size.width - edge,
    size.height - (isLow ? 14 : (bar == BarShape.twoRows ? 110 : 88)),
  );

  Rect get header => Rect.fromLTRB(isLow ? 14 : edge, 0, size.width - edge, headerHeight);

  Rect get tools => isLow
      ? Rect.fromLTRB(10, coat.top - 4, 110, size.height - 10)
      : Rect.fromLTRB(
          edge,
          coat.bottom + 12,
          size.width - edge,
          size.height - (bar == BarShape.twoRows ? 8 : 14),
        );

  double get zipper => isSmall || isLow ? 32 : 42;

  /// Whether the name and the buttons of a person are one below the other.
  bool get hasColumns => isSmall && !isWide;

  static const _air = 8.0;

  /// How much of a board is under those buttons.
  EdgeInsets covered({required bool isFirst, required double gap}) {
    if (hasColumns) {
      return EdgeInsets.fromLTRB(PersonBar.columnWidth, isFirst ? _air : gap, _air, isFirst ? gap : _air);
    }
    if (isWide) {
      return EdgeInsets.fromLTRB(isFirst ? _air : gap, PersonBar.rowHeight, isFirst ? gap : _air, _air);
    }
    return EdgeInsets.fromLTRB(
      _air,
      isFirst ? PersonBar.rowHeight : gap,
      _air,
      isFirst ? gap : PersonBar.rowHeight,
    );
  }
}
