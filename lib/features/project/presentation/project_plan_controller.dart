import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:life_log/common/utils/date_utils.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/domain/repositories/work_log_repository_port.dart';
import '../domain/entities/project_entry.dart';
import '../domain/entities/project_plan.dart';
import '../domain/repositories/project_plan_port.dart';

class ProjectPlanController extends ChangeNotifier {
  final ProjectPlanPort port;
  final WorkLogRepositoryPort? work;
  final List<StreamSubscription<void>> _subscriptions = [];
  final Map<int, List<PlanItem>> _items = {};
  final Map<int, ProjectPlan> _plans = {};
  final Map<int, List<WorkLogEntry>> _work = {};
  Object? _scope;
  int _generation = 0;
  bool _disposed = false;
  bool _workDirty = true;
  bool failure = false, workFailure = false, busy = false;
  bool get ready => _scope == port.identity && !failure;
  Object get identity => port.identity;
  ProjectPlanController(this.port, {this.work, Stream<void>? account}) {
    _subscriptions.add(
      port.watch().listen(
        (_) => reload(refreshWork: false),
        onError: (Object _) => reload(),
      ),
    );
    for (final changes in [?work?.watchEntries(), ?account]) {
      _subscriptions.add(
        changes.listen((_) => reload(), onError: (Object _) => reload()),
      );
    }
    unawaited(reload());
  }
  ProjectPlan plan(ProjectEntry project) {
    if (!ready) return ProjectPlan(project, const []);
    final cached = _plans[project.id];
    if (cached != null && cached.project == project) return cached;
    return _plans[project.id] = ProjectPlan(
      project,
      _items[project.id] ?? const [],
    );
  }

  List<WorkLogEntry> attendance(
    ProjectEntry project,
    List<ProjectEntry> projects,
  ) {
    if (!ready || workFailure) return const [];
    final unique =
        projects
            .where(
              (p) =>
                  p.name.trim().toLowerCase() ==
                  project.name.trim().toLowerCase(),
            )
            .length ==
        1;
    final key = project.syncId;
    return [...?_work[project.id], ...?_work[0]].where((w) {
      if (w.projectId != null && w.projectId != project.id) return false;
      final token = w.projectSyncId;
      if (token != null && token.isNotEmpty) return token == key;
      return w.projectId == project.id ||
          (unique && w.projectName?.trim() == project.name.trim());
    }).toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> reload({bool refreshWork = true}) async {
    if (_disposed) return;
    _workDirty = _workDirty || refreshWork || _scope != identity;
    final generation = ++_generation;
    final token = identity;
    if (_scope != token && _scope != null) {
      _scope = null;
      _items.clear();
      _plans.clear();
      _work.clear();
      notifyListeners();
    }
    try {
      final items = await port.read();
      final readingWork = _workDirty;
      var failed = false;
      List<WorkLogEntry> logs = const [];
      if (readingWork) {
        try {
          logs = await work?.getAllEntries() ?? const [];
        } catch (_) {
          failed = true;
        }
      }
      if (_disposed || generation != _generation || token != identity) return;
      _items.clear();
      _plans.clear();
      if (readingWork) {
        _work.clear();
        workFailure = failed;
        _workDirty = failed;
      }
      for (final i in items) {
        (_items[i.projectId] ??= []).add(i);
      }
      for (final w in logs) {
        if (w.type == WorkLogEntryType.work &&
            (w.projectId != null ||
                w.projectSyncId?.isNotEmpty == true ||
                w.projectName?.trim().isNotEmpty == true)) {
          (_work[w.projectId ?? 0] ??= []).add(w);
        }
      }
      failure = false;
      _scope = token;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      failure = true;
      _scope = null;
    }
    notifyListeners();
  }

  Future<String?> commit(
    ProjectEntry project,
    PlanItem item,
    Object expected, {
    bool remove = false,
  }) async {
    if (_disposed || busy || !ready || identity != expected) {
      return '数据正在更新，请重新打开';
    }
    busy = true;
    notifyListeners();
    try {
      await port.save(project, item, expected, remove: remove);
      await reload(refreshWork: false);
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (_) {
      return '保存失败，请保留输入后重试';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}

int workDays(Iterable<WorkLogEntry> logs) =>
    logs.map((w) => dateOnlyLocal(w.date)).toSet().length;
