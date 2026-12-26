import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mergeboard/board/board.dart';
import 'package:mergeboard/board/item.dart';
import 'package:mergeboard/room/room_link.dart';
import 'package:mergeboard/room/room_page.dart';

/// A server for one guest. It has a board of its own, like the real one.
class Host {
  Host._(this._server, this.board) {
    _server.listen((request) async {
      final socket = _socket = await WebSocketTransformer.upgrade(request);
      socket
        ..add(board.hello())
        ..listen((message) {
          final heard = board.hear(message as Uint8List);
          this.heard.add(heard);
          if (heard == Heard.hello) tell();
        });
    });
  }

  static Future<Host> start({int port = 0, Board? board}) async => Host._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, port),
    board ?? Board(name: 'Host', color: 0),
  );

  final HttpServer _server;
  final Board board;
  final heard = <Heard>[];
  WebSocket? _socket;

  late final int port = _server.port;

  Uri get address => Uri.parse('ws://127.0.0.1:$port/rooms/a');

  void tell() {
    final news = board.tell();
    if (news.isNotEmpty) _socket!.add(news);
  }

  void say(List<int> message) => _socket!.add(message);

  Future<void> stop() async {
    await _socket?.close();
    await _server.close(force: true);
  }
}

Future<void> until(bool Function() isDone) async {
  for (var n = 0; !isDone(); n++) {
    if (n > 600) fail('This takes too long.');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Host host;
  late Board board;
  late RoomLink link;

  setUp(() async {
    // Tests usually may not use the network.
    HttpOverrides.global = null;
    host = await Host.start();
    host.board.add(Kind.note, 1, Offset.zero, const Offset(9, 9));
    board = Board(name: 'Me', color: 1)..add(Kind.box, 2, Offset.zero, const Offset(5, 5));
    link = RoomLink(board, host.address);
    await until(() => link.state == LinkState.online && board.items.length == 2);
  });

  tearDown(() async {
    link.dispose();
    board.dispose();
    await host.stop();
    host.board.dispose();
  });

  test('both know everything after they have met', () async {
    await until(() => host.board.items.length == 2);
    host.board.paint(0, 5);
    host.tell();
    await until(() => board.items.any((item) => item.kind == Kind.note && item.color == 5));
    board.add(Kind.circle, 0, Offset.zero);
    await until(() => host.board.items.length == 3);
    expect(board.waiting, 0);
  });

  test('offline, changes wait', () async {
    link.goOffline();
    board
      ..add(Kind.arrow, 0, Offset.zero)
      ..paint(0, 4);
    expect((link.state, board.waiting), (LinkState.offline, 2));
    host.board.add(Kind.circle, 0, Offset.zero);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
      [host.board.items.length, board.items.length],
      [3, 3],
      reason: 'each has one that the other lacks',
    );
    link.goOnline();
    await until(() => host.board.items.length == 4 && board.items.length == 4);
    expect(board.waiting, 0);
  });

  test('it comes back by itself', () async {
    await host.stop();
    await until(() => link.state == LinkState.searching);
    board.add(Kind.arrow, 0, Offset.zero);
    host = await Host.start(port: host.port, board: host.board);
    await until(() => link.state == LinkState.online && host.board.items.length == 3);
  });

  test('a pointer is not sent more often than anybody can see', () async {
    host.heard.clear();
    for (var n = 1; n <= 100; n++) {
      board.pointer = Offset(n.toDouble(), 0);
      if (n % 10 == 0) await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    Offset? seen() => host.board.people[board.me]?.pointer;
    await until(() => seen() == const Offset(100, 0));
    expect(host.heard.where((heard) => heard == Heard.person).length, lessThan(10));
  });

  test('a lost message is asked for again, nonsense ends the connection', () async {
    host.board.paint(0, 3);
    host.board.tell();
    host.board.paint(0, 4);
    host.tell();
    await until(() => board.items.any((item) => item.kind == Kind.note && item.color == 4));
    host.say([2, 255, 255]);
    await until(() => link.state == LinkState.searching);
    await until(() => link.state == LinkState.online);
  });

  test('only a proper name is a room', () {
    String? roomOf(String page) => RoomPage.roomOf(Uri.parse(page));
    expect(roomOf('https://example.org/?room=tea-2'), 'tea-2');
    for (final page in ['/', '/?room=', '/?room=../x', '/?room=A', '/?room=${'a' * 41}']) {
      expect(roomOf('https://example.org$page'), isNull, reason: page);
    }
  });
}
