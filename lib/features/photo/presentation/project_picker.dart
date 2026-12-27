import 'package:flutter/material.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_press_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/common/widgets/app_text_field.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';

/// 项目选择器底部弹窗。
///
/// 显示已有项目列表并支持搜索和创建新项目。
void showProjectPicker(
  BuildContext context, {
  required TextEditingController controller,
  required List<String> existingProjects,
  List<ProjectEntry> projectEntries = const <ProjectEntry>[],
  ValueChanged<ProjectEntry>? onProjectSelected,
}) {
  showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProjectPickerSheet(
      controller: controller,
      existingProjects: existingProjects,
      projectEntries: projectEntries,
      onProjectSelected: onProjectSelected,
    ),
  );
}

class _ProjectPickerSheet extends StatefulWidget {
  final TextEditingController controller;
  final List<String> existingProjects;
  final List<ProjectEntry> projectEntries;
  final ValueChanged<ProjectEntry>? onProjectSelected;

  const _ProjectPickerSheet({
    required this.controller,
    required this.existingProjects,
    required this.projectEntries,
    this.onProjectSelected,
  });

  @override
  State<_ProjectPickerSheet> createState() => _ProjectPickerSheetState();
}

class _ProjectPickerSheetState extends State<_ProjectPickerSheet> {
  late final TextEditingController _searchCtrl;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.semanticColors;
    final hintColor = colors.onSurfaceVariant;
    final query = _searchCtrl.text.trim();
    final normalizedQuery = query.toLowerCase();
    final options = _buildOptions();
    final filtered = normalizedQuery.isEmpty
        ? options
        : options
              .where(
                (option) =>
                    option.name.toLowerCase().contains(normalizedQuery) ||
                    (option.entry != null &&
                        '#${option.entry!.id}'.contains(normalizedQuery)),
              )
              .toList(growable: false);
    final hasExactMatch = options.any(
      (option) => option.name.trim().toLowerCase() == normalizedQuery,
    );
    final showCreate = query.isNotEmpty && !hasExactMatch;
    final media = MediaQuery.of(context);
    final availableHeight = media.size.height - media.viewInsets.bottom;
    final sheetHeight = (availableHeight * 0.78).clamp(280.0, 680.0);

    return AppSheetScaffold(
      title: "选择项目",
      height: sheetHeight,
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, 0),
      child: Column(
        children: [
          AppTextField(
            controller: _searchCtrl,
            autofocus: true,
            hintText: "搜索或创建新项目...",
            prefixIcon: Icon(Icons.search_rounded, color: hintColor),
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: filtered.isEmpty && !showCreate
                ? _ProjectPickerEmpty(hintColor: hintColor)
                : Material(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    clipBehavior: Clip.antiAlias,
                    child: ListView.separated(
                      padding: EdgeInsets.zero,
                      itemCount: filtered.length + (showCreate ? 1 : 0),
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        thickness: 1,
                        indent: 60,
                        color: semantic.border.withValues(alpha: 0.62),
                      ),
                      itemBuilder: (context, index) {
                        if (showCreate && index == 0) {
                          return _ProjectPickerTile(
                            icon: Icons.add_rounded,
                            title: '创建新项目: "$query"',
                            subtitle: '使用输入的名称创建项目',
                            onTap: () => _selectName(query),
                          );
                        }

                        final option = filtered[showCreate ? index - 1 : index];
                        final selected =
                            widget.controller.text.trim() == option.name.trim();
                        return _ProjectPickerTile(
                          key: ValueKey(
                            option.entry == null
                                ? 'project-option-${option.name}'
                                : 'project-option-${option.entry!.id}',
                          ),
                          icon: option.entry == null
                              ? Icons.folder_outlined
                              : Icons.folder_rounded,
                          title: option.name,
                          subtitle: option.subtitle,
                          selected: selected,
                          onTap: () => _selectOption(option),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  List<_ProjectPickerOption> _buildOptions() {
    final options = <_ProjectPickerOption>[];
    final names = <String>{};
    final entryNames = <String, int>{};
    for (final entry in widget.projectEntries) {
      final normalized = entry.name.trim().toLowerCase();
      if (normalized.isEmpty) continue;
      entryNames[normalized] = (entryNames[normalized] ?? 0) + 1;
    }
    for (final entry in widget.projectEntries) {
      final name = entry.name.trim();
      final normalized = name.toLowerCase();
      if (normalized.isEmpty) continue;
      names.add(normalized);
      final duplicate = (entryNames[normalized] ?? 0) > 1;
      final subtitle = [
        if (duplicate) '#${entry.id}',
        entry.status.label,
        if (entry.stageNames.isNotEmpty) '${entry.stageNames.length} 个阶段',
      ].join(' · ');
      options.add(
        _ProjectPickerOption(name: name, entry: entry, subtitle: subtitle),
      );
    }
    for (final name in widget.existingProjects) {
      final trimmed = name.trim();
      final normalized = trimmed.toLowerCase();
      if (normalized.isEmpty || !names.add(normalized)) continue;
      options.add(_ProjectPickerOption(name: trimmed, subtitle: '已有照片项目'));
    }
    return options;
  }

  void _selectOption(_ProjectPickerOption option) {
    final entry = option.entry;
    if (entry != null && widget.onProjectSelected != null) {
      widget.onProjectSelected!(entry);
    } else {
      widget.controller.text = option.name;
    }
    Navigator.of(context).pop();
  }

  void _selectName(String name) {
    widget.controller.text = name;
    Navigator.of(context).pop();
  }
}

class _ProjectPickerTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ProjectPickerTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitleText = subtitle?.trim();
    final label = subtitleText == null || subtitleText.isEmpty
        ? title
        : '$title，$subtitleText';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: AppPressFeedback(
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: selected
                          ? colors.primaryContainer
                          : colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        if (subtitleText != null &&
                            subtitleText.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitleText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Icon(Icons.check_rounded, color: colors.primary),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProjectPickerOption {
  final String name;
  final ProjectEntry? entry;
  final String subtitle;

  const _ProjectPickerOption({
    required this.name,
    this.entry,
    required this.subtitle,
  });
}

class _ProjectPickerEmpty extends StatelessWidget {
  final Color hintColor;

  const _ProjectPickerEmpty({required this.hintColor});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_off_outlined, color: hintColor, size: 32),
            const SizedBox(height: AppSpacing.md),
            Text(
              '暂无项目历史',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: hintColor),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '输入名称即可创建新项目',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: hintColor),
            ),
          ],
        ),
      ),
    );
  }
}
