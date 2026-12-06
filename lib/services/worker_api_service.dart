// lib/services/worker_api_service.dart
// ✅ طبقة اتصال موحّدة مع Cloudflare Worker (sanhour-api) بديلاً عن FirebaseFunctions
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class WorkerApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;

  const WorkerApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  @override
  String toString() => message;
}

class WorkerApiService {
  WorkerApiService._();

  static const String baseUrl = 'https://sanhour-api.osa822630.workers.dev';
  static const Duration _timeout = Duration(seconds: 25);

  /// استدعاء موحّد لأي دالة على المسار: `POST /f/<functionName>`
  static Future<Map<String, dynamic>> call(
    String functionName, [
    Map<String, dynamic>? params,
  ]) async {
    return _postJson('/f/$functionName', params ?? const {});
  }

  static Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    String? idToken;
    if (user != null) {
      try {
        idToken = await user.getIdToken();
      } catch (e) {
        developer.log('WorkerApiService.getIdToken error: $e',
            name: 'WorkerApiService');
      }
    }

    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{
      'content-type': 'application/json',
      if (idToken != null && idToken.isNotEmpty)
        'authorization': 'Bearer $idToken',
    };

    try {
      final res = await http
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(_timeout);

      Map<String, dynamic> decoded = {};
      if (res.body.isNotEmpty) {
        try {
          final parsed = jsonDecode(res.body);
          if (parsed is Map) {
            decoded = Map<String, dynamic>.from(parsed);
          } else {
            decoded = {'result': parsed};
          }
        } catch (_) {
          decoded = {'raw': res.body};
        }
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final inner = decoded['result'];
        if (inner is Map) {
          return Map<String, dynamic>.from(inner);
        }
        return decoded;
      }

      final errCode = (decoded['code'] ?? decoded['error'] ?? 'http_${res.statusCode}').toString();
      final errMsg = (decoded['message'] ?? _defaultArabicError(errCode, res.statusCode)).toString();
      throw WorkerApiException(
        code: errCode,
        message: errMsg,
        statusCode: res.statusCode,
      );
    } on WorkerApiException {
      rethrow;
    } on TimeoutException {
      throw const WorkerApiException(
        code: 'deadline-exceeded',
        message: 'انتهت مهلة الاتصال بالخادم، حاول مجدداً.',
      );
    } catch (e) {
      throw WorkerApiException(
        code: 'network-error',
        message: 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وحاول مجدداً. ($e)',
      );
    }
  }

  static String _defaultArabicError(String code, int statusCode) {
    switch (code) {
      case 'unauthenticated':
        return 'يجب تسجيل الدخول أولاً.';
      case 'permission-denied':
        return 'لا تملك صلاحية لتنفيذ هذه العملية.';
      case 'rate_limited':
        return 'تم تجاوز الحد المسموح مؤقتاً، حاول بعد دقيقة.';
      case 'invalid_argument':
      case 'invalid-argument':
        return 'البيانات المرسلة غير صالحة.';
      case 'not-found':
        return 'العنصر المطلوب غير موجود.';
      default:
        return statusCode == 404
            ? 'الخدمة غير متاحة حالياً على الخادم.'
            : 'حدث خطأ في الخادم ($statusCode).';
    }
  }

  // ── دوال الأعمال الموحّدة (/f/<name>) ────────────────────────────────────

  static Future<Map<String, dynamic>> claimPendingShops() =>
      call('claimPendingShops');

  static Future<Map<String, dynamic>> reviewShopClaimRequest({
    required String requestId,
    required String decision,
  }) =>
      call('reviewShopClaimRequest', {
        'requestId': requestId,
        'decision': decision,
      });

  static Future<Map<String, dynamic>> lookupUserPublicProfile({
    required String query,
  }) =>
      call('lookupUserPublicProfile', {'query': query});

  static Future<Map<String, dynamic>> manageShopTeam(
    Map<String, dynamic> params,
  ) =>
      call('manageShopTeam', params);

  static Future<Map<String, dynamic>> respondShopTeamInvite({
    required String inviteId,
    required bool accept,
  }) =>
      call('respondShopTeamInvite', {
        'inviteId': inviteId,
        'accept': accept,
      });

  static Future<Map<String, dynamic>> acceptCollectionInvite({
    required String inviteId,
    required bool accept,
  }) =>
      call('acceptCollectionInvite', {
        'inviteId': inviteId,
        'accept': accept,
      });

  static Future<Map<String, dynamic>> redeemAdCode(
    Map<String, dynamic> params,
  ) =>
      call('redeemAdCode', params);

  static Future<Map<String, dynamic>> deleteShopCascade({
    required String shopId,
  }) =>
      call('deleteShopCascade', {'shopId': shopId});

  static Future<Map<String, dynamic>> purgeAuthUser({
    required String userId,
  }) =>
      call('purgeAuthUser', {'userId': userId});

  static Future<Map<String, dynamic>> checkActivationCode({
    required String code,
    String? expectedType,
  }) =>
      call('checkActivationCode', {
        'code': code,
        if (expectedType != null) 'expectedType': expectedType,
      });

  static Future<Map<String, dynamic>> publishPaidDealerListing(
    Map<String, dynamic> params,
  ) =>
      call('publishPaidDealerListing', params);

  static Future<Map<String, dynamic>> createShopWithCode(
    Map<String, dynamic> params,
  ) =>
      call('createShopWithCode', params);

  static Future<Map<String, dynamic>> renewShopSubscription(
    Map<String, dynamic> params,
  ) =>
      call('renewShopSubscription', params);

  static Future<Map<String, dynamic>> enqueueNotification(
    Map<String, dynamic> params,
  ) =>
      call('enqueueNotification', params);

  static Future<Map<String, dynamic>> onReviewWritten({
    required String targetId,
    required String targetType,
    String? reviewId,
  }) =>
      call('onReviewWritten', {
        'targetId': targetId,
        'targetType': targetType,
        if (reviewId != null && reviewId.isNotEmpty) 'reviewId': reviewId,
      });

  /// حذف صورة من Cloudinary عبر الخادم (يتحقق من توكن المستخدم وملكية المسار)
  static Future<Map<String, dynamic>> destroyCloudinaryAsset({
    required String publicId,
    String resourceType = 'image',
  }) =>
      _postJson('/cloudinary/destroy', {
        'publicId': publicId,
        'resourceType': resourceType,
      });
}
