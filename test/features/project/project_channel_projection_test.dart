import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/photo/domain/entities/photo_entry.dart';
import 'package:life_log/features/project/domain/entities/project_note_entry.dart';
import 'package:life_log/features/project/domain/entities/project_record_scope.dart';
import 'package:life_log/features/project/presentation/project_channel_projection.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';

const _scope = ProjectRecordScope(name: '设备', id: 7, syncId: 'p7');
final _date = DateTime(2026, 10, 1, 9);

void main() {
  test(
    '10k snapshot reused by repeated fold-like reads without rescanning',
    () {
      final expenses = _CountedList(
        List.generate(
          10000,
          (i) => ExpenseRecordEntry(
            id: i + 1,
            expenseDate: DateTime(2026, 1, 1 + i),
            amount: 1,
            projectId: i.isEven ? 7 : 8,
            projectName: '设备',
          ),
        ),
      );
      final cache = ProjectChannelProjectionCache();
      final first = _read(cache, expenses: expenses);
      final reads = expenses.reads;
      expect(first.expenses, hasLength(5000));
      for (var i = 0; i < 100; i++) {
        expect(identical(_read(cache, expenses: expenses), first), isTrue);
      }
      expect(expenses.reads, reads);
      // Filter changes reuse project membership, ordering and stage counts.
      final filtered = _read(
        cache,
        expenses: expenses,
        stage: '施工',
        type: '费用',
      );
      expect(filtered.months, isEmpty);
      expect(expenses.reads, reads);
      expect(identical(filtered.stageSummaries, first.stageSummaries), isTrue);
    },
  );

  test(
    'project identity precedes name and source changes invalidate projection',
    () {
      final expenses = [
        ExpenseRecordEntry(
          id: 1,
          expenseDate: _date,
          amount: 1,
          projectId: 7,
          projectName: '旧名',
        ),
        ExpenseRecordEntry(
          id: 2,
          expenseDate: _date,
          amount: 2,
          projectId: 8,
          projectName: '设备',
        ),
        ExpenseRecordEntry(
          id: 3,
          expenseDate: _date,
          amount: 3,
          projectName: '设备',
        ),
        ExpenseRecordEntry(
          id: 4,
          expenseDate: _date,
          amount: 4,
          projectId: 7,
          projectSyncId: 'different',
        ),
      ];
      final cache = ProjectChannelProjectionCache();
      final first = _read(cache, expenses: expenses);
      expect(first.expenses.map((e) => e.id), [1, 3]);
      final refreshed = _read(cache, expenses: [expenses.first]);
      expect(refreshed.expenses.map((e) => e.id), [1]);
      expect(identical(first, refreshed), isFalse);
      expect(refreshed.months.single.recordCount, 1);
    },
  );

  test(
    'event time, creation time and stable identity determine directory order',
    () {
      final notes = [
        for (final id in [1, 3, 2])
          ProjectNoteEntry(
            id: id,
            projectId: 7,
            projectName: '设备',
            content: '记录$id',
            date: _date,
            createdAt: _date,
            updatedAt: _date,
            projectStageName: id == 1 ? null : '施工',
          ),
      ];
      final photos = [
        _photo(4, capturedAt: _date.subtract(const Duration(days: 1))),
      ];
      final cache = ProjectChannelProjectionCache();
      final all = _read(cache, notes: notes, photos: photos);
      expect(all.months.map((m) => m.key), ['2026-10', '2026-09']);
      expect(all.months.first.days.single.items.map((i) => i.key), [
        'activity-文字-3',
        'activity-文字-2',
        'activity-文字-1',
      ]);
      final stage = _read(
        cache,
        notes: notes,
        photos: photos,
        stage: '施工',
        type: '文字',
      );
      expect(stage.months.single.recordCount, 2);
      expect(stage.notes.map((e) => e.id), [3, 2]);
      final unassigned = _read(cache, notes: notes, photos: photos, stage: '');
      expect(unassigned.notes.single.id, 1);
      expect(unassigned.photos.single.id, 4);
      expect(all.months.first.recordCount, 3);
    },
  );

  test(
    'account generation and scope invalidate even an identical source list',
    () {
      final photos = _CountedList([_photo(1)]);
      final cache = ProjectChannelProjectionCache();
      final first = _read(cache, photos: photos);
      final reads = photos.reads;
      final next = _read(cache, photos: photos, generation: 1);
      expect(identical(first, next), isFalse);
      expect(photos.reads, greaterThan(reads));
      final cleared = _read(cache, generation: 1);
      expect(cleared.months, isEmpty);
      expect(cleared.photos, isEmpty);
      expect(
        _read(
          cache,
          photos: photos,
          scope: const ProjectRecordScope(name: '设备', id: 8),
        ).photos,
        isEmpty,
      );
    },
  );

  test(
    'changing stage definitions updates summary without inventing records',
    () {
      final cache = ProjectChannelProjectionCache();
      final first = _read(cache);
      final updated = _read(cache, stages: const ['立项', '施工', '验收']);
      expect(first.stageSummaries.map((s) => s.name), ['立项', '施工', '']);
      expect(updated.stageSummaries.map((s) => s.name), ['立项', '施工', '验收', '']);
      expect(updated.months, isEmpty);
    },
  );
}

ProjectChannelProjection _read(
  ProjectChannelProjectionCache cache, {
  int generation = 0,
  ProjectRecordScope scope = _scope,
  List<String> stages = const ['立项', '施工'],
  List<PhotoEntry> photos = const [],
  List<EvidenceEntry> evidence = const [],
  List<ExpenseRecordEntry> expenses = const [],
  List<WorkLogEntry> trips = const [],
  List<ProjectNoteEntry> notes = const [],
  String? stage,
  String type = '全部',
}) => cache.read(
  accountGeneration: generation,
  scope: scope,
  stageNames: stages,
  photos: photos,
  evidence: evidence,
  expenses: expenses,
  trips: trips,
  notes: notes,
  stage: stage,
  type: type,
);

PhotoEntry _photo(int id, {DateTime? capturedAt}) => PhotoEntry(
  id: id,
  ownerUserId: null,
  createdAt: _date,
  capturedAt: capturedAt,
  fileName: '$id.jpg',
  filePath: '/$id.jpg',
  description: '设备照片',
  deviceName: null,
  projectName: '设备',
  projectId: 7,
  dateIndexed: _date,
);

class _CountedList<T> extends ListBase<T> {
  final List<T> values;
  int reads = 0;
  _CountedList(this.values);
  @override
  int get length => values.length;
  @override
  set length(int value) => throw UnsupportedError('Immutable snapshot');
  @override
  T operator [](int index) {
    reads++;
    return values[index];
  }

  @override
  void operator []=(int index, T value) =>
      throw UnsupportedError('Immutable snapshot');
}
