import 'package:life_log/common/utils/date_utils.dart';
import 'project_entry.dart';

enum PlanKind { task, phase, staffing }

enum PhaseState {
  waiting('未开始'),
  current('进行中'),
  done('已完成');

  final String label;
  const PhaseState(this.label);
}

class PlanItem {
  final int id, projectId, revision;
  final PlanKind kind;
  final String title, stage;
  final DateTime? due;
  final bool done;
  final int? staffing;
  const PlanItem({
    required this.projectId,
    required this.kind,
    this.id = 0,
    this.revision = 0,
    this.title = '',
    this.stage = '',
    this.due,
    this.done = false,
    this.staffing,
  });
  PhaseState get phase => done
      ? PhaseState.done
      : title == PhaseState.current.name
      ? PhaseState.current
      : PhaseState.waiting;
  PlanItem change({
    String? title,
    String? stage,
    DateTime? due,
    bool removeDue = false,
    bool? done,
    int? staffing,
    bool clearStaffing = false,
  }) => PlanItem(
    id: id,
    revision: revision,
    kind: kind,
    projectId: projectId,
    title: title ?? this.title,
    stage: stage ?? this.stage,
    due: removeDue ? null : due ?? this.due,
    done: done ?? this.done,
    staffing: clearStaffing ? null : staffing ?? this.staffing,
  );
}

class ProjectPlan {
  final ProjectEntry project;
  final List<PlanItem> items;
  ProjectPlan(this.project, Iterable<PlanItem> source)
    : items = List.unmodifiable(source.where((i) => i.projectId == project.id));
  late final stages = project.stageNames
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  late final Map<String, PlanItem> phases = {
    for (final item in items)
      if (item.kind == PlanKind.phase) item.stage: item,
  };
  late final tasks = items.where((i) => i.kind == PlanKind.task).toList()
    ..sort(compareTasks);
  late final open = tasks.where((t) => !t.done).toList();
  PlanItem? get staff =>
      items.where((i) => i.kind == PlanKind.staffing).firstOrNull;
  String? get current =>
      stages.where((s) => state(s) == PhaseState.current).firstOrNull;
  int get finished => stages.where((s) => state(s) == PhaseState.done).length;
  PhaseState state(String stage) => phases[stage]?.phase ?? PhaseState.waiting;
  PlanItem setPhase(String stage, PhaseState state) =>
      (phases[stage] ??
              PlanItem(
                kind: PlanKind.phase,
                projectId: project.id,
                stage: stage,
              ))
          .change(title: state.name, done: state == PhaseState.done);
  bool get writable => !project.isLocalArchive;
}

int compareTasks(PlanItem a, PlanItem b) {
  if (a.done != b.done) return a.done ? 1 : -1;
  if (a.due == null && b.due != null) return 1;
  if (b.due == null && a.due != null) return -1;
  final d = a.due?.compareTo(b.due!) ?? 0;
  return d != 0 ? d : a.id.compareTo(b.id);
}

enum FollowFilter {
  pending('待跟进'),
  overdue('已逾期'),
  today('今天'),
  upcoming('以后'),
  undated('无日期'),
  done('已完成');

  final String label;
  const FollowFilter(this.label);
  bool accepts(PlanItem item, DateTime now) {
    if (item.done) return this == done;
    final due = item.due;
    final day = dateOnlyLocal(now);
    return switch (this) {
      pending => true,
      done => false,
      undated => due == null,
      overdue => due != null && dateOnlyLocal(due).isBefore(day),
      today => due != null && dateOnlyLocal(due) == day,
      upcoming => due != null && dateOnlyLocal(due).isAfter(day),
    };
  }
}
