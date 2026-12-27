import 'package:life_log/features/evidence/domain/entities/evidence_entry.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';
import 'package:life_log/features/photo/domain/entities/photo_entry.dart';
import 'package:life_log/features/project/application/read_project_activity.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';

enum DirectoryOrder {
  activity('最近活动'),
  entered('最近录入'),
  photo('最近照片'),
  count('照片数'),
  name('名称');

  final String label;
  const DirectoryOrder(this.label);
}

enum DirectoryScope {
  all('全部'),
  active('进行中'),
  archived('已归档'),
  pending('待报销');

  final String label;
  const DirectoryScope(this.label);
}

class DirectoryEvent {
  final String type;
  final String detail;
  final DateTime date;
  final DateTime entered;
  final int id;
  final String? noteStage;
  const DirectoryEvent(
    this.type,
    this.detail,
    this.date,
    this.entered,
    this.id, [
    this.noteStage,
  ]);
  int compare(DirectoryEvent other, {bool byEntry = false}) {
    final result = (byEntry ? entered : date).compareTo(
      byEntry ? other.entered : other.date,
    );
    if (result != 0) return result;
    final order = entered.compareTo(other.entered);
    if (order != 0) return order;
    final kind = type.compareTo(other.type);
    return kind == 0 ? id.compareTo(other.id) : kind;
  }
}

class DirectoryRow {
  final ProjectEntry? project;
  final String name;
  final bool ambiguous;
  final photos = <PhotoEntry>[];
  final evidence = <EvidenceEntry>[];
  final expenses = <ExpenseRecordEntry>[];
  final review = <DirectoryEvent>[];
  DirectoryEvent? latest, entry, lastPhoto;
  PhotoEntry? cover;
  int pending = 0;
  int missingAmount = 0;
  DirectoryRow(this.project, this.name, {this.ambiguous = false});
  void add(DirectoryEvent event) {
    if (ambiguous) review.add(event);
    if (latest == null || event.compare(latest!) > 0) latest = event;
    if (entry == null || event.compare(entry!, byEntry: true) > 0) {
      entry = event;
    }
  }

  DirectoryEvent? preview(DirectoryOrder order) => switch (order) {
    DirectoryOrder.entered => entry,
    DirectoryOrder.photo => lastPhoto,
    _ => latest,
  };
  DateTime? time(DirectoryOrder order) =>
      order == DirectoryOrder.entered ? entry?.entered : preview(order)?.date;
}

/// A directory projects immutable records into local groups. A dangling link
/// must never fall through to a different project that happens to share a name.
class ProjectDirectory {
  final rows = <DirectoryRow>[];
  final _ids = <int, DirectoryRow>{};
  final _sync = <String, List<DirectoryRow>>{};
  final _names = <String, List<DirectoryRow>>{};
  final _history = <String, DirectoryRow>{};
  static String _key(String? s) => s?.trim().toLowerCase() ?? '';
  DirectoryRow? _resolve(String? name, int? id, [String? sync]) {
    final key = _key(name);
    final token = sync?.trim() ?? '';
    final local = _ids[id];
    if (token.isNotEmpty) {
      final targets = _sync[token];
      if (targets != null &&
          targets.length == 1 &&
          (local == null || local == targets.single)) {
        return targets.single;
      }
      if (targets == null &&
          local != null &&
          (local.project?.syncId?.trim() ?? '').isEmpty) {
        return local;
      }
    } else if (local != null) {
      return local;
    }
    final candidates = _names[key];
    final explicit = id != null || token.isNotEmpty;
    if (!explicit && candidates?.length == 1) return candidates!.single;
    if (key.isEmpty && !explicit) return null;
    final conflict = explicit || candidates != null;
    return _history.putIfAbsent('$conflict:$key', () {
      final row = DirectoryRow(
        null,
        key.isEmpty ? '历史记录' : name!.trim(),
        ambiguous: conflict,
      );
      rows.add(row);
      return row;
    });
  }

  ProjectDirectory({
    required List<ProjectEntry> projects,
    required List<PhotoEntry> photos,
    required List<ExpenseRecordEntry> expenses,
    required List<EvidenceEntry> evidence,
    ProjectActivity activity = const ProjectActivity(),
  }) {
    for (final p in projects) {
      final row = DirectoryRow(p, p.name);
      rows.add(row);
      _ids[p.id] = row;
      (_names[_key(p.name)] ??= []).add(row);
      final sync = p.syncId?.trim() ?? '';
      if (sync.isNotEmpty) (_sync[sync] ??= []).add(row);
    }
    for (final p in photos) {
      final row = _resolve(p.projectName, p.projectId);
      if (row == null) continue;
      row.photos.add(p);
      final event = DirectoryEvent(
        '照片',
        p.description?.trim().isNotEmpty == true
            ? p.description!.trim()
            : p.fileName,
        p.capturedAt ?? p.createdAt,
        p.dateIndexed,
        p.id,
      );
      if (row.lastPhoto == null || event.compare(row.lastPhoto!) > 0) {
        row.cover = p;
        row.lastPhoto = event;
      }
      row.add(event);
    }
    for (final e in expenses) {
      final row = _resolve(e.projectName, e.projectId, e.projectSyncId);
      if (row == null) continue;
      row.expenses.add(e);
      row.add(
        DirectoryEvent(
          '支出',
          e.merchant?.trim().isNotEmpty == true
              ? e.merchant!
              : e.category.label,
          e.expenseDate,
          e.createdAt ?? e.expenseDate,
          e.id,
        ),
      );
    }
    for (final e in evidence) {
      final row = _resolve(e.projectName, e.projectId, e.projectSyncId);
      if (row == null) continue;
      row.evidence.add(e);
      if (e.status != EvidenceEntryStatus.reimbursed) {
        row.pending++;
        if (e.amount == null) row.missingAmount++;
      }
      row.add(
        DirectoryEvent(
          '凭证',
          '${e.category.label} · ${e.status.label}',
          e.evidenceDate,
          e.createdAt ?? e.evidenceDate,
          e.id,
        ),
      );
    }
    for (final e in activity.notes) {
      if (e.projectId == null || !_ids.containsKey(e.projectId)) continue;
      final row = _ids[e.projectId]!;
      if (e.projectSyncId?.isNotEmpty == true &&
          row.project!.syncId?.isNotEmpty == true &&
          e.projectSyncId != row.project!.syncId) {
        continue;
      }
      row.add(
        DirectoryEvent(
          '文字',
          e.content,
          e.date,
          e.createdAt,
          e.id,
          e.projectStageName,
        ),
      );
    }
    for (final e in activity.trips) {
      _resolve(e.projectName, e.projectId, e.projectSyncId)?.add(
        DirectoryEvent(
          '出差',
          e.location ?? e.note ?? '出差记录',
          e.date,
          e.createdAt ?? e.date,
          e.id,
        ),
      );
    }
  }
  List<DirectoryRow> query(
    String search,
    DirectoryScope scope,
    DirectoryOrder order,
  ) {
    final q = _key(search);
    final list = rows.where((r) {
      final p = r.project;
      if (q.startsWith('#')
          ? (p == null || '${p.id}' != q.substring(1))
          : !_key(r.name).contains(q) &&
                !(p?.stageNames.any((s) => _key(s).contains(q)) ?? false)) {
        return false;
      }
      return switch (scope) {
        DirectoryScope.all => true,
        DirectoryScope.active => p?.status == ProjectEntryStatus.active,
        DirectoryScope.archived => p?.status == ProjectEntryStatus.archived,
        DirectoryScope.pending => r.pending > 0,
      };
    }).toList();
    list.sort((a, b) {
      final x = a.time(order), y = b.time(order);
      final c = switch (order) {
        DirectoryOrder.count => b.photos.length.compareTo(a.photos.length),
        DirectoryOrder.name => 0,
        _ =>
          x == null
              ? (y == null ? 0 : 1)
              : y == null
              ? -1
              : y.compareTo(x),
      };
      if (c != 0) return c;
      final byName = a.name.compareTo(b.name);
      if (byName != 0) return byName;
      return (a.project?.id ?? -1).compareTo(b.project?.id ?? -1);
    });
    return list;
  }
}
