import 'dart:async';
import 'dart:convert';

import 'package:app_ai_assistant/ai_service.dart';
import 'package:app_ai_assistant/app_ai_assistant.dart'
    show
        AgUiClient,
        AgUiRunInput,
        AgUiRunControl,
        AiServiceCheckResult,
        AiServiceCheckState,
        AiServiceCheckStep,
        AiAccountPresentation,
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
        AssistantThreadSnapshot,
        AssistantWorkspace,
        DefaultAiServiceSettings;
import 'package:app_ai_assistant/model_access.dart' show AiClientException;
import 'package:app_ai_assistant_services/app_ai_assistant_services.dart';
import 'package:app_client/app_client.dart'
    show AppClientFailure, SyncCredentialScope;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';

import '../account/account_session.dart';
import '../network/service_http_client.dart';
import 'assistant_history_store.dart';
import 'custom_ai_service.dart';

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
    AssistantAccount? Function()? readHistoryAccount,
    required SharedPreferences historyPreferences,
    http.Client? transport,
    AiServicePreferences? servicePreferences,
  }) : _readAccount = readAccount,
       _readHistoryAccount = readHistoryAccount ?? readAccount,
       _accountPreferences = AccountAiPreferenceController(
         StationAiPreferenceStore(historyPreferences),
       ),
       _history = AssistantHistoryStore(historyPreferences),
       _webPreferences = kIsWeb ? historyPreferences : null,
       _servicePreferences = ValueNotifier(
         servicePreferences ?? AiServicePreferences(),
       ) {
    _endpoint = _configuredEndpoint();
    _activatePreferences();
    _http = _AssistantTransport(
      readAccount: _currentAccount,
      readCustomService: () => _customService,
      requiresCustomService: () => _active.provider != accountAiProvider,
      customEndpoint: _endpoint != null,
      network: transport ?? createServiceHttpClient(),
    );
    _client = AgUiClient(
      client: _http,
      endpoint: _endpoint ?? Uri.https('assistant.invalid', '/agent'),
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
  final AssistantAccount? Function() _readHistoryAccount;
  AssistantAccount? _historyAccount;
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
    _accountPreferences,
    _syncStatus,
    _voice,
  ]);
  final _modelLoader = AssistantModelLoader<AssistantAccount, void>();
  bool _closed = false;
  Future<void>? _closing;
  bool _open = false;

  final AccountAiPreferenceController<StationAiScope> _accountPreferences;
  int _accountEpoch = 0;
  Future<void>? _writes;
  StationAiScope? get _scope {
    final account = useAccountService && _endpoint == null
        ? _readAccount()
        : null;
    return account == null
        ? null
        : (origin: account.session.origin.origin, userId: account.userId);
  }

  void _activatePreferences() {
    _accountEpoch++;
    _resolved = null;
    unawaited(_accountPreferences.activate(_scope));
  }

  ({
    _ModelCatalog? catalog,
    AccountAiPreferences prefs,
    AiServiceSettingsDraft draft,
  })?
  _resolved;
  AiServiceSettingsDraft get _accountDraft {
    if (_accountPreferences.scope != _scope || _scope == null) {
      return defaultAccountAiService;
    }
    final catalog = _models.value.data;
    final prefs = _accountPreferences.value;
    final cached = _resolved;
    if (cached != null && cached.catalog == catalog && cached.prefs == prefs) {
      return cached.draft;
    }
    final draft = AiModelPolicy.resolve(
      prefs,
      models: catalog == null
          ? null
          : [catalog.defaultModel, ...catalog.models],
      defaultModel: catalog?.defaultModel,
      efforts: catalog?.efforts,
      tiers: catalog?.tiers,
    ).toAccountDraft();
    _resolved = (catalog: catalog, prefs: prefs, draft: draft);
    return draft;
  }

  AiServiceSettingsDraft get _active {
    final stored = _servicePreferences.value.active;
    return stored.provider == accountAiProvider ? _accountDraft : stored;
  }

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
    if (_closed || account == null) return Future.value();
    if (_modelLoader.pending(account) case final loading?) return loading;
    if (!refresh && state.hasData) return Future.value();
    return _modelLoader.load(
      account,
      (current) => _loadAccountModels(account, current),
    );
  }

  Future<void> _loadAccountModels(
    AssistantAccount account,
    bool Function() current,
  ) async {
    final state = _models.value;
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

      if (defaultModel is! String ||
          !AiModelPolicy.allowsModel(defaultModel) ||
          data is! List) {
        throw const FormatException('Invalid model catalog');
      }
      final models = <String>{};
      for (final entry in data) {
        if (entry is! Map || entry['id'] is! String) {
          continue;
        }
        final id = entry['id'] as String;
        if (AiModelPolicy.allowsModel(id)) models.add(id.trim());
      }
      if (!_closed && current() && _currentAccount() == account) {
        _models.value = AsyncSnapshot.withData(ConnectionState.done, (
          defaultModel: defaultModel.trim(),
          models: models.toList()..sort(),
          efforts: advertised('efforts', _effortOptions, _defaultEffort),
          tiers: advertised('tiers', _tierOptions, _defaultTier),
        ));
      }
    } on AppClientFailure catch (error) {
      _modelLoadFailed(current, account, error);
    } on FormatException catch (error) {
      _modelLoadFailed(current, account, error);
    }
  }

  void _modelLoadFailed(
    bool Function() current,
    AssistantAccount account,
    Object error,
  ) {
    if (!_closed && current() && _currentAccount() == account) {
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
    ValueChanged<BuildContext>? onConfigureModels,
  }) async {
    if (_open) return;
    _open = true;
    unawaited(loadModels());
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) {
            final page = _buildPage(
              (strings) =>
                  _options(strings, onConfigureModels: onConfigureModels),
            );
            return page;
          },
        ),
      );
    } finally {
      _open = false;
    }
  }

  Widget buildTab({
    ValueChanged<BuildContext>? onConfigureModels,
    bool historyLoading = false,
  }) => _buildPage(
    (strings) => _options(strings, onConfigureModels: onConfigureModels),
    historyLoading: historyLoading,
  );

  Widget _buildPage(
    AssistantPageOptionsBuilder options, {
    bool historyLoading = false,
  }) => ListenableBuilder(
    listenable: _serviceChanges,
    builder: (context, _) => Column(
      children: [
        ValueListenableBuilder(
          valueListenable: _history,
          builder: (context, failed, _) {
            if (!failed || historyLoading) return const SizedBox.shrink();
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
            historyLoading: historyLoading,
          ),
        ),
      ],
    ),
  );

  Widget buildAccountSyncStatus() => ValueListenableBuilder(
    valueListenable: _syncStatus,
    builder: (context, status, _) {
      if (!const {'offline', 'updateRequired'}.contains(status)) {
        return const SizedBox.shrink();
      }
      final text = AssistantLocalizations.of(context).localized;
      return Column(
        key: const ValueKey('assistant-account-sync-status'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            status == 'updateRequired'
                ? text(
                    'NAS 尚未启用会话同步，历史保存在本机。',
                    'NAS chat sync is not enabled. History is saved on this device.',
                  )
                : text(
                    '个人数据已保存在本机，同步未完成',
                    'Personal data is saved on this device. Sync is incomplete.',
                  ),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
          TextButton(
            onPressed: () {
              final account = _readAccount();
              if (account != null) unawaited(_openSync(account));
            },
            child: Text(text('重试同步', 'Retry sync')),
          ),
        ],
      );
    },
  );

  void _cacheLocalHistory({bool fromSync = false}) => _history.save(
    _workspace.savedThreads,
    activeThreadId: _workspace.current.state.threadId,
    viewState: _workspace.viewState,
    fromSync: fromSync,
  );

  void _saveHistory() {
    _cacheLocalHistory();
    _sync?.changed();
  }

  Future<void> flush() async {
    _cacheLocalHistory();
    await _history.retry();
    if (_history.value) throw StateError('Could not save assistant history.');
    final binding = _sync;
    if (binding == null) return;
    try {
      await binding.flush();
    } catch (error) {
      // The conversation and its pending change already committed locally.
      if (identical(_sync, binding)) {
        binding.store.syncError = error;
        _syncStatus.value = 'offline';
      }
    }
  }

  Future<void> _commitSyncChanges(
    AssistantHistoryStorage<AssistantThreadSnapshot, AssistantSyncProjection>
    store,
    bool Function() active,
  ) async {
    final changes = _history.syncChanges;
    if (changes.isEmpty) return;
    await _history.retry();
    if (!active()) return;
    try {
      if (_history.value) throw StateError('Could not save assistant history.');
      await store.saveChanges(changes);
      if (active()) _history.confirmSync(changes);
    } catch (_) {
      if (active()) _syncStatus.value = 'offline';
      rethrow;
    }
  }

  Future<void> prepareAccountChange() async {
    for (final chat in _workspace.history) {
      chat.stop();
    }
    await _voice.stop();
    if (_writes case final pending?) await pending;
    await flush();
  }

  Future<void> _openSync(AssistantAccount account) async {
    final generation = ++_syncGeneration;
    bool active() =>
        !_closed && generation == _syncGeneration && _readAccount() == account;
    final previous = _sync;
    _sync = null;
    _syncStatus.value = 'connecting';
    AssistantSyncStore? store;
    try {
      await previous?.close(flushPending: false);
      if (!active()) return;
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
      await store.importLegacy(_history.legacyThreads);
      final projection = await store.readProjection();
      if (!active()) {
        await store.close();
        return;
      }
      store.adopt(projection);
      final owned = store;
      final binding = AssistantSyncBinding(
        store: owned,
        workspace: _workspace,
        active: active,
        onProjected: () => _cacheLocalHistory(fromSync: true),
        commitLocalChanges: () => _commitSyncChanges(owned, active),
        pendingLocalThreadIds: () => _history.pendingThreadIds,
      );
      _sync = binding;
      await binding.refresh();
      if (!active()) return;
      owned.addListener(() {
        if (active()) {
          _syncStatus.value = owned.syncError != null
              ? 'offline'
              : owned.connected
              ? 'synced'
              : 'connecting';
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
        _syncStatus.value = owned.syncError != null
            ? 'offline'
            : owned.connected
            ? 'synced'
            : 'connecting';
      }
    } catch (_) {
      if (active()) _syncStatus.value = 'offline';
      if (store != null && !identical(_sync?.store, store)) await store.close();
    }
  }

  void _restoreHistory({bool keepCurrentScope = false}) {
    final historyAccount = _readHistoryAccount();
    if (!keepCurrentScope || historyAccount != _historyAccount) {
      _historyAccount = historyAccount;
      final saved = _history.load(
        origin: historyAccount?.session.origin,
        userId: historyAccount?.userId,
        syncHistory: historyAccount != null && useAccountService,
      );
      _workspace.reset(
        snapshots: saved.threads,
        activeThreadId: saved.activeThreadId,
        viewState: saved.viewState,
      );
    }
    final account = _readAccount();
    if (account != null && useAccountService) unawaited(_openSync(account));
  }

  void reset() {
    _cacheLocalHistory();
    final previous = _sync;
    _sync = null;
    _syncGeneration++;
    if (previous != null) {
      unawaited(previous.close(flushPending: false).catchError((Object _) {}));
    }
    _syncStatus.value = 'local';
    _modelLoader.invalidate();
    _models.value = const AsyncSnapshot.nothing();
    _activatePreferences();
    _restoreHistory(keepCurrentScope: true);
    unawaited(loadModels());
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await prepareAccountChange();
    await _sync?.close();
    _sync = null;
    _syncGeneration++;
    await _voice.close();
    _closed = true;
    _modelLoader.invalidate();
    _accountPreferences.dispose();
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
    required ValueChanged<BuildContext>? onConfigureModels,
  }) {
    final text = strings.localized;
    final account = _currentAccount();
    final custom = _customService;
    final models = _chatModels(strings);
    final canRefresh = account != null || custom != null;
    final epoch = _accountEpoch;
    final provider = _active.provider;
    final catalog = _models.value.data;
    final legacyAccount =
        account != null &&
        catalog != null &&
        catalog.efforts.isEmpty &&
        catalog.tiers.isEmpty;
    return AssistantPageOptions(
      title: text('XY-CAR 助手', 'XY-CAR Assistant'),
      heading: text('有什么想问的？', 'What would you like to ask?'),
      subtitle: text(
        '可以从车辆连接、状态日志或使用步骤开始。',
        'Start with vehicle connectivity, logs, or operating steps.',
      ),
      prompts: [
        AssistantPrompt(
          Icons.format_list_numbered_rounded,
          text('排查连接', 'Check the connection'),
          text(
            '如果小车连不上，我应该按什么顺序检查热点、局域网和设备地址？',
            'What should I check first if I cannot connect to the vehicle?',
          ),
        ),
        AssistantPrompt(
          Icons.menu_book_outlined,
          text('理解日志', 'Read the logs'),
          text(
            '如何通过应用里的状态和日志判断是网络问题还是设备没有响应？',
            'How do status and logs distinguish network issues from an unresponsive vehicle?',
          ),
        ),
        AssistantPrompt(
          Icons.forum_outlined,
          text('使用步骤', 'Get started'),
          text(
            '帮我梳理一下首次连接和使用小车的步骤。',
            'Walk me through connecting to the vehicle for the first time.',
          ),
        ),
      ],
      models: models,
      preferredModel: _active.model.isNotEmpty
          ? _active.model
          : _currentAccount() != null
          ? _models.value.data?.defaultModel ?? models.firstOrNull?.id
          : models.firstOrNull?.id,
      modelsLoading: _models.value.connectionState == ConnectionState.waiting,
      modelsError: _models.value.hasError
          ? text('获取模型失败，请重试。', 'Could not load models. Try again.')
          : null,
      refreshModels: canRefresh ? () => _refreshChatModels(strings) : null,
      saveModel: !canRefresh
          ? null
          : (id) {
              if (epoch != _accountEpoch || provider != _active.provider) {
                throw AiServiceError.sessionExpired;
              }
              return _saveChatModel(id);
            },
      modelSettings: _chatSettings(strings),
      transcribeLive: _voice.canTranscribe
          ? (stop, onPartial) => _voice.transcribe(
              stop,
              locale: strings.locale.languageCode == 'zh' ? 'zh_CN' : 'en_US',
              onPartial: onPartial,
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
          : _active.tier == 'fast'
          ? text('快速服务可能额外计费', 'Fast may cost more')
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
            _active.model.isNotEmpty &&
            _active.model != 'default')
          'model': _active.model,
        if (account != null) ..._accountGeneration(_active),
        'locale': strings.locale.languageCode,
      },
    );
  }

  List<AssistantOption> _chatModels(AssistantLocalizations strings) {
    if (_currentAccount() != null) {
      final catalog = _models.value.data;
      return [
        for (final model in {
          if (_active.model.isNotEmpty) _active.model,
          if (catalog != null) catalog.defaultModel,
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
                    : AiModelPolicy.selectableEfforts(model))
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
    final epoch = _accountEpoch;
    final choices = {
      if (_readAccount() != null && useAccountService && _endpoint == null)
        accountAiProvider: _accountDraft,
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
        : AiModelPolicy.selectableEfforts(_active.model);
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
            AssistantOption(
              choice.provider,
              choice.provider == accountAiProvider
                  ? text('默认AI服务', 'Default AI Service')
                  : choice.name,
              description: choice.model.isNotEmpty
                  ? choice.model
                  : choice.provider == accountAiProvider
                  ? catalog?.defaultModel
                  : null,
            ),
        ],
        onSelected: (id) async {
          if (epoch != _accountEpoch || provider != _active.provider) {
            throw AiServiceError.sessionExpired;
          }
          if (id == _active.provider) return null;
          await _saveService(choices[id]!);
          return _refreshChatModels(strings);
        },
      ),
      if (account != null || (custom && efforts.isNotEmpty))
        AssistantModelSetting(
          label: text('推理强度', 'Reasoning effort'),
          useOutlinedButtons: true,
          selected: account == null
              ? _active.effort ?? 'automatic'
              : efforts.contains(_active.effort)
              ? _active.effort
              : _defaultEffort,
          options: [
            for (final effort
                in (efforts.isEmpty ? [_defaultEffort] : efforts).where(
                  (effort) => effort != 'automatic' && effort != 'none',
                ))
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
                description: text(
                  '请求推理强度：$effort',
                  'Requested reasoning effort: $effort',
                ),
              ),
          ],
          onSelected: efforts.isEmpty
              ? null
              : (value) async {
                  if (epoch != _accountEpoch ||
                      _currentAccount() != account ||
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
          label: text('服务等级', 'Service tier'),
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
                  if (epoch != _accountEpoch ||
                      _currentAccount() != account ||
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

  String settingsSummary(BuildContext context) => [
    _active.provider == accountAiProvider
        ? AssistantLocalizations.of(
            context,
          ).localized('默认AI服务', 'Default AI Service')
        : _active.name,
    _active.model,
  ].where((value) => value.isNotEmpty).join(' · ');

  Widget buildServiceSettings(
    BuildContext context, {
    required VoidCallback onOpenAccount,
    required bool fullPage,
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
          fullPage: fullPage,
          initial: _active,
          accountPresentation: AiAccountPresentation.defaultService,
          accountScope: _accountEpoch,
          accountTiers: canSetGeneration
              ? catalog?.tiers
              : const [_defaultTier],
          presets: [..._servicePreferences.value.presets, _accountDraft],
          accountModels: [
            if (catalog != null) ...{catalog.defaultModel, ...catalog.models},
          ],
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

  Future<AiServiceCheckResult> _saveAndCheck(
    AiServiceSettingsDraft draft,
    ValueChanged<AiServiceCheckStep> onProgress,
    String Function(String zh, String en) text,
  ) async {
    final epoch = _accountEpoch;
    void guard() {
      if (_closed ||
          epoch != _accountEpoch ||
          _scope != _accountPreferences.scope) {
        throw AiServiceError.sessionExpired;
      }
    }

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
      selection = accountPreferencesFromDraft(draft).toAccountDraft();
      await _saveService(selection);
      guard();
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
      guard();
      if (_active.provider != accountAiProvider) {
        throw AiServiceError.checkFailed;
      }
      final catalog = _models.value.data;
      if (catalog == null) {
        final error = _models.value.error;
        throw AiServiceError.classify(
          error ?? AiServiceError.catalogUnavailable,
          managed: true,
          saved: true,
          loadingModels: true,
          statusCode: error is AppClientFailure ? error.status : null,
        );
      }
      models = {catalog.defaultModel, ...catalog.models}.toList();
      // A retired model falls back in memory only.
      selection = _accountDraft;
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
      throw AiServiceError.catalogUnavailable;
    }
    guard();
    if (_active != selection) throw AiServiceError.checkFailed;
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
    final epoch = _accountEpoch;
    final write = (_writes ?? Future<void>.value()).then((_) async {
      if (_closed ||
          epoch != _accountEpoch ||
          _scope != _accountPreferences.scope) {
        throw AiServiceError.sessionExpired;
      }
      await _persistService(draft, keepCatalog: keepCatalog, epoch: epoch);
    });
    final tail = _writes = write.catchError((Object _) {});
    try {
      await write;
    } finally {
      if (identical(_writes, tail)) _writes = null;
    }
  }

  Future<void> _persistService(
    AiServiceSettingsDraft draft, {
    required bool keepCatalog,
    required int epoch,
  }) async {
    final previous = _servicePreferences.value;
    if (draft.provider == accountAiProvider) {
      if (_accountPreferences.scope != null && draft != _accountDraft) {
        await _accountPreferences.save(accountPreferencesFromDraft(draft));
        if (_closed || epoch != _accountEpoch) {
          throw AiServiceError.sessionExpired;
        }
      }
      if (previous.active.provider == accountAiProvider) return;
      draft = defaultAccountAiService;
    }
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
    if (_closed || epoch != _accountEpoch) throw AiServiceError.sessionExpired;
    if (!keepCatalog) {
      _modelLoader.invalidate();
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
    if (account == null) {
      return http.StreamedResponse(const Stream.empty(), 503);
    }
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
  }
}
