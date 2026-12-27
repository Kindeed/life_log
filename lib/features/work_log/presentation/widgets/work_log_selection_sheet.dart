import 'package:flutter/material.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_press_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';

final class WorkLogSheetOption<T> {
  final T value;
  final String label;
  final String? detail;
  final IconData? icon;
  final bool selected;

  const WorkLogSheetOption({
    required this.value,
    required this.label,
    this.detail,
    this.icon,
    this.selected = false,
  });
}

final class WorkLogProjectChoice {
  final ProjectEntry? project;
  final bool preserveCurrent;

  const WorkLogProjectChoice(this.project, {this.preserveCurrent = false});
}

Future<T?> showWorkLogOptionSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<WorkLogSheetOption<T>> options,
  bool searchable = false,
  String searchHint = '搜索',
}) {
  return showAppBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _WorkLogOptionSheet<T>(
      title: title,
      subtitle: subtitle,
      options: options,
      searchable: searchable,
      searchHint: searchHint,
    ),
  );
}

class _WorkLogOptionSheet<T> extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<WorkLogSheetOption<T>> options;
  final bool searchable;
  final String searchHint;

  const _WorkLogOptionSheet({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.searchable,
    required this.searchHint,
  });

  @override
  State<_WorkLogOptionSheet<T>> createState() => _WorkLogOptionSheetState<T>();
}

class _WorkLogOptionSheetState<T> extends State<_WorkLogOptionSheet<T>> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = theme.semanticColors;
    final normalized = _query.trim().toLowerCase();
    final visible = normalized.isEmpty
        ? widget.options
        : widget.options
              .where((option) {
                final haystack = '${option.label} ${option.detail ?? ''}'
                    .toLowerCase();
                return haystack.contains(normalized);
              })
              .toList(growable: false);
    final sheetHeight = (MediaQuery.sizeOf(context).height * 0.72)
        .clamp(280.0, 620.0)
        .toDouble();

    return AppSheetScaffold(
      title: widget.title,
      height: sheetHeight,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                0,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Text(
                widget.subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (widget.searchable)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: widget.searchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: semantic.mutedSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.md,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: semantic.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(color: semantic.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Text(
                        '没有匹配的项目',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.xs,
                      AppSpacing.md,
                      AppSpacing.xl,
                    ),
                    itemCount: visible.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.xs),
                    itemBuilder: (context, index) {
                      final option = visible[index];
                      return _OptionRow<T>(option: option);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  final WorkLogSheetOption<T> option;

  const _OptionRow({required this.option});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = option.selected;
    final foreground = selected ? colors.onPrimaryContainer : colors.onSurface;
    final detailColor = selected
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    final radius = BorderRadius.circular(AppRadius.sm);
    final label = option.detail == null
        ? option.label
        : '${option.label}，${option.detail}';

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: AppPressFeedback(
        child: Material(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).pop(option.value),
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    if (option.icon != null) ...[
                      Icon(
                        option.icon,
                        size: 22,
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: AppSpacing.md),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            option.label,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: foreground,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (option.detail != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                option.detail!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: detailColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Icon(
                        Icons.check_rounded,
                        size: 20,
                        color: colors.onPrimaryContainer,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
