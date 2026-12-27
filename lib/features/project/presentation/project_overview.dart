import 'package:flutter/material.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import '../domain/entities/project_entry.dart';
import '../domain/entities/project_plan.dart';
import 'project_plan_controller.dart';

import 'package:life_log/common/layout/constrained_page.dart';
import 'package:life_log/common/theme/app_motion.dart';
import 'package:life_log/common/widgets/app_card.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry_stats.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/presentation/work_log_editor_launcher.dart';
import 'project_channel_projection.dart';
import 'project_accounting_summary.dart';
import 'project_task_editor.dart';

String _hours(double hours) =>
    hours.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0{1,2}$'), '');

class ProjectOverview extends StatelessWidget {
  final ProjectPlanController controller;
  final List<ProjectEntry> projects;
  final ProjectEntry project;
  final ProjectChannelProjection records;
  final bool partial;
  final VoidCallback stages, ledger, pending, trip, photos, activity;
  final ValueChanged<String?> write;
  final Future<void> Function() refresh;
  const ProjectOverview({
    super.key,
    required this.controller,
    required this.projects,
    required this.project,
    required this.records,
    required this.stages,
    required this.ledger,
    required this.pending,
    required this.trip,
    required this.photos,
    required this.activity,
    required this.write,
    required this.refresh,
    required this.partial,
  });

  Future<void> _choosePhase(
    BuildContext context,
    ProjectPlan plan,
    String stage,
  ) async {
    final token = controller.identity;
    final choice = await showAppBottomSheet<PhaseState>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AppSheetScaffold(
        title: stage,
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan.current != null && plan.current != stage)
              Text('将这一阶段设为进行中时，「${plan.current}」会回到未开始。已完成的阶段保持原状。'),
            for (final status in PhaseState.values)
              ListTile(
                title: Text(status.label),
                selected: status == plan.state(stage),
                leading: Icon(_symbol(status)),
                trailing: status == plan.state(stage)
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(ctx).pop(status),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null || choice == plan.state(stage)) {
      return;
    }
    final failure = await controller.commit(
      project,
      plan.setPhase(stage, choice),
      token,
    );
    if (context.mounted && failure != null) {
      AppFeedback.capture(context).error(failure);
    }
  }

  IconData _symbol(PhaseState state) => switch (state) {
    PhaseState.done => Icons.check_circle_rounded,
    PhaseState.current => Icons.radio_button_checked_rounded,
    PhaseState.waiting => Icons.radio_button_unchecked_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final plan = controller.plan(project);
    final editable = plan.writable && controller.ready && !controller.busy;
    final progress = plan.stages.isEmpty
        ? 0.0
        : plan.finished / plan.stages.length;
    final latest = records.allNotes.isEmpty
        ? null
        : records.allNotes.reduce(
            (a, b) =>
                a.date.isAfter(b.date) ||
                    (a.date == b.date &&
                        (a.createdAt.isAfter(b.createdAt) ||
                            (a.createdAt == b.createdAt && a.id > b.id)))
                ? a
                : b,
          );
    final attendance = controller.attendance(project, projects);
    final extra = attendance.fold<double>(
      0,
      (v, w) => v + (w.overtimeHours ?? 0),
    );
    final totals = projectExpenseTotals(records.allExpenses);
    final due = records.allEvidence.pendingAmountsByCurrency;
    final pendingCount = records.allEvidence
        .where((e) => e.status != EvidenceEntryStatus.reimbursed)
        .length;
    final missing = records.allEvidence
        .where(
          (e) => e.status != EvidenceEntryStatus.reimbursed && e.amount == null,
        )
        .length;
    final done = plan.tasks.where((t) => t.done).toList();
    final previous = plan.phases.keys
        .where((k) => !plan.stages.contains(k))
        .toList();
    Widget taskTile(PlanItem task) => ProjectTaskTile(
      key: ValueKey('task-${task.id}'),
      controller: controller,
      plan: plan,
      task: task,
    );
    const previewCount = 3;
    Widget title(String text, String label, VoidCallback? action) => Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          ),
          onPressed: action,
          child: Text(label, textAlign: TextAlign.end),
        ),
      ],
    );
    Widget card(List<Widget> children) => AppCard(
      radius: AppRadius.md,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    Widget link(IconData icon, String text, String detail, VoidCallback? tap) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          minLeadingWidth: 20,
          horizontalTitleGap: AppSpacing.md,
          leading: Icon(icon, color: colors.primary),
          title: Text(text),
          subtitle: Text(detail),
          trailing: tap == null
              ? null
              : const Icon(Icons.chevron_right_rounded),
          onTap: tap,
        );
    return ConstrainedPage(
      child: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([controller.reload(), refresh()]);
        },
        child: ListView(
          key: PageStorageKey('overview-${project.id}'),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (!controller.ready)
              if (controller.failure)
                TextButton.icon(
                  onPressed: controller.reload,
                  icon: const Icon(Icons.refresh),
                  label: const Text('计划读取失败，点此重试'),
                )
              else
                const LinearProgressIndicator()
            else ...[
              card([
                title(
                  plan.current != null
                      ? '当前 · ${plan.current}'
                      : (plan.stages.isEmpty
                            ? '设置项目阶段'
                            : plan.finished == plan.stages.length
                            ? '阶段全部完成'
                            : '点选阶段设置进度'),
                  MediaQuery.textScalerOf(context).scale(14) > 20
                      ? '管理'
                      : '管理阶段',
                  editable ? stages : null,
                ),
                if (plan.stages.isNotEmpty) ...[
                  Text(
                    '已完成 ${plan.finished} / ${plan.stages.length} 个阶段',
                    style: secondary,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: progress),
                    duration: AppMotion.duration(context, AppMotion.normal),
                    curve: AppMotion.standardDecelerate,
                    builder: (_, v, _) => LinearProgressIndicator(
                      value: v,
                      semanticsLabel: '已完成阶段比例',
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final name in plan.stages)
                        ActionChip(
                          key: ValueKey('phase-$name'),
                          padding: EdgeInsets.zero,
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          avatarBoxConstraints: const BoxConstraints.tightFor(
                            width: 24,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          backgroundColor:
                              plan.state(name) == PhaseState.current
                              ? colors.primaryContainer
                              : colors.surfaceContainerLow,
                          avatar: Icon(
                            _symbol(plan.state(name)),
                            size: 18,
                            color: plan.state(name) == PhaseState.waiting
                                ? colors.onSurfaceVariant
                                : colors.primary,
                          ),
                          label: Semantics(
                            label: '$name，${plan.state(name).label}',
                            excludeSemantics: true,
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          tooltip: '${plan.state(name).label}，更改阶段状态',
                          onPressed: editable
                              ? () => _choosePhase(context, plan, name)
                              : null,
                        ),
                    ],
                  ),
                ] else
                  Text('按你的工作流程添加阶段，完成后手动标记。', style: secondary),
                if (previous.isNotEmpty)
                  Text(
                    '历史阶段 · ${previous.map((k) => "$k（${plan.state(k).label}）").join("、")}',
                    style: secondary,
                  ),
              ]),
              title('最新进展', '补记进展', () => write(plan.current)),
              AppCard(
                onTap: activity,
                radius: AppRadius.md,
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (latest != null) ...[
                      Text(
                        [
                          formatDateYmd(latest.date),
                          if (latest.projectStageName?.isNotEmpty == true)
                            latest.projectStageName!,
                        ].join(' · '),
                        style: secondary,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        latest.content,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.48,
                        ),
                      ),
                    ] else
                      Text(
                        partial ? '部分记录未加载' : '还没有文字进展，点上方补记。',
                        style: secondary,
                      ),
                  ],
                ),
              ),
              title(
                '待办 · ${plan.open.length}',
                '新增待办',
                editable ? () => editPlanItem(context, controller, plan) : null,
              ),
              card([
                if (plan.open.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Text(
                      done.isEmpty ? '记录下一步要做的事' : '当前待办已完成',
                      style: secondary,
                    ),
                  ),
                for (final t in plan.open.take(previewCount)) taskTile(t),
                if (plan.open.length > previewCount)
                  ExpansionTile(
                    key: PageStorageKey('more-tasks-${project.id}'),
                    tilePadding: EdgeInsets.zero,
                    title: Text('其余待办 · ${plan.open.length - previewCount}'),
                    children: [
                      for (final t in plan.open.skip(previewCount)) taskTile(t),
                    ],
                  ),
                if (done.isNotEmpty)
                  ExpansionTile(
                    key: PageStorageKey('completed-tasks-${project.id}'),
                    tilePadding: EdgeInsets.zero,
                    title: Text('已完成待办 · ${done.length}'),
                    children: [for (final t in done) taskTile(t)],
                  ),
              ]),
              title(
                '工时与定员',
                '记录工作',
                editable
                    ? () => openWorkLogEditorSheet(
                        context,
                        selectedDate: DateTime.now(),
                        initialType: WorkLogEntryType.work,
                        initialProject: project,
                        initialProjectStageName: plan.current,
                        onSavedOrDeleted: controller.reload,
                      )
                    : null,
              ),
              card([
                link(
                  Icons.groups_outlined,
                  '项目定员',
                  plan.staff?.staffing == null
                      ? '未设置'
                      : '计划 ${plan.staff!.staffing} 人',
                  editable
                      ? () => editPlanItem(
                          context,
                          controller,
                          plan,
                          staffing: true,
                        )
                      : null,
                ),
                if (controller.workFailure)
                  TextButton(
                    onPressed: controller.reload,
                    child: const Text('工时读取失败，重试'),
                  )
                else
                  ExpansionTile(
                    key: PageStorageKey('attendance-${project.id}'),
                    tilePadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.schedule_rounded,
                      color: colors.primary,
                    ),
                    title: const Text('个人工时'),
                    subtitle: Text(
                      '出勤 ${workDays(attendance)} 天 · 加班 ${_hours(extra)} 小时',
                    ),
                    children: [
                      if (attendance.isEmpty) const Text('仅统计已关联到本项目的工作记录'),
                      for (final w in attendance)
                        ListTile(
                          title: Text(formatDateYmd(w.date)),
                          subtitle: Text(
                            [
                              if (w.projectStageName?.isNotEmpty == true)
                                w.projectStageName!,
                              '加班 ${_hours(w.overtimeHours ?? 0)} 小时',
                            ].join(' · '),
                          ),
                          onTap: editable
                              ? () => openWorkLogEditorSheet(
                                  context,
                                  selectedDate: w.date,
                                  existingEntry: w,
                                  onSavedOrDeleted: controller.reload,
                                )
                              : null,
                        ),
                    ],
                  ),
                link(
                  Icons.luggage_outlined,
                  '项目出差',
                  partial
                      ? '数据未完整加载'
                      : '${workDays(records.allTrips)} 天 · ${records.allTrips.length} 条记录',
                  trip,
                ),
              ]),
              title('项目账目', '查看账目', ledger),
              card([
                link(
                  Icons.payments_outlined,
                  '实际支出',
                  partial
                      ? '数据未完整加载'
                      : totals.isEmpty
                      ? '暂无支出'
                      : formatMoneyTotals(totals, separator: ' · '),
                  ledger,
                ),
                link(
                  Icons.receipt_long_outlined,
                  partial ? '待报销' : '待报销 · $pendingCount 份',
                  partial
                      ? '数据未完整加载'
                      : pendingCount == 0
                      ? '暂无待报销凭证'
                      : [
                          if (due.isNotEmpty)
                            formatMoneyTotals(due, separator: ' · '),
                          if (missing > 0) '$missing 份未填金额',
                        ].join(' · '),
                  pendingCount > 0 ? pending : ledger,
                ),
                Text('支出按币种汇总。凭证与出差垫付单独记录。', style: secondary),
              ]),
              const SizedBox(height: AppSpacing.md),
              card([
                link(
                  Icons.photo_library_outlined,
                  '现场照片',
                  partial ? '数据未完整加载' : '${records.allPhotos.length} 张 · 仅在本机',
                  photos,
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
