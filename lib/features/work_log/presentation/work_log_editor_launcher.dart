import 'package:flutter/material.dart';
import 'package:life_log/common/utils/date_utils.dart';
import 'package:life_log/common/widgets/app_bottom_sheet.dart';
import 'package:life_log/common/widgets/app_feedback.dart';
import 'package:life_log/common/widgets/app_page_route.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/work_log/application/load_work_log_edit_draft.dart';
import 'package:life_log/features/work_log/application/load_work_log_month.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/presentation/add_log_sheet.dart';
import 'package:life_log/features/work_log/presentation/log_edit_view.dart';

Future<void> openWorkLogEditorPage(
  BuildContext context, {
  required DateTime selectedDate,
  WorkLogEntry? existingEntry,
  WorkLogEntryType? initialType,
  ProjectEntry? initialProject,
  String? initialProjectStageName,
  List<WorkLogEntry>? dayEntries,
  Future<void> Function()? onSavedOrDeleted,
}) async {
  final draft = await _loadEditDraft(context, existingEntry);
  final dayInput = await _loadDayEntries(
    selectedDate,
    dayEntries: dayEntries,
    existingEntry: draft.entry,
  );
  if (!context.mounted) return;
  final dayFailure = dayInput.failure;
  if (dayFailure != null) {
    AppFeedback.capture(context).error('读取当天记录失败：${dayFailure.message}');
    return;
  }
  await Navigator.of(context).push<void>(
    appPageRoute<void>(
      context,
      LogEditView(
        selectedDate: selectedDate,
        existingEntry: draft.entry,
        existingAlreadyDirty: draft.alreadyDirty,
        dayEntries: dayInput.entries,
        initialType: initialType,
        initialProject: initialProject,
        initialProjectStageName: initialProjectStageName,
        onSavedOrDeleted: onSavedOrDeleted,
      ),
    ),
  );
}

Future<void> openWorkLogEditorSheet(
  BuildContext context, {
  required DateTime selectedDate,
  WorkLogEntry? existingEntry,
  WorkLogEntryType? initialType,
  ProjectEntry? initialProject,
  String? initialProjectStageName,
  List<WorkLogEntry>? dayEntries,
  Future<void> Function()? onSavedOrDeleted,
}) async {
  final draft = await _loadEditDraft(context, existingEntry);
  final dayInput = await _loadDayEntries(
    selectedDate,
    dayEntries: dayEntries,
    existingEntry: draft.entry,
  );
  if (!context.mounted) return;
  final dayFailure = dayInput.failure;
  if (dayFailure != null) {
    AppFeedback.capture(context).error('读取当天记录失败：${dayFailure.message}');
    return;
  }
  await showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => AddLogSheet(
      selectedDate: selectedDate,
      existingEntry: draft.entry,
      existingAlreadyDirty: draft.alreadyDirty,
      dayEntries: dayInput.entries,
      initialType: initialType,
      initialProject: initialProject,
      initialProjectStageName: initialProjectStageName,
      onSavedOrDeleted: onSavedOrDeleted,
    ),
  );
}

Future<_DayEntriesInput> _loadDayEntries(
  DateTime selectedDate, {
  List<WorkLogEntry>? dayEntries,
  WorkLogEntry? existingEntry,
}) async {
  List<WorkLogEntry> entries;
  if (dayEntries != null) {
    entries = List<WorkLogEntry>.of(dayEntries);
  } else if (serviceLocator.isRegistered<LoadWorkLogMonth>()) {
    final result = await serviceLocator<LoadWorkLogMonth>().call(selectedDate);
    final failure = result.failureOrNull;
    if (failure != null) {
      return _DayEntriesInput(failure: failure);
    }
    entries = List<WorkLogEntry>.of(
      result.valueOrNull?.entriesByDay[dateOnlyLocal(selectedDate)] ??
          const <WorkLogEntry>[],
    );
  } else {
    entries = <WorkLogEntry>[];
  }

  if (existingEntry != null &&
      !entries.any((entry) => entry.id == existingEntry.id)) {
    entries.add(existingEntry);
  }
  return _DayEntriesInput(entries: List<WorkLogEntry>.unmodifiable(entries));
}

Future<_EditorDraftInput> _loadEditDraft(
  BuildContext context,
  WorkLogEntry? existingEntry,
) async {
  if (existingEntry == null) {
    return const _EditorDraftInput(entry: null);
  }

  final result = await serviceLocator<LoadWorkLogEditDraft>().call(
    existingEntry.id,
  );
  final failure = result.failureOrNull;
  if (failure != null) {
    if (context.mounted) {
      AppFeedback.capture(context).error('读取工时编辑状态失败：${failure.message}');
    }
    return _EditorDraftInput(entry: existingEntry);
  }

  final draft = result.valueOrNull;
  if (draft == null) {
    return _EditorDraftInput(entry: existingEntry);
  }
  return _EditorDraftInput(
    entry: draft.entry,
    alreadyDirty: draft.alreadyDirty,
  );
}

final class _EditorDraftInput {
  final WorkLogEntry? entry;
  final bool alreadyDirty;

  const _EditorDraftInput({required this.entry, this.alreadyDirty = false});
}

final class _DayEntriesInput {
  final List<WorkLogEntry> entries;
  final AppFailure? failure;

  const _DayEntriesInput({this.entries = const <WorkLogEntry>[], this.failure});
}
