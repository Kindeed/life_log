import 'package:life_log/features/project/presentation/project_entry_panel.dart';
import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/common/widgets/app_unsaved_changes_guard.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/project/presentation/project_cubit.dart';

/// Additive editing: stage names are record relationship keys. Keep old names
/// rather than silently renaming/deleting their photos and financial history.
Future<void> showProjectStagesSheet(
  BuildContext context, {
  required ProjectEntry project,
  required ProjectCubit cubit,
  Iterable<String> historicalNames = const [],
}) {
  return showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _StagesSheet(
      project: project,
      cubit: cubit,
      historicalNames: historicalNames,
    ),
  );
}

class _StagesSheet extends StatefulWidget {
  final ProjectEntry project;
  final ProjectCubit cubit;
  final Iterable<String> historicalNames;
  const _StagesSheet({
    required this.project,
    required this.cubit,
    required this.historicalNames,
  });
  @override
  State<_StagesSheet> createState() => _StagesSheetState();
}

class _StagesSheetState extends State<_StagesSheet> {
  final _name = TextEditingController();
  late final List<String> _names;
  late final List<String> _initialNames;
  bool _saving = false;
  bool _finished = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _names = <String>{
      ...widget.project.stageNames,
      ...widget.historicalNames.where((name) => name.isNotEmpty),
    }.toList();
    _initialNames = List.of(_names);
    _name.addListener(_draftChanged);
  }

  void _draftChanged() => setState(() {});

  bool get _hasChanges =>
      _name.text.isNotEmpty ||
      _names.length != _initialNames.length ||
      Iterable<int>.generate(
        _names.length,
      ).any((index) => _names[index] != _initialNames[index]);

  @override
  void dispose() {
    _name.removeListener(_draftChanged);
    _name.dispose();
    super.dispose();
  }

  void _move(int from, int to) {
    if (_saving || from == to) return;
    setState(() {
      final name = _names.removeAt(from);
      _names.insert(to, name);
    });
  }

  void _append() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入阶段名称');
      return;
    }
    if (_names.any((value) => value.toLowerCase() == name.toLowerCase())) {
      setState(() => _error = '这个阶段已存在');
      return;
    }
    setState(() {
      _names.add(name);
      _name.clear();
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    // Do not silently discard a typed new name on Save.
    if (_name.text.trim().isNotEmpty) {
      _append();
      if (_error != null) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final failure = await widget.cubit.saveStageNames(widget.project, _names);
    if (!mounted) return;
    if (failure != null) {
      setState(() {
        _saving = false;
        _error = failure.message;
      });
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _finished = true;
      _saving = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('项目阶段已保存，历史记录保留')));
  }

  @override
  Widget build(BuildContext context) {
    return AppUnsavedChangesGuard(
      hasChanges: !_finished && _hasChanges,
      busy: _saving,
      child: AppSheetScaffold(
        title: '项目阶段',
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProjectContextBar(
              label: widget.project.name,
              icon: Icons.account_tree_outlined,
              detail: '按工作顺序添加阶段，已有记录会保留。',
            ),
            const SizedBox(height: 12),
            ProjectModeTransition(
              child: Text(
                '共 ${_names.length} 个阶段',
                key: ValueKey(_names.length),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 12),
            if (_names.isNotEmpty)
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _names.length,
                onReorderItem: _move,
                itemBuilder: (ctx, index) {
                  final name = _names[index];
                  final colors = Theme.of(ctx).colorScheme;
                  return Container(
                    key: ValueKey('stage-$name'),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          enabled:
                              !_saving && !MediaQuery.disableAnimationsOf(ctx),
                          child: Tooltip(
                            message: '拖动调整顺序',
                            child: SizedBox.square(
                              dimension: 48,
                              child: Center(
                                child: Icon(
                                  Icons.drag_indicator_rounded,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '第 ${index + 1} 阶段',
                                style: Theme.of(ctx).textTheme.labelSmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                              Text(
                                name,
                                style: Theme.of(ctx).textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '前移 $name',
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                          onPressed: _saving || index == 0
                              ? null
                              : () => _move(index, index - 1),
                        ),
                        IconButton(
                          tooltip: '后移 $name',
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          onPressed: _saving || index == _names.length - 1
                              ? null
                              : () => _move(index, index + 1),
                        ),
                      ],
                    ),
                  );
                },
              ),
            const SizedBox(height: 8),
            AppTextField(
              controller: _name,
              enabled: !_saving,
              labelText: '新增阶段',
              onSubmitted: (_) => _append(),
              hintText: '例如：勘查、施工、验收',
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _saving ? null : _append,
              icon: const Icon(Icons.add_rounded),
              label: const Text('追加阶段'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                  child: const Text('取消'),
                ),
                AppButton.primary(
                  label: '保存阶段',
                  isLoading: _saving,
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
