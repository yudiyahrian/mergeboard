import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'core.dart';

extension type _Memory(JSObject _) implements JSObject {
  external JSArrayBuffer get buffer;
}

extension type _Exports(JSObject _) implements JSObject {
  external _Memory get memory;

  @JS('mergeboard_open')
  external int open(int high, int low);

  @JS('mergeboard_close')
  external void close(int desk);

  @JS('mergeboard_paper')
  external int paper(int desk, int length);

  @JS('mergeboard_ask')
  external int ask(int desk);

  @JS('mergeboard_answer')
  external int answer(int desk);
}

extension type _Instance(JSObject _) implements JSObject {
  external _Exports get exports;
}

extension type _Program(JSObject _) implements JSObject {
  external _Instance get instance;
}

@JS('WebAssembly.instantiate')
external JSPromise<_Program> _instantiate(JSArrayBuffer bytes);

late final _Exports _core;

Future<void> loadCore() async {
  final answer = await web.window.fetch('mergeboard_core.wasm'.toJS).toDart;
  if (!answer.ok) throw StateError('mergeboard_core.wasm is missing (${answer.status}).');
  _core = (await _instantiate(await answer.arrayBuffer().toDart).toDart).instance.exports;
}

Core openCore(int high, int low) => _WebCore(_core.open(high, low));

class _WebCore implements Core {
  _WebCore(this._desk);

  final int _desk;

  /// The memory can move whenever it grows, so it has to be looked up every time.
  Uint8List _at(int start, int length) => _core.memory.buffer.toDart.asUint8List(start, length);

  @override
  Uint8List ask(Uint8List request) {
    final paper = _core.paper(_desk, request.length);
    _at(paper, request.length).setAll(0, request);
    final length = _core.ask(_desk);
    return Uint8List.fromList(_at(_core.answer(_desk), length));
  }

  @override
  void close() => _core.close(_desk);
}
