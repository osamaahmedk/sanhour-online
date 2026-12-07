// lib/widgets/shake_to_report_wrapper.dart
// ✅ ميزة «هزّ الموبايل للإبلاغ عن مشكلة» بـ sensors_plus (accelerometerEventStream لدعم كل أجهزة أندرويد)
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../screens/report_problem_screen.dart';

import '../utils/app_theme.dart';
class ShakeToReportWrapper extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const ShakeToReportWrapper({
    super.key,
    required this.child,
    this.enabled = true,
  });

  @override
  State<ShakeToReportWrapper> createState() => _ShakeToReportWrapperState();
}

class _ShakeToReportWrapperState extends State<ShakeToReportWrapper> {
  static const double _shakeThresholdG = 2.7;
  static const Duration _cooldown = Duration(seconds: 2);

  StreamSubscription<AccelerometerEvent>? _sub;
  DateTime _lastShake = DateTime.fromMillisecondsSinceEpoch(0);
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    if (widget.enabled && !kIsWeb) {
      _startListening();
    }
  }

  void _startListening() {
    try {
      _sub = accelerometerEventStream(
        samplingPeriod: SensorInterval.uiInterval,
      ).listen(
        _onAccelerometerEvent,
        onError: (_) {
          // بعض الأجهزة أو المحاكيات لا تحتوي على حساس تسارع
        },
        cancelOnError: false,
      );
    } catch (_) {}
  }

  void _onAccelerometerEvent(AccelerometerEvent event) {
    if (!mounted || _dialogOpen) return;
    final gForce = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        ) /
        9.80665;

    if (gForce < _shakeThresholdG) return;

    final now = DateTime.now();
    if (now.difference(_lastShake) < _cooldown) return;
    _lastShake = now;

    _promptReportProblem();
  }

  Future<void> _promptReportProblem() async {
    if (!mounted || _dialogOpen) return;
    _dialogOpen = true;
    HapticFeedback.mediumImpact();

    try {
      final shouldOpen = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.vibration, color: AppTheme.primary),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'واجهت مشكلة؟',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: const Text(
            'هززت الموبايل — هل تريد فتح شاشة الإبلاغ عن مشكلة أو إرسال اقتراح لفريق سنهور أونلاين؟',
            style: TextStyle(height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.support_agent, size: 18),
              label: const Text('إبلاغ الآن'),
            ),
          ],
        ),
      );

      if (shouldOpen == true && mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ReportProblemScreen()),
        );
      }
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
