// lib/screens/account_edit_screen.dart
// شاشة تعديل الحساب — الاسم، اسم المستخدم، الصورة الشخصية، وكود الدعوة
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import '../providers/auth_provider.dart';
import '../models/user.dart';
import '../services/media_upload_service.dart';
import '../services/referral_service.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../utils/constants.dart';

class AccountEditScreen extends StatefulWidget {
  const AccountEditScreen({super.key});

  @override
  State<AccountEditScreen> createState() => _AccountEditScreenState();
}

class _AccountEditScreenState extends State<AccountEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  File? _newPhoto;
  bool _isSaving = false;
  bool _isLinking = false;
  bool _isUploadingPhoto = false;
  double? _photoProgress;
  String _currentPhotoUrl = '';
  String _referralCode = '';
  int _referralCount = 0;
  bool _loadingReferral = false;

  @override
  void initState() {
    super.initState();
    _prefillData();
    _loadReferralInfo();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _prefillData() {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    _nameCtrl.text = user.name;
    _usernameCtrl.text = user.username;
    _phoneCtrl.text = user.phone;
    _currentPhotoUrl = user.profileImageUrl ?? '';
  }

  Future<void> _loadReferralInfo() async {
    final user = context.read<AuthProvider>().user;
    if (user == null || user.id.isEmpty) return;
    setState(() => _loadingReferral = true);
    try {
      final code = await ReferralService.getOrCreateCode(user.id);
      final count = await ReferralService.getReferralCount(user.id);
      if (mounted) {
        setState(() {
          _referralCode = code;
          _referralCount = count;
          _loadingReferral = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingReferral = false);
    }
  }

  Future<void> _pickPhoto() async {
    final source = await _showSourcePicker();
    if (source == null) return;
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 600,
        maxHeight: 600,
      );
      if (picked != null && mounted) {
        setState(() => _newPhoto = File(picked.path));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذّر تحديد الصورة. تحقق من صلاحيات التطبيق.'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Future<ImageSource?> _showSourcePicker() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 16),
            const Text('اختر مصدر الصورة',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                  child: _srcBtn(
                      icon: Icons.camera_alt,
                      label: 'الكاميرا',
                      source: ImageSource.camera)),
              const SizedBox(width: 12),
              Expanded(
                  child: _srcBtn(
                      icon: Icons.photo_library,
                      label: 'المعرض',
                      source: ImageSource.gallery)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _srcBtn(
      {required IconData icon,
      required String label,
      required ImageSource source}) {
    return GestureDetector(
      onTap: () => Navigator.pop(context, source),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF5E35B1).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: const Color(0xFF5E35B1).withValues(alpha: 0.3)),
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

  Future<String?> _uploadPhoto(String userId) async {
    if (_newPhoto == null) return null;
    setState(() {
      _isUploadingPhoto = true;
      _photoProgress = 0;
    });
    try {
      final url = await MediaUploadService.uploadFile(
        file: _newPhoto!,
        folder: 'users/$userId',
        kind: MediaKind.image,
        fileName: 'profile.jpg',
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _photoProgress = p.fraction);
        },
      );
      return url;
    } on MediaUploadException catch (e) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.userMessage),
        backgroundColor: Colors.orange,
      ));
      return null;
    } catch (e) {
      debugPrint('Photo upload error: $e');
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذّر رفع الصورة. تحقق من اتصالك بالإنترنت.'),
        backgroundColor: Colors.orange,
      ));
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingPhoto = false;
          _photoProgress = null;
        });
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isSaving) return;

    final auth = context.read<AuthProvider>();
    final user = auth.user;
    if (user == null) return;

    final rawUsername = _usernameCtrl.text.trim();
    final usernameLower = rawUsername.toLowerCase();
    final oldUsernameLower = user.username.trim().toLowerCase();

    if (rawUsername.isNotEmpty) {
      final valid = RegExp(r'^[a-zA-Z0-9_\.]{3,20}$');
      if (!valid.hasMatch(rawUsername)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('اسم المستخدم: 3-20 حرف إنجليزي/رقم/_ أو . فقط'),
          backgroundColor: Colors.red,
        ));
        return;
      }
      if (usernameLower != oldUsernameLower) {
        try {
          final usernameDoc = await FirebaseFirestore.instance
              .collection('usernames')
              .doc(usernameLower)
              .get();
          if (usernameDoc.exists &&
              usernameDoc.data()?['uid'] != user.id) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('اسم المستخدم محجوز. اختر اسماً آخر.'),
              backgroundColor: Colors.red,
            ));
            return;
          }
          final existing = await FirebaseFirestore.instance
              .collection('users')
              .where('username', isEqualTo: rawUsername)
              .limit(1)
              .get();
          if (existing.docs.isNotEmpty &&
              existing.docs.first.id != user.id) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('اسم المستخدم محجوز. اختر اسماً آخر.'),
              backgroundColor: Colors.red,
            ));
            return;
          }
        } catch (_) {}
      }
    }

    setState(() => _isSaving = true);
    try {
      String photoUrl = _currentPhotoUrl;
      if (_newPhoto != null) {
        final uploaded = await _uploadPhoto(user.id);
        if (uploaded != null) photoUrl = uploaded;
      }

      final db = FirebaseFirestore.instance;
      final batch = db.batch();

      // تحديث حجز اسم المستخدم ذرياً في مجموعة usernames
      if (rawUsername.isNotEmpty && usernameLower != oldUsernameLower) {
        batch.set(db.collection('usernames').doc(usernameLower), {
          'uid': user.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        if (oldUsernameLower.isNotEmpty) {
          batch.delete(db.collection('usernames').doc(oldUsernameLower));
        }
      }

      final rawPhone = _phoneCtrl.text.trim();
      final normalizedPhone = rawPhone.isNotEmpty
          ? AppConstants.normalizePhoneToE164(rawPhone)
          : '';

      batch.update(db.collection('users').doc(user.id), {
        'name': _nameCtrl.text.trim(),
        if (rawUsername.isNotEmpty) 'username': rawUsername,
        'phone': normalizedPhone,
        'profileImageUrl': photoUrl.isNotEmpty ? photoUrl : null,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();

      auth.updateUserLocally(
        name: _nameCtrl.text.trim(),
        username: rawUsername.isNotEmpty ? rawUsername : user.username,
        photoUrl: photoUrl.isNotEmpty ? photoUrl : null,
        phone: normalizedPhone,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تم حفظ التغييرات بنجاح ✅'),
        backgroundColor: Colors.green,
      ));
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('حدث خطأ أثناء الحفظ. حاول مرة أخرى.'),
        backgroundColor: Colors.red,
      ));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _handleLinkToggle({
    required bool isGoogle,
    required bool isCurrentlyLinked,
  }) async {
    if (_isLinking) return;
    setState(() => _isLinking = true);
    final auth = context.read<AuthProvider>();
    String? error;
    if (isCurrentlyLinked) {
      error = await auth.unlinkProvider(isGoogle ? 'google.com' : 'facebook.com');
    } else {
      error = isGoogle
          ? await auth.linkGoogleAccount()
          : await auth.linkFacebookAccount();
    }
    if (!mounted) return;
    setState(() => _isLinking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ??
              (isCurrentlyLinked
                  ? 'تم فك ربط ${isGoogle ? "جوجل" : "فيسبوك"} بنجاح.'
                  : 'تم ربط حساب ${isGoogle ? "جوجل" : "فيسبوك"} بنجاح ✅'),
        ),
        backgroundColor: error != null ? Colors.red : Colors.green,
      ),
    );
  }

  Widget _buildLinkedProviderTile({
    required bool isDark,
    required String title,
    required Widget icon,
    required bool isLinked,
    required bool canUnlink,
    required VoidCallback onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1C2E) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLinked
              ? Colors.green.withValues(alpha: 0.45)
              : Colors.grey.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(
                  isLinked ? 'مرتبط بحسابك ✅' : 'غير مرتبط — اضغط للربط',
                  style: TextStyle(
                    fontSize: 12,
                    color: isLinked ? Colors.green : Colors.grey[500],
                  ),
                ),
              ],
            ),
          ),
          if (!isLinked)
            ElevatedButton(
              onPressed: _isLinking ? null : onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5E35B1),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('ربط', style: TextStyle(fontSize: 13)),
            )
          else if (canUnlink)
            OutlinedButton(
              onPressed: _isLinking ? null : onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
                side: const BorderSide(color: Colors.redAccent),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('فك الربط', style: TextStyle(fontSize: 12)),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('أساسي',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.green,
                      fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0E0E1A) : const Color(0xFFF8F7FF),
      appBar: AppBar(
        title: const Text('تعديل الحساب',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF5E35B1),
        foregroundColor: Colors.white,
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _isSaving ? null : _save,
            child: Text(
              _isSaving ? 'جاري...' : 'حفظ',
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // ── الصورة ──────────────────────────────────────────────
            Center(
              child: Stack(
                children: [
                  GestureDetector(
                    onTap: _isUploadingPhoto ? null : _pickPhoto,
                    child: Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF5E35B1), width: 3),
                      ),
                      child: ClipOval(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _newPhoto != null
                                ? Image.file(_newPhoto!, fit: BoxFit.cover)
                                : _currentPhotoUrl.isNotEmpty
                                    ? Image.network(
                                        _currentPhotoUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            _avatar(user),
                                      )
                                    : _avatar(user),
                            if (_photoProgress != null &&
                                _photoProgress! < 1.0)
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
                                          value: _photoProgress,
                                          strokeWidth: 3,
                                          color: Colors.white,
                                          backgroundColor: Colors.white24,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${((_photoProgress ?? 0) * 100).round()}%',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: _pickPhoto,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                            color: Color(0xFF5E35B1), shape: BoxShape.circle),
                        child: _isUploadingPhoto
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.camera_alt,
                                color: Colors.white, size: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            _fieldLabel('الاسم الكامل'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                  hintText: 'مثال: محمد أحمد',
                  prefixIcon: Icon(Icons.person_outline)),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'الاسم مطلوب';
                if (v.trim().length < 2) return 'الاسم قصير جداً';
                return null;
              },
            ),

            const SizedBox(height: 20),

            _fieldLabel('اسم المستخدم (اختياري)'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _usernameCtrl,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                  hintText: 'مثال: mohammed_99',
                  prefixIcon: Icon(Icons.alternate_email)),
            ),
            const SizedBox(height: 4),
            Text('أحرف إنجليزية وأرقام و _ و . فقط (3-20 حرف)',
                style: TextStyle(fontSize: 11, color: Colors.grey[500])),

            const SizedBox(height: 20),

            _fieldLabel(user?.userType == 'merchant'
                ? 'رقم الهاتف (إجباري للتجار)'
                : 'رقم الهاتف (اختياري حالياً)'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩\+\-\s]')),
                LengthLimitingTextInputFormatter(15),
              ],
              decoration: const InputDecoration(
                hintText: '01xxxxxxxxx',
                prefixIcon: Icon(Icons.phone_android),
              ),
              validator: (v) {
                final raw = (v ?? '').trim();
                if (user?.userType == 'merchant' && raw.isEmpty) {
                  return 'رقم الهاتف إجباري للتجار';
                }
                if (raw.isEmpty) return null;
                final normalized = AppConstants.normalizePhoneToLocal(raw);
                if (!RegExp(r'^01[0-9]{9}$').hasMatch(normalized)) {
                  return 'أدخل رقم هاتف مصري صحيح (11 رقم يبدأ بـ 01)';
                }
                return null;
              },
            ),
            const SizedBox(height: 4),
            Text('بدون رسالة تأكيد حالياً — يُستخدم للتواصل عند الحاجة',
                style: TextStyle(fontSize: 11, color: Colors.grey[500])),

            // ── ربط الحساب بجوجل وفيسبوك معاً ─────────────────────────
            const SizedBox(height: 24),
            _fieldLabel('الحسابات المرتبطة (جوجل وفيسبوك)'),
            const SizedBox(height: 4),
            Text(
              'يمكنك ربط حسابك بجوجل وفيسبوك معاً لتسجيل الدخول بأي منهما لاحقاً.',
              style: TextStyle(fontSize: 11.5, color: Colors.grey[500]),
            ),
            const SizedBox(height: 10),
            Builder(builder: (ctx) {
              final authWatch = ctx.watch<AuthProvider>();
              return Column(
                children: [
                  _buildLinkedProviderTile(
                    isDark: isDark,
                    title: 'حساب جوجل (Google)',
                    icon: const FaIcon(FontAwesomeIcons.google,
                        color: Color(0xFFDB4437), size: 22),
                    isLinked: authWatch.isGoogleLinked,
                    canUnlink: authWatch.canUnlinkProvider,
                    onPressed: () => _handleLinkToggle(
                      isGoogle: true,
                      isCurrentlyLinked: authWatch.isGoogleLinked,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildLinkedProviderTile(
                    isDark: isDark,
                    title: 'حساب فيسبوك (Facebook)',
                    icon: const FaIcon(FontAwesomeIcons.facebook,
                        color: Color(0xFF1877F2), size: 22),
                    isLinked: authWatch.isFacebookLinked,
                    canUnlink: authWatch.canUnlinkProvider,
                    onPressed: () => _handleLinkToggle(
                      isGoogle: false,
                      isCurrentlyLinked: authWatch.isFacebookLinked,
                    ),
                  ),
                ],
              );
            }),

            // ── بطاقة كود الدعوة الخاص بالمستخدم ───────────────────────
            if (user != null && _referralCode.isNotEmpty) ...[
              const SizedBox(height: 24),
              _fieldLabel('كود الدعوة الخاص بك'),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF5E35B1).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: const Color(0xFF5E35B1).withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.card_giftcard, color: Color(0xFF5E35B1)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            _referralCode,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              letterSpacing: 1.2,
                              color: Color(0xFF5E35B1),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'عدد الأصدقاء المدعوين: $_referralCount',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[600]),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'نسخ الكود',
                      icon: const Icon(Icons.copy,
                          size: 20, color: Color(0xFF5E35B1)),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _referralCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('تم نسخ كود الدعوة ✅'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ] else if (_loadingReferral) ...[
              const SizedBox(height: 16),
              const Center(child: LinearProgressIndicator()),
            ],

            const SizedBox(height: 40),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5E35B1),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    elevation: 0),
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Text('حفظ التغييرات',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _avatar(AppUser? user) {
    return Container(
      color: const Color(0xFF5E35B1),
      child: Center(
        child: Text(
          user?.name.isNotEmpty == true
              ? user!.name.substring(0, 1).toUpperCase()
              : 'م',
          style: const TextStyle(
              color: Colors.white,
              fontSize: 36,
              fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) => Text(text,
      style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Color(0xFF5E35B1)));
}
