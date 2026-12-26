import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../core/bytes.dart';
import '../core/core.dart';
import 'item.dart';
import 'person.dart';

/// What was in a message from somebody else. The same order as in `core/src/abi.rs`.
enum Heard {
  hello,
  changes,
  person,
  left,

  /// Something that came before this message got lost. Saying hello again helps.
  gap,
  broken,
}

/// The board of one person. All that matters happens in the core. This class asks it, and remembers
/// what it said for the widgets.
class Board extends ChangeNotifier {
  factory Board({required String name, required int color}) {
    final random = Random.secure();
    return Board._(name, color, random.nextInt(0x100000000), random.nextInt(0x100000000));
  }

  Board._(this._name, this._color, int high, int low) : _core = openCore(high, low), _me = Uint8List(8) {
    ByteData.sublistView(_me)
      ..setUint32(0, low, Endian.little)
      ..setUint32(4, high, Endian.little);
  }

  final Core _core;
  final Uint8List _me;

  String get name => _name;
  String _name;

  int get color => _color;
  int _color;

  /// The others, by their [Person.id].
  final people = <String, Person>{};

  /// Two people with the same name or color are hard to tell apart. The one with the higher id takes
  /// something that nobody has, so they never both change or both wait for the other one.
  void standOut({required List<String> names, required int colors}) {
    T free<T>(T mine, Iterable<T> all, T Function(Person person) of) {
      final others = people.values;
      final isTaken = others.any((person) => of(person) == mine && person.id.compareTo(me) < 0);
      if (!isTaken) return mine;
      return all.firstWhere((one) => !others.any((person) => of(person) == one), orElse: () => mine);
    }

    final name = free(_name, names, (person) => person.name);
    final color = free(_color, Iterable<int>.generate(colors), (person) => person.color);
    if (name == _name && color == _color) return;
    _name = name;
    _color = color;
    _showMe();
  }

  /// Is called when there is something to [tell].
  VoidCallback? onNews;

  /// Is called when the others should know where I am.
  void Function(Uint8List message)? onPerson;

  String get me => personName(_me);

  // ---- what is on the board

  final _items = <int, Item>{};
  List<Item>? _sorted;

  /// From the back to the front, without the things that are gone.
  List<Item> get items =>
      _sorted ??= _items.values.where((item) => !item.isGone).toList()..sort(Item.byDepth);

  Item? item(int? at) => switch (_items[at]) {
    final item? when !item.isGone => item,
    _ => null,
  };

  bool get canUndo => _canUndo;
  bool _canUndo = false;

  bool get canRedo => _canRedo;
  bool _canRedo = false;

  /// How many things the others do not know yet.
  int get waiting => _waiting;
  int _waiting = 0;

  Uint8List _ask(int what, [void Function(ByteWriter to)? more]) {
    final to = ByteWriter()..byte(what);
    more?.call(to);
    final answer = _core.ask(to.take());
    if (answer.first != 0) throw StateError('The core refused request $what.');
    return Uint8List.sublistView(answer, 1);
  }

  /// Asks for everything that is new and returns which things have changed.
  List<int> _look() {
    final from = ByteReader(_ask(13));
    _canUndo = from.flag();
    _canRedo = from.flag();
    _waiting = from.number();
    final changed = List.generate(from.number(), (_) => Item.read(from));
    for (final item in changed) {
      _items[item.at] = item;
    }
    if (changed.isNotEmpty) _sorted = null;
    if (item(_selected) == null) _selected = null;
    if (item(_writing) == null) _writing = null;
    notifyListeners();
    return [for (final item in changed) item.at];
  }

  void _change(int what, void Function(ByteWriter to) more) {
    _ask(what, more);
    _look();
    onNews?.call();
  }

  // ---- changes by me

  int add(Kind kind, int color, Offset place, [Offset size = Offset.zero]) {
    final answer = _ask(
      1,
      (to) => to
        ..byte(kind.index)
        ..byte(color)
        ..point(place)
        ..point(size),
    );
    _look();
    onNews?.call();
    return ByteReader(answer).number();
  }

  /// Makes the line of a pen longer.
  void draw(int item, List<Offset> points) => _change(2, (to) {
    to
      ..number(item)
      ..number(points.length);
    points.forEach(to.point);
  });

  void place(int item, Offset place) => _change(
    3,
    (to) => to
      ..number(item)
      ..point(place),
  );

  void resize(int item, Offset size) => _change(
    4,
    (to) => to
      ..number(item)
      ..point(size),
  );

  void paint(int item, int color) => _change(
    5,
    (to) => to
      ..number(item)
      ..byte(color),
  );

  void toFront(int item) => _change(6, (to) => to.number(item));

  void remove(int item) => _change(7, (to) => to.number(item));

  /// Takes [cut] letters away at a place in the text and writes others there. Both numbers count
  /// Unicode characters.
  void write(int item, int at, int cut, String text) => _change(
    8,
    (to) => to
      ..number(item)
      ..number(at)
      ..number(cut)
      ..text(text),
  );

  /// Tells the core where I am writing, so it can say where that is after a change by others.
  void setCursor(int item, int from, int to) => _ask(
    9,
    (out) => out
      ..flag(true)
      ..number(item)
      ..number(from)
      ..number(to),
  );

  /// What I do next can be undone on its own.
  void finishStep() => _ask(10);

  void undo() => _change(11, (_) {});

  void redo() => _change(12, (_) {});

  // ---- what I have in my hands

  int? get selected => _selected;
  int? _selected;
  set selected(int? item) {
    if (item == _selected) return;
    _selected = item;
    if (_writing != item) stopWriting();
    _showMe();
  }

  /// A color is for what comes next, and also for what I have in my hands.
  void paintSelected(int color) {
    final selected = item(_selected);
    if (selected == null || selected.color == color) return;
    finishStep();
    paint(selected.at, color);
    finishStep();
  }

  /// The note in which I am writing.
  int? get writing => _writing;
  int? _writing;

  void startWriting(int item) {
    finishStep();
    _writing = _selected = item;
    _showMe();
  }

  void stopWriting() {
    if (_writing == null) return;
    _writing = null;
    _ask(9, (to) => to.flag(false));
    finishStep();
    notifyListeners();
  }

  Offset? get pointer => _pointer;
  Offset? _pointer;
  set pointer(Offset? pointer) {
    if (pointer == _pointer) return;
    _pointer = pointer;
    _showMe();
  }

  /// Whether my own pointer is drawn as well. That is for the demo, where nobody holds a mouse.
  bool get showsPointer => _showsPointer;
  bool _showsPointer = false;
  set showsPointer(bool shows) {
    _showsPointer = shows;
    notifyListeners();
  }

  void _showMe() {
    notifyListeners();
    onPerson?.call(aboutMe());
  }

  /// The message that tells the others where I am.
  Uint8List aboutMe() =>
      Person.write(me: _me, name: name, color: color, pointer: _pointer, item: item(_selected));

  // ---- talking to others

  /// The first message, and also the one after something got lost.
  Uint8List hello() {
    final message = _ask(14);
    _look();
    return message;
  }

  /// Reads a message. If the board has changed, [onChange] gets to know which things.
  Heard hear(Uint8List message, {void Function(List<int> items)? onChange}) {
    final request = ByteWriter()
      ..byte(15)
      ..raw(message);
    final answer = ByteReader(_core.ask(request.take()));
    switch (answer.byte()) {
      case 1:
        return Heard.broken;
      case 2:
        return Heard.gap;
    }
    final heard = Heard.values[answer.byte()];
    switch (heard) {
      case Heard.person:
        final person = Person.read(message);
        person.shown = people[person.id]?.shown ?? person.pointer;
        people[person.id] = person;
        notifyListeners();
      case Heard.left:
        forget(personName(answer.raw(8)));
      case _:
        final changed = _look();
        if (heard == Heard.changes) onChange?.call(changed);
    }
    return heard;
  }

  /// Everything the others do not know yet, or nothing.
  Uint8List tell() {
    final message = _ask(16);
    if (message.isNotEmpty) {
      _waiting = 0;
      notifyListeners();
    }
    return message;
  }

  void forget([String? person]) {
    person == null ? people.clear() : people.remove(person);
    notifyListeners();
  }

  /// The whole board, to keep it somewhere.
  Uint8List save() => _ask(17);

  void load(Uint8List saved) {
    _ask(18, (to) => to.raw(saved));
    _look();
  }

  // ---- what just came in

  /// How bright things still glow after they were merged, from 1 to 0.
  final glow = <int, double>{};

  void light(Iterable<int> items) {
    for (final item in items) {
      glow[item] = 1;
    }
    notifyListeners();
  }

  /// Moves pointers and lights on for so many seconds. Returns whether anything still moves.
  bool animate(double seconds) {
    glow.updateAll((_, light) => light - seconds / 1.4);
    glow.removeWhere((_, light) => light <= 0);
    var moves = glow.isNotEmpty;
    for (final person in people.values) {
      if (person.follow(seconds)) moves = true;
    }
    return moves;
  }

  @override
  void dispose() {
    onNews = null;
    onPerson = null;
    _core.close();
    super.dispose();
  }
}
