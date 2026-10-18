/// Lifetime of a local photo operation. This is not a cloud identity.
final class PhotoOperationContext {
  final Object database;
  final int databaseGeneration;
  final String? ownerUserId;
  final int sessionEpoch;

  const PhotoOperationContext({
    required this.database,
    required this.databaseGeneration,
    required this.ownerUserId,
    required this.sessionEpoch,
  });
}

final class PhotoOperationInvalidated implements Exception {
  const PhotoOperationInvalidated();

  @override
  String toString() => '账号或本地数据库已变化，请重新打开照片后重试';
}
