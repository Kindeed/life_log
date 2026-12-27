class LocalDataMigrationSummary {
  final int workLogs;
  final int subscriptions;
  final int evidence;
  final int expenseRecords;
  final int projects;
  final int photos;
  final int projectNotes;
  final int projectPlans;

  const LocalDataMigrationSummary({
    required this.workLogs,
    required this.subscriptions,
    required this.evidence,
    required this.expenseRecords,
    required this.projects,
    required this.photos,
    this.projectNotes = 0,
    this.projectPlans = 0,
  });

  int get totalCount =>
      workLogs +
      subscriptions +
      evidence +
      expenseRecords +
      projects +
      photos +
      projectNotes +
      projectPlans;

  bool get hasData => totalCount > 0;
}
