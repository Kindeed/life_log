import 'dart:async';

import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/project/domain/entities/project_plan.dart';
import 'package:life_log/features/project/domain/repositories/project_plan_port.dart';

/// Synthetic plan data only. Persistent writes are exercised in Isar tests.
class PlanFixture implements ProjectPlanPort {
  PlanFixture(this.items);
  final List<PlanItem> items;
  final changes = StreamController<void>.broadcast();
  @override
  Object identity = Object();
  bool fail = false;
  int nextId = 200;
  @override
  Stream<void> watch() => changes.stream;
  @override
  Future<List<PlanItem>> read() async {
    if (fail) throw StateError('unavailable');
    return List.of(items);
  }

  @override
  Future<void> save(
    ProjectEntry project,
    PlanItem item,
    Object expected, {
    bool remove = false,
  }) async {
    if (identity != expected || item.projectId != project.id) {
      throw StateError('stale');
    }
    items.removeWhere((e) => e.id == item.id);
    if (!remove) {
      items.add(
        PlanItem(
          id: item.id == 0 ? ++nextId : item.id,
          projectId: item.projectId,
          kind: item.kind,
          title: item.title,
          stage: item.stage,
          done: item.done,
          due: item.due,
          staffing: item.staffing,
          revision: item.revision + 1,
        ),
      );
    }
    changes.add(null);
  }
}

DateTime planDay(int delta) {
  final today = DateTime.now();
  return DateTime(today.year, today.month, today.day + delta);
}

List<PlanItem> sitePlans(int projectId) => [
  PlanItem(
    projectId: projectId,
    id: 1,
    kind: PlanKind.phase,
    stage: '踏勘',
    done: true,
  ),
  PlanItem(
    projectId: projectId,
    id: 2,
    kind: PlanKind.phase,
    stage: '安装',
    done: true,
  ),
  PlanItem(
    projectId: projectId,
    id: 3,
    kind: PlanKind.phase,
    stage: '联调',
    title: PhaseState.current.name,
  ),
  PlanItem(projectId: projectId, id: 4, kind: PlanKind.staffing, staffing: 6),
  PlanItem(
    projectId: projectId,
    id: 5,
    kind: PlanKind.task,
    stage: '联调',
    title: '复核机柜信号强度',
    due: planDay(0),
  ),
  PlanItem(
    projectId: projectId,
    id: 6,
    kind: PlanKind.task,
    stage: '验收',
    title: '整理验收清单，约现场负责人签字',
    due: planDay(2),
  ),
  PlanItem(
    projectId: projectId,
    id: 7,
    kind: PlanKind.task,
    stage: '安装',
    title: '完成接线与绝缘检测',
    done: true,
  ),
];
