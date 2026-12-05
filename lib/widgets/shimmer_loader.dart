// lib/widgets/shimmer_loader.dart
// ✅ ترقية الشيمر: دعم كامل للوضع الليلي + RepaintBoundary + AppSkeletonizer التلقائي
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// غلاف Skeletonizer موحّد يحوّل أي واجهة إلى Skeleton تلقائياً مع انتقال ناعم
class AppSkeletonizer extends StatelessWidget {
  final bool enabled;
  final Widget child;
  final bool ignoreContainers;

  const AppSkeletonizer({
    super.key,
    required this.enabled,
    required this.child,
    this.ignoreContainers = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Skeletonizer(
      enabled: enabled,
      enableSwitchAnimation: true,
      ignoreContainers: ignoreContainers,
      effect: ShimmerEffect(
        baseColor: isDark ? const Color(0xFF2B2742) : const Color(0xFFE8E6F2),
        highlightColor:
            isDark ? const Color(0xFF3C375A) : const Color(0xFFF6F5FC),
        duration: const Duration(milliseconds: 1100),
      ),
      child: child,
    );
  }
}

class ShimmerLoader extends StatefulWidget {
  final double width;
  final double height;
  final double borderRadius;

  const ShimmerLoader({
    super.key,
    this.width = double.infinity,
    this.height = 16,
    this.borderRadius = 8,
  });

  const ShimmerLoader.card({super.key})
      : width = double.infinity,
        height = 120,
        borderRadius = 12;

  const ShimmerLoader.avatar({super.key})
      : width = 50,
        height = 50,
        borderRadius = 25;

  @override
  State<ShimmerLoader> createState() => _ShimmerLoaderState();
}

class _ShimmerLoaderState extends State<ShimmerLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
    _anim = Tween<double>(begin: -2, end: 2).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF2A2640) : const Color(0xFFE8E6F2);
    final highlight =
        isDark ? const Color(0xFF3B3658) : const Color(0xFFF7F6FC);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, __) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(_anim.value - 1, 0),
              end: Alignment(_anim.value + 1, 0),
              colors: [base, highlight, base],
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget جاهز لبطاقة محل/منتج أثناء التحميل — متوافق مع الوضعين النهاري والليلي
class ShopCardShimmer extends StatelessWidget {
  const ShopCardShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black26 : Colors.black12,
            blurRadius: 4,
          ),
        ],
      ),
      child: const Row(children: [
        ShimmerLoader.avatar(),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerLoader(height: 14, width: 140),
              SizedBox(height: 8),
              ShimmerLoader(height: 12, width: 200),
              SizedBox(height: 6),
              ShimmerLoader(height: 10, width: 90),
            ],
          ),
        ),
      ]),
    );
  }
}

class ShimmerList extends StatelessWidget {
  final int count;
  const ShimmerList({super.key, this.count = 4});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: count,
      itemBuilder: (_, __) => const ShopCardShimmer(),
    );
  }
}
