import 'package:flutter/material.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';

import 'package:life_log/common/widgets/app_bottom_sheet.dart';

import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import '../domain/entities/project_entry.dart';
import '../domain/entities/project_plan.dart';
import 'project_plan_controller.dart';

import 'package:life_log/common/layout/constrained_page.dart';
import 'package:life_log/common/widgets/app_card.dart';
import 'package:life_log/common/widgets/app_page_route.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'project_cubit.dart';
import 'project_task_editor.dart';

class FollowEntry extends StatelessWidget {
  final ProjectPlanController controller;
  final ProjectCubit projects;
  final ValueChanged<ProjectEntry> open;
  const FollowEntry({
    super.key,
    required this.controller,
    required this.projects,
    required this.open,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (controller.failure) {
      return TextButton.icon(
        onPressed: controller.reload,
        icon: const Icon(Icons.refresh),
        label: const Text('待办读取失败，重试'),
      );
    }
    if (!controller.ready) return const LinearProgressIndicator();
    final all = projects.state.entries
        .expand((p) => controller.plan(p).open)
        .toList();
    final now = DateTime.now();
    final due = all.where((i) => FollowFilter.today.accepts(i, now)).length;
    final lateCount = all
        .where((i) => FollowFilter.overdue.accepts(i, now))
        .length;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () async {
          FocusScope.of(context).unfocus();
          await Navigator.of(context).push<void>(
            appPageRoute<void>(
              context,
              ProjectFollowView(
                controller: controller,
                projects: projects,
                open: open,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Icon(Icons.checklist_rounded, color: colors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '待跟进 ${all.length}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (lateCount > 0)
                        Text(
                          '逾期 $lateCount',
                          style: TextStyle(color: colors.error),
                        ),
                      if (due > 0)
                        Text(
                          '今天 $due',
                          style: TextStyle(color: colors.primary),
                        ),
                      if (all.isEmpty)
                        Text(
                          '查看全部待办',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProjectFollowView extends StatefulWidget {
  final ProjectPlanController controller;
  final ProjectCubit projects;
  final ValueChanged<ProjectEntry> open;
  const ProjectFollowView({
    required this.open,
    super.key,
    required this.controller,
    required this.projects,
  });
  @override
  State<ProjectFollowView> createState() => _ProjectFollowViewState();
}

class _ProjectFollowViewState extends State<ProjectFollowView> {
  FollowFilter filter = FollowFilter.pending;
  String query = '';
  final _search = TextEditingController();
  late final Object original;

  @override
  void initState() {
    super.initState();
    original = widget.controller.identity;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add(List<ProjectEntry> projects) async {
    final available = projects
        .where(
          (p) => !p.isLocalArchive && p.status == ProjectEntryStatus.active,
        )
        .toList();
    final selected = await showAppBottomSheet<ProjectEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) {
        var search = '';
        return StatefulBuilder(
          builder: (c, update) {
            final visible = available
                .where(
                  (p) => '${p.name} #${p.id}'.toLowerCase().contains(
                    search.toLowerCase(),
                  ),
                )
                .toList();
            return AppSheetScaffold(
              title: '选择所属项目',
              scrollable: true,
              child: Column(
                children: [
                  AppTextField(
                    hintText: '按项目名或编号查找',
                    onChanged: (v) => update(() => search = v.trim()),
                  ),
                  if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(AppSpacing.lg),
                      child: Text('没有匹配的进行中项目'),
                    ),
                  for (final p in visible)
                    ListTile(
                      title: Text(p.name),
                      subtitle: Text('#${p.id}'),
                      onTap: () => Navigator.of(c).pop(p),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
    if (!mounted ||
        selected == null ||
        original != widget.controller.identity ||
        !widget.projects.state.entries.contains(selected)) {
      return;
    }
    final saved = await editPlanItem(
      context,
      widget.controller,
      widget.controller.plan(selected),
    );
    if (mounted && saved) {
      _search.clear();
      setState(() {
        filter = FollowFilter.pending;
        query = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ProjectCubit, ProjectState>(
    bloc: widget.projects,
    builder: (context, state) {
      final controller = widget.controller;
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final now = DateTime.now();
          final valid = original == controller.identity;
          final q = query.toLowerCase();
          final all = [
            if (valid)
              for (final p in state.entries)
                for (final item in controller.plan(p).tasks)
                  if (q.isEmpty ||
                      '${p.name} #${p.id} ${item.title} ${item.stage}'
                          .toLowerCase()
                          .contains(q))
                    (p, item),
          ];
          final matches =
              all.where((pair) => filter.accepts(pair.$2, now)).toList()
                ..sort((a, b) => compareTasks(a.$2, b.$2));
          return Scaffold(
            appBar: AppBar(
              title: const Text('跨项目跟进'),
              actions: [
                IconButton(
                  tooltip: '新建跨项目待办',
                  onPressed: valid && controller.ready && !controller.busy
                      ? () => _add(state.entries)
                      : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            body: !valid
                ? const Center(child: Text('账号已变化，请返回项目列表'))
                : controller.failure
                ? Center(
                    child: TextButton(
                      onPressed: controller.reload,
                      child: const Text('暂时无法读取，重试'),
                    ),
                  )
                : !controller.ready
                ? const Center(child: CircularProgressIndicator())
                : SafeArea(
                    child: ConstrainedPage(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                            child: AppTextField(
                              controller: _search,
                              hintText: '搜索项目、阶段或待办',
                              suffixIcon: query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '清除搜索',
                                      onPressed: () {
                                        _search.clear();
                                        setState(() => query = '');
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                              prefixIcon: const Icon(Icons.search),
                              onChanged: (v) =>
                                  setState(() => query = v.trim()),
                            ),
                          ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.sm,
                            ),
                            child: Row(
                              children: [
                                for (final type in FollowFilter.values)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: AppSpacing.sm,
                                    ),
                                    child: ChoiceChip(
                                      label: Text(
                                        '${type.label} ${all.where((p) => type.accepts(p.$2, now)).length}',
                                      ),
                                      selected: filter == type,
                                      onSelected: (_) =>
                                          setState(() => filter = type),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: controller.reload,
                              child: ListView.separated(
                                key: ValueKey((filter, query)),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  28,
                                ),
                                itemCount: matches.isEmpty ? 1 : matches.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppSpacing.sm),
                                itemBuilder: (context, i) {
                                  if (matches.isEmpty) {
                                    return Padding(
                                      padding: const EdgeInsets.all(
                                        AppSpacing.xxl,
                                      ),
                                      child: Text(
                                        query.isNotEmpty
                                            ? '没有匹配的待办'
                                            : '当前范围没有待办',
                                        textAlign: TextAlign.center,
                                      ),
                                    );
                                  }
                                  final (p, t) = matches[i];
                                  return AppCard(
                                    key: ValueKey('follow-${t.id}'),
                                    radius: AppRadius.md,
                                    padding: EdgeInsets.zero,
                                    child: ProjectTaskTile(
                                      controller: controller,
                                      plan: controller.plan(p),
                                      task: t,
                                      openProject: () {
                                        if (original != controller.identity ||
                                            !widget.projects.state.entries
                                                .contains(p)) {
                                          return;
                                        }
                                        FocusScope.of(context).unfocus();
                                        widget.open(p);
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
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
