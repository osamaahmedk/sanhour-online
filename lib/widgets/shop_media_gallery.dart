// lib/widgets/shop_media_gallery.dart
// ✅ معرض صور المحل (صور فقط — بدون فيديوهات)
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'cached_image.dart';

import '../utils/app_theme.dart';
class ShopMediaGallery extends StatefulWidget {
  final List<String> mediaUrls;
  final List<String> mediaTypes;

  const ShopMediaGallery({
    super.key,
    required this.mediaUrls,
    required this.mediaTypes,
  });

  @override
  State<ShopMediaGallery> createState() => _ShopMediaGalleryState();
}

class _ShopMediaGalleryState extends State<ShopMediaGallery> {
  int _selectedIndex = 0;
  Timer? _autoplayTimer;

  List<String> get _imageUrls {
    final result = <String>[];
    for (int i = 0; i < widget.mediaUrls.length; i++) {
      final type = i < widget.mediaTypes.length ? widget.mediaTypes[i] : 'image';
      if (type != 'video' && widget.mediaUrls[i].isNotEmpty) {
        result.add(widget.mediaUrls[i]);
      }
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    _startAutoplay();
  }

  void _startAutoplay() {
    final imgs = _imageUrls;
    if (imgs.length <= 1) return;
    _autoplayTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final list = _imageUrls;
      if (list.length <= 1) return;
      final next = (_selectedIndex + 1) % list.length;
      setState(() => _selectedIndex = next.clamp(0, list.length - 1));
    });
  }

  @override
  void dispose() {
    _autoplayTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imgs = _imageUrls;
    if (imgs.isEmpty) return const SizedBox.shrink();
    final safeIndex = _selectedIndex.clamp(0, imgs.length - 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              const Icon(Icons.photo_library_outlined,
                  color: AppTheme.primary, size: 20),
              const SizedBox(width: 8),
              const Text(
                'صور المحل',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                '${imgs.length} صورة',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
        GestureDetector(
          onTap: () => _openFullscreen(context, imgs, safeIndex),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: Colors.black,
              ),
              clipBehavior: Clip.hardEdge,
              child: _buildImage(imgs[safeIndex]),
            ),
          ),
        ),
        if (imgs.length > 1) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: imgs.length,
              itemBuilder: (_, i) {
                return GestureDetector(
                  onTap: () => setState(() => _selectedIndex = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 64,
                    height: 64,
                    margin: const EdgeInsets.only(left: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: safeIndex == i
                            ? AppTheme.primary
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    clipBehavior: Clip.hardEdge,
                    child: _buildImage(imgs[i]),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildImage(String url) => CachedImage(
        imageUrl: url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );

  void _openFullscreen(BuildContext context, List<String> imgs, int startIndex) {
    Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      pageBuilder: (_, __, ___) => _FullscreenGallery(
        imageUrls: imgs,
        initialIndex: startIndex,
      ),
    ));
  }
}

class _FullscreenGallery extends StatefulWidget {
  final List<String> imageUrls;
  final int initialIndex;

  const _FullscreenGallery({
    required this.imageUrls,
    required this.initialIndex,
  });

  @override
  State<_FullscreenGallery> createState() => _FullscreenGalleryState();
}

class _FullscreenGalleryState extends State<_FullscreenGallery> {
  late PageController _ctrl;
  late int _current;

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex;
    _ctrl = PageController(initialPage: _current);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('${_current + 1} / ${widget.imageUrls.length}',
            style: const TextStyle(color: Colors.white70, fontSize: 14)),
      ),
      body: PageView.builder(
        controller: _ctrl,
        onPageChanged: (i) => setState(() => _current = i),
        itemCount: widget.imageUrls.length,
        itemBuilder: (_, i) {
          return InteractiveViewer(
            child: Center(
              child: CachedImage(
                imageUrl: widget.imageUrls[i],
                fit: BoxFit.contain,
              ),
            ),
          );
        },
      ),
    );
  }
}
