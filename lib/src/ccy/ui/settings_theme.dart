import 'package:flutter/material.dart';

import '../../station/station_fonts.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';

/// 设置页与包内页面共用的主题层。
/// 这里只放 ThemeData 与样式常量，不放组件。
const double ccyHair = 1;

/// 两档视觉强度：
///   lite  —— 只换配色/字体/直角（控件保持 Material 形状）
///   heavy —— 再叠加自绘分段器与切角开关，行高更紧凑
enum CcyUiStyle { lite, heavy }

const String _styleName = String.fromEnvironment(
  'CCY_UI_STYLE',
  defaultValue: 'lite',
);

CcyUiStyle get ccyUiStyle =>
    _styleName == 'heavy' ? CcyUiStyle.heavy : CcyUiStyle.lite;

/// 把设置页里的 Material 控件压到 CCY 的色板与字体上。
ThemeData ccySettingsTheme() {
  final heavy = ccyUiStyle == CcyUiStyle.heavy;
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: T.bg,
    canvasColor: T.bg,
    colorScheme: const ColorScheme.dark(
      primary: T.accent,
      onPrimary: T.onAccent,
      primaryContainer: T.accentDim,
      surface: T.panel,
      onSurface: T.text1,
      onSurfaceVariant: T.text2,
      surfaceContainerHighest: T.raised,
      outline: T.hair,
      outlineVariant: T.hair,
      error: T.danger,
      errorContainer: Color(0x2EDE5B5B),
      onErrorContainer: T.danger,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: T.slot,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      hintStyle: sans(TS.caption, T.text3),
      labelStyle: sans(TS.caption, T.text3),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: T.hair, width: ccyHair),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: T.hair, width: ccyHair),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: T.accentEdge, width: ccyHair),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: WidgetStateProperty.all(const Size(0, 32)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 14),
        ),
        shape: WidgetStateProperty.all(
          const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
        textStyle: WidgetStateProperty.all(sans(TS.caption, T.text1)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? T.raised
              : T.accent.withValues(alpha: 0.38),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? T.text3 : T.text1,
        ),
        side: WidgetStateProperty.all(
          const BorderSide(color: T.accentEdge, width: ccyHair),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: WidgetStateProperty.all(const Size(0, 30)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 12),
        ),
        shape: WidgetStateProperty.all(
          const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
        textStyle: WidgetStateProperty.all(sans(TS.caption, T.text1)),
        side: WidgetStateProperty.all(
          const BorderSide(color: T.hair, width: ccyHair),
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      side: const BorderSide(color: T.hair, width: ccyHair),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? T.accent : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(T.bg),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: T.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: sans(TS.title, T.text1, w: FontWeight.w600),
      iconTheme: const IconThemeData(color: T.text2, size: 18),
    ),
    cardTheme: CardThemeData(
      color: T.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: T.hair, width: ccyHair),
      ),
    ),
    listTileTheme: ListTileThemeData(
      dense: heavy,
      iconColor: T.text2,
      textColor: T.text1,
      titleTextStyle: sans(TS.body, T.text1),
      subtitleTextStyle: sans(TS.caption, T.text3),
      minVerticalPadding: heavy ? 2 : 8,
      horizontalTitleGap: 10,
      minLeadingWidth: 18,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    dividerTheme: const DividerThemeData(
      color: T.hair,
      thickness: ccyHair,
      space: ccyHair,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? T.onAccent : T.text3,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? T.accent : T.slot,
      ),
      trackOutlineColor: WidgetStateProperty.all(T.hair),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: WidgetStateProperty.all(const Size(0, 26)),
        maximumSize: WidgetStateProperty.all(const Size(260, 30)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        textStyle: WidgetStateProperty.all(sans(TS.caption, T.text1)),
        shape: WidgetStateProperty.all(
          const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
        side: WidgetStateProperty.all(
          const BorderSide(color: T.hair, width: ccyHair),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? T.accent.withValues(alpha: 0.38)
              : T.panel,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? T.text1 : T.text2,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: T.raised,
      contentTextStyle: sans(TS.caption, T.text1),
      behavior: SnackBarBehavior.floating,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: T.text1,
      displayColor: T.text1,
      fontFamilyFallback: const [stationCjkFont, ...stationCjkFallback],
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}
