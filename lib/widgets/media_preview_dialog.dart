// lib/widgets/media_preview_dialog.dart
// ✅ نافذة معاينة الصور بملء الشاشة مع التكبير (بدون فيديوهات)
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'cached_image.dart';

class MediaItem {
  final String url;

  const MediaItem({
    required this.url,
  });
}

class MediaPreviewDialog extends StatelessWidget {
  final File? file;
  final String? url;

  const MediaPreviewDialog({
    super.key,
    this.file,
    this.url,
  });

  static Future<void> show(
    BuildContext context, {
    File? file,
    String? url,
    List<MediaItem>? items,
  }) {
    final resolvedUrl =
        url ?? (items != null && items.isNotEmpty ? items.first.url : null);
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (_) => MediaPreviewDialog(
        file: file,
        url: resolvedUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageWidget = file != null
        ? Image.file(file!, fit: BoxFit.contain)
        : CachedImage(
            imageUrl: url ?? '',
            fit: BoxFit.contain,
            errorWidget: const Icon(Icons.broken_image_outlined,
                color: Colors.white54, size: 64),
          );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4,
              child: imageWidget,
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            child: SafeArea(
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
