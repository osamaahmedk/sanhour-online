// lib/widgets/media_gallery_picker_widget.dart
// ✅ معرض صور المحل (صور فقط — بدون فيديوهات)
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../utils/image_helper.dart';
import 'cached_image.dart';
import 'media_preview_dialog.dart';

import '../utils/app_theme.dart';
class MediaGalleryState {
  final List<String> keptUrls;
  final List<String> keptTypes;
  final List<File> newImages;
  final List<String> removedUrls;

  const MediaGalleryState({
    required this.keptUrls,
    required this.keptTypes,
    required this.newImages,
    required this.removedUrls,
  });

  bool get isEmpty => keptUrls.isEmpty && newImages.isEmpty;
  int get totalCount => keptUrls.length + newImages.length;
}

enum _SlotKind { existingImage, newImage }

class _Slot {
  final _SlotKind kind;
  final int dataIndex;
  const _Slot(this.kind, this.dataIndex);
}

class MediaGalleryPickerWidget extends StatefulWidget {
  final List<String> initialUrls;
  final List<String> initialTypes;
  final int maxItems;
  final String label;
  final ValueChanged<MediaGalleryState> onChanged;
  final Map<int, double>? imageProgress;
  final bool isUploading;

  const MediaGalleryPickerWidget({
    super.key,
    this.initialUrls = const [],
    this.initialTypes = const [],
    this.maxItems = 8,
    this.label = 'معرض صور المحل',
    required this.onChanged,
    this.imageProgress,
    this.isUploading = false,
  });

  @override
  State<MediaGalleryPickerWidget> createState() =>
      _MediaGalleryPickerWidgetState();
}

class _MediaGalleryPickerWidgetState extends State<MediaGalleryPickerWidget> {
  final List<String> _urls = [];
  final List<String> _types = [];
  final List<File> _newImages = [];
  final List<String> _removedUrls = [];

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < widget.initialUrls.length; i++) {
      final type =
          i < widget.initialTypes.length ? widget.initialTypes[i] : 'image';
      if (type != 'video') {
        _urls.add(widget.initialUrls[i]);
        _types.add('image');
      }
    }
  }

  int get _total => _urls.length + _newImages.length;

  void _emit() {
    widget.onChanged(MediaGalleryState(
      keptUrls: List.unmodifiable(_urls),
      keptTypes: List.unmodifiable(_types),
      newImages: List.unmodifiable(_newImages),
      removedUrls: List.unmodifiable(_removedUrls),
    ));
  }

  Future<void> _addItem() async {
    if (widget.isUploading) return;
    if (_total >= widget.maxItems) return;

    final source = await ImageHelper.showSourcePicker(context);
    if (source == null || !mounted) return;

    final file = await ImageHelper.pickAndCrop(
      context: context,
      source: source,
      ratio: ImageRatio.free,
    );
    if (file == null || !mounted) return;
    setState(() => _newImages.add(file));
    _emit();
  }

  void _removeSlot(_Slot slot) {
    if (widget.isUploading) return;
    setState(() {
      switch (slot.kind) {
        case _SlotKind.existingImage:
          _removedUrls.add(_urls[slot.dataIndex]);
          _urls.removeAt(slot.dataIndex);
          _types.removeAt(slot.dataIndex);
          break;
        case _SlotKind.newImage:
          _newImages.removeAt(slot.dataIndex);
          break;
      }
    });
    _emit();
  }

  void _previewSlot(_Slot slot) {
    switch (slot.kind) {
      case _SlotKind.existingImage:
        MediaPreviewDialog.show(context, url: _urls[slot.dataIndex]);
        break;
      case _SlotKind.newImage:
        MediaPreviewDialog.show(context, file: _newImages[slot.dataIndex]);
        break;
    }
  }

  List<_Slot> _buildSlots() {
    final slots = <_Slot>[];
    for (int i = 0; i < _urls.length; i++) {
      slots.add(_Slot(_SlotKind.existingImage, i));
    }
    for (int i = 0; i < _newImages.length; i++) {
      slots.add(_Slot(_SlotKind.newImage, i));
    }
    return slots;
  }

  Widget _buildTile(_Slot slot) {
    double? progress;
    if (slot.kind == _SlotKind.newImage) {
      progress = widget.imageProgress?[slot.dataIndex];
    }
    final bool showProgress =
        widget.isUploading && progress != null && progress < 1.0;

    return Container(
      width: 96,
      height: 96,
      margin: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: () => _previewSlot(slot),
            child: slot.kind == _SlotKind.existingImage
                ? CachedImage(imageUrl: _urls[slot.dataIndex], fit: BoxFit.cover)
                : Image.file(_newImages[slot.dataIndex], fit: BoxFit.cover),
          ),
          if (showProgress)
            Container(
              color: Colors.black.withValues(alpha: 0.55),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        value: progress > 0 ? progress : null,
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${(progress * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!widget.isUploading)
            Positioned(
              top: 4,
              right: 4,
              child: GestureDetector(
                onTap: () => _removeSlot(slot),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, color: Colors.white, size: 14),
                ),
              ),
            ),
          Positioned(
            bottom: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(Icons.zoom_in, color: Colors.white, size: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddButton() {
    return GestureDetector(
      onTap: _addItem,
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppTheme.primary.withValues(alpha: 0.5),
            width: 1.5,
          ),
          color: AppTheme.primary.withValues(alpha: 0.05),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_photo_alternate_outlined,
                color: AppTheme.primary, size: 28),
            SizedBox(height: 4),
            Text(
              'إضافة صورة',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slots = _buildSlots();
    final canAdd = _total < widget.maxItems && !widget.isUploading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.photo_library_outlined,
                size: 18, color: AppTheme.primary),
            const SizedBox(width: 6),
            Text(
              widget.label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const Spacer(),
            Text(
              '$_total / ${widget.maxItems}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'صور تظهر في معرض صفحة محلك.',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 98,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              ...slots.map(_buildTile),
              if (canAdd) _buildAddButton(),
            ],
          ),
        ),
      ],
    );
  }
}
