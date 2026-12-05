// lib/widgets/tactile_button.dart
// ✅ زر تفاعلي ملموس: AnimatedScale + معالجة onTapCancel لمنع تعليق التصغير + HapticFeedback
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

enum TactileHaptic { none, light, selection, medium }

class TactileButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final TactileHaptic haptic;

  const TactileButton({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.duration = const Duration(milliseconds: 110),
    this.haptic = TactileHaptic.light,
  });

  @override
  State<TactileButton> createState() => _TactileButtonState();
}

class _TactileButtonState extends State<TactileButton> {
  bool _pressed = false;

  void _triggerHaptic() {
    if (kIsWeb) return;
    switch (widget.haptic) {
      case TactileHaptic.light:
        HapticFeedback.lightImpact();
        break;
      case TactileHaptic.selection:
        HapticFeedback.selectionClick();
        break;
      case TactileHaptic.medium:
        HapticFeedback.mediumImpact();
        break;
      case TactileHaptic.none:
        break;
    }
  }

  void _setPressed(bool value) {
    if (_pressed != value && mounted) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null ? (_) => _setPressed(true) : null,
      onTapUp: widget.onTap != null ? (_) => _setPressed(false) : null,
      // ✅ معالجة onTapCancel حتى لا يظل الزر مصغّراً لو سحب المستخدم إصبعه خارجاً
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              _triggerHaptic();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              if (!kIsWeb) HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
