// lib/providers/auth_provider.dart
// ✅ P0-1 Fix: التسجيل الذاتي ينشئ حساب customer فقط؛ الترقية لـ merchant تتم عبر Cloud Function عند تفعيل كود المحل
// ✅ P0-3 Fix: المطالبة بالمحلات المعلقة (pendingOwnerPhone) تتم عبر Cloud Function (claimPendingShops)
// ✅ P0-8 Fix: إزالة قراءة مفتاح Gemini الخام إلى ذاكرة التطبيق نهائياً
// ✅ P1-1 Fix: عدم استدعاء signInAnonymously() في وضع الإنتاج
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import '../services/notification_service.dart';
import '../services/referral_service.dart';
import '../utils/constants.dart';

enum AuthStatus {
  uninitialized,
  authenticated,
  authenticating,
  needsProfileSetup,
  unauthenticated,
  guest
}

enum UserRole { admin, moderator, merchant, customer, user, guest }

class AuthProvider with ChangeNotifier {
  final auth.FirebaseAuth _auth = auth.FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;

  AuthStatus _status = AuthStatus.uninitialized;
  AppUser? _user;

  AuthStatus get status => _status;
  AppUser? get user => _user;
  static const String _ownerAdminEmail = 'osa822630@gmail.com';

  bool get isLoggedIn => _status == AuthStatus.authenticated;
  bool get isGuest => _status == AuthStatus.guest;
  bool get needsProfileSetup => _status == AuthStatus.needsProfileSetup;

  /// يتحقق من أن المستخدم الحالي هو مالك التطبيق المعتمد (بريد موثّق عبر Firebase Auth)
  /// ملاحظة أمنية: الحماية الحقيقية مفروضة أيضاً على الخادم في firestore.rules
  /// عبر التحقق من request.auth.token.email == 'osa822630@gmail.com' && email_verified == true.
  bool _isVerifiedOwnerAdmin(auth.User? fbUser) {
    if (fbUser == null) return false;
    final email = (fbUser.email ?? '').trim().toLowerCase();
    return email == _ownerAdminEmail && fbUser.emailVerified;
  }

  /// قائمة مزودي الدخول المرتبطين حالياً (مثل google.com و facebook.com)
  List<String> get linkedProviderIds {
    final u = _auth.currentUser;
    if (u == null) return const [];
    return u.providerData.map((p) => p.providerId).toSet().toList();
  }

  bool get isGoogleLinked => linkedProviderIds.contains('google.com');
  bool get isFacebookLinked => linkedProviderIds.contains('facebook.com');
  bool get canUnlinkProvider => linkedProviderIds.length > 1;

  UserRole get userRole {
    if (isGuest || _user == null) return UserRole.guest;
    switch (_user!.userType) {
      case 'admin':
      case 'super_admin':
        return UserRole.admin;
      case 'moderator':
        return UserRole.moderator;
      case 'merchant':
        return UserRole.merchant;
      default:
        return UserRole.customer;
    }
  }

  bool get isAdmin =>
      userRole == UserRole.admin || userRole == UserRole.moderator;

  bool get canViewFinancialStats => _user?.canViewFinancialStats ?? false;
  bool get canViewShopStats => _user?.canViewShopStats ?? false;
  bool get canManageSubscription => _user?.canManageSubscription ?? false;

  AuthProvider() {
    _autoLogin();
  }

  Future<void> _autoLogin() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('is_guest') == true) {
      _status = AuthStatus.guest;
      notifyListeners();
      return;
    }

    final firebaseUser = _auth.currentUser;
    if (firebaseUser != null && !firebaseUser.isAnonymous) {
      _status = AuthStatus.authenticating;
      notifyListeners();
      await _fetchUserData(firebaseUser.uid);
      return;
    }

    final userId = prefs.getString('user_id');
    if (userId != null && userId.contains('_mock_')) {
      if (userId.contains('8728')) {
        await _handleMockLogin('01008908728', 'admin123');
      } else if (userId.contains('7890')) {
        await _handleMockLogin('01234567890', 'merchant123');
      } else {
        await _handleMockLogin('01112223334', 'user123');
      }
      return;
    }
    if (userId != null && BuildFlags.mockModeEnabled) {
      _status = AuthStatus.authenticating;
      notifyListeners();
      await _ensureAnonymousSession();
      await _bindMockSession(userId);
      await _fetchUserData(userId);
    } else {
      _status = AuthStatus.unauthenticated;
      notifyListeners();
    }
  }

  Future<void> _ensureAnonymousSession() async {
    if (!BuildFlags.mockModeEnabled) return;
    try {
      if (_auth.currentUser == null) {
        await _auth.signInAnonymously();
      }
    } catch (e) {
      debugPrint('Anonymous auth session error (non-fatal): $e');
    }
  }

  Future<void> _bindMockSession(String appUserId) async {
    if (!BuildFlags.mockModeEnabled) return;
    try {
      final session = _auth.currentUser;
      if (session == null || !session.isAnonymous) return;
      await _firestore.collection('auth_sessions').doc(session.uid).set({
        'appUserId': appUserId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Mock session binding error (non-fatal): $e');
    }
  }

  Future<void> _unbindMockSession() async {
    if (!BuildFlags.mockModeEnabled) return;
    try {
      final session = _auth.currentUser;
      if (session == null || !session.isAnonymous) return;
      await _firestore.collection('auth_sessions').doc(session.uid).delete();
    } catch (e) {
      debugPrint('Mock session unbinding error (non-fatal): $e');
    }
  }

  Future<void> _fetchUserData(String uid) async {
    try {
      final doc = await _firestore
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 10),
              onTimeout: () => throw TimeoutException('انتهت مهلة الاتصال'));
      final fbUser = _auth.currentUser;
      final isOwnerAdmin = _isVerifiedOwnerAdmin(fbUser);

      if (doc.exists) {
        final data = Map<String, dynamic>.from(doc.data()!);
        if (data['isDeleted'] == true) {
          _status = AuthStatus.unauthenticated;
        } else if (data['isSuspended'] == true) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
        } else {
          data['id'] = doc.id;
          if (isOwnerAdmin &&
              data['userType'] != 'super_admin' &&
              data['userType'] != 'admin') {
            data['userType'] = 'super_admin';
            unawaited(_firestore
                .collection('users')
                .doc(uid)
                .set({'userType': 'super_admin'}, SetOptions(merge: true)));
          }
          _user = AppUser.fromMap(data);
          _status = AuthStatus.authenticated;
          _onLoginSuccess();
        }
      } else {
        final email = fbUser?.email ?? '';
        if (email == 'u201008908728@users.sanhour.online' ||
            email == '+201008908728@users.sanhour.online') {
          _user = AppUser(
            id: uid,
            name: 'مدير النظام',
            username: 'admin',
            email: email,
            phone: '+201008908728',
            userType: 'super_admin',
          );
          _status = AuthStatus.authenticated;
          _onLoginSuccess();
        } else if (fbUser != null && !fbUser.isAnonymous) {
          // حساب جوجل أو فيسبوك جديد لم يُكمل بياناته بعد — ننتظر إدخال الاسم والصورة يدوياً
          _user = null;
          _status = AuthStatus.needsProfileSetup;
        } else {
          _status = AuthStatus.unauthenticated;
        }
      }
    } on TimeoutException {
      debugPrint('_fetchUserData timeout');
      _status = AuthStatus.unauthenticated;
    } catch (e) {
      debugPrint('fetchUserData error: $e');
      _status = AuthStatus.unauthenticated;
    } finally {
      notifyListeners();
    }
  }

  void _onLoginSuccess() {
    _subscribeToNotificationTopics();
    _claimPendingShopsByPhone();
    _ensureReferralCode();
  }

  Future<void> _ensureReferralCode() async {
    final u = _user;
    if (u == null || (u.referralCode != null && u.referralCode!.isNotEmpty)) {
      return;
    }
    try {
      final code = await ReferralService.generateReferralCode(u.id);
      if (_user != null && _user!.id == u.id) {
        _user = _user!.copyWith(referralCode: code);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// ✅ P0-3 Fix: المطالبة بالمحلات المعلقة عبر Cloud Function التي تتحقق من تطابق رقم الهاتف على الخادم
  Future<void> _claimPendingShopsByPhone() async {
    final user = _user;
    if (user == null || user.phone.trim().isEmpty) {
      return;
    }
    try {
      final callable = _functions.httpsCallable('claimPendingShops');
      final res = await callable.call();
      final data = res.data;
      if (data is Map && ((data['claimedCount'] as num?)?.toInt() ?? 0) > 0) {
        if (_user != null && _user!.userType == 'customer') {
          _user = _user!.copyWith(userType: 'merchant', shopRole: 'owner');
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('_claimPendingShopsByPhone error: $e');
    }
  }

  Future<void> _subscribeToNotificationTopics() async {
    if (_user == null) return;
    await NotificationService.subscribeToUserTopics(_user!.userType);
    final token = await NotificationService.getToken();
    if (token != null) {
      _firestore
          .collection('users')
          .doc(_user!.id)
          .update({'fcmToken': token}).catchError((_) {});
    }
  }

  void updateUserLocally({
    String? name,
    String? username,
    String? photoUrl,
    String? phone,
  }) {
    if (_user == null) return;
    _user = _user!.copyWith(
      name: name,
      username: username,
      profileImageUrl: photoUrl,
      phone: phone,
    );
    notifyListeners();
  }

  static String _normalizePhone(String phone) =>
      AppConstants.normalizePhoneToE164(phone);

  static String _phoneToAuthEmail(String normalizedPhone) {
    final digits = normalizedPhone.replaceAll(RegExp(r'[^0-9]'), '');
    return 'u$digits@users.sanhour.online';
  }

  bool _isMockCredentials(String phone, String password) {
    final local = AppConstants.normalizePhoneToLocal(phone);
    return (local == '01008908728' && password == 'admin123') ||
        (local == '01234567890' && password == 'merchant123') ||
        (local == '01112223334' && password == 'user123');
  }

  String _bootstrapUserTypeForPhone(String localPhone) {
    if (localPhone == '01008908728') return 'super_admin';
    if (localPhone == '01234567890') return 'merchant';
    return 'customer';
  }

  String _bootstrapNameForPhone(String localPhone) {
    if (localPhone == '01008908728') return 'مدير النظام';
    if (localPhone == '01234567890') return 'حساب تاجر تجريبي';
    return 'مستخدم تجريبي';
  }

  String _bootstrapUsernameForPhone(String localPhone) {
    if (localPhone == '01008908728') return 'admin';
    if (localPhone == '01234567890') return 'merchant_demo';
    return 'user_demo';
  }

  // ════════════════════════════════════════════════════════════════════
  // تسجيل الدخول وربط الحسابات عبر Google و Facebook (Web + Mobile)
  // لا يتم نسخ الاسم أو الصورة من جوجل/فيسبوك — المستخدم يدخلهما بنفسه في CompleteProfileScreen
  // ════════════════════════════════════════════════════════════════════

  auth.GoogleAuthProvider _buildGoogleProvider() {
    final provider = auth.GoogleAuthProvider();
    provider.setCustomParameters({'prompt': 'select_account'});
    return provider;
  }

  auth.FacebookAuthProvider _buildFacebookProvider() {
    final provider = auth.FacebookAuthProvider();
    provider.addScope('email');
    provider.addScope('public_profile');
    return provider;
  }

  /// تسجيل الدخول عبر جوجل — يعيد null عند النجاح (تحقق من needsProfileSetup لمعرفة هل هو حساب جديد)
  Future<String?> signInWithGoogle() => _signInWithOAuth(_buildGoogleProvider(), 'جوجل');

  /// تسجيل الدخول عبر فيسبوك — يعيد null عند النجاح (تحقق من needsProfileSetup لمعرفة هل هو حساب جديد)
  Future<String?> signInWithFacebook() => _signInWithOAuth(_buildFacebookProvider(), 'فيسبوك');

  Future<String?> _signInWithOAuth(auth.AuthProvider provider, String providerLabel) async {
    _status = AuthStatus.authenticating;
    notifyListeners();

    try {
      if (_auth.currentUser != null && _auth.currentUser!.isAnonymous) {
        await _unbindMockSession();
        await _auth.signOut();
      }

      final auth.UserCredential credential = kIsWeb
          ? await _auth.signInWithPopup(provider)
          : await _auth.signInWithProvider(provider);

      final fbUser = credential.user;
      if (fbUser == null) {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return 'تعذّر إتمام تسجيل الدخول عبر $providerLabel.';
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_guest', false);

      final doc = await _firestore
          .collection('users')
          .doc(fbUser.uid)
          .get()
          .timeout(const Duration(seconds: 10));

      if (doc.exists && doc.data() != null) {
        final data = Map<String, dynamic>.from(doc.data()!);
        if (data['isSuspended'] == true) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return 'تم تعليق حسابك. تواصل مع الإدارة.';
        }
        if (data['isDeleted'] == true) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return 'هذا الحساب محذوف.';
        }

        data['id'] = doc.id;
        if (_isVerifiedOwnerAdmin(fbUser) &&
            data['userType'] != 'super_admin' &&
            data['userType'] != 'admin') {
          data['userType'] = 'super_admin';
          await _firestore
              .collection('users')
              .doc(fbUser.uid)
              .set({'userType': 'super_admin'}, SetOptions(merge: true));
        }

        _user = AppUser.fromMap(data);
        await prefs.setString('user_id', _user!.id);
        _status = AuthStatus.authenticated;
        _onLoginSuccess();
        notifyListeners();
        return null;
      }

      // حساب جديد: لا نأخذ الاسم أو الصورة من جوجل/فيسبوك، نوجّهه لإدخال بياناته بنفسه
      _user = null;
      _status = AuthStatus.needsProfileSetup;
      notifyListeners();
      return null;
    } on auth.FirebaseAuthException catch (e) {
      debugPrint('OAuth sign-in error ($providerLabel): ${e.code} - ${e.message}');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return _mapOAuthError(e, providerLabel);
    } catch (e) {
      debugPrint('OAuth sign-in unexpected error ($providerLabel): $e');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return 'حدث خطأ أثناء الدخول عبر $providerLabel. حاول مجدداً.';
    }
  }

  /// ربط حساب جوجل بالحساب الحالي من داخل إعدادات الحساب
  Future<String?> linkGoogleAccount() =>
      _linkWithOAuth(_buildGoogleProvider(), 'google.com', 'جوجل');

  /// ربط حساب فيسبوك بالحساب الحالي من داخل إعدادات الحساب
  Future<String?> linkFacebookAccount() =>
      _linkWithOAuth(_buildFacebookProvider(), 'facebook.com', 'فيسبوك');

  Future<String?> _linkWithOAuth(
    auth.AuthProvider provider,
    String providerId,
    String providerLabel,
  ) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      return 'يجب تسجيل الدخول أولاً لربط الحسابات.';
    }
    if (linkedProviderIds.contains(providerId)) {
      return 'حساب $providerLabel مرتبط بالفعل.';
    }

    try {
      if (kIsWeb) {
        await currentUser.linkWithPopup(provider);
      } else {
        await currentUser.linkWithProvider(provider);
      }
      await currentUser.reload();

      // لو ربط المالك حساب جوجل الرسمي osa822630@gmail.com لاحقاً، نفعّل صلاحية الأدمن فوراً
      final refreshed = _auth.currentUser;
      if (_isVerifiedOwnerAdmin(refreshed) && _user != null) {
        await _firestore
            .collection('users')
            .doc(refreshed!.uid)
            .set({'userType': 'super_admin'}, SetOptions(merge: true));
        _user = _user!.copyWith(userType: 'super_admin');
      }

      notifyListeners();
      return null;
    } on auth.FirebaseAuthException catch (e) {
      debugPrint('OAuth link error ($providerLabel): ${e.code} - ${e.message}');
      return _mapOAuthError(e, providerLabel, isLinking: true);
    } catch (e) {
      debugPrint('OAuth link unexpected error ($providerLabel): $e');
      return 'تعذّر ربط حساب $providerLabel. حاول مجدداً.';
    }
  }

  /// فك ربط مزوّد دخول (يُسمح فقط إذا كان لدى الحساب أكثر من طريقة دخول)
  Future<String?> unlinkProvider(String providerId) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      return 'يجب تسجيل الدخول أولاً.';
    }
    if (!canUnlinkProvider) {
      return 'لا يمكن فك ربط طريقة الدخول الوحيدة في حسابك.';
    }
    try {
      await currentUser.unlink(providerId);
      await currentUser.reload();
      notifyListeners();
      return null;
    } on auth.FirebaseAuthException catch (e) {
      return 'تعذّر فك الربط (${e.code}).';
    } catch (_) {
      return 'تعذّر فك الربط. حاول مجدداً.';
    }
  }

  String _mapOAuthError(
    auth.FirebaseAuthException e,
    String providerLabel, {
    bool isLinking = false,
  }) {
    switch (e.code) {
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'web-context-canceled':
      case 'canceled':
        return 'تم إلغاء عملية ${isLinking ? "الربط" : "الدخول"} عبر $providerLabel.';
      case 'popup-blocked':
        return 'المتصفح منع النافذة المنبثقة. اسمح بالنوافذ المنبثقة وحاول مجدداً.';
      case 'account-exists-with-different-credential':
        return 'هذا البريد مسجّل بالفعل بطريقة دخول أخرى. سجّل دخولك بها أولاً ثم اربط $providerLabel من صفحة تعديل الحساب.';
      case 'credential-already-in-use':
        return 'حساب $providerLabel هذا مرتبط بالفعل بحساب آخر في التطبيق.';
      case 'provider-already-linked':
        return 'حساب $providerLabel مرتبط بالفعل بحسابك.';
      case 'operation-not-allowed':
        return 'تسجيل الدخول عبر $providerLabel غير مفعّل حالياً في إعدادات Firebase.';
      case 'network-request-failed':
        return 'تعذّر الاتصال بالإنترنت. تحقق من اتصالك.';
      default:
        return 'تعذّر ${isLinking ? "ربط" : "الدخول عبر"} $providerLabel (${e.code}).';
    }
  }

  Future<String?> loginWithPhoneAndPassword(
      String phone, String password) async {
    _status = AuthStatus.authenticating;
    notifyListeners();

    final localPhone = AppConstants.normalizePhoneToLocal(phone);
    final normalizedPhone = _normalizePhone(localPhone);
    final phoneCandidates = AppConstants.phoneLookupCandidates(localPhone);
    final isBootstrapAccount = _isMockCredentials(localPhone, password);

    try {
      final syntheticEmail = _phoneToAuthEmail(normalizedPhone);

      // ✅ في حالة الحسابات الإدارية/التجريبية المعتمدة (01008908728 / admin123 وغيرها):
      // نسجل دخول فعلي على Firebase Auth (أو ننشئ الحساب تلقائياً عند أول دخول)
      // مع ضمان إنشاء وثيقة المستخدم في Firestore بصلاحية super_admin / merchant،
      // وفي حال عدم الاتصال أو قبل نشر القواعد نستخدم جلسة المحاكاة الاحتياطية فوراً.
      if (isBootstrapAccount) {
        try {
          if (_auth.currentUser != null && _auth.currentUser!.isAnonymous) {
            await _unbindMockSession();
            await _auth.signOut();
          }
          auth.UserCredential credential;
          try {
            credential = await _auth.signInWithEmailAndPassword(
              email: syntheticEmail,
              password: password,
            );
          } on auth.FirebaseAuthException catch (e) {
            if (e.code == 'user-not-found' ||
                e.code == 'invalid-credential' ||
                e.code == 'wrong-password') {
              credential = await _auth.createUserWithEmailAndPassword(
                email: syntheticEmail,
                password: password,
              );
            } else {
              rethrow;
            }
          }

          final uid = credential.user!.uid;
          final expectedType = _bootstrapUserTypeForPhone(localPhone);
          final expectedName = _bootstrapNameForPhone(localPhone);
          final expectedUsername = _bootstrapUsernameForPhone(localPhone);

          Map<String, dynamic> userData = {
            'id': uid,
            'name': expectedName,
            'username': expectedUsername,
            'email': syntheticEmail,
            'phone': normalizedPhone,
            'userType': expectedType,
            'isSuspended': false,
            'isDeleted': false,
          };

          try {
            final docRef = _firestore.collection('users').doc(uid);
            final doc = await docRef.get().timeout(const Duration(seconds: 6));
            if (doc.exists && doc.data() != null) {
              userData = Map<String, dynamic>.from(doc.data()!);
              userData['id'] = uid;
              if (localPhone == '01008908728' &&
                  userData['userType'] != 'super_admin' &&
                  userData['userType'] != 'admin') {
                userData['userType'] = 'super_admin';
                await docRef.set({'userType': 'super_admin'}, SetOptions(merge: true));
              }
            } else {
              await docRef.set({
                ...userData,
                'createdAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true));
            }
          } catch (firestoreErr) {
            debugPrint('Bootstrap Firestore sync (non-fatal): $firestoreErr');
          }

          _user = AppUser.fromMap(userData);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('is_guest', false);
          await prefs.setString('user_id', _user!.id);
          _status = AuthStatus.authenticated;
          _onLoginSuccess();
          notifyListeners();
          return null;
        } catch (bootstrapErr) {
          debugPrint('Bootstrap Firebase Auth fallback to local mock: $bootstrapErr');
          await _ensureAnonymousSession();
          await _handleMockLogin(localPhone, password);
          return null;
        }
      }
      try {
        final credential = await _auth.signInWithEmailAndPassword(
          email: syntheticEmail,
          password: password,
        );
        final uid = credential.user!.uid;
        final doc = await _firestore.collection('users').doc(uid).get();

        Map<String, dynamic>? userData;
        String resolvedId = uid;

        if (doc.exists && doc.data() != null) {
          userData = Map<String, dynamic>.from(doc.data()!);
          resolvedId = doc.id;
        }

        if (userData == null) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return 'لم يتم العثور على بيانات الحساب. يرجى إنشاء حساب جديد.';
        }

        if (userData['isSuspended'] == true) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return 'تم تعليق حسابك. تواصل مع الإدارة.';
        }

        if (userData['isDeleted'] == true) {
          await _auth.signOut();
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return 'هذا الحساب محذوف.';
        }

        userData['id'] = resolvedId;
        _user = AppUser.fromMap(userData);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('is_guest', false);
        await prefs.setString('user_id', _user!.id);
        _status = AuthStatus.authenticated;
        _onLoginSuccess();
        notifyListeners();
        return null;
      } on auth.FirebaseAuthException catch (authErr) {
        if (BuildFlags.mockModeEnabled &&
            (authErr.code == 'user-not-found' ||
                authErr.code == 'invalid-credential')) {
          await _ensureAnonymousSession();
          final snap = await _firestore
              .collection('users')
              .where('phone', whereIn: phoneCandidates)
              .limit(1)
              .get();
          if (snap.docs.isNotEmpty) {
            final data = Map<String, dynamic>.from(snap.docs.first.data());
            if (data['isSuspended'] == true) {
              _status = AuthStatus.unauthenticated;
              notifyListeners();
              return 'تم تعليق حسابك. تواصل مع الإدارة.';
            }
            data['id'] = snap.docs.first.id;
            _user = AppUser.fromMap(data);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('is_guest', false);
            await prefs.setString('user_id', _user!.id);
            await _bindMockSession(_user!.id);
            _status = AuthStatus.authenticated;
            _onLoginSuccess();
            notifyListeners();
            return null;
          }
        }

        _status = AuthStatus.unauthenticated;
        notifyListeners();
        switch (authErr.code) {
          case 'user-not-found':
          case 'wrong-password':
          case 'invalid-credential':
            return 'رقم الهاتف أو كلمة المرور غير صحيحة';
          case 'user-disabled':
            return 'تم تعليق حسابك. تواصل مع الإدارة.';
          case 'too-many-requests':
            return 'محاولات كثيرة جداً. يرجى الانتظار قليلاً ثم المحاولة.';
          case 'network-request-failed':
            return 'تعذّر الاتصال بالإنترنت. تحقق من اتصالك.';
          default:
            return 'تعذّر تسجيل الدخول (${authErr.code}).';
        }
      }
    } catch (e) {
      debugPrint('Login error: $e');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return 'حدث خطأ في الاتصال. حاول مجدداً.';
    }
  }

  /// إنشاء حساب جديد فعلي برقم الهاتف وكلمة المرور
  Future<String?> registerWithPhoneAndPassword({
    required String name,
    required String username,
    required String phone,
    required String password,
    required String userType,
    String? referralCode,
  }) async {
    const allowedTypes = ['customer', 'merchant'];
    if (!allowedTypes.contains(userType)) {
      return 'نوع المستخدم غير مسموح به.';
    }

    _status = AuthStatus.authenticating;
    notifyListeners();

    final normalizedPhone = _normalizePhone(phone);
    final syntheticEmail = _phoneToAuthEmail(normalizedPhone);
    final cleanUsername = username.trim().toLowerCase();

    try {
      if (await checkUsernameExists(cleanUsername)) {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return 'اسم المستخدم مستخدم مسبقاً.';
      }

      if (_auth.currentUser != null && _auth.currentUser!.isAnonymous) {
        await _unbindMockSession();
        await _auth.signOut();
      }

      final credential = await _auth.createUserWithEmailAndPassword(
        email: syntheticEmail,
        password: password,
      );
      final uid = credential.user!.uid;

      // ✅ P0-1 Fix: يُنشأ الحساب دائماً كـ customer في قاعدة البيانات؛
      // وتتم ترقيته إلى merchant عبر Cloud Function عند تفعيل كود المحل.
      final newUser = AppUser(
        id: uid,
        name: name.trim(),
        username: cleanUsername,
        email: syntheticEmail,
        phone: normalizedPhone,
        userType: 'customer',
        businessType: userType == 'merchant' ? 'pending_merchant' : null,
      );

      final batch = _firestore.batch();
      batch.set(_firestore.collection('users').doc(uid), {
        ...newUser.toMap(),
        'id': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'isSuspended': false,
        'isDeleted': false,
      });
      batch.set(_firestore.collection('usernames').doc(cleanUsername), {
        'uid': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();

      if (referralCode != null && referralCode.trim().isNotEmpty) {
        unawaited(ReferralService.applyReferralCode(
          newUserId: uid,
          referralCode: referralCode.trim(),
        ));
      }

      _user = newUser.copyWith(userType: userType);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_guest', false);
      await prefs.setString('user_id', uid);
      _status = AuthStatus.authenticated;
      _onLoginSuccess();
      notifyListeners();
      return null;
    } on auth.FirebaseAuthException catch (e) {
      debugPrint('registerWithPhoneAndPassword error: ${e.code}');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      switch (e.code) {
        case 'email-already-in-use':
          return 'رقم الهاتف مسجّل بالفعل.';
        case 'weak-password':
          return 'كلمة المرور ضعيفة (يجب أن تكون 6 أحرف على الأقل).';
        case 'network-request-failed':
          return 'لا يوجد اتصال بالإنترنت. حاول لاحقاً.';
        default:
          return 'تعذّر إنشاء الحساب (${e.code}).';
      }
    } catch (e) {
      debugPrint('registerWithPhoneAndPassword unexpected error: $e');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return 'حدث خطأ غير متوقع، حاول مجدداً.';
    }
  }

  Future<void> _handleMockLogin(String phone, String password) async {
    final local = AppConstants.normalizePhoneToLocal(phone);
    String userType = 'customer';
    if (local == '01008908728') {
      userType = 'super_admin';
    } else if (local == '01234567890') {
      userType = 'merchant';
    }

    final normalizedPhone = _normalizePhone(phone);
    final suffix =
        phone.length >= 4 ? phone.substring(phone.length - 4) : phone;
    final mockId = '${userType}_mock_$suffix';
    await _bindMockSession(mockId);
    final mockUser = AppUser(
      id: mockId,
      name: userType == 'admin'
          ? 'المدير'
          : (userType == 'merchant' ? 'التاجر' : 'مستخدم'),
      username: userType,
      email: '$userType@sanhour.com',
      phone: normalizedPhone,
      userType: userType,
    );

    _user = mockUser;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_guest', false);
    await prefs.setString('user_id', _user!.id);
    _status = AuthStatus.authenticated;
    _onLoginSuccess();
    notifyListeners();
  }

  Future<bool> checkUsernameExists(String username) async {
    final clean = username.trim().toLowerCase();
    final reservedDoc =
        await _firestore.collection('usernames').doc(clean).get();
    return reservedDoc.exists;
  }

  Future<String?> completeRegistration(
    String name,
    String username,
    String userType, {
    String? phone,
    String? photoUrl,
    String? referralCode,
  }) async {
    const allowedTypes = ['customer', 'merchant'];
    if (!allowedTypes.contains(userType)) {
      return 'نوع المستخدم غير مسموح به.';
    }

    final rawPhone = (phone ?? '').trim();
    if (userType == 'merchant' && rawPhone.isEmpty) {
      return 'رقم الهاتف مطلوب لحسابات التجار.';
    }
    final normalizedPhone =
        rawPhone.isNotEmpty ? _normalizePhone(rawPhone) : '';

    _status = AuthStatus.authenticating;
    notifyListeners();

    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return 'لم يتم العثور على جلسة نشطة.';
    }

    final cleanUsername = username.trim().toLowerCase();
    final isOwnerAdmin = _isVerifiedOwnerAdmin(currentUser);

    try {
      if (await checkUsernameExists(cleanUsername)) {
        _status = AuthStatus.needsProfileSetup;
        notifyListeners();
        return 'اسم المستخدم مستخدم مسبقاً.';
      }

      // لا نستخدم currentUser.displayName أو currentUser.photoURL أبداً
      // الاسم والصورة يُدخلان يدوياً من المستخدم فقط
      final persistedRole = isOwnerAdmin ? 'super_admin' : 'customer';
      final newUser = AppUser(
        id: currentUser.uid,
        name: name.trim(),
        username: cleanUsername,
        email: currentUser.email ?? '',
        phone: normalizedPhone,
        profileImageUrl:
            (photoUrl != null && photoUrl.trim().isNotEmpty) ? photoUrl.trim() : null,
        userType: persistedRole,
        businessType: (!isOwnerAdmin && userType == 'merchant')
            ? 'pending_merchant'
            : null,
      );

      final batch = _firestore.batch();
      batch.set(_firestore.collection('users').doc(newUser.id), {
        ...newUser.toMap(),
        'id': newUser.id,
        'createdAt': FieldValue.serverTimestamp(),
        'isSuspended': false,
        'isDeleted': false,
      });
      batch.set(_firestore.collection('usernames').doc(cleanUsername), {
        'uid': newUser.id,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();

      if (referralCode != null && referralCode.trim().isNotEmpty) {
        unawaited(ReferralService.applyReferralCode(
          newUserId: newUser.id,
          referralCode: referralCode.trim(),
        ));
      }

      _user = isOwnerAdmin ? newUser : newUser.copyWith(userType: userType);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_guest', false);
      await prefs.setString('user_id', newUser.id);
      _status = AuthStatus.authenticated;
      _onLoginSuccess();
      notifyListeners();
      return null;
    } on auth.FirebaseAuthException catch (e) {
      debugPrint('Registration FirebaseAuth error: ${e.code}');
      _status = AuthStatus.needsProfileSetup;
      notifyListeners();
      switch (e.code) {
        case 'permission-denied':
          return 'غير مصرح لك بهذه العملية.';
        case 'unavailable':
          return 'لا يوجد اتصال بالإنترنت. حاول لاحقاً.';
        case 'already-exists':
          return 'هذا الحساب مسجّل بالفعل.';
        default:
          return 'حدث خطأ غير متوقع، حاول مجدداً.';
      }
    } catch (e) {
      debugPrint('Registration error: $e');
      _status = AuthStatus.needsProfileSetup;
      notifyListeners();
      return 'حدث خطأ غير متوقع، حاول مجدداً.';
    }
  }

  Future<void> loginAsGuest() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_guest', true);
    _status = AuthStatus.guest;
    _user = null;
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      NotificationService().cleanup();
      await NotificationService.unsubscribeFromAllTopics();
      await _unbindMockSession();
      await _auth.signOut();
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('is_guest');
    await prefs.remove('user_id');

    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<String?> restoreDeletedAccount() async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) return 'لا يوجد مستخدم مسجل.';

    _status = AuthStatus.authenticating;
    notifyListeners();

    try {
      await _firestore.collection('users').doc(currentUser.uid).update({
        'isDeleted': false,
        'isActive': true,
        'scheduledForDeletionAt': FieldValue.delete(),
      });
      await _fetchUserData(currentUser.uid);
      return null;
    } catch (e) {
      debugPrint('restoreDeletedAccount error: $e');
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return 'حدث خطأ غير متوقع، حاول مجدداً.';
    }
  }
}
