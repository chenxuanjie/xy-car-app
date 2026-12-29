import 'package:flutter/material.dart';

import '../data/store.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import '../ui/settings_shell.dart';
import 'config_loader.dart';
import 'module_card_view.dart';
import 'store_card_runtime.dart';

/// 用真实 Store 的数据驱动一张配置卡：验证「配置 → 渲染 → 实时值」闭环。
class ConfigLivePage extends StatefulWidget {
  const ConfigLivePage({super.key, required this.store});

  final Store store;

  @override
  State<ConfigLivePage> createState() => _ConfigLivePageState();
}

class _ConfigLivePageState extends State<ConfigLivePage> {
  ConfigBundle? _bundle;
  StoreCardRuntime? _runtime;
  String? _error;

  @override
  void initState() {
    super.initState();
    _runtime = StoreCardRuntime(widget.store);
    _load();
  }

  Future<void> _load() async {
    try {
      final bundle = await const ConfigLoader().load(
        capabilitiesAsset: ConfigLoader.liveCapabilitiesPath,
        layoutAsset: ConfigLoader.liveLayoutPath,
      );
      if (mounted) setState(() => _bundle = bundle);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  void dispose() {
    _runtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle;
    return CcyPageShell(
      title: '实时配置卡',
      tag: 'LIVE',
      child: _error != null
          ? Center(child: Text(_error!, style: sans(TS.caption, T.danger)))
          : bundle == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Preview must not take ownership of the production emergency button.
                      ListenableBuilder(
                        listenable: _runtime!,
                        builder: (context, _) => ModuleCardView(
                          layout: bundle.layout,
                          card: bundle.layout.cards.first,
                          capabilities: bundle.capabilities,
                          runtime: _runtime!,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CcySection(
                        title: '数据来源',
                        tag: 'STORE',
                        child: Text(
                          '速度/角速度/轮速来自 motion/state，\nRTT/丢包来自 system/link，400ms 或收到帧时刷新。',
                          style: sans(TS.micro, T.text3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
