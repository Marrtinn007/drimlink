import 'dart:typed_data';
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';

/// Custom Instagram / Facebook style in-app photo picker powered directly by
/// native `PHPhotoLibrary` (iOS) and `MediaStore` (Android) — never uses the
/// system PHPicker sheet.
class CustomPhotoPickerSheet extends StatefulWidget {
  final DrimLinkBle platform;
  final DrimFinish finish;
  final bool multiSelect;
  final int maxSelection;
  final String title;
  final String confirmLabel;
  final int singleMaxDimension;
  final int singleQuality;

  const CustomPhotoPickerSheet({
    super.key,
    required this.platform,
    required this.finish,
    this.multiSelect = true,
    this.maxSelection = 5,
    this.title = 'เลือกรูปภาพ',
    this.confirmLabel = 'ส่ง',
    this.singleMaxDimension = 1280,
    this.singleQuality = 88,
  });

  /// Opens the multi-select picker and returns compressed BLE-ready JPEG byte lists.
  static Future<List<Uint8List>?> pickMultipleCompressed(
    BuildContext context, {
    required DrimLinkBle platform,
    required DrimFinish finish,
    int maxSelection = 5,
  }) {
    final l10n = DrimL10n.of(context);
    return showModalBottomSheet<List<Uint8List>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.84,
        child: CustomPhotoPickerSheet(
          platform: platform,
          finish: finish,
          multiSelect: true,
          maxSelection: maxSelection,
          title: l10n.pickerTitle,
          confirmLabel: l10n.pickerSend,
        ),
      ),
    );
  }

  /// Opens the single-select picker and returns higher-resolution image bytes
  /// (ideal for interactive avatar cropping or QR image scanning).
  static Future<Uint8List?> pickSingle(
    BuildContext context, {
    required DrimLinkBle platform,
    required DrimFinish finish,
    String title = 'เลือกรูปภาพ',
    int maxDimension = 1280,
    int quality = 88,
  }) async {
    final res = await showModalBottomSheet<List<Uint8List>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.84,
        child: _SinglePhotoPickerWrapper(
          platform: platform,
          finish: finish,
          title: title,
          maxDimension: maxDimension,
          quality: quality,
        ),
      ),
    );
    if (res == null || res.isEmpty) return null;
    return res.first;
  }

  @override
  State<CustomPhotoPickerSheet> createState() => _CustomPhotoPickerSheetState();
}

class _SinglePhotoPickerWrapper extends StatelessWidget {
  final DrimLinkBle platform;
  final DrimFinish finish;
  final String title;
  final int maxDimension;
  final int quality;

  const _SinglePhotoPickerWrapper({
    required this.platform,
    required this.finish,
    required this.title,
    required this.maxDimension,
    required this.quality,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPhotoPickerSheet(
      platform: platform,
      finish: finish,
      multiSelect: false,
      maxSelection: 1,
      title: title,
      confirmLabel: 'เลือก',
      singleMaxDimension: maxDimension,
      singleQuality: quality,
    );
  }
}

class _CustomPhotoPickerSheetState extends State<CustomPhotoPickerSheet> {
  final ScrollController _scrollCtrl = ScrollController();
  final List<DrimPhotoAsset> _assets = [];
  final List<String> _selectedIds = [];
  final Map<String, Uint8List?> _thumbCache = {};
  final Set<String> _loadingThumbs = {};

  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _submitting = false;
  String _permissionState = 'unknown';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _requestAndLoad();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore || !_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 320) {
      _loadNextPage();
    }
  }

  Future<void> _requestAndLoad() async {
    setState(() {
      _loading = true;
      _permissionState = 'unknown';
    });
    final status = await widget.platform.requestPhotoPermission();
    if (!mounted) return;
    _permissionState = status;
    if (status == 'authorized' || status == 'limited') {
      _assets.clear();
      _hasMore = true;
      await _loadNextPage();
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadNextPage() async {
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    try {
      const pageSize = 60;
      final page = await widget.platform.listPhotos(
        offset: _assets.length,
        limit: pageSize,
      );
      if (!mounted) return;
      setState(() {
        _assets.addAll(page);
        if (page.length < pageSize) {
          _hasMore = false;
        }
      });
    } finally {
      _loadingMore = false;
    }
  }

  void _ensureThumbnail(String id) {
    if (_thumbCache.containsKey(id) || _loadingThumbs.contains(id)) return;
    _loadingThumbs.add(id);
    widget.platform
        .getPhotoThumbnail(id: id, width: 220, height: 220)
        .then((bytes) {
      _loadingThumbs.remove(id);
      if (!mounted) return;
      setState(() => _thumbCache[id] = bytes);
    });
  }

  Future<void> _onTapAsset(DrimPhotoAsset asset) async {
    if (_submitting) return;
    HapticFeedback.selectionClick();

    if (!widget.multiSelect) {
      setState(() => _submitting = true);
      final bytes = await widget.platform.getPhotoCompressed(
        id: asset.id,
        maxDimension: widget.singleMaxDimension,
        quality: widget.singleQuality,
      );
      if (!mounted) return;
      if (bytes != null) {
        Navigator.of(context).pop(<Uint8List>[bytes]);
      } else {
        setState(() => _submitting = false);
      }
      return;
    }

    final existingIdx = _selectedIds.indexOf(asset.id);
    if (existingIdx >= 0) {
      setState(() => _selectedIds.removeAt(existingIdx));
      return;
    }
    if (_selectedIds.length >= widget.maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'ส่งได้สูงสุด ${widget.maxSelection} รูปต่อครั้งเพื่อความลื่นไหลของบลูทูธ',
          ),
        ),
      );
      return;
    }
    setState(() => _selectedIds.add(asset.id));
  }

  Future<void> _confirmSend() async {
    if (_selectedIds.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    HapticFeedback.mediumImpact();

    final results = <Uint8List>[];
    for (final id in _selectedIds) {
      final jpeg = await widget.platform.getPhotoCompressed(
        id: id,
        maxDimension: 1600,
        quality: 82,
      );
      if (jpeg != null && jpeg.isNotEmpty) {
        results.add(jpeg);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(results);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final hasAccess =
        _permissionState == 'authorized' || _permissionState == 'limited';

    return SafeArea(
      top: false,
      child: Column(
        children: [
          // Drag handle + clean header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: DrimColors.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed:
                          _submitting ? null : () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                      ),
                      child: Text(
                        l10n.cancel,
                        style: const TextStyle(
                          fontSize: 15,
                          color: DrimColors.inkSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: DrimColors.inkPrimary,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 60,
                      child: widget.multiSelect && _selectedIds.isNotEmpty
                          ? Text(
                              '${_selectedIds.length}/${widget.maxSelection}',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: widget.finish.accent,
                                fontFeatures: DrimType.tabular,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: DrimColors.hairline),

          // Body grid / permission state
          Expanded(
            child: _loading
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: widget.finish.accent,
                    ),
                  )
                    : !hasAccess
                        ? _buildPermissionDenied(l10n)
                        : _assets.isEmpty
                            ? Center(
                                child: Text(
                                  l10n.pickerEmpty,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    color: DrimColors.inkMuted,
                                  ),
                                ),
                              )
                        : GridView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.all(2),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 2,
                              mainAxisSpacing: 2,
                            ),
                            itemCount: _assets.length,
                            itemBuilder: (context, index) {
                              final asset = _assets[index];
                              _ensureThumbnail(asset.id);
                              final thumb = _thumbCache[asset.id];
                              final selIdx = _selectedIds.indexOf(asset.id);
                              final selected = selIdx >= 0;

                              return GestureDetector(
                                onTap: () => _onTapAsset(asset),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: DrimColors.surfaceRaised,
                                      child: thumb != null && thumb.isNotEmpty
                                          ? Image.memory(
                                              thumb,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                            )
                                          : null,
                                    ),
                                    if (selected)
                                      ColoredBox(
                                        color: Colors.black.withAlpha(80),
                                      ),
                                    if (widget.multiSelect)
                                      Positioned(
                                        top: 7,
                                        right: 7,
                                        child: AnimatedContainer(
                                          duration: DrimTokens.microFast,
                                          width: 24,
                                          height: 24,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: selected
                                                ? widget.finish.accent
                                                : Colors.black.withAlpha(90),
                                            border: Border.all(
                                              color: selected
                                                  ? widget.finish.accent
                                                  : Colors.white.withAlpha(220),
                                              width: 1.8,
                                            ),
                                          ),
                                          child: selected
                                              ? Text(
                                                  '${selIdx + 1}',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        DrimColors.inkOnLight,
                                                    fontFeatures:
                                                        DrimType.tabular,
                                                  ),
                                                )
                                              : null,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),

          // IG/FB-style bottom action bar shown when >= 1 photo is selected
          if (widget.multiSelect && _selectedIds.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: const BoxDecoration(
                color: DrimColors.surface,
                border: Border(top: BorderSide(color: DrimColors.hairline)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _submitting
                          ? null
                          : () => setState(() => _selectedIds.clear()),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        foregroundColor: DrimColors.inkPrimary,
                        side: const BorderSide(color: DrimColors.hairline),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        l10n.cancel,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _submitting ? null : _confirmSend,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        backgroundColor: widget.finish.accent,
                        foregroundColor: DrimColors.inkOnLight,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DrimColors.inkOnLight,
                              ),
                            )
                          : Text(
                              l10n.isThai
                                  ? '${widget.confirmLabel} ${_selectedIds.length} รูป'
                                  : '${widget.confirmLabel} (${_selectedIds.length})',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),

          if (_submitting && !widget.multiSelect)
            LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: widget.finish.accent,
            ),
        ],
      ),
    );
  }

  Widget _buildPermissionDenied(DrimL10n l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              size: 40,
              color: DrimColors.inkMuted,
            ),
            const SizedBox(height: 14),
            Text(
              l10n.pickerNoAccess,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _requestAndLoad,
              style: FilledButton.styleFrom(
                backgroundColor: DrimColors.inkPrimary,
                foregroundColor: DrimColors.inkOnLight,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                ),
              ),
              child: Text(l10n.pickerGrantAccess),
            ),
          ],
        ),
      ),
    );
  }
}
