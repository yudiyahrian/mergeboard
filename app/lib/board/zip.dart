import 'package:flutter/foundation.dart';

import 'board.dart';

/// What came together when the zipper was closed.
typedef Merge = ({int things, int bytes});

/// Connects two boards. They talk with the same messages as over a network, but there is none, so
/// this also works on a page without a server. When the zipper is open, both are offline.
class Zip extends ChangeNotifier {
  Zip(this.left, this.right) {
    for (final (from, to) in [(left, right), (right, left)]) {
      from.onNews = () {
        if (_isClosed) _tell(from, to);
        notifyListeners();
      };
      from.onPerson = (message) {
        if (_isClosed) to.hear(message);
      };
    }
    _greet();
  }

  final Board left;
  final Board right;

  bool get isClosed => _isClosed;
  bool _isClosed = true;

  /// What happened when it was closed the last time.
  Merge? get last => _last;
  Merge? _last;

  void open() {
    if (!_isClosed) return;
    _isClosed = false;
    _last = null;
    left.forget();
    right.forget();
    notifyListeners();
  }

  void close() {
    if (_isClosed) return;
    _isClosed = true;
    final things = left.waiting + right.waiting;
    _last = (things: things, bytes: _greet(light: true));
    notifyListeners();
  }

  /// Both say hello and tell what the other one does not know. Returns how many bytes that took.
  int _greet({bool light = false}) {
    final hellos = (left.hello(), right.hello());
    right.hear(hellos.$1);
    left.hear(hellos.$2);
    final bytes = _tell(left, right, light: light) + _tell(right, left, light: light);
    right.hear(left.aboutMe());
    left.hear(right.aboutMe());
    return hellos.$1.length + hellos.$2.length + bytes;
  }

  int _tell(Board from, Board to, {bool light = false}) {
    final Uint8List message = from.tell();
    if (message.isNotEmpty) to.hear(message, onChange: light ? to.light : null);
    return message.length;
  }

  @override
  void dispose() {
    left.onNews = left.onPerson = null;
    right.onNews = right.onPerson = null;
    super.dispose();
  }
}
