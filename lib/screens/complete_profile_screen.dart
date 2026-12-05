// lib/screens/complete_profile_screen.dart
// ✅ شاشة إكمال البيانات بعد تسجيل الدخول بجوجل أو فيسبوك لأول مرة:
// - لا يتم أخذ الاسم أو الصورة من جوجل/فيسبوك؛ المستخدم يدخلهما بنفسه
// - رقم الهاتف اختياري للمستخدم العادي، وإجباري للتاجر (بدون رسالة تأكيد حالياً)
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/media_upload_service.dart';
import '../utils/constants.dart';
import 'main_screen.dart';

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _referralCodeController = TextEditingController();
  String _userType = 'customer';

  File? _pickedPhoto;
  bool _isUploadingPhoto = false;

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    _referralCodeController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يمكنك إضافة الصورة الشخصية من صفحة تعديل الحساب لاحقاً.'),
        ),
      );
      return;
    }
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 600,
        maxHeight: 600,
      );
      if (picked != null && mounted) {
        setState(() => _pickedPhoto = File(picked.path));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر اختيار الصورة. يمكنك إضافتها لاحقاً من تعديل الحساب.'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  Future<String?> _tryUploadPhoto() async {
    if (_pickedPhoto == null) return null;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    setState(() => _isUploadingPhoto = true);
    try {
      return await MediaUploadService.uploadFile(
        file: _pickedPhoto!,
        folder: 'users/$uid',
        kind: MediaKind.image,
        fileName: 'profile.jpg',
      );
    } catch (_) {
      // في حال عدم تفعيل Firebase Storage على خطة Spark نكمل التسجيل بدون تعطيل المستخدم
      return null;
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  String? _validatePhone(String? val) {
    final raw = (val ?? '').trim();
    if (_userType == 'merchant' && raw.isEmpty) {
      return 'رقم الهاتف إجباري للتجار (بدون رسالة تأكيد حالياً)';
    }
    if (raw.isEmpty) return null;
    final normalized = AppConstants.normalizePhoneToLocal(raw);
    if (!RegExp(r'^01[0-9]{9}$').hasMatch(normalized)) {
      return 'أدخل رقم هاتف مصري صحيح (11 رقم يبدأ بـ 01)';
    }
    return null;
  }

  Future<void> _submitProfile() async {
    if (!_formKey.currentState!.validate()) return;

    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);

    final uploadedPhotoUrl = await _tryUploadPhoto();
    if (!mounted) return;

    final error = await auth.completeRegistration(
      _nameController.text.trim(),
      _usernameController.text.trim(),
      _userType,
      phone: _phoneController.text.trim(),
      photoUrl: uploadedPhotoUrl,
      referralCode: _referralCodeController.text.trim().isNotEmpty
          ? _referralCodeController.text.trim()
          : null,
    );

    if (!mounted) return;

    if (error == null) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _SuccessDialog(),
      );
      if (!mounted) return;
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainScreen()),
        (route) => false,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isLoading =
        auth.status == AuthStatus.authenticating || _isUploadingPhoto;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMerchant = _userType == 'merchant';

    return Scaffold(
      appBar: AppBar(
        title: const Text('إعداد حسابك الجديد'),
        backgroundColor: const Color(0xFF5E35B1),
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            onPressed: isLoading
                ? null
                : () async {
                    await auth.logout();
                    if (!context.mounted) return;
                    Navigator.pushNamedAndRemoveUntil(
                        context, '/login', (_) => false);
                  },
            icon: const Icon(Icons.logout, color: Colors.white, size: 18),
            label: const Text('تغيير الحساب',
                style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── اختيار الصورة الشخصية (اختياري، بدون نسخ صورة جوجل/فيسبوك) ──
                Center(
                  child: Stack(
                    children: [
                      GestureDetector(
                        onTap: isLoading ? null : _pickPhoto,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF5E35B1)
                                .withValues(alpha: isDark ? 0.22 : 0.10),
                            border: Border.all(
                              color: const Color(0xFF5E35B1),
                              width: 2.5,
                            ),
                          ),
                          child: ClipOval(
                            child: _pickedPhoto != null
                                ? Image.file(_pickedPhoto!, fit: BoxFit.cover)
                                : const Icon(Icons.person_add_alt_1,
                                    size: 42, color: Color(0xFF5E35B1)),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: GestureDetector(
                          onTap: isLoading ? null : _pickPhoto,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Color(0xFF5E35B1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.camera_alt,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'اختر صورتك واسمك في سنهور أونلاين (اختيار الصورة اختياري)',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: isDark ? Colors.white70 : Colors.black54),
                ),
                const SizedBox(height: 22),

                // ── الاسم الكامل (يبدأ فارغاً) ──────────────────
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.name,
                  autofillHints: const [AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'الاسم الكامل',
                    hintText: 'اكتب الاسم الذي سيظهر للناس',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'الاسم مطلوب';
                    }
                    if (val.trim().length < 2) {
                      return 'أدخل اسماً لا يقل عن حرفين';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),

                // ── اسم المستخدم ────────────────────────────────
                TextFormField(
                  controller: _usernameController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.text,
                  autocorrect: false,
                  textDirection: TextDirection.ltr,
                  autofillHints: const [AutofillHints.newUsername],
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم (بالإنجليزي)',
                    prefixIcon: Icon(Icons.alternate_email),
                    hintText: 'مثال: ahmed_ali',
                    helperText: 'حروف إنجليزية وأرقام وشرطة سفلية فقط.',
                    border: OutlineInputBorder(),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'اسم المستخدم مطلوب';
                    }
                    final clean = val.trim();
                    if (clean.length < 4) {
                      return 'اسم المستخدم: 4 أحرف على الأقل';
                    }
                    if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(clean)) {
                      return 'حروف إنجليزية، أرقام، وشرطة سفلية فقط';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),

                // ── نوع الحساب ──────────────────────────────────
                const Text('نوع حسابي:',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                RadioGroup<String>(
                  groupValue: _userType,
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _userType = value);
                    }
                  },
                  child: Column(
                    children: [
                      RadioListTile<String>(
                        title: const Text('مستخدم / مشتري'),
                        subtitle: const Text(
                            'أتصفح المحلات والمنتجات (رقم الهاتف اختياري حالياً).'),
                        value: 'customer',
                      ),
                      RadioListTile<String>(
                        title: const Text('تاجر / صاحب محل'),
                        subtitle: const Text(
                            'أريد فتح محلي وعرض منتجاتي (رقم الهاتف إجباري للتواصل).'),
                        value: 'merchant',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── رقم الهاتف (اختياري للمستخدم، إجباري للتاجر، بدون OTP) ──
                TextFormField(
                  controller: _phoneController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'[0-9٠-٩\+\-\s]')),
                    LengthLimitingTextInputFormatter(15),
                  ],
                  validator: _validatePhone,
                  decoration: InputDecoration(
                    labelText: isMerchant
                        ? 'رقم الهاتف (إجباري للتجار)'
                        : 'رقم الهاتف (اختياري حالياً)',
                    hintText: '01xxxxxxxxx',
                    helperText: isMerchant
                        ? 'مطلوب للتجار بدون رسالة تأكيد حالياً.'
                        : 'يمكنك تركه فارغاً وإضافته لاحقاً من تعديل الحساب.',
                    prefixIcon: const Icon(Icons.phone_android),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),

                // ── كود الدعوة ──────────────────────────────────
                TextFormField(
                  controller: _referralCodeController,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'كود الدعوة (اختياري)',
                    hintText: 'مثال: SAN-AB12CD',
                    prefixIcon: Icon(Icons.card_giftcard_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 28),

                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5E35B1),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: isLoading ? null : _submitProfile,
                    child: isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('إنشاء الحساب والمتابعة',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SuccessDialog extends StatefulWidget {
  const _SuccessDialog();

  @override
  State<_SuccessDialog> createState() => _SuccessDialogState();
}

class _SuccessDialogState extends State<_SuccessDialog>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _scaleAnim = CurvedAnimation(parent: _ctrl, curve: Curves.elasticOut);
    _fadeAnim = CurvedAnimation(parent: _ctrl, curve: Curves.easeIn);
    _ctrl.forward();
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: FadeTransition(
        opacity: _fadeAnim,
        child: ScaleTransition(
          scale: _scaleAnim,
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 80,
                height: 80,
                decoration: const BoxDecoration(
                  color: Color(0xFF5E35B1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: Colors.white, size: 44),
              ),
              const SizedBox(height: 20),
              Text(
                'تم بنجاح! 🎉',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isDark
                        ? const Color(0xFFB39DDB)
                        : const Color(0xFF5E35B1)),
              ),
              const SizedBox(height: 8),
              const Text(
                'مرحباً بك في سنهور أونلاين',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 14),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
