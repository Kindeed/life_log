import 'package:flutter/material.dart';

import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import '../domain/entities/project_entry.dart';
import '../domain/entities/project_plan.dart';
import 'project_plan_controller.dart';

import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/common/widgets/app_unsaved_changes_guard.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_date_picker.dart';
import 'package:life_log/common/widgets/app_form_feedback.dart';
import 'project_entry_panel.dart';

Future<bool> editPlanItem(
  BuildContext context,
  ProjectPlanController controller,
  ProjectPlan plan, {
  PlanItem? item,
  bool staffing = false,
  String? stage,
}) async {
  if (!plan.writable || !controller.ready || controller.busy) return false;
  final draft =
      item ??
      (staffing ? plan.staff : null) ??
      PlanItem(
        projectId: plan.project.id,
        kind: staffing ? PlanKind.staffing : PlanKind.task,
        stage: staffing ? '' : stage ?? plan.current ?? '',
      );
  final saved = await showAppBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _Editor(plan, controller, draft),
  );
  if (context.mounted && saved == true) {
    AppFeedback.capture(context).success(staffing ? '定员已更新' : '待办已保存');
  }
  return saved == true;
}

class _Editor extends StatefulWidget {
  final ProjectPlan plan;
  final ProjectPlanController controller;
  final PlanItem item;
  const _Editor(this.plan, this.controller, this.item);
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  bool get staffing => widget.item.kind == PlanKind.staffing;
  late final Object expected;
  late final initial = staffing
      ? widget.item.staffing?.toString() ?? ''
      : widget.item.title;
  late final content = TextEditingController(text: initial);
  late String stage = widget.item.stage;
  late DateTime? due = widget.item.due;
  String? error;
  bool busy = false, finished = false;
  bool get dirty =>
      content.text != initial ||
      stage != widget.item.stage ||
      due != widget.item.due;
  @override
  void initState() {
    super.initState();
    expected = widget.controller.identity;
  }

  @override
  void dispose() {
    content.dispose();
    super.dispose();
  }

  Future<void> save({bool remove = false}) async {
    if (busy) return;
    final raw = content.text.trim();
    final number = int.tryParse(raw);
    if (!remove) {
      if (staffing &&
          raw.isNotEmpty &&
          (number == null ||
              number <= 0 ||
              !RegExp(r'^[0-9]+$').hasMatch(raw))) {
        setState(() => error = '请输入正整数，留空可取消定员');
        return;
      }
      if (!staffing && raw.isEmpty) {
        setState(() => error = '请填写待办内容');
        return;
      }
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('删除这条待办？'),
          content: Text(widget.item.title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认删除'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final draft = staffing
        ? widget.item.change(staffing: number, clearStaffing: raw.isEmpty)
        : widget.item.change(
            title: raw,
            stage: stage,
            due: due,
            removeDue: due == null,
          );
    final failure = await widget.controller.commit(
      widget.plan.project,
      draft,
      expected,
      remove: remove,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      error = failure;
      finished = failure == null;
    });
    if (finished) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop(!remove);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plan.project;
    return AppUnsavedChangesGuard(
      hasChanges: dirty && !finished,
      busy: busy,
      child: AppSheetScaffold(
        title: staffing
            ? '项目定员'
            : widget.item.id == 0
            ? '新增待办'
            : '编辑待办',
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProjectContextBar(
              label: '${p.name} · #${p.id}',
              detail: staffing ? '计划人数，和个人出勤分开统计' : '仅保存在本机，随本地备份保留',
              icon: staffing ? Icons.groups_outlined : Icons.task_alt_rounded,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppTextField(
              key: const ValueKey('plan-input'),
              controller: content,
              enabled: !busy,
              autofocus: true,
              keyboardType: staffing
                  ? TextInputType.number
                  : TextInputType.multiline,
              maxLines: staffing ? 1 : 2,
              labelText: staffing ? '计划人数' : '待办内容',
              hintText: staffing ? '留空取消定员' : '下一步需要做什么？',
              onChanged: (_) => setState(() => error = null),
            ),
            if (!staffing) ...[
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: stage,
                decoration: const InputDecoration(labelText: '所属阶段'),
                items: [
                  for (final name in {'', ...widget.plan.stages, stage})
                    DropdownMenuItem(
                      value: name,
                      child: Text(
                        name.isEmpty ? '整个项目' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy ? null : (v) => setState(() => stage = v ?? ''),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('截止日期'),
                subtitle: Text(due == null ? '未设置' : formatDateYmd(due!)),
                trailing: due == null
                    ? const Icon(Icons.chevron_right)
                    : IconButton(
                        tooltip: '清除截止日期',
                        onPressed: busy
                            ? null
                            : () => setState(() => due = null),
                        icon: const Icon(Icons.close),
                      ),
                onTap: busy
                    ? null
                    : () async {
                        final date = await showLifeLogDatePicker(
                          context: context,
                          initialDate: due ?? DateTime.now(),
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2200),
                        );
                        if (mounted && date != null) setState(() => due = date);
                      },
              ),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final d in [0, 1])
                    ActionChip(
                      label: Text(d == 0 ? '今天' : '明天'),
                      onPressed: busy
                          ? null
                          : () {
                              final now = DateTime.now();
                              setState(
                                () => due = DateTime(
                                  now.year,
                                  now.month,
                                  now.day + d,
                                ),
                              );
                            },
                    ),
                ],
              ),
            ],
            if (error != null) AppFormFeedback(message: error!),
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              label: staffing ? '保存定员' : '保存待办',
              onPressed: busy || !dirty ? null : () => save(),
              isLoading: busy,
            ),
            if (!staffing && widget.item.id != 0)
              TextButton(
                onPressed: busy ? null : () => save(remove: true),
                child: Text(
                  '删除待办',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String dueLabel(PlanItem item, DateTime today) {
  if (item.done) return '已完成';
  if (item.due == null) return '未设日期';
  if (FollowFilter.today.accepts(item, today)) return '今天到期';
  return '${FollowFilter.overdue.accepts(item, today) ? '已逾期 · ' : ''}${formatDateYmd(item.due!)}';
}

class ProjectTaskTile extends StatelessWidget {
  final ProjectPlanController controller;
  final ProjectPlan plan;
  final PlanItem task;
  final VoidCallback? openProject;
  const ProjectTaskTile({
    super.key,
    required this.controller,
    required this.plan,
    required this.task,
    this.openProject,
  });
  @override
  Widget build(BuildContext context) {
    final p = plan.project;
    final now = DateTime.now();
    final theme = Theme.of(context);
    final editable = plan.writable && !controller.busy;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          value: task.done,
          semanticLabel: task.done ? '重新打开${task.title}' : '完成${task.title}',
          onChanged: !editable
              ? null
              : (v) async {
                  final failure = await controller.commit(
                    p,
                    task.change(done: v),
                    controller.identity,
                  );
                  if (context.mounted && failure != null) {
                    AppFeedback.capture(context).error(failure);
                  }
                },
        ),
        Expanded(
          child: InkWell(
            onTap: editable
                ? () => editPlanItem(context, controller, plan, item: task)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      decoration: task.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    [
                      if (task.stage.isNotEmpty) task.stage,
                      dueLabel(task, now),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: FollowFilter.overdue.accepts(task, now)
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (openProject != null)
                    Text(
                      '${p.name} · #${p.id}${p.status == ProjectEntryStatus.archived ? " · 已归档" : ""}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (openProject != null)
          IconButton(
            tooltip: '打开项目 #${p.id}',
            onPressed: openProject,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
      ],
    );
  }
}
