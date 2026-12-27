import 'package:life_log/features/project/application/load_project_entries.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/project/presentation/project_stage_field.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_form_feedback.dart';
import 'package:life_log/common/widgets/app_local_thumbnail.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/photo/presentation/photo_cubit.dart';
import 'package:life_log/features/photo/presentation/project_picker.dart';

/// 归档照片对话框。
///
/// 在拍照后弹出，让用户选择项目并添加描述。
void showCaptureDialog(
  BuildContext context, {
  String? initialProject,
  int? initialProjectId,
  String? initialProjectStageName,
  String? previewFilePath,
  List<String> previewFilePaths = const <String>[],
  int photoCount = 1,
  String? sourceLabel,
  FutureOr<void> Function(
    String projectName,
    String description,
    String? stage,
    int? projectId,
  )?
  onConfirmWithProject,
  FutureOr<void> Function(
    String projectName,
    String description,
    String? stage,
  )?
  onConfirmWithStage,
  required FutureOr<void> Function(String projectName, String description)
  onConfirm,
}) {
  showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CaptureDialogSheet(
      initialProject: initialProject ?? '',
      initialProjectId: initialProjectId,
      initialProjectStageName: initialProjectStageName,
      previewFilePath: previewFilePath,
      previewFilePaths: previewFilePaths,
      photoCount: photoCount,
      sourceLabel: sourceLabel,
      onConfirmWithProject: onConfirmWithProject,
      onConfirmWithStage: onConfirmWithStage,
      onConfirm: onConfirm,
    ),
  );
}

class _CaptureDialogSheet extends StatefulWidget {
  final String initialProject;
  final int? initialProjectId;
  final String? initialProjectStageName;
  final String? previewFilePath;
  final List<String> previewFilePaths;
  final int photoCount;
  final String? sourceLabel;
  final FutureOr<void> Function(String, String, String?, int?)?
  onConfirmWithProject;
  final FutureOr<void> Function(String, String, String?)? onConfirmWithStage;
  final FutureOr<void> Function(String projectName, String description)
  onConfirm;

  const _CaptureDialogSheet({
    required this.initialProject,
    this.initialProjectId,
    this.initialProjectStageName,
    this.previewFilePath,
    this.previewFilePaths = const <String>[],
    this.photoCount = 1,
    this.sourceLabel,
    this.onConfirmWithProject,
    this.onConfirmWithStage,
    required this.onConfirm,
  });

  @override
  State<_CaptureDialogSheet> createState() => _CaptureDialogSheetState();
}

class _CaptureDialogSheetState extends State<_CaptureDialogSheet> {
  late final TextEditingController _projectCtrl;
  late final TextEditingController _descCtrl;
  late final PhotoCubit photoCubit;
  late Future<List<ProjectEntry>> _projects;
  List<ProjectEntry> _knownProjects = const <ProjectEntry>[];
  late String _stage;
  int? _projectId;
  String _lastProject = '';
  bool _submitting = false;
  String? _projectError;

  @override
  void initState() {
    super.initState();
    _projectCtrl = TextEditingController(text: widget.initialProject);
    _descCtrl = TextEditingController();
    photoCubit = serviceLocator<PhotoCubit>()..start();
    _stage = widget.initialProjectStageName ?? '';
    _projectId = widget.initialProjectId;
    _lastProject = _projectCtrl.text.trim();
    _projects = serviceLocator.isRegistered<LoadProjectEntries>()
        ? serviceLocator<LoadProjectEntries>()().then(
            (r) => r.valueOrNull ?? const <ProjectEntry>[],
          )
        : Future.value(const <ProjectEntry>[]);
    unawaited(
      _projects.then((projects) {
        if (!mounted) return;
        setState(() => _knownProjects = projects);
      }),
    );
    _projectCtrl.addListener(() {
      if (!mounted) return;
      final name = _projectCtrl.text.trim();
      if (name == _lastProject) return;
      setState(() {
        _lastProject = name;
        _projectId = null;
        _stage = '';
        _projectError = null;
      });
    });
  }

  @override
  void dispose() {
    _projectCtrl.dispose();
    _descCtrl.dispose();
    photoCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.semanticColors;
    final hintColor = colors.onSurfaceVariant;
    final previewPaths = _previewPaths();
    final count = widget.photoCount > previewPaths.length
        ? widget.photoCount
        : previewPaths.length;
    final batch = count > 1;
    final source = widget.sourceLabel?.trim();
    final sourceLabel = source == null || source.isEmpty ? '本地照片' : source;

    return BlocBuilder<PhotoCubit, PhotoState>(
      bloc: photoCubit,
      builder: (context, photoState) {
        final existingProjects = <String>{
          ..._knownProjects
              .map((project) => project.name.trim())
              .where((name) => name.isNotEmpty),
          ...photoState.projectSummaries
              .map((summary) => summary.name.trim())
              .where((name) => name.isNotEmpty),
        }.toList(growable: false);

        return AppSheetScaffold(
          title: batch ? '导入 $count 张照片' : '归档照片',
          scrollable: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: semantic.border.withValues(alpha: 0.58),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Icon(
                        batch
                            ? Icons.collections_rounded
                            : Icons.add_a_photo_outlined,
                        size: 20,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            batch ? '$sourceLabel · 已选 $count 张' : sourceLabel,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '仅保存在本机，不会同步到云端。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (previewPaths.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final path in previewPaths.take(3))
                      _CapturePreviewThumb(filePath: path),
                    if (count > 3)
                      Container(
                        width: 64,
                        height: 64,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          '+${count - 3}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              GestureDetector(
                key: const ValueKey('capture-project-field'),
                behavior: HitTestBehavior.opaque,
                onTap: _submitting
                    ? null
                    : () => _openProjectPicker(context, existingProjects),
                child: AbsorbPointer(
                  child: AppTextField(
                    controller: _projectCtrl,
                    enabled: !_submitting,
                    labelText: "选择或创建项目",
                    hintText: "搜索或创建项目",
                    prefixIcon: Icon(
                      Icons.folder_open_rounded,
                      color: hintColor,
                    ),
                    suffixIcon: Icon(
                      Icons.expand_more_rounded,
                      color: hintColor,
                    ),
                  ),
                ),
              ),
              if (_projectError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AppFormFeedback(message: _projectError!),
              ],
              const SizedBox(height: AppSpacing.md),
              if (widget.onConfirmWithProject != null ||
                  widget.onConfirmWithStage != null) ...[
                ProjectStageField(
                  projectName: _projectCtrl.text.trim(),
                  projectId: _projectId,
                  selected: _stage,
                  projects: _projects,
                  enabled: !_submitting,
                  onChanged: (value) => setState(() {
                    _stage = value;
                    _projectError = null;
                  }),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              AppTextField(
                controller: _descCtrl,
                enabled: !_submitting,
                labelText: "添加备注 (可选)",
                hintText: batch ? '同一备注会应用到所选照片' : '记录现场情况、验收结果等',
                maxLines: 3,
                textInputAction: TextInputAction.newline,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: _submitting
                    ? (batch ? '正在导入…' : '正在录入…')
                    : (batch ? '确认导入 $count 张' : '确认录入'),
                height: 52,
                isLoading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        );
      },
    );
  }

  List<String> _previewPaths() {
    final paths = <String>[];
    final seen = <String>{};
    for (final path in [
      ...widget.previewFilePaths,
      if (widget.previewFilePath != null) widget.previewFilePath!,
    ]) {
      final trimmed = path.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) paths.add(trimmed);
    }
    return paths;
  }

  void _openProjectPicker(BuildContext context, List<String> existingProjects) {
    showProjectPicker(
      context,
      controller: _projectCtrl,
      existingProjects: existingProjects,
      projectEntries: _knownProjects,
      onProjectSelected: (project) {
        if (!mounted) return;
        final sameProject = project.id == _projectId;
        _lastProject = project.name.trim();
        _projectCtrl.text = project.name;
        setState(() {
          _projectId = project.id;
          if (!sameProject) _stage = '';
          _projectError = null;
        });
      },
    );
  }

  void _submit() {
    if (_submitting) return;
    final projectName = _projectCtrl.text.trim();
    if (projectName.isEmpty) {
      setState(() => _projectError = '请输入项目名称，或在选择器里创建新项目');
      return;
    }

    final description = _descCtrl.text.trim();
    final stage = _stage.isEmpty ? null : _stage;
    final projectId = _projectId;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() {
      _submitting = true;
      _projectError = null;
    });
    navigator.pop();
    unawaited(
      _invokeConfirm(
        projectName: projectName,
        description: description,
        stage: stage,
        projectId: projectId,
        messenger: messenger,
      ),
    );
  }

  Future<void> _invokeConfirm({
    required String projectName,
    required String description,
    required String? stage,
    required int? projectId,
    required ScaffoldMessengerState? messenger,
  }) async {
    try {
      if (widget.onConfirmWithProject != null) {
        await widget.onConfirmWithProject!(
          projectName,
          description,
          stage,
          projectId,
        );
      } else if (widget.onConfirmWithStage != null) {
        await widget.onConfirmWithStage!(projectName, description, stage);
      } else {
        await widget.onConfirm(projectName, description);
      }
    } catch (_) {
      messenger?.showSnackBar(const SnackBar(content: Text('照片录入失败，请重试。')));
    }
  }
}

class _CapturePreviewThumb extends StatelessWidget {
  final String filePath;

  const _CapturePreviewThumb({required this.filePath});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: '待归档照片预览',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: SizedBox(
          width: 64,
          height: 64,
          child: AppLocalThumbnail(
            filePath: filePath,
            errorBuilder: (_, _, _) => ColoredBox(
              color: colors.surfaceContainerHighest,
              child: Icon(
                Icons.broken_image_outlined,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
