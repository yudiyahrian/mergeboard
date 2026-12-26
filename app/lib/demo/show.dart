import 'dart:async';
import 'dart:math';

import 'package:flutter/animation.dart';
import 'package:flutter/scheduler.dart';

import '../board/board.dart';
import '../board/item.dart';
import '../board/zip.dart';
import 'example.dart';

/// Somebody has touched something, so the show is over.
class _Stopped implements Exception {
  const _Stopped();
}

/// Moves something from 0 to 1.
class _Way {
  _Way(this.seconds, this.move);

  final double seconds;
  final void Function(double part) move;
  final _end = Completer<void>();
  double _time = 0;
}

/// Plays what two people could do while they are offline, and what comes out of it.
class Show {
  Show({required TickerProvider clock, required this.zip, required this.slide}) {
    _ticker = clock.createTicker(_onTick);
  }

  final Zip zip;

  /// Moves the slider of the zipper. 0 is closed and 1 is open.
  final void Function(double opened) slide;

  late final Ticker _ticker;
  final _ways = <_Way>[];
  Duration _last = Duration.zero;
  bool _isStopped = false;

  /// Ends when everything was shown or when somebody has stopped it.
  Future<void> play() async {
    final sari = _Hand(this, zip.left, const Offset(-20, 60));
    final bima = _Hand(this, zip.right, const Offset(60, 40));
    unawaited(_ticker.start());
    try {
      await wait(0.5);
      await _run(0.9, (part) => slide(Curves.easeInOut.transform(part)));
      await wait(0.3);
      await Future.wait([_playSari(sari), _playBima(bima)]);
      await wait(0.8);
      await _run(0.9, (part) => slide(1 - Curves.easeInOut.transform(part)));
      await wait(1.6);
    } on _Stopped {
      // It does not matter how far it came.
    } finally {
      _ticker.dispose();
      sari.leave();
      bima.leave();
    }
  }

  void stop() {
    if (_isStopped) return;
    _isStopped = true;
    final ways = List.of(_ways);
    _ways.clear();
    for (final way in ways) {
      way._end.completeError(const _Stopped());
    }
  }

  /// Carries the first note away and writes in the second one.
  Future<void> _playSari(_Hand hand) async {
    final question = hand.find(Example.question);
    await hand.go(question.rect.center + const Offset(20, 24), 0.7);
    await hand.carry(question, const Offset(-94, -178), 1);
    await wait(0.3);
    final soup = hand.find(Example.soup);
    await hand.go(soup.rect.center + const Offset(-52, 38), 0.7);
    await hand.type(soup, Example.soup.indexOf('soup'), 'hot ');
    await wait(0.3);
    const sun = Offset(-202, -96);
    await hand.draw(2, Example.sun(sun, 22), 0.8);
    for (final ray in Example.rays(sun, 22)) {
      await hand.draw(2, ray, 0.09, jump: 0.04);
    }
  }

  /// Paints the same note, and writes in the same second one.
  Future<void> _playBima(_Hand hand) async {
    final question = hand.find(Example.question);
    await hand.go(question.rect.center + const Offset(-10, 36), 0.9);
    hand.take(question);
    await wait(0.4);
    hand.board.paint(question.at, 3);
    await wait(0.8);
    final soup = hand.find(Example.soup);
    await hand.go(soup.rect.center + const Offset(24, 40), 0.7);
    await hand.type(soup, Example.soup.length, ' and bread');
    await wait(0.2);
    for (final line in Example.fire(const Offset(40, 134))) {
      await hand.draw(1, line, 0.5, jump: 0.2);
    }
  }

  Future<void> wait(double seconds) => _run(seconds, (_) {});

  Future<void> _run(double seconds, void Function(double part) move) {
    if (_isStopped) throw const _Stopped();
    final way = _Way(seconds, move);
    _ways.add(way);
    return way._end.future;
  }

  void _onTick(Duration now) {
    // After a pause, for example in another tab, it goes on where it was.
    final seconds = min(0.1, (now - _last).inMicroseconds / 1e6);
    _last = now;
    for (final way in List.of(_ways)) {
      way._time += seconds;
      way.move(min(1, way._time / way.seconds));
      if (way._time >= way.seconds && _ways.remove(way)) way._end.complete();
    }
  }
}

/// Does what a person with a mouse would do.
class _Hand {
  _Hand(this._show, this.board, Offset start) {
    board
      ..stopWriting()
      ..selected = null
      ..showsPointer = true
      ..pointer = start;
  }

  final Show _show;
  final Board board;

  Item find(String text) => board.items.firstWhere((item) => item.text == text);

  Future<void> go(Offset to, double seconds) {
    final from = board.pointer!;
    final way = to - from;
    // Hands move in a slight curve.
    final bend = Offset(-way.dy, way.dx) * 0.12;
    return _show._run(seconds, (part) {
      final at = Curves.easeInOut.transform(part);
      board.pointer = from + way * at + bend * sin(at * pi);
    });
  }

  void take(Item item) => board
    ..finishStep()
    ..selected = item.at;

  Future<void> carry(Item item, Offset to, double seconds) async {
    take(item);
    final grip = board.pointer! - item.place;
    await _show._run(seconds, (part) {
      final place = Offset.lerp(item.place, to, Curves.easeInOut.transform(part))!;
      board
        ..place(item.at, place)
        ..pointer = place + grip;
    });
    board.finishStep();
  }

  /// Writes letter by letter.
  Future<void> type(Item item, int at, String text) async {
    take(item);
    await _show.wait(0.25);
    for (var n = 0; n < text.length; n++) {
      board.write(item.at, at + n, 0, text[n]);
      await _show.wait(0.09);
    }
    board.finishStep();
  }

  Future<void> draw(int color, List<Offset> points, double seconds, {double jump = 0.5}) async {
    board.selected = null;
    await go(points.first, jump);
    final item = board.add(Kind.pen, color, points.first);
    var done = 0;
    await _show._run(seconds, (part) {
      final end = max(1, (points.length * part).round());
      if (end == done) return;
      board
        ..draw(item, [for (final point in points.sublist(done, end)) point - points.first])
        ..pointer = points[end - 1];
      done = end;
    });
    board.finishStep();
  }

  void leave() => board
    ..finishStep()
    ..selected = null
    ..showsPointer = false
    ..pointer = null;
}
