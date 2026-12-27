import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_form_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/common/widgets/app_unsaved_changes_guard.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'project_cubit.dart';
import 'project_entry_panel.dart';

Future<void> showProjectInfoSheet(
  BuildContext context, {
  required ProjectEntry project,
  required ProjectCubit cubit,
}) => showAppBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Colors.transparent,
  builder: (_) => _ProjectInfo(project, cubit),
);

class _ProjectInfo extends StatefulWidget {
  final ProjectEntry project;
  final ProjectCubit cubit;
  const _ProjectInfo(this.project, this.cubit);
  @override
  State<_ProjectInfo> createState() => _ProjectInfoState();
}

class _ProjectInfoState extends State<_ProjectInfo> {
  late final name = TextEditingController(text: widget.project.name);
  late ProjectEntryStatus status = widget.project.status;
  bool busy = false, done = false;
  String? error;
  bool get changed =>
      name.text.trim() != widget.project.name ||
      status != widget.project.status;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !changed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    final result = await widget.cubit.updateDetails(
      widget.project,
      name.text.trim(),
      status,
    );
    if (!mounted) return;
    setState(() {
      error = result;
      busy = false;
      done = result == null;
    });
    if (done) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    return AppUnsavedChangesGuard(
      busy: busy,
      hasChanges: changed && !done,
      child: AppSheetScaffold(
        title: '项目资料',
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProjectContextBar(
              label: '#${p.id} · ${p.name}',
              detail: p.isLocalArchive
                  ? '云端已删除 · 仅在本机保留'
                  : '已设 ${p.stageNames.length} 个阶段',
              icon: Icons.folder_open_rounded,
            ),
            const SizedBox(height: 16),
            if (p.stageNames.isNotEmpty) ...[
              Text(p.stageNames.join('  ›  ')),
              const SizedBox(height: 16),
            ],
            if (!p.isLocalArchive) ...[
              AppTextField(
                controller: name,
                labelText: '项目名称',
                enabled: !busy,
                onChanged: (_) => setState(() => error = null),
              ),
              const SizedBox(height: 8),
              Text(
                '已有照片或账目等关联资料时，保留原项目名，避免历史记录丢失关联。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('已归档'),
                subtitle: const Text('保留历史记录和待报销凭证'),
                value: status == ProjectEntryStatus.archived,
                onChanged: busy
                    ? null
                    : (value) => setState(
                        () => status = value
                            ? ProjectEntryStatus.archived
                            : ProjectEntryStatus.active,
                      ),
              ),
              if (error != null) AppFormFeedback(message: error!),
              const SizedBox(height: 12),
              AppButton.primary(
                label: '保存项目资料',
                isLoading: busy,
                onPressed: !changed || busy ? null : save,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
