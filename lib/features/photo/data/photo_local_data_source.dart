import 'package:life_log/common/db/db_service.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/photo/data/photo_model.dart';
import 'package:life_log/features/photo/data/photo_operation_context.dart';
import 'package:life_log/features/photo/data/photo_project_resolver.dart';

abstract interface class PhotoStageLocalDataSource {
  Future<int> assignPhotoStage(List<PhotoItem> photos, String? stageName);
}

abstract interface class PhotoLocalDataSource {
  PhotoOperationContext captureContext();
  void checkContext(PhotoOperationContext context);
  Future<T> protectOperation<T>(
    PhotoOperationContext context,
    Future<T> Function() operation,
  );
  Future<void> createPhoto(
    PhotoItem photo,
    PhotoLinkedProject project,
    PhotoOperationContext context,
  );
  Future<PhotoItem> updateDescription(
    PhotoItem expected,
    String description,
    PhotoOperationContext context,
  );
  Future<void> deletePhotoSnapshot(
    PhotoItem expected,
    PhotoOperationContext context,
  );
  Future<bool> isPathReferenced(String path, PhotoOperationContext context);
  Future<List<PhotoItem>> getAllPhotos();
  Stream<void> watchPhotos();
  Future<void> addPhoto(PhotoItem photo);
  Future<PhotoItem?> getPhoto(int id);
  Future<void> deletePhoto(int id);
  Future<int> unlinkPhotosFromProject({
    required int projectId,
    required String projectName,
  });
}

final class DbPhotoLocalDataSource
    implements PhotoLocalDataSource, PhotoStageLocalDataSource {
  const DbPhotoLocalDataSource();

  @override
  PhotoOperationContext captureContext() =>
      serviceLocator<DbService>().capturePhotoContext();

  @override
  void checkContext(PhotoOperationContext context) =>
      serviceLocator<DbService>().checkPhotoContext(context);

  @override
  Future<T> protectOperation<T>(
    PhotoOperationContext context,
    Future<T> Function() operation,
  ) => serviceLocator<DbService>().protectPhotoOperation(context, operation);

  @override
  Future<void> createPhoto(
    PhotoItem photo,
    PhotoLinkedProject project,
    PhotoOperationContext context,
  ) => serviceLocator<DbService>().createPhoto(photo, project, context);

  @override
  Future<PhotoItem> updateDescription(
    PhotoItem expected,
    String description,
    PhotoOperationContext context,
  ) => serviceLocator<DbService>().updatePhotoDescription(
    expected,
    description,
    context,
  );

  @override
  Future<void> deletePhotoSnapshot(
    PhotoItem expected,
    PhotoOperationContext context,
  ) => serviceLocator<DbService>().deletePhotoSnapshot(expected, context);

  @override
  Future<bool> isPathReferenced(String path, PhotoOperationContext context) =>
      serviceLocator<DbService>().isPhotoPathReferenced(path, context);

  @override
  Future<int> assignPhotoStage(List<PhotoItem> photos, String? stageName) =>
      serviceLocator<DbService>().assignPhotoStage(photos, stageName);

  @override
  Future<void> addPhoto(PhotoItem photo) {
    return serviceLocator<DbService>().addPhoto(photo);
  }

  @override
  Future<void> deletePhoto(int id) =>
      serviceLocator<DbService>().deletePhoto(id);

  @override
  Future<List<PhotoItem>> getAllPhotos() {
    return serviceLocator<DbService>().getAllPhotos();
  }

  @override
  Future<PhotoItem?> getPhoto(int id) {
    return serviceLocator<DbService>().getPhoto(id);
  }

  @override
  Future<int> unlinkPhotosFromProject({
    required int projectId,
    required String projectName,
  }) => serviceLocator<DbService>().unlinkPhotosFromProject(
    projectId: projectId,
    projectName: projectName,
  );

  @override
  Stream<void> watchPhotos() => serviceLocator<DbService>().watchPhotos();
}
