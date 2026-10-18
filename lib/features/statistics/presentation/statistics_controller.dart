import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:life_log/common/utils/formatters.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/evidence/application/watch_evidence_entries.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry_stats.dart';
import 'package:life_log/features/evidence/domain/repositories/evidence_repository_port.dart';
import 'package:life_log/features/expense/application/watch_expense_record_entries.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry_stats.dart';
import 'package:life_log/features/expense/domain/repositories/expense_record_repository_port.dart';
import 'package:life_log/features/subscription/application/watch_subscription_entries.dart';
import 'package:life_log/features/subscription/domain/entities/subscription_entry.dart';
import 'package:life_log/features/subscription/domain/entities/subscription_entry_stats.dart';
import 'package:life_log/features/subscription/domain/entities/subscription_currency.dart';
import 'package:life_log/features/subscription/domain/entities/subscription_exchange_rates.dart';
import 'package:life_log/features/subscription/domain/services/subscription_exchange_rate_reader.dart';
import 'package:life_log/features/subscription/domain/repositories/subscription_repository_port.dart';
import 'package:life_log/features/work_log/application/watch_work_log_entries.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry_stats.dart';
import 'package:life_log/features/work_log/domain/repositories/work_log_repository_port.dart';
import 'package:life_log/common/services/log_service.dart';

enum StatisticsRefreshSource {
  workLogs,
  subscriptions,
  evidence,
  expenseRecords,
}

enum StatisticsSourceStatus { idle, loading, ready, failed }

class StatisticsController extends ChangeNotifier {
  StatisticsController({
    Future<List<WorkLogEntry>> Function()? getAllWorkLogEntries,
    Stream<void> Function()? watchWorkLogEntries,
    Future<List<SubscriptionEntry>> Function()? getAllSubscriptions,
    Stream<void> Function()? watchSubscriptionEntries,
    Future<List<EvidenceEntry>> Function()? getAllEvidence,
    Stream<void> Function()? watchEvidenceEntries,
    Future<List<ExpenseRecordEntry>> Function()? getAllExpenseRecords,
    Stream<void> Function()? watchExpenseRecordEntries,
    SubscriptionExchangeRateReader? exchangeRateReader,
    Stream<void> Function()? watchScope,
  }) : _getAllWorkLogEntries =
           getAllWorkLogEntries ??
           (() => serviceLocator<WorkLogRepositoryPort>().getAllEntries()),
       _watchWorkLogEntries =
           watchWorkLogEntries ??
           (() => serviceLocator<WatchWorkLogEntries>()()),
       _getAllSubscriptions =
           getAllSubscriptions ??
           (() => serviceLocator<SubscriptionRepositoryPort>().getAllEntries()),
       _watchSubscriptionEntries =
           watchSubscriptionEntries ??
           (() => serviceLocator<WatchSubscriptionEntries>()()),
       _exchangeRateReader =
           exchangeRateReader ??
           (serviceLocator.isRegistered<SubscriptionExchangeRateReader>()
               ? serviceLocator<SubscriptionExchangeRateReader>()
               : null),
       _getAllEvidence =
           getAllEvidence ??
           (() => serviceLocator<EvidenceRepositoryPort>().getAllEntries()),
       _watchEvidenceEntries =
           watchEvidenceEntries ??
           (() => serviceLocator<WatchEvidenceEntries>()()),
       _getAllExpenseRecords =
           getAllExpenseRecords ??
           (() =>
               serviceLocator<ExpenseRecordRepositoryPort>().getAllEntries()),
       _watchScope = watchScope ?? (() => const Stream<void>.empty()),
       _watchExpenseRecordEntries =
           watchExpenseRecordEntries ??
           (() => serviceLocator<WatchExpenseRecordEntries>()());

  DateTime selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  double workHours = 0;
  int workDays = 0;
  int tripDays = 0;
  int restDays = 0;

  double selectedMonthSubCost = 0;
  double selectedMonthExpenseRecordCost = 0;
  Map<String, double> selectedMonthExpensesByCurrency = const {};
  double selectedMonthTotalCost = 0;
  double yearSubCost = 0;

  double reimbursedAmount = 0;
  double unreimbursedAmount = 0;
  double evidenceReimbursedAmount = 0;
  double evidenceUnreimbursedAmount = 0;
  Map<String, double> evidencePendingByCurrency = const {};
  Map<String, double> evidenceReimbursedByCurrency = const {};
  List<DailyWorkStat> dailyWorkStats = const [];

  StreamSubscription? _logSub;
  StreamSubscription? _subSub;
  StreamSubscription? _evidenceSub;
  StreamSubscription? _expenseRecordSub;
  StreamSubscription<void>? _scopeSub;
  final Stream<void> Function() _watchScope;
  int _scopeGeneration = 0;
  bool _disposed = false;
  List<WorkLogEntry> _workLogEntries = const [];
  List<SubscriptionEntry> _subs = const [];
  SubscriptionExchangeRates _subscriptionRates =
      SubscriptionExchangeRates.cnyOnly(DateTime.now());
  List<EvidenceEntry> _evidence = const [];
  List<ExpenseRecordEntry> _expenseRecords = const [];
  final Future<List<WorkLogEntry>> Function() _getAllWorkLogEntries;
  final Stream<void> Function() _watchWorkLogEntries;
  final Future<List<SubscriptionEntry>> Function() _getAllSubscriptions;
  final Stream<void> Function() _watchSubscriptionEntries;
  final SubscriptionExchangeRateReader? _exchangeRateReader;
  final Future<List<EvidenceEntry>> Function() _getAllEvidence;
  final Stream<void> Function() _watchEvidenceEntries;
  final Future<List<ExpenseRecordEntry>> Function() _getAllExpenseRecords;
  final Stream<void> Function() _watchExpenseRecordEntries;
  var _refreshGate = _RefreshGate<StatisticsRefreshSource>();
  bool _started = false;
  final Map<StatisticsRefreshSource, StatisticsSourceStatus> _sourceStatuses = {
    for (final source in StatisticsRefreshSource.values)
      source: StatisticsSourceStatus.idle,
  };
  final Map<StatisticsRefreshSource, String?> _sourceErrors = {
    for (final source in StatisticsRefreshSource.values) source: null,
  };
  final Map<StatisticsRefreshSource, bool> _sourceHasData = {
    for (final source in StatisticsRefreshSource.values) source: false,
  };

  String lastUpdated = '';

  StatisticsSourceStatus statusFor(StatisticsRefreshSource source) =>
      _sourceStatuses[source]!;

  String? errorFor(StatisticsRefreshSource source) => _sourceErrors[source];

  bool hasDataFor(StatisticsRefreshSource source) =>
      _sourceHasData[source] ?? false;

  bool get isRefreshing => _sourceStatuses.values.any(
    (status) => status == StatisticsSourceStatus.loading,
  );

  Future<void> retrySource(StatisticsRefreshSource source) => _disposed
      ? Future.value()
      : _refreshGate.run({source}, _refreshChangedSources);

  void start() {
    if (_started) return;
    _started = true;
    LogService.to.debug('Stats', 'Controller Init');
    _scopeSub = _watchScope().listen((_) => _scopeChanged());
    refreshStats();

    _logSub = _watchWorkLogEntries().listen((_) {
      LogService.to.debug('Stats', 'WorkLogs Changed');
      _refreshStatsFromWatch(
        StatisticsRefreshSource.workLogs,
        reason: 'work logs',
      );
    });

    _subSub = _watchSubscriptionEntries().listen((_) {
      LogService.to.debug('Stats', 'Subscriptions Changed');
      _refreshStatsFromWatch(
        StatisticsRefreshSource.subscriptions,
        reason: 'subscriptions',
      );
    });

    _evidenceSub = _watchEvidenceEntries().listen((_) {
      LogService.to.debug('Stats', 'Evidence Changed');
      _refreshStatsFromWatch(
        StatisticsRefreshSource.evidence,
        reason: 'evidence',
      );
    });

    _expenseRecordSub = _watchExpenseRecordEntries().listen((_) {
      LogService.to.debug('Stats', 'ExpenseRecords Changed');
      _refreshStatsFromWatch(
        StatisticsRefreshSource.expenseRecords,
        reason: 'expense records',
      );
    });
  }

  @override
  void dispose() {
    LogService.to.debug('Stats', 'Controller Close');
    _logSub?.cancel();
    _subSub?.cancel();
    _evidenceSub?.cancel();
    _expenseRecordSub?.cancel();
    _scopeSub?.cancel();
    _disposed = true;
    _scopeGeneration++;
    _refreshGate.invalidate();
    super.dispose();
  }

  void _scopeChanged() {
    if (_disposed) return;
    _scopeGeneration++;
    _refreshGate.invalidate();
    _refreshGate = _RefreshGate<StatisticsRefreshSource>();
    _workLogEntries = const [];
    _subs = const [];
    _evidence = const [];
    _expenseRecords = const [];
    _subscriptionRates = SubscriptionExchangeRates.cnyOnly(DateTime.now());
    for (final source in StatisticsRefreshSource.values) {
      _sourceStatuses[source] = StatisticsSourceStatus.idle;
      _sourceErrors[source] = null;
      _sourceHasData[source] = false;
    }
    _calculateAllStats();
    unawaited(refreshStats());
  }

  Future<void> refreshStats() async {
    if (_disposed) return;
    return _refreshGate.run(
      StatisticsRefreshSource.values.toSet(),
      _refreshChangedSources,
    );
  }

  Future<void> refreshChangedSourcesForTest(
    Set<StatisticsRefreshSource> sources,
  ) {
    return _refreshGate.run(sources, _refreshChangedSources);
  }

  void _refreshStatsFromWatch(
    StatisticsRefreshSource source, {
    required String reason,
  }) {
    unawaited(_refreshGate.run({source}, _refreshChangedSources));
    LogService.to.debug('Stats', 'Queued stats refresh from $reason');
  }

  Future<void> _refreshChangedSources(
    Set<StatisticsRefreshSource> sources,
  ) async {
    final generation = _scopeGeneration;
    if (_disposed) return;
    for (final source in sources) {
      if (_sourceStatuses[source] != StatisticsSourceStatus.loading) {
        _sourceStatuses[source] = StatisticsSourceStatus.loading;
        _sourceErrors[source] = null;
      }
    }
    if (!_disposed) notifyListeners();

    for (final source in StatisticsRefreshSource.values) {
      if (!sources.contains(source)) continue;
      final loaded = await _loadStatsSource(source, generation);
      if (_disposed || generation != _scopeGeneration) return;
      if (!loaded) continue;
      switch (source) {
        case StatisticsRefreshSource.workLogs:
          _calculateWorkStats();
        case StatisticsRefreshSource.subscriptions:
          _calculateSubscriptionStats();
        case StatisticsRefreshSource.evidence:
          _calculateEvidenceStats();
        case StatisticsRefreshSource.expenseRecords:
          _calculateExpenseRecordStats();
      }
    }
  }

  Future<bool> _loadStatsSource(
    StatisticsRefreshSource source,
    int generation,
  ) async {
    bool current() => !_disposed && generation == _scopeGeneration;
    try {
      switch (source) {
        case StatisticsRefreshSource.workLogs:
          final entries = await _getAllWorkLogEntries();
          if (!current()) return false;
          _workLogEntries = entries;
          _sourceStatuses[source] = StatisticsSourceStatus.ready;
          _sourceHasData[source] = true;
          return true;
        case StatisticsRefreshSource.subscriptions:
          final entries = await _getAllSubscriptions();
          if (!current()) return false;
          var rates = _subscriptionRates;
          if (_exchangeRateReader != null &&
              entries.any(
                (entry) =>
                    entry.currency != SubscriptionCurrency.cny &&
                    (entry.price ?? 0) > 0,
              )) {
            try {
              rates = await _exchangeRateReader.load(DateTime.now());
            } catch (_) {
              rates = rates.copyWith(fromCache: true, warning: '汇率更新失败，保留已有汇率');
            }
          }
          if (!current()) return false;
          _subs = entries;
          _subscriptionRates = rates;
          _sourceStatuses[source] = StatisticsSourceStatus.ready;
          _sourceHasData[source] = true;
          return true;
        case StatisticsRefreshSource.evidence:
          final entries = await _getAllEvidence();
          if (!current()) return false;
          _evidence = entries;
          _sourceStatuses[source] = StatisticsSourceStatus.ready;
          _sourceHasData[source] = true;
          return true;
        case StatisticsRefreshSource.expenseRecords:
          final entries = await _getAllExpenseRecords();
          if (!current()) return false;
          _expenseRecords = entries;
          _sourceStatuses[source] = StatisticsSourceStatus.ready;
          _sourceHasData[source] = true;
          return true;
      }
    } catch (e, stackTrace) {
      if (current()) {
        _sourceStatuses[source] = StatisticsSourceStatus.failed;
        _sourceErrors[source] = e.toString();
        LogService.to.error('Stats', '刷新统计数据失败($source): $e', stackTrace);
        notifyListeners();
      }
      return false;
    }
  }

  String get selectedMonthLabel {
    final month = selectedMonth;
    return "${month.year}年${month.month}月";
  }

  ReimbursementStats get tripReimbursement => ReimbursementStats(
    pending: unreimbursedAmount,
    reimbursed: reimbursedAmount,
  );

  ReimbursementStats get evidenceReimbursement => ReimbursementStats(
    pending: evidenceUnreimbursedAmount,
    reimbursed: evidenceReimbursedAmount,
  );

  Map<String, ReimbursementStats> get evidenceReimbursementsByCurrency {
    final codes = {
      ...evidencePendingByCurrency.keys,
      ...evidenceReimbursedByCurrency.keys,
    }.toList()..sort();
    return Map.unmodifiable({
      for (final code in codes)
        code: ReimbursementStats(
          pending: evidencePendingByCurrency[code] ?? 0,
          reimbursed: evidenceReimbursedByCurrency[code] ?? 0,
        ),
    });
  }

  String get subscriptionEstimateNote {
    final missing =
        _subs
            .where((entry) => entry.yearlyCost > 0)
            .currenciesWithoutRates(_subscriptionRates)
            .map((currency) => currency.code)
            .toList()
          ..sort();
    return [
      '订阅为人民币估算',
      if (missing.isNotEmpty) '缺少 ${missing.join('/')} 汇率，未计入估算',
      if (_subscriptionRates.warning != null) _subscriptionRates.warning!,
      if (_subs.any(
        (entry) =>
            entry.currency != SubscriptionCurrency.cny && entry.yearlyCost > 0,
      ))
        '${_subscriptionRates.rateDate.month}月${_subscriptionRates.rateDate.day}日汇率',
    ].join(' · ');
  }

  bool get isCurrentMonth {
    final now = DateTime.now();
    final month = selectedMonth;
    return month.year == now.year && month.month == now.month;
  }

  void previousMonth() {
    final month = selectedMonth;
    selectedMonth = DateTime(month.year, month.month - 1);
    _calculateAllStats();
  }

  void nextMonth() {
    final month = selectedMonth;
    selectedMonth = DateTime(month.year, month.month + 1);
    _calculateAllStats();
  }

  void resetToCurrentMonth() {
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month);
    _calculateAllStats();
  }

  void _touchLastUpdated() {
    final now = DateTime.now();
    lastUpdated =
        "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";
    LogService.to.debug('Stats', 'Recalculated at $lastUpdated');
  }

  void _calculateAllStats() {
    _touchLastUpdated();
    _calculateWorkStats(updateTimestamp: false, notify: false);
    _calculateEvidenceStats(updateTimestamp: false, notify: false);
    _calculateSubscriptionStats(updateTimestamp: false, notify: false);
    _calculateExpenseRecordStats(updateTimestamp: false, notify: false);
    _calculateSelectedMonthTotalCost();
    notifyListeners();
  }

  void _calculateWorkStats({bool updateTimestamp = true, bool notify = true}) {
    if (updateTimestamp) _touchLastUpdated();
    final month = selectedMonth;
    final monthLogs = _workLogEntries.inMonth(month).toList();

    reimbursedAmount = monthLogs.totalReimbursedAmount;
    unreimbursedAmount = monthLogs.totalUnreimbursedAmount;

    final monthStats = _workLogEntries.getMonthSummary(month);
    workHours = monthStats.workHours;
    workDays = monthStats.workDays;
    tripDays = monthStats.tripDays;
    restDays = monthStats.restDays;
    dailyWorkStats = _buildDailyWorkStats(month, monthLogs);
    if (notify) notifyListeners();
  }

  void _calculateEvidenceStats({
    bool updateTimestamp = true,
    bool notify = true,
  }) {
    if (updateTimestamp) _touchLastUpdated();
    final monthEvidence = _evidence.inMonth(selectedMonth).toList();
    evidencePendingByCurrency = monthEvidence.pendingAmountsByCurrency;
    evidenceReimbursedByCurrency = monthEvidence.reimbursedAmountsByCurrency;
    evidenceReimbursedAmount = monthEvidence.totalReimbursedAmount;
    evidenceUnreimbursedAmount = monthEvidence.totalPendingAmount;
    if (notify) notifyListeners();
  }

  void _calculateSubscriptionStats({
    bool updateTimestamp = true,
    bool notify = true,
  }) {
    if (updateTimestamp) _touchLastUpdated();
    final month = selectedMonth;
    selectedMonthSubCost = _subs.totalCostForMonthInCny(
      month,
      _subscriptionRates,
    );
    yearSubCost = _subs.totalYearlyCostInCny(_subscriptionRates);
    _calculateSelectedMonthTotalCost();
    if (notify) notifyListeners();
  }

  void _calculateExpenseRecordStats({
    bool updateTimestamp = true,
    bool notify = true,
  }) {
    if (updateTimestamp) _touchLastUpdated();
    selectedMonthExpensesByCurrency = _expenseRecords
        .inMonth(selectedMonth)
        .totalAmountsByCurrency;
    selectedMonthExpenseRecordCost =
        selectedMonthExpensesByCurrency['CNY'] ?? 0;
    _calculateSelectedMonthTotalCost();
    if (notify) notifyListeners();
  }

  void _calculateSelectedMonthTotalCost() {
    selectedMonthTotalCost = sumMoneyValues([
      selectedMonthSubCost,
      selectedMonthExpenseRecordCost,
    ]);
  }

  List<DailyWorkStat> _buildDailyWorkStats(
    DateTime month,
    List<WorkLogEntry> monthLogs,
  ) {
    final latestLogsByDay = monthLogs.latestByLocalDate();
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;

    return List.generate(daysInMonth, (index) {
      final day = index + 1;
      final log = latestLogsByDay[DateTime(month.year, month.month, day)];
      if (log == null) {
        return DailyWorkStat(
          date: DateTime(month.year, month.month, day),
          overtimeHours: 0.0,
          hasWork: false,
          hasTrip: false,
          hasLeave: false,
          hasRest: false,
        );
      }

      return DailyWorkStat(
        date: DateTime(month.year, month.month, day),
        overtimeHours: log.type == WorkLogEntryType.work
            ? (log.overtimeHours ?? 0.0)
            : 0.0,
        hasWork: log.type == WorkLogEntryType.work,
        hasTrip: log.type == WorkLogEntryType.businessTrip,
        hasLeave: log.type == WorkLogEntryType.leave,
        hasRest: log.type == WorkLogEntryType.rest,
      );
    });
  }
}

class DailyWorkStat {
  final DateTime date;
  final double overtimeHours;
  final bool hasWork;
  final bool hasTrip;
  final bool hasLeave;
  final bool hasRest;

  const DailyWorkStat({
    required this.date,
    required this.overtimeHours,
    required this.hasWork,
    required this.hasTrip,
    required this.hasLeave,
    required this.hasRest,
  });

  bool get hasAnyStatus => hasWork || hasTrip || hasLeave || hasRest;

  int get statusCount =>
      [hasWork, hasTrip, hasLeave, hasRest].where((value) => value).length;
}

class ReimbursementStats {
  final double pending;
  final double reimbursed;

  const ReimbursementStats({required this.pending, required this.reimbursed});

  double get total => sumMoneyValues([pending, reimbursed]);
}

class _RefreshGate<T> {
  static const _maxRunsPerDrain = 8;

  Future<void>? _inFlight;
  final Set<T> _pending = {};
  bool _invalidated = false;

  void invalidate() {
    _invalidated = true;
    _pending.clear();
  }

  Future<void> run(Set<T> requested, Future<void> Function(Set<T>) operation) {
    if (_invalidated) return Future.value();
    _pending.addAll(requested);
    final activeRefresh = _inFlight;
    if (activeRefresh != null) {
      return activeRefresh;
    }

    final completer = Completer<void>();
    _inFlight = completer.future;
    unawaited(
      _runLoop(operation).then(completer.complete).catchError((error, stack) {
        completer.completeError(error, stack);
      }),
    );
    return completer.future;
  }

  Future<void> _runLoop(Future<void> Function(Set<T>) operation) async {
    try {
      var runs = 0;
      while (!_invalidated && _pending.isNotEmpty && runs < _maxRunsPerDrain) {
        runs++;
        final current = Set<T>.of(_pending);
        _pending.clear();
        await operation(current);
      }
      if (_pending.isNotEmpty) {
        _pending.clear();
        LogService.to.error(
          'Stats',
          '统计刷新循环超过 $_maxRunsPerDrain 次，已丢弃本轮剩余刷新请求',
        );
      }
    } finally {
      _inFlight = null;
    }
  }
}
