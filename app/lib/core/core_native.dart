import 'dart:ffi';
import 'dart:typed_data';

import 'core.dart';

final class _Desk extends Opaque {}

@Native<Pointer<_Desk> Function(Uint32, Uint32)>(symbol: 'mergeboard_open')
external Pointer<_Desk> _open(int high, int low);

@Native<Void Function(Pointer<_Desk>)>(symbol: 'mergeboard_close')
external void _close(Pointer<_Desk> desk);

@Native<Pointer<Uint8> Function(Pointer<_Desk>, Size)>(symbol: 'mergeboard_paper')
external Pointer<Uint8> _paper(Pointer<_Desk> desk, int length);

@Native<Size Function(Pointer<_Desk>)>(symbol: 'mergeboard_ask')
external int _ask(Pointer<_Desk> desk);

@Native<Pointer<Uint8> Function(Pointer<_Desk>)>(symbol: 'mergeboard_answer')
external Pointer<Uint8> _answer(Pointer<_Desk> desk);

/// The library is a part of the app, so there is nothing to wait for.
Future<void> loadCore() async {}

Core openCore(int high, int low) => _NativeCore(_open(high, low));

class _NativeCore implements Core {
  _NativeCore(this._desk);

  final Pointer<_Desk> _desk;

  @override
  Uint8List ask(Uint8List request) {
    _paper(_desk, request.length).asTypedList(request.length).setAll(0, request);
    final length = _ask(_desk);
    return Uint8List.fromList(_answer(_desk).asTypedList(length));
  }

  @override
  void close() => _close(_desk);
}
