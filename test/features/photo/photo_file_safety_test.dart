import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_log/common/db/db_service.dart';
import 'package:life_log/core/db/isar_database.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/photo/data/photo_deletion_journal.dart';
import 'package:life_log/features/photo/data/photo_file_store.dart';
import 'package:life_log/features/photo/data/photo_model.dart';
import 'package:life_log/features/photo/data/photo_operation_context.dart';
import 'package:life_log/features/photo/data/photo_repository.dart';
import 'package:life_log/features/project/data/project_model.dart';
import 'package:path/path.dart' as p;

import '../../../tool/isar_test_runtime.dart' show initializeTestIsar;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeTestIsar);
  late Directory directory;
  late Directory documents;
  late _RollbackDatabase database;
  late _OwnerDb db;
  late _Files files;
  late IoPhotoDeletionJournal journal;
  late PhotoRepository repository;
  late Project project;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('photo_file_safety_');
    documents = await Directory(p.join(directory.path, 'documents')).create();
    final opened = await IsarDatabase.open(
      schemas: DbService.schemas,
      directory: directory.path,
      name: 'photos_${DateTime.now().microsecondsSinceEpoch}',
      inspector: false,
    );
    database = _RollbackDatabase(opened.isar);
    db = _OwnerDb();
    await db.initWithDatabaseForTest(database);
    serviceLocator.registerSingleton<DbService>(db);
    files = _Files(documents.path);
    journal = IoPhotoDeletionJournal(documents.path);
    repository = PhotoRepository(fileStore: files, deletionJournal: journal);
    project = Project()
      ..name = '设备项目'
      ..ownerUserId = db.owner
      ..createdAt = DateTime(2026, 10, 18)
      ..updatedAt = DateTime(2026, 10, 18);
    await database.writeTxn(() async {
      project.id = await database.isar.projects.put(project);
    });
  });

  tearDown(() async {
    await serviceLocator.reset();
    if (database.isar.isOpen) await database.close();
    // Only the unique test directory may be removed recursively.
    expect(await directory.resolveSymbolicLinks(), directory.absolute.path);
    expect(p.isWithin(Directory.systemTemp.path, directory.path), isTrue);
    await directory.delete(recursive: true);
  });

  Future<PhotoItem> seed({String? path, String? owner = 'owner-a'}) async {
    final file = File(
      path ?? p.join(documents.path, '设备项目', 'Phone', 'old.jpg'),
    );
    await file.parent.create(recursive: true);
    await file.writeAsString('original image');
    final item = PhotoItem()
      ..createdAt = DateTime(2026, 10, 18)
      ..dateIndexed = DateTime(2026, 10, 18)
      ..filePath = file.path
      ..fileName = p.basename(file.path)
      ..projectId = project.id
      ..projectName = project.name
      ..ownerUserId = owner
      ..description = 'old remark';
    await database.writeTxn(() async {
      item.id = await database.isar.photoItems.put(item);
    });
    return item;
  }

  Future<File> source() async =>
      File(p.join(directory.path, 'source.jpg')).writeAsString('source image');

  Future<PhotoItem> capture(File input, {bool deleteSource = true}) =>
      repository.processAndSavePhoto(
        tempPath: input.path,
        projectName: project.name,
        projectId: project.id,
        description: 'new remark',
        deviceName: 'Phone',
        deleteSource: deleteSource,
      );

  test(
    'description rollback leaves the file, database and caller unchanged',
    () async {
      final photo = await seed();
      database.failNextWrite = true;
      await expectLater(
        repository.updatePhotoDescription(photo, 'failed remark'),
        throwsStateError,
      );
      expect(photo.description, 'old remark');
      expect((await db.getPhoto(photo.id))!.description, 'old remark');
      expect(await File(photo.filePath).readAsString(), 'original image');
      expect(files.renamed, isEmpty);

      // A remark update patches the latest record rather than replacing its
      // concurrent stage assignment with the stale caller's snapshot.
      await database.writeTxn(() async {
        final latest = (await database.isar.photoItems.get(photo.id))!;
        latest.projectStageName = '验收';
        await database.isar.photoItems.put(latest);
      });
      expect(
        await repository.updatePhotoDescription(photo, 'saved remark'),
        isNull,
      );
      expect(photo.description, 'saved remark');
      expect(photo.projectStageName, '验收');
      expect((await db.getPhoto(photo.id))!.filePath, photo.filePath);
      expect(await File(photo.filePath).readAsString(), 'original image');
    },
  );

  test(
    'delete rollback keeps the file and recovery retires its intent',
    () async {
      final photo = await seed();
      database.failNextWrite = true;
      await expectLater(repository.deletePhotos([photo]), throwsStateError);
      expect(await db.getPhoto(photo.id), isNotNull);
      expect(await File(photo.filePath).readAsString(), 'original image');
      expect(await journal.pending(), hasLength(1));
      await PhotoRepository(fileStore: files).getAllPhotos();
      expect(await journal.pending(), isEmpty);
      expect(await File(photo.filePath).readAsString(), 'original image');
    },
  );

  test(
    'capture rollback keeps source and recovers only the uncommitted copy',
    () async {
      final input = await source();
      files.afterCopy = () async {
        database.failNextWrite = true;
      };
      await expectLater(capture(input), throwsStateError);
      expect(await input.readAsString(), 'source image');
      expect(await database.isar.photoItems.count(), 0);
      final orphan = (await journal.pending()).single.path;
      expect(await File(orphan).readAsString(), 'source image');
      await PhotoRepository(fileStore: files).getAllPhotos();
      expect(await File(orphan).exists(), isFalse);
      expect(await input.exists(), isTrue);
      expect(await journal.pending(), isEmpty);
    },
  );

  test(
    'failed file cleanup survives repository and journal recreation',
    () async {
      final photo = await seed();
      files.failDelete = true;
      await repository.deletePhotos([photo]);
      expect(await db.getPhoto(photo.id), isNull);
      expect(await File(photo.filePath).exists(), isTrue);
      expect(await journal.pending(), hasLength(1));
      final restartedFiles = _Files(documents.path);
      await PhotoRepository(fileStore: restartedFiles).getAllPhotos();
      expect(await File(photo.filePath).exists(), isFalse);
      expect(await IoPhotoDeletionJournal(documents.path).pending(), isEmpty);
    },
  );

  for (final alias in [false, true]) {
    test('cleanup preserves another account reference, alias=$alias', () async {
      final photo = await seed();
      final foreign = PhotoItem()
        ..createdAt = photo.createdAt
        ..dateIndexed = photo.dateIndexed
        ..filePath = alias
            ? '${p.dirname(photo.filePath)}${p.separator}.${p.separator}${photo.fileName}'
            : photo.filePath
        ..fileName = photo.fileName
        ..ownerUserId = 'owner-b';
      await database.writeTxn(() async {
        foreign.id = await database.isar.photoItems.put(foreign);
      });
      await repository.deletePhotos([photo]);
      expect(await db.getPhoto(photo.id), isNull);
      expect(await File(foreign.filePath).readAsString(), 'original image');
      expect(await journal.pending(), isEmpty);
      db.changeOwner('owner-b');
      expect((await repository.getAllPhotos()).single.id, foreign.id);
    });
  }

  test(
    'missing image and missing parent directories do not block record deletion',
    () async {
      final photo = await seed();
      final parent = File(photo.filePath).parent;
      expect(
        p.isWithin(documents.path, await parent.resolveSymbolicLinks()),
        isTrue,
      );
      await parent.delete(recursive: true);
      await repository.deletePhotos([photo]);
      expect(await db.getPhoto(photo.id), isNull);
      expect(await journal.pending(), isEmpty);
    },
  );

  test('concurrent duplicate deletion is idempotent', () async {
    final photo = await seed();
    final other = PhotoRepository(fileStore: files);
    await Future.wait([
      repository.deletePhotos([photo, photo]),
      other.deletePhotos([photo]),
    ]);
    expect(await db.getPhoto(photo.id), isNull);
    expect(await File(photo.filePath).exists(), isFalse);
    expect(await journal.pending(), isEmpty);
  });

  test('concurrent captures use distinct immutable archive names', () async {
    final input = await source();
    final photos = await Future.wait([
      capture(input, deleteSource: false),
      capture(input, deleteSource: false),
    ]);
    expect(photos.map((photo) => photo.filePath).toSet(), hasLength(2));
    for (final photo in photos) {
      expect(await File(photo.filePath).readAsString(), 'source image');
      expect(photo.fileName, matches(RegExp(r'^photo_[a-f0-9]{32}\.jpg$')));
    }
    expect(await database.isar.photoItems.count(), 2);
    expect(await journal.pending(), isEmpty);
  });

  for (final sameOwner in [false, true]) {
    test(
      'session change during copy invalidates save and queued work, sameOwner=$sameOwner',
      () async {
        final input = await source();
        final copied = Completer<void>();
        final release = Completer<void>();
        files.afterCopy = () async {
          copied.complete();
          await release.future;
        };
        final first = capture(input);
        final firstFailure = expectLater(
          first,
          throwsA(isA<PhotoOperationInvalidated>()),
        );
        await copied.future;
        final queued = capture(input);
        final queuedFailure = expectLater(
          queued,
          throwsA(isA<PhotoOperationInvalidated>()),
        );
        db.changeOwner(sameOwner ? 'owner-a' : 'owner-b');
        release.complete();
        await Future.wait([firstFailure, queuedFailure]);
        expect(await database.isar.photoItems.count(), 0);
        expect(await input.readAsString(), 'source image');
        final orphan = (await journal.pending()).single.path;
        if (!sameOwner) {
          await repository.getAllPhotos();
          expect(await File(orphan).exists(), isTrue);
          db.changeOwner('owner-a');
        }
        await repository.getAllPhotos();
        expect(await File(orphan).exists(), isFalse);
        expect(await journal.pending(), isEmpty);
      },
    );
  }

  test(
    'another repository cannot recover a capture that has not committed',
    () async {
      final input = await source();
      final copied = Completer<void>();
      final release = Completer<void>();
      files.afterCopy = () async {
        copied.complete();
        await release.future;
      };
      final saving = capture(input);
      await copied.future;
      var readFinished = false;
      final reading = PhotoRepository(fileStore: files).getAllPhotos().then((
        value,
      ) {
        readFinished = true;
        return value;
      });
      await Future<void>.delayed(Duration.zero);
      expect(readFinished, isFalse);
      final pending = (await journal.pending()).single;
      expect(await File(pending.path).readAsString(), 'source image');
      release.complete();
      final saved = await saving;
      expect((await reading).single.id, saved.id);
      expect(await File(saved.filePath).readAsString(), 'source image');
      expect(await journal.pending(), isEmpty);
    },
  );

  test(
    'deleted parent during file IO prevents inserting a stale project relation',
    () async {
      final input = await source();
      files.afterCopy = () => database.writeTxn(() async {
        await database.isar.projects.delete(project.id);
      });
      await expectLater(capture(input), throwsStateError);
      expect(await database.isar.photoItems.count(), 0);
      expect(await input.exists(), isTrue);
      await repository.getAllPhotos();
      expect(await journal.pending(), isEmpty);
    },
  );

  test(
    'restore waits for copy and rejects its old context before rebinding',
    () async {
      final input = await source();
      final backup = File(p.join(directory.path, 'backup.isar'));
      await database.isar.copyToFile(backup.path);
      final copied = Completer<void>();
      final release = Completer<void>();
      files.afterCopy = () async {
        copied.complete();
        await release.future;
      };
      final saving = capture(input);
      final failedSave = expectLater(
        saving,
        throwsA(isA<PhotoOperationInvalidated>()),
      );
      await copied.future;
      var prepared = false;
      final prepare = db.prepareForDatabaseRestore().then((_) {
        prepared = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(prepared, isFalse);
      release.complete();
      await failedSave;
      await prepare;
      final livePath = database.isar.path!;
      await database.close();
      await backup.copy(livePath);
      await db.reopenAfterRestore();
      db.finishDatabaseRestore();
      expect(await repository.getAllPhotos(), isEmpty);
      expect(await input.readAsString(), 'source image');
      expect(await journal.pending(), isEmpty);
    },
  );

  test(
    'restored row keeps a file whose earlier cleanup was interrupted',
    () async {
      final photo = await seed();
      final backup = File(p.join(directory.path, 'backup.isar'));
      await database.isar.copyToFile(backup.path);
      files.failDelete = true;
      await repository.deletePhotos([photo]);
      expect(await journal.pending(), hasLength(1));
      await db.prepareForDatabaseRestore();
      final livePath = database.isar.path!;
      await database.close();
      await backup.copy(livePath);
      await db.reopenAfterRestore();
      db.finishDatabaseRestore();
      files.failDelete = false;
      expect((await repository.getAllPhotos()).single.id, photo.id);
      expect(await File(photo.filePath).readAsString(), 'original image');
      expect(await journal.pending(), isEmpty);
    },
  );

  test('stale id reuse cannot edit or delete a replacement photo', () async {
    final photo = await seed();
    final replacement = await seed(
      path: p.join(documents.path, '设备项目', 'Phone', 'replacement.jpg'),
    );
    await database.writeTxn(() async {
      await database.isar.photoItems.delete(replacement.id);
      replacement.id = photo.id;
      await database.isar.photoItems.put(replacement);
    });
    await expectLater(
      repository.updatePhotoDescription(photo, 'wrong'),
      throwsStateError,
    );
    await expectLater(repository.deletePhotos([photo]), throwsStateError);
    expect((await db.getPhoto(photo.id))!.filePath, replacement.filePath);
    expect(await File(photo.filePath).exists(), isTrue);
    expect(await File(replacement.filePath).exists(), isTrue);
  });

  test('new photo project retains local-only creation semantics', () async {
    final input = await source();
    final saved = await repository.processAndSavePhoto(
      tempPath: input.path,
      projectName: '新的本地项目',
      description: '',
      deviceName: 'Phone',
    );
    final parent = (await db.getProject(saved.projectId!))!;
    expect(parent.ownerUserId, db.owner);
    expect(parent.syncId, isNull);
    expect(parent.isDirty, isFalse);
    expect(parent.remoteId, isNull);
  });

  test('one corrupt cleanup record does not block valid intents', () async {
    final photo = await seed();
    await database.writeTxn(() async {
      await database.isar.photoItems.delete(photo.id);
    });
    await journal.prepare(photo.filePath, db.owner);
    final journalDirectory = Directory(
      p.join(documents.path, IoPhotoDeletionJournal.directoryName),
    );
    final invalidJson = File(p.join(journalDirectory.path, '${'a' * 32}.json'));
    final invalidVersion = File(
      p.join(journalDirectory.path, '${'b' * 32}.json'),
    );
    await invalidJson.writeAsString('{interrupted');
    await invalidVersion.writeAsString('{"version":7,"path":"unknown"}');
    final diagnostics = <String>[];
    final recovering = IoPhotoDeletionJournal(
      documents.path,
      onInvalidEntry: (path, error, trace) {
        diagnostics.add(path);
      },
    );
    await PhotoRepository(
      fileStore: files,
      deletionJournal: recovering,
    ).getAllPhotos();
    expect(await File(photo.filePath).exists(), isFalse);
    expect(await invalidJson.readAsString(), '{interrupted');
    expect(await invalidVersion.exists(), isTrue);
    expect(diagnostics, containsAll([invalidJson.path, invalidVersion.path]));
    expect(await recovering.pending(), isEmpty);
  });

  test(
    'cleanup refuses traversal, database files and outside archive paths',
    () async {
      final outside = File(p.join(directory.path, 'outside.jpg'));
      await outside.writeAsString('outside');
      for (final path in [
        outside.path,
        p.join(documents.path, 'database.isar'),
        p.join(documents.path, 'project', '..', '..', 'outside.jpg'),
        p.join(
          documents.path,
          IoPhotoDeletionJournal.directoryName,
          'device',
          'image.jpg',
        ),
        'relative/project/image.jpg',
      ]) {
        await expectLater(journal.prepare(path, db.owner), throwsStateError);
      }
      expect(await outside.readAsString(), 'outside');
    },
  );

  test('cleanup rejects a linked archive directory', () async {
    final target = await Directory(p.join(directory.path, 'outside')).create();
    final targetFile = await File(
      p.join(target.path, 'image.jpg'),
    ).writeAsString('outside');
    final projectFolder = await Directory(
      p.join(documents.path, 'project'),
    ).create();
    final linkPath = p.join(projectFolder.path, 'device');
    await _directoryLink(linkPath, target.path);
    try {
      await expectLater(
        journal.prepare(p.join(linkPath, 'image.jpg'), db.owner),
        throwsStateError,
      );
      expect(await targetFile.readAsString(), 'outside');
    } finally {
      // Remove only the link itself, never recursively follow a reparse point.
      await Link(linkPath).delete();
    }
  });

  test('trusted root alias supports archive creation and cleanup', () async {
    final aliasPath = p.join(directory.path, 'documents-alias');
    await _directoryLink(aliasPath, documents.path);
    try {
      final aliasJournal = IoPhotoDeletionJournal(aliasPath);
      final aliasRepository = PhotoRepository(
        fileStore: _Files(aliasPath),
        deletionJournal: aliasJournal,
      );
      final input = await source();
      final photo = await aliasRepository.processAndSavePhoto(
        tempPath: input.path,
        projectName: project.name,
        projectId: project.id,
        description: 'root alias',
        deviceName: 'Phone',
      );
      expect(p.isWithin(aliasPath, photo.filePath), isTrue);
      expect(await File(photo.filePath).readAsString(), 'source image');
      expect(await aliasJournal.pending(), isEmpty);
      await aliasRepository.deletePhotos([photo]);
      expect(await db.getPhoto(photo.id), isNull);
      expect(await File(photo.filePath).exists(), isFalse);
      expect(await aliasJournal.pending(), isEmpty);

      // Trust in the root alias must not extend to a project/device junction.
      final outside = await Directory(
        p.join(directory.path, 'outside'),
      ).create();
      final nestedLink = p.join(documents.path, project.name, 'UnsafeDevice');
      await _directoryLink(nestedLink, outside.path);
      try {
        await expectLater(
          aliasJournal.prepare(
            p.join(aliasPath, project.name, 'UnsafeDevice', 'image.jpg'),
            db.owner,
          ),
          throwsStateError,
        );
      } finally {
        await Link(nestedLink).delete();
      }
    } finally {
      await Link(aliasPath).delete();
    }
  });

  for (final deleteAlias in [false, true]) {
    test(
      'root alias shared reference survives deletion, deleteAlias=$deleteAlias',
      () async {
        final aliasPath = p.join(directory.path, 'documents-alias');
        await _directoryLink(aliasPath, documents.path);
        try {
          final canonicalPath = p.join(
            documents.path,
            '设备项目',
            'Phone',
            'shared.jpg',
          );
          final aliasedPath = p.join(aliasPath, '设备项目', 'Phone', 'shared.jpg');
          final deleted = await seed(
            path: deleteAlias ? aliasedPath : canonicalPath,
          );
          final retained = await seed(
            path: deleteAlias ? canonicalPath : aliasedPath,
            owner: 'owner-b',
          );
          final aliasRepository = PhotoRepository(fileStore: _Files(aliasPath));
          await aliasRepository.deletePhotos([deleted]);
          expect(await db.getPhoto(deleted.id), isNull);
          expect(
            await File(retained.filePath).readAsString(),
            'original image',
          );
          expect(await journal.pending(), isEmpty);
          db.changeOwner('owner-b');
          expect((await aliasRepository.getAllPhotos()).single.id, retained.id);
        } finally {
          await Link(aliasPath).delete();
        }
      },
    );
  }

  test(
    'unresolved reference retains cleanup intent until resolution recovers',
    () async {
      final photo = await seed();
      final referenceRoot = await Directory(
        p.join(directory.path, 'reference-target'),
      ).create();
      final aliasPath = p.join(directory.path, 'reference-alias');
      await _directoryLink(aliasPath, referenceRoot.path);
      try {
        await seed(path: p.join(aliasPath, 'foreign.jpg'), owner: 'owner-b');
        expect(
          p.isWithin(
            directory.path,
            await referenceRoot.resolveSymbolicLinks(),
          ),
          isTrue,
        );
        await referenceRoot.delete(recursive: true);
        await repository.deletePhotos([photo]);
        expect(await db.getPhoto(photo.id), isNull);
        expect(await File(photo.filePath).readAsString(), 'original image');
        expect(await journal.pending(), hasLength(1));

        // Once the link resolves again, its missing image can be distinguished
        // from the unrelated file awaiting cleanup. Recovery must retry it.
        await referenceRoot.create();
        await repository.getAllPhotos();
        expect(await File(photo.filePath).exists(), isFalse);
        expect(await journal.pending(), isEmpty);
      } finally {
        await Link(aliasPath).delete();
      }
    },
  );
}

String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";

Future<void> _directoryLink(String linkPath, String targetPath) async {
  if (Platform.isWindows) {
    // Junction creation is unprivileged on Windows and exercises reparse
    // resolution without requiring developer-mode symbolic-link privileges.
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'New-Item -ItemType Junction -Path ${_psQuote(linkPath)} -Target ${_psQuote(targetPath)} | Out-Null',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  } else {
    await Link(linkPath).create(targetPath);
  }
}

final class _OwnerDb extends DbService {
  String? owner = 'owner-a';
  int epoch = 0;
  @override
  String? get currentOwnerUserId => owner;
  @override
  int get photoSessionEpoch => epoch;
  void changeOwner(String? value) {
    owner = value;
    epoch++;
  }
}

final class _RollbackDatabase extends IsarDatabase {
  _RollbackDatabase(super.isar);
  bool failNextWrite = false;
  @override
  Future<T> writeTxn<T>(Future<T> Function() callback, {bool silent = false}) {
    final fail = failNextWrite;
    failNextWrite = false;
    return super.writeTxn(() async {
      final value = await callback();
      if (fail) throw StateError('injected transaction rollback');
      return value;
    }, silent: silent);
  }
}

final class _Files implements PhotoFileStore {
  _Files(this.root);
  final String root;
  final _io = const IoPhotoFileStore();
  bool failDelete = false;
  Future<void> Function()? afterCopy;
  final renamed = <String>[];
  @override
  Future<String> appDocumentsPath() async => root;
  @override
  Future<String> availablePath(String directoryPath, String fileName) =>
      _io.availablePath(directoryPath, fileName);
  @override
  String basename(String path) => _io.basename(path);
  @override
  Future<void> copyFile(String sourcePath, String targetPath) async {
    await _io.copyFile(sourcePath, targetPath);
    await afterCopy?.call();
  }

  @override
  Future<void> deleteFileIfExists(String path) async {
    if (failDelete) {
      throw FileSystemException('injected file delete failure', path);
    }
    await _io.deleteFileIfExists(path);
  }

  @override
  Future<void> deleteSourceFile(String path) => _io.deleteSourceFile(path);
  @override
  String dirname(String path) => _io.dirname(path);
  @override
  Future<void> ensureDirectory(String path) => _io.ensureDirectory(path);
  @override
  Future<bool> fileExists(String path) => _io.fileExists(path);
  @override
  Future<String> renameFile(String sourcePath, String targetPath) async {
    renamed.add(sourcePath);
    return _io.renameFile(sourcePath, targetPath);
  }
}
