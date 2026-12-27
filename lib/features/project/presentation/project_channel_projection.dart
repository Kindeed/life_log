import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/photo/domain/entities/photo_entry.dart';
import 'package:life_log/features/project/domain/entities/project_note_entry.dart';
import 'package:life_log/features/project/domain/entities/project_record_scope.dart';
import 'package:life_log/features/project/presentation/project_stage_summary.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';

/// A bounded, per-detail cache over immutable Cubit source snapshots.
/// Fold/scroll/theme changes do not scan, sort or format the source collections.
/// This is display projection caching, not database pagination.
class ProjectChannelProjectionCache {
  _SourceKey? _sourceKey;
  _ProjectSources? _sources;
  String? _stage;
  String? _type;
  ProjectChannelProjection? _projection;

  ProjectChannelProjection read({
    required int accountGeneration,
    required ProjectRecordScope scope,
    required List<String> stageNames,
    required List<PhotoEntry> photos,
    required List<EvidenceEntry> evidence,
    required List<ExpenseRecordEntry> expenses,
    required List<WorkLogEntry> trips,
    required List<ProjectNoteEntry> notes,
    required String? stage,
    required String type,
    bool exactIdentityOnly = false,
  }) {
    final key = _SourceKey(
      accountGeneration,
      scope,
      stageNames,
      photos,
      evidence,
      expenses,
      trips,
      notes,
      exactIdentityOnly,
    );
    if (_sourceKey != key) {
      _sourceKey = key;
      _sources = _ProjectSources(
        scope: scope,
        stageNames: stageNames,
        photos: photos,
        evidence: evidence,
        expenses: expenses,
        trips: trips,
        notes: notes,
        exactIdentityOnly: exactIdentityOnly,
      );
      _projection = null;
    }
    if (_projection == null || _stage != stage || _type != type) {
      _stage = stage;
      _type = type;
      _projection = ProjectChannelProjection._(_sources!, stage, type);
    }
    return _projection!;
  }
}

class ProjectChannelProjection {
  final _ProjectSources _sources;
  final List<PhotoEntry> photos;
  final List<EvidenceEntry> evidence;
  final List<ExpenseRecordEntry> expenses;
  final List<WorkLogEntry> trips;
  final List<ProjectNoteEntry> notes;
  final List<ProjectChannelMonth> months;

  ProjectChannelProjection._(
    _ProjectSources sources,
    String? stage,
    String type,
  ) : _sources = sources,
      photos = _atStage(sources.photos, stage, (e) => e.projectStageName),
      evidence = _atStage(sources.evidence, stage, (e) => e.projectStageName),
      expenses = _atStage(sources.expenses, stage, (e) => e.projectStageName),
      trips = _atStage(sources.trips, stage, (e) => e.projectStageName),
      notes = _atStage(sources.notes, stage, (e) => e.projectStageName),
      months = _directory(sources.records, stage, type);

  List<ExpenseRecordEntry> get allExpenses => _sources.expenses;
  List<PhotoEntry> get allPhotos => _sources.photos;
  List<EvidenceEntry> get allEvidence => _sources.evidence;
  List<WorkLogEntry> get allTrips => _sources.trips;
  List<ProjectNoteEntry> get allNotes => _sources.notes;
  List<ProjectStageSummary> get stageSummaries => _sources.stageSummaries;

  static List<T> _atStage<T>(
    List<T> entries,
    String? stage,
    String? Function(T) stageOf,
  ) => stage == null
      ? entries
      : List.unmodifiable(
          entries.where((e) => (stageOf(e)?.trim() ?? '') == stage),
        );

  static List<ProjectChannelMonth> _directory(
    List<ProjectChannelItem> records,
    String? stage,
    String type,
  ) {
    final months = <String, Map<String, List<ProjectChannelItem>>>{};
    for (final item in records) {
      if (stage != null && item.stage != stage) continue;
      if (type != '全部' && item.type != type) continue;
      months
          .putIfAbsent(item.dayKey.substring(0, 7), () => {})
          .putIfAbsent(item.dayKey, () => [])
          .add(item);
    }
    return List.unmodifiable([
      for (final month in months.entries)
        ProjectChannelMonth(month.key, [
          for (final day in month.value.entries)
            ProjectChannelDay(day.key, day.value),
        ]),
    ]);
  }
}

class ProjectChannelMonth {
  final String key;
  final List<ProjectChannelDay> days;
  final int recordCount;
  ProjectChannelMonth(this.key, List<ProjectChannelDay> days)
    : days = List.unmodifiable(days),
      recordCount = days.fold(0, (n, day) => n + day.items.length);
}

class ProjectChannelDay {
  final String key;
  final List<ProjectChannelItem> items;
  ProjectChannelDay(this.key, List<ProjectChannelItem> items)
    : items = List.unmodifiable(items);
}

class ProjectChannelItem {
  final Object record;
  final String type;
  final int id;
  final DateTime date;
  final DateTime createdAt;
  final String stage;
  final String dayKey;

  ProjectChannelItem._(
    this.record,
    this.type,
    this.id,
    this.date,
    this.createdAt,
    String? stage,
  ) : stage = stage?.trim() ?? '',
      dayKey = formatDateYmd(date);

  String get key => 'activity-$type-$id';

  factory ProjectChannelItem.from(Object record) => switch (record) {
    PhotoEntry e => ProjectChannelItem._(
      e,
      '照片',
      e.id,
      e.capturedAt ?? e.createdAt,
      e.createdAt,
      e.projectStageName,
    ),
    ExpenseRecordEntry e => ProjectChannelItem._(
      e,
      '费用',
      e.id,
      e.expenseDate,
      e.createdAt ?? e.expenseDate,
      e.projectStageName,
    ),
    EvidenceEntry e => ProjectChannelItem._(
      e,
      '凭证',
      e.id,
      e.evidenceDate,
      e.createdAt ?? e.evidenceDate,
      e.projectStageName,
    ),
    WorkLogEntry e => ProjectChannelItem._(
      e,
      '出差',
      e.id,
      e.date,
      e.createdAt ?? e.date,
      e.projectStageName,
    ),
    ProjectNoteEntry e => ProjectChannelItem._(
      e,
      '文字',
      e.id,
      e.date,
      e.createdAt,
      e.projectStageName,
    ),
    _ => throw ArgumentError.value(
      record,
      'record',
      'Unsupported project record',
    ),
  };
}

class _ProjectSources {
  final List<PhotoEntry> photos;
  final List<EvidenceEntry> evidence;
  final List<ExpenseRecordEntry> expenses;
  final List<WorkLogEntry> trips;
  final List<ProjectNoteEntry> notes;
  late final List<ProjectStageSummary> stageSummaries;
  late final List<ProjectChannelItem> records;

  _ProjectSources({
    required ProjectRecordScope scope,
    required List<String> stageNames,
    required List<PhotoEntry> photos,
    required List<EvidenceEntry> evidence,
    required List<ExpenseRecordEntry> expenses,
    required List<WorkLogEntry> trips,
    required List<ProjectNoteEntry> notes,
    required bool exactIdentityOnly,
  }) : photos = _sorted(
         photos.where(
           (e) => exactIdentityOnly
               ? projectRecordMatchesExactly(scope: scope, id: e.projectId)
               : scope.contains(name: e.projectName, id: e.projectId),
         ),
         (a, b) => (b.capturedAt ?? b.createdAt).compareTo(
           a.capturedAt ?? a.createdAt,
         ),
       ),
       evidence = _sorted(
         evidence.where(
           (e) => exactIdentityOnly
               ? projectRecordMatchesExactly(
                   scope: scope,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 )
               : scope.contains(
                   name: e.projectName,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 ),
         ),
         (a, b) => b.evidenceDate.compareTo(a.evidenceDate),
       ),
       expenses = _sorted(
         expenses.where(
           (e) => exactIdentityOnly
               ? projectRecordMatchesExactly(
                   scope: scope,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 )
               : scope.contains(
                   name: e.projectName,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 ),
         ),
         (a, b) => b.expenseDate.compareTo(a.expenseDate),
       ),
       trips = exactIdentityOnly
           ? List.unmodifiable(
               trips.where(
                 (e) => projectRecordMatchesExactly(
                   scope: scope,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 ),
               ),
             )
           : trips,
       notes = exactIdentityOnly
           ? List.unmodifiable(
               notes.where(
                 (e) => projectRecordMatchesExactly(
                   scope: scope,
                   id: e.projectId,
                   syncId: e.projectSyncId,
                 ),
               ),
             )
           : notes {
    stageSummaries = List.unmodifiable(
      projectStageSummaries(
        definitions: stageNames,
        photos: this.photos,
        evidence: this.evidence,
        expenses: this.expenses,
        trips: trips,
        notes: notes,
      ),
    );
    records = _sorted(
      <Object>[
        ...this.photos,
        ...this.evidence,
        ...this.expenses,
        ...trips,
        ...notes,
      ].map(ProjectChannelItem.from),
      (a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        final byCreated = b.createdAt.compareTo(a.createdAt);
        if (byCreated != 0) return byCreated;
        final byId = b.id.compareTo(a.id);
        return byId != 0 ? byId : a.type.compareTo(b.type);
      },
    );
  }

  static List<T> _sorted<T>(Iterable<T> entries, int Function(T, T) compare) =>
      List.unmodifiable(entries.toList()..sort(compare));
}

class _SourceKey {
  final int generation;
  final ProjectRecordScope scope;
  final List<Object> snapshots;
  final bool exactIdentityOnly;
  _SourceKey(
    this.generation,
    this.scope,
    Object stages,
    Object photos,
    Object evidence,
    Object expenses,
    Object trips,
    Object notes,
    this.exactIdentityOnly,
  ) : snapshots = [stages, photos, evidence, expenses, trips, notes];

  @override
  bool operator ==(Object other) {
    if (other is! _SourceKey ||
        generation != other.generation ||
        scope != other.scope ||
        exactIdentityOnly != other.exactIdentityOnly) {
      return false;
    }
    for (var i = 0; i < snapshots.length; i++) {
      if (!identical(snapshots[i], other.snapshots[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    generation,
    scope,
    exactIdentityOnly,
    Object.hashAll(snapshots.map(identityHashCode)),
  );
}

/// Exact local ID or synced identity. Never falls back to a display name.
bool projectRecordMatchesExactly({
  required ProjectRecordScope scope,
  int? id,
  String? syncId,
}) {
  final scopeSyncId = scope.syncId?.trim();
  final recordSyncId = syncId?.trim();
  if (recordSyncId?.isNotEmpty == true && scopeSyncId?.isNotEmpty == true) {
    return recordSyncId == scopeSyncId;
  }
  if (id != null) return scope.id != null && id == scope.id;
  return false;
}
