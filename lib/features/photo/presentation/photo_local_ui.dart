import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:flutter/services.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_press_feedback.dart';
import 'package:life_log/common/widgets/app_sheet_scaffold.dart';

class PhotoActionSheetItem {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  const PhotoActionSheetItem({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.destructive = false,
  });
}

Future<void> showPhotoActionSheet(
  BuildContext context, {
  String? title,
  required List<PhotoActionSheetItem> actions,
}) async {
  await showAppBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) =>
        _PhotoActionSheet(title: title, actions: actions),
  );
}

class _PhotoActionSheet extends StatelessWidget {
  final String? title;
  final List<PhotoActionSheetItem> actions;

  const _PhotoActionSheet({required this.title, required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.semanticColors;
    return AppSheetScaffold(
      scrollable: true,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.xs),
              child: Text(
                title!,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Material(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.md),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < actions.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 60,
                      color: semantic.border.withValues(alpha: 0.62),
                    ),
                  _PhotoActionRow(
                    action: actions[index],
                    onTap: () {
                      Navigator.of(context).pop();
                      actions[index].onTap();
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoActionRow extends StatelessWidget {
  final PhotoActionSheetItem action;
  final VoidCallback onTap;

  const _PhotoActionRow({required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = action.destructive
        ? colors.onErrorContainer
        : colors.onSurface;
    final iconBackground = action.destructive
        ? colors.errorContainer
        : colors.primaryContainer;
    final iconColor = action.destructive
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;
    final subtitle = action.subtitle?.trim();
    final semanticLabel = subtitle == null || subtitle.isEmpty
        ? action.title
        : '${action.title}，$subtitle';

    return Semantics(
      button: true,
      label: semanticLabel,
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
                      color: iconBackground,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(action.icon, size: 20, color: iconColor),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          action.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: action.destructive
                                  ? colors.onErrorContainer.withValues(
                                      alpha: 0.82,
                                    )
                                  : colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: action.destructive
                        ? colors.onErrorContainer.withValues(alpha: 0.72)
                        : colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> confirmPhotoAction(
  BuildContext context, {
  required String title,
  required String message,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colors = theme.colorScheme;
      return AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        backgroundColor: colors.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.xxl,
        ),
        titlePadding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.sm,
        ),
        contentPadding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          0,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        title: Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
        content: Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        actions: [
          AppButton.text(
            label: cancelLabel,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            height: 48,
          ),
          AppButton(
            label: confirmLabel,
            onPressed: () {
              if (destructive) HapticFeedback.heavyImpact();
              Navigator.of(dialogContext).pop(true);
            },
            variant: destructive
                ? AppButtonVariant.destructive
                : AppButtonVariant.primary,
            height: 48,
          ),
        ],
      );
    },
  );
  return result ?? false;
}
