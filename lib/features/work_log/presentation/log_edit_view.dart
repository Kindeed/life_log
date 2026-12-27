import 'package:flutter/material.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/presentation/add_log_sheet.dart';

class LogEditView extends StatelessWidget {
  final DateTime selectedDate;
  final WorkLogEntry? existingEntry;
  final bool existingAlreadyDirty;
  final List<WorkLogEntry> dayEntries;
  final WorkLogEntryType? initialType;
  final ProjectEntry? initialProject;
  final String? initialProjectStageName;
  final Future<void> Function()? onSavedOrDeleted;

  const LogEditView({
    super.key,
    required this.selectedDate,
    this.existingEntry,
    this.existingAlreadyDirty = false,
    this.dayEntries = const <WorkLogEntry>[],
    this.initialType,
    this.initialProject,
    this.initialProjectStageName,
    this.onSavedOrDeleted,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AddLogSheet(
          selectedDate: selectedDate,
          existingEntry: existingEntry,
          existingAlreadyDirty: existingAlreadyDirty,
          dayEntries: dayEntries,
          initialType: initialType,
          initialProject: initialProject,
          initialProjectStageName: initialProjectStageName,
          asPage: true,
          onSavedOrDeleted: onSavedOrDeleted,
        ),
      ),
    );
  }
}
