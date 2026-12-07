// lib/screens/login_screen.dart
// ✅ تسجيل الدخول وإنشاء الحساب حصرياً عبر Google و Facebook (مع خيار التصفح كزائر)
// ✅ لا يتم أخذ الاسم أو الصورة من جوجل/فيسبوك — المستخدم يدخلهما بنفسه في CompleteProfileScreen
import 'package:material_ui/material_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:sanhour_online/providers/auth_provider.dart';
import '../services/analytics_service.dart';

import '../utils/app_theme.dart';
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  Future<void> _signInWithSocial({required bool isGoogle}) async {
    final auth = context.read<AuthProvider>();
    final error = isGoogle
        ? await auth.signInWithGoogle()
        : await auth.signInWithFacebook();

    if (!mounted) return;

    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: Colors.red[700],
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (auth.needsProfileSetup) {
      Navigator.pushReplacementNamed(context, '/complete_profile');
      return;
    }

    final userType = auth.user?.userType ?? 'customer';
    AnalyticsService().logUserLogin(userType);
    AnalyticsService()
        .setUserProperties(userType: userType, userId: auth.user?.id);
    Navigator.pushReplacementNamed(context, '/home');
  }

  Future<void> _loginAsGuest(AuthProvider auth) async {
    await auth.loginAsGuest();
    if (!mounted) return;
    AnalyticsService().logUserLogin('guest');
    Navigator.pushReplacementNamed(context, '/home');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [AppTheme.primaryDark, AppTheme.primary],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ── هيدر ──────────────────────────────────────
              Expanded(
                flex: 2,
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 92,
                          height: 92,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.22),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.asset(
                              'assets/images/app_icon.png',
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.white.withValues(alpha: 0.15),
                                child: const Icon(Icons.storefront,
                                    size: 50, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'سنهور أونلاين',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'سجّل دخولك أو أنشئ حسابك بجوجل أو فيسبوك',
                          style: TextStyle(fontSize: 13.5, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // ── بطاقة تسجيل الدخول / إنشاء الحساب ─────────
              Expanded(
                flex: 3,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: Consumer<AuthProvider>(
                    builder: (context, auth, _) {
                      final isLoading =
                          auth.status == AuthStatus.authenticating;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'تسجيل الدخول أو إنشاء حساب',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'اختر طريقة الدخول المفضلة لديك للمتابعة',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark ? Colors.white60 : Colors.grey[600],
                              ),
                            ),
                            const SizedBox(height: 24),

                            // ── زر جوجل ───────────────────────────────
                            SizedBox(
                              height: 54,
                              child: ElevatedButton.icon(
                                onPressed: isLoading
                                    ? null
                                    : () => _signInWithSocial(isGoogle: true),
                                icon: isLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const FaIcon(
                                        FontAwesomeIcons.google,
                                        size: 20,
                                        color: Color(0xFFDB4437),
                                      ),
                                label: const Text(
                                  'المتابعة باستخدام جوجل',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark
                                      ? const Color(0xFF1F1D32)
                                      : Colors.white,
                                  foregroundColor: isDark
                                      ? Colors.white
                                      : const Color(0xFF1F1F1F),
                                  elevation: 1,
                                  side: BorderSide(
                                    color: isDark
                                        ? Colors.white24
                                        : Colors.grey.shade300,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // ── زر فيسبوك ─────────────────────────────
                            SizedBox(
                              height: 54,
                              child: ElevatedButton.icon(
                                onPressed: isLoading
                                    ? null
                                    : () => _signInWithSocial(isGoogle: false),
                                icon: const FaIcon(
                                  FontAwesomeIcons.facebook,
                                  size: 21,
                                  color: Colors.white,
                                ),
                                label: const Text(
                                  'المتابعة باستخدام فيسبوك',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1877F2),
                                  foregroundColor: Colors.white,
                                  elevation: 1,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),

                            // ── ملاحظة الخصوصية ───────────────────────
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppTheme.primary
                                    .withValues(alpha: isDark ? 0.16 : 0.07),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.privacy_tip_outlined,
                                      size: 18, color: AppTheme.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'للحسابات الجديدة: ستختار اسمك وصورتك بنفسك بعد التسجيل بدون أخذها من جوجل أو فيسبوك، ويمكنك ربطهما معاً لاحقاً من إعدادات الحساب.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.5,
                                        color: isDark
                                            ? Colors.white70
                                            : Colors.black87,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),

                            const Row(
                              children: [
                                Expanded(child: Divider()),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 12),
                                  child: Text('أو',
                                      style: TextStyle(color: Colors.grey)),
                                ),
                                Expanded(child: Divider()),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // ── زر الدخول كزائر ───────────────────────
                            SizedBox(
                              height: 50,
                              child: OutlinedButton.icon(
                                onPressed: isLoading
                                    ? null
                                    : () => _loginAsGuest(auth),
                                icon: const Icon(Icons.person_outline),
                                label: const Text(
                                  'تصفح كزائر',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: isDark
                                      ? const Color(0xFFD6BCFA)
                                      : AppTheme.primary,
                                  side: BorderSide(
                                      color: isDark
                                          ? const Color(0xFF9F7AEA)
                                          : AppTheme.primary,
                                      width: 1.5),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
