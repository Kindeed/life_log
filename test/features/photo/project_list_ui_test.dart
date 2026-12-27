import 'package:life_log/features/project/application/load_project_note_entries.dart';
import 'package:life_log/features/project/domain/entities/project_record_scope.dart';
import 'package:life_log/features/project/domain/entities/project_plan.dart';
import 'package:life_log/features/project/presentation/project_plan_controller.dart';
import '../../support/project_plan_fixture.dart';
import 'package:life_log/features/project/presentation/project_detail_view.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:life_log/features/photo/presentation/project_directory.dart';
import 'package:life_log/features/project/application/read_project_activity.dart';
import 'package:life_log/features/project/domain/entities/project_note_entry.dart';
import 'package:life_log/features/project/domain/repositories/project_note_repository_port.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';
import 'package:life_log/features/work_log/domain/repositories/work_log_repository_port.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_log/common/theme/app_status_colors.dart';
import 'package:life_log/common/theme/app_theme.dart';
import 'package:life_log/common/theme/theme_extensions.dart';
import 'package:life_log/common/widgets/app_pill.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/evidence/application/load_evidence_entries.dart';
import 'package:life_log/features/evidence/application/watch_evidence_entries.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/evidence/domain/repositories/evidence_repository_port.dart';
import 'package:life_log/features/evidence/presentation/evidence_cubit.dart';
import 'package:life_log/features/expense/application/load_expense_record_entries.dart';
import 'package:life_log/features/expense/application/watch_expense_record_entries.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/expense/domain/repositories/expense_record_repository_port.dart';
import 'package:life_log/features/expense/presentation/expense_record_cubit.dart';
import 'package:life_log/features/photo/application/load_photo_entries.dart';
import 'package:life_log/features/photo/application/watch_photo_entries.dart';
import 'package:life_log/features/photo/domain/entities/photo_entry.dart';
import 'package:life_log/features/photo/domain/repositories/photo_repository_port.dart';
import 'package:life_log/features/photo/presentation/photo_cubit.dart';
import 'package:life_log/features/photo/presentation/photo_view.dart';
import 'package:life_log/features/project/application/load_project_entries.dart';
import 'package:life_log/features/project/application/save_project_entry.dart';
import 'package:life_log/features/project/application/watch_project_entries.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/project/domain/repositories/project_repository_port.dart';
import 'package:life_log/features/project/presentation/project_cubit.dart';
import 'package:life_log/features/project/presentation/project_status_badge.dart';

const _output = String.fromEnvironment('UI_REVIEW_DIR');
const _font = String.fromEnvironment('UI_REVIEW_FONT');
const _icons = String.fromEnvironment('UI_REVIEW_ICONS');
final _boundary = GlobalKey();

Future<void> _shot(WidgetTester tester, String name) async {
  if (_output.isEmpty) return;
  await tester.runAsync(() async {
    final image =
        await (_boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_output).create(recursive: true);
    await File(
      '$_output/home-$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

final _day = DateTime(2026, 12, 27);
const _names = {
  18: '北辰园区',
  7: '北辰园区',
  42: '东港遥测站',
  63: '云岭数据中心',
  81: '滨江中心',
  24: '临港卫星地面站二期 · 天线馈线改造与链路验收',
};
String _site(int n) => _names[n] ?? '示范区 $n 号站';
List<ProjectEntry> _largeProjects() => [
  for (int i = 1; i <= 120; i++)
    ProjectEntry(
      id: i,
      name: _site(i),
      status: i == 7 || i % 5 == 0
          ? ProjectEntryStatus.archived
          : ProjectEntryStatus.active,
      stageNames: const ['踏勘', '安装', '联调', '验收'],
    ),
];
List<ExpenseRecordEntry> _costs() => [
  for (int i = 0; i < 100; i++)
    ExpenseRecordEntry(
      id: i + 1,
      projectId: 18,
      projectName: _site(18),
      expenseDate: _day.subtract(Duration(days: 10 + i)),
      projectStageName: '安装',
      amount: 54.5,
    ),
  ExpenseRecordEntry(
    id: 101,
    projectId: 42,
    projectName: _site(42),
    expenseDate: _day.subtract(const Duration(hours: 3)),
    amount: 75,
    merchant: '更换天线接头',
  ),
];
List<EvidenceEntry> _proofs() => [
  for (final r in [(18, 420.0, 'CNY'), (18, 35.0, 'USD'), (7, 25.0, 'USD')])
    EvidenceEntry(
      id: r.$1 * 10 + (r.$3 == 'USD' ? 1 : 0),
      projectName: _site(r.$1),
      projectId: r.$1,
      evidenceDate: _day.subtract(const Duration(days: 8)),
      amount: r.$2,
      currency: r.$3,
      projectStageName: r.$1 == 18 ? '安装' : '验收',
    ),
];
List<PhotoEntry> _pictures() => [
  for (int i = 1; i <= 268; i++)
    PhotoEntry(
      id: i,
      ownerUserId: null,
      createdAt: _day.subtract(Duration(hours: 6 + i)),
      dateIndexed: _day.subtract(Duration(hours: 6 + i)),
      fileName: '现场 $i',
      filePath: 'demo-missing-$i.jpg',
      projectName: _site(63),
      projectId: 63,
      description: '冷却塔管线检查',
      deviceName: null,
    ),
];

class _Notes implements ProjectNoteRepositoryPort, ProjectNoteDirectoryPort {
  @override
  Object? captureContext() => null;
  @override
  Future<List<ProjectNoteEntry>> getEntries(ProjectRecordScope scope) async =>
      (await readDirectoryNotes())
          .where((e) => scope.id == e.projectId)
          .toList();
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  Future<List<ProjectNoteEntry>> readDirectoryNotes() async => [
    for (final id in [18, 81])
      ProjectNoteEntry(
        id: id,
        projectId: id,
        projectName: _site(id),
        content: id == 18 ? '完成机柜接线，明早复核信号强度' : '补录上月设备清单',
        date: _day.subtract(Duration(hours: id == 18 ? 1 : 720)),
        createdAt: _day.subtract(Duration(minutes: id == 18 ? 60 : 5)),
        updatedAt: _day,
      ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Logs implements WorkLogRepositoryPort {
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  Future<List<WorkLogEntry>> getAllEntries() async => [
    WorkLogEntry(
      id: 1,
      date: _day.subtract(const Duration(days: 2)),
      type: WorkLogEntryType.businessTrip,
      location: '临港',
      projectId: 24,
      projectName: _site(24),
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

void main() {
  for (final spec in [
    (390.0, 1.0, true),
    (320.0, 2.0, true),
    (840.0, 1.0, true),
    (390.0, 1.0, false),
  ]) {
    final label = '${spec.$3 ? "dark" : "light"}-${spec.$1.toInt()}';
    testWidgets('P0 home and cross-project follow $label', (tester) async {
      serviceLocator.registerSingleton<LoadProjectNoteEntries>(
        LoadProjectNoteEntries(_Notes()),
      );
      final plans = PlanFixture([
        ...sitePlans(18),
        PlanItem(
          projectId: 42,
          id: 8,
          kind: PlanKind.task,
          title: '核对天线接头采购单',
          stage: '安装',
          due: planDay(-1),
        ),
        PlanItem(
          projectId: 63,
          id: 9,
          kind: PlanKind.task,
          title: '补齐冷却塔现场照片',
          stage: '联调',
          due: planDay(0),
        ),
        const PlanItem(
          projectId: 7,
          id: 10,
          kind: PlanKind.task,
          title: '归档前确认尾款',
          stage: '验收',
        ),
      ]);
      addTearDown(plans.changes.close);
      serviceLocator.registerFactory<ProjectPlanController>(
        () => ProjectPlanController(plans, work: _Logs()),
      );
      await _show(
        tester,
        dark: spec.$3,
        width: spec.$1,
        scale: spec.$2,
        large: true,
      );
      await _shot(tester, 'pm-$label');
      if (label == 'dark-390') {
        await tester.tap(find.byTooltip('全部支出汇总'));
        await tester.pumpAndSettle();
        expect(find.textContaining('120 个项目'), findsOneWidget);
        await _shot(tester, 'spending');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(find.text('逾期 1'), findsOneWidget);
      await tester.tap(find.text('待跟进 5'));
      await tester.pumpAndSettle();
      expect(find.text('跨项目跟进'), findsOneWidget);
      await _shot(tester, 'follow-$label');
      expect(tester.takeException(), isNull);
      if (label != 'dark-390') return;
      await tester.tap(find.text('已逾期 1'));
      await tester.pumpAndSettle();
      expect(find.text('核对天线接头采购单'), findsOneWidget);
      expect(find.text('复核机柜信号强度'), findsNothing);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('已逾期 0'), findsOneWidget);
      await tester.tap(find.text('待跟进 4'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, '北辰');
      await tester.pumpAndSettle();
      expect(find.text('北辰园区 · #7 · 已归档'), findsOneWidget);
      expect(find.text('北辰园区 · #18'), findsNWidgets(2));
      expect(find.text('待跟进 3'), findsOneWidget);
      await _shot(tester, 'follow-search');
      await tester.enterText(find.byType(EditableText).first, '#18');
      await tester.pumpAndSettle();
      expect(find.text('归档前确认尾款'), findsNothing);
      await tester.tap(find.byTooltip('打开项目 #18').first);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProjectDetailView>(find.byType(ProjectDetailView))
            .projectId,
        18,
      );
      expect(find.text('概览'), findsOneWidget);
      expect(find.text('复核机柜信号强度'), findsOneWidget);
      expect(find.text('归档前确认尾款'), findsNothing);
      await _shot(tester, 'follow-route');
      expect(find.textContaining('明早复核信号强度'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('跨项目跟进'), findsOneWidget);
      expect(find.text('#18'), findsOneWidget);
      expect(find.text('待跟进 2'), findsOneWidget);
      await tester.tap(find.byTooltip('新建跨项目待办'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, '北辰');
      await tester.pumpAndSettle();
      await _shot(tester, 'follow-pick');
      expect(find.text('#7'), findsNothing);
      await tester.tap(find.text('北辰园区').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('plan-input')), '现场试运行');
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存待办'));
      await tester.pumpAndSettle();
      expect(plans.items.last.projectId, 18);
      expect(plans.items.last.stage, '联调');
      expect(find.text('待跟进 5'), findsOneWidget);
      expect(find.text('现场试运行'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('逾期 1'), findsNothing);
      expect(find.text('待跟进 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('P0 follow retry and identity scope change hide old tasks', (
    tester,
  ) async {
    final plans = PlanFixture(sitePlans(18))..fail = true;
    addTearDown(plans.changes.close);
    serviceLocator.registerFactory<ProjectPlanController>(
      () => ProjectPlanController(plans),
    );
    await _show(tester, dark: true, width: 390, scale: 1, large: true);
    plans.fail = false;
    await tester.tap(find.text('待办读取失败，重试'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待跟进 2'));
    await tester.pumpAndSettle();
    expect(find.text('复核机柜信号强度'), findsOneWidget);
    plans.identity = Object();
    plans.changes.add(null);
    await tester.pumpAndSettle();
    expect(find.text('复核机柜信号强度'), findsNothing);
    expect(find.text('账号已变化，请返回项目列表'), findsOneWidget);
  });

  setUpAll(() async {
    for (final entry in {'Roboto': _font, 'MaterialIcons': _icons}.entries) {
      if (entry.value.isEmpty) continue;
      final font = FontLoader(entry.key)
        ..addFont(
          Future.value(
            ByteData.sublistView(await File(entry.value).readAsBytes()),
          ),
        );
      await font.load();
    }
  });
  test(
    '120 identities, event/entry sort, ambiguous legacy and stale IDs',
    () async {
      final activity = await ReadProjectActivity(_Notes(), _Logs())();
      final d = ProjectDirectory(
        projects: _largeProjects(),
        photos: _pictures(),
        expenses: _costs(),
        evidence: _proofs(),
        activity: activity,
      );
      expect(d.rows, hasLength(120));
      for (final pair in [
        (DirectoryOrder.activity, 18),
        (DirectoryOrder.photo, 63),
        (DirectoryOrder.entered, 81),
        (DirectoryOrder.count, 63),
      ]) {
        expect(
          d.query('', DirectoryScope.all, pair.$1).first.project?.id,
          pair.$2,
        );
      }
      expect(
        d
            .query('北辰园区', DirectoryScope.all, DirectoryOrder.name)
            .map((r) => r.project!.id),
        [7, 18],
      );
      expect(
        d
            .query('北辰园区', DirectoryScope.archived, DirectoryOrder.name)
            .single
            .pending,
        1,
      );
      final east = d
          .query('#18', DirectoryScope.pending, DirectoryOrder.activity)
          .single;
      expect(east.pending, 2);
      expect(east.expenses.length, 100);
      expect(
        d
            .query('#42', DirectoryScope.active, DirectoryOrder.activity)
            .single
            .photos,
        isEmpty,
      );
      expect(
        d
            .query('#24', DirectoryScope.all, DirectoryOrder.activity)
            .single
            .latest
            ?.type,
        '出差',
      );
      final conflict = ProjectDirectory(
        projects: _largeProjects(),
        photos: const [],
        expenses: const [],
        evidence: [
          for (final id in [null, 999])
            EvidenceEntry(
              id: id ?? 0,
              projectName: '北辰园区',
              projectId: id,
              evidenceDate: _day,
            ),
        ],
      );
      expect(
        conflict.rows.singleWhere((row) => row.ambiguous).review,
        hasLength(2),
      );
      expect(
        conflict.rows.where((row) => row.project != null && row.pending > 0),
        isEmpty,
      );
    },
  );
  testWidgets(
    'pending opens the selected identity and back retains query and offset',
    (tester) async {
      await _show(tester, dark: true, width: 390, scale: 1, large: true);
      await tester.enterText(find.byType(TextFormField), '北辰园区');
      await tester.pumpAndSettle();
      final pending = find.textContaining('待报销 ¥420');
      await tester.ensureVisible(pending);
      await tester.pumpAndSettle();
      final position = Scrollable.of(tester.element(pending)).position;
      final offset = position.pixels;
      await tester.tap(pending);
      await tester.pumpAndSettle();
      final route = tester.widget<ProjectDetailView>(
        find.byType(ProjectDetailView),
      );
      expect(route.projectId, 18);
      expect(route.openPending, isTrue);
      expect(find.text('待报销金额'), findsOneWidget);
      expect(find.textContaining('明确属于 #18'), findsOneWidget);
      expect(find.textContaining('USD 25.00'), findsNothing);
      await _shot(tester, 'route-pending');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ProjectDetailView), findsNothing);
      expect(find.text('匹配 2 / 120 项'), findsOneWidget);
      expect(position.pixels, offset);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [320.0, 390.0, 840.0]) {
    for (final dark in [true, false]) {
      testWidgets('directory large data search and filters $width dark=$dark', (
        tester,
      ) async {
        await _show(
          tester,
          dark: dark,
          width: width,
          scale: width == 320 ? 2 : 1,
          large: true,
        );
        final prefix = '${dark ? 'dark' : 'light'}-${width.toInt()}';
        expect(find.text('匹配 120 / 120 项'), findsOneWidget);
        await _shot(tester, prefix);
        await tester.enterText(find.byType(TextFormField), '北辰园区');
        await tester.pumpAndSettle();
        expect(find.text('匹配 2 / 120 项'), findsOneWidget);
        await _shot(tester, '$prefix-names');
        await tester.tap(find.byTooltip('项目范围'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(CheckedPopupMenuItem<DirectoryScope>, '已归档'),
        );
        await tester.pumpAndSettle();
        expect(find.text('匹配 1 / 120 项'), findsOneWidget);
        await _shot(tester, '$prefix-archive');
        await tester.enterText(find.byType(TextFormField), '#18');
        await tester.pumpAndSettle();
        expect(find.text('没有匹配的项目'), findsOneWidget);
        await tester.ensureVisible(find.text('清除搜索和筛选'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('清除搜索和筛选'));
        await tester.pumpAndSettle();
        expect(find.text('匹配 120 / 120 项'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final dark in [false, true]) {
    testWidgets('project lifecycle badge uses shared status roles dark=$dark', (
      tester,
    ) async {
      final theme = dark ? AppTheme.dark : AppTheme.light;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                for (final status in ProjectEntryStatus.values)
                  ProjectStatusBadge(status: status),
              ],
            ),
          ),
        ),
      );
      for (final status in ProjectEntryStatus.values) {
        final badge = find.byWidgetPredicate(
          (widget) => widget is ProjectStatusBadge && widget.status == status,
        );
        final pill = tester.widget<AppPill>(
          find.descendant(of: badge, matching: find.byType(AppPill)),
        );
        expect(pill.label, status.label);
        expect(
          pill.color,
          status == ProjectEntryStatus.active
              ? theme.semanticColors.project
              : theme.colorScheme.onSurfaceVariant,
        );
        final colors = AppStatusColors.fromTint(theme, pill.color);
        expect(
          AppStatusColors.contrast(colors.foreground, colors.container),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(tester.takeException(), isNull);
    });

    for (final spec in [
      (width: 390.0, scale: 1.0),
      (width: 320.0, scale: 2.0),
    ]) {
      testWidgets(
        'real project list retains lifecycle, stage count and record context '
        'dark=$dark width=${spec.width} scale=${spec.scale}',
        (tester) async {
          await _show(tester, dark: dark, width: spec.width, scale: spec.scale);

          final active = await _card(tester, '进行中项目');
          expect(_textIn(active, '进行中'), findsOneWidget);
          expect(_textIn(active, '已设 2 个阶段'), findsOneWidget);
          expect(_textIn(active, '暂无记录'), findsOneWidget);
          expect(_textIn(active, '1/2'), findsNothing);
          _insideViewport(tester, active, spec.width);

          final archived = await _card(tester, '已归档项目');
          expect(_textIn(archived, '已归档'), findsOneWidget);
          expect(_textIn(archived, '已设 1 个阶段'), findsOneWidget);
          expect(_textIn(archived, '1 份凭证 · 1 笔支出'), findsOneWidget);
          expect(_textIn(archived, '等待添加资料'), findsNothing);
          _insideViewport(tester, archived, spec.width);

          final noStages = await _card(tester, '未设阶段项目');
          expect(_textIn(noStages, '阶段未设置'), findsOneWidget);

          final photo = await _card(tester, '照片项目');
          expect(
            find.descendant(
              of: photo,
              matching: find.textContaining('最近照片 2026-10-10'),
            ),
            findsOneWidget,
          );
          expect(_textIn(photo, '等待添加资料'), findsNothing);

          final historical = await _card(tester, '历史资料');
          expect(
            find.descendant(
              of: historical,
              matching: find.byType(ProjectStatusBadge),
            ),
            findsNothing,
          );
          expect(_textIn(historical, '1 份凭证'), findsOneWidget);
          expect(_textIn(historical, '阶段未设置'), findsNothing);
          _insideViewport(tester, historical, spec.width);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

Finder _textIn(Finder parent, String text) =>
    find.descendant(of: parent, matching: find.text(text));

Future<Finder> _card(WidgetTester tester, String name) async {
  final id = const {
    '进行中项目': '1',
    '已归档项目': '2',
    '未设阶段项目': '3',
    '照片项目': '4',
    '历史资料': 'false:历史资料',
  }[name];
  final card = find.byKey(ValueKey('project-card-$id'));
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    card,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  return card;
}

void _insideViewport(WidgetTester tester, Finder card, double width) {
  final rect = tester.getRect(card);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(width));
  for (final badge
      in find
          .descendant(of: card, matching: find.byType(ProjectStatusBadge))
          .evaluate()) {
    final badgeRect = tester.getRect(find.byWidget(badge.widget));
    expect(badgeRect.left, greaterThanOrEqualTo(rect.left));
    expect(badgeRect.right, lessThanOrEqualTo(rect.right));
  }
}

Future<void> _show(
  WidgetTester tester, {
  required bool dark,
  required double width,
  required double scale,
  bool large = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await serviceLocator.reset();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  if (large) {
    serviceLocator.registerSingleton<ReadProjectActivity>(
      ReadProjectActivity(_Notes(), _Logs()),
    );
  }
  final projects = _Projects(large);
  final photos = _Photos(large);
  final evidence = _Evidence(large);
  final expenses = _Expenses(large);
  serviceLocator.registerFactory<ProjectCubit>(
    () => ProjectCubit(
      loadEntries: LoadProjectEntries(projects),
      watchEntries: WatchProjectEntries(projects),
      saveEntry: SaveProjectEntry(projects),
    ),
  );
  serviceLocator.registerFactory<PhotoCubit>(
    () => PhotoCubit(
      loadEntries: LoadPhotoEntries(photos),
      watchEntries: WatchPhotoEntries(photos),
    ),
  );
  serviceLocator.registerFactory<EvidenceCubit>(
    () => EvidenceCubit(
      loadEntries: LoadEvidenceEntries(evidence),
      watchEntries: WatchEvidenceEntries(evidence),
    ),
  );
  serviceLocator.registerFactory<ExpenseRecordCubit>(
    () => ExpenseRecordCubit(
      loadEntries: LoadExpenseRecordEntries(expenses),
      watchEntries: WatchExpenseRecordEntries(expenses),
    ),
  );
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, _) => MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(key: _boundary, child: child!),
        ),
        home: const PhotoView(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Projects implements ProjectRepositoryPort {
  final bool large;
  _Projects(this.large);
  @override
  Future<List<ProjectEntry>> getAllEntries() async => large
      ? _largeProjects()
      : const [
          ProjectEntry(
            id: 1,
            name: '进行中项目',
            status: ProjectEntryStatus.active,
            stageNames: ['立项', '现场交付', '立项 ', ' '],
          ),
          ProjectEntry(
            id: 2,
            name: '已归档项目',
            status: ProjectEntryStatus.archived,
            stageNames: ['结项'],
          ),
          ProjectEntry(
            id: 3,
            name: '未设阶段项目',
            status: ProjectEntryStatus.active,
          ),
          ProjectEntry(id: 4, name: '照片项目', status: ProjectEntryStatus.active),
          // A second identity must remain separate.
          ProjectEntry(
            id: 5,
            name: '进行中项目',
            status: ProjectEntryStatus.archived,
          ),
        ];
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Photos implements PhotoRepositoryPort {
  final bool large;
  _Photos(this.large);
  @override
  Future<List<PhotoEntry>> getAllEntries() async => large
      ? _pictures()
      : [
          PhotoEntry(
            id: 1,
            ownerUserId: null,
            createdAt: DateTime(2026, 10, 10, 9, 30),
            fileName: 'missing.jpg',
            filePath: 'missing-project-list-fixture.jpg',
            description: '现场',
            deviceName: null,
            projectName: '照片项目',
            projectId: 4,
            dateIndexed: DateTime(2026, 10, 10),
          ),
        ];
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Evidence implements EvidenceRepositoryPort {
  final bool large;
  _Evidence(this.large);
  @override
  Future<List<EvidenceEntry>> getAllEntries() async => large
      ? _proofs()
      : [
          for (final name in ['已归档项目', '历史资料'])
            EvidenceEntry(
              id: name == '已归档项目' ? 1 : 2,
              projectName: name,
              evidenceDate: DateTime(2026, 10, 9),
            ),
        ];
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Expenses implements ExpenseRecordRepositoryPort {
  final bool large;
  _Expenses(this.large);
  @override
  Future<List<ExpenseRecordEntry>> getAllEntries() async => large
      ? _costs()
      : [
          ExpenseRecordEntry(
            id: 1,
            projectName: '已归档项目',
            expenseDate: DateTime(2026, 10, 8),
            amount: 10,
          ),
        ];
  @override
  Stream<void> watchEntries() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}
