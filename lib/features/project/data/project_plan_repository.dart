import 'package:isar_community/isar.dart';
import 'package:life_log/core/db/isar_database.dart';
import '../domain/entities/project_entry.dart';
import '../domain/entities/project_plan.dart';
import '../domain/repositories/project_plan_port.dart';
import 'project_model.dart';
import 'project_plan_row.dart';

class ProjectPlanRepository implements ProjectPlanPort {
  final IsarDatabase database;
  final String? Function() owner;
  final Object? Function() token;
  const ProjectPlanRepository(this.database, this.owner, this.token);
  @override
  Object get identity => (database.isar, owner(), token());
  void _guard(Object expected) {
    if (expected != identity) throw StateError('账号或数据库已切换，请重新打开项目');
  }

  bool _visible(String? uid) => uid == null || uid == owner();
  bool _belongs(ProjectPlanRow row, Project parent) =>
      row.projectId == parent.id &&
      _visible(row.ownerUserId) &&
      (row.parentKey == null || row.parentKey == parent.syncId);
  @override
  Stream<void> watch() =>
      database.watch((db) => db.projectPlanRows.watchLazy());
  PlanItem _map(ProjectPlanRow r) => PlanItem(
    id: r.id,
    revision: r.revision,
    projectId: r.projectId,
    kind: PlanKind.values.byName(r.kind),
    title: r.title,
    stage: r.stage,
    done: r.done,
    staffing: r.staffing,
    due: r.due == null
        ? null
        : DateTime(
            r.due!.toUtc().year,
            r.due!.toUtc().month,
            r.due!.toUtc().day,
          ),
  );
  @override
  Future<List<PlanItem>> read() async {
    final expected = identity;
    final db = database.isar;
    return database.readTxn(() async {
      final parents = {
        for (final p in await db.projects.where().findAll())
          if (p.deletedAt == null && _visible(p.ownerUserId)) p.id: p,
      };
      final rows = await db.projectPlanRows.where().findAll();
      _guard(expected);
      return [
        for (final r in rows)
          if (parents[r.projectId] case final parent?)
            if (_belongs(r, parent)) _map(r),
      ];
    });
  }

  @override
  Future<void> save(
    ProjectEntry project,
    PlanItem item,
    Object expected, {
    bool remove = false,
  }) async {
    _guard(expected);
    final db = database.isar;
    final uid = owner();
    if (item.projectId != project.id ||
        (remove && (item.kind != PlanKind.task || item.id <= 0))) {
      throw StateError('项目与记录不匹配');
    }
    await database.writeTxn(() async {
      _guard(expected);
      final parent = await db.projects.get(project.id);
      if (parent == null ||
          parent.deletedAt != null ||
          parent.isLocalArchive ||
          !_visible(parent.ownerUserId) ||
          parent.syncId != project.syncId ||
          parent.name != project.name) {
        throw StateError('项目已变化，请重新打开');
      }
      final all = await db.projectPlanRows
          .filter()
          .projectIdEqualTo(parent.id)
          .findAll();
      _guard(expected);
      final rows = all.where((r) => _belongs(r, parent)).toList();
      final old = rows.where((r) => r.id == item.id).firstOrNull;
      if (item.id != 0 &&
          (old == null ||
              old.kind != item.kind.name ||
              old.revision != item.revision)) {
        throw StateError('记录已更新，请返回后再编辑');
      }
      if (remove) {
        await db.projectPlanRows.delete(item.id);
        _guard(expected);
        return;
      }
      final stage = item.stage.trim();
      if ((item.kind == PlanKind.phase ||
              (stage.isNotEmpty && stage != old?.stage)) &&
          !parent.stageNames.any((s) => s.trim() == stage)) {
        throw StateError('阶段已变化，请重新选择');
      }
      if (item.kind == PlanKind.task && item.title.trim().isEmpty) {
        throw StateError('请填写待办内容');
      }
      if (item.kind == PlanKind.task &&
          !item.done &&
          stage.isNotEmpty &&
          rows.any(
            (r) => r.kind == PlanKind.phase.name && r.stage == stage && r.done,
          )) {
        throw StateError('该阶段已完成，请先更改阶段状态或选择其他阶段');
      }
      if (item.kind == PlanKind.staffing &&
          item.staffing != null &&
          item.staffing! < 1) {
        throw StateError('请填写正整数');
      }
      if (item.kind != PlanKind.task &&
          rows.any(
            (r) =>
                r.id != item.id &&
                r.kind == item.kind.name &&
                (item.kind == PlanKind.staffing || r.stage == stage),
          )) {
        throw StateError('计划已更新，请刷新后再试');
      }
      if (item.kind == PlanKind.phase) {
        if (old != null && old.stage != stage) throw StateError('不能覆盖其他阶段');
        if (item.phase == PhaseState.done &&
            rows.any(
              (r) =>
                  r.kind == PlanKind.task.name && r.stage == stage && !r.done,
            )) {
          throw StateError('这个阶段还有待办，请先完成或调整归属');
        }
        if (item.phase == PhaseState.current) {
          for (final other in rows.where(
            (r) =>
                r.kind == PlanKind.phase.name &&
                r.id != item.id &&
                r.title == PhaseState.current.name &&
                !r.done,
          )) {
            other
              ..title = PhaseState.waiting.name
              ..updatedAt = DateTime.now()
              ..revision = other.revision + 1;
            await db.projectPlanRows.put(other);
          }
        }
      }
      final now = DateTime.now();
      final due = item.due;
      final row =
          old ??
          (ProjectPlanRow()
            ..ownerUserId = uid
            ..projectId = parent.id
            ..createdAt = now
            ..kind = item.kind.name);
      row
        ..parentKey = parent.syncId
        ..title = item.title.trim()
        ..stage = stage
        ..updatedAt = now
        ..done = item.done
        ..due = due == null ? null : DateTime.utc(due.year, due.month, due.day)
        ..staffing = item.staffing
        ..revision = item.revision + 1;
      await db.projectPlanRows.put(row);
      _guard(expected);
    });
  }
}
