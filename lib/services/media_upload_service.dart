// lib/services/media_upload_service.dart
// ✅ خدمة رفع وحذف الصور عبر Cloudinary (خطة مجانية — بدون Firebase Storage وبدون فيديوهات)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:developer' as developer;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'worker_api_service.dart';

/// نوع الوسائط (صور فقط)
enum MediaKind { image }

/// لقطة تقدم رفع ملف واحد
class MediaUploadProgress {
  final String fileName;
  final int bytesTransferred;
  final int totalBytes;

  const MediaUploadProgress({
    required this.fileName,
    required this.bytesTransferred,
    required this.totalBytes,
  });

  double get fraction =>
      totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;

  int get percent => (fraction * 100).round();

  @override
  String toString() =>
      'MediaUploadProgress($fileName: $percent% — $bytesTransferred/$totalBytes)';
}

class MediaUploadException implements Exception {
  final String userMessage;
  final Object? cause;

  const MediaUploadException(this.userMessage, [this.cause]);

  @override
  String toString() => userMessage;
}

class MediaUploadService {
  MediaUploadService._();

  static const String _cloudName = 'fg5jynsc';
  static const String _uploadPreset = 'sanhour_unsigned';
  static const String _uploadEndpoint =
      'https://api.cloudinary.com/v1_1/$_cloudName/image/upload';

  static const int maxImageBytes = 10 * 1024 * 1024; // 10MB

  static String _arabicErrorFor(Object error) {
    if (error is MediaUploadException) return error.userMessage;
    final msg = error.toString();
    if (msg.contains('SocketException') ||
        msg.contains('Network') ||
        msg.contains('Connection') ||
        msg.contains('ClientException')) {
      return 'تحقق من اتصالك بالإنترنت وحاول مجدداً.';
    }
    if (msg.contains('PathNotFoundException') ||
        msg.contains('No such file')) {
      return 'الملف المحدد غير موجود. حاول اختياره مرة أخرى.';
    }
    return 'حدث خطأ غير متوقع أثناء رفع الصورة. حاول مجدداً.';
  }

  static Future<int> _validateFile(File file) async {
    bool exists;
    try {
      exists = await file.exists();
    } catch (e) {
      throw MediaUploadException('تعذّر الوصول إلى الملف المحدد.', e);
    }
    if (!exists) {
      throw const MediaUploadException(
          'الملف المحدد غير موجود. حاول اختياره مرة أخرى.');
    }

    int length;
    try {
      length = await file.length();
    } catch (e) {
      throw MediaUploadException('تعذّر قراءة حجم الصورة.', e);
    }
    if (length <= 0) {
      throw const MediaUploadException('الملف المحدد فاضي أو تالف.');
    }
    if (length > maxImageBytes) {
      final limitMb = (maxImageBytes / (1024 * 1024)).toStringAsFixed(0);
      final actualMb = (length / (1024 * 1024)).toStringAsFixed(1);
      throw MediaUploadException(
          'حجم الصورة كبير جداً ($actualMb MB). الحد الأقصى $limitMb MB.');
    }
    return length;
  }

  static String _safeFileName(File file) {
    final ts = DateTime.now().microsecondsSinceEpoch;
    final lower = file.path.toLowerCase();
    final ext = lower.endsWith('.png')
        ? 'png'
        : (lower.endsWith('.webp') ? 'webp' : 'jpg');
    return '${ts}_img.$ext';
  }

  /// بناء مجلد يتضمن uid المستخدم لتأمين ملكية الحذف في Worker
  static String _scopedFolder(String folder) {
    final clean = folder.replaceAll(RegExp(r'^/+|/+$'), '');
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      return 'sanhour/$clean/$uid';
    }
    return 'sanhour/$clean';
  }

  static Future<String?> uploadImageWithProgress({
    required File file,
    required String folder,
    void Function(double fraction)? onProgress,
  }) async {
    return uploadFile(
      file: file,
      folder: folder,
      kind: MediaKind.image,
      onProgress: onProgress == null ? null : (p) => onProgress(p.fraction),
    );
  }

  static Future<String> uploadFile({
    required File file,
    required String folder,
    MediaKind kind = MediaKind.image,
    String? fileName,
    void Function(MediaUploadProgress progress)? onProgress,
    int maxRetries = 2,
  }) async {
    final fileSize = await _validateFile(file);
    final name = fileName ?? _safeFileName(file);
    final targetFolder = _scopedFolder(folder);

    int attempt = 0;
    while (true) {
      attempt++;
      final client = http.Client();
      try {
        final mp = http.MultipartRequest('POST', Uri.parse(_uploadEndpoint))
          ..fields['upload_preset'] = _uploadPreset
          ..fields['folder'] = targetFolder
          ..files.add(await http.MultipartFile.fromPath(
            'file',
            file.path,
            filename: name,
          ));

        final totalBytes = mp.contentLength;
        final byteStream = mp.finalize();

        final streamedReq = http.StreamedRequest('POST', mp.url);
        streamedReq.headers.addAll(mp.headers);
        streamedReq.contentLength = totalBytes;

        int sent = 0;
        final sendFuture = client.send(streamedReq);

        await for (final chunk in byteStream) {
          streamedReq.sink.add(chunk);
          sent += chunk.length;
          if (onProgress != null) {
            onProgress(MediaUploadProgress(
              fileName: name,
              bytesTransferred: sent.clamp(0, totalBytes > 0 ? totalBytes : fileSize),
              totalBytes: totalBytes > 0 ? totalBytes : fileSize,
            ));
          }
        }
        await streamedReq.sink.close();

        final streamedRes = await sendFuture.timeout(const Duration(seconds: 60));
        final body = await streamedRes.stream.bytesToString();

        if (streamedRes.statusCode >= 200 && streamedRes.statusCode < 300) {
          final parsed = jsonDecode(body) as Map<String, dynamic>;
          final secureUrl = parsed['secure_url']?.toString() ?? '';
          if (secureUrl.isEmpty) {
            throw const MediaUploadException('لم يرجع رابط الصورة من الخادم.');
          }
          if (onProgress != null) {
            onProgress(MediaUploadProgress(
              fileName: name,
              bytesTransferred: fileSize,
              totalBytes: fileSize,
            ));
          }
          return secureUrl;
        }

        String errDetail = 'HTTP ${streamedRes.statusCode}';
        try {
          final parsed = jsonDecode(body);
          if (parsed is Map && parsed['error'] is Map) {
            errDetail = parsed['error']['message']?.toString() ?? errDetail;
          }
        } catch (_) {}

        final isTransient = streamedRes.statusCode >= 500 || streamedRes.statusCode == 429;
        if (isTransient && attempt <= maxRetries) {
          await Future.delayed(Duration(milliseconds: 600 * attempt));
          continue;
        }
        throw MediaUploadException('تعذّر رفع الصورة ($errDetail).');
      } catch (e, s) {
        developer.log(
          'MediaUploadService.uploadFile error (attempt $attempt/$maxRetries): $e',
          name: 'MediaUploadService',
          error: e,
          stackTrace: s,
        );
        if (e is MediaUploadException) rethrow;
        if (attempt <= maxRetries) {
          await Future.delayed(Duration(milliseconds: 600 * attempt));
          continue;
        }
        throw MediaUploadException(_arabicErrorFor(e), e);
      } finally {
        client.close();
      }
    }
  }

  static Future<List<String>> uploadMultiple({
    required List<File> files,
    required String folder,
    MediaKind kind = MediaKind.image,
    void Function(double overallFraction)? onOverallProgress,
  }) async {
    if (files.isEmpty) return [];

    final sizes = <int>[];
    for (final f in files) {
      try {
        sizes.add(await f.length());
      } catch (_) {
        sizes.add(0);
      }
    }
    final grandTotal = sizes.fold<int>(0, (a, b) => a + b);
    final transferred = List<int>.filled(files.length, 0);

    void reportOverall() {
      if (onOverallProgress == null) return;
      if (grandTotal <= 0) {
        onOverallProgress(0);
        return;
      }
      final sum = transferred.fold<int>(0, (a, b) => a + b);
      onOverallProgress((sum / grandTotal).clamp(0.0, 1.0));
    }

    return Future.wait(List.generate(files.length, (i) {
      return uploadFile(
        file: files[i],
        folder: folder,
        kind: MediaKind.image,
        onProgress: (p) {
          transferred[i] = p.bytesTransferred;
          reportOverall();
        },
      );
    }));
  }

  /// استخراج public_id من رابط Cloudinary مثل:
  /// https://res.cloudinary.com/fg5jynsc/image/upload/v123456/sanhour/shops/uid/file.jpg
  static String? extractCloudinaryPublicId(String url) {
    if (!url.contains('res.cloudinary.com/')) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final idx = uri.pathSegments.indexOf('upload');
    if (idx < 0 || idx + 1 >= uri.pathSegments.length) return null;
    var parts = uri.pathSegments.sublist(idx + 1);
    if (parts.isNotEmpty && RegExp(r'^v\d+$').hasMatch(parts.first)) {
      parts = parts.sublist(1);
    }
    if (parts.isEmpty) return null;
    final joined = parts.join('/');
    final dot = joined.lastIndexOf('.');
    return dot > 0 ? joined.substring(0, dot) : joined;
  }

  /// حذف الصورة فعلياً من Cloudinary عبر مسار /cloudinary/destroy المحمي بالتوكن في Worker
  static Future<void> deleteByUrl(String downloadUrl) async {
    if (downloadUrl.isEmpty) return;
    final publicId = extractCloudinaryPublicId(downloadUrl);
    if (publicId == null || publicId.isEmpty) return;
    try {
      await WorkerApiService.destroyCloudinaryAsset(
        publicId: publicId,
        resourceType: 'image',
      );
    } catch (e) {
      developer.log('MediaUploadService.deleteByUrl skipped: $e',
          name: 'MediaUploadService');
    }
  }
}
