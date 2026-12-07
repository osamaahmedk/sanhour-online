// lib/screens/review_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:sanhour_online/models/review_model.dart';
import 'package:sanhour_online/providers/auth_provider.dart' as app_auth;
import 'package:sanhour_online/services/api_service.dart';

import '../utils/app_theme.dart';
class ReviewScreen extends StatefulWidget {
  final String itemId;
  final String itemType;
  final String itemName;

  const ReviewScreen({
    super.key,
    required this.itemId,
    required this.itemType,
    required this.itemName,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  double _rating = 0;
  final TextEditingController _reviewController = TextEditingController();
  bool _isSubmitting = false;

  late Future<List<Review>> _reviewsFuture;

  @override
  void initState() {
    super.initState();
    _reviewsFuture = ApiService.getReviews(widget.itemId);
  }

  void _refreshReviews() {
    setState(() {
      _reviewsFuture = ApiService.getReviews(widget.itemId);
    });
  }

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _submitReview() async {
    final authProvider =
        Provider.of<app_auth.AuthProvider>(context, listen: false);

    if (!authProvider.isLoggedIn || authProvider.isGuest) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب تسجيل الدخول لإضافة تقييم')),
      );
      return;
    }

    final currentUser = authProvider.user;
    if (currentUser == null) return;

    if (_rating == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى اختيار عدد النجوم ⭐')),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);

    try {
      final newReview = Review(
        id: '',
        targetId: widget.itemId,
        targetType: widget.itemType,
        userId: currentUser.id,
        userName: currentUser.name,
        userImage: currentUser.profileImageUrl ?? '',
        rating: _rating.round(),
        comment: _reviewController.text.trim(),
        createdAt: DateTime.now(),
        reply: null,
        repliedAt: null,
      );

      await ApiService.addReview(newReview);

      if (!mounted) return;

      setState(() {
        _rating = 0;
        _reviewController.clear();
        _isSubmitting = false;
      });

      _refreshReviews();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم إرسال تقييمك بنجاح! شكراً لك.'),
          backgroundColor: AppTheme.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('حدث خطأ، يُرجى المحاولة مرة أخرى'),
            backgroundColor: Colors.red),
      );
      setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<app_auth.AuthProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (authProvider.isGuest) {
      return Scaffold(
        appBar: AppBar(title: const Text('إضافة تقييم')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 80, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('يجب تسجيل الدخول للتقييم',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () =>
                    Navigator.pushReplacementNamed(context, '/login'),
                child: const Text('تسجيل الدخول'),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: Text('تقييم ${widget.itemName}'),
          backgroundColor: AppTheme.primary,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildAddReviewSection(context, isDark),
              const SizedBox(height: 30),
              const Divider(thickness: 2),
              const SizedBox(height: 10),
              const Text(
                'آراء العملاء',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 15),
              _buildReviewsList(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddReviewSection(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E2E) : Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: isDark ? Colors.white12 : Colors.grey.shade200),
          ),
          child: const Column(
            children: [
              Text('كيف كانت تجربتك؟',
                  style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: RatingBar.builder(
            initialRating: _rating,
            minRating: 1,
            direction: Axis.horizontal,
            allowHalfRating: false,
            itemCount: 5,
            itemSize: 45,
            unratedColor: Colors.amber.withValues(alpha: 0.2),
            itemPadding: const EdgeInsets.symmetric(horizontal: 4.0),
            itemBuilder: (context, _) =>
                const Icon(Icons.star, color: Colors.amber),
            onRatingUpdate: (rating) => setState(() => _rating = rating),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _rating > 0 ? '${_rating.round()} من 5' : 'اضغط للتقييم',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _reviewController,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'اكتب رأيك هنا (اختياري)...',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
            labelText: 'تفاصيل التجربة',
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 50,
          child: ElevatedButton(
            onPressed: _isSubmitting ? null : _submitReview,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    height: 24,
                    width: 24,
                    child: CircularProgressIndicator(color: Colors.white))
                : const Text('نشر التقييم',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewsList(bool isDark) {
    return FutureBuilder<List<Review>>(
      future: _reviewsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
              child: Text('حدث خطأ في تحميل التقييمات: ${snapshot.error}'));
        }

        final reviews = snapshot.data;

        if (reviews == null || reviews.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20.0),
              child: Text('لا توجد تقييمات حتى الآن. كن أول من يقيم!',
                  style: TextStyle(color: Colors.grey)),
            ),
          );
        }

        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: reviews.length,
          itemBuilder: (context, index) {
            return _buildReviewItem(reviews[index], isDark);
          },
        );
      },
    );
  }

  Widget _buildReviewItem(Review review, bool isDark) {
    final userImage = review.userImage;
    final reply = review.reply;
    final repliedAt = review.repliedAt;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      isDark ? Colors.white12 : Colors.grey[200],
                  backgroundImage: (userImage != null && userImage.isNotEmpty)
                      ? NetworkImage(userImage)
                      : null,
                  child: (userImage == null || userImage.isEmpty)
                      ? const Icon(Icons.person, color: Colors.grey)
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(review.userName ?? 'مستخدم',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        DateFormat('dd/MM/yyyy').format(review.createdAt),
                        style:
                            const TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.star, size: 14, color: Colors.amber),
                      const SizedBox(width: 4),
                      Text('${review.rating}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            if (review.comment.isNotEmpty)
              Text(review.comment,
                  style: const TextStyle(fontSize: 14, height: 1.4)),

            if (reply != null && reply.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.store,
                            size: 16, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        const Text('رد البائع',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: AppTheme.primary)),
                        const Spacer(),
                        if (repliedAt != null)
                          Text(
                            DateFormat('dd/MM').format(repliedAt),
                            style: const TextStyle(
                                fontSize: 10, color: Colors.grey),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(reply,
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white70 : Colors.black87)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
