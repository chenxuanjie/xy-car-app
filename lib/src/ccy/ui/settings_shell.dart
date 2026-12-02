import 'package:app_module_api/app_module_api.dart';
import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import 'kit.dart';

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

const double _hair = 1;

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
      surface: T.panel,
      onSurface: T.text1,
      surfaceContainerHighest: T.raised,
      outline: T.hair,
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
        borderSide: BorderSide(color: T.hair, width: _hair),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: T.hair, width: _hair),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: T.accentEdge, width: _hair),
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
          const BorderSide(color: T.accentEdge, width: _hair),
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
          const BorderSide(color: T.hair, width: _hair),
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      side: const BorderSide(color: T.hair, width: _hair),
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
        side: const BorderSide(color: T.hair, width: _hair),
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
      thickness: _hair,
      space: _hair,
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
          const BorderSide(color: T.hair, width: _hair),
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
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}

/// 通用区块：切角面板 + 标题行 + 内边距，供页面内容统一装箱。
class CcySection extends StatelessWidget {
  const CcySection({
    super.key,
    required this.title,
    this.tag,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
  });

  final String title;
  final String? tag;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return CutBox(
      cut: 12,
      fill: T.panel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: T.hair, width: _hair)),
            ),
            child: Row(
              children: [
                Container(width: 2, height: 12, color: T.accent),
                const SizedBox(width: 8),
                Text(title, style: sans(TS.caption, T.text1, w: FontWeight.w600)),
                if (tag != null) ...[
                  const SizedBox(width: 8),
                  Text(tag!, style: mono(TS.micro, T.text3, ls: 1.4)),
                ],
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// 包内/仓库内页面（账号、软件更新、Wi-Fi）统一套这层外壳：
/// 顶部是我们自己的标题栏（含返回键），页面自带的 AppBar 由主题压成 0 高。
class CcyPageShell extends StatelessWidget {
  const CcyPageShell({
    super.key,
    required this.title,
    required this.tag,
    required this.child,
  });

  final String title;
  final String tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head(title: title, tag: tag),
            Expanded(
              child: Theme(data: ccyPageTheme(), child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// 包内页面（账号 / 软件更新）自带 Scaffold + AppBar。
/// 不拆它们的结构，只把 AppBar 与配色压到 CCY 语言上。
ThemeData ccyPageTheme() {
  final base = ccySettingsTheme();
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: T.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      toolbarHeight: 0,
      titleSpacing: 12,
      titleTextStyle: sans(TS.caption, T.text1, w: FontWeight.w600, ls: 0.4),
      iconTheme: const IconThemeData(color: T.text2, size: 16),
      shape: const Border(
        bottom: BorderSide(color: T.hair, width: 1),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: T.hair,
      thickness: _hair,
      space: _hair,
    ),
  );
}

/// 自绘设置页：外壳、栅格、行分隔都是我们的；条目内容仍由 app_settings 提供。
class CcySettingsPage extends StatelessWidget {
  const CcySettingsPage({
    super.key,
    required this.title,
    required this.groups,
    required this.preferences,
    required this.options,
  });

  final String title;
  final List<SettingsGroup> groups;
  final SettingsPreferences preferences;
  final Map<String, SettingsOption> options;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head(title: title),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final columns = box.maxWidth >= 1100
                      ? 3
                      : box.maxWidth >= 720
                      ? 2
                      : 1;
                  final gap = 14.0;
                  final width =
                      (box.maxWidth - 24 * 2 - gap * (columns - 1)) / columns;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final group in groups)
                          SizedBox(
                            width: width,
                            child: _Group(
                              group: group,
                              preferences: preferences,
                              options: options,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.title, this.tag = 'SETTINGS'});
  final String title;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: T.hair, width: _hair)),
      ),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Tooltip(
                message: '返回 / Back',
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(Icons.arrow_back, size: 18, color: T.text2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(title, style: sans(TS.title, T.text1, w: FontWeight.w600)),
          const SizedBox(width: 10),
          Text(tag, style: mono(TS.micro, T.text3, ls: 1.6)),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.group,
    required this.preferences,
    required this.options,
  });
  final SettingsGroup group;
  final SettingsPreferences preferences;
  final Map<String, SettingsOption> options;

  @override
  Widget build(BuildContext context) {
    final rows = group.entries.toList();
    return CutBox(
      fill: T.panel,
      stroke: T.hair,
      cut: 12,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: T.hair, width: _hair)),
            ),
            child: Row(
              children: [
                Icon(group.icon, size: 14, color: T.accent),
                const SizedBox(width: 8),
                Text(
                  group.title(context),
                  style: sans(TS.caption, T.text2, w: FontWeight.w600, ls: 0.4),
                ),
              ],
            ),
          ),
          for (var i = 0; i < rows.length; i++) ...[
            _Row(
              entry: rows[i],
              preferences: preferences,
              options: options,
            ),
            if (i != rows.length - 1)
              const Divider(height: _hair, thickness: _hair, color: T.hair),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.entry,
    required this.preferences,
    required this.options,
  });
  final SettingsEntry entry;
  final SettingsPreferences preferences;
  final Map<String, SettingsOption> options;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _open = false;

  SettingsEntry get entry => widget.entry;
  SettingsPreferences get preferences => widget.preferences;

  @override
  Widget build(BuildContext context) {
    final heavy = ccyUiStyle == CcyUiStyle.heavy;
    final spec = heavy ? _specs[entry.id] : null;
    final option = heavy ? widget.options[entry.id] : null;
    if (spec == null && option == null) return entry.builder(context);

    return StreamBuilder<Map<String, String>>(
      stream: preferences.changes,
      initialData: preferences.values,
      builder: (context, snapshot) {
        final value = snapshot.data?[entry.id] ?? option?.defaultValue;
        if (spec != null) {
          return SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(spec.label(context), style: sans(TS.caption, T.text2)),
                  ),
                  if (spec.segmented)
                    _Segmented(
                      choices: spec.choices,
                      value: value,
                      onChanged: (v) => _save(v),
                    )
                  else
                    _Switch(
                      on: value == 'on',
                      onChanged: (v) => _save(v ? 'on' : 'off'),
                    ),
                ],
              ),
            ),
          );
        }
        final o = option!;
        final label = o.choices[value]?.call(context) ?? value ?? '';
        if (ccySelectStyle == CcySelectStyle.inline) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _rowTap(
                label: o.title(context),
                trailingWidth: 0,
                trailing: Text(label, style: sans(TS.caption, T.text1)),
                onTap: () => setState(() => _open = !_open),
              ),
              if (_open)
                Padding(
                  padding: const EdgeInsets.only(left: 12, right: 12, bottom: 8),
                  child: Column(
                    children: [
                      for (final e in o.choices.entries)
                        GestureDetector(
                          onTap: () {
                            _save(e.key);
                            setState(() => _open = false);
                          },
                          child: Container(
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            color: e.key == value
                                ? T.accent.withValues(alpha: 0.28)
                                : T.slot,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    e.value(context),
                                    style: sans(
                                      TS.caption,
                                      e.key == value ? T.text1 : T.text2,
                                    ),
                                  ),
                                ),
                                if (e.key == value)
                                  Text('✓', style: mono(TS.micro, T.accent)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        }
        return _rowTap(
          label: o.title(context),
          trailingWidth: 132,
          trailing: _SelectButton(
            label: label,
            onTap: () => _popup(context, o, value),
          ),
          onTap: () => _popup(context, o, value),
        );
      },
    );
  }

  Widget _rowTap({
    required String label,
    required Widget trailing,
    required VoidCallback onTap,
    double trailingWidth = 132,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: 42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(child: Text(label, style: sans(TS.caption, T.text2))),
              SizedBox(width: trailingWidth, child: Align(
                alignment: Alignment.centerRight,
                child: trailing,
              )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _popup(
    BuildContext context,
    SettingsOption option,
    String? value,
  ) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final picked = await showMenu<String>(
      context: context,
      color: T.raised,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        overlay.size.width - origin.dx - box.size.width,
        0,
      ),
      items: [
        for (final e in option.choices.entries)
          PopupMenuItem<String>(
            value: e.key,
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.value(context),
                    style: sans(
                      TS.caption,
                      e.key == value ? T.accent : T.text1,
                    ),
                  ),
                ),
                if (e.key == value)
                  Text('✓', style: mono(TS.micro, T.accent)),
              ],
            ),
          ),
      ],
    );
    if (picked != null) _save(picked);
  }

  Future<void> _save(String next) async {
    try {
      await preferences.update(entry.id, next);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t(context, '无法保存配置', 'Save failed'))),
      );
    }
  }
}

/// 下拉框方向：popup = 点开浮层；inline = 行内展开
enum CcySelectStyle { popup, inline }

const String _selectStyleName = String.fromEnvironment(
  'CCY_SELECT_STYLE',
  defaultValue: 'popup',
);

CcySelectStyle get ccySelectStyle => _selectStyleName == 'inline'
    ? CcySelectStyle.inline
    : CcySelectStyle.popup;

class _SelectButton extends StatelessWidget {
  const _SelectButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: T.slot,
        border: Border.all(color: T.hair, width: _hair),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(TS.caption, T.text1),
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.arrow_drop_down, size: 14, color: T.text3),
        ],
      ),
    );
  }
}

class _Spec {
  const _Spec({
    required this.label,
    required this.segmented,
    this.choices = const {},
  });
  final String Function(BuildContext) label;
  final bool segmented;
  final Map<String, String Function(BuildContext)> choices;
}

String _t(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

/// 只接管分段选择器与开关这两类控件；其余条目继续用 app_settings 的控件。
/// 这里的 id 与 app_modules.dart 中的常量一一对应。
final Map<String, _Spec> _specs = {
  'station.language': _Spec(
    label: (c) => _t(c, '语言', 'Language'),
    segmented: true,
    choices: {'zh': (c) => '简体中文', 'en': (c) => 'English'},
  ),
  if (kIsWeb)
    'station.wideWebTheme': _Spec(
      label: (c) => _t(c, '宽屏主题', 'Wide-screen theme'),
      segmented: true,
      choices: {
        'classic': (c) => _t(c, '经典', 'Classic'),
        'ccy': (c) => 'CCY',
      },
    ),
  'station.showVideoLatency': _Spec(
    label: (c) => _t(c, '显示视频延迟', 'Show video latency'),
    segmented: false,
  ),
  'station.notifyVehicleOnline': _Spec(
    label: (c) => _t(c, '小车上线', 'Vehicle online'),
    segmented: false,
  ),
};

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.choices,
    required this.value,
    required this.onChanged,
  });
  final Map<String, String Function(BuildContext)> choices;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final keys = choices.keys.toList();
    return Container(
      height: 26,
      decoration: BoxDecoration(border: Border.all(color: T.hair, width: _hair)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < keys.length; i++) ...[
            if (i != 0) const VerticalDivider(width: _hair, color: T.hair),
            GestureDetector(
              onTap: () => onChanged(keys[i]),
              child: Container(
                width: 82,
                alignment: Alignment.center,
                color: keys[i] == value
                    ? T.accent.withValues(alpha: 0.38)
                    : Colors.transparent,
                child: Text(
                  choices[keys[i]]!(context),
                  style: sans(
                    TS.caption,
                    keys[i] == value ? T.text1 : T.text2,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.on, required this.onChanged});
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!on),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          width: 38,
          height: 18,
          padding: const EdgeInsets.all(2),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: on ? T.accent.withValues(alpha: 0.38) : T.slot,
            border: Border.all(color: on ? T.accentEdge : T.hair, width: _hair),
          ),
          child: Container(
            width: 14,
            height: 12,
            color: on ? T.accent : T.text3,
          ),
        ),
      ),
    );
  }
}