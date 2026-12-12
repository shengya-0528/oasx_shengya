import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/api/api_client.dart';
import 'package:oasx/modules/args/index.dart';
import 'package:oasx/modules/common/models/config_drag_payload.dart';
import 'package:oasx/modules/common/widgets/drag_copy_feedback.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/widgets/split_scroll_row.dart';
import 'package:oasx/modules/home/widgets/task_parameter_panel.dart';
import 'package:oasx/translation/i18n_content.dart';

class TaskCatalogPanel extends StatefulWidget {
  const TaskCatalogPanel({
    super.key,
    required this.controller,
    required this.scriptModel,
    required this.onOpenTask,
    required this.onQuickRun,
    required this.onQuickWait,
    this.gridLayout = false,
    this.inlineParameters = true,
    this.showFilterButton = true,
  });

  final HomeDashboardController controller;
  final ScriptModel scriptModel;
  final Future<void> Function(String taskName) onOpenTask;
  final Future<void> Function(String taskName) onQuickRun;
  final Future<void> Function(String taskName, String nextRun) onQuickWait;
  final bool gridLayout;
  final bool inlineParameters;

  /// Whether the panel renders its own filter button row.
  ///
  /// Set to false when the host pane already shows
  /// [TaskCatalogFilterButton] in its header.
  final bool showFilterButton;

  @override
  State<TaskCatalogPanel> createState() => _TaskCatalogPanelState();
}

class _TaskCatalogPanelState extends State<TaskCatalogPanel> {
  late final Future<Map<String, List<String>>> _menuFuture;
  final ScrollController _scrollController = ScrollController();
  final Set<String> _expandedGroups = <String>{};
  final Map<String, bool> _enabledOverrides = <String, bool>{};
  final Set<String> _togglingTasks = <String>{};
  final Map<String, int> _todayRunCounts = <String, int>{};
  final Map<String, int> _todayBattleCounts = <String, int>{};
  Timer? _runCountTimer;
  /// Incremented on every refresh (and on script switch) so an in-flight
  /// response from the previous script cannot overwrite the new one's counts.
  int _countRefreshGeneration = 0;

  @override
  void initState() {
    super.initState();
    _menuFuture = ApiClient().getScriptMenu();
    unawaited(_refreshTodayRunCounts());
    _runCountTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_refreshTodayRunCounts()),
    );
  }

  /// Refreshes today's per-task run counters used by the catalog badges.
  Future<void> _refreshTodayRunCounts() async {
    final generation = ++_countRefreshGeneration;
    // Pin the script name at request time: a script switch while the request is
    // in flight must not let this response write the new script's counters.
    final scriptName = widget.scriptModel.name;
    final now = DateTime.now();
    final dateKey =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    try {
      final day = await ApiClient().getScriptStatisticsDay(
        scriptName,
        dateKey,
      );
      if (!mounted || generation != _countRefreshGeneration) {
        return;
      }
      final counts = <String, int>{};
      final battles = <String, int>{};
      for (final entry in day.tasks.entries) {
        final key = _countKey(entry.key);
        if (entry.value.runCount > 0) {
          counts[key] = entry.value.runCount;
        }
        if (entry.value.battleCount > 0) {
          battles[key] = entry.value.battleCount;
        }
      }
      setState(() {
        _todayRunCounts
          ..clear()
          ..addAll(counts);
        _todayBattleCounts
          ..clear()
          ..addAll(battles);
      });
    } catch (_) {
      // Keep the previous counters when the statistics endpoint is busy.
    }
  }

  static String _countKey(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[\s_\-()（）·]'), '');

  /// 这些任务的总览徽标统计「战斗场次」，而不是「任务运行次数」。
  static const Set<String> _battleCountTasks = <String>{
    '八岐大蛇', 'orochi',
    '金币妖怪', 'goldyoukai',
    '经验妖怪', 'experienceyoukai',
    '契灵之境', 'bondlingfairyland',
    '英杰试炼', 'herotest',
    '个人突破', 'realmraid',
    '寮突破', 'ryoutoppa',
    '斗技', 'duel',
    '业原火', 'sougenbi', 'goryourealm',
    '日轮之陨', 'fallensun',
    '永生之海', 'eternitysea',
    '觉醒副本', 'evozone',
    '探索', 'exploration',
    '地域鬼王', 'areaboss',
  };

  /// 菜单/译名与后端 stats 的 task key 不一致时的补充别名。
  ///
  /// OAS 日志译名表（assets/log_zh_tasks.json）把 BondlingFairyland 记作
  /// 「契灵抓捕」，而 oasx 菜单叫「契灵之境」，stats 后端因此以「契灵抓捕」
  /// 为 key 返回战斗场次。这里补一条映射，让徽标能查到该计数。
  static const Map<String, String> _countKeyAliases = <String, String>{
    'bondlingfairyland': '契灵抓捕',
    '契灵之境': '契灵抓捕',
  };

  /// Whether [taskName] badges battle count instead of task run count.
  bool _usesBattleCount(String taskName) =>
      _battleCountTasks.contains(_countKey(taskName)) ||
      _battleCountTasks.contains(_countKey(taskName.tr));

  int _runCountFor(String taskName) {
    final source = _usesBattleCount(taskName)
        ? _todayBattleCounts
        : _todayRunCounts;
    if (source.isEmpty) {
      return 0;
    }
    final candidates = <String>[
      _countKey(taskName),
      _countKey(taskName.tr),
    ];
    for (final key in List<String>.of(candidates)) {
      final alias = _countKeyAliases[key];
      if (alias != null && !candidates.contains(alias)) {
        candidates.add(alias);
      }
    }
    for (final key in candidates) {
      final value = source[key];
      if (value != null) {
        return value;
      }
    }
    return 0;
  }

  @override
  void didUpdateWidget(covariant TaskCatalogPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scriptModel.name == widget.scriptModel.name) {
      return;
    }
    _enabledOverrides.clear();
    _scrollTaskListToTop();
    // Invalidate any in-flight stats request for the previous script, drop the
    // stale counters immediately, then fetch the new script's counters now
    // instead of waiting up to 30s for the periodic timer.
    _countRefreshGeneration++;
    setState(() {
      _todayRunCounts.clear();
      _todayBattleCounts.clear();
    });
    unawaited(_refreshTodayRunCounts());
  }

  @override
  void dispose() {
    _runCountTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final activeTask = widget.controller.activeTaskName.value.trim();
      final dragPayload = widget.controller.activeDragPayload.value;
      final quickScheduleLocked = widget.controller.isBulkQuickScheduling;
      // 必须在这里（Obx 的直接执行栈内）读权威 enable，才能建立响应式依赖：
      // WS 推送新的 schedule.enables 后立即重建面板，不必等 30 秒定时器。
      final enabledTaskNames = widget.controller.enabledTaskNamesFor(
        widget.scriptModel,
      );
      if (!widget.inlineParameters) {
        return _buildTaskList(
          context, dragPayload, quickScheduleLocked, enabledTaskNames);
      }
      return IndexedStack(
        index: activeTask.isEmpty ? 0 : 1,
        children: [
          _buildTaskList(
            context, dragPayload, quickScheduleLocked, enabledTaskNames),
          TaskParameterPanel(
            controller: widget.controller,
            scriptModel: widget.scriptModel,
            onBack: _handleBackFromParameters,
          ),
        ],
      );
    });
  }

  Widget _buildTaskList(
    BuildContext context,
    ConfigDragPayload? dragPayload,
    bool quickScheduleLocked,
    Set<String> enabledTaskNames,
  ) {
    final filter = widget.controller.taskCatalogFilter.value;
    return Column(
      children: [
        if (widget.showFilterButton) ...[
          _buildFilterBar(context),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 2),
        Expanded(
          child: FutureBuilder<Map<String, List<String>>>(
            future: _menuFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text('${I18n.error.tr}: ${snapshot.error}'),
                );
              }
              _syncEnabledOverrides(enabledTaskNames);
              final sections = _sections(
                snapshot.data ?? const <String, List<String>>{},
                enabledTaskNames,
                filter,
              );
              if (sections.isEmpty) {
                return Center(child: Text(I18n.taskNotFound.tr));
              }
              return ListView.separated(
                key: const PageStorageKey<String>('home-task-catalog-list'),
                controller: _scrollController,
                itemCount: sections.length,
                separatorBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: Theme.of(
                      context,
                    ).colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                itemBuilder: (context, index) => _CatalogSectionCard(
                  controller: widget.controller,
                  sourceScriptName: widget.scriptModel.name,
                  section: sections[index],
                  expanded:
                      sections[index].groupName == I18n.homeFavorites ||
                      _expandedGroups.contains(sections[index].groupName),
                  forceExpanded: false,
                  togglingTasks: _togglingTasks,
                  onToggleExpanded: () =>
                      _handleGroupToggle(sections[index].groupName),
                  onToggleEnabled: (task, value) =>
                      _handleToggleTaskEnabled(task, value),
                  onOpenTask: widget.onOpenTask,
                  onQuickRun: widget.onQuickRun,
                  onQuickWait: widget.onQuickWait,
                  canQuickScheduleTask: (taskName) => widget.controller
                      .canQuickScheduleTask(widget.scriptModel, taskName),
                  quickScheduleLocked: quickScheduleLocked,
                  dragEnabled: widget.controller.canUseDesktopDragCopy,
                  activeDragPayload: dragPayload,
                  gridLayout: widget.gridLayout,
                  runCountFor: _runCountFor,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    return Row(
      children: [
        const Spacer(),
        TaskCatalogFilterButton(controller: widget.controller),
      ],
    );
  }

  List<_CatalogSectionData> _sections(
    Map<String, List<String>> menu,
    Set<String> enabledTaskNames,
    HomeTaskCatalogFilter filter,
  ) {
    final sections = <_CatalogSectionData>[];
    for (final entry in menu.entries) {
      final tasks = <_CatalogTaskData>[];
      final allTaskNames = <String>[];
      for (final rawTask in entry.value) {
        final taskName = rawTask.trim();
        if (taskName.isEmpty) {
          continue;
        }
        allTaskNames.add(taskName);
        final enabled =
            _enabledOverrides[taskName] ?? enabledTaskNames.contains(taskName);
        if (!_matchesFilter(taskName, enabled, filter)) {
          continue;
        }
        tasks.add(
          _CatalogTaskData(
            name: taskName,
            groupName: entry.key,
            enabled: enabled,
          ),
        );
      }
      if (tasks.isNotEmpty) {
        sections.add(
          _CatalogSectionData(
            groupName: entry.key,
            tasks: tasks,
            allTaskNames: allTaskNames,
          ),
        );
      }
    }
    final favorites = widget.controller.favoriteTaskNames;
    if (favorites.isNotEmpty) {
      final favoriteTasks = <_CatalogTaskData>[];
      for (final section in sections) {
        for (final task in section.tasks) {
          if (favorites.contains(task.name)) {
            favoriteTasks.add(task);
          }
        }
      }
      if (favoriteTasks.isNotEmpty) {
        sections.insert(
          0,
          _CatalogSectionData(
            groupName: I18n.homeFavorites,
            tasks: favoriteTasks,
            allTaskNames: favoriteTasks
                .map((task) => task.name)
                .toList(),
          ),
        );
      }
    }
    return sections;
  }

  bool _matchesFilter(
    String taskName,
    bool enabled,
    HomeTaskCatalogFilter filter,
  ) {
    return switch (filter) {
      HomeTaskCatalogFilter.all => true,
      HomeTaskCatalogFilter.enabled => enabled,
      HomeTaskCatalogFilter.disabled => !enabled,
    };
  }

  void _handleGroupToggle(String groupName) {
    setState(() {
      if (_expandedGroups.contains(groupName)) {
        _expandedGroups.remove(groupName);
        return;
      }
      _expandedGroups.add(groupName);
    });
  }

  Future<void> _handleBackFromParameters() async {
    await Get.find<ArgsController>().discardDraftChanges();
    await widget.controller.closeTaskParameters();
  }

  void _scrollTaskListToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      _scrollController.jumpTo(0);
    });
  }

  void _syncEnabledOverrides(Set<String> enabledTaskNames) {
    final syncedKeys = _enabledOverrides.entries
        .where((entry) => entry.value == enabledTaskNames.contains(entry.key))
        .map((entry) => entry.key)
        .toList();
    if (syncedKeys.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || syncedKeys.isEmpty) {
        return;
      }
      setState(() {
        for (final key in syncedKeys) {
          _enabledOverrides.remove(key);
        }
      });
    });
  }

  Future<void> _handleToggleTaskEnabled(
    _CatalogTaskData task,
    bool enable,
  ) async {
    if (_togglingTasks.contains(task.name)) {
      return;
    }
    setState(() {
      _togglingTasks.add(task.name);
    });
    final ret = await widget.controller.quickToggleTaskEnabled(
      scriptName: widget.scriptModel.name,
      taskName: task.name,
      enable: enable,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _togglingTasks.remove(task.name);
      if (!ret) {
        return;
      }
      _enabledOverrides[task.name] = enable;
      task.enabled = enable;
    });
  }
}

class _CatalogSectionTitle extends StatelessWidget {
  const _CatalogSectionTitle({
    required this.controller,
    required this.sourceScriptName,
    required this.section,
    required this.dragEnabled,
    required this.activeDragPayload,
  });

  final HomeDashboardController controller;
  final String sourceScriptName;
  final _CatalogSectionData section;
  final bool dragEnabled;
  final ConfigDragPayload? activeDragPayload;

  @override
  Widget build(BuildContext context) {
    final payload = controller.buildTaskCatalogGroupDragPayload(
      sourceConfig: sourceScriptName,
      groupName: section.groupName,
      taskNames: section.allTaskNames,
    );
    final isDraggingGroup =
        activeDragPayload?.matchesTaskCatalogGroup(
          sourceScriptName,
          section.groupName,
        ) ??
        false;
    return Row(
      children: [
        if (dragEnabled) ...[
          Draggable<ConfigDragPayload>(
            data: payload,
            feedback: DragCopyFeedback(label: payload.displayLabel),
            onDragStarted: () => controller.startConfigDrag(payload),
            onDragCompleted: controller.clearConfigDrag,
            onDraggableCanceled: (_, __) => controller.clearConfigDrag(),
            onDragEnd: (_) => controller.clearConfigDrag(),
            child: Icon(
              Icons.drag_indicator_outlined,
              color: isDraggingGroup
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            section.groupName.tr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${section.tasks.length}',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    );
  }
}

class _CatalogTaskRow extends StatelessWidget {
  const _CatalogTaskRow({
    required this.controller,
    required this.sourceScriptName,
    required this.task,
    required this.loading,
    required this.onToggleEnabled,
    required this.onOpenTask,
    required this.onQuickRun,
    required this.onQuickWait,
    required this.canQuickScheduleTask,
    required this.quickScheduleLocked,
    required this.dragEnabled,
    required this.activeDragPayload,
    this.compact = false,
    this.runCount = 0,
  });

  final HomeDashboardController controller;
  final String sourceScriptName;
  final _CatalogTaskData task;
  final bool loading;
  final ValueChanged<bool> onToggleEnabled;
  final Future<void> Function(String taskName) onOpenTask;
  final Future<void> Function(String taskName) onQuickRun;
  final Future<void> Function(String taskName, String nextRun) onQuickWait;
  final bool Function(String taskName) canQuickScheduleTask;
  final bool quickScheduleLocked;
  final bool dragEnabled;
  final ConfigDragPayload? activeDragPayload;
  final bool compact;
  final int runCount;
  static const _actionExtent = 172.0;
  static const _minRowHeight = 40.0;

  @override
  Widget build(BuildContext context) {
    final isDraggingTask =
        activeDragPayload?.matchesTask(sourceScriptName, task.name) ?? false;
    final dragColor = Theme.of(
      context,
    ).colorScheme.primaryContainer.withValues(alpha: 0.42);
    final isScriptGroup = task.groupName == I18n.script;
    final supportsEnable = !isScriptGroup || task.name == I18n.restart;
    final isFavorite = controller.favoriteTaskNames.contains(task.name);
    final payload = controller.buildTaskDragPayload(
      sourceConfig: sourceScriptName,
      taskName: task.name,
    );
    final nameLabel = Text(
      task.name.tr,
      maxLines: 1,
      overflow: TextOverflow.visible,
      softWrap: false,
      style: Theme.of(context).textTheme.bodyLarge,
    );
    if (compact) {
      final label = Text(
        task.name.tr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      );
      return Material(
        color:
            (task.enabled
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerHigh)
                .withValues(alpha: .16),
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => onOpenTask(task.name),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Row(
              children: [
                if (supportsEnable)
                  _EnableIcon(
                    enabled: task.enabled,
                    loading: loading,
                    onTap: onToggleEnabled,
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: dragEnabled
                      ? Draggable<ConfigDragPayload>(
                          data: payload,
                          feedback: DragCopyFeedback(
                            label: payload.displayLabel,
                          ),
                          onDragStarted: () =>
                              controller.startConfigDrag(payload),
                          onDragEnd: (_) => controller.clearConfigDrag(),
                          child: label,
                        )
                      : label,
                ),
                if (runCount > 0)
                  _TaskRunCountBadge(count: runCount, compact: true),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 26,
                    height: 30,
                  ),
                  iconSize: 15,
                  tooltip:
                      (isFavorite
                              ? I18n.homeFavoriteRemove
                              : I18n.homeFavoriteAdd)
                          .tr,
                  onPressed: () => controller.toggleFavoriteTask(
                    task.name,
                    scriptName: sourceScriptName,
                  ),
                  icon: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFavorite ? Colors.redAccent : null,
                  ),
                ),
                for (final quickRun in [true, false])
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 30,
                    ),
                    iconSize: 15,
                    tooltip:
                        (quickRun ? I18n.homeQuickRun : I18n.homeQuickWait).tr,
                    onPressed:
                        !quickScheduleLocked &&
                            (quickRun
                                ? canQuickScheduleTask(task.name)
                                : true)
                        ? () => quickRun
                              ? onQuickRun(task.name)
                              : onQuickWait(task.name, '')
                        : null,
                    icon: Icon(
                      quickRun
                          ? Icons.flash_on_rounded
                          : Icons.schedule_rounded,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: isDraggingTask ? dragColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SplitScrollRow(
          scrollKey: PageStorageKey<String>('task-row-scroll-${task.name}'),
          minHeight: _minRowHeight,
          trailingExtent: _actionExtent,
          trailingBackgroundColor: Colors.transparent,
          trailing: _TaskIconBar(
            task: task,
            onOpenTask: onOpenTask,
            onQuickRun: onQuickRun,
            onQuickWait: onQuickWait,
            canQuickSchedule: canQuickScheduleTask(task.name),
            quickScheduleLocked: quickScheduleLocked,
            isFavorite: isFavorite,
            onToggleFavorite: () => controller.toggleFavoriteTask(
              task.name,
              scriptName: sourceScriptName,
            ),
            runCount: runCount,
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (supportsEnable)
                _EnableIcon(
                  enabled: task.enabled,
                  loading: loading,
                  onTap: onToggleEnabled,
                )
              else
                const SizedBox(width: 22, height: 22),
              const SizedBox(width: 10),
              dragEnabled
                  ? Draggable<ConfigDragPayload>(
                      data: payload,
                      feedback: DragCopyFeedback(label: payload.displayLabel),
                      onDragStarted: () => controller.startConfigDrag(payload),
                      onDragCompleted: controller.clearConfigDrag,
                      onDraggableCanceled: (_, __) =>
                          controller.clearConfigDrag(),
                      onDragEnd: (_) => controller.clearConfigDrag(),
                      child: nameLabel,
                    )
                  : nameLabel,
            ],
          ),
        ),
      ),
    );
  }
}

class _EnableIcon extends StatelessWidget {
  const _EnableIcon({
    required this.enabled,
    required this.loading,
    required this.onTap,
  });

  final bool enabled;
  final bool loading;
  final ValueChanged<bool> onTap;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return SizedBox(
        width: 22,
        height: 22,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final icon = enabled
        ? Icons.check_circle_rounded
        : Icons.radio_button_unchecked_rounded;
    final color = enabled ? scheme.onSurface : scheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => onTap(!enabled),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _CatalogSectionCard extends StatelessWidget {
  const _CatalogSectionCard({
    required this.controller,
    required this.sourceScriptName,
    required this.section,
    required this.expanded,
    required this.forceExpanded,
    required this.togglingTasks,
    required this.onToggleExpanded,
    required this.onToggleEnabled,
    required this.onOpenTask,
    required this.onQuickRun,
    required this.onQuickWait,
    required this.canQuickScheduleTask,
    required this.quickScheduleLocked,
    required this.dragEnabled,
    required this.activeDragPayload,
    required this.runCountFor,
    this.gridLayout = false,
  });

  final HomeDashboardController controller;
  final String sourceScriptName;
  final _CatalogSectionData section;
  final bool expanded;
  final bool forceExpanded;
  final Set<String> togglingTasks;
  final VoidCallback onToggleExpanded;
  final Future<void> Function(_CatalogTaskData task, bool enable)
  onToggleEnabled;
  final Future<void> Function(String taskName) onOpenTask;
  final Future<void> Function(String taskName) onQuickRun;
  final Future<void> Function(String taskName, String nextRun) onQuickWait;
  final bool Function(String taskName) canQuickScheduleTask;
  final bool quickScheduleLocked;
  final bool dragEnabled;
  final ConfigDragPayload? activeDragPayload;
  final int Function(String taskName) runCountFor;
  final bool gridLayout;

  Widget _gridTask(int index) {
    final task = section.tasks[index];
    return _CatalogTaskRow(
      controller: controller,
      sourceScriptName: sourceScriptName,
      task: task,
      loading: togglingTasks.contains(task.name),
      onToggleEnabled: (value) => onToggleEnabled(task, value),
      onOpenTask: onOpenTask,
      onQuickRun: onQuickRun,
      onQuickWait: onQuickWait,
      canQuickScheduleTask: canQuickScheduleTask,
      quickScheduleLocked: quickScheduleLocked,
      dragEnabled: dragEnabled,
      activeDragPayload: activeDragPayload,
      compact: true,
      runCount: runCountFor(task.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveExpanded = forceExpanded || expanded;
    final scheme = Theme.of(context).colorScheme;
    final cardColor = Theme.of(context).cardColor;
    final isDraggingGroup =
        activeDragPayload?.matchesTaskCatalogGroup(
          sourceScriptName,
          section.groupName,
        ) ??
        false;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isDraggingGroup
          ? scheme.primaryContainer.withValues(alpha: 0.35)
          : effectiveExpanded
          ? cardColor
          : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: forceExpanded ? null : onToggleExpanded,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: _CatalogSectionTitle(
                      controller: controller,
                      sourceScriptName: sourceScriptName,
                      section: section,
                      dragEnabled: dragEnabled,
                      activeDragPayload: activeDragPayload,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    effectiveExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                ],
              ),
            ),
          ),
          if (effectiveExpanded) ...[
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: gridLayout
                  ? LayoutBuilder(
                      builder: (context, constraints) => GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(top: 8),
                        itemCount: section.tasks.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: constraints.maxWidth >= 270 ? 2 : 1,
                          mainAxisExtent: 42,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemBuilder: (context, index) => _gridTask(index),
                      ),
                    )
                  : Column(
                      children: [
                        for (
                          int index = 0;
                          index < section.tasks.length;
                          index++
                        ) ...[
                          if (index > 0) const Divider(height: 1),
                          _CatalogTaskRow(
                            controller: controller,
                            sourceScriptName: sourceScriptName,
                            task: section.tasks[index],
                            loading: togglingTasks.contains(
                              section.tasks[index].name,
                            ),
                            onToggleEnabled: (value) =>
                                onToggleEnabled(section.tasks[index], value),
                            onOpenTask: onOpenTask,
                            onQuickRun: onQuickRun,
                            onQuickWait: onQuickWait,
                            canQuickScheduleTask: canQuickScheduleTask,
                            quickScheduleLocked: quickScheduleLocked,
                            dragEnabled: dragEnabled,
                            activeDragPayload: activeDragPayload,
                            runCount: runCountFor(section.tasks[index].name),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TaskIconBar extends StatelessWidget {
  const _TaskIconBar({
    required this.task,
    required this.onOpenTask,
    required this.onQuickRun,
    required this.onQuickWait,
    required this.canQuickSchedule,
    required this.quickScheduleLocked,
    required this.isFavorite,
    required this.onToggleFavorite,
    this.runCount = 0,
  });

  final _CatalogTaskData task;
  final Future<void> Function(String taskName) onOpenTask;
  final Future<void> Function(String taskName) onQuickRun;
  final Future<void> Function(String taskName, String nextRun) onQuickWait;
  final bool canQuickSchedule;
  final bool quickScheduleLocked;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final int runCount;

  @override
  Widget build(BuildContext context) {
    final isScriptGroup = task.groupName == I18n.script;
    final showQuickActions = !isScriptGroup || task.name == I18n.restart;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isScriptGroup)
          _TaskRunCountBadge(count: runCount, reserveSpace: true),
        _IconOnlyButton(
          icon: isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          color: isFavorite ? Colors.redAccent : null,
          tooltip:
              (isFavorite ? I18n.homeFavoriteRemove : I18n.homeFavoriteAdd)
                  .tr,
          onPressed: onToggleFavorite,
        ),
        if (showQuickActions)
          _IconOnlyButton(
            icon: Icons.flash_on_rounded,
            tooltip: I18n.homeQuickRun.tr,
            onPressed: task.enabled && canQuickSchedule && !quickScheduleLocked
                ? () => onQuickRun(task.name)
                : null,
          ),
        if (showQuickActions)
          _IconOnlyButton(
            icon: Icons.schedule_rounded,
            tooltip: I18n.homeQuickWait.tr,
            onPressed: task.enabled && !quickScheduleLocked
                ? () => onQuickWait(task.name, '')
                : null,
          ),
        _IconOnlyButton(
          icon: Icons.tune_rounded,
          tooltip: I18n.homeOpenTaskParams.tr,
          onPressed: () => onOpenTask(task.name),
        ),
      ],
    );
  }
}

class _IconOnlyButton extends StatelessWidget {
  const _IconOnlyButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      onPressed: onPressed,
      icon: Icon(icon, color: color),
    );
  }
}

class _CatalogSectionData {
  const _CatalogSectionData({
    required this.groupName,
    required this.tasks,
    required this.allTaskNames,
  });

  final String groupName;
  final List<_CatalogTaskData> tasks;
  final List<String> allTaskNames;
}

class _CatalogTaskData {
  _CatalogTaskData({
    required this.name,
    required this.groupName,
    required this.enabled,
  });

  final String name;
  final String groupName;
  bool enabled;
}

/// Localized label for one catalog filter option.
String taskCatalogFilterLabel(HomeTaskCatalogFilter value) {
  return switch (value) {
    HomeTaskCatalogFilter.all => I18n.homeTaskFilterAll.tr,
    HomeTaskCatalogFilter.enabled => I18n.homeTaskFilterEnabled.tr,
    HomeTaskCatalogFilter.disabled => I18n.homeTaskFilterDisabled.tr,
  };
}

/// Shared catalog filter popup, reusable from a pane header.
class TaskCatalogFilterButton extends StatelessWidget {
  const TaskCatalogFilterButton({
    super.key,
    required this.controller,
    this.iconSize,
  });

  final HomeDashboardController controller;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final filter = controller.taskCatalogFilter.value;
      return PopupMenuButton<HomeTaskCatalogFilter>(
        tooltip: taskCatalogFilterLabel(filter),
        initialValue: filter,
        onSelected: controller.setTaskCatalogFilterValue,
        itemBuilder: (context) => HomeTaskCatalogFilter.values
            .map(
              (value) => PopupMenuItem<HomeTaskCatalogFilter>(
                value: value,
                child: Text(taskCatalogFilterLabel(value)),
              ),
            )
            .toList(),
        icon: Icon(
          Icons.filter_list_rounded,
          size: iconSize,
          color: filter == HomeTaskCatalogFilter.all
              ? null
              : Theme.of(context).colorScheme.primary,
        ),
      );
    });
  }
}

/// Green badge showing how many times a task already ran today.
///
/// The width is reserved for three digits so the row layout never shifts
/// while the counter grows (cap 999).
class _TaskRunCountBadge extends StatelessWidget {
  const _TaskRunCountBadge({
    required this.count,
    this.compact = false,
    this.reserveSpace = false,
  });

  final int count;
  final bool compact;

  /// Reserves the three-digit slot even when nothing ran yet.
  final bool reserveSpace;

  @override
  Widget build(BuildContext context) {
    final value = count > 999 ? 999 : count;
    final show = value > 0;
    if (!show && !reserveSpace) {
      return const SizedBox.shrink();
    }
    final baseStyle = compact
        ? Theme.of(context).textTheme.bodyMedium
        : Theme.of(context).textTheme.bodyLarge;
    final style = baseStyle?.copyWith(
      color: const Color(0xFF43A047),
      fontWeight: FontWeight.w600,
      height: 1.1,
    );
    return Padding(
      padding: EdgeInsets.only(left: compact ? 4 : 8, right: 2),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Text(
            '999',
            style: style?.copyWith(color: Colors.transparent),
            maxLines: 1,
            textAlign: TextAlign.right,
          ),
          if (show)
            Text(
              '$value',
              style: style,
              maxLines: 1,
              textAlign: TextAlign.right,
            ),
        ],
      ),
    );
  }
}
