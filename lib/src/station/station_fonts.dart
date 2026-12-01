import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const stationCjkFont = 'NotoSansSC';
const _uiFont = 'NotoSansSCUI';
const stationCjkFallback = [_uiFont];

Future<void> loadStationWebFontFallback() async {
  if (!kIsWeb) return;
  // Wait briefly for the small UI subset so offline startup can render Chinese.
  try {
    await _loadFont(
      'NotoSansSC-UI.woff2',
      _uiFont,
    ).timeout(const Duration(seconds: 1));
  } catch (error) {
    debugPrint('Could not preload the Chinese UI font: $error');
  }
}

Future<void> loadStationWebFont() async {
  if (!kIsWeb) return;
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      await _loadFont(
        'NotoSansSC-Regular.woff2',
        stationCjkFont,
        fetchTimeout: const Duration(seconds: 10),
      );
      return;
    } catch (error) {
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
      } else {
        debugPrint('Could not load the bundled Chinese font: $error');
      }
    }
  }
}

Future<void> _loadFont(
  String filename,
  String family, {
  Duration? fetchTimeout,
}) async {
  final bytes = rootBundle.load('assets/fonts/$filename');
  final loader = FontLoader(family)
    ..addFont(fetchTimeout == null ? bytes : bytes.timeout(fetchTimeout));
  await loader.load();
}
