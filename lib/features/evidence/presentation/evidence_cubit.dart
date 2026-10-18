import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/core/state/coalesced_refresh.dart';
import 'package:life_log/core/state/latest_read_gate.dart';
import 'package:life_log/features/evidence/application/load_evidence_entries.dart';
import 'package:life_log/features/evidence/application/watch_evidence_entries.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry_stats.dart';

enum EvidenceStatus { initial, loading, ready, failure }

enum EvidenceSortMode { recent, amount, project }

final class EvidenceProjectSummary extends Equatable {
  final String projectName;
  final List<EvidenceEntry> items;

  EvidenceProjectSummary({
    required this.projectName,
    required List<EvidenceEntry> items,
  }) : items = List.unmodifiable(items);

  EvidenceEntry get latest => items.first;
  int get count => items.length;
  double get pendingAmount => pendingAmountsByCurrency['CNY'] ?? 0;
  double get reimbursedAmount => reimbursedAmountsByCurrency['CNY'] ?? 0;
  late final Map<String, double> pendingAmountsByCurrency =
      items.pendingAmountsByCurrency;
  late final Map<String, double> reimbursedAmountsByCurrency =
      items.reimbursedAmountsByCurrency;

  @override
  List<Object?> get props => [projectName, items];
}

final class EvidenceState extends Equatable {
  final EvidenceStatus status;
  final List<EvidenceEntry> entries;
  final List<EvidenceProjectSummary> projectSummaries;
  final List<EvidenceProjectSummary> filteredProjectSummaries;
  final String searchQuery;
  final EvidenceSortMode sortMode;
  final int totalEvidenceCount;
  final double totalPendingAmount;
  final AppFailure? failure;

  const EvidenceState._({
    required this.status,
    required this.entries,
    required this.projectSummaries,
    required this.filteredProjectSummaries,
    required this.searchQuery,
    required this.sortMode,
    required this.totalEvidenceCount,
    required this.totalPendingAmount,
    this.failure,
  });

  factory EvidenceState.initial() {
    return EvidenceState.ready(
      entries: const [],
      searchQuery: '',
      sortMode: EvidenceSortMode.recent,
      status: EvidenceStatus.initial,
    );
  }

  factory EvidenceState.ready({
    required List<EvidenceEntry> entries,
    required String searchQuery,
    required EvidenceSortMode sortMode,
    EvidenceStatus status = EvidenceStatus.ready,
    AppFailure? failure,
  }) {
    final stableEntries = List<EvidenceEntry>.unmodifiable(entries);
    final summaries = _projectSummaries(stableEntries, sortMode);
    final filtered = _filteredProjectSummaries(summaries, searchQuery);
    return EvidenceState._(
      status: status,
      entries: stableEntries,
      projectSummaries: List<EvidenceProjectSummary>.unmodifiable(summaries),
      filteredProjectSummaries: List<EvidenceProjectSummary>.unmodifiable(
        filtered,
      ),
      searchQuery: searchQuery,
      sortMode: sortMode,
      totalEvidenceCount: stableEntries.length,
      totalPendingAmount: stableEntries.totalPendingAmount,
      failure: failure,
    );
  }

  EvidenceState copyWith({
    EvidenceStatus? status,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return EvidenceState._(
      status: status ?? this.status,
      entries: entries,
      projectSummaries: projectSummaries,
      filteredProjectSummaries: filteredProjectSummaries,
      searchQuery: searchQuery,
      sortMode: sortMode,
      totalEvidenceCount: totalEvidenceCount,
      totalPendingAmount: totalPendingAmount,
      failure: clearFailure ? null : failure ?? this.failure,
    );
  }

  List<EvidenceEntry> entriesForProject(String projectName) {
    return entries.where((entry) => entry.projectName == projectName).toList()
      ..sort((a, b) => b.evidenceDate.compareTo(a.evidenceDate));
  }

  double pendingAmountForProject(String projectName) {
    return entriesForProject(projectName).totalPendingAmount;
  }

  Map<String, double> get pendingAmountsByCurrency =>
      entries.pendingAmountsByCurrency;

  static List<EvidenceProjectSummary> _projectSummaries(
    List<EvidenceEntry> entries,
    EvidenceSortMode sortMode,
  ) {
    final groups = <String, List<EvidenceEntry>>{};
    for (final entry in entries) {
      groups.putIfAbsent(entry.projectName, () => []).add(entry);
    }

    final summaries = groups.entries.map((entry) {
      final items = entry.value.toList()
        ..sort((a, b) => b.evidenceDate.compareTo(a.evidenceDate));
      return EvidenceProjectSummary(projectName: entry.key, items: items);
    }).toList();

    switch (sortMode) {
      case EvidenceSortMode.recent:
        summaries.sort(
          (a, b) => b.latest.evidenceDate.compareTo(a.latest.evidenceDate),
        );
        break;
      case EvidenceSortMode.amount:
        summaries.sort((a, b) {
          final aCodes = a.pendingAmountsByCurrency.keys.toList()..sort();
          final bCodes = b.pendingAmountsByCurrency.keys.toList()..sort();
          final aCode = aCodes.isEmpty ? 'CNY' : aCodes.first;
          final bCode = bCodes.isEmpty ? 'CNY' : bCodes.first;
          final byCurrency = aCode.compareTo(bCode);
          if (byCurrency != 0) return byCurrency;
          final byAmount = (b.pendingAmountsByCurrency[bCode] ?? 0).compareTo(
            a.pendingAmountsByCurrency[aCode] ?? 0,
          );
          return byAmount != 0
              ? byAmount
              : a.projectName.compareTo(b.projectName);
        });
        break;
      case EvidenceSortMode.project:
        summaries.sort((a, b) => a.projectName.compareTo(b.projectName));
        break;
    }
    return summaries;
  }

  static List<EvidenceProjectSummary> _filteredProjectSummaries(
    List<EvidenceProjectSummary> summaries,
    String query,
  ) {
    final lowerQuery = query.trim().toLowerCase();
    if (lowerQuery.isEmpty) return summaries;
    return summaries
        .where(
          (summary) => summary.projectName.toLowerCase().contains(lowerQuery),
        )
        .toList();
  }

  @override
  List<Object?> get props => [
    status,
    entries,
    projectSummaries,
    filteredProjectSummaries,
    searchQuery,
    sortMode,
    totalEvidenceCount,
    totalPendingAmount,
    failure,
  ];
}

final class EvidenceCubit extends Cubit<EvidenceState> {
  final LoadEvidenceEntries _loadEntries;
  final WatchEvidenceEntries _watchEntries;
  final _reads = LatestReadGate();
  StreamSubscription<void>? _entriesSubscription;
  late var _watchRefresh = CoalescedRefresh(
    refresh: () => loadEntries(background: true),
  );

  EvidenceCubit({
    required LoadEvidenceEntries loadEntries,
    required WatchEvidenceEntries watchEntries,
  }) : _loadEntries = loadEntries,
       _watchEntries = watchEntries,
       super(EvidenceState.initial());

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
      EvidenceState.ready(
        entries: const [],
        searchQuery: state.searchQuery,
        sortMode: state.sortMode,
        status: EvidenceStatus.loading,
      ),
    );
  }

  Future<void> loadEntries({bool background = false}) async {
    if (isClosed || _reads.isDisposed) return;
    final requestId = _reads.begin();
    if (!background || state.status != EvidenceStatus.ready) {
      emit(state.copyWith(status: EvidenceStatus.loading, clearFailure: true));
    }

    try {
      final result = await _loadEntries();
      if (isClosed || !_reads.isCurrent(requestId)) return;
      result.when(
        success: (entries) {
          emit(
            EvidenceState.ready(
              entries: entries,
              searchQuery: state.searchQuery,
              sortMode: state.sortMode,
            ),
          );
        },
        failure: (failure) {
          emit(
            state.copyWith(status: EvidenceStatus.failure, failure: failure),
          );
        },
      );
    } finally {
      _reads.finish(requestId);
    }
  }

  void updateSearch(String value) {
    emit(
      EvidenceState.ready(
        entries: state.entries,
        searchQuery: value,
        sortMode: state.sortMode,
      ),
    );
  }

  void setSortMode(EvidenceSortMode sortMode) {
    emit(
      EvidenceState.ready(
        entries: state.entries,
        searchQuery: state.searchQuery,
        sortMode: sortMode,
      ),
    );
  }

  @override
  Future<void> close() async {
    _reads.dispose();
    _watchRefresh.dispose();
    await _entriesSubscription?.cancel();
    return super.close();
  }
}
