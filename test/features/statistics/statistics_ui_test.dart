import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_log/common/services/log_service.dart';
import 'package:life_log/common/theme/app_status_colors.dart';
import 'package:life_log/common/theme/app_theme.dart';
import 'package:life_log/common/widgets/app_load_failure.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/statistics/presentation/statistics_controller.dart';
import 'package:life_log/features/statistics/presentation/statistics_view.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';

const _reviewDir = String.fromEnvironment('UI_REVIEW_DIR');
const _reviewFont = String.fromEnvironment('UI_REVIEW_FONT');
const _reviewIcons = String.fromEnvironment('UI_REVIEW_ICONS');
final _month = DateTime(2026, 10);
final _entries = [
  for (var i = 0; i < WorkLogEntryType.values.length; i++)
    WorkLogEntry(
      id: i + 1,
      date: DateTime(2026, 10, i + 1),
      type: WorkLogEntryType.values[i],
      overtimeHours: i == 0 ? 12.5 : null,
    ),
];

void main() {
  setUpAll(() async {
    for (final entry in {
      'Roboto': _reviewFont,
      'MaterialIcons': _reviewIcons,
    }.entries) {
      if (entry.value.isEmpty) continue;
      final loader = FontLoader(entry.key)
        ..addFont(
          Future.value(
            ByteData.sublistView(await File(entry.value).readAsBytes()),
          ),
        );
      await loader.load();
    }
  });
  setUp(() async {
    await serviceLocator.reset();
    serviceLocator.registerSingleton<LogService>(LogService());
  });
  tearDown(() async => serviceLocator.reset());

  for (final source in StatisticsRefreshSource.values) {
    testWidgets(
      '${source.name} first failure stays distinct from empty and retries only that source',
      (tester) async {
        final reads = <StatisticsRefreshSource, int>{};
        var fail = true;
        Future<List<T>> read<T>(StatisticsRefreshSource requested) async {
          reads[requested] = (reads[requested] ?? 0) + 1;
          if (requested == source && fail) throw StateError('fixture failure');
          return [];
        }

        final logic = _register(
          StatisticsController(
            getAllWorkLogEntries: () => read(StatisticsRefreshSource.workLogs),
            getAllSubscriptions: () =>
                read(StatisticsRefreshSource.subscriptions),
            getAllEvidence: () => read(StatisticsRefreshSource.evidence),
            getAllExpenseRecords: () =>
                read(StatisticsRefreshSource.expenseRecords),
          ),
        );
        await logic.refreshStats();
        _phone(tester, 390);
        await tester.pumpWidget(_harness());
        await tester.pumpAndSettle();
        final region = find.byKey(ValueKey('statistics-source-${source.name}'));
        expect(
          find.descendant(of: region, matching: find.byType(AppLoadFailure)),
          findsOneWidget,
        );
        expect(logic.hasDataFor(source), isFalse);
        expect(logic.statusFor(source), StatisticsSourceStatus.failed);
        expect(
          find.descendant(of: region, matching: find.textContaining('暂无')),
          findsNothing,
        );
        if (source == StatisticsRefreshSource.expenseRecords ||
            source == StatisticsRefreshSource.subscriptions) {
          expect(find.text('人民币支出估算'), findsNothing);
        }
        fail = false;
        final retry = find.descendant(of: region, matching: find.text('重试'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(logic.hasDataFor(source), isTrue);
        expect(logic.statusFor(source), StatisticsSourceStatus.ready);
        expect(
          find.descendant(of: region, matching: find.byType(AppLoadFailure)),
          findsNothing,
        );
        for (final requested in StatisticsRefreshSource.values) {
          expect(reads[requested], requested == source ? 2 : 1);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'pending first read and cached refresh failure retain honest states',
    (tester) async {
      final first = Completer<List<WorkLogEntry>>();
      var fail = false;
      final logic = _register(
        StatisticsController(
          getAllWorkLogEntries: () {
            if (fail) throw StateError('cached read failure');
            return first.future;
          },
          getAllSubscriptions: () async => [],
          getAllEvidence: () async => [],
          getAllExpenseRecords: () async => [],
        ),
      );
      final refresh = logic.refreshStats();
      _phone(tester, 390);
      await tester.pumpWidget(_harness());
      expect(find.text('正在读取工时数据…'), findsOneWidget);
      expect(find.text('本月暂无工时记录'), findsNothing);
      expect(logic.isRefreshing, isTrue);
      first.complete(_entries);
      await refresh;
      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
      fail = true;
      await logic.retrySource(StatisticsRefreshSource.workLogs);
      await tester.pumpAndSettle();
      expect(find.text('工时数据暂未刷新，正在显示上次读取的数据。'), findsOneWidget);
      expect(find.byType(GridView), findsOneWidget);
      expect(logic.workDays, 1);
      expect(logic.isRefreshing, isFalse);
      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(
        logic.statusFor(StatisticsRefreshSource.workLogs),
        StatisticsSourceStatus.ready,
      );
      expect(find.text('工时数据暂未刷新，正在显示上次读取的数据。'), findsNothing);
      expect(find.byType(GridView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'account switch resets cache status and rejects old late success and failure',
    () async {
      for (final oldFails in [false, true]) {
        final scope = StreamController<void>.broadcast(sync: true);
        final oldRead = Completer<List<WorkLogEntry>>();
        final currentRead = Completer<List<WorkLogEntry>>();
        var reads = 0;
        final logic = StatisticsController(
          getAllWorkLogEntries: () => switch (++reads) {
            1 => Future.value(_entries),
            2 => oldRead.future,
            _ => currentRead.future,
          },
          getAllSubscriptions: () async => [],
          getAllEvidence: () async => [],
          getAllExpenseRecords: () async => [],
          watchWorkLogEntries: () => const Stream.empty(),
          watchSubscriptionEntries: () => const Stream.empty(),
          watchEvidenceEntries: () => const Stream.empty(),
          watchExpenseRecordEntries: () => const Stream.empty(),
          watchScope: () => scope.stream,
        )..selectedMonth = _month;
        logic.start();
        await Future<void>.delayed(Duration.zero);
        expect(logic.hasDataFor(StatisticsRefreshSource.workLogs), isTrue);
        expect(logic.workDays, 1);
        final oldRefresh = logic.refreshStats();
        scope.add(null);
        expect(logic.hasDataFor(StatisticsRefreshSource.workLogs), isFalse);
        currentRead.complete([]);
        await Future<void>.delayed(Duration.zero);
        if (oldFails) {
          oldRead.completeError(StateError('stale'));
        } else {
          oldRead.complete(_entries);
        }
        await oldRefresh;
        await Future<void>.delayed(Duration.zero);
        expect(
          logic.statusFor(StatisticsRefreshSource.workLogs),
          StatisticsSourceStatus.ready,
        );
        expect(logic.errorFor(StatisticsRefreshSource.workLogs), isNull);
        expect(logic.workDays, 0);
        logic.dispose();
        await scope.close();
      }
    },
  );

  testWidgets(
    'cached expense failure labels the combined total and keeps its amount',
    (tester) async {
      var fail = false;
      final logic = _register(
        StatisticsController(
          getAllWorkLogEntries: () async => [],
          getAllSubscriptions: () async => [],
          getAllEvidence: () async => [],
          getAllExpenseRecords: () async {
            if (fail) throw StateError('expense read failure');
            return [
              ExpenseRecordEntry(id: 1, expenseDate: _month, amount: 100),
            ];
          },
        ),
      );
      await logic.refreshStats();
      _phone(tester, 390);
      await tester.pumpWidget(_harness());
      await tester.pumpAndSettle();
      fail = true;
      await logic.retrySource(StatisticsRefreshSource.expenseRecords);
      await tester.pumpAndSettle();
      expect(logic.selectedMonthTotalCost, 100);
      expect(find.text('¥100.00'), findsNWidgets(2));
      expect(find.text('部分来源尚未刷新，支出估算包含上次读取的数据。'), findsOneWidget);
      expect(find.text('支出数据暂未刷新，正在显示上次读取的数据。'), findsOneWidget);
      fail = false;
      await tester.ensureVisible(find.text('重试'));
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(
        logic.statusFor(StatisticsRefreshSource.expenseRecords),
        StatisticsSourceStatus.ready,
      );
      expect(find.text('部分来源尚未刷新，支出估算包含上次读取的数据。'), findsNothing);
      expect(find.text('支出数据暂未刷新，正在显示上次读取的数据。'), findsNothing);
      expect(logic.selectedMonthTotalCost, 100);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    for (final scenario in [(390.0, 1.0), (320.0, 2.0)]) {
      testWidgets(
        'calendar geometry and status contrast dark=$dark width=${scenario.$1} scale=${scenario.$2}',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            final logic = _register(
              StatisticsController(
                getAllWorkLogEntries: () async => _entries,
                getAllSubscriptions: () async => [],
                getAllEvidence: () async => [],
                getAllExpenseRecords: () async => [],
              ),
            );
            await logic.refreshStats();
            _phone(tester, scenario.$1);
            await tester.pumpWidget(_harness(dark: dark, scale: scenario.$2));
            await tester.pumpAndSettle();
            await _capture(
              tester,
              'statistics-${dark ? 'dark' : 'light'}-${scenario.$1.toInt()}-overview',
            );
            final grid = find.byType(GridView);
            await tester.ensureVisible(grid);
            await tester.pumpAndSettle();
            expect(
              find.bySemanticsLabel('2026年10月1日，工作，加班12.5小时'),
              findsOneWidget,
            );
            for (final day in ['1', '2', '3', '4']) {
              final textFinder = find.descendant(
                of: grid,
                matching: find.text(day),
              );
              final text = tester.widget<Text>(textFinder);
              final decorated = find.ancestor(
                of: textFinder,
                matching: find.byType(Container),
              );
              final container = tester.widget<Container>(decorated.first);
              final background =
                  (container.decoration! as BoxDecoration).color!;
              expect(
                AppStatusColors.contrast(text.style!.color!, background),
                greaterThanOrEqualTo(4.5),
              );
            }
            expect(tester.takeException(), isNull);
            await _capture(
              tester,
              'statistics-${dark ? 'dark' : 'light'}-${scenario.$1.toInt()}',
            );
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }

  for (final reduced in [true, false]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'month controls have 48dp touch regions reduced=$reduced scale=$scale',
        (tester) async {
          final logic = _register(
            StatisticsController(
              getAllWorkLogEntries: () async => [],
              getAllSubscriptions: () async => [],
              getAllEvidence: () async => [],
              getAllExpenseRecords: () async => [],
            ),
          )..selectedMonth = DateTime(2020, 1);
          await logic.refreshStats();
          _phone(tester, 320);
          await tester.pumpWidget(_harness(reduced: reduced, scale: scale));
          await tester.pumpAndSettle();
          for (final label in ['上个月', '下个月']) {
            final tap = find.descendant(
              of: find.byTooltip(label),
              matching: find.byType(InkWell),
            );
            expect(tester.getSize(tap).height, greaterThanOrEqualTo(48));
            expect(tester.getSize(tap).width, greaterThanOrEqualTo(48));
          }
          final back = find.byKey(const ValueKey('back-to-current-month'));
          expect(tester.getSize(back).height, greaterThanOrEqualTo(48));
          expect(
            tester
                .widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
                .duration,
            reduced ? Duration.zero : const Duration(milliseconds: 140),
          );
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(find.text('本月'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

StatisticsController _register(StatisticsController controller) {
  controller.selectedMonth = _month;
  serviceLocator.registerSingleton<StatisticsController>(
    controller,
    dispose: (value) => value.dispose(),
  );
  return controller;
}

void _phone(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _harness({double scale = 1, bool dark = false, bool reduced = false}) =>
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: RepaintBoundary(
            key: const ValueKey('statistics-review'),
            child: child!,
          ),
        ),
        home: const StatisticsView(),
      ),
    );
Future<void> _capture(WidgetTester tester, String name) async {
  if (_reviewDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('statistics-review')),
    );
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_reviewDir).create(recursive: true);
    await File(
      '$_reviewDir/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
  });
}
