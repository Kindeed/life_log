import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/features/project/presentation/project_entry_panel.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_unsaved_changes_guard.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/project/application/create_project_entry.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';

void showCreateProjectSheet(
  BuildContext context, {
  String? initialName,
  required List<ProjectEntry> Function() existing,
  Future<void> Function(ProjectEntry project)? onCreated,
  Future<void> Function(ProjectEntry project)? onAddFirst,
}) {
  showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _CreateProjectSheet(
      initialName: initialName,
      existing: existing,
      onCreated: onCreated,
      onAddFirst: onAddFirst,
    ),
  );
}

class _CreateProjectSheet extends StatefulWidget {
  final String? initialName;
  final List<ProjectEntry> Function() existing;
  final Future<void> Function(ProjectEntry project)? onCreated;

  final Future<void> Function(ProjectEntry project)? onAddFirst;
  const _CreateProjectSheet({
    this.initialName,
    required this.existing,
    this.onCreated,
    this.onAddFirst,
  });

  @override
  State<_CreateProjectSheet> createState() => _CreateProjectSheetState();
}

class _CreateProjectSheetState extends State<_CreateProjectSheet> {
  late final TextEditingController _nameController;
  bool _isSaving = false;
  String? _error;
  List<ProjectEntry> get _matches {
    final key = _nameController.text.trim().toLowerCase();
    return key.isEmpty
        ? const []
        : widget
              .existing()
              .where((p) => p.name.trim().toLowerCase() == key)
              .toList();
  }

  bool _addNow = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppUnsavedChangesGuard(
      busy: _isSaving,
      hasChanges: _nameController.text != (widget.initialName ?? ''),
      child: AbsorbPointer(
        absorbing: _isSaving,
        child: AppSheetScaffold(
          title: '创建项目',
          scrollable: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppTextField(
                controller: _nameController,
                onChanged: (_) => setState(() {
                  _error = null;
                }),
                autofocus: true,
                labelText: '项目名称',
                hintText: '输入项目名称',
                prefixIcon: Icon(
                  Icons.folder_special_rounded,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_matches.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('已有同名项目。换个名称创建，或选择下方项目查看。'),
                for (final project in _matches)
                  ListTile(
                    leading: const Icon(Icons.folder_open_outlined),
                    title: Text(project.name),
                    subtitle: Text('#${project.id} · ${project.label}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      if (_isSaving ||
                          ModalRoute.of(context)?.isCurrent != true) {
                        return;
                      }
                      Navigator.of(context).pop();
                      await widget.onCreated?.call(project);
                    },
                  ),
              ] else if (widget.onAddFirst != null) ...[
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('创建后添加记录'),
                  subtitle: const Text('直接选择文字、照片或账目等记录类型'),
                  value: _addNow,
                  onChanged: (v) => setState(() => _addNow = v),
                ),
                const SizedBox(height: 8),
                ProjectModeTransition(
                  child: ProjectContextBar(
                    key: ValueKey(_addNow),
                    label: _addNow ? '下一步 · 选择记录类型' : '下一步 · 进入项目',
                    icon: _addNow
                        ? Icons.add_circle_outline
                        : Icons.folder_open_rounded,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: AppButton.primary(
                  label: '创建项目',
                  onPressed: _isSaving || _matches.isNotEmpty ? null : _create,
                  isLoading: _isSaving,
                  height: 52,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _create() async {
    if (_isSaving || _matches.isNotEmpty) return;
    final name = _nameController.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (name.isEmpty) {
      setState(() => _error = '请输入项目名称');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final result = await serviceLocator<CreateProjectEntry>().call(name);
      await result.when(
        success: (project) async {
          if (!mounted) return;
          navigator.pop();
          final next = _addNow ? widget.onAddFirst : widget.onCreated;
          messenger.showSnackBar(
            SnackBar(content: Text('项目「${project.name}」已建立')),
          );
          if (next != null) await next(project);
        },
        failure: (failure) async {
          if (!mounted) return;
          setState(() => _error = failure.message);
        },
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}
