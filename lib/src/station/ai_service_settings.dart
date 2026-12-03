import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

typedef AiServiceSettingsDraft = ({
  String provider,
  String name,
  String baseUrl,
  String apiKey,
  String model,
  String? effort,
  String tier,
});

enum AiServiceCheckStep { saving, loadingModels, probingChat }

enum AiServiceCheckState { ready, selectModel, failed }

typedef AiServiceCheckResult = ({
  AiServiceSettingsDraft draft,
  List<String> models,
  AiServiceCheckState state,
  String message,
});

typedef SaveAiService =
    Future<AiServiceCheckResult> Function(
      AiServiceSettingsDraft draft,
      ValueChanged<AiServiceCheckStep> onProgress,
    );

const accountAiProvider = 'builtin:loomex';
const newAiProvider = 'custom:new';

const defaultAiServicePresets = <AiServiceSettingsDraft>[
  (
    provider: accountAiProvider,
    name: 'Loomex',
    baseUrl: 'https://www.loomex.lol/v1',
    apiKey: '',
    model: '',
    effort: 'low',
    tier: 'default',
  ),
  (
    provider: 'builtin:openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    apiKey: '',
    model: '',
    effort: null,
    tier: 'default',
  ),
  (
    provider: 'builtin:deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com',
    apiKey: '',
    model: '',
    effort: null,
    tier: 'default',
  ),
  (
    provider: newAiProvider,
    name: '',
    baseUrl: '',
    apiKey: '',
    model: '',
    effort: null,
    tier: 'default',
  ),
];

/// Default AI service card adapted from the Board Game Agent settings card.
/// The host supplies persistence, provider requests, and its current theme.
class DefaultAiServiceSettings extends StatefulWidget {
  const DefaultAiServiceSettings({
    super.key,
    required this.initial,
    required this.presets,
    required this.accountModels,
    required this.effortsFor,
    required this.onSave,
    required this.text,
    this.accountAction,
    this.customFooter,
    this.transferMenu,
    this.accountOptions = true,
    this.accountEfforts,
    this.embedded = false,
  });

  final AiServiceSettingsDraft initial;
  final List<AiServiceSettingsDraft> presets;
  final List<String> accountModels;
  final List<String> Function(String model) effortsFor;
  final SaveAiService onSave;
  final String Function(String zh, String en) text;
  final Widget? accountAction, customFooter, transferMenu;
  final bool accountOptions;
  final List<String>? accountEfforts;
  final bool embedded;

  @override
  State<DefaultAiServiceSettings> createState() =>
      _DefaultAiServiceSettingsState();
}

class _DefaultAiServiceSettingsState extends State<DefaultAiServiceSettings> {
  late final _name = TextEditingController(text: _saved.name);
  late final _address = TextEditingController(text: _saved.baseUrl);
  late final _key = TextEditingController(text: _saved.apiKey);
  late AiServiceSettingsDraft _saved = widget.initial;
  late String _provider = _saved.provider;
  late String _model = _saved.model;
  late String? _effort = _saved.effort;
  late String _tier = _saved.tier;
  late String? _storedKeyAddress = _saved.apiKey.isEmpty
      ? null
      : _saved.baseUrl;
  List<String> _models = const [];
  bool _showKey = false;
  AiServiceCheckStep? _step;
  AiServiceCheckResult? _result;

  bool get _managed => _provider == accountAiProvider;
  bool get _saving => _step != null;

  AiServiceSettingsDraft get _draft => (
    provider: _provider,
    name: _name.text.trim(),
    baseUrl: _address.text.trim(),
    apiKey: _key.text.trim(),
    model: _model,
    effort: _effort,
    tier: _tier,
  );

  @override
  void didUpdateWidget(DefaultAiServiceSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initial != oldWidget.initial) _saved = widget.initial;
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _key.dispose();
    super.dispose();
  }

  void _setDraft(AiServiceSettingsDraft draft) {
    _provider = draft.provider;
    _name.text = draft.name;
    _address.text = draft.baseUrl;
    _key.text = draft.apiKey;
    _storedKeyAddress = draft.apiKey.isEmpty ? null : draft.baseUrl;
    _model = draft.model;
    _effort = draft.effort;
    _tier = draft.tier;
    _showKey = false;
  }

  void _selectProvider(AiServiceSettingsDraft draft) => setState(() {
    _setDraft(draft);
    _models = const [];
    _result = null;
  });

  Future<void> _saveAndCheck() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = AiServiceCheckStep.saving;
      _result = null;
    });
    try {
      final result = await widget.onSave(_draft, (step) {
        if (mounted) setState(() => _step = step);
      });
      if (!mounted) return;
      setState(() {
        _setDraft(result.draft);
        _models = result.models;
        _result = result;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _result = (
          draft: _draft,
          models: _models,
          state: AiServiceCheckState.failed,
          message: widget.text(
            'AI 配置未能保存，请重试。',
            'Could not save the AI configuration.',
          ),
        );
      });
    } finally {
      if (mounted) setState(() => _step = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final presets = {
      for (final preset in defaultAiServicePresets) preset.provider: preset,
      _saved.provider: _saved,
      for (final preset in widget.presets) preset.provider: preset,
    };
    final selectedModel = _model.isNotEmpty || !_managed
        ? _model
        : widget.accountModels.firstOrNull ?? '';
    final modelIds = <String>{
      ...(_managed ? widget.accountModels : _models),
      if (_model.isNotEmpty) _model,
    };
    final modelHint = switch (_step) {
      AiServiceCheckStep.loadingModels => text('正在获取…', 'Loading…'),
      _ when _result?.state == AiServiceCheckState.failed && modelIds.isEmpty =>
        text('获取失败', 'Load failed'),
      _ => text('保存并检测后选择', 'Save & check first'),
    };
    final provider = _dropdown(
      key: const ValueKey('desktop-settings-ai-provider'),
      label: text('供应商', 'Provider'),
      selected: _provider,
      values: presets.keys,
      itemLabel: (value) => value == newAiProvider
          ? text('自定义服务商(仅openai)', 'Custom provider (OpenAI only)')
          : presets[value]!.name,
      selectedLabel: (value) =>
          value == newAiProvider ? text('自定义', 'Custom') : presets[value]!.name,
      onChanged: _saving ? null : (value) => _selectProvider(presets[value]!),
    );
    final model = _dropdown(
      key: const ValueKey('desktop-settings-ai-model'),
      label: text('模型', 'Model'),
      selected: selectedModel.isEmpty ? null : selectedModel,
      hint: modelHint,
      values: modelIds,
      itemLabel: (value) => value,
      loading: _step == AiServiceCheckStep.loadingModels,
      onChanged: _saving || modelIds.isEmpty
          ? null
          : (value) => setState(() {
              _model = value;
              final efforts = _managed
                  ? widget.accountEfforts ?? widget.effortsFor(value)
                  : widget.effortsFor(value);
              if (!efforts.contains(_effort)) _effort = null;
              _result = null;
            }),
    );
    final reasoning = _dropdown(
      key: const ValueKey('desktop-settings-ai-reasoning'),
      label: text('推理强度', 'Reasoning effort'),
      selected: _managed && !widget.accountOptions ? 'low' : _effort,
      hint: text('选择强度', 'Select effort'),
      values: _managed
          ? !widget.accountOptions
                ? const ['low']
                : widget.accountEfforts ?? widget.effortsFor(selectedModel)
          : widget.effortsFor(selectedModel),
      itemLabel: (value) => switch (value) {
        'automatic' => text('自动', 'Automatic'),
        'low' => text('低', 'Low'),
        'medium' => text('中', 'Medium'),
        'high' => text('高', 'High'),
        'xhigh' => text('极高', 'Extra high'),
        'max' => text('最高', 'Maximum'),
        _ => value,
      },
      onChanged: _saving || (_managed && !widget.accountOptions)
          ? null
          : (value) => setState(() {
              _effort = value;
              _result = null;
            }),
    );
    final tier = _dropdown(
      key: const ValueKey('desktop-settings-ai-speed'),
      label: text('服务等级', 'Service tier'),
      selected: _managed && !widget.accountOptions ? 'default' : _tier,
      values: const ['default', 'fast'],
      itemLabel: (value) =>
          value == 'fast' ? text('快速', 'Fast') : text('标准', 'Standard'),
      onChanged: _saving || (_managed && !widget.accountOptions)
          ? null
          : (value) => setState(() {
              _tier = value;
              _result = null;
            }),
    );

    final result = _result;
    final status = switch (_step) {
      AiServiceCheckStep.saving => text('正在保存配置…', 'Saving configuration…'),
      AiServiceCheckStep.loadingModels => text(
        '正在获取 /models…',
        'Fetching /models…',
      ),
      AiServiceCheckStep.probingChat => text(
        '正在探测 Chat Completions…',
        'Probing Chat Completions…',
      ),
      null when result != null => switch (result.state) {
        AiServiceCheckState.ready =>
          '${text('连接正常', 'Connection ready')} · ${result.message}',
        AiServiceCheckState.selectModel =>
          '${text('待选模型', 'Select a model')} · ${result.message}',
        AiServiceCheckState.failed =>
          '${text('检测失败', 'Check failed')} · ${result.message}',
      },
      null when _draft != _saved => text(
        '配置已修改，请保存并检测',
        'Changes pending; save and check',
      ),
      null when !_managed && _key.text.isEmpty => text('未配置', 'Not configured'),
      null => text('尚未检测', 'Not checked'),
    };
    final statusColor = switch (result?.state) {
      AiServiceCheckState.failed => colors.error,
      AiServiceCheckState.ready => colors.primary,
      AiServiceCheckState.selectModel => colors.tertiary,
      null => colors.onSurfaceVariant,
    };
    final statusText = _tier == 'fast' && !_saving
        ? '$status ${text('Fast 可能额外计费，是否生效由服务商决定。', 'Fast may cost more; availability depends on the provider.')}'
        : status;

    final transferMenu =
        widget.transferMenu ??
        PopupMenuButton<bool>(
          key: const ValueKey('settings-transfer-menu-ai'),
          enabled: !_saving,
          tooltip: text('导入 / 导出', 'Import / Export'),
          position: PopupMenuPosition.under,
          offset: const Offset(0, 4),
          borderRadius: BorderRadius.circular(8),
          color: colors.surfaceContainerHigh,
          surfaceTintColor: Colors.transparent,
          elevation: 4,
          shadowColor: colors.shadow.withValues(alpha: .25),
          shape: _menuShape(colors),
          onSelected: (exporting) => unawaited(_transfer(exporting)),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: false,
              height: 44,
              child: Text(text('粘贴导入', 'Paste to import')),
            ),
            PopupMenuItem(
              value: true,
              height: 44,
              child: Text(text('复制配置', 'Copy configuration')),
            ),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.import_export_rounded,
                    size: 18,
                    color: _saving ? colors.outline : colors.primary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: ExcludeSemantics(
                      child: Text(
                        text('导入 / 导出', 'Import / Export'),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: _saving
                              ? colors.outline
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    final form = LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final stacked =
            MediaQuery.sizeOf(context).width < 600 ||
            constraints.maxWidth < 272 * textScale;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.embedded) ...[
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: colors.primary,
                    size: 23,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      text('AI 服务', 'AI Service'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Flexible(child: transferMenu),
                ],
              ),
              const SizedBox(height: 13),
            ] else ...[
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: transferMenu,
              ),
              const SizedBox(height: 4),
            ],
            _pair(provider, model, stacked: stacked, widerSecond: true),
            if (_provider == newAiProvider) ...[
              const SizedBox(height: 12),
              _field(
                const ValueKey('desktop-settings-ai-custom-provider'),
                text('供应商名称', 'Provider name'),
                _name,
                enabled: !_saving,
                onChanged: (_) => setState(() => _result = null),
              ),
            ],
            if (!_managed) ...[
              const SizedBox(height: 12),
              _field(
                const ValueKey('desktop-settings-ai-api-key'),
                'API Key',
                _key,
                enabled: !_saving,
                obscure: !_showKey,
                suffix: IconButton(
                  tooltip: _showKey
                      ? text('隐藏 API Key', 'Hide API Key')
                      : text('显示 API Key', 'Show API Key'),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _showKey = !_showKey),
                  icon: Icon(
                    _showKey
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                ),
                onChanged: (_) {
                  _storedKeyAddress = null;
                  _invalidateModels();
                },
              ),
            ],
            const SizedBox(height: 12),
            _field(
              const ValueKey('desktop-settings-ai-base-url'),
              text('接口地址', 'Base URL'),
              _address,
              enabled: !_saving && !_managed,
              keyboardType: TextInputType.url,
              onChanged: (address) {
                if (_storedKeyAddress case final stored?
                    when stored != address.trim()) {
                  _storedKeyAddress = null;
                  _key.clear();
                }
                _invalidateModels();
              },
            ),
            const SizedBox(height: 12),
            _pair(reasoning, tier, stacked: stacked),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 7),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      statusText,
                      key: const ValueKey('desktop-settings-ai-status'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: statusColor,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_managed ? widget.accountAction : widget.customFooter
                case final footer?)
              Padding(padding: const EdgeInsets.only(top: 4), child: footer),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                key: const ValueKey('desktop-settings-ai-save-check'),
                onPressed: _saving ? null : _saveAndCheck,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : const Icon(Icons.sync_rounded, size: 17),
                label: Text(
                  _saving
                      ? text('检测中', 'Checking')
                      : text('保存并检测', 'Save & check'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.standard,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    const cardKey = ValueKey('desktop-settings-card-ai-service');
    if (widget.embedded) {
      return Padding(
        key: cardKey,
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
        child: form,
      );
    }
    return Container(
      key: cardKey,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: form,
    );
  }

  void _invalidateModels() => setState(() {
    _models = const [];
    _model = '';
    _effort = null;
    _result = null;
  });

  Future<void> _transfer(bool exporting) async {
    final imported = await Navigator.of(context).push<AiServiceSettingsDraft>(
      MaterialPageRoute(
        builder: (_) => _AiServiceTransferPage(
          exporting: exporting,
          saved: _saved,
          text: widget.text,
        ),
      ),
    );
    if (!mounted || imported == null) return;
    _selectProvider(imported);
  }

  Widget _pair(
    Widget first,
    Widget second, {
    required bool stacked,
    bool widerSecond = false,
  }) => stacked
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 12), second],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: first),
            const SizedBox(width: 12),
            Expanded(flex: widerSecond ? 6 : 5, child: second),
          ],
        );

  Widget _dropdown({
    required Key key,
    required String label,
    required String? selected,
    required Iterable<String> values,
    required String Function(String) itemLabel,
    required ValueChanged<String>? onChanged,
    String Function(String)? selectedLabel,
    String? hint,
    bool loading = false,
  }) {
    final items = {for (final value in values) value: itemLabel(value)};
    final current = items.containsKey(selected) ? selected : null;
    return _label(
      label,
      _AiSettingsSelect(
        key: key,
        items: items,
        selected: current,
        label: current == null
            ? hint ?? label
            : (selectedLabel ?? itemLabel)(current),
        loading: loading,
        onChanged: items.isEmpty ? null : onChanged,
      ),
    );
  }

  Widget _field(
    Key key,
    String label,
    TextEditingController controller, {
    required bool enabled,
    required ValueChanged<String> onChanged,
    bool obscure = false,
    TextInputType? keyboardType,
    Widget? suffix,
  }) => _label(
    label,
    TextField(
      key: key,
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: _decoration(Theme.of(context).colorScheme).copyWith(
        suffixIcon: suffix,
        suffixIconConstraints: const BoxConstraints(
          minWidth: 44,
          minHeight: 44,
        ),
      ),
    ),
  );

  static InputDecoration _decoration(ColorScheme colors) {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
    );
    return InputDecoration(
      isDense: true,
      constraints: const BoxConstraints(minHeight: 48),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: border,
      enabledBorder: border.copyWith(
        borderSide: BorderSide(color: colors.outline),
      ),
      disabledBorder: border.copyWith(
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    );
  }

  Widget _label(String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 4),
      Semantics(label: label, child: field),
    ],
  );
}

class _AiServiceTransferPage extends StatefulWidget {
  const _AiServiceTransferPage({
    required this.exporting,
    required this.saved,
    required this.text,
  });

  final bool exporting;
  final AiServiceSettingsDraft saved;
  final String Function(String, String) text;

  @override
  State<_AiServiceTransferPage> createState() => _AiServiceTransferPageState();
}

class _AiServiceTransferPageState extends State<_AiServiceTransferPage> {
  static const _codePrefix = 'BGA1:';
  static const _fieldLabels = {
    'name': ('服务名称', 'Service name'),
    'baseUrl': ('地址', 'URL'),
    'apiKey': ('API Key', 'API Key'),
    'model': ('模型', 'Model'),
    'apiKeyHeader': ('密钥请求头', 'Key header'),
    'chatPath': ('请求路径', 'Request path'),
    'reasoningEffort': ('推理强度', 'Reasoning effort'),
    'responseSpeed': ('服务等级', 'Service tier'),
    'serviceMode': ('服务方式', 'Service mode'),
  };

  final _input = TextEditingController();
  String? _status;
  bool _includeKey = false;
  bool _readable = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  String get _output {
    final saved = widget.saved;
    final ai = {
      'name': saved.name,
      'baseUrl': saved.baseUrl,
      if (_includeKey) 'apiKey': saved.apiKey,
      'model': saved.model,
      'apiKeyHeader': 'Authorization',
      'chatPath': '/chat/completions',
      'reasoningEffort': saved.effort ?? 'automatic',
      'responseSpeed': saved.tier == 'fast' ? 'fast' : 'standard',
      'serviceMode': saved.provider == accountAiProvider ? 'account' : 'byok',
    };
    if (_readable) {
      return [
        '[AI]',
        for (final entry in ai.entries)
          '${widget.text(_fieldLabels[entry.key]!.$1, _fieldLabels[entry.key]!.$2)}: ${jsonEncode(entry.value)}',
      ].join('\n');
    }
    final payload = {
      'format': 'board-game-agent.settings',
      'version': 1,
      'ai': ai,
    };
    final envelope = jsonEncode({
      'payload': payload,
      'checksum': sha256.convert(utf8.encode(jsonEncode(payload))).toString(),
    });
    return '$_codePrefix${base64Url.encode(utf8.encode(envelope))}';
  }

  static Map<String, dynamic> _parseTransfer(String source) {
    if (source.length > 64 * 1024) throw const FormatException();
    final code = RegExp(r'BGA1:\S+').firstMatch(source)?.group(0);
    if (code != null) {
      final wrapped = jsonDecode(
        utf8.decode(
          base64Url.decode(
            base64Url.normalize(code.substring(_codePrefix.length)),
          ),
        ),
      );
      if (wrapped is! Map<String, dynamic> ||
          wrapped['payload'] is! Map<String, dynamic>) {
        throw const FormatException();
      }
      final payload = wrapped['payload'] as Map<String, dynamic>;
      if (payload['format'] != 'board-game-agent.settings' ||
          payload['version'] != 1 ||
          wrapped['checksum'] !=
              sha256.convert(utf8.encode(jsonEncode(payload))).toString()) {
        throw const FormatException();
      }
      return payload;
    }
    if (source.startsWith('{')) {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException();
    }
    final ai = <String, dynamic>{};
    var inAiSection = false;
    for (final line in const LineSplitter().convert(source)) {
      final trimmed = line.trim();
      if (trimmed.startsWith('[')) inAiSection = trimmed == '[AI]';
      final colon = trimmed.indexOf(':');
      if (!inAiSection || colon < 0) continue;
      final label = trimmed.substring(0, colon).trim().toLowerCase();
      for (final field in _fieldLabels.entries) {
        if (label == field.value.$1.toLowerCase() ||
            label == field.value.$2.toLowerCase()) {
          ai[field.key] = jsonDecode(trimmed.substring(colon + 1));
          break;
        }
      }
    }
    return ai;
  }

  void _import() {
    final text = widget.text;
    final source = _input.text.trim();
    try {
      final decoded = _parseTransfer(source);
      final ai = decoded['ai'] ?? decoded;
      if (ai is! Map<String, dynamic>) throw const FormatException();
      if ((ai['apiKeyHeader'] != null &&
              ai['apiKeyHeader'] != 'Authorization') ||
          (ai['chatPath'] != null && ai['chatPath'] != '/chat/completions')) {
        throw const FormatException();
      }
      if (ai['serviceMode'] == 'account' && ai['name'] == 'Loomex') {
        final preset = defaultAiServicePresets.first;
        Navigator.of(context).pop((
          provider: preset.provider,
          name: preset.name,
          baseUrl: preset.baseUrl,
          apiKey: '',
          model: ai['model'] is String ? ai['model'] as String : '',
          effort: preset.effort,
          tier: preset.tier,
        ));
        return;
      }
      if (ai case {
        'name': final String name,
        'baseUrl': final String address,
      }) {
        final effort = ai['reasoningEffort'];
        Navigator.of(context).pop((
          provider: newAiProvider,
          name: name.trim(),
          baseUrl: address.trim(),
          apiKey: ai['apiKey'] is String ? ai['apiKey'] as String : '',
          model: ai['model'] is String ? ai['model'] as String : '',
          effort:
              const {'low', 'medium', 'high', 'xhigh', 'max'}.contains(effort)
              ? effort as String
              : null,
          tier: ai['responseSpeed'] == 'fast' ? 'fast' : 'default',
        ));
        return;
      }
    } on FormatException {
      // Report invalid input without exposing pasted credentials.
    }
    setState(
      () => _status = text('请输入有效的 AI 配置。', 'Enter a valid AI configuration.'),
    );
  }

  Future<void> _copy() async {
    final text = widget.text;
    String status;
    try {
      await Clipboard.setData(ClipboardData(text: _output));
      status = text('配置已复制。', 'Configuration copied.');
    } on PlatformException {
      status = text(
        '复制失败，可以手动选择文本。',
        'Copy failed. Select the text to copy it manually.',
      );
    }
    if (mounted) setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final exporting = widget.exporting;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          exporting
              ? text('复制配置', 'Copy configuration')
              : text('粘贴导入', 'Paste to import'),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (exporting) ...[
                    if (widget.saved.apiKey.isNotEmpty)
                      SwitchListTile(
                        title: Text(text('包含 API Key', 'Include API Key')),
                        subtitle: _includeKey
                            ? Text(
                                text(
                                  '配置码未加密，只分享给可信任的人。',
                                  'Codes are unencrypted. Share with trusted recipients.',
                                ),
                              )
                            : null,
                        value: _includeKey,
                        onChanged: (value) => setState(() {
                          _includeKey = value;
                          _status = null;
                        }),
                      ),
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: false,
                          label: Text(text('配置码', 'Code')),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text(text('可读文本', 'Text')),
                        ),
                      ],
                      selected: {_readable},
                      onSelectionChanged: (value) =>
                          setState(() => _readable = value.single),
                    ),
                    const SizedBox(height: 12),
                    SelectableText(_output),
                  ] else ...[
                    TextField(
                      controller: _input,
                      minLines: 6,
                      maxLines: 14,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: text('AI 配置', 'AI configuration'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton(
                      onPressed: exporting ? _copy : _import,
                      child: Text(
                        exporting
                            ? text('复制配置', 'Copy configuration')
                            : text('填入设置', 'Fill settings'),
                      ),
                    ),
                  ),
                  if (_status case final status?)
                    Semantics(liveRegion: true, child: Text(status)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

RoundedRectangleBorder _menuShape(ColorScheme colors) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: colors.outlineVariant),
);

class _AiSettingsSelect extends StatefulWidget {
  const _AiSettingsSelect({
    required super.key,
    required this.items,
    required this.selected,
    required this.label,
    required this.loading,
    required this.onChanged,
  });

  final Map<String, String> items;
  final String? selected;
  final String label;
  final bool loading;
  final ValueChanged<String>? onChanged;

  @override
  State<_AiSettingsSelect> createState() => _AiSettingsSelectState();
}

class _AiSettingsSelectState extends State<_AiSettingsSelect> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          math.max(constraints.maxWidth, 176.0),
          math.max(0.0, viewportWidth - 24),
        );
        final itemStyle = MenuItemButton.styleFrom(
          minimumSize: Size.fromHeight(viewportWidth < 600 ? 44 : 36),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          foregroundColor: colors.onSurface,
          overlayColor: colors.onSurface,
          textStyle: theme.textTheme.bodyMedium,
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        );
        return MenuAnchor(
          childFocusNode: _focus,
          crossAxisUnconstrained: false,
          alignmentOffset: const Offset(0, 5),
          clipBehavior: Clip.antiAlias,
          style: MenuStyle(
            alignment: AlignmentDirectional.bottomStart,
            visualDensity: VisualDensity.standard,
            minimumSize: WidgetStatePropertyAll(Size(width, 0)),
            maximumSize: WidgetStatePropertyAll(Size(width, 280)),
            padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
            backgroundColor: WidgetStatePropertyAll(
              colors.surfaceContainerHigh,
            ),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            shadowColor: WidgetStatePropertyAll(
              colors.shadow.withValues(alpha: .25),
            ),
            elevation: const WidgetStatePropertyAll(4),
            shape: WidgetStatePropertyAll(_menuShape(colors)),
          ),
          menuChildren: [
            for (final item in widget.items.entries)
              MenuItemButton(
                onPressed: widget.onChanged == null
                    ? null
                    : () => widget.onChanged?.call(item.key),
                requestFocusOnHover: false,
                style: item.key == widget.selected
                    ? itemStyle.copyWith(
                        backgroundColor: WidgetStatePropertyAll(
                          colors.primary.withValues(alpha: .08),
                        ),
                      )
                    : itemStyle,
                trailingIcon: item.key == widget.selected
                    ? Icon(Icons.check_rounded, color: colors.primary, size: 16)
                    : null,
                child: Semantics(
                  selected: item.key == widget.selected,
                  child: Text(
                    item.value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
          builder: (context, controller, _) {
            final enabled = widget.onChanged != null;
            return MergeSemantics(
              child: Semantics(
                expanded: enabled ? controller.isOpen : null,
                child: OutlinedButton(
                  focusNode: _focus,
                  onPressed: !enabled
                      ? null
                      : () {
                          if (controller.isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        },
                  style:
                      OutlinedButton.styleFrom(
                        textStyle: theme.textTheme.bodyLarge,
                        foregroundColor: colors.onSurface,
                        disabledForegroundColor: colors.onSurface.withValues(
                          alpha: .38,
                        ),
                        minimumSize: const Size.fromHeight(48),
                        visualDensity: VisualDensity.standard,
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          10,
                          8,
                          8,
                          8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ).copyWith(
                        side: WidgetStateProperty.resolveWith((states) {
                          if (!enabled) {
                            return BorderSide(color: colors.outlineVariant);
                          }
                          if (controller.isOpen ||
                              states.contains(WidgetState.focused)) {
                            return BorderSide(color: colors.primary);
                          }
                          return BorderSide(color: colors.outline);
                        }),
                      ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (widget.loading)
                        const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 1.6),
                        )
                      else
                        Icon(
                          controller.isOpen
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
