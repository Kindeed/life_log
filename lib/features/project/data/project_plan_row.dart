import 'package:isar_community/isar.dart';

part 'project_plan_row.g.dart';

/// Local only, included in the Isar backup. The optional sync key belongs
/// to the parent project. A row never participates in cloud synchronization.
@collection
class ProjectPlanRow {
  Id id = Isar.autoIncrement;
  String? ownerUserId;
  @Index()
  late int projectId;
  String? parentKey;
  late String kind;
  String stage = '';
  String title = '';
  DateTime? due;
  bool done = false;
  int? staffing;
  int revision = 1;
  late DateTime createdAt;
  late DateTime updatedAt;
}
