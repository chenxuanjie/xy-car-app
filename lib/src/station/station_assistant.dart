import 'dart:async';
import 'dart:convert';

import 'package:app_ai_assistant/app_ai_assistant.dart'
    show
        AgUiClient,
        AgUiRunInput,
        AgUiRunControl,
        AssistantConversation,
        AssistantLocalizations,
        AssistantMessage,
        AssistantModelSetting,
        AssistantOption,
        AssistantPage,
        AssistantPageOptions,
        AssistantPageOptionsBuilder,
        AssistantPrompt,
        AssistantRole,
        AssistantWorkspace;
import 'package:app_ai_client/app_ai_client.dart' show AiClientException;
import 'package:app_ai_assistant_services/app_ai_assistant_services.dart';
import 'package:app_client/app_client.dart'
    show AppClientFailure, SyncCredentialScope;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';

import '../account/account_session.dart';
import '../ccy/data/store.dart';
import '../network/service_http_client.dart';
import 'ai_service_settings.dart';
import 'assistant_history_store.dart';
import 'custom_ai_service.dart';
import 'station_vehicles.dart';

enum AssistantTopic { connection, video }

typedef AssistantAccount = ({AccountSession session, String userId});
typedef _ModelCatalog = ({
  String defaultModel,
  List<String> models,
  List<String> efforts,
  List<String> tiers,
});

final class StationAssistant {
  StationAssistant({
    required this.useAccountService,
    required AssistantAccount? Function() readAccount,
    required SharedPreferences historyPreferences,
    http.Client? transport,
    AiServicePreferences? servicePreferences,
  }) : _readAccount = readAccount,
       _history = AssistantHistoryStore(historyPreferences),
       _webPreferences = kIsWeb ? historyPreferences : null,
       _servicePreferences = ValueNotifier(
         servicePreferences ?? AiServicePreferences(),
       ) {
    _endpoint = _configuredEndpoint();
    _http = _AssistantTransport(
      readAccount: _currentAccount,
      readCustomService: () => _customService,
      requiresCustomService: () => _active.provider != accountAiProvider,
      customEndpoint: _endpoint != null,
      network: transport ?? createServiceHttpClient(),
    );
    _client = AgUiClient(
      client: _http,
      endpoint: _endpoint ?? Uri.https('diagnostics.invalid', '/agent'),
      runControl: _http.remoteRuns,
      idleTimeout: const Duration(seconds: 130),
      maxMessages: 16,
      maxMessageCharacters: 16000,
      maxRequestBytes: 128 * 1024,
    );
    _conversation = AssistantConversation(_client, commitPending: flush);
    _workspace = AssistantWorkspace(
      _conversation,
      onHistoryChanged: _saveHistory,
      commitHistory: flush,
    );
    _restoreHistory();
  }

  final bool useAccountService;
  final AssistantAccount? Function() _readAccount;
  final AssistantHistoryStore _history;
  final SharedPreferences? _webPreferences;
  final ValueNotifier<AiServicePreferences> _servicePreferences;
  late final AgUiClient _client;
  late final Uri? _endpoint;
  late final _AssistantTransport _http;
  late final AssistantConversation _conversation;
  late final AssistantWorkspace _workspace;
  final _models = ValueNotifier(const AsyncSnapshot<_ModelCatalog>.nothing());
  final _customModels = ValueNotifier<List<String>>(const []);
  final _voice = AssistantVoice();
  final _syncStatus = ValueNotifier('local');
  AssistantSyncBinding? _sync;
  int _syncGeneration = 0;
  late final _serviceChanges = Listenable.merge([
    _models,
    _customModels,
    _servicePreferences,
    _syncStatus,
    _voice,
  ]);
  var _modelLoadRevision = 0;
  Future<void>? _modelLoading;
  bool _closed = false;
  Future<void>? _closing;
  bool _open = false;
  Map<String, Object?>? _snapshot;

  AiServiceSettingsDraft get _active => _servicePreferences.value.active;
  static const _defaultEffort = 'low';
  static const _defaultTier = 'default';
  static const _effortOptions = [
    'automatic',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
  ];
  static const _tierOptions = ['default', 'fast'];

  CustomAiService? get _customService => _active.provider == accountAiProvider
      ? null
      : CustomAiService.fromDraft(_active);

  AssistantAccount? _currentAccount() =>
      useAccountService &&
          _endpoint == null &&
          _active.provider == accountAiProvider
      ? _readAccount()
      : null;

  Future<void> loadModels({bool refresh = false}) {
    final account = _currentAccount();
    final state = _models.value;
    if (_modelLoading case final loading?) return loading;
    if (_closed ||
        account == null ||
        (!refresh && state.connectionState == ConnectionState.done)) {
      return Future.value();
    }
    late final Future<void> loading;
    loading = _loadAccountModels(account).whenComplete(() {
      if (identical(loading, _modelLoading)) _modelLoading = null;
    });
    return _modelLoading = loading;
  }

  Future<void> _loadAccountModels(AssistantAccount account) async {
    final state = _models.value;
    final revision = ++_modelLoadRevision;
    _models.value = state.inState(ConnectionState.waiting);
    try {
      final result = await account.session.request(
        'v1/ai/agent/models',
        expectedUser: account.userId,
      );
      final defaultModel = result['default_model'];
      final data = result['data'];
      final generation = result['generation_options'];
      List<String> advertised(
        String field,
        List<String> known,
        String fallback,
      ) {
        final entries = generation is Map ? generation[field] : null;
        if (entries is! List || !entries.contains(fallback)) return const [];
        return known.where(entries.contains).toList();
      }

      if (defaultModel is! String || defaultModel.isEmpty || data is! List) {
        throw const FormatException('Invalid model catalog');
      }
      final models = <String>{};
      for (final entry in data) {
        if (entry is! Map || entry['id'] is! String) {
          throw const FormatException('Invalid model');
        }
        models.add(entry['id'] as String);
      }
      if (!_closed &&
          revision == _modelLoadRevision &&
          _currentAccount() == account) {
        _models.value = AsyncSnapshot.withData(ConnectionState.done, (
          defaultModel: defaultModel,
          models: models.toList()..sort(),
          efforts: advertised('efforts', _effortOptions, _defaultEffort),
          tiers: advertised('tiers', _tierOptions, _defaultTier),
        ));
      }
    } on AppClientFailure catch (error) {
      _modelLoadFailed(revision, account, error);
    } on FormatException catch (error) {
      _modelLoadFailed(revision, account, error);
    }
  }

  void _modelLoadFailed(int revision, AssistantAccount account, Object error) {
    if (!_closed &&
        revision == _modelLoadRevision &&
        _currentAccount() == account) {
      _models.value = AsyncSnapshot.withError(ConnectionState.done, error);
    }
  }

  static Uri? _configuredEndpoint() {
    const address = String.fromEnvironment('XY_CAR_ASSISTANT_ENDPOINT');
    final endpoint = Uri.tryParse(address);
    if (endpoint == null ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasFragment) {
      return null;
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'};
    return endpoint.scheme == 'https' ||
            (endpoint.scheme == 'http' && loopback.contains(endpoint.host))
        ? endpoint
        : null;
  }

  Future<void> open(
    BuildContext context, {
    required AssistantTopic topic,
    required StationVehicles vehicles,
    ValueChanged<BuildContext>? onConfigureModels,
    Map<String, Object?>? video,
  }) async {
    if (_open) return;
    _open = true;
    _snapshot = _capture(vehicles, video);
    unawaited(loadModels());
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) {
            final page = _buildPage(
              (strings) => _options(
                strings,
                topic: topic,
                readSnapshot: () => _snapshot,
                onConfigureModels: onConfigureModels,
              ),
            );
            return page;
          },
        ),
      );
    } finally {
      _snapshot = null;
      _open = false;
    }
  }

  Widget buildTab(
    StationVehicles vehicles, {
    ValueChanged<BuildContext>? onConfigureModels,
  }) => _buildPage(
    (strings) => _options(
      strings,
      topic: AssistantTopic.connection,
      readSnapshot: () => _capture(vehicles, null),
      onConfigureModels: onConfigureModels,
      live: true,
    ),
  );

  Widget _buildPage(AssistantPageOptionsBuilder options) => ListenableBuilder(
    listenable: _serviceChanges,
    builder: (context, _) => Column(
      children: [
        if (_active.provider != accountAiProvider && _customService == null)
          Builder(
            builder: (context) {
              final strings = AssistantLocalizations.of(context);
              return MaterialBanner(
                content: Text(
                  strings.localized(
                    '请补全自定义 AI 服务配置。',
                    'Complete the custom AI service configuration.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () =>
                        options(strings).onConfigureModels?.call(context),
                    child: Text(
                      strings.localized('AI 服务设置', 'AI service settings'),
                    ),
                  ),
                ],
              );
            },
          ),
        if (const {'offline', 'updateRequired'}.contains(_syncStatus.value))
          Builder(
            builder: (context) {
              final text = AssistantLocalizations.of(context).localized;
              return MaterialBanner(
                content: Text(
                  _syncStatus.value == 'updateRequired'
                      ? text(
                          'NAS 尚未启用会话同步，历史保存在本机。',
                          'NAS chat sync is not enabled. History is saved on this device.',
                        )
                      : text(
                          '会话已保存在本机，正在等待 NAS 同步。',
                          'Saved on this device. Waiting for NAS sync.',
                        ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      final account = _readAccount();
                      if (account != null) unawaited(_openSync(account));
                    },
                    child: Text(text('重试', 'Retry')),
                  ),
                ],
              );
            },
          ),
        ValueListenableBuilder(
          valueListenable: _history,
          builder: (context, failed, _) {
            if (!failed) return const SizedBox.shrink();
            final text = AssistantLocalizations.of(context).localized;
            return MaterialBanner(
              content: Text(text('无法保存会话历史', 'Could not save chat history')),
              actions: [
                TextButton(
                  onPressed: _history.retry,
                  child: Text(text('重试', 'Retry')),
                ),
              ],
            );
          },
        ),
        Expanded(
          child: AssistantPage(
            conversation: _conversation,
            workspace: _workspace,
            options: options,
          ),
        ),
      ],
    ),
  );

  void _cacheLocalHistory() => _history.save(
    _workspace.savedThreads,
    activeThreadId: _workspace.current.state.threadId,
    viewState: _workspace.viewState,
  );

  void _saveHistory() {
    _cacheLocalHistory();
    _sync?.changed();
  }

  Future<void> flush() async {
    _cacheLocalHistory();
    await _history.retry();
    if (_history.value) throw StateError('Could not save assistant history.');
    await _sync?.flush();
  }

  Future<void> prepareAccountChange() async {
    for (final chat in _workspace.history) {
      chat.stop();
    }
    await _voice.stop();
    await flush();
  }

  Future<void> _openSync(AssistantAccount account) async {
    final generation = ++_syncGeneration;
    bool active() =>
        !_closed && generation == _syncGeneration && _readAccount() == account;
    final previous = _sync;
    _sync = null;
    if (previous != null) await previous.close();
    if (!active()) return;
    _syncStatus.value = 'connecting';
    AssistantSyncStore? store;
    try {
      final capabilities = await account.session.request(
        '/v1/capabilities',
        expectedUser: account.userId,
      );
      if (!active()) return;
      if (!(capabilities['entities'] as List? ?? []).contains(
        'assistant_conversations',
      )) {
        _syncStatus.value = 'updateRequired';
        return;
      }
      final data = await account.session.request(
        '/v1/datasets',
        expectedUser: account.userId,
      );
      final dataset = (data['datasets'] as List)
          .where((item) => item['kind'] == 'personal')
          .firstOrNull;
      if (dataset == null) throw StateError('No assistant dataset');
      store = await AssistantSyncStore.open(
        origin: account.session.origin,
        appId: 'xy_car_app',
        userId: account.userId,
        datasetId: dataset['id'] as String,
      );
      if (!active()) {
        await store.close();
        return;
      }
      await store.importLegacy(_workspace.savedThreads);
      final projection = await store.readProjection();
      if (!active()) {
        await store.close();
        return;
      }
      store.adopt(
        projection,
        preserveThreadIds: _workspace.history
            .where((chat) => chat.state.isRunning)
            .map((chat) => chat.state.threadId)
            .toSet(),
      );
      _workspace.reconcile(
        projection.threads,
        preserveThreadIds: projection.pendingThreadIds,
      );
      _cacheLocalHistory();
      final owned = store;
      final binding = AssistantSyncBinding(
        store: owned,
        workspace: _workspace,
        active: active,
        onProjected: _cacheLocalHistory,
      );
      _sync = binding;
      owned.addListener(() {
        if (active()) {
          _syncStatus.value = owned.connected ? 'synced' : 'offline';
        }
      });
      await owned.connect(
        request: (path, {body}) => account.session.request(
          path,
          body: body,
          expectedUser: account.userId,
        ),
        credentialScope: SyncCredentialScope(
          serviceOrigin: account.session.origin,
          appId: 'xy_car_app',
          userId: account.userId,
          proxyEndpoint: account.session.syncProxyEndpoint,
        ),
        active: active,
        httpClient: createServiceHttpClient,
      );
      if (active()) {
        _syncStatus.value = owned.connected && owned.syncError == null
            ? 'synced'
            : 'offline';
      }
    } catch (_) {
      if (active()) _syncStatus.value = 'offline';
      if (store != null && !identical(_sync?.store, store)) await store.close();
    }
  }

  void _restoreHistory() {
    final account = _readAccount();
    final saved = _history.load(
      origin: account?.session.origin,
      userId: account?.userId,
    );
    _workspace.reset(
      snapshots: saved.threads,
      activeThreadId: saved.activeThreadId,
      viewState: saved.viewState,
    );
    if (account != null && useAccountService) unawaited(_openSync(account));
  }

  void reset() {
    _saveHistory();
    final previous = _sync;
    _sync = null;
    _syncGeneration++;
    if (previous != null) {
      final snapshots = _workspace.savedThreads.toList();
      unawaited(
        previous.store
            .save(snapshots)
            .then((_) => previous.close())
            .catchError((Object _) {}),
      );
    }
    _syncStatus.value = 'local';
    _modelLoadRevision++;
    _modelLoading = null;
    _models.value = const AsyncSnapshot.nothing();
    _snapshot = null;
    _restoreHistory();
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await prepareAccountChange();
    await _sync?.close();
    _sync = null;
    _syncGeneration++;
    await _voice.close();
    _closed = true;
    _servicePreferences.dispose();
    _models.dispose();
    _customModels.dispose();
    _syncStatus.dispose();
    _saveHistory();
    _workspace.dispose();
    try {
      await _conversation.close();
      await _history.retry();
    } finally {
      _history.dispose();
      _http.close();
    }
  }

  AssistantPageOptions _options(
    AssistantLocalizations strings, {
    required AssistantTopic topic,
    required Map<String, Object?>? Function() readSnapshot,
    required ValueChanged<BuildContext>? onConfigureModels,
    bool live = false,
  }) {
    final text = strings.localized;
    final video = topic == AssistantTopic.video;
    final account = _currentAccount();
    final custom = _customService;
    final local =
        _active.provider == accountAiProvider &&
        custom == null &&
        _endpoint == null &&
        account == null;
    final models = _chatModels(strings);
    final canRefresh = account != null || custom != null;
    final catalog = _models.value.data;
    final legacyAccount =
        account != null &&
        catalog != null &&
        catalog.efforts.isEmpty &&
        catalog.tiers.isEmpty;
    return AssistantPageOptions(
      useHostTheme: true,
      title: text('XY-CAR 助手', 'XY-CAR Assistant'),
      heading: local
          ? text('本地诊断', 'Local diagnostics')
          : text('XY-CAR 助手', 'XY-CAR Assistant'),
      subtitle: account != null
          ? text(
              '发送问题时会附上诊断状态。',
              'Sending a question includes the diagnostic status.',
            )
          : live
          ? local
                ? text(
                    '根据当前车辆连接状态提供检查建议。',
                    'Get troubleshooting steps from the current vehicle link status.',
                  )
                : text(
                    '发送问题时会附上当前连接状态。',
                    'Sending a question includes the current link status.',
                  )
          : local
          ? text(
              '根据打开时的地面站状态提供检查建议。',
              'Get troubleshooting steps from the station status at opening.',
            )
          : text(
              '发送问题时会附上打开时的诊断状态。',
              'Sending a question includes the diagnostics captured at opening.',
            ),
      prompts: [
        if (video)
          AssistantPrompt(
            Icons.videocam_outlined,
            text('检查图传', 'Check video'),
            text('请检查当前图传状态。', 'Check the current video playback.'),
          )
        else
          AssistantPrompt(
            Icons.link,
            text('检查车辆连接', 'Check connection'),
            text('请检查当前车辆连接。', 'Check the current vehicle connection.'),
          ),
      ],
      models: models,
      preferredModel: _active.model.isNotEmpty
          ? _active.model
          : models.firstOrNull?.id,
      refreshModels: canRefresh ? () => _refreshChatModels(strings) : null,
      saveModel: canRefresh ? _saveChatModel : null,
      modelSettings: _chatSettings(strings),
      transcribe: _voice.canTranscribe
          ? (stop) => _voice.transcribe(
              stop,
              locale: strings.locale.languageCode == 'zh' ? 'zh_CN' : 'en_US',
            )
          : null,
      speak: _voice.canSpeak
          ? (text) => _voice.speak(
              text,
              locale: strings.locale.languageCode == 'zh' ? 'zh-CN' : 'en-US',
            )
          : null,
      stopSpeaking: _voice.stopSpeaking,
      speaking: _voice.speaking,
      modelSettingsHint: legacyAccount
          ? text(
              '当前 NAS 版本使用默认强度和速度。',
              'This NAS version uses its default effort and speed.',
            )
          : null,
      onConfigureModels: onConfigureModels,
      forwardedProps: (selection) => {
        '_serviceContext': _http.capture(
          _workspace.history
              .where((chat) => chat.state.isRunning)
              .map((chat) => chat.forwardedProps['_serviceContext'])
              .whereType<String>()
              .toSet(),
        ),
        if (account != null &&
            selection.model != null &&
            selection.model != 'default')
          'model': selection.model
        else if (account != null && _active.model.isNotEmpty)
          'model': _active.model,
        if (account != null) ..._accountGeneration(_active),
        'locale': strings.locale.languageCode,
        'topic': topic.name,
        'diagnostics': readSnapshot(),
      },
    );
  }

  List<AssistantOption> _chatModels(AssistantLocalizations strings) {
    if (_currentAccount() != null) {
      final catalog = _models.value.data;
      return [
        AssistantOption(
          'default',
          strings.localized('NAS 默认模型', 'NAS default model'),
          description: catalog?.defaultModel,
        ),
        for (final model in {
          if (_active.model.isNotEmpty) _active.model,
          if (catalog != null) ...catalog.models,
        })
          AssistantOption(model, model),
      ];
    }
    if (_customService == null) return const [];
    return [
      for (final model in {
        if (_active.model.isNotEmpty) _active.model,
        ..._customModels.value,
      })
        AssistantOption(model, model),
    ];
  }

  Future<List<AssistantOption>> _refreshChatModels(
    AssistantLocalizations strings,
  ) async {
    if (_currentAccount() != null) {
      await loadModels(refresh: true);
      if (_models.value.hasError) {
        throw StateError('Could not load NAS models.');
      }
    } else if (_customService case final service?) {
      final provider = _active.provider;
      final ids = await _http.custom.listModels(service);
      if (_closed || _active.provider != provider) return const [];
      _customModels.value = ids.where((id) => id.isNotEmpty).toSet().toList()
        ..sort();
    }
    return _closed ? const [] : _chatModels(strings);
  }

  Future<void> _saveChatModel(String id) {
    final model = id == 'default' ? '' : id;
    return _saveService(
      _chatSelection(
        model: model,
        effort:
            (_currentAccount() != null
                    ? _models.value.data?.efforts ?? const []
                    : _reasoningEfforts(model))
                .contains(_active.effort)
            ? _active.effort
            : null,
        tier: _active.tier,
      ),
      keepCatalog: true,
    );
  }

  AiServiceSettingsDraft _chatSelection({
    required String model,
    required String? effort,
    required String tier,
  }) => (
    provider: _active.provider,
    name: _active.name,
    baseUrl: _active.baseUrl,
    apiKey: _active.apiKey,
    model: model,
    effort: effort,
    tier: tier,
  );

  Map<String, String> _accountGeneration(AiServiceSettingsDraft draft) {
    final catalog = _models.value.data;
    if (catalog == null) return const {};
    final effort = draft.effort;
    return {
      'effort': ?(catalog.efforts.contains(effort) ? effort : null),
      if (catalog.tiers.contains(draft.tier)) 'tier': draft.tier,
    };
  }

  List<AssistantModelSetting> _chatSettings(AssistantLocalizations strings) {
    final text = strings.localized;
    final choices = {
      if (_readAccount() != null && useAccountService && _endpoint == null)
        accountAiProvider: defaultAiServicePresets.first,
      for (final preset in _servicePreferences.value.presets)
        if (CustomAiService.fromDraft(preset) != null) preset.provider: preset,
      _active.provider: _active,
    };
    final account = _currentAccount();
    final provider = _active.provider;
    final catalog = _models.value.data;
    final custom = _customService != null;
    final efforts = account != null
        ? catalog?.efforts ?? const <String>[]
        : _reasoningEfforts(_active.model);
    final tiers = account != null
        ? catalog?.tiers ?? const <String>[]
        : _tierOptions;
    return [
      AssistantModelSetting(
        label: text('供应商', 'Provider'),
        isProvider: true,
        selected: _active.provider,
        options: [
          for (final choice in choices.values)
            AssistantOption(choice.provider, choice.name),
        ],
        onSelected: (id) async {
          if (id == _active.provider) return null;
          await _saveService(choices[id]!);
          return _chatModels(strings);
        },
      ),
      if (account != null || (custom && efforts.isNotEmpty))
        AssistantModelSetting(
          label: text('推理强度', 'Reasoning effort'),
          selected: account == null
              ? _active.effort ?? 'automatic'
              : efforts.contains(_active.effort)
              ? _active.effort
              : _defaultEffort,
          options: [
            for (final effort
                in efforts.isEmpty
                    ? [_defaultEffort]
                    : {if (custom) 'automatic', ...efforts})
              AssistantOption(
                effort,
                text(switch (effort) {
                  'automatic' => '自动',
                  'low' => '低',
                  'medium' => '中',
                  'high' => '高',
                  'xhigh' => '极高',
                  'max' => '最高',
                  _ => effort,
                }, effort == 'automatic' ? 'Automatic' : effort),
              ),
          ],
          onSelected: efforts.isEmpty
              ? null
              : (value) async {
                  if (_currentAccount() != account ||
                      _active.provider != provider) {
                    throw StateError('Provider changed.');
                  }
                  await _saveService(
                    _chatSelection(
                      model: _active.model,
                      effort: custom && value == 'automatic' ? null : value,
                      tier: _active.tier,
                    ),
                    keepCatalog: true,
                  );
                  return null;
                },
        ),
      if (account != null || custom)
        AssistantModelSetting(
          label: text('响应速度', 'Response speed'),
          selected: tiers.contains(_active.tier) ? _active.tier : _defaultTier,
          options: [
            for (final tier in tiers.isEmpty ? [_defaultTier] : tiers)
              AssistantOption(
                tier,
                tier == 'fast' ? text('快速', 'Fast') : text('标准', 'Standard'),
              ),
          ],
          onSelected: tiers.isEmpty
              ? null
              : (value) async {
                  if (_currentAccount() != account ||
                      _active.provider != provider) {
                    throw StateError('Provider changed.');
                  }
                  await _saveService(
                    _chatSelection(
                      model: _active.model,
                      effort: _active.effort,
                      tier: value,
                    ),
                    keepCatalog: true,
                  );
                  return null;
                },
        ),
    ];
  }

  Widget buildSettingsCard(
    BuildContext context, {
    required VoidCallback onOpenAccount,
  }) {
    final text = AssistantLocalizations.of(context).localized;
    if (_currentAccount() != null &&
        _models.value.connectionState == ConnectionState.none) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) unawaited(loadModels());
      });
    }
    return ListenableBuilder(
      listenable: _serviceChanges,
      builder: (context, _) {
        final catalog = _models.value.data;
        final canSetGeneration =
            catalog?.efforts.isNotEmpty == true &&
            catalog?.tiers.isNotEmpty == true;
        final needsAccount =
            useAccountService && _endpoint == null && _readAccount() == null;
        return DefaultAiServiceSettings(
          embedded: true,
          initial: _active,
          presets: _servicePreferences.value.presets,
          accountModels: [
            if (catalog != null) ...{catalog.defaultModel, ...catalog.models},
          ],
          effortsFor: _reasoningEfforts,
          accountOptions: canSetGeneration,
          accountEfforts: catalog?.efforts,
          onSave: (draft, onProgress) => _saveAndCheck(draft, onProgress, text),
          text: text,
          accountAction: !useAccountService || _endpoint != null
              ? null
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: needsAccount
                      ? TextButton(
                          onPressed: onOpenAccount,
                          child: Text(text('打开账号设置', 'Open account settings')),
                        )
                      : canSetGeneration
                      ? null
                      : Text(
                          text(
                            '当前 NAS 版本使用默认强度和速度。',
                            'This NAS version uses its default effort and speed.',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                ),
          customFooter: kIsWeb
              ? Text(
                  text(
                    '接口需允许网页跨域访问。刷新后需重新填写 API Key。',
                    'Web needs CORS support. Re-enter your API key after reloading.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                )
              : null,
        );
      },
    );
  }

  static List<String> _reasoningEfforts(String model) =>
      const {
        'gpt-5.6',
        'gpt-5.6-sol',
        'gpt-5.6-terra',
        'gpt-5.6-luna',
        'gpt-6-astra',
        'gpt-6-sol',
        'gpt-6.1-sol',
        'gpt-6.1-terra',
        'gpt-6-luna',
      }.contains(model)
      ? const ['low', 'medium', 'high', 'xhigh', 'max']
      : const [];

  Future<AiServiceCheckResult> _saveAndCheck(
    AiServiceSettingsDraft draft,
    ValueChanged<AiServiceCheckStep> onProgress,
    String Function(String zh, String en) text,
  ) async {
    var selection = draft;
    var models = <String>[];
    final managed = draft.provider == accountAiProvider;
    AiServiceCheckResult result(
      AiServiceCheckState state,
      String zh,
      String en,
    ) =>
        (draft: selection, models: models, state: state, message: text(zh, en));

    if (managed) {
      final preset = defaultAiServicePresets.first;
      selection = (
        provider: preset.provider,
        name: preset.name,
        baseUrl: preset.baseUrl,
        apiKey: '',
        model: draft.model,
        effort: draft.effort ?? preset.effort,
        tier: draft.tier,
      );
      await _saveService(selection);
      if (_currentAccount() == null) {
        return useAccountService && _endpoint == null
            ? result(
                AiServiceCheckState.failed,
                '已恢复默认服务。登录后可检测 NAS 连接。',
                'Default service restored. Sign in to check the NAS connection.',
              )
            : result(
                AiServiceCheckState.ready,
                '已恢复默认服务。',
                'Default service restored.',
              );
      }
      onProgress(AiServiceCheckStep.loadingModels);
      await loadModels(refresh: true);
      final catalog = _models.value.data;
      if (catalog == null) {
        return result(
          AiServiceCheckState.failed,
          '已保存，无法获取 NAS 模型列表。',
          'Saved, but the NAS model list could not be loaded.',
        );
      }
      models = {catalog.defaultModel, ...catalog.models}.toList();
      final model = models.contains(selection.model)
          ? selection.model
          : catalog.defaultModel;
      selection = (
        provider: selection.provider,
        name: selection.name,
        baseUrl: selection.baseUrl,
        apiKey: '',
        model: model,
        effort: catalog.efforts.contains(selection.effort)
            ? selection.effort
            : _defaultEffort,
        tier: catalog.tiers.contains(selection.tier)
            ? selection.tier
            : _defaultTier,
      );
      await _saveService(selection, keepCatalog: true);
      onProgress(AiServiceCheckStep.probingChat);
      final connected = await _probeAccount(selection);
      return connected
          ? result(
              AiServiceCheckState.ready,
              '已保存，NAS 聊天探测通过。',
              'Saved. NAS chat probe passed.',
            )
          : result(
              AiServiceCheckState.failed,
              '已保存，NAS 聊天探测失败。',
              'Saved, but the NAS chat probe failed.',
            );
    }

    if (draft.name.isEmpty) {
      return result(
        AiServiceCheckState.failed,
        '请输入供应商名称。',
        'Enter a provider name.',
      );
    }
    final address = CustomAiService.parseBaseUrl(draft.baseUrl);
    if (address == null) {
      return result(
        AiServiceCheckState.failed,
        '请输入有效的 HTTPS 接口地址。',
        'Enter a valid HTTPS base URL.',
      );
    }
    final service = CustomAiService.fromDraft(draft);
    if (service == null) {
      return result(
        AiServiceCheckState.failed,
        '请输入有效的 API Key。',
        'Enter a valid API key.',
      );
    }
    selection = (
      provider: draft.provider == newAiProvider
          ? 'custom:saved:${draft.name.toLowerCase()}'
          : draft.provider,
      name: draft.name,
      baseUrl: address.toString(),
      apiKey: draft.apiKey,
      model: draft.model,
      effort: draft.effort,
      tier: draft.tier,
    );
    await _saveService(selection);
    onProgress(AiServiceCheckStep.loadingModels);
    try {
      models = (await _http.custom.listModels(
        service,
      )).where((id) => id.isNotEmpty).toSet().toList()..sort();
    } on AiClientException {
      return result(
        AiServiceCheckState.failed,
        '已保存，无法获取模型列表。',
        'Saved, but the model list could not be loaded.',
      );
    }
    if (!models.contains(selection.model)) {
      if (selection.model.isNotEmpty) {
        selection = (
          provider: selection.provider,
          name: selection.name,
          baseUrl: selection.baseUrl,
          apiKey: selection.apiKey,
          model: '',
          effort: null,
          tier: selection.tier,
        );
        await _saveService(selection);
      }
      return models.isEmpty
          ? result(
              AiServiceCheckState.failed,
              '已保存，服务未返回可用模型。',
              'Saved, but the service returned no models.',
            )
          : result(
              AiServiceCheckState.selectModel,
              '已保存，获取 ${models.length} 个模型。',
              'Saved. ${models.length} models loaded.',
            );
    }
    onProgress(AiServiceCheckStep.probingChat);
    final connected = await _http.custom.check(service);
    return connected
        ? result(
            AiServiceCheckState.ready,
            '已保存，Chat Completions 探测通过。推理强度与 Fast 尚未验证。',
            'Saved. Chat Completions probe passed. Effort and Fast are unverified.',
          )
        : result(
            AiServiceCheckState.failed,
            '已保存，Chat Completions 探测失败。',
            'Saved, but the Chat Completions probe failed.',
          );
  }

  Future<void> _saveService(
    AiServiceSettingsDraft draft, {
    bool keepCatalog = false,
  }) async {
    final previous = _servicePreferences.value;
    if (previous.active == draft &&
        (keepCatalog || draft.provider != accountAiProvider)) {
      return;
    }
    final next = AiServicePreferences(
      active: draft,
      presets: [
        for (final preset in previous.presets)
          if (preset.provider != draft.provider) preset,
        if (draft.provider != accountAiProvider) draft,
      ],
    );
    await next.save(webStorage: _webPreferences);
    if (_closed) return;
    if (!keepCatalog) {
      _modelLoadRevision++;
      _modelLoading = null;
      _models.value = const AsyncSnapshot.nothing();
      _customModels.value = const [];
    }
    _servicePreferences.value = next;
  }

  Future<bool> _probeAccount(AiServiceSettingsDraft draft) async {
    final cancel = Completer<void>();
    final id = 'model-check-${DateTime.now().microsecondsSinceEpoch}';
    try {
      return await _client
          .run(
            AgUiRunInput(
              threadId: id,
              runId: id,
              messages: const [
                AssistantMessage(
                  id: 'probe',
                  role: AssistantRole.user,
                  text: 'Reply with OK.',
                ),
              ],
              forwardedProps: {
                'model': draft.model,
                ..._accountGeneration(draft),
              },
            ),
            cancelled: cancel.future,
          )
          .any((event) => event['type'] == 'RUN_FINISHED')
          .timeout(const Duration(seconds: 20));
    } on Exception {
      return false;
    } finally {
      cancel.complete();
    }
  }

  Map<String, Object?> _capture(
    StationVehicles vehicles,
    Map<String, Object?>? video,
  ) {
    final now = DateTime.now();
    final link = vehicles.link;
    final checked = vehicles.discoveryCheckedAt;
    final listing = vehicles.discovered;
    final current = listing
        ?.where((vehicle) => vehicle.id == link.connectedVehicleId)
        .firstOrNull;
    final discovery = vehicles.failed
        ? 'unavailable'
        : checked == null || listing == null
        ? 'unknown'
        : now.difference(checked) > StationVehicles.refreshInterval * 2
        ? 'stale'
        : 'ready';
    return {
      'capturedAt': now.toUtc().toIso8601String(),
      'discovery': discovery,
      if (discovery == 'ready') ...{
        'onlineCount': listing!.where((vehicle) => vehicle.online).length,
        'vehicleOnline': current?.online,
        'vehicleLastSeen': current?.lastSeen.toUtc().toIso8601String(),
        'networkMode': current?.networkMode,
      },
      'control': link.link.name,
      if (link.link == Link.connected) ...{
        'route': link.activeRoute?.name,
        'rttMs': link.rttMs,
      },
      if (video != null)
        'video': {'capture': link.captureMode?.label, ...video},
    };
  }
}

final class _AssistantTransport extends http.BaseClient {
  _AssistantTransport({
    required this.readAccount,
    required this.readCustomService,
    required this.requiresCustomService,
    required this.customEndpoint,
    required http.Client network,
  }) : _network = network,
       custom = CustomAiTransport(network);

  final AssistantAccount? Function() readAccount;
  final CustomAiService? Function() readCustomService;
  final bool Function() requiresCustomService;
  final bool customEndpoint;
  final http.Client _network;
  final CustomAiTransport custom;
  final _local = _LocalDiagnosticsClient();
  final _contexts =
      <
        String,
        ({
          AssistantAccount? account,
          CustomAiService? service,
          bool serviceRequired,
        })
      >{};

  String capture(Set<String> active) {
    _contexts.removeWhere((key, _) => !active.contains(key));
    final account = readAccount();
    final service = readCustomService();
    final serviceRequired = requiresCustomService();
    final key = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              account?.userId,
              account?.session.origin.toString(),
              identityHashCode(account?.session),
              service?.baseUrl.toString(),
              service?.apiKey,
              service?.model,
              service?.effort,
              service?.tier,
              serviceRequired,
            ]),
          ),
        )
        .toString();
    _contexts[key] = (
      account: account,
      service: service,
      serviceRequired: serviceRequired,
    );
    return key;
  }

  AgUiRunControl? remoteRuns(AgUiRunInput input) {
    if (customEndpoint) return null;
    final captured = _contexts[input.forwardedProps['_serviceContext']];
    if ((captured?.serviceRequired ?? requiresCustomService()) ||
        (captured == null ? readCustomService() : captured.service) != null) {
      return null;
    }
    final account = captured == null ? readAccount() : captured.account;
    return account?.session.assistantRuns(
      expectedUser: account.userId,
      transport: _network,
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    ({
      AssistantAccount? account,
      CustomAiService? service,
      bool serviceRequired,
    })?
    captured;
    if (request is http.Request) {
      final input = jsonDecode(request.body) as Map<String, dynamic>;
      final props = input['forwardedProps'] as Map?;
      final key = props?.remove('_serviceContext');
      if (key is String) captured = _contexts[key];
      request.body = jsonEncode(input);
    }
    final service = captured == null ? readCustomService() : captured.service;
    if (service != null) {
      return custom.send(request, service);
    }
    if (captured?.serviceRequired ?? requiresCustomService()) {
      return http.StreamedResponse(const Stream.empty(), 503);
    }
    if (customEndpoint) return _network.send(request);
    final account = captured == null ? readAccount() : captured.account;
    if (account == null) return _local.send(request);
    try {
      return await account.session.runAssistant(
        request as http.Request,
        expectedUser: account.userId,
        transport: _network,
      );
    } on AppClientFailure catch (error) {
      return http.StreamedResponse(const Stream.empty(), error.status ?? 503);
    }
  }

  @override
  void close() {
    _contexts.clear();
    custom.close();
    _network.close();
    _local.close();
  }
}

/// The local mode uses the same AG-UI events as a configured model service.
final class _LocalDiagnosticsClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    final input = jsonDecode(body) as Map<String, dynamic>;
    final props = input['forwardedProps'] as Map<String, dynamic>;
    final run = {'threadId': input['threadId'], 'runId': input['runId']};
    final messageId = "${input['runId']}-diagnostic";
    final reply = _diagnose(props);
    final events = [
      {'type': 'RUN_STARTED', ...run},
      {
        'type': 'TEXT_MESSAGE_START',
        'messageId': messageId,
        'role': 'assistant',
      },
      {'type': 'TEXT_MESSAGE_CONTENT', 'messageId': messageId, 'delta': reply},
      {'type': 'TEXT_MESSAGE_END', 'messageId': messageId},
      {'type': 'RUN_FINISHED', ...run},
    ];
    return http.StreamedResponse(
      Stream.fromIterable(
        events.map((event) => utf8.encode('data: ${jsonEncode(event)}\n\n')),
      ),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  }
}

String _diagnose(Map<String, dynamic> props) {
  String text(String zh, String en) => props['locale'] == 'zh' ? zh : en;
  final snapshot = props['diagnostics'] as Map<String, dynamic>?;
  if (snapshot == null) {
    return text(
      '当前没有诊断快照。请返回地面站，重新打开诊断。',
      'No diagnostic snapshot is available. Return to the station and reopen diagnostics.',
    );
  }
  final discovery = switch (snapshot['discovery']) {
    'ready' => text(
      '云端报告 ${snapshot['onlineCount']} 台车辆在线。',
      'Cloud discovery reports ${snapshot['onlineCount']} online vehicle(s).',
    ),
    'unavailable' => text('无法读取云端发现列表。', 'Cloud discovery is unavailable.'),
    'stale' => text('云端发现记录已过期。', 'Cloud discovery results are stale.'),
    _ => text('暂无云端发现结果。', 'No cloud discovery result is available.'),
  };
  final route = switch (snapshot['route']) {
    'lan' => text('局域网', 'LAN'),
    'remote' => text('云端', 'cloud'),
    'hotspot' => text('车端热点', 'vehicle hotspot'),
    _ => text('未知路径', 'unknown route'),
  };
  final control = switch (snapshot['control']) {
    'connected' => text('已通过$route连接。', 'Connected via $route.'),
    'connecting' => text('正在建立连接。', 'Connection is in progress.'),
    _ => text('当前未连接。', 'Disconnected.'),
  };
  final rtt = snapshot['rttMs'];
  final reply = [
    '**${text('车辆发现', 'Vehicle discovery')}** · $discovery',
    '**${text('控制链路', 'Control link')}** · $control${rtt == null ? '' : ' RTT $rtt ms.'}',
  ];
  final video = snapshot['video'] as Map<String, dynamic>?;
  if (props['topic'] == 'video') {
    final playback = switch (video?['playback']) {
      'playing' => text('已接收画面。', 'Video frames are arriving.'),
      'failed' => text('视频连接失败。', 'Video connection failed.'),
      'reconnecting' => text('正在重连。', 'Video is reconnecting.'),
      'waitingForFrame' => text('正在等待视频帧。', 'Waiting for video frames.'),
      'noSignal' => text('无信号输入。', 'No video signal.'),
      _ => text('暂无播放状态。', 'No playback status is available.'),
    };
    final latency = video?['latencyMs'];
    final uncertainty = video?['clockUncertaintyMs'];
    reply.add('**${text('图传', 'Video')}** · $playback');
    if (video?['resolution'] case final String resolution) {
      final profile = "$resolution / ${video?['frameRate']} fps";
      reply.add(text('观看画质 $profile。', 'Viewing profile $profile.'));
    }
    if (latency != null) {
      reply.add(
        text(
          '画面延迟约 $latency ms${uncertainty == null ? '' : '（校时误差 ±$uncertainty ms）'}。',
          'Video latency is about $latency ms${uncertainty == null ? '' : ' (clock uncertainty ±$uncertainty ms)'}.',
        ),
      );
    }
  }
  final next = switch ((
    snapshot['control'],
    video?['playback'],
    video?['error'],
  )) {
    ('connecting', _, _) => text(
      '等车辆连接完成，再重新打开诊断查看 RTT。',
      'Wait for the vehicle connection, then reopen diagnostics to check RTT.',
    ),
    ('connected', 'playing', _) => text(
      '若画面卡顿，先在视频设置里降低观看分辨率，再对比画面。',
      'If playback stutters, lower the viewing resolution in Video settings and compare.',
    ),
    ('connected', _, 'video_profile_busy') => text(
      '核对其他观看端正在使用的画质，再以相同画质重试。',
      'Check the profile used by other viewers and retry with that profile.',
    ),
    ('connected', _, 'video_relay_unconfigured' || 'video_route_mismatch') =>
      text(
        '核对该车的公网图传配置，或在同一局域网连接后重试。',
        'Check the vehicle relay configuration, or reconnect over the LAN and retry.',
      ),
    ('connected', 'failed', _) => text(
      '先在摄像头面板点「重试」，再核对车辆当前连接方式对应的图传路径。',
      'Retry from the camera panel, then check the video path for the active vehicle route.',
    ),
    ('connected', 'waitingForFrame' || 'reconnecting', _) => text(
      '回到摄像头面板等待首帧。若仍无画面，核对车端相机和当前连接方式。',
      'Return to the camera panel and wait for a frame. If none arrives, check the camera and vehicle route.',
    ),
    ('connected', _, _) => text(
      '若需要检查图传，请打开摄像头面板的「诊断画面」。',
      'Open Diagnose video in the camera panel for a playback check.',
    ),
    _ => text(
      '在「车辆连接」里先选车并确认收到 RTT 回包。直连热点时，先确认设备已加入车端 Wi-Fi。',
      'Select a vehicle in Vehicle link and check for an RTT response. For hotspot access, join the vehicle Wi-Fi first.',
    ),
  };
  return [...reply, '**${text('下一步', 'Next step')}** · $next'].join('\n\n');
}
