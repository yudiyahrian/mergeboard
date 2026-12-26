import 'package:material_ui/material_ui.dart' hide View;

import '../board/board.dart';
import '../board/tools.dart';
import '../board/zip.dart';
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
import 'example.dart';
import 'show.dart';

/// Two people at one board, both on this page. The zipper between them is the network.
class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> with TickerProviderStateMixin {
  late final _slider = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))
    ..addListener(_onSlider);
  final _tools = Tools();
  final _focus = FocusNode();

  late Zip _zip;
  late List<View> _views;
  Show? _show;

  /// The board that was used last. The keys and the colors are for this one.
  late Board _active;

  /// The board with a note in which somebody writes.
  Board? _writer;
  bool _isOnline = true;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void dispose() {
    _show?.stop();
    _slider.dispose();
    _end(_zip);
    _tools.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _begin() {
    final example = Example.make();
    final left = Board(name: 'Sari', color: 0)..load(example);
    final right = Board(name: 'Bima', color: 1)..load(example);
    _zip = Zip(left, right)..addListener(_onZip);
    _views = [View(), View()];
    _active = left;
    _writer = null;
    _isOnline = true;
    for (final board in [left, right]) {
      board.addListener(_onBoard);
    }
  }

  static void _end(Zip zip) {
    zip.dispose();
    zip.left.dispose();
    zip.right.dispose();
  }

  void _startOver() {
    _show?.stop();
    final old = _zip;
    setState(() {
      _begin();
      _slider.value = 0;
      _tools.tool = Tool.select;
    });
    // Until then, the widgets on the screen still use it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _end(old));
    _focus.requestFocus();
  }

  Future<void> _showMe() async {
    _startOver();
    final show = _show = Show(clock: this, zip: _zip, slide: (opened) => _slider.value = opened);
    await show.play();
    if (_show != show || !mounted) return;
    _show = null;
    _letGo();
  }

  /// The boards change all the time, but only this changes the page around them.
  void _onBoard() {
    final writer = [_zip.left, _zip.right].where((board) => board.writing != null).firstOrNull;
    if (writer == _writer) return;
    setState(() => _writer = writer);
    // When nobody writes anymore, the keys are for the board again.
    if (writer == null && !_focus.hasFocus) _focus.requestFocus();
  }

  void _onZip() {
    if (_zip.isClosed != _isOnline) setState(() => _isOnline = _zip.isClosed);
  }

  // ---- the zipper

  void _onSlider() {
    if (_slider.value > 0.05) {
      _zip.open();
    } else if (_slider.value == 0) {
      _zip.close();
    }
  }

  void _slideTo(double end) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _slider.value = end;
    } else {
      _slider.animateTo(end, curve: Curves.easeInOut);
    }
  }

  void _toggle() => _slideTo(_zip.isClosed ? 1 : 0);

  void _letGo() => _slideTo(_slider.value > 0.5 ? 1 : 0);

  // ---- the page

  String get _news {
    if (!_isOnline) {
      return 'Both are offline now. Change something on each side, then close the zipper.';
    }
    return switch (_zip.last) {
      null => 'Sari and Bima share this board. Draw on one side and it shows up on the other.',
      (things: 0, bytes: _) => 'Both are online again. There was nothing to merge.',
      (things: 1, :final bytes) => 'Both are online again. One change was merged with $bytes bytes.',
      (:final things, :final bytes) =>
        'Both are online again. $things changes were merged with $bytes bytes.',
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Coat.yellow,
    resizeToAvoidBottomInset: false,
    body: Listener(
      onPointerDown: (_) => _show?.stop(),
      child: BoardKeys(
        focus: _focus,
        board: () => _active,
        tools: _tools,
        onSpace: _toggle,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, space) => _layout(space.biggest, MediaQuery.viewInsetsOf(context).bottom),
          ),
        ),
      ),
    ),
  );

  Widget _layout(Size size, double keyboard) {
    final shape = PageShape(size);
    final PageShape(:coat, :zipper, :isWide) = shape;
    final (first, seam, second) = _cut(coat, zipper, isWide: isWide);

    // With a keyboard on the screen there is only room for the note in which somebody writes.
    final alone = keyboard > 80 ? _writer : null;
    final whole = Rect.fromLTRB(shape.edge, 12, size.width - shape.edge, size.height - keyboard - 12);

    Widget board(Board board, View view, Rect rect, {required bool isFirst}) => Positioned.fromRect(
      key: ValueKey(isFirst),
      rect: alone == board ? whole : rect,
      child: Offstage(
        offstage: alone != null && alone != board,
        child: ClipPath(
          clipper: BoardShape(
            slider: alone == board ? kAlwaysDismissedAnimation : _slider,
            zipper: zipper,
            axis: isWide ? Axis.vertical : Axis.horizontal,
            isFirst: isFirst,
          ),
          child: ColoredBox(
            color: Coat.lining,
            child: Stack(
              children: [
                Positioned.fill(
                  child: BoardView(
                    board: board,
                    view: view,
                    tools: _tools,
                    area: Example.area,
                    covered: shape.covered(isFirst: isFirst, gap: Seam.widestGap(zipper)),
                    onTouch: () {
                      _active = board;
                      _focus.requestFocus();
                    },
                  ),
                ),
                // Always at the outer edge, because the coat opens in the middle.
                Positioned(
                  left: !isWide || isFirst ? (shape.hasColumns ? 5 : 12) : null,
                  right: !isWide || isFirst ? null : 12,
                  top: isWide || isFirst ? 10 : null,
                  bottom: isWide || isFirst ? null : 10,
                  child: PersonBar(
                    board: board,
                    isOnline: _isOnline,
                    isColumn: shape.hasColumns,
                    isMirrored: isWide && !isFirst,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        if (alone == null) ...[
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: SeamPainter(RRect.fromRectAndRadius(coat.inflate(7), const Radius.circular(26))),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: shape.header,
            child: PageHeader(
              shape: shape,
              news: _news,
              buttons: [
                if (shape.isSmall)
                  IconPress(Icons.replay, label: 'Start over', size: 42, onPressed: _startOver)
                else
                  WordButton('Start over', onPressed: _startOver),
                WordButton('Show me', isMain: true, onPressed: _showMe),
              ],
            ),
          ),
          Positioned.fromRect(
            rect: shape.tools,
            child: RepaintBoundary(
              child: Center(
                child: ToolBar(tools: _tools, shape: shape.bar, onColor: _paint),
              ),
            ),
          ),
        ],
        board(_zip.left, _views[0], first, isFirst: true),
        board(_zip.right, _views[1], second, isFirst: false),
        if (alone == null)
          Positioned.fromRect(
            rect: seam,
            child: RepaintBoundary(
              child: Zipper(
                slider: _slider,
                axis: isWide ? Axis.vertical : Axis.horizontal,
                width: zipper,
                onPressed: _toggle,
                onLetGo: _letGo,
              ),
            ),
          ),
      ],
    );
  }

  /// The first board, the zipper and the second board, side by side or one above the other.
  static (Rect, Rect, Rect) _cut(Rect coat, double zipper, {required bool isWide}) {
    Rect part(double from, double to) => isWide
        ? Rect.fromLTRB(coat.left + from, coat.top, coat.left + to, coat.bottom)
        : Rect.fromLTRB(coat.left, coat.top + from, coat.right, coat.top + to);
    final whole = isWide ? coat.width : coat.height;
    final (from, to) = ((whole - zipper) / 2, (whole + zipper) / 2);
    return (part(0, from), part(from, to), part(to, whole));
  }

  void _paint(int color) => _active.paintSelected(color);
}
