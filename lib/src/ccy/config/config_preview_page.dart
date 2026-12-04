import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/settings_shell.dart';
import 'config_loader.dart';
import 'layout_validator.dart';
import 'module_card_view.dart';
import 'module_config.dart';

/// Spike 预览页：一张由配置生成的卡 + 配置清单 + 校验结论。
class ConfigPreviewPage extends StatefulWidget {
  const ConfigPreviewPage({
    super.key,
    this.scenario = 'normal',
  });

  /// normal = 正常布局；broken = 故意写错的布局（用于演示校验器）。
  final String scenario;

  @override
  State<ConfigPreviewPage> createState() => _ConfigPreviewPageState();
}

class _ConfigPreviewPageState extends State<ConfigPreviewPage> {
  ConfigBundle? _bundle;
  ModuleRuntime? _runtime;
  Timer? _ticker;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final demo = widget.scenario == 'demo';
      final bundle = await const ConfigLoader().load(
        capabilitiesAsset: demo
            ? ConfigLoader.demoCapabilitiesPath
            : ConfigLoader.capabilitiesPath,
        layoutAsset: widget.scenario == 'broken'
            ? ConfigLoader.brokenLayoutPath
            : demo
            ? ConfigLoader.demoLayoutPath
            : ConfigLoader.layoutPath,
      );
      if (!mounted) return;
      final runtime = ModuleRuntime(bundle.capabilities);
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(milliseconds: 400), (_) {
        final phase = DateTime.now().millisecondsSinceEpoch / 400;
        runtime.updateTelemetry(
          speed: 0.42 + (phase % 10) * 0.01,
          battery: 22.4,
          extras: {
            'distance': 0.83 + (phase % 7) * 0.01,
            'current': 12.4,
            'temp': 36.5,
          },
          channelRows: [
            {'id': 'A', 'target': '1280', 'actual': '1274', 'state': 'RUN'},
            {'id': 'B', 'target': '1280', 'actual': '1281', 'state': 'RUN'},
            {'id': 'C', 'target': '0900', 'actual': '0855', 'state': 'DERATE'},
            {'id': 'D', 'target': '—', 'actual': '—', 'state': 'STALE'},
          ],
        );
      });
      setState(() {
        _bundle = bundle;
        _runtime = runtime;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle;
    return CcyPageShell(
      title: '模块卡配置',
      tag: 'SPIKE',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Text(_error!, style: sans(TS.caption, T.danger))
                else if (bundle == null)
                  const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 420,
                        child: ListenableBuilder(
                          listenable: _runtime!,
                          builder: (context, _) => ModuleCardView(
                            layout: bundle.layout,
                            card: bundle.layout.cards.first,
                            capabilities: bundle.capabilities,
                            runtime: _runtime!,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _validationPanel(bundle.validation)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _filesPanel(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _validationPanel(LayoutValidation validation) {
    return CcySection(
      title: '校验结果',
      tag: validation.ok ? 'PASS' : 'FAIL',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                validation.ok ? '通过' : '${validation.issues.length} 个问题',
                style: sans(
                  TS.caption,
                  validation.ok ? T.ok : T.danger,
                  w: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'L1 ${validation.l1Passed ? 'OK' : 'FAIL'}',
                style: mono(TS.micro, T.text3, ls: 1),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final issue in validation.issues)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${issue.code}  ${issue.message}',
                style: sans(TS.micro, T.text2),
              ),
            ),
          if (validation.ok)
            Text(
              'L1 结构 / L2 绑定 / L3 策略 全部通过',
              style: sans(TS.micro, T.text3),
            ),
        ],
      ),
    );
  }

  Widget _filesPanel() {
    return CcySection(
      title: '配置文件',
      tag: 'FILES',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final path in [
            widget.scenario == 'demo'
                ? ConfigLoader.demoCapabilitiesPath
                : ConfigLoader.capabilitiesPath,
            widget.scenario == 'broken'
                ? ConfigLoader.brokenLayoutPath
                : widget.scenario == 'demo'
                ? ConfigLoader.demoLayoutPath
                : ConfigLoader.layoutPath,
            ConfigLoader.schemaPath,
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(path, style: mono(TS.micro, T.text2, ls: 0.2)),
            ),
        ],
      ),
    );
  }
}