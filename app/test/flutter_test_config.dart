import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests usually have a typeface that consists of squares. With the real ones, everything has the
/// size that it has in the app.
Future<void> testExecutable(FutureOr<void> Function() run) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (family, files) in const [
    ('Familjen', ['FamiljenGrotesk-Medium', 'FamiljenGrotesk-Bold']),
    ('Shantell', ['ShantellSans-Medium']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
  await run();
}
