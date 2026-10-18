import 'package:life_log/common/services/log_service.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/common/utils/file_path_utils.dart';
import 'package:life_log/features/photo/data/photo_deletion_journal.dart';
import 'package:life_log/features/photo/data/photo_file_store.dart';
import 'package:life_log/features/photo/data/photo_local_data_source.dart';
import 'package:life_log/features/photo/data/photo_operation_context.dart';
import 'package:life_log/features/photo/data/photo_project_resolver.dart';
import 'photo_model.dart';

class PhotoRepository {
  PhotoRepository({
    PhotoLocalDataSource? localDataSource,
    PhotoProjectResolver? projectResolver,
    PhotoFileStore? fileStore,
    PhotoDeletionJournal? deletionJournal,
  }) : _localDataSource = localDataSource ?? const DbPhotoLocalDataSource(),
       _projectResolver = projectResolver ?? const GetItPhotoProjectResolver(),
       _fileStore = fileStore ?? const IoPhotoFileStore(),
       _deletionJournal = deletionJournal;

  final PhotoLocalDataSource _localDataSource;
  final PhotoProjectResolver _projectResolver;
  final PhotoFileStore _fileStore;
  PhotoDeletionJournal? _deletionJournal;
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<PhotoDeletionJournal> _journal() async => _deletionJournal ??=
      IoPhotoDeletionJournal(await _fileStore.appDocumentsPath());

  void _reportCleanupFailure(Object error, StackTrace trace) {
    if (serviceLocator.isRegistered<LogService>()) {
      LogService.to.error('Photo', '照片文件清理尚未完成，下次读取时重试: $error', trace);
    }
  }

  Future<void> _cleanIntent(
    PhotoDeletionJournal journal,
    PhotoDeletionIntent intent,
    PhotoOperationContext context,
  ) async {
    _localDataSource.checkContext(context);
    if (intent.ownerUserId != context.ownerUserId) return;
    if (await _localDataSource.isPathReferenced(intent.path, context)) {
      // The DB delete never committed, or a restored/shared row needs the file.
      _localDataSource.checkContext(context);
      await journal.complete(intent);
      return;
    }
    await journal.validatePath(intent.path);
    _localDataSource.checkContext(context);
    await _fileStore.deleteFileIfExists(intent.path);
    _localDataSource.checkContext(context);
    await journal.complete(intent);
  }

  Future<void> _tryCleanIntent(
    PhotoDeletionJournal journal,
    PhotoDeletionIntent intent,
    PhotoOperationContext context,
  ) async {
    try {
      await _cleanIntent(journal, intent, context);
    } catch (error, trace) {
      // A durable intent remains retryable. A committed local delete must not
      // be reported as a failed command (which encourages duplicate actions).
      _reportCleanupFailure(error, trace);
    }
  }

  Future<void> _recover(PhotoOperationContext context) async {
    try {
      final journal = await _journal();
      for (final intent in await journal.pending()) {
        await _tryCleanIntent(journal, intent, context);
      }
    } catch (error, trace) {
      _reportCleanupFailure(error, trace);
    }
  }

  // --- 查询业务 ---
  Future<List<PhotoItem>> getAllPhotos() async {
    final context = _localDataSource.captureContext();
    await _serial(
      () => _localDataSource.protectOperation(context, () => _recover(context)),
    );
    _localDataSource.checkContext(context);
    return await _localDataSource.getAllPhotos();
  }

  Stream<void> watchPhotos() {
    return _localDataSource.watchPhotos();
  }

  // --- 修改业务 ---
  Future<PhotoItem> processAndSavePhoto({
    required String tempPath,
    required String projectName,
    int? projectId,
    String? projectStageName,
    required String description,
    required String deviceName,
    bool deleteSource = true,
    DateTime? capturedAt,
    String? capturedAtSource,
    double? gpsLatitude,
    double? gpsLongitude,
  }) {
    final context = _localDataSource.captureContext();
    return _serial(
      () => _localDataSource.protectOperation(context, () async {
        // Resolve explicit identity before copying or removing any source file.
        final project = await _projectResolver.ensureProject(
          projectId == null
              ? sanitizePathSegment(projectName, fallback: 'DefaultProject')
              : projectName,
          projectId: projectId,
          context: context,
        );
        _localDataSource.checkContext(context);
        final appDocumentsPath = await _fileStore.appDocumentsPath();
        _localDataSource.checkContext(context);
        await _fileStore.ensureDirectory(appDocumentsPath);
        _localDataSource.checkContext(context);
        final safeProjectName = _archiveSegment(
          project.name,
          fallback: 'DefaultProject',
        );
        final safeDeviceName = _archiveSegment(
          deviceName,
          fallback: 'UnknownDevice',
        );

        final folderPath = '$appDocumentsPath/$safeProjectName/$safeDeviceName';
        final journal = await _journal();
        // Validate ancestors before creating any archive directories, including
        // when only the nearest existing ancestor can be resolved.
        await journal.validatePath('$folderPath/photo.jpg');
        _localDataSource.checkContext(context);
        await _fileStore.ensureDirectory(folderPath);
        _localDataSource.checkContext(context);

        final now = DateTime.now();
        final eventTime = capturedAt ?? now;
        // An immutable random filename cannot be reused by another owner/import,
        // and changing a remark never invalidates old database backup paths.
        final fileName = 'photo_${newPhotoFileToken()}.jpg';
        final savePath = await _fileStore.availablePath(folderPath, fileName);
        final intent = await journal.prepare(savePath, context.ownerUserId);
        _localDataSource.checkContext(context);
        // Persist cleanup intent before copy; interruptions leave a recoverable
        // orphan, while the source is retained until the database commits.
        await _fileStore.copyFile(tempPath, savePath);
        _localDataSource.checkContext(context);

        // Save to DB
        final photoItem = PhotoItem()
          ..createdAt = now
          ..capturedAt = capturedAt
          ..capturedAtSource = capturedAt == null
              ? (capturedAtSource ?? 'fallback')
              : capturedAtSource
          ..gpsLatitude = gpsLatitude
          ..gpsLongitude = gpsLongitude
          ..fileName = _fileStore.basename(savePath)
          ..filePath = savePath
          ..deviceName = deviceName
          ..projectId = project.id
          ..projectName = project.name
          ..projectStageName = projectStageName?.trim().isEmpty == false
              ? projectStageName!.trim()
              : null
          ..description = description
          ..dateIndexed = DateTime(
            eventTime.year,
            eventTime.month,
            eventTime.day,
          );

        await _localDataSource.createPhoto(photoItem, project, context);
        await _tryCleanIntent(journal, intent, context);
        if (deleteSource) {
          try {
            _localDataSource.checkContext(context);
            await _fileStore.deleteSourceFile(tempPath);
          } catch (error, trace) {
            // Keeping the input after commit is safe; never turn a committed
            // capture into a retry that creates another photo record.
            _reportCleanupFailure(error, trace);
          }
        }
        return photoItem;
      }),
    );
  }

  String _archiveSegment(String value, {required String fallback}) {
    final segment = sanitizePathSegment(value, fallback: fallback);
    return segment == '.' || segment == '..' ? fallback : segment;
  }

  Future<int> unlinkPhotosFromProject({
    required int projectId,
    required String projectName,
  }) {
    return _localDataSource.unlinkPhotosFromProject(
      projectId: projectId,
      projectName: projectName,
    );
  }

  Future<int> assignStage(List<PhotoItem> photos, String? stageName) {
    final source = _localDataSource;
    if (source is! PhotoStageLocalDataSource) throw StateError('照片阶段设置不可用');
    return (source as PhotoStageLocalDataSource).assignPhotoStage(
      photos,
      stageName,
    );
  }

  Future<void> deletePhotos(List<PhotoItem> itemsToDelete) {
    final context = _localDataSource.captureContext();
    return _serial(
      () => _localDataSource.protectOperation(context, () async {
        final journal = await _journal();
        for (final photo in itemsToDelete) {
          _localDataSource.checkContext(context);
          final live = await _localDataSource.getPhoto(photo.id);
          _localDataSource.checkContext(context);
          if (live == null) continue;
          if (live.ownerUserId != photo.ownerUserId ||
              live.filePath != photo.filePath ||
              live.createdAt != photo.createdAt) {
            throw StateError('照片已发生变化，请重新打开后重试');
          }
          final intent = await journal.prepare(
            photo.filePath,
            context.ownerUserId,
          );
          await _localDataSource.deletePhotoSnapshot(photo, context);
          await _tryCleanIntent(journal, intent, context);
        }
      }),
    );
  }

  /// Patch only the description. Archive filenames remain stable, including
  /// when the original file is missing or a database write fails.
  Future<String?> updatePhotoDescription(
    PhotoItem photo,
    String newDescription,
  ) {
    final context = _localDataSource.captureContext();
    return _serial(
      () => _localDataSource.protectOperation(context, () async {
        final saved = await _localDataSource.updateDescription(
          photo,
          newDescription,
          context,
        );
        _copyPhotoFields(saved, photo);
        return null;
      }),
    );
  }

  void _copyPhotoFields(PhotoItem source, PhotoItem target) {
    target.ownerUserId = source.ownerUserId;
    target.createdAt = source.createdAt;
    target.capturedAt = source.capturedAt;
    target.capturedAtSource = source.capturedAtSource;
    target.gpsLatitude = source.gpsLatitude;
    target.gpsLongitude = source.gpsLongitude;
    target.fileName = source.fileName;
    target.filePath = source.filePath;
    target.description = source.description;
    target.deviceName = source.deviceName;
    target.projectName = source.projectName;
    target.projectId = source.projectId;
    target.projectStageName = source.projectStageName;
    target.dateIndexed = source.dateIndexed;
  }

  Future<int> exportPhotos(
    List<PhotoItem> photosToExport,
    String targetDirectory,
  ) async {
    int successCount = 0;
    for (var photo in photosToExport) {
      if (await _fileStore.fileExists(photo.filePath)) {
        final projectDir =
            '$targetDirectory/${sanitizePathSegment(photo.projectName ?? "Exported", fallback: "Exported")}';
        await _fileStore.ensureDirectory(projectDir);

        final targetPath = await _fileStore.availablePath(
          projectDir,
          photo.fileName,
        );
        await _fileStore.copyFile(photo.filePath, targetPath);
        successCount++;
      }
    }
    return successCount;
  }
}
