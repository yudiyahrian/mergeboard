import 'package:flutter/widgets.dart';

/// A yellow raincoat with a white lining, a strong zipper and a striped shirt under it.
abstract final class Coat {
  static const yellow = Color(0xFFFFC72E);
  static const seam = Color(0xFFDE9B00);
  static const navy = Color(0xFF14213D);
  static const navyLight = Color(0xFF2B3C63);
  static const lining = Color(0xFFFFFFFF);
  static const dots = Color(0xFFD5DAE4);
  static const metal = Color(0xFFE9EDF5);
  static const shirt = Color(0xFFE8505B);
}

/// The people at the board. White text can be read on all of them.
const people = [
  Color(0xFFD6293E),
  Color(0xFF1B62D1),
  Color(0xFF0F7A55),
  Color(0xFF8A3FC4),
  Color(0xFFB4480B),
  Color(0xFF0B7285),
];

/// Every color of the core has a strong side for lines and a soft one for paper.
const inks = [
  (name: 'Black', line: Color(0xFF14213D), paper: Color(0xFFE4E8F0)),
  (name: 'Red', line: Color(0xFFD6293E), paper: Color(0xFFFFC9CB)),
  (name: 'Yellow', line: Color(0xFFE58A00), paper: Color(0xFFFFE27A)),
  (name: 'Green', line: Color(0xFF14895B), paper: Color(0xFFB4EBCB)),
  (name: 'Blue', line: Color(0xFF1B62D1), paper: Color(0xFFB9DAFF)),
  (name: 'Purple', line: Color(0xFF8A3FC4), paper: Color(0xFFE2CCFA)),
];

const _familjen = TextStyle(fontFamily: 'Familjen', color: Coat.navy, fontSize: 17, height: 1.25);

abstract final class Letters {
  static const body = _familjen;
  static final bold = _familjen.copyWith(fontWeight: FontWeight.w700);
  static final title = bold.copyWith(fontSize: 30, height: 1, letterSpacing: -0.6);
  static final tag = bold.copyWith(fontSize: 15, height: 1.2, color: Coat.lining);

  /// The handwriting on the board.
  static const note = TextStyle(fontFamily: 'Shantell', color: Coat.navy, height: 1.18);
}
