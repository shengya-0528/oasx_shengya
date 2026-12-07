part of 'task_status_row.dart';

class _TaskMeta extends StatelessWidget {
  const _TaskMeta({
    required this.controller,
    required this.sourceScriptName,
    required this.task,
    required this.onSetNextRun,
    required this.dragEnabled,
    this.compact = false,
  });

  final HomeDashboardController controller;
  final String sourceScriptName;
  final TaskStatusViewData task;
  final Future<void> Function(String taskName, String nextRun) onSetNextRun;
  final bool dragEnabled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final payload = controller.buildTaskDragPayload(
      sourceConfig: sourceScriptName,
      taskName: task.name,
    );
    final title = Text(
      task.name.tr,
      maxLines: 1,
      overflow: TextOverflow.visible,
      softWrap: false,
      style: Theme.of(context).textTheme.labelLarge,
    );
    if (compact) {
      final date = DateTime.tryParse(task.timeText);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (task.timeText.isNotEmpty) ...[
            Tooltip(
              message: task.timeText,
              child: DateTimePicker(
                value: task.timeText,
                displayText: date == null
                    ? task.timeText
                    : buildTaskNextRunLabel(task.timeText),
                notHoverStyle: Theme.of(context).textTheme.bodySmall,
                onChange: (value) => unawaited(onSetNextRun(task.name, value)),
              ),
            ),
            const SizedBox(width: 10),
          ],
          dragEnabled
              ? Draggable<ConfigDragPayload>(
                  data: payload,
                  feedback: DragCopyFeedback(label: payload.displayLabel),
                  onDragStarted: () => controller.startConfigDrag(payload),
                  onDragEnd: (_) => controller.clearConfigDrag(),
                  child: title,
                )
              : title,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        dragEnabled
            ? Draggable<ConfigDragPayload>(
                data: payload,
                feedback: DragCopyFeedback(label: payload.displayLabel),
                onDragStarted: () => controller.startConfigDrag(payload),
                onDragCompleted: controller.clearConfigDrag,
                onDraggableCanceled: (_, __) =>
                    controller.clearConfigDrag(),
                onDragEnd: (_) => controller.clearConfigDrag(),
                child: title,
              )
            : title,
        if (task.timeText.isNotEmpty) ...[
          const SizedBox(height: 2),
          DateTimePicker(
            value: task.timeText,
            displayText: buildTaskNextRunLabel(task.timeText),
            notHoverStyle: Theme.of(context).textTheme.labelMedium,
            hoverStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
            onChange: (value) => unawaited(onSetNextRun(task.name, value)),
          ),
        ],
      ],
    );
  }
}

/// Formats a next-run timestamp as a clock time, replacing the clock with a
/// day offset when the task is scheduled for a later day (for example `2天后`).
String buildTaskNextRunLabel(String timeText) {
  final date = DateTime.tryParse(timeText);
  if (date == null) {
    return timeText;
  }
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final scheduledDay = DateTime(date.year, date.month, date.day);
  final offset = scheduledDay.difference(today).inDays;
  final clock =
      '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
  if (offset <= 0) {
    return clock;
  }
  return '$offset天后';
}

class _TaskTypeIcon extends StatelessWidget {
  const _TaskTypeIcon({required this.type});

  final TaskStatusType type;

  @override
  Widget build(BuildContext context) {
    final icon = switch (type) {
      TaskStatusType.running => const Icon(
        Icons.bolt_rounded,
        color: Colors.green,
      ),
      TaskStatusType.pending => const Icon(
        Icons.layers_rounded,
        color: Colors.orange,
      ),
      TaskStatusType.waiting => const Icon(
        Icons.schedule_rounded,
        color: Colors.blueGrey,
      ),
      TaskStatusType.failed => const Icon(
        Icons.error_outline_rounded,
        color: Colors.red,
      ),
    };
    final tooltip = switch (type) {
      TaskStatusType.running => I18n.homeRunningTask.tr,
      TaskStatusType.pending => I18n.homePendingTask.tr,
      TaskStatusType.waiting => I18n.homeWaitingTask.tr,
      TaskStatusType.failed => I18n.homeFailedTask.tr,
    };
    return SizedBox(
      width: 28,
      height: 28,
      child: Center(
        child: Tooltip(message: tooltip, child: icon),
      ),
    );
  }
}

class _TaskActionBar extends StatelessWidget {
  const _TaskActionBar({
    required this.onQuickRun,
    required this.onQuickWait,
    required this.onEditTask,
  });

  final VoidCallback? onQuickRun;
  final VoidCallback? onQuickWait;
  final VoidCallback? onEditTask;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TaskActionIcon(
          icon: Icons.flash_on_rounded,
          tooltip: I18n.homeQuickRun.tr,
          onPressed: onQuickRun,
        ),
        _TaskActionIcon(
          icon: Icons.schedule_rounded,
          tooltip: I18n.homeQuickWait.tr,
          onPressed: onQuickWait,
        ),
        _TaskActionIcon(
          icon: Icons.tune_rounded,
          tooltip: I18n.homeOpenTaskParams.tr,
          onPressed: onEditTask,
        ),
      ],
    );
  }
}

class _TaskActionIcon extends StatelessWidget {
  const _TaskActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}
