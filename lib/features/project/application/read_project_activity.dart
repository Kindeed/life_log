import 'package:life_log/features/project/domain/entities/project_note_entry.dart';
import 'package:life_log/features/project/domain/repositories/project_note_repository_port.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/domain/repositories/work_log_repository_port.dart';

class ProjectActivity {
  final List<ProjectNoteEntry> notes;
  final List<WorkLogEntry> trips;
  const ProjectActivity({this.notes = const [], this.trips = const []});
}

class ReadProjectActivity {
  final ProjectNoteRepositoryPort notes;
  final WorkLogRepositoryPort logs;
  const ReadProjectActivity(this.notes, this.logs);
  Stream<void> get noteChanges => notes.watchEntries();
  Stream<void> get tripChanges => logs.watchEntries();
  Object? get identity => notes.captureContext();
  Future<ProjectActivity> call() async {
    final token = identity;
    final source = notes;
    if (source is! ProjectNoteDirectoryPort) {
      throw UnsupportedError('未提供项目文字索引');
    }
    final result = await (
      (source as ProjectNoteDirectoryPort).readDirectoryNotes(),
      logs.getAllEntries(),
    ).wait;
    if (identity != token) throw StateError('账号或数据库已切换');
    return ProjectActivity(
      notes: result.$1,
      trips: result.$2
          .where((row) => row.type == WorkLogEntryType.businessTrip)
          .toList(growable: false),
    );
  }
}
