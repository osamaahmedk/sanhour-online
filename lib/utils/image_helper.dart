// lib/utils/image_helper.dart
// ✅ إصلاح الكراش: ImageCropper مُغلَّف بـ try-catch مع Fallback للصورة الخام
// السبب الجذري: image_cropper تحتاج إعداداً خاصاً في AndroidManifest (FileProvider)
// الحل: إذا فشل القص، نعيد الصورة الخام بدلاً من إيقاف التطبيق
//
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';

/// نسب الأبعاد لكل نوع محتوى
enum ImageRatio {
  square, // 1:1  — شعار المحل (لوجو)
  cover, // 3:2  — غلاف المحل (مثل غلاف فيسبوك)
  wideAd, // 16:9 — إعلان الرئيسية (أفقي)
  tallAd, // 9:16 — إعلان شاشة البدء والإعلانات (طولي)
  reel, // 9:16 — طولي
  wide, // 16:9 — generic wide
  portrait, // 3:4
  free,
}

class ImageHelper {
  static final ImagePicker _picker = ImagePicker();

  // ════════════════════════════════════════════════════════════════════
  // ── الصور ───────────────────────────────────────────────────────────
  // ════════════════════════════════════════════════════════════════════

  /// اختيار صورة مع قص — يعود بالصورة الخام في حالة فشل القص
  static Future<File?> pickAndCrop({
    required BuildContext context,
    ImageSource source = ImageSource.gallery,
    ImageRatio ratio = ImageRatio.square,
    int imageQuality = 85,
    String? hint,
  }) async {
    if (hint != null && context.mounted) {
      await _showHintSnackbar(context, hint);
    }

    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: imageQuality,
        maxWidth:
            ratio == ImageRatio.tallAd || ratio == ImageRatio.reel ? 1080 : 1400,
        maxHeight:
            ratio == ImageRatio.tallAd || ratio == ImageRatio.reel ? 1920 : 1400,
      );
      if (picked == null) return null;

      final rawFile = File(picked.path);

      // ✅ محاولة القص — إذا فشلت (مثلاً FileProvider غير مُعدّ) نعود بالصورة الخام
      try {
        final cropped = await ImageCropper().cropImage(
          sourcePath: picked.path,
          aspectRatio: _getAspectRatio(ratio),
          compressQuality: imageQuality,
          compressFormat: ImageCompressFormat.jpg,
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: _getTitle(ratio),
              toolbarColor: const Color(0xFF5E35B1),
              toolbarWidgetColor: Colors.white,
              activeControlsWidgetColor: const Color(0xFF5E35B1),
              initAspectRatio: _getInitAspectRatio(ratio),
              lockAspectRatio: ratio != ImageRatio.free,
              hideBottomControls: false,
              statusBarLight: false,
            ),
            IOSUiSettings(
              title: _getTitle(ratio),
              cancelButtonTitle: 'إلغاء',
              doneButtonTitle: 'تم',
              aspectRatioLockEnabled: ratio != ImageRatio.free,
              resetAspectRatioEnabled: ratio == ImageRatio.free,
            ),
          ],
        );

        if (cropped != null) return File(cropped.path);
        // المستخدم ألغى القص — نعود بالصورة الخام
        return rawFile;
      } catch (cropError) {
        // ✅ fallback: القص فشل بسبب إعداد AndroidManifest أو مشكلة Platform
        debugPrint('ImageCropper fallback: $cropError');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تعذّر فتح أداة القص، تم استخدام الصورة كاملة'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 2),
            ),
          );
        }
        return rawFile; // ← الإصلاح: نعود بالصورة بدون قص
      }
    } catch (e) {
      debugPrint('ImageHelper.pickAndCrop error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذّر تحديد الصورة. تحقق من الصلاحيات.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  /// اختيار صورة بدون قص (أسرع)
  static Future<File?> pickOnly({
    required BuildContext context,
    ImageSource source = ImageSource.gallery,
    int imageQuality = 85,
  }) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: imageQuality,
        maxWidth: 1400,
      );
      return picked != null ? File(picked.path) : null;
    } catch (e) {
      debugPrint('ImageHelper.pickOnly error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذّر تحديد الصورة.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return null;
    }
  }

  // ════════════════════════════════════════════════════════════════════
  // ── نوافذ اختيار المصدر ─────────────────────────────────────────────
  // ════════════════════════════════════════════════════════════════════

  /// اختيار مصدر الصورة (كاميرا أو معرض) — للسياقات التي تقبل صوراً فقط
  static Future<ImageSource?> showSourcePicker(BuildContext context) async {
    return showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 16),
              const Text(
                'اختر مصدر الصورة',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: _sourceButton(
                    context,
                    icon: Icons.camera_alt,
                    label: 'الكاميرا',
                    // ✅ Item #9: النافذة معرّفة showModalBottomSheet<ImageSource>
                    // فلازم الزرار يرجّع ImageSource (مش MediaPickChoice).
                    result: ImageSource.camera,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _sourceButton(
                    context,
                    icon: Icons.photo_library,
                    label: 'المعرض',
                    result: ImageSource.gallery,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _sourceButton(
    BuildContext ctx, {
    required IconData icon,
    required String label,
    required dynamic result,
  }) {
    return GestureDetector(
      onTap: () => Navigator.pop(ctx, result),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF5E35B1).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: const Color(0xFF5E35B1).withValues(alpha: 0.2)),
        ),
        child: Column(children: [
          Icon(icon, color: const Color(0xFF5E35B1), size: 32),
          const SizedBox(height: 8),
          Text(label,
              style: const TextStyle(
                  color: Color(0xFF5E35B1), fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  static Future<void> _showHintSnackbar(BuildContext ctx, String hint) async {
    if (!ctx.mounted) return;
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
      content: Row(children: [
        const Icon(Icons.info_outline, color: Colors.white, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(hint, style: const TextStyle(fontSize: 13))),
      ]),
      backgroundColor: const Color(0xFF5E35B1),
      duration: const Duration(seconds: 3),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
    await Future.delayed(const Duration(milliseconds: 400));
  }



  // ════════════════════════════════════════════════════════════════════
  // ── أبعاد القص ───────────────────────────────────────────────────────
  // ════════════════════════════════════════════════════════════════════

  static CropAspectRatio? _getAspectRatio(ImageRatio r) {
    switch (r) {
      case ImageRatio.square:
        return const CropAspectRatio(ratioX: 1, ratioY: 1);
      case ImageRatio.cover:
        return const CropAspectRatio(ratioX: 3, ratioY: 2);
      case ImageRatio.wideAd:
      case ImageRatio.wide:
        return const CropAspectRatio(ratioX: 16, ratioY: 9);
      case ImageRatio.tallAd:
      case ImageRatio.reel:
        return const CropAspectRatio(ratioX: 9, ratioY: 16);
      case ImageRatio.portrait:
        return const CropAspectRatio(ratioX: 3, ratioY: 4);
      case ImageRatio.free:
        return null;
    }
  }

  static CropAspectRatioPreset _getInitAspectRatio(ImageRatio r) {
    switch (r) {
      case ImageRatio.square:
        return CropAspectRatioPreset.square;
      case ImageRatio.cover:
      case ImageRatio.wideAd:
      case ImageRatio.wide:
        return CropAspectRatioPreset.ratio16x9;
      default:
        return CropAspectRatioPreset.original;
    }
  }

  static String _getTitle(ImageRatio r) {
    switch (r) {
      case ImageRatio.square:
        return 'قص اللوجو (1:1)';
      case ImageRatio.cover:
        return 'قص صورة الغلاف (3:2)';
      case ImageRatio.wideAd:
        return 'قص إعلان الرئيسية (16:9)';
      case ImageRatio.tallAd:
        return 'قص إعلان البدء (9:16)';
      case ImageRatio.reel:
        return 'قص مقطع ريلز (9:16)';
      case ImageRatio.wide:
        return 'قص الصورة (16:9)';
      case ImageRatio.portrait:
        return 'قص الصورة (3:4)';
      case ImageRatio.free:
        return 'قص الصورة';
    }
  }
}
