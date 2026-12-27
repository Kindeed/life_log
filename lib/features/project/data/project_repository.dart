import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:life_log/common/services/log_service.dart';
import 'package:life_log/common/utils/sync_id_policy.dart';
import 'package:life_log/features/evidence/data/evidence_file_store.dart';
import 'package:life_log/features/evidence/data/evidence_model.dart';
import 'package:life_log/features/project/data/project_local_data_source.dart';
import 'package:life_log/features/project/data/project_sync_gateway.dart';

import 'project_model.dart';

class ProjectRepository {
  ProjectRepository({
    ProjectLocalDataSource? localDataSource,
    ProjectSyncGateway? syncGateway,
    EvidenceFileStore? evidenceFileStore,
  }) : _localDataSource = localDataSource ?? const DbProjectLocalDataSource(),
       _syncGateway = syncGateway ?? const ServiceLocatorProjectSyncGateway(),
       _evidenceFileStore = evidenceFileStore ?? const AppEvidenceFileStore();

  final ProjectLocalDataSource _localDataSource;
  final ProjectSyncGateway _syncGateway;
  final EvidenceFileStore _evidenceFileStore;

  Future<List<Project>> getAllProjects() {
    return _localDataSource.getAllProjects();
  }

  Future<Project?> findProject(int id, String name) async {
    final hasLocalId = id != 0 && id != Isar.autoIncrement;
    for (final project in await getAllProjects()) {
      if (hasLocalId
          ? project.id == id
          : project.name.toLowerCase() == name.trim().toLowerCase()) {
        return project;
      }
    }
    return null;
  }

  Stream<void> watchProjects() {
    return _localDataSource.watchProjects();
  }

  Future<Project> ensureProject(String name, {bool syncable = false}) {
    return _localDataSource.ensureProject(name, syncable: syncable);
  }

  Future<Project> resolveLedgerProject(
    String name,
    int? id,
    String? syncId,
  ) async {
    final all = await getAllProjects();
    final token = syncId?.trim() ?? '';
    final byName = all
        .where((p) => p.name.trim().toLowerCase() == name.trim().toLowerCase())
        .toList();
    if (id == null && token.isEmpty) {
      if (byName.length > 1) throw StateError('存在同名项目，请从对应项目中添加记录');
      return ensureSyncableProject(name);
    }
    final matches = all
        .where(
          (p) =>
              (id == null || p.id == id) &&
              (token.isEmpty || p.syncId == token),
        )
        .toList();
    if (matches.length != 1 ||
        matches.single.name.trim() != name.trim() ||
        matches.single.isLocalArchive) {
      throw StateError('项目身份已变化，请重新选择项目');
    }
    final project = matches.single;
    if (project.syncId?.isNotEmpty == true) return project;
    if (byName.length != 1) throw StateError('同名项目缺少稳定关联编号，请先核对项目资料');
    return ensureSyncableProject(name);
  }

  Future<Project> ensureSyncableProject(String name) async {
    final project = await ensureProject(name, syncable: true);
    unawaited(_pushIfNeeded(project));
    return project;
  }

  Future<Project> saveProject(Project project, {String? renameFrom}) async {
    final now = DateTime.now();
    project.name = project.name.trim();
    if (project.name.isEmpty) {
      throw ArgumentError.value(project.name, 'name', '项目名称不能为空');
    }
    if (project.id == 0 || project.id == Isar.autoIncrement) {
      project.id = Isar.autoIncrement;
      project.createdAt = now;
    }
    project.updatedAt = now;
    project.syncId = ensureSyncId(project.syncId);
    project.stageNames = _normalizeStageNames(project.stageNames);
    project.isDirty = true;
    final source = _localDataSource;
    if (renameFrom != null && source is DbProjectLocalDataSource) {
      await source.rename(project, renameFrom);
    } else {
      await source.addProject(project);
    }
    unawaited(_pushIfNeeded(project));
    return project;
  }

  Future<void> _pushIfNeeded(Project project) async {
    if (project.isLocalArchive) return;
    if (!_syncGateway.isAvailable) return;
    if (project.remoteId != null &&
        !project.isDirty &&
        !project.pendingDelete) {
      return;
    }

    try {
      final success = await _syncGateway.requestSync(
        project,
        reason: 'project-save',
      );
      if (!success) {
        LogService.to.error('ProjectRepository', '云端同步未完成，保留待同步状态');
      }
    } catch (e, stackTrace) {
      LogService.to.error('ProjectRepository', '云端同步失败: $e', stackTrace);
    }
  }

  Future<Project> saveLocalProjectCover(Project project) async {
    final saved = await _localDataSource.updateProjectCover(project);
    if (saved == null) throw StateError('Project not found: ${project.name}');
    return saved;
  }

  Future<void> deleteProject(Project project) async {
    final result = await _localDataSource.deleteProjectCascade(
      project.id,
      project.name,
    );
    if (result == null) return;

    await _deleteEvidenceFiles(result.localEvidenceFiles);

    try {
      final deleted = result.deletedProject;
      if (deleted == null) return;

      if (!_syncGateway.isAvailable) {
        LogService.to.info('ProjectRepository', '本地模式：保留级联删除待同步状态');
        return;
      }

      final success = await _syncGateway.requestSync(
        deleted,
        reason: 'project-delete',
      );
      if (!success) {
        LogService.to.error('ProjectRepository', '项目级联删除云端同步未完成，保留待同步状态');
        return;
      }

      await _deleteEvidenceFiles(result.pendingEvidenceFiles);
      await _localDataSource.purgeDeletedProject(project.id);
    } catch (e, stackTrace) {
      LogService.to.error('ProjectRepository', '项目级联删除云端同步失败: $e', stackTrace);
      rethrow;
    }
  }

  Future<void> _deleteEvidenceFiles(Iterable<ExpenseEvidence> evidence) async {
    for (final item in evidence) {
      try {
        await _evidenceFileStore.deleteEvidenceFile(item);
      } catch (e, stackTrace) {
        LogService.to.error(
          'ProjectRepository',
          '项目级联删除凭证文件失败: $e',
          stackTrace,
        );
      }
    }
  }
}

List<String> _normalizeStageNames(Iterable<String> values) {
  final seen = <String>{};
  final result = <String>[];
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) continue;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) result.add(trimmed);
  }
  return result;
}
