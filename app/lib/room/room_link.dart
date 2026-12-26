import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../board/board.dart';

enum LinkState {
  /// It looks for the server, for the first time or again.
  searching,
  online,

  /// Somebody wants it that way.
  offline,
}

/// Connects a board with the server, where all the others in the room are.
class RoomLink extends ChangeNotifier {
  RoomLink(this.board, this.address) {
    board.onNews = _tell;
    board.onPerson = _showMe;
    unawaited(_connect());
  }

  /// The pointer moves more often than anybody can see.
  static const _pause = Duration(milliseconds: 33);

  final Board board;
  final Uri address;

  /// Is called with everything that changes because of others.
  void Function(List<int> items)? onChange;

  LinkState get state => _state;
  LinkState _state = LinkState.searching;

  /// How often it has not worked, one after the other.
  int get failures => _failures;
  int _failures = 0;

  /// Goes up with every connection, so nobody listens to an old one.
  int _turn = 0;
  WebSocketChannel? _channel;
  Timer? _again;
  Timer? _rest;
  Uint8List? _whereIAm;

  void goOnline() {
    if (_state != LinkState.offline) return;
    _failures = 0;
    _setState(LinkState.searching);
    unawaited(_connect());
  }

  void goOffline() {
    if (_state == LinkState.offline) return;
    _hangUp();
    _setState(LinkState.offline);
  }

  Future<void> _connect() async {
    final turn = ++_turn;
    final channel = _channel = WebSocketChannel.connect(address);
    try {
      await channel.ready;
      if (turn != _turn) return;
      channel.sink.add(board.hello());
      await for (final message in channel.stream) {
        if (turn != _turn) return;
        if (message is Uint8List && !_hear(message)) break;
      }
    } on Exception {
      // The server cannot be reached. That is the same as losing it.
    }
    if (turn != _turn) return;
    _hangUp();
    // Everybody waits a little longer each time, and not all of them equally long.
    final seconds = min(15, pow(1.8, _failures++)) * (0.7 + Random().nextDouble() * 0.6);
    _again = Timer(Duration(milliseconds: (seconds * 1000).round()), () => unawaited(_connect()));
    _setState(LinkState.searching);
  }

  /// Returns whether it makes sense to go on.
  bool _hear(Uint8List message) {
    switch (board.hear(message, onChange: onChange)) {
      case Heard.hello:
        _failures = 0;
        _setState(LinkState.online);
        _tell();
        _showMe(board.aboutMe());
      case Heard.gap:
        _channel?.sink.add(board.hello());
      case Heard.broken:
        return false;
      case Heard.changes || Heard.person || Heard.left:
        break;
    }
    return true;
  }

  void _tell() {
    if (_state != LinkState.online) return;
    final news = board.tell();
    if (news.isNotEmpty) _channel?.sink.add(news);
  }

  void _showMe(Uint8List message) {
    _whereIAm = message;
    if (_state != LinkState.online || _rest != null) return;
    _channel?.sink.add(message);
    _whereIAm = null;
    _rest = Timer(_pause, () {
      _rest = null;
      if (_whereIAm case final message?) _showMe(message);
    });
  }

  void _hangUp() {
    _turn++;
    _again?.cancel();
    _rest?.cancel();
    _rest = null;
    unawaited(_channel?.sink.close());
    _channel = null;
    board.forget();
  }

  void _setState(LinkState state) {
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _hangUp();
    board
      ..onNews = null
      ..onPerson = null;
    super.dispose();
  }
}
