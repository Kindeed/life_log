import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/common/theme/app_motion.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/theme/app_status_colors.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/utils/date_utils.dart';
import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_date_picker.dart';
import 'package:life_log/common/widgets/app_feedback.dart';
import 'package:life_log/common/widgets/app_form_feedback.dart';
import 'package:life_log/common/widgets/app_pill.dart';
import 'package:life_log/common/widgets/app_press_feedback.dart';
import 'package:life_log/common/widgets/app_safe_bottom_bar.dart';
import 'package:life_log/common/widgets/app_section_header.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/common/widgets/app_unsaved_changes_guard.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/features/project/application/load_project_entries.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/work_log/application/delete_work_log_entry.dart';
import 'package:life_log/features/work_log/application/load_work_log_month.dart';
import 'package:life_log/features/work_log/application/save_work_log_entry.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/presentation/widgets/work_log_selection_sheet.dart';
import 'package:life_log/features/work_log/presentation/work_log_dialogs.dart';
import 'package:life_log/features/work_log/presentation/work_log_editor_cubit.dart';

class AddLogSheet extends StatefulWidget {
  final DateTime selectedDate;
  final WorkLogEntry? existingEntry;
  final bool existingAlreadyDirty;
  final List<WorkLogEntry> dayEntries;
  final WorkLogEntryType? initialType;
  final ProjectEntry? initialProject;
  final String? initialProjectStageName;
  final bool asPage;
  final Future<void> Function()? onSavedOrDeleted;

  const AddLogSheet({
    super.key,
    required this.selectedDate,
    this.existingEntry,
    this.existingAlreadyDirty = false,
    this.dayEntries = const <WorkLogEntry>[],
    this.initialType,
    this.initialProject,
    this.initialProjectStageName,
    this.asPage = false,
    this.onSavedOrDeleted,
  });

  @override
  State<AddLogSheet> createState() => _AddLogSheetState();
}

class _AddLogSheetState extends State<AddLogSheet> {
  late final WorkLogEditorCubit _editorCubit;
  late final WorkLogEditorState _initialDraft;
  late Future<_ProjectChoices> _projectChoicesFuture;
  bool _loadingDateEntries = false;

  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocusNode = FocusNode();
  final TextEditingController _overtimeController = TextEditingController();
  final FocusNode _overtimeFocusNode = FocusNode();
  final TextEditingController _tripCityController = TextEditingController();
  final FocusNode _tripCityFocusNode = FocusNode();
  final TextEditingController _expenseController = TextEditingController();
  final FocusNode _expenseFocusNode = FocusNode();
  final TextEditingController _customLeaveController = TextEditingController();
  final FocusNode _customLeaveFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _editorCubit = WorkLogEditorCubit(
      saveEntry: serviceLocator<SaveWorkLogEntry>(),
      deleteEntry: serviceLocator<DeleteWorkLogEntry>(),
      selectedDate: widget.selectedDate,
      existingEntry: widget.existingEntry,
      existingAlreadyDirty: widget.existingAlreadyDirty,
      initialType: widget.initialType,
      initialProject: widget.initialProject,
      initialProjectStageName: widget.initialProjectStageName,
      dayEntries: widget.dayEntries,
    );
    _projectChoicesFuture = _loadProjectChoices();

    final editorState = _editorCubit.state;
    _initialDraft = editorState;
    _noteController.text = editorState.note;
    _overtimeController.text = editorState.overtimeHours > 0
        ? _formatOvertime(editorState.overtimeHours)
        : '';
    _tripCityController.text = editorState.tripLocation;
    _expenseController.text = editorState.expenseText;
    _customLeaveController.text = editorState.customLeave;
  }

  @override
  void dispose() {
    _editorCubit.close();
    for (final node in _textFocusNodes) {
      node.dispose();
    }
    _noteController.dispose();
    _overtimeController.dispose();
    _tripCityController.dispose();
    _customLeaveController.dispose();
    _expenseController.dispose();
    super.dispose();
  }

  List<FocusNode> get _textFocusNodes => [
    _noteFocusNode,
    _overtimeFocusNode,
    _tripCityFocusNode,
    _expenseFocusNode,
    _customLeaveFocusNode,
  ];

  bool get _busy {
    final status = _editorCubit.state.status;
    return status == WorkLogEditorStatus.submitting ||
        status == WorkLogEditorStatus.deleting ||
        status == WorkLogEditorStatus.saved ||
        status == WorkLogEditorStatus.deleted;
  }

  Future<_ProjectChoices> _loadProjectChoices() async {
    if (!serviceLocator.isRegistered<LoadProjectEntries>()) {
      return const _ProjectChoices();
    }
    try {
      final result = await serviceLocator<LoadProjectEntries>().call();
      final failure = result.failureOrNull;
      if (failure != null) {
        return _ProjectChoices(errorMessage: failure.message);
      }
      return _ProjectChoices(
        entries: List<ProjectEntry>.unmodifiable(
          result.valueOrNull ?? const <ProjectEntry>[],
        ),
      );
    } catch (error) {
      return _ProjectChoices(errorMessage: error.toString());
    }
  }

  Future<_DayEntriesResult> _loadEntriesForDate(DateTime date) async {
    if (!serviceLocator.isRegistered<LoadWorkLogMonth>()) {
      return const _DayEntriesResult();
    }
    try {
      final result = await serviceLocator<LoadWorkLogMonth>().call(date);
      final failure = result.failureOrNull;
      if (failure != null) {
        return _DayEntriesResult(errorMessage: failure.message);
      }
      return _DayEntriesResult(
        entries:
            result.valueOrNull?.entriesByDay[dateOnlyLocal(date)] ??
            const <WorkLogEntry>[],
      );
    } catch (error) {
      return _DayEntriesResult(errorMessage: error.toString());
    }
  }

  void _retryProjects() {
    if (_busy) return;
    setState(() => _projectChoicesFuture = _loadProjectChoices());
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.86;

    return Semantics(
      key: const ValueKey('work-log-editor-semantics'),
      container: true,
      explicitChildNodes: true,
      label: '工时记录编辑器',
      child: BlocProvider.value(
        value: _editorCubit,
        child: BlocListener<WorkLogEditorCubit, WorkLogEditorState>(
          listenWhen: (previous, current) =>
              previous.status != current.status ||
              previous.failure != current.failure,
          listener: (context, editorState) {
            unawaited(_handleEditorState(context, editorState));
          },
          child: BlocBuilder<WorkLogEditorCubit, WorkLogEditorState>(
            builder: (context, editorState) {
              final isCommitted =
                  editorState.status == WorkLogEditorStatus.saved ||
                  editorState.status == WorkLogEditorStatus.deleted;
              final isBusy =
                  editorState.status == WorkLogEditorStatus.submitting ||
                  editorState.status == WorkLogEditorStatus.deleting;
              final title = widget.existingEntry != null
                  ? '修改记录'
                  : editorState.type == WorkLogEntryType.businessTrip
                  ? '记录出差'
                  : '记录一下';
              return AppUnsavedChangesGuard(
                hasChanges:
                    !isCommitted &&
                    editorState.copyWith(
                          status: WorkLogEditorStatus.editing,
                          clearFailure: true,
                        ) !=
                        _initialDraft,
                busy: isBusy || _loadingDateEntries,
                child: AbsorbPointer(
                  absorbing: isBusy || _loadingDateEntries,
                  child: AppSheetScaffold(
                    presentation: widget.asPage
                        ? AppSheetPresentation.page
                        : AppSheetPresentation.sheet,
                    height: widget.asPage ? null : sheetHeight,
                    title: title,
                    padding: EdgeInsets.zero,
                    hideBottomBarWhenKeyboardVisible: false,
                    bottomBar: AppSafeBottomBar(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xl,
                        AppSpacing.sm,
                        AppSpacing.xl,
                        AppSpacing.lg,
                      ),
                      child: _buildSaveActions(editorState),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xl,
                          ),
                          child: _buildTypeSelector(editorState),
                        ),
                        if (_loadingDateEntries)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpacing.xl,
                              AppSpacing.sm,
                              AppSpacing.xl,
                              0,
                            ),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        Expanded(
                          child: SingleChildScrollView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.xl,
                              AppSpacing.lg,
                              AppSpacing.xl,
                              AppSpacing.xl,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildContextTransition(editorState),
                                const SizedBox(height: AppSpacing.md),
                                _buildDateField(editorState),
                                if (editorState.hasStatusConflict ||
                                    editorState.hasLegacyMultipleStatuses) ...[
                                  const SizedBox(height: AppSpacing.md),
                                  _buildStatusNotice(editorState),
                                ],
                                const SizedBox(height: AppSpacing.lg),
                                _animateTypeFormSize(
                                  AnimatedSwitcher(
                                    key: const ValueKey(
                                      'work-log-type-transition',
                                    ),
                                    duration: AppMotion.duration(
                                      context,
                                      AppMotion.fast,
                                    ),
                                    switchInCurve: AppMotion.standardDecelerate,
                                    layoutBuilder: (current, previous) =>
                                        current ?? const SizedBox.shrink(),
                                    child: KeyedSubtree(
                                      key: ValueKey(editorState.type),
                                      child: switch (editorState.type) {
                                        WorkLogEntryType.work => _buildWorkForm(
                                          editorState,
                                        ),
                                        WorkLogEntryType.businessTrip =>
                                          _buildTripForm(editorState),
                                        WorkLogEntryType.leave =>
                                          _buildLeaveForm(editorState),
                                        WorkLogEntryType.rest =>
                                          _buildRestForm(),
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                                const AppSectionHeader(title: '备注'),
                                const SizedBox(height: AppSpacing.sm),
                                AppTextField(
                                  controller: _noteController,
                                  focusNode: _noteFocusNode,
                                  hintText: '备注 (可选)...',
                                  maxLines: 3,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  onChanged: _editorCubit.changeNote,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _animateTypeFormSize(Widget child) {
    // A zero-duration AnimatedSize can re-dirty its own layout in Flutter
    // 3.38.5. Reduced motion needs no size controller or intermediate frame.
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: AppMotion.duration(context, AppMotion.fast),
      curve: AppMotion.standardDecelerate,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget _buildTypeSelector(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: semantic.mutedSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: semantic.border.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.65 : 0.8,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoRows = textScale > 1.3 || constraints.maxWidth < 260;
          final items = [
            _buildTypeItem(editorState, '工作', WorkLogEntryType.work),
            _buildTypeItem(editorState, '出差', WorkLogEntryType.businessTrip),
            _buildTypeItem(editorState, '请假', WorkLogEntryType.leave),
            _buildTypeItem(editorState, '休息', WorkLogEntryType.rest),
          ];
          if (twoRows) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    items[0],
                    const SizedBox(width: AppSpacing.xs),
                    items[1],
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    items[2],
                    const SizedBox(width: AppSpacing.xs),
                    items[3],
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              items[0],
              const SizedBox(width: AppSpacing.xs),
              items[1],
              const SizedBox(width: AppSpacing.xs),
              items[2],
              const SizedBox(width: AppSpacing.xs),
              items[3],
            ],
          );
        },
      ),
    );
  }

  Widget _buildTypeItem(
    WorkLogEditorState editorState,
    String label,
    WorkLogEntryType type,
  ) {
    final theme = Theme.of(context);
    final isSelected = editorState.type == type;
    return Expanded(
      child: Semantics(
        key: ValueKey('work-log-type-${type.name}'),
        button: true,
        selected: isSelected,
        label: '$label${isSelected ? '，已选择' : ''}',
        excludeSemantics: true,
        child: AppPressFeedback(
          child: InkWell(
            onTap: () => _editorCubit.changeType(type),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: AnimatedContainer(
              duration: AppMotion.duration(context, AppMotion.fast),
              curve: AppMotion.standardDecelerate,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? theme.colorScheme.primaryContainer
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContextTransition(WorkLogEditorState editorState) {
    final projectName = editorState.projectName.trim();
    final stageName = editorState.projectStageName.trim();
    final isTrip = editorState.type == WorkLogEntryType.businessTrip;
    final isProjectTrip =
        (isTrip || editorState.type == WorkLogEntryType.work) &&
        projectName.isNotEmpty;
    final theme = Theme.of(context);

    late final IconData icon;
    late final String title;
    late final String detail;
    late final Color container;
    late final Color foreground;

    if (isProjectTrip) {
      icon = Icons.business_center_outlined;
      title = isTrip ? '项目出差' : '项目工时';
      final stageText = stageName.isEmpty ? '未分阶段' : '阶段 $stageName';
      final entryText =
          widget.initialProject != null && widget.existingEntry == null
          ? '从项目进入'
          : '保留项目归属';
      detail = '$projectName · $stageText · $entryText';
      container = theme.colorScheme.primaryContainer;
      foreground = theme.colorScheme.onPrimaryContainer;
    } else if (isTrip) {
      icon = Icons.luggage_outlined;
      title = '日常出差';
      detail = '不关联项目 · 仅记录当天状态';
      container = theme.colorScheme.surfaceContainerHigh;
      foreground = theme.colorScheme.onSurface;
    } else {
      icon = Icons.schedule_outlined;
      title = '日常工时';
      final projectCleared =
          widget.initialProject != null &&
          widget.existingEntry == null &&
          (widget.initialType == WorkLogEntryType.businessTrip ||
              widget.initialType == WorkLogEntryType.work);
      detail = projectCleared
          ? '项目上下文已清除 · 保存为日常${editorState.type.label}'
          : '保存为${editorState.type.label} · 不进入项目动态';
      container = theme.colorScheme.surfaceContainerHigh;
      foreground = theme.colorScheme.onSurface;
    }

    return AnimatedSwitcher(
      duration: AppMotion.duration(context, AppMotion.normal),
      reverseDuration: AppMotion.duration(context, AppMotion.fast),
      switchInCurve: AppMotion.standardDecelerate,
      layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
      child: _ContextPanel(
        key: ValueKey(
          '$isProjectTrip-$projectName-$stageName-${editorState.type}',
        ),
        icon: icon,
        title: title,
        detail: detail,
        container: container,
        foreground: foreground,
      ),
    );
  }

  Widget _buildDateField(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final date = editorState.selectedDate;
    final today = dateOnlyLocal(DateTime.now());
    final isToday = date == today;
    final isBackfill = date.isBefore(today);
    final badgeLabel = isToday
        ? '今天'
        : isBackfill
        ? '补录'
        : '计划';
    final badgeColor = isBackfill
        ? semantic.warning
        : theme.colorScheme.primary;

    return _EditorValueTile(
      key: const ValueKey('work-log-date-field'),
      icon: Icons.event_outlined,
      label: '记录日期',
      value: formatDateYmd(date),
      badge: AppPill(
        label: badgeLabel,
        icon: isBackfill
            ? Icons.history_rounded
            : isToday
            ? Icons.today_rounded
            : Icons.schedule_rounded,
        color: badgeColor,
      ),
      onTap: _busy || _loadingDateEntries ? null : _chooseDate,
    );
  }

  Widget _buildStatusNotice(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    final conflict = editorState.hasStatusConflict;
    final types = conflict
        ? editorState.conflictingTypes
        : editorState.otherSameDayEntries
              .map((entry) => entry.type)
              .where((type) => type != editorState.type)
              .toSet()
              .toList(growable: false);
    final labels = types.map((type) => type.label).join('、');
    final colors = AppStatusColors.fromTint(
      theme,
      conflict ? theme.colorScheme.error : theme.semanticColors.warning,
    );
    final title = conflict ? '这一天已有$labels记录' : '保留历史多条记录';
    final detail = conflict
        ? (editorState.existingEntry == null
              ? '每天只能保留一种状态。请改选相同类型，或取消后编辑当天已有记录。'
              : '每天只能保留一种状态。保存不会自动删除或合并当天其他记录，请保留原状态或先处理已有记录。')
        : '当天另有$labels记录。保存只更新当前这条，不会删除或合并其他记录。';

    return Semantics(
      liveRegion: conflict,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.container,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.foreground.withValues(alpha: 0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              conflict
                  ? Icons.error_outline_rounded
                  : Icons.history_toggle_off_rounded,
              color: colors.foreground,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.foreground,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkForm(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final twoRows = textScale > 1.3;
    final presets = [0.0, 1.0, 2.0, 4.0];
    Widget preset(double value) => Expanded(
      child: _OvertimeOption(
        value: value,
        selected: editorState.overtimeHours == value,
        onTap: () => _selectOvertime(value),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeader(title: '加班时长'),
        const SizedBox(height: AppSpacing.sm),
        if (twoRows) ...[
          Row(
            children: [
              preset(presets[0]),
              const SizedBox(width: AppSpacing.sm),
              preset(presets[1]),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              preset(presets[2]),
              const SizedBox(width: AppSpacing.sm),
              preset(presets[3]),
            ],
          ),
        ] else
          Row(
            children: [
              preset(presets[0]),
              const SizedBox(width: AppSpacing.sm),
              preset(presets[1]),
              const SizedBox(width: AppSpacing.sm),
              preset(presets[2]),
              const SizedBox(width: AppSpacing.sm),
              preset(presets[3]),
            ],
          ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _overtimeController,
          focusNode: _overtimeFocusNode,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          prefixIcon: Icon(
            Icons.access_time,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          hintText: '自定义时长 (小时)',
          onChanged: (value) =>
              _editorCubit.changeOvertime(double.tryParse(value) ?? 0.0),
        ),
        const SizedBox(height: AppSpacing.md),
        _projectSelector(editorState),
      ],
    );
  }

  void _selectOvertime(double value) {
    _overtimeController.text = value > 0 ? _formatOvertime(value) : '';
    _editorCubit.changeOvertime(value);
  }

  Widget _projectSelector(WorkLogEditorState editorState) =>
      FutureBuilder<_ProjectChoices>(
        future: _projectChoicesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _EditorValueTile(
              icon: Icons.folder_outlined,
              label: '关联项目',
              value: '正在读取项目…',
              trailing: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          final choices = snapshot.data ?? const _ProjectChoices();
          final loadFailed = choices.errorMessage != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildProjectField(
                editorState,
                choices.entries,
                loadFailed: loadFailed,
              ),
              if (loadFailed)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _retryProjects,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('项目读取失败，重试'),
                  ),
                ),
              if (editorState.projectName.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                _buildStageField(editorState, choices.entries),
              ],
            ],
          );
        },
      );

  Widget _buildTripForm(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeader(title: '行程'),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          controller: _tripCityController,
          focusNode: _tripCityFocusNode,
          labelText: '目的地',
          hintText: '城市/地点',
          textInputAction: TextInputAction.next,
          prefixIcon: Icon(
            Icons.location_on_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          onChanged: _editorCubit.changeTripLocation,
        ),
        const SizedBox(height: AppSpacing.md),
        _buildTransportField(editorState),
        const SizedBox(height: AppSpacing.xl),
        const AppSectionHeader(title: '项目归属'),
        const SizedBox(height: AppSpacing.sm),
        _projectSelector(editorState),
        const SizedBox(height: AppSpacing.xl),
        const AppSectionHeader(title: '费用与报销'),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          controller: _expenseController,
          focusNode: _expenseFocusNode,
          labelText: '垫付金额',
          hintText: '垫付金额 (¥)',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          prefixIcon: Icon(
            Icons.payments_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          onChanged: _editorCubit.changeExpenseText,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '选填，仅保留原始金额',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _buildReimbursementSwitch(editorState),
      ],
    );
  }

  Widget _buildTransportField(WorkLogEditorState editorState) {
    return _EditorValueTile(
      key: const ValueKey('work-log-transport-field'),
      icon: _transportIcon(editorState.transport),
      label: '交通方式',
      value: editorState.transport,
      onTap: _busy ? null : () => _chooseTransport(editorState.transport),
    );
  }

  Future<void> _chooseTransport(String selected) async {
    const values = <(String, IconData)>[
      ('飞机', Icons.flight_rounded),
      ('高铁', Icons.train_rounded),
      ('火车', Icons.directions_railway_rounded),
      ('打车', Icons.local_taxi_rounded),
      ('自驾', Icons.directions_car_rounded),
    ];
    final picked = await showWorkLogOptionSheet<String>(
      context: context,
      title: '选择交通方式',
      options: [
        for (final item in values)
          WorkLogSheetOption<String>(
            value: item.$1,
            label: item.$1,
            icon: item.$2,
            selected: item.$1 == selected,
          ),
      ],
    );
    if (picked != null && mounted) {
      _editorCubit.changeTransport(picked);
    }
  }

  Widget _buildProjectField(
    WorkLogEditorState editorState,
    List<ProjectEntry> projects, {
    bool loadFailed = false,
  }) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final projectName = editorState.projectName.trim();
    final matched = _findProject(projects, editorState);
    final isLegacy = projectName.isNotEmpty && matched == null;
    final supporting = loadFailed
        ? (projectName.isEmpty ? '项目读取失败，请重试' : '项目读取失败，仍保留当前归属')
        : projectName.isEmpty
        ? editorState.type == WorkLogEntryType.businessTrip
              ? '仅记录日常出差，不计入项目动态'
              : '仅记录日常工作，不计入项目出勤'
        : matched != null
        ? '#${matched.id} · ${matched.isLocalArchive ? '本地归档' : matched.status.label}${matched.stageNames.isEmpty ? '' : ' · ${matched.stageNames.length} 个阶段'}'
        : '历史关联 · 保留原项目归属';
    final badge = matched == null
        ? null
        : AppPill(
            label: matched.isLocalArchive ? '本地归档' : matched.status.label,
            color: matched.status == ProjectEntryStatus.active
                ? semantic.success
                : semantic.warning,
          );

    return _EditorValueTile(
      key: const ValueKey('work-log-project-field'),
      icon: projectName.isEmpty
          ? Icons.link_off_rounded
          : isLegacy
          ? Icons.history_rounded
          : Icons.folder_outlined,
      label: '关联项目',
      value: projectName.isEmpty ? '无关联项目' : projectName,
      supporting: supporting,
      badge: badge,
      onTap: _busy || loadFailed
          ? null
          : () => _chooseProject(editorState, projects),
    );
  }

  Widget _buildStageField(
    WorkLogEditorState editorState,
    List<ProjectEntry> projects,
  ) {
    final projectName = editorState.projectName.trim();
    if (projectName.isEmpty) return const SizedBox.shrink();
    final matched = _findProject(projects, editorState);
    final stageNames = matched?.stageNames ?? const <String>[];
    final current = editorState.projectStageName.trim();
    if (stageNames.isEmpty && current.isEmpty) {
      return const SizedBox.shrink();
    }
    final isLegacyStage = current.isNotEmpty && !stageNames.contains(current);

    return _EditorValueTile(
      key: const ValueKey('work-log-project-stage-field'),
      icon: Icons.account_tree_outlined,
      label: '项目阶段',
      value: current.isEmpty ? '未分阶段' : current,
      supporting: isLegacyStage
          ? '历史阶段 · 保留原归属'
          : stageNames.isEmpty
          ? '该项目尚未设置阶段'
          : '选择本条记录所属的项目阶段',
      onTap: _busy ? null : () => _chooseStage(editorState, matched),
    );
  }

  Future<void> _chooseProject(
    WorkLogEditorState editorState,
    List<ProjectEntry> projects,
  ) async {
    final currentName = editorState.projectName.trim();
    final matched = _findProject(projects, editorState);
    final options = <WorkLogSheetOption<WorkLogProjectChoice>>[
      WorkLogSheetOption<WorkLogProjectChoice>(
        value: const WorkLogProjectChoice(null),
        label: '无关联项目',
        detail: editorState.type == WorkLogEntryType.businessTrip
            ? '仅记录日常出差，不计入项目动态'
            : '仅记录日常工作，不计入项目出勤',
        icon: Icons.link_off_rounded,
        selected: currentName.isEmpty,
      ),
      for (final project in projects)
        WorkLogSheetOption<WorkLogProjectChoice>(
          value: WorkLogProjectChoice(project),
          label: project.name.trim(),
          detail:
              '#${project.id} · ${project.isLocalArchive ? '本地归档' : project.status.label}${project.stageNames.isEmpty ? '' : ' · ${project.stageNames.length} 个阶段'}',
          icon: Icons.folder_outlined,
          selected: matched != null && _sameProject(matched, project),
        ),
      if (currentName.isNotEmpty && matched == null)
        WorkLogSheetOption<WorkLogProjectChoice>(
          value: const WorkLogProjectChoice(null, preserveCurrent: true),
          label: currentName,
          detail:
              '历史关联 · 保留原项目归属${editorState.projectId != null ? ' · #${editorState.projectId}' : ''}',
          icon: Icons.history_rounded,
          selected: true,
        ),
    ];
    final choice = await showWorkLogOptionSheet<WorkLogProjectChoice>(
      context: context,
      title: '选择关联项目',
      subtitle: '同名项目以编号区分。选择无关联项目可单独记录工作或出差。',
      options: options,
      searchable: true,
      searchHint: '搜索项目名称或编号',
    );
    if (choice == null || !mounted || choice.preserveCurrent) return;
    final project = choice.project;
    if (project == null) {
      _editorCubit.changeProject();
      return;
    }
    _editorCubit.changeProject(
      id: project.id == 0 ? null : project.id,
      syncId: project.syncId,
      name: project.name,
    );
  }

  Future<void> _chooseStage(
    WorkLogEditorState editorState,
    ProjectEntry? matched,
  ) async {
    final stageNames = matched?.stageNames ?? const <String>[];
    final current = editorState.projectStageName.trim();
    final values = <String>{
      '',
      ...stageNames,
      if (current.isNotEmpty) current,
    }.toList(growable: false);
    final picked = await showWorkLogOptionSheet<String>(
      context: context,
      title: '选择项目阶段',
      subtitle: editorState.projectName.trim(),
      options: [
        for (final value in values)
          WorkLogSheetOption<String>(
            value: value,
            label: value.isEmpty ? '未分阶段' : value,
            detail: value.isNotEmpty && !stageNames.contains(value)
                ? '历史阶段 · 保留原归属'
                : null,
            icon: value.isEmpty
                ? Icons.remove_circle_outline_rounded
                : Icons.account_tree_outlined,
            selected: value == current,
          ),
      ],
    );
    if (picked != null && mounted) {
      _editorCubit.changeProjectStageName(picked);
    }
  }

  ProjectEntry? _findProject(
    List<ProjectEntry> projects,
    WorkLogEditorState editorState,
  ) {
    final id = editorState.projectId;
    final key = editorState.projectSyncId?.trim();
    final name = editorState.projectName.trim().toLowerCase();
    return projects.where((p) {
      if (id != null && id != p.id) return false;
      if (key?.isNotEmpty == true) return key == p.syncId;
      return id != null ||
          (name.isNotEmpty && p.name.trim().toLowerCase() == name);
    }).singleOrNull;
  }

  bool _sameProject(ProjectEntry a, ProjectEntry b) {
    if (a.id != 0 && b.id != 0) return a.id == b.id;
    final aSync = a.syncId?.trim();
    final bSync = b.syncId?.trim();
    if (aSync != null &&
        aSync.isNotEmpty &&
        bSync != null &&
        bSync.isNotEmpty) {
      return aSync == bSync;
    }
    return a.name.trim().toLowerCase() == b.name.trim().toLowerCase();
  }

  Widget _buildReimbursementSwitch(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final status = AppStatusColors.fromTint(
      theme,
      editorState.isReimbursed ? semantic.success : semantic.warning,
    );
    final label = editorState.isReimbursed ? '已报销' : '待报销';
    void toggle() => _editorCubit.changeReimbursed(!editorState.isReimbursed);

    return Semantics(
      button: true,
      toggled: editorState.isReimbursed,
      label: '费用已报销，$label',
      excludeSemantics: true,
      onTap: _busy ? null : toggle,
      child: AppPressFeedback(
        enabled: !_busy,
        child: Material(
          color: semantic.mutedSurface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _busy ? null : toggle,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: status.container,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Icon(
                        editorState.isReimbursed
                            ? Icons.check_circle_outline_rounded
                            : Icons.pending_outlined,
                        color: status.foreground,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '费用已报销',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            label,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IgnorePointer(
                      child: ExcludeSemantics(
                        child: Switch(
                          value: editorState.isReimbursed,
                          onChanged: _busy ? null : (_) => toggle(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeaveForm(WorkLogEditorState editorState) {
    final theme = Theme.of(context);
    const types = ['年假', '事假', '病假', '调休', '其他'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeader(title: '请假类型'),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final type in types)
              ChoiceChip(
                label: Text(type),
                selected: editorState.leaveType == type,
                showCheckmark: false,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: _busy
                    ? null
                    : (selected) {
                        if (selected) _editorCubit.changeLeaveType(type);
                      },
              ),
          ],
        ),
        if (editorState.leaveType == '其他') ...[
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            controller: _customLeaveController,
            focusNode: _customLeaveFocusNode,
            prefixIcon: Icon(
              Icons.edit_note,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            hintText: '请输入请假原因...',
            onChanged: _editorCubit.changeCustomLeave,
          ),
        ],
      ],
    );
  }

  Widget _buildRestForm() {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(
            Icons.bedtime_outlined,
            size: 28,
            color: theme.colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '好好休息，补充能量',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '保存后当天状态为休息',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveActions(WorkLogEditorState editorState) {
    final message = switch (editorState.status) {
      WorkLogEditorStatus.submitting => '正在保存…',
      WorkLogEditorStatus.deleting => '正在删除…',
      WorkLogEditorStatus.failure =>
        '${_failureTitle(editorState.failure)}：${editorState.failure?.message ?? '请稍后重试'}',
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message != null)
          AppFormFeedback(
            message: message,
            isError: editorState.status == WorkLogEditorStatus.failure,
          ),
        _buildBottomActions(editorState),
      ],
    );
  }

  Widget _buildBottomActions(WorkLogEditorState editorState) {
    final isSubmitting =
        editorState.status == WorkLogEditorStatus.submitting ||
        editorState.status == WorkLogEditorStatus.deleting ||
        editorState.status == WorkLogEditorStatus.saved ||
        editorState.status == WorkLogEditorStatus.deleted ||
        _loadingDateEntries;
    if (widget.existingEntry == null) {
      return SizedBox(
        width: double.infinity,
        child: AppButton.primary(
          label: '保存',
          onPressed: isSubmitting ? null : _saveLog,
          isLoading: editorState.status == WorkLogEditorStatus.submitting,
          height: 50,
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: AppButton.destructive(
            label: '删除',
            onPressed: isSubmitting ? null : _deleteLog,
            height: 50,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: AppButton.primary(
            label: '保存修改',
            onPressed: isSubmitting ? null : _saveLog,
            isLoading: editorState.status == WorkLogEditorStatus.submitting,
            height: 50,
          ),
        ),
      ],
    );
  }

  Future<void> _chooseDate() async {
    if (_busy || _loadingDateEntries) return;
    final current = _editorCubit.state.selectedDate;
    final picked = await showLifeLogDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (picked == null || !mounted || picked == current) return;
    setState(() => _loadingDateEntries = true);
    final loaded = await _loadEntriesForDate(picked);
    if (!mounted) return;
    setState(() => _loadingDateEntries = false);
    final error = loaded.errorMessage;
    if (error != null) {
      AppFeedback.capture(context).error('读取该日记录失败：$error');
      return;
    }
    _editorCubit.changeDate(picked, dayEntries: loaded.entries);
  }

  Future<void> _deleteLog() async {
    final confirmed = await confirmWorkLogDelete(
      context,
      title: '确认删除',
      message: '确定要删除这条记录吗？删除后无法恢复。',
    );
    if (!confirmed || !mounted) return;
    await _editorCubit.delete();
  }

  Future<void> _saveLog() async {
    FocusScope.of(context).unfocus();
    _syncTextControllersToEditor();
    await _editorCubit.submit();
  }

  Future<void> _handleEditorState(
    BuildContext context,
    WorkLogEditorState editorState,
  ) async {
    switch (editorState.status) {
      case WorkLogEditorStatus.saved:
      case WorkLogEditorStatus.deleted:
        if (!context.mounted) return;
        final feedback = AppFeedback.capture(context);
        final navigator = Navigator.of(context);
        final refresh = widget.onSavedOrDeleted;
        final message = editorState.status == WorkLogEditorStatus.saved
            ? '工时已保存'
            : '工时已删除';
        if (navigator.canPop()) navigator.pop();
        feedback.success(message);
        if (refresh != null) {
          unawaited(_refreshAfterCommit(refresh, feedback, message));
        }
        break;
      case WorkLogEditorStatus.failure:
        // The error remains visible inside the page or modal editor.
        break;
      case WorkLogEditorStatus.editing:
      case WorkLogEditorStatus.submitting:
      case WorkLogEditorStatus.deleting:
        break;
    }
  }

  void _syncTextControllersToEditor() {
    _editorCubit
      ..changeNote(_noteController.text)
      ..changeTripLocation(_tripCityController.text)
      ..changeExpenseText(_expenseController.text)
      ..changeCustomLeave(_customLeaveController.text);
  }

  Future<void> _refreshAfterCommit(
    Future<void> Function() refresh,
    AppFeedback feedback,
    String committedMessage,
  ) async {
    try {
      await refresh();
    } catch (_) {
      feedback.info('$committedMessage，页面刷新失败，请重试');
    }
  }

  String _failureTitle(AppFailure? failure) {
    final code = failure?.code ?? '';
    if (code == 'work-log/editor/invalid-expense') return '错误';
    if (code == 'work-log/editor/status-conflict') return '状态冲突';
    if (code.contains('delete')) return '删除失败';
    return '保存失败';
  }

  String _formatOvertime(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();

  IconData _transportIcon(String transport) {
    return switch (transport) {
      '飞机' => Icons.flight_rounded,
      '高铁' => Icons.train_rounded,
      '火车' => Icons.directions_railway_rounded,
      '打车' => Icons.local_taxi_rounded,
      '自驾' => Icons.directions_car_rounded,
      _ => Icons.commute_rounded,
    };
  }
}

final class _ProjectChoices {
  final List<ProjectEntry> entries;
  final String? errorMessage;

  const _ProjectChoices({
    this.entries = const <ProjectEntry>[],
    this.errorMessage,
  });
}

final class _DayEntriesResult {
  final List<WorkLogEntry> entries;
  final String? errorMessage;

  const _DayEntriesResult({
    this.entries = const <WorkLogEntry>[],
    this.errorMessage,
  });
}

class _ContextPanel extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final Color container;
  final Color foreground;

  const _ContextPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.container,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground, size: 22),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorValueTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? supporting;
  final Widget? badge;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _EditorValueTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.supporting,
    this.badge,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final radius = BorderRadius.circular(AppRadius.md);
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      value,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (badge != null) badge!,
                  ],
                ),
                if (supporting != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      supporting!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    final tile = Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        color: semantic.mutedSurface,
        borderRadius: radius,
        border: Border.all(
          color: semantic.border.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.65 : 0.8,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: onTap == null
            ? content
            : InkWell(onTap: onTap, borderRadius: radius, child: content),
      ),
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: [label, value, if (supporting != null) supporting!].join('，'),
      excludeSemantics: true,
      onTap: onTap,
      child: onTap == null ? tile : AppPressFeedback(child: tile),
    );
  }
}

class _OvertimeOption extends StatelessWidget {
  final double value;
  final bool selected;
  final VoidCallback onTap;

  const _OvertimeOption({
    required this.value,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final label = value == 0 ? '无' : '$value h';
    return Semantics(
      button: true,
      selected: selected,
      label: value == 0 ? '无加班' : '加班$value小时',
      excludeSemantics: true,
      child: AppPressFeedback(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.fast),
            curve: AppMotion.standardDecelerate,
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            decoration: BoxDecoration(
              color: selected
                  ? theme.colorScheme.primaryContainer
                  : semantic.mutedSurface,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(
                color: selected ? theme.colorScheme.primary : semantic.border,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: selected
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurface,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
