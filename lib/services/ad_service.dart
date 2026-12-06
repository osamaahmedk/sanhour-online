// lib/services/ad_service.dart
// ✅ P1-7 Fix: حرق كود الإعلان يتم ذرياً عبر Cloud Function (redeemAdCode) بعد التحقق من ملكية المتجر
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' show Random;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'worker_api_service.dart';
import '../models/ad_model.dart';
import 'audit_log_service.dart';
import 'media_upload_service.dart';

class AdCodeException implements Exception {
  final String userMessage;
  const AdCodeException(this.userMessage);

  @override
  String toString() => 'AdCodeException: $userMessage';
}

class AdsPageResult {
  final List<AdModel> ads;
  final DocumentSnapshot? lastDocument;
  final bool hasMore;
  final bool failed;

  const AdsPageResult({
    this.ads = const [],
    this.lastDocument,
    this.hasMore = false,
    this.failed = false,
  });
}

class AdService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Future<List<AdModel>> getActiveAds({
    String? location,
    int limit = 20,
  }) async {
    try {
      Query query = _firestore
          .collection('ads')
          .where('isActive', isEqualTo: true)
          .limit(limit);

      if (location != null) {
        query = query.where('displayLocations', arrayContains: location);
      }

      final snapshot = await query.get();
      final now = DateTime.now();
      return snapshot.docs
          .map((doc) =>
              AdModel.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .where((ad) => ad.expiresAt == null || ad.expiresAt!.isAfter(now))
          .toList();
    } catch (e, s) {
      developer.log('getActiveAds error: $e',
          name: 'AdService', error: e, stackTrace: s);
      return [];
    }
  }

  static Future<void> incrementAdClickCount(String adId) async {
    try {
      await _firestore
          .collection('ads')
          .doc(adId)
          .update({'clickCount': FieldValue.increment(1)});
    } catch (e, s) {
      developer.log('incrementAdClickCount error: $e',
          name: 'AdService', error: e, stackTrace: s);
    }
  }

  static Future<String> _uploadAdImage(
    File file, {
    void Function(double fraction)? onProgress,
  }) {
    return MediaUploadService.uploadFile(
      file: file,
      folder: 'ad_images',
      kind: MediaKind.image,
      onProgress: onProgress == null ? null : (p) => onProgress(p.fraction),
    );
  }

  static Future<void> createAd({
    required List<File> imageFiles,
    required String targetType,
    required String text,
    String? targetId,
    String? activationCode,
    int durationDays = 7,
    int coverIndex = 0,
    String? shopId,
    List<String> displayLocations = const ['home', 'splash', 'ads_screen'],
    void Function(int fileIndex, double fraction)? onImageProgress,
  }) async {
    if (imageFiles.isEmpty) {
      throw Exception('يجب إضافة صورة واحدة على الأقل للإعلان');
    }

    final imageUrls = await Future.wait(List.generate(imageFiles.length, (i) {
      return _uploadAdImage(
        imageFiles[i],
        onProgress: onImageProgress == null
            ? null
            : (f) => onImageProgress(i, f),
      );
    }));

    final validCoverIndex = coverIndex.clamp(0, imageUrls.length - 1);
    final coverImageUrl = imageUrls[validCoverIndex];

    if (shopId != null) {
      final existing = await _firestore
          .collection('ads')
          .where('shopId', isEqualTo: shopId)
          .where('isMainActive', isEqualTo: true)
          .get();
      for (final doc in existing.docs) {
        await doc.reference.update({
          'isMainActive': false,
          'displayLocations': ['ads_screen'],
        });
      }
    }

    final docRef = _firestore.collection('ads').doc();
    final expiresTs = durationDays > 0
        ? Timestamp.fromDate(DateTime.now().add(Duration(days: durationDays)))
        : null;
    await docRef.set({
      'id': docRef.id,
      'imageUrls': imageUrls,
      'coverImageIndex': validCoverIndex,
      'imageUrl': coverImageUrl,
      'text': text,
      'actionButtonText': 'اعرف أكثر',
      'targetType': targetType,
      'targetId': targetId,
      'activationCode': activationCode,
      'isActive': true,
      'isMainActive': true,
      'clickCount': 0,
      'shopId': shopId,
      'displayLocations': displayLocations,
      'expiresAt': expiresTs,
      'endDate': expiresTs,
      'createdAt': FieldValue.serverTimestamp(),
      'startDate': FieldValue.serverTimestamp(),
    });
  }

  static Future<List<AdModel>> getAllAds() async {
    try {
      final snap = await _firestore
          .collection('ads')
          .orderBy('createdAt', descending: true)
          .get();
      return snap.docs
          .map((d) => AdModel.fromMap(d.data(), d.id))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static const Duration archiveWindow = Duration(days: 183);
  static const int archivePageSize = 20;

  static Future<AdsPageResult> getArchivePage({
    required bool newestFirst,
    DocumentSnapshot? startAfter,
    int pageSize = archivePageSize,
  }) async {
    try {
      final cutoff =
          Timestamp.fromDate(DateTime.now().subtract(archiveWindow));
      Query query = _firestore
          .collection('ads')
          .where('isActive', isEqualTo: true)
          .where('createdAt', isGreaterThanOrEqualTo: cutoff)
          .orderBy('createdAt', descending: newestFirst);
      if (startAfter != null) query = query.startAfterDocument(startAfter);
      final snap = await query.limit(pageSize).get();
      return AdsPageResult(
        ads: snap.docs
            .map((doc) =>
                AdModel.fromMap(doc.data() as Map<String, dynamic>, doc.id))
            .toList(),
        lastDocument: snap.docs.isNotEmpty ? snap.docs.last : null,
        hasMore: snap.docs.length == pageSize,
      );
    } catch (e, s) {
      developer.log('getArchivePage error: $e',
          name: 'AdService', error: e, stackTrace: s);
      return const AdsPageResult(failed: true);
    }
  }

  static Future<void> updateAdLocations(
      String adId, List<String> locations) async {
    await _firestore.collection('ads').doc(adId).update({
      'displayLocations': locations,
      'isMainActive':
          locations.contains('home') || locations.contains('splash'),
    });
  }

  static Future<String> generateAdCode({String adminId = 'admin'}) async {
    final code = 'AD-${_secureString(4)}-${_secureString(4)}';

    await _firestore.collection('activation_codes').doc(code).set({
      'code': code,
      'type': 'ad_activation',
      'price': 50,
      'isUsed': false,
      'generatedBy': adminId,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt':
          Timestamp.fromDate(DateTime.now().add(const Duration(days: 30))),
    });

    await AuditLogService.logActivationCodeGenerated(code,
        generatedBy: adminId);
    return code;
  }

  static Future<void> redeemAdCode({
    required String code,
    required String userId,
    required String shopId,
  }) async {
    const invalid = AdCodeException('كود الإعلان غير صحيح أو مستخدم مسبقاً.');
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) throw invalid;

    try {
      final data = await WorkerApiService.redeemAdCode({
        'code': normalized,
        'shopId': shopId,
      });
      if (data['success'] != true) {
        throw invalid;
      }
    } on WorkerApiException catch (e) {
      throw AdCodeException(e.message);
    } catch (e) {
      if (e is AdCodeException) rethrow;
      throw invalid;
    }
  }

  static String _secureString(int length) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)])
        .join();
  }

  static Future<void> activateAdAfterPayment(
      String adId, String shopId) async {
    final existing = await _firestore
        .collection('ads')
        .where('shopId', isEqualTo: shopId)
        .where('isMainActive', isEqualTo: true)
        .get();
    for (final doc in existing.docs) {
      await doc.reference.update({
        'isMainActive': false,
        'displayLocations': ['ads_screen'],
      });
    }

    await _firestore.collection('ads').doc(adId).update({
      'isActive': true,
      'isMainActive': true,
      'isPaid': true,
      'activatedAt': FieldValue.serverTimestamp(),
    });
  }
}
