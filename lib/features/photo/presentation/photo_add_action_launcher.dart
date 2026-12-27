import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:life_log/common/widgets/app_page_route.dart';
import 'package:get_storage/get_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:life_log/common/services/log_service.dart';
import 'package:life_log/core/di/service_locator.dart';
import 'package:life_log/features/photo/application/save_photo_from_path.dart';
import 'package:life_log/features/photo/presentation/capture_dialog.dart';
import 'package:life_log/features/photo/presentation/gallery_import_view.dart';
import 'package:life_log/common/services/auth_service.dart';

final class PhotoPendingCaptureStore {
  static const _projectKey = 'photo.pendingCapture.projectName';
  static const _projectIdKey = 'photo.pendingCapture.projectId';
  static const _stageKey = 'photo.pendingCapture.stageName';

  final GetStorage _storage;

  PhotoPendingCaptureStore({GetStorage? storage})
    : _storage = storage ?? GetStorage();

  Future<void> rememberProject(
    String? projectName, {
    int? projectId,
    String? stageName,
  }) async {
    final normalized = projectName?.trim();
    if (normalized == null || normalized.isEmpty) {
      await clear();
      return;
    }
    await _storage.write(_projectKey, normalized);
    await _storage.write(_projectIdKey, projectId);
    await _storage.write(_stageKey, stageName?.trim());
  }

  String? readProject() {
    final value = _storage.read<String>(_projectKey)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? readStage() => _storage.read<String>(_stageKey);
  int? readProjectId() => _storage.read<int>(_projectIdKey);

  Future<void> clear() async {
    await _storage.remove(_stageKey);
    await _storage.remove(_projectIdKey);
    await _storage.remove(_projectKey);
  }
}

Future<void> capturePhotoWithSystemCamera(
  BuildContext context, {
  String? initialProject,
  int? initialProjectId,
  String? initialProjectStageName,
  Future<void> Function()? onSaved,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final pendingCaptureStore = PhotoPendingCaptureStore();
  await pendingCaptureStore.rememberProject(
    initialProject,
    projectId: initialProjectId,
    stageName: initialProjectStageName,
  );
  try {
    final image = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 95,
    );
    if (image == null) {
      await pendingCaptureStore.clear();
      return;
    }

    await pendingCaptureStore.clear();
    if (!context.mounted) return;

    final activeMessenger = ScaffoldMessenger.maybeOf(context);
    showCaptureDialog(
      context,
      initialProject: initialProject,
      previewFilePath: image.path,
      sourceLabel: "现场拍摄",
      initialProjectId: initialProjectId,
      initialProjectStageName: initialProjectStageName,
      onConfirm: (_, _) {},
      onConfirmWithProject:
          (projectName, description, projectStageName, projectId) =>
              _savePhotoFromPath(
                messenger: activeMessenger,
                tempPath: image.path,
                projectName: projectName,
                projectId: projectId,
                projectStageName: projectStageName,
                description: description,

                capturedAt: DateTime.now(),
                capturedAtSource: 'cameraNow',
                onSaved: onSaved,
              ),
    );
  } catch (error, stackTrace) {
    await pendingCaptureStore.clear();
    _logError('无法打开系统相机', error, stackTrace);
    _showSnack(messenger, '无法打开系统相机: $error');
  }
}

Future<void> importPhotoFromGallery(
  BuildContext context, {
  String? initialProject,
  int? initialProjectId,
  String? initialProjectStageName,
  Future<void> Function()? onSaved,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final session = _session;
    final result = await Navigator.of(context).push<GalleryImportResult>(
      appPageRoute<GalleryImportResult>(context, const GalleryImportView()),
    );
    if (result == null || !context.mounted || session != _session) return;

    if (result.items.isEmpty) return;
    showCaptureDialog(
      context,
      initialProject: initialProject,
      initialProjectId: initialProjectId,
      initialProjectStageName: initialProjectStageName,
      previewFilePaths: [for (final item in result.items) item.filePath],
      photoCount: result.count,
      sourceLabel: '相册 · 保留原图',
      onConfirm: (_, _) {},
      onConfirmWithProject: (projectName, description, stage, id) async {
        if (!context.mounted || session != _session) return;
        final device = await _deviceName();
        final save = serviceLocator<SavePhotoFromPath>();
        final failed = <GalleryImportItem>[];
        var completed = 0;
        Future<void> importBatch(List<GalleryImportItem> items) async {
          if (session != _session || !context.mounted) return;
          final progress = ValueNotifier<int>(0);
          final host = ScaffoldMessenger.maybeOf(context);
          final bar = items.length < 2
              ? null
              : host?.showSnackBar(
                  SnackBar(
                    duration: const Duration(hours: 1),
                    behavior: SnackBarBehavior.floating,
                    content: ValueListenableBuilder<int>(
                      valueListenable: progress,
                      builder: (_, value, _) => Row(
                        children: [
                          SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              value: value / items.length,
                              strokeWidth: 2,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text('正在导入照片  $value / ${items.length}'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
          try {
            for (final item in items) {
              if (session != _session || !context.mounted) return;
              final saved = await save(
                tempPath: item.filePath,
                projectName: projectName,
                projectId: id,
                projectStageName: stage,
                description: description,
                deviceName: device,
                deleteSource: false,
                capturedAt: item.capturedAt,
                capturedAtSource: 'gallery',
                gpsLatitude: item.gpsLatitude,
                gpsLongitude: item.gpsLongitude,
              );
              if (saved.failureOrNull != null) {
                failed.add(item);
              } else {
                completed++;
              }
              progress.value++;
            }
          } finally {
            bar?.close();
            if (bar == null) {
              progress.dispose();
            } else {
              bar.closed.whenComplete(progress.dispose);
            }
          }
          if (session != _session || !context.mounted) return;
          if (completed > 0) {
            try {
              await onSaved?.call();
            } catch (error, stackTrace) {
              _logError('刷新照片列表失败', error, stackTrace);
            }
          }
          if (session != _session || !context.mounted) return;
          final retry = failed.toList();
          failed.clear();
          host?.showSnackBar(
            SnackBar(
              content: Text(
                '已导入 $completed 张，保留相册原图${result.skippedCount > 0 ? ' · 跳过 ${result.skippedCount} 张' : ''}${retry.isNotEmpty ? ' · 失败 ${retry.length} 张' : ''}',
              ),
              action: retry.isEmpty
                  ? null
                  : SnackBarAction(
                      label: '重试失败项',
                      onPressed: () => importBatch(retry),
                    ),
            ),
          );
        }

        await importBatch(result.items);
      },
    );
  } catch (error, stackTrace) {
    _logError('无法导入相册照片', error, stackTrace);
    _showSnack(messenger, '无法导入相册照片: $error');
  }
}

Future<void> savePhotoFromCapturePath({
  required ScaffoldMessengerState? messenger,
  required String tempPath,
  required String projectName,
  int? projectId,
  String? projectStageName,
  required String description,
  DateTime? capturedAt,
  String? capturedAtSource,
  required Future<void> Function()? onSaved,
}) {
  return _savePhotoFromPath(
    messenger: messenger,
    tempPath: tempPath,
    projectName: projectName,
    projectId: projectId,
    projectStageName: projectStageName,
    description: description,

    capturedAt: capturedAt,
    capturedAtSource: capturedAtSource,
    onSaved: onSaved,
  );
}

Future<void> _savePhotoFromPath({
  required ScaffoldMessengerState? messenger,
  required String tempPath,
  required String projectName,
  int? projectId,
  String? projectStageName,
  required String description,

  DateTime? capturedAt,
  String? capturedAtSource,
  double? gpsLatitude,
  double? gpsLongitude,
  required Future<void> Function()? onSaved,
}) async {
  try {
    final result = await serviceLocator<SavePhotoFromPath>().call(
      tempPath: tempPath,
      projectName: projectName,
      projectId: projectId,
      projectStageName: projectStageName,
      description: description,
      deviceName: await _deviceName(),
      deleteSource: true,
      capturedAt: capturedAt,
      capturedAtSource: capturedAtSource,
      gpsLatitude: gpsLatitude,
      gpsLongitude: gpsLongitude,
    );
    final failure = result.failureOrNull;
    if (failure != null) {
      _showSnack(messenger, failure.message);
      return;
    }

    final entry = result.valueOrNull!;
    try {
      await onSaved?.call();
    } catch (error, stackTrace) {
      _logError('刷新照片列表失败', error, stackTrace);
    }

    _showSnack(messenger, '照片已保存至: ${entry.projectName}');
  } catch (error, stackTrace) {
    _logError('保存照片失败', error, stackTrace);
    _showSnack(messenger, '保存照片失败: $error');
  }
}

int? get _session => serviceLocator.isRegistered<AuthService>()
    ? serviceLocator<AuthService>().sessionEpoch
    : null;

Future<String> _deviceName() async {
  try {
    final deviceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final androidInfo = await deviceInfo.androidInfo;
      return androidInfo.model;
    }
    if (Platform.isIOS) {
      final iosInfo = await deviceInfo.iosInfo;
      return iosInfo.name;
    }
  } catch (error, stackTrace) {
    _logError('获取设备信息失败', error, stackTrace);
  }
  return 'UnknownDevice';
}

void _showSnack(ScaffoldMessengerState? messenger, String message) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void _logError(String message, Object error, StackTrace stackTrace) {
  if (serviceLocator.isRegistered<LogService>()) {
    serviceLocator<LogService>().error('Photo', '$message: $error', stackTrace);
  }
}
