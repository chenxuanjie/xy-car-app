part of '../../main.dart';

String _stationDataError(Object error, _Translate tr) {
  if (error is AppClientFailure) {
    if (error.status == 401) {
      return tr('请先在设置中登录账号', 'Sign in from Settings to use account storage.');
    }
    if (error.status == 422) {
      return tr('请检查任务名称和航点', 'Check the mission name and waypoints.');
    }
    if (error.code == 'invalid_mission_name') {
      return tr(
        '请输入任务名称，最多 80 个字符',
        'Enter a mission name of up to 80 characters.',
      );
    }
    if (error.code == 'too_many_waypoints') {
      return tr(
        '每个存档最多保存 256 个航点',
        'A saved mission can contain up to 256 waypoints.',
      );
    }
    if (error.code == 'mission_not_found') {
      return tr('未找到任务存档', 'Saved mission not found.');
    }
  }
  return tr('账号存档暂不可用，请重试', 'Account storage is unavailable. Try again.');
}

class _MissionArchive extends ConsumerStatefulWidget {
  const _MissionArchive({
    required this.tr,
    required this.current,
    required this.generation,
  });

  final int generation;

  final _Translate tr;
  final StationMission current;

  @override
  ConsumerState<_MissionArchive> createState() => _MissionArchiveState();
}

class _MissionArchiveState extends ConsumerState<_MissionArchive> {
  late final _name = TextEditingController(text: widget.current.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  AsyncNotifierProvider<MissionArchiveNotifier, MissionArchiveState>
  get _archive => missionArchiveProvider(widget.generation);

  Future<void> _load(String name) async {
    final mission = await ref.read(_archive.notifier).readMission(name);
    if (mounted && mission != null) {
      Navigator.pop(context, mission);
    }
  }

  Future<void> _save() async {
    final mission = await ref.read(_archive.notifier).saveMission((
      name: _name.text.trim(),
      waypoints: widget.current.waypoints,
    ));
    if (!mounted || mission == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.tr('任务已保存', 'Mission saved'))),
    );
    Navigator.pop(context, mission);
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    if (ref.watch(missionAccountGenerationProvider) != widget.generation) {
      return AlertDialog(
        title: Text(tr('账号已变化', 'Account changed')),
        content: Text(tr('请重新打开任务存档。', 'Reopen saved missions to continue.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('关闭', 'Close')),
          ),
        ],
      );
    }
    final asyncArchive = ref.watch(_archive);
    final archive = asyncArchive.value;
    final working = asyncArchive.isLoading || (archive?.busy ?? false);
    final saving = archive?.saving ?? false;
    final listed = archive?.listed ?? false;
    final names = archive?.names ?? const <String>[];
    final next = archive?.nextCursor;
    final error = asyncArchive.error ?? archive?.actionError;
    final notice = error == null ? null : _stationDataError(error, tr);

    final dialog = AlertDialog(
      backgroundColor: _surface,
      title: Text(tr('任务存档', 'Saved missions')),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                enabled: !working,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: tr('任务名称', 'Mission name'),
                  helperText: tr(
                    '同名保存会更新已有存档',
                    'Saving under the same name updates it.',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const Divider(),
              if (working) const LinearProgressIndicator(),
              if (notice case final text?) Text(text),
              if (!listed && !working)
                TextButton(
                  onPressed: () => ref.read(_archive.notifier).reload(),
                  child: Text(tr('重试读取列表', 'Retry loading missions')),
                ),
              if (listed && names.isEmpty)
                Text(tr('账号下暂无任务存档', 'No missions saved yet.')),
              if (names.isNotEmpty)
                Text(
                  tr(
                    '选择存档会替换当前航点',
                    'Loading a mission replaces the current waypoints.',
                  ),
                ),
              for (final name in names)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name),
                  trailing: const _StationIcon(_StationGlyph.cloudDownload),
                  onTap: working ? null : () => _load(name),
                ),
              if (next != null)
                TextButton(
                  onPressed: working
                      ? null
                      : () => unawaited(ref.read(_archive.notifier).loadMore()),
                  child: Text(tr('加载更多', 'Load more')),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving
              ? null
              : () {
                  if (!saving) Navigator.pop(context);
                },
          child: Text(tr('关闭', 'Close')),
        ),
        FilledButton(
          onPressed: working ? null : _save,
          child: Text(tr('保存当前航点', 'Save current waypoints')),
        ),
      ],
    );
    return PopScope<StationMission>(canPop: !saving, child: dialog);
  }
}
