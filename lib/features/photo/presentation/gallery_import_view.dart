import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:life_log/common/theme/app_motion.dart';
import 'package:life_log/common/theme/app_radius.dart';
import 'package:life_log/common/theme/app_spacing.dart';
import 'package:life_log/common/widgets/app_button.dart';
import 'package:life_log/common/widgets/app_form_feedback.dart';
import 'package:life_log/common/widgets/app_press_feedback.dart';
import 'package:life_log/common/widgets/app_safe_bottom_bar.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryImportItem {
  final String assetId;
  final String filePath;
  final DateTime capturedAt;
  final double? gpsLatitude;
  final double? gpsLongitude;

  const GalleryImportItem({
    required this.assetId,
    required this.filePath,
    required this.capturedAt,
    this.gpsLatitude,
    this.gpsLongitude,
  });
}

class GalleryImportResult {
  final List<GalleryImportItem> items;
  final int skippedCount;

  const GalleryImportResult({required this.items, this.skippedCount = 0});

  int get count => items.length;
}

class GalleryImportAsset {
  final String id;
  final String? title;
  final Future<Uint8List?> Function() loadThumbnail;
  final Future<GalleryImportItem?> Function() loadForImport;

  const GalleryImportAsset({
    required this.id,
    this.title,
    required this.loadThumbnail,
    required this.loadForImport,
  });
}

abstract class GalleryImportSource {
  Future<bool> requestAccess();
  Future<void> openSettings();
  Future<List<GalleryImportAsset>> loadPage({
    required int page,
    required int pageSize,
  });
}

class PhotoManagerGalleryImportSource implements GalleryImportSource {
  AssetPathEntity? _path;

  @override
  Future<bool> requestAccess() async {
    final permission = await PhotoManager.requestPermissionExtend();
    return permission.hasAccess;
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();

  @override
  Future<List<GalleryImportAsset>> loadPage({
    required int page,
    required int pageSize,
  }) async {
    final path = _path ??= await _resolvePath();
    if (path == null) return const <GalleryImportAsset>[];
    final assets = await path.getAssetListPaged(page: page, size: pageSize);
    return assets.map(_toAsset).toList(growable: false);
  }

  Future<AssetPathEntity?> _resolvePath() async {
    final paths = await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: RequestType.image,
      filterOption: FilterOptionGroup(
        imageOption: const FilterOption(
          sizeConstraint: SizeConstraint(ignoreSize: true),
        ),
        orders: [
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );
    return paths.isEmpty ? null : paths.first;
  }

  GalleryImportAsset _toAsset(AssetEntity asset) => GalleryImportAsset(
    id: asset.id,
    title: asset.title,
    loadThumbnail: () =>
        asset.thumbnailDataWithSize(const ThumbnailSize.square(300)),
    loadForImport: () async {
      try {
        final file = await asset.loadFile();
        if (file == null || !await file.exists()) return null;
        double? latitude = asset.latLng?.latitude;
        double? longitude = asset.latLng?.longitude;
        if (latitude == null || longitude == null) {
          try {
            final location = await asset.latlngAsync();
            latitude = location?.latitude;
            longitude = location?.longitude;
          } catch (_) {
            // GPS is optional local metadata; unreadable values stay absent.
          }
        }
        return GalleryImportItem(
          assetId: asset.id,
          filePath: file.path,
          capturedAt: asset.createDateTime,
          gpsLatitude: latitude,
          gpsLongitude: longitude,
        );
      } catch (_) {
        return null;
      }
    },
  );
}

enum _GalleryStatus { loading, ready, empty, permissionDenied, failure }

class GalleryImportView extends StatefulWidget {
  final GalleryImportSource? source;

  const GalleryImportView({super.key, this.source});

  @override
  State<GalleryImportView> createState() => _GalleryImportViewState();
}

class _GalleryImportViewState extends State<GalleryImportView> {
  static const int _pageSize = 80;

  late final GalleryImportSource _source;
  final List<GalleryImportAsset> _assets = <GalleryImportAsset>[];
  final Set<String> _assetIds = <String>{};
  final Map<String, GalleryImportAsset> _selected =
      <String, GalleryImportAsset>{};
  _GalleryStatus _status = _GalleryStatus.loading;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _importing = false;
  int _page = 0;
  int _generation = 0;
  String? _loadMoreError;
  String? _importError;

  @override
  void initState() {
    super.initState();
    _source = widget.source ?? PhotoManagerGalleryImportSource();
    _initialize();
  }

  Future<void> _initialize() async {
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _status = _GalleryStatus.loading;
        _assets.clear();
        _assetIds.clear();
        _selected.clear();
        _page = 0;
        _hasMore = true;
        _loadingMore = false;
        _loadMoreError = null;
        _importError = null;
      });
    }

    try {
      final hasAccess = await _source.requestAccess();
      if (!mounted || generation != _generation) return;
      if (!hasAccess) {
        setState(() => _status = _GalleryStatus.permissionDenied);
        return;
      }
      await _loadPage(generation);
      if (!mounted || generation != _generation) return;
      setState(() {
        _status = _assets.isEmpty ? _GalleryStatus.empty : _GalleryStatus.ready;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _status = _GalleryStatus.failure);
    }
  }

  Future<void> _loadPage(int generation) async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await _source.loadPage(page: _page, pageSize: _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        for (final asset in page) {
          if (_assetIds.add(asset.id)) _assets.add(asset);
        }
        _page++;
        _hasMore = page.length == _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = '加载更多照片失败';
      });
      if (_assets.isEmpty) rethrow;
    }
  }

  void _loadMoreFromScroll() {
    if (_status != _GalleryStatus.ready ||
        _loadingMore ||
        !_hasMore ||
        _loadMoreError != null) {
      return;
    }
    _loadPage(_generation);
  }

  void _toggleSelection(GalleryImportAsset asset) {
    if (_importing) return;
    setState(() {
      if (_selected.containsKey(asset.id)) {
        _selected.remove(asset.id);
      } else {
        _selected[asset.id] = asset;
      }
      _importError = null;
    });
  }

  Future<void> _confirmImport() async {
    if (_importing || _selected.isEmpty) return;
    setState(() {
      _importing = true;
      _importError = null;
    });
    final items = <GalleryImportItem>[];
    var skipped = 0;
    for (final asset in _selected.values) {
      try {
        final item = await asset.loadForImport();
        if (item == null) {
          skipped++;
        } else {
          items.add(item);
        }
      } catch (_) {
        skipped++;
      }
    }
    if (!mounted) return;
    if (items.isEmpty) {
      setState(() {
        _importing = false;
        _importError = '无法读取所选照片，请重试。';
      });
      return;
    }
    Navigator.of(
      context,
    ).pop(GalleryImportResult(items: items, skippedCount: skipped));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedCount = _selected.length;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: colors.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colors.onSurface,
        titleSpacing: AppSpacing.md,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '选择照片',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
            Text(
              selectedCount == 0 ? '仅保存在本机' : '已选 $selectedCount 张',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '权限设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _source.openSettings(),
          ),
        ],
      ),
      body: _buildBody(theme),
      bottomNavigationBar:
          _status == _GalleryStatus.ready || _status == _GalleryStatus.empty
          ? _buildBottomBar(theme)
          : null,
    );
  }

  Widget _buildBody(ThemeData theme) {
    final colors = theme.colorScheme;
    switch (_status) {
      case _GalleryStatus.loading:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(strokeWidth: 2.5),
              const SizedBox(height: AppSpacing.md),
              Text(
                '正在读取本机相册…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      case _GalleryStatus.permissionDenied:
        return _GalleryStateMessage(
          icon: Icons.photo_library_outlined,
          title: '需要照片访问权限',
          message: '只读取你选择的本地照片，不会上传或同步到云端。',
          primaryLabel: '授予权限',
          onPrimary: _initialize,
          secondaryLabel: '打开系统设置',
          onSecondary: () => _source.openSettings(),
        );
      case _GalleryStatus.failure:
        return _GalleryStateMessage(
          icon: Icons.cloud_off_outlined,
          title: '读取相册失败',
          message: '请重试读取本机照片。',
          primaryLabel: '重试',
          onPrimary: _initialize,
        );
      case _GalleryStatus.empty:
        return _GalleryStateMessage(
          icon: Icons.image_not_supported_outlined,
          title: '没有可导入的照片',
          message: '本机相册中暂无可读取的图片。',
          primaryLabel: '重新读取',
          onPrimary: _initialize,
        );
      case _GalleryStatus.ready:
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.pixels >
                notification.metrics.maxScrollExtent - 600) {
              _loadMoreFromScroll();
            }
            return false;
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 840
                  ? 5
                  : constraints.maxWidth >= 600
                  ? 4
                  : 3;
              return GridView.builder(
                key: const ValueKey('gallery-import-grid'),
                padding: const EdgeInsets.all(AppSpacing.xs),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: AppSpacing.xs,
                  mainAxisSpacing: AppSpacing.xs,
                ),
                itemCount:
                    _assets.length +
                    (_hasMore || _loadMoreError != null ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index >= _assets.length) {
                    if (_loadMoreError != null) {
                      return Center(
                        child: TextButton(
                          onPressed: _loadMoreFromScroll,
                          child: const Text('重试'),
                        ),
                      );
                    }
                    return const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }
                  final asset = _assets[index];
                  return _GalleryAssetTile(
                    key: ValueKey('gallery-asset-${asset.id}'),
                    asset: asset,
                    index: index,
                    selected: _selected.containsKey(asset.id),
                    enabled: !_importing,
                    onTap: () => _toggleSelection(asset),
                  );
                },
              );
            },
          ),
        );
    }
  }

  Widget _buildBottomBar(ThemeData theme) {
    final colors = theme.colorScheme;
    return AppSafeBottomBar(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_importError != null) AppFormFeedback(message: _importError!),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '仅保存在本机，保留相册原图。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton.primary(
            label: _importing
                ? '正在读取所选照片…'
                : _selected.isEmpty
                ? '请选择要导入的照片'
                : '导入 ${_selected.length} 张',
            icon: Icons.download_rounded,
            height: 48,
            isLoading: _importing,
            onPressed: _importing || _selected.isEmpty ? null : _confirmImport,
          ),
        ],
      ),
    );
  }
}

class _GalleryAssetTile extends StatefulWidget {
  final GalleryImportAsset asset;
  final int index;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _GalleryAssetTile({
    super.key,
    required this.asset,
    required this.index,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_GalleryAssetTile> createState() => _GalleryAssetTileState();
}

class _GalleryAssetTileState extends State<_GalleryAssetTile> {
  late final Future<Uint8List?> _thumbnail;

  @override
  void initState() {
    super.initState();
    _thumbnail = widget.asset.loadThumbnail();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: '照片 ${widget.index + 1}${widget.selected ? '，已选择' : ''}',
      child: AppPressFeedback(
        enabled: widget.enabled,
        child: GestureDetector(
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.fast),
            curve: AppMotion.standardDecelerate,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              border: Border.all(
                color: widget.selected ? colors.primary : Colors.transparent,
                width: 2,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.xs - 2),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FutureBuilder<Uint8List?>(
                    future: _thumbnail,
                    builder: (context, snapshot) {
                      final data = snapshot.data;
                      if (data != null) {
                        return Image.memory(
                          data,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        );
                      }
                      if (snapshot.hasError ||
                          snapshot.connectionState == ConnectionState.done) {
                        return ColoredBox(
                          color: colors.surfaceContainerLow,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: colors.onSurfaceVariant,
                          ),
                        );
                      }
                      return ColoredBox(
                        color: colors.surfaceContainerLow,
                        child: const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    },
                  ),
                  if (widget.selected)
                    ColoredBox(color: colors.primary.withValues(alpha: 0.16)),
                  Positioned(
                    top: AppSpacing.xs + 2,
                    right: AppSpacing.xs + 2,
                    child: AnimatedContainer(
                      duration: AppMotion.duration(context, AppMotion.fast),
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: widget.selected
                            ? colors.primary
                            : colors.surface.withValues(alpha: 0.86),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.selected
                              ? colors.onPrimary
                              : colors.outline,
                          width: 1.5,
                        ),
                      ),
                      child: widget.selected
                          ? Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: colors.onPrimary,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryStateMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const _GalleryStateMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, size: 26, color: colors.onPrimaryContainer),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              AppButton.primary(
                label: primaryLabel,
                onPressed: onPrimary,
                height: 48,
              ),
              if (secondaryLabel != null && onSecondary != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AppButton.text(
                  label: secondaryLabel!,
                  onPressed: onSecondary,
                  height: 48,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
