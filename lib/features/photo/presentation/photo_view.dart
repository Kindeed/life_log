import 'package:life_log/features/project/presentation/project_plan_controller.dart';
import 'package:life_log/features/project/presentation/project_follow_view.dart';
import 'package:life_log/features/project/domain/entities/project_plan.dart';
import 'dart:async';
import 'package:life_log/features/project/application/read_project_activity.dart';
import 'package:life_log/features/project/presentation/project_entry_panel.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/features/photo/presentation/project_directory.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/common/layout/constrained_page.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/common/widgets/app_card.dart';
import 'package:life_log/common/widgets/app_tab_header.dart';
import 'package:life_log/common/widgets/app_page_route.dart';
import 'package:life_log/common/widgets/app_empty_state.dart';
import 'package:life_log/common/widgets/app_loading.dart';
import 'package:life_log/common/widgets/app_load_failure.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry_stats.dart';
import 'package:life_log/features/evidence/presentation/evidence_cubit.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry_stats.dart';
import 'package:life_log/features/expense/presentation/expense_record_cubit.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/project/presentation/project_cubit.dart';
import 'package:life_log/features/project/presentation/project_status_badge.dart';
import 'package:life_log/features/photo/presentation/photo_cubit.dart';
import 'package:life_log/features/photo/presentation/create_project_sheet.dart';
import 'package:life_log/features/project/presentation/project_detail_view.dart';

class PhotoView extends StatefulWidget {
  const PhotoView({super.key});

  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> {
  ProjectPlanController? _plans;
  void _planChanged() {
    if (mounted) setState(() {});
  }

  late final EvidenceCubit evidenceCubit;
  late final ExpenseRecordCubit expenseCubit;
  late final ProjectCubit projectCubit;
  late final PhotoCubit photoCubit;
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    if (serviceLocator.isRegistered<ProjectPlanController>()) {
      _plans = serviceLocator<ProjectPlanController>()
        ..addListener(_planChanged);
    }
    evidenceCubit = serviceLocator<EvidenceCubit>()..start();
    expenseCubit = serviceLocator<ExpenseRecordCubit>()..start();
    projectCubit = serviceLocator<ProjectCubit>()..start();
    photoCubit = serviceLocator<PhotoCubit>()..start();
    _search = TextEditingController(text: photoCubit.state.searchQuery);
    if (serviceLocator.isRegistered<ReadProjectActivity>()) {
      final read = serviceLocator<ReadProjectActivity>();
      _read = read;
      for (final changes in [read.noteChanges, read.tripChanges]) {
        _watches.add(
          changes.listen(
            (_) => _readActivity(),
            onError: (Object error) {
              if (mounted) setState(() => _activityFailed = true);
            },
          ),
        );
      }
      unawaited(_readActivity());
    }
  }

  @override
  void dispose() {
    for (final sub in _watches) {
      unawaited(sub.cancel());
    }
    _plans?.removeListener(_planChanged);
    _plans?.dispose();
    evidenceCubit.close();
    expenseCubit.close();
    projectCubit.close();
    _search.dispose();
    photoCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ConstrainedPage(
              child: AppTabHeader(
                title: '项目',
                eyebrow: _plans == null ? '现场资料与进展' : '进度与跟进',
                action: AppTabAction(
                  label: '创建项目',
                  icon: Icons.create_new_folder_rounded,
                  onPressed: _openCreateProjectSheet,
                ),
              ),
            ),
            Expanded(
              child: BlocBuilder<ProjectCubit, ProjectState>(
                bloc: projectCubit,
                builder: (context, projectState) {
                  return BlocBuilder<PhotoCubit, PhotoState>(
                    bloc: photoCubit,
                    builder: (context, photoState) {
                      return BlocBuilder<EvidenceCubit, EvidenceState>(
                        bloc: evidenceCubit,
                        builder: (context, evidenceState) {
                          return BlocBuilder<
                            ExpenseRecordCubit,
                            ExpenseRecordState
                          >(
                            bloc: expenseCubit,
                            builder: (context, expenseState) {
                              final isLoading =
                                  (photoState.status == PhotoStatus.loading &&
                                      photoState.entries.isEmpty) ||
                                  (projectState.status ==
                                          ProjectReadStatus.loading &&
                                      projectState.entries.isEmpty) ||
                                  (evidenceState.status ==
                                          EvidenceStatus.loading &&
                                      evidenceState.entries.isEmpty) ||
                                  (expenseState.status ==
                                          ExpenseRecordStatus.loading &&
                                      expenseState.entries.isEmpty);
                              final hasFailure =
                                  projectState.failure != null ||
                                  photoState.failure != null ||
                                  evidenceState.failure != null ||
                                  expenseState.failure != null;
                              if (isLoading) {
                                return const AppLoading(label: '正在加载项目');
                              }
                              return _directory(
                                context,
                                projectState,
                                photoState,
                                evidenceState,
                                expenseState,
                                hasFailure,
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  DirectoryOrder _order = DirectoryOrder.activity;
  DirectoryScope _scope = DirectoryScope.all;
  final _watches = <StreamSubscription<void>>[];
  ReadProjectActivity? _read;
  ProjectActivity _activity = const ProjectActivity();
  Object? _identity;
  bool _activityFailed = false;
  int _revision = 0;
  ProjectDirectory? _cache;
  Object? _sources;

  Future<void> _readActivity() async {
    final read = _read;
    if (read == null) return;
    final revision = ++_revision;
    try {
      final token = read.identity;
      final data = await read();
      if (!mounted || _revision != revision || token != read.identity) return;
      setState(() {
        _activity = data;
        _identity = token;
        _activityFailed = false;
      });
    } catch (_) {
      if (mounted && _revision == revision) {
        setState(() {
          _activityFailed = true;
          _activity = const ProjectActivity();
        });
      }
    }
  }

  void _sort(DirectoryOrder order) {
    setState(() => _order = order);
    photoCubit.setSortMode(switch (order) {
      DirectoryOrder.count => PhotoProjectSortMode.count,
      DirectoryOrder.name => PhotoProjectSortMode.name,
      _ => PhotoProjectSortMode.recent,
    });
  }

  void _clear() {
    _search.clear();
    photoCubit.updateSearch('');
    setState(() => _scope = DirectoryScope.all);
  }

  Widget _directory(
    BuildContext context,
    ProjectState projects,
    PhotoState photos,
    EvidenceState evidence,
    ExpenseRecordState costs,
    bool hasFailure,
  ) {
    final activity = _read?.identity == _identity
        ? _activity
        : const ProjectActivity();
    final sources = (
      projects.entries,
      photos.entries,
      evidence.entries,
      costs.entries,
      activity,
    );
    if (_sources != sources) {
      _cache = ProjectDirectory(
        projects: projects.entries,
        photos: photos.entries,
        expenses: costs.entries,
        evidence: evidence.entries,
        activity: activity,
      );
      _sources = sources;
    }
    final directory = _cache!;
    final result = directory.query(photos.searchQuery, _scope, _order);
    final error = hasFailure || _activityFailed;
    final filtered =
        photos.searchQuery.isNotEmpty || _scope != DirectoryScope.all;
    if (directory.rows.isEmpty && error) {
      return AppLoadFailure(
        message: '暂时无法读取项目，请重试。',
        onRetry: _reloadProjectOverview,
      );
    }
    Widget summary() => AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            formatMoneyTotals(
              costs.entries.totalAmountsByCurrency,
              separator: '\n',
            ),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            '${projects.entries.length} 个项目 · ${photos.totalPhotoCount} 张照片 · 不随筛选变化',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          const Text('可搜索项目名、阶段或 #编号。最近活动按业务日期排列，最近录入按新增时间排列，缺失时使用业务日期。'),
        ],
      ),
    );
    Future<void> showSpending() => showAppBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          AppSheetScaffold(title: '全部支出汇总', scrollable: true, child: summary()),
    );
    return RefreshIndicator(
      onRefresh: _refreshProjectOverview,
      child: CustomScrollView(
        key: const PageStorageKey('project-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (error)
            SliverToBoxAdapter(
              child: ConstrainedPage(
                child: AppLoadFailure(
                  compact: true,
                  message: '部分数据未能刷新，项目汇总可能不完整。',
                  onRetry: _reloadProjectOverview,
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: ConstrainedPage(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_plans != null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: FollowEntry(
                              controller: _plans!,
                              projects: projectCubit,
                              open: (p) =>
                                  _openProjectGallery(p.name, createdId: p.id),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: '全部支出汇总',
                            icon: const Icon(Icons.pie_chart_outline_rounded),
                            onPressed: showSpending,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    AppTextField(
                      controller: _search,
                      hintText: _plans == null ? '搜索项目' : '搜索项目名、阶段或编号',
                      onChanged: photoCubit.updateSearch,
                      textInputAction: TextInputAction.search,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: photos.searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除搜索',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                photoCubit.updateSearch('');
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _Menu<DirectoryScope>(
                            title: '项目范围',
                            icon: Icons.tune_rounded,
                            value: _scope,
                            values: DirectoryScope.values,
                            label: (v) => v.label,
                            onChanged: (scope) =>
                                setState(() => _scope = scope),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Menu<DirectoryOrder>(
                            title: '排序依据',
                            icon: Icons.sort_rounded,
                            value: _order,
                            values: DirectoryOrder.values,
                            label: (v) => v.label,
                            onChanged: _sort,
                          ),
                        ),
                      ],
                    ),
                    if (_plans != null && filtered)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '匹配 ${result.length} / ${directory.rows.length} 项',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (_plans == null)
                      ExpansionTile(
                        key: const PageStorageKey('project-spending-summary'),
                        tilePadding: EdgeInsets.zero,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        dense: true,
                        title: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ProjectModeTransition(
                              child: Text(
                                '匹配 ${result.length} / ${directory.rows.length} 项',
                                key: ValueKey(result.length),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            Text(
                              '全部支出汇总',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ],
                        ),
                        children: [summary(), const SizedBox(height: 12)],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (result.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (directory.rows.isEmpty)
                      const AppEmptyState(
                        icon: Icons.folder_open_rounded,
                        title: '还没有项目',
                        message: '使用上方「创建项目」建立项目，再添加照片和凭证。',
                      )
                    else ...[
                      const Text('没有匹配的项目'),
                      TextButton(
                        onPressed: _clear,
                        child: const Text('清除搜索和筛选'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              sliver: SliverList.separated(
                itemCount: result.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final row = result[index];
                  return ConstrainedPage(
                    child: _ProjectCard(
                      key: ValueKey(
                        'project-card-${row.project?.id ?? '${row.ambiguous}:${row.name}'}',
                      ),
                      row: row,
                      plan: row.project != null && _plans?.ready == true
                          ? _plans!.plan(row.project!)
                          : null,
                      order: _order,
                      onOpen: (pending) {
                        FocusScope.of(context).unfocus();
                        if (row.ambiguous) {
                          _review(row);
                          return;
                        }
                        _openProjectGallery(
                          row.name,
                          createdId: row.project?.id,
                          openPending: pending,
                        );
                      },
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _review(DirectoryRow row) {
    final events = row.review.toList()..sort((a, b) => b.compare(a));
    showAppBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AppSheetScaffold(
        title: '核对历史记录',
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProjectContextBar(
              label: row.name,
              icon: Icons.link_off_rounded,
              detail: '关联编号失效或存在同名项目。以下资料仅供查看，未分配给任一项目。',
            ),
            for (final e in events)
              ListTile(
                title: Text('${e.type} · ${e.detail}'),
                subtitle: Text('${formatDateYmd(e.date)} · #${e.id}'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshProjectOverview() async {
    await Future.wait([
      if (_plans != null) _plans!.reload(),
      _readActivity(),
      photoCubit.loadEntries(),
      projectCubit.loadEntries(),
      evidenceCubit.loadEntries(),
      expenseCubit.loadEntries(),
    ]);
  }

  void _reloadProjectOverview() {
    unawaited(_plans?.reload());
    unawaited(_readActivity());
    photoCubit.loadEntries();
    projectCubit.loadEntries();
    evidenceCubit.loadEntries();
    expenseCubit.loadEntries();
  }

  void _openCreateProjectSheet() {
    showCreateProjectSheet(
      context,
      existing: () => projectCubit.state.entries,
      onCreated: (project) => _enterCreated(project, false),
      onAddFirst: (project) => _enterCreated(project, true),
    );
  }

  Future<void> _enterCreated(ProjectEntry project, bool addFirst) async {
    await Future.wait([
      photoCubit.loadEntries(),
      projectCubit.loadEntries(),
      evidenceCubit.loadEntries(),
      expenseCubit.loadEntries(),
    ]);
    if (!mounted) return;
    await _openProjectGallery(
      project.name,
      createdId: project.id,
      addFirst: addFirst,
    );
  }

  Future<void> _openProjectGallery(
    String projectName, {
    int? createdId,
    bool addFirst = false,
    bool openPending = false,
  }) {
    return Navigator.of(context).push<void>(
      appPageRoute<void>(
        context,
        ProjectDetailView(
          projectName: projectName,
          projectId:
              createdId ?? projectCubit.state.entryNamed(projectName)?.id,
          addFirst: addFirst,
          openPending: openPending,
          projectCubit: projectCubit,
          photoCubit: photoCubit,
          evidenceCubit: evidenceCubit,
          expenseCubit: expenseCubit,
        ),
      ),
    );
  }
}

class _Menu<T> extends StatelessWidget {
  final String title;
  final IconData icon;
  final T value;
  final List<T> values;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  const _Menu({
    required this.title,
    required this.icon,
    required this.value,
    required this.values,
    required this.label,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<T>(
        tooltip: title,
        initialValue: value,
        onSelected: onChanged,
        position: PopupMenuPosition.under,
        popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        itemBuilder: (_) => [
          for (final option in values)
            CheckedPopupMenuItem<T>(
              value: option,
              checked: option == value,
              child: Text(label(option)),
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (MediaQuery.textScalerOf(context).scale(14) < 20) ...[
                  Icon(icon, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: ProjectModeTransition(
                    child: Text(
                      label(value),
                      key: ValueKey(value),
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                ),
                const Icon(Icons.expand_more_rounded, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final ProjectPlan? plan;
  final DirectoryRow row;
  final DirectoryOrder order;
  final ValueChanged<bool> onOpen;
  const _ProjectCard({
    super.key,
    this.plan,
    required this.row,
    required this.order,
    required this.onOpen,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = row.project;
    final stages =
        p?.stageNames
            .map((name) => name.trim().toLowerCase())
            .where((n) => n.isNotEmpty)
            .toSet()
            .length ??
        0;
    final summary = row.preview(order);
    final activePlan = plan;
    final compact = MediaQuery.textScalerOf(context).scale(14) < 20;
    final showStage =
        activePlan == null ||
        activePlan.current != null ||
        activePlan.finished > 0;
    final next = activePlan?.open.firstOrNull;
    final stageLabel =
        activePlan?.current ??
        (activePlan != null && activePlan.finished > 0
            ? '已完成 ${activePlan.finished}/$stages'
            : stages == 0
            ? '阶段未设置'
            : '已设 $stages 个阶段');

    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final cover = p?.localCoverPath ?? p?.coverImagePath ?? row.cover?.filePath;
    final date = row.time(order);
    final folder = Icon(
      row.ambiguous
          ? Icons.link_off_rounded
          : p?.status == ProjectEntryStatus.archived
          ? Icons.archive_outlined
          : Icons.folder_outlined,
      color: colors.onSecondaryContainer,
    );
    final due = row.evidence.pendingAmountsByCurrency;
    final totals = row.expenses.totalAmountsByCurrency;
    final details = [
      if (row.photos.isNotEmpty) '${row.photos.length} 张照片',
      if (row.evidence.isNotEmpty) '${row.evidence.length} 份凭证',
      if (row.expenses.isNotEmpty) '${row.expenses.length} 笔支出',
    ];
    return AppCard(
      onTap: () => onOpen(false),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      radius: AppRadius.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: ColoredBox(
                  color: colors.secondaryContainer,
                  child: SizedBox.square(
                    dimension: 48,
                    child: cover == null
                        ? folder
                        : Image.file(
                            File(cover),
                            cacheWidth:
                                (48 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            frameBuilder: (_, child, frame, _) =>
                                frame == null ? folder : child,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => folder,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (p != null) ...[
                          Text('#${p.id}', style: secondary),
                          ProjectStatusBadge(status: p.status),
                          if (compact && showStage)
                            Text(stageLabel, style: secondary),
                        ] else
                          Text(
                            row.ambiguous ? '归属待核对 · 只读' : '历史资料',
                            style: secondary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
          const SizedBox(height: 4),
          if (summary != null)
            Text(
              '${summary.noteStage?.trim().isNotEmpty == true ? summary.noteStage!.trim() : summary.type} · ${summary.detail}',
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            )
          else if (next != null && row.latest == null)
            Text(
              '下一步 · ${next.title}',
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            )
          else
            Text(row.latest == null ? '暂无记录' : '暂无照片', style: secondary),
          if (date != null ||
              (details.isNotEmpty && activePlan == null) ||
              activePlan?.open.isNotEmpty == true ||
              (!compact && p != null && showStage))
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (date != null)
                  Text(
                    '${order == DirectoryOrder.entered
                        ? '录入'
                        : summary?.type == '照片'
                        ? '最近照片'
                        : '活动'} ${formatDateYmd(date)}',
                    style: secondary,
                  ),
                if (!compact && p != null && showStage)
                  Text(stageLabel, style: secondary),
                if (activePlan != null && activePlan.open.isNotEmpty)
                  Text(
                    '${activePlan.open.length} 项待办',
                    style: secondary?.copyWith(color: colors.primary),
                  )
                else if (details.isNotEmpty && activePlan == null)
                  Text(details.join(' · '), style: secondary),
              ],
            ),
          if ((totals.isNotEmpty && activePlan == null) || row.pending > 0) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (row.pending > 0)
                  TextButton(
                    key: ValueKey('pending-${p?.id ?? row.name}'),
                    onPressed: () => onOpen(true),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: colors.primaryContainer,
                      foregroundColor: colors.onPrimaryContainer,
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(
                      [
                        if (due.isNotEmpty)
                          '待报销 ${formatMoneyTotals(due, separator: ' · ')}',
                        if (due.isEmpty) '待报销 ${row.pending} 份',
                        if (row.missingAmount > 0) '${row.missingAmount} 份未填金额',
                      ].join(' · '),
                    ),
                  ),
                if (activePlan == null &&
                    (!compact || row.pending == 0 || totals.length > 1))
                  for (final e in totals.entries)
                    Text(
                      '支出 ${formatMoney(e.value, currency: e.key)}',
                      style: secondary,
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
