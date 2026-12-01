import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const stationCjkFont = 'NotoSansSC';

Future<void> loadStationWebFonts() async {
  if (!kIsWeb) return;
  final loader = FontLoader(stationCjkFont)
    ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.woff2'));
  await loader.load();
}
