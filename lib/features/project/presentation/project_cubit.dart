import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/core/state/coalesced_refresh.dart';
import 'package:life_log/core/state/latest_read_gate.dart';
import 'package:life_log/features/project/application/load_project_entries.dart';
import 'package:life_log/features/project/application/save_project_entry.dart';
import 'package:life_log/features/project/application/watch_project_entries.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';

enum ProjectReadStatus { initial, loading, ready, failure }

final class ProjectState extends Equatable {
  final ProjectReadStatus status;
  final List<ProjectEntry> entries;
  final int totalProjectCount;
  final AppFailure? failure;

  const ProjectState._({
    required this.status,
    required this.entries,
    required this.totalProjectCount,
    this.failure,
  });

  factory ProjectState.initial() {
    return ProjectState.ready(
      entries: const [],
      status: ProjectReadStatus.initial,
    );
  }

  factory ProjectState.ready({
    required List<ProjectEntry> entries,
    ProjectReadStatus status = ProjectReadStatus.ready,
    AppFailure? failure,
  }) {
    final stableEntries = List<ProjectEntry>.unmodifiable(entries);
    return ProjectState._(
      status: status,
      entries: stableEntries,
      totalProjectCount: stableEntries.length,
      failure: failure,
    );
  }

  ProjectState copyWith({
    ProjectReadStatus? status,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return ProjectState._(
      status: status ?? this.status,
      entries: entries,
      totalProjectCount: totalProjectCount,
      failure: clearFailure ? null : failure ?? this.failure,
    );
  }

  ProjectEntry? entryNamed(String name) {
    for (final entry in entries) {
      if (entry.name == name) return entry;
    }
    return null;
  }

  @override
  List<Object?> get props => [status, entries, totalProjectCount, failure];
}

final class ProjectCubit extends Cubit<ProjectState> {
  final LoadProjectEntries _loadEntries;
  final WatchProjectEntries _watchEntries;
  final SaveProjectEntry _saveEntry;
  final _reads = LatestReadGate();
  StreamSubscription<void>? _entriesSubscription;
  late var _watchRefresh = CoalescedRefresh(
    refresh: () => loadEntries(background: true),
  );

  ProjectCubit({
    required LoadProjectEntries loadEntries,
    required WatchProjectEntries watchEntries,
    required SaveProjectEntry saveEntry,
  }) : _loadEntries = loadEntries,
       _watchEntries = watchEntries,
       _saveEntry = saveEntry,
       super(ProjectState.initial());

  void start() {
    if (_entriesSubscription != null) return;

    unawaited(loadEntries());
    _entriesSubscription = _watchEntries().listen((_) {
      _watchRefresh.schedule();
    });
  }

  int get readRevision => _reads.version;
  Future<void> get readsSettled => _reads.settled;

  void clearForAccountChange() {
    if (isClosed || _reads.isDisposed) return;
    _reads.invalidate();
    _watchRefresh.dispose();
    _watchRefresh = CoalescedRefresh(
      refresh: () => loadEntries(background: true),
    );
    emit(
      ProjectState.ready(entries: const [], status: ProjectReadStatus.loading),
    );
  }

  Future<void> loadEntries({bool background = false}) async {
    if (isClosed || _reads.isDisposed) return;
    final requestId = _reads.begin();
    if (!background || state.status != ProjectReadStatus.ready) {
      emit(
        state.copyWith(status: ProjectReadStatus.loading, clearFailure: true),
      );
    }

    try {
      final result = await _loadEntries();
      if (isClosed || !_reads.isCurrent(requestId)) return;
      result.when(
        success: (entries) {
          emit(ProjectState.ready(entries: entries));
        },
        failure: (failure) {
          emit(
            state.copyWith(status: ProjectReadStatus.failure, failure: failure),
          );
        },
      );
    } finally {
      _reads.finish(requestId);
    }
  }

  Future<AppFailure?> saveCoverPath(
    ProjectEntry entry, {
    required String? localCoverPath,
    required String? coverImagePath,
  }) async {
    try {
      final result = await _saveEntry.saveCoverPath(
        entry,
        localCoverPath: localCoverPath,
        coverImagePath: coverImagePath,
      );
      final failure = result.failureOrNull;
      if (failure != null) return failure;
    } catch (error, stackTrace) {
      return AppFailure(
        code: 'project/save-cover',
        message: error.toString(),
        cause: error,
        stackTrace: stackTrace,
      );
    }
    await loadEntries();
    return null;
  }

  Future<AppFailure?> saveStageNames(
    ProjectEntry entry,
    List<String> stageNames,
  ) async {
    final current =
        state.entries.where((p) => p.id == entry.id).firstOrNull ?? entry;
    final proposed = _normalizeStageNames(stageNames);
    final keys = proposed.map((name) => name.toLowerCase()).toSet();
    final completeOrder = current.stageNames.every(
      (name) => keys.contains(name.toLowerCase()),
    );
    final result = await _saveEntry(
      ProjectEntry(
        id: current.id,
        syncId: current.syncId,
        name: current.name,
        status: current.status,
        isLocalArchive: current.isLocalArchive,
        stageNames: _normalizeStageNames([
          if (!completeOrder) ...current.stageNames,
          ...proposed,
          if (completeOrder) ...current.stageNames,
        ]),
        localCoverPath: current.localCoverPath,
        coverImagePath: current.coverImagePath,
      ),
    );
    final failure = result.failureOrNull;
    if (failure != null) return failure;
    await loadEntries();
    return null;
  }

  Future<String?> updateDetails(
    ProjectEntry original,
    String name,
    ProjectEntryStatus status,
  ) async {
    if (original.isLocalArchive || isClosed) return '本地保留的项目不可修改';
    if (name.trim().isEmpty) return '请填写项目名称';
    final latest = state.entries
        .where((entry) => entry.id == original.id)
        .firstOrNull;
    if (latest != original) return '项目资料已变化，请重新打开';
    if (name != original.name &&
        state.entries.any(
          (entry) =>
              entry.id != original.id &&
              entry.name.trim().toLowerCase() == name.trim().toLowerCase(),
        )) {
      return '已有同名项目，请换个名称';
    }
    final result = await _saveEntry(
      ProjectEntry(
        id: original.id,
        syncId: original.syncId,
        name: name.trim(),
        status: status,
        stageNames: original.stageNames,
        localCoverPath: original.localCoverPath,
        coverImagePath: original.coverImagePath,
      ),
    );
    if (result.failureOrNull != null) return result.failureOrNull!.message;
    await loadEntries(background: true);
    return null;
  }

  Future<AppFailure?> saveStatus(
    ProjectEntry entry,
    ProjectEntryStatus status,
  ) async {
    final result = await _saveEntry(
      ProjectEntry(
        id: entry.id,
        syncId: entry.syncId,
        name: entry.name,
        status: status,
        isLocalArchive: entry.isLocalArchive,
        stageNames: entry.stageNames,
        localCoverPath: entry.localCoverPath,
        coverImagePath: entry.coverImagePath,
      ),
    );
    final failure = result.failureOrNull;
    if (failure != null) return failure;
    await loadEntries(background: true);
    return null;
  }

  @override
  Future<void> close() async {
    _reads.dispose();
    _watchRefresh.dispose();
    await _entriesSubscription?.cancel();
    return super.close();
  }
}

List<String> _normalizeStageNames(Iterable<String> values) {
  final seen = <String>{};
  final result = <String>[];
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) continue;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) result.add(trimmed);
  }
  return result;
}
