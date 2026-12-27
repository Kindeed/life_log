import '../entities/project_entry.dart';
import '../entities/project_plan.dart';

abstract interface class ProjectPlanPort {
  Object get identity;
  Stream<void> watch();
  Future<List<PlanItem>> read();
  Future<void> save(
    ProjectEntry project,
    PlanItem item,
    Object expected, {
    bool remove = false,
  });
}
