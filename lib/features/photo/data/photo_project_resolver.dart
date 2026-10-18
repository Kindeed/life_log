import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/common/db/db_service.dart';
import 'package:life_log/features/photo/data/photo_operation_context.dart';

abstract interface class PhotoProjectResolver {
  Future<PhotoLinkedProject> ensureProject(
    String name, {
    int? projectId,
    PhotoOperationContext? context,
  });
}

final class PhotoLinkedProject {
  final int id;
  final String name;
  final DateTime? createdAt;

  const PhotoLinkedProject({
    required this.id,
    required this.name,
    this.createdAt,
  });
}

final class GetItPhotoProjectResolver implements PhotoProjectResolver {
  const GetItPhotoProjectResolver();

  @override
  Future<PhotoLinkedProject> ensureProject(
    String name, {
    int? projectId,
    PhotoOperationContext? context,
  }) async {
    final db = serviceLocator<DbService>();
    return db.resolvePhotoProject(
      name,
      projectId: projectId,
      context: context ?? db.capturePhotoContext(),
    );
  }
}
