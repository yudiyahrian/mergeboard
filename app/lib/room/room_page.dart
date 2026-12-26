import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide View;

import '../board/board.dart';
import '../board/tools.dart';
import '../ui/board_keys.dart';
import '../ui/board_view.dart';
import '../ui/buttons.dart';
import '../ui/page_header.dart';
import '../ui/page_shape.dart';
import '../ui/person_bar.dart';
import '../ui/theme.dart';
import '../ui/tool_bar.dart';
import '../ui/view.dart';
import '../ui/zipper.dart';
import 'keep.dart';
import 'room_link.dart';

/// One board for everybody who has the link.
class RoomPage extends StatefulWidget {
  const RoomPage({super.key, required this.room, required this.page});

  final String room;

  /// The address that one can send to others.
  final Uri page;

  static final _name = RegExp(r'^[a-z0-9-]{1,40}$');

  /// The room in an address like `/?room=name`.
  static String? roomOf(Uri page) => switch (page.queryParameters['room']) {
    final name? when _name.hasMatch(name) => name,
    _ => null,
  };

  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> {
  static const _names = [
    'Mango', 'Papaya', 'Salak', 'Durian', 'Guava', 'Lychee', //
    'Kiwi', 'Melon', 'Banana', 'Coconut', 'Cherry', 'Plum',
  ];
  static const _start = Rect.fromLTRB(-400, -260, 400, 260);

  late final Board _board;
  late final RoomLink _link;
  late final Keep _keep = openKeep(widget.room);
  late final AppLifecycleListener _life;
  final _tools = Tools();
  final _view = View();
  final _focus = FocusNode();
  Timer? _saving;
  bool _isCopied = false;

  /// Until somebody touches the board, it shows everything there is.
  bool _isTouched = false;

  @override
  void initState() {
    super.initState();
    final random = Random();
    _board = Board(name: _names[random.nextInt(_names.length)], color: random.nextInt(people.length));
    if (_keep.read() case final saved?) _board.load(saved);
    _board.addListener(_onBoard);
    _link = RoomLink(
      _board,
      widget.page
          .resolve('rooms/${widget.room}')
          .replace(scheme: widget.page.isScheme('https') ? 'wss' : 'ws'),
    )..onChange = _onChange;
    _life = AppLifecycleListener(onHide: _save, onInactive: _save);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAll());
  }

  @override
  void dispose() {
    _save();
    _life.dispose();
    _link.dispose();
    _board.dispose();
    _tools.dispose();
    _view.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onBoard() {
    _board.standOut(names: _names, colors: people.length);
    if (_board.writing == null && !_focus.hasFocus) _focus.requestFocus();
    _saving ??= Timer(const Duration(seconds: 1), _save);
  }

  void _onChange(List<int> items) {
    if (!_isTouched) _showAll();
  }

  void _showAll() {
    final items = _board.items;
    if (items.isEmpty || !mounted) return;
    final all = items.map((item) => item.rect).reduce((a, b) => a.expandToInclude(b)).inflate(30);
    _view.frame(all.expandToInclude(Rect.fromCenter(center: all.center, width: 400, height: 260)));
  }

  /// Another tab may have the same board open. Whatever it has saved is merged, too.
  void _save() {
    if (_saving == null) return;
    if (_keep.read() case final saved?) _board.load(saved);
    _keep.write(_board.save());
    _saving?.cancel();
    _saving = null;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: '${widget.page}'));
    if (!mounted) return;
    setState(() => _isCopied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _isCopied = false);
  }

  void _toggle() => _link.state == LinkState.offline ? _link.goOnline() : _link.goOffline();

  String get _news => switch (_link.state) {
    LinkState.offline => 'You are offline. Go on, everything is merged later.',
    LinkState.searching when _link.failures > 0 =>
      'The server does not answer. Go on, everything is merged later.',
    LinkState.searching => 'Looking for the others.',
    LinkState.online when _board.people.isEmpty => 'You are the only one here. Send the link to somebody.',
    LinkState.online => '${_board.people.length + 1} people are here.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Coat.yellow,
    resizeToAvoidBottomInset: false,
    body: BoardKeys(
      focus: _focus,
      board: () => _board,
      tools: _tools,
      onSpace: _toggle,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, space) => ListenableBuilder(
            listenable: Listenable.merge([_board, _link]),
            builder: (context, _) => _layout(space.biggest, MediaQuery.viewInsetsOf(context).bottom),
          ),
        ),
      ),
    ),
  );

  Widget _layout(Size size, double keyboard) {
    final shape = PageShape(size);
    final isAlone = keyboard > 80 && _board.writing != null;
    final isOffline = _link.state == LinkState.offline;
    final coat = isAlone
        ? Rect.fromLTRB(shape.edge, 12, size.width - shape.edge, size.height - keyboard - 12)
        : shape.coat;
    return Stack(
      children: [
        if (!isAlone) ...[
          Positioned.fill(
            child: CustomPaint(
              painter: SeamPainter(RRect.fromRectAndRadius(coat.inflate(7), const Radius.circular(26))),
            ),
          ),
          Positioned.fromRect(
            rect: shape.header,
            child: PageHeader(
              shape: shape,
              news: _news,
              buttons: [
                if (shape.isSmall)
                  IconPress(
                    isOffline ? Icons.cloud_off : Icons.cloud_done_outlined,
                    label: isOffline ? 'Go online' : 'Go offline',
                    size: 42,
                    onPressed: _toggle,
                  )
                else
                  WordButton(isOffline ? 'Go online' : 'Go offline', onPressed: _toggle),
                WordButton(_isCopied ? 'Copied' : 'Copy link', isMain: true, onPressed: _copy),
              ],
            ),
          ),
          Positioned.fromRect(
            rect: shape.tools,
            child: Center(
              child: ToolBar(tools: _tools, shape: shape.bar, onColor: _board.paintSelected),
            ),
          ),
        ],
        Positioned.fromRect(
          key: const ValueKey('board'),
          rect: coat,
          child: ClipRRect(
            borderRadius: const BorderRadius.all(BoardShape.radius),
            child: ColoredBox(
              color: Coat.lining,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: BoardView(
                      board: _board,
                      view: _view,
                      tools: _tools,
                      area: _start,
                      covered: const EdgeInsets.only(top: PersonBar.rowHeight),
                      onTouch: () {
                        _isTouched = true;
                        _focus.requestFocus();
                      },
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 10,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PersonBar(board: _board, isOnline: _link.state == LinkState.online),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final person in _board.people.values)
                                  NameTag(person.name, color: person.color),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
