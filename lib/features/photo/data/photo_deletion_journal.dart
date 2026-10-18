import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:life_log/common/services/log_service.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:path/path.dart' as p;

String newPhotoFileToken() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

final class PhotoDeletionIntent {
  final String id;
  final String path;
  final String? ownerUserId;

  const PhotoDeletionIntent({
    required this.id,
    required this.path,
    required this.ownerUserId,
  });
}

/// Local file cleanup only: no PhotoItem/cloud tombstone or upload identity.
abstract interface class PhotoDeletionJournal {
  Future<PhotoDeletionIntent> prepare(String path, String? ownerUserId);
  Future<List<PhotoDeletionIntent>> pending();
  Future<void> validatePath(String path);
  Future<void> complete(PhotoDeletionIntent intent);
}

final class IoPhotoDeletionJournal implements PhotoDeletionJournal {
  static const directoryName = '.lifelog-photo-deletes';
  final String documentsPath;
  final void Function(String path, Object error, StackTrace trace)?
  onInvalidEntry;

  const IoPhotoDeletionJournal(this.documentsPath, {this.onInvalidEntry});

  void _reportInvalidEntry(String path, Object error, StackTrace trace) {
    if (onInvalidEntry != null) {
      onInvalidEntry!(path, error, trace);
    } else if (serviceLocator.isRegistered<LogService>()) {
      LogService.to.error('Photo', '照片清理记录损坏，已保留待检查: $path: $error', trace);
    }
  }

  Future<String> _root() async =>
      Directory(documentsPath).resolveSymbolicLinks();

  Future<Directory> _directory() async {
    final root = await _root();
    final directory = Directory(p.join(root, directoryName));
    if (await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw StateError('照片清理目录不能是链接');
    }
    await directory.create();
    if (!p.equals(await directory.resolveSymbolicLinks(), directory.path)) {
      throw StateError('照片清理目录已变化');
    }
    return directory;
  }

  @override
  Future<void> validatePath(String path) async {
    final root = await _root();
    final trustedRoot = p.normalize(p.absolute(documentsPath));
    var normalized = p.normalize(p.absolute(path));
    // The application documents directory itself may have a system-provided
    // alias (for example /data/user/0 versus /data/data on Android). Only map
    // this trusted prefix; project/device links still fail the checks below.
    if (p.isWithin(trustedRoot, normalized)) {
      normalized = p.normalize(
        p.join(root, p.relative(normalized, from: trustedRoot)),
      );
    }
    final parts = p.split(p.relative(normalized, from: root));
    // LifeLog archives photos as Documents/project/device/image. Never accept
    // the database, operation journals, arbitrary external paths, or links.
    if (!p.isAbsolute(path) ||
        !p.isWithin(root, normalized) ||
        parts.length < 3 ||
        parts.first == directoryName ||
        !const {
          '.jpg',
          '.jpeg',
          '.png',
          '.webp',
          '.heic',
          '.heif',
          '.gif',
        }.contains(p.extension(normalized).toLowerCase())) {
      throw StateError('照片路径不在应用照片归档目录内');
    }
    var ancestor = p.dirname(normalized);
    while (await FileSystemEntity.type(ancestor, followLinks: false) ==
            FileSystemEntityType.notFound &&
        !p.equals(ancestor, root)) {
      ancestor = p.dirname(ancestor);
    }
    final parent = await Directory(ancestor).resolveSymbolicLinks();
    if ((!p.equals(root, parent) && !p.isWithin(root, parent)) ||
        !p.equals(parent, ancestor) ||
        await FileSystemEntity.type(normalized, followLinks: false) ==
            FileSystemEntityType.link) {
      throw StateError('照片路径包含不安全的链接');
    }
  }

  @override
  Future<PhotoDeletionIntent> prepare(String path, String? ownerUserId) async {
    await validatePath(path);
    final directory = await _directory();
    final id = newPhotoFileToken();
    final intent = PhotoDeletionIntent(
      id: id,
      path: path,
      ownerUserId: ownerUserId,
    );
    final staging = File(p.join(directory.path, '$id.tmp'));
    // A flushed file is atomically published before any database deletion.
    // An incomplete .tmp never authorizes deleting a photo.
    await staging.writeAsString(
      jsonEncode({'version': 1, 'path': path, 'ownerUserId': ownerUserId}),
      flush: true,
    );
    await staging.rename(p.join(directory.path, '$id.json'));
    return intent;
  }

  @override
  Future<List<PhotoDeletionIntent>> pending() async {
    final directory = await _directory();
    final result = <PhotoDeletionIntent>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || p.extension(entity.path) != '.json') continue;
      final id = p.basenameWithoutExtension(entity.path);
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) continue;
      try {
        final payload =
            jsonDecode(await entity.readAsString()) as Map<String, dynamic>;
        if (payload['version'] != 1 ||
            payload['path'] is! String ||
            (payload['ownerUserId'] != null &&
                payload['ownerUserId'] is! String)) {
          throw StateError('无效的照片清理记录');
        }
        result.add(
          PhotoDeletionIntent(
            id: id,
            path: payload['path'] as String,
            ownerUserId: payload['ownerUserId'] as String?,
          ),
        );
      } catch (error, trace) {
        // One damaged entry must not indefinitely block every other cleanup.
        // Keep the original bytes for inspection; never infer a delete target.
        _reportInvalidEntry(entity.path, error, trace);
      }
    }
    return result;
  }

  @override
  Future<void> complete(PhotoDeletionIntent intent) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(intent.id)) {
      throw StateError('无效的照片清理记录');
    }
    final file = File(p.join((await _directory()).path, '${intent.id}.json'));
    if (await file.exists()) await file.delete();
  }
}
