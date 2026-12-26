import 'package:material_ui/material_ui.dart';

import 'core/core.dart';
import 'demo/demo_page.dart';
import 'room/room_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadCore();
  final room = RoomPage.roomOf(Uri.base);
  runApp(
    Mergeboard(
      page: room == null ? const DemoPage() : RoomPage(room: room, page: Uri.base),
    ),
  );
}

class Mergeboard extends StatelessWidget {
  const Mergeboard({super.key, required this.page});

  final Widget page;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Mergeboard',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'Familjen',
      colorScheme: ColorScheme.fromSeed(seedColor: Coat.navy, primary: Coat.navy, surface: Coat.lining),
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: Coat.navy.withValues(alpha: 0.2),
        selectionHandleColor: Coat.navy,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        textStyle: Letters.body.copyWith(color: Coat.lining, fontSize: 15),
        decoration: BoxDecoration(color: Coat.navy, borderRadius: BorderRadius.circular(8)),
      ),
    ),
    home: page,
  );
}
