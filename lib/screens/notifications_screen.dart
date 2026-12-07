// lib/screens/notifications_screen.dart
import '../utils/date_helper.dart';
// ✅ دعم قبول/رفض دعوات القوائم مباشرة من شاشة الإشعارات
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/worker_api_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/app_footer.dart';

import '../utils/app_theme.dart';
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _db = FirebaseFirestore.instance;
  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;
  StreamSubscription<QuerySnapshot>? _sub;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _listen() {
    final auth = context.read<AuthProvider>();
    final userId = auth.user?.id;

    if (userId == null || userId.isEmpty) {
      _isLoading = false;
      return;
    }

    _sub = _db
        .collection('notifications')
        .where('targetUserId', isEqualTo: userId)
        .orderBy('createdAt', descending: true)
        .limit(60)
        .snapshots()
        .listen(
      (snap) {
        if (!mounted) return;
        final all = snap.docs.map((d) {
          final data = Map<String, dynamic>.from(d.data());
          data['id'] = d.id;
          return data;
        }).toList();

        setState(() {
          _notifications = all;
          _isLoading = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _isLoading = false);
      },
    );
  }

  Future<void> _markAllRead() async {
    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null) return;

    final unread = _notifications.where((n) => n['isRead'] != true).toList();
    if (unread.isEmpty) return;

    setState(() {
      for (final n in unread) {
        n['isRead'] = true;
      }
    });

    for (int i = 0; i < unread.length; i += 490) {
      final chunk = unread.sublist(i, (i + 490).clamp(0, unread.length));
      final batch = _db.batch();
      for (final n in chunk) {
        final id = n['id'] as String?;
        if (id != null && id.isNotEmpty) {
          batch.update(_db.collection('notifications').doc(id), {
            'isRead': true,
          });
        }
      }
      await batch.commit();
    }
  }

  // ── قبول دعوة القائمة ────────────────────────────────────────────
  Future<void> _acceptInvite(Map<String, dynamic> notif) async {
    final data = notif['data'] as Map<String, dynamic>?;
    if (data == null) return;
    final collectionId = data['collectionId'] as String?;
    final inviterId = data['inviterId'] as String?;
    if (collectionId == null) return;

    final auth = context.read<AuthProvider>();
    final userId = auth.user?.id;
    if (userId == null) return;

    try {
      await _updateInviteStatus(collectionId, userId, inviterId, 'accepted');

      await _db.collection('notifications').doc(notif['id']).update({
        'isRead': true,
        'inviteStatus': 'accepted',
      });

      if (inviterId != null) {
        await _db.collection('notifications').add({
          'type': 'invite_accepted',
          'targetUserId': inviterId,
          'fromUserId': userId,
          'isRead': false,
          'data': {
            'route': 'collection:$collectionId',
            'collectionId': collectionId,
            'collectionName': (data['collectionName'] ?? '').toString(),
            'accepterName': auth.user?.name ?? 'مستخدم',
          },
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تمت إضافتك للقائمة بنجاح ✅'),
        backgroundColor: Colors.green,
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('حدث خطأ، حاول مرة أخرى'),
        backgroundColor: Colors.red,
      ));
    }
  }

  // ── رفض دعوة القائمة ────────────────────────────────────────────
  Future<void> _rejectInvite(Map<String, dynamic> notif) async {
    final data = notif['data'] as Map<String, dynamic>?;
    if (data == null) return;
    final collectionId = data['collectionId'] as String?;
    final inviterId = data['inviterId'] as String?;

    try {
      final userId = context.read<AuthProvider>().user?.id;
      await _updateInviteStatus(collectionId, userId, inviterId, 'rejected');

      await _db.collection('notifications').doc(notif['id']).update({
        'isRead': true,
        'inviteStatus': 'rejected',
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تم رفض الدعوة'),
        backgroundColor: Colors.grey,
        duration: Duration(seconds: 1),
      ));
    } catch (_) {}
  }

  Future<void> _updateInviteStatus(
    String? collectionId,
    String? userId,
    String? inviterId,
    String status,
  ) async {
    if (collectionId == null || userId == null) return;
    final snap = await _db
        .collection('collection_invites')
        .where('collectionId', isEqualTo: collectionId)
        .where('inviteeId', isEqualTo: userId)
        .where('status', isEqualTo: 'pending')
        .limit(20)
        .get();

    for (final d in snap.docs) {
      await WorkerApiService.acceptCollectionInvite(
        inviteId: d.id,
        accept: status == 'accepted',
      );
    }
  }

  // ── قبول/رفض دعوة الانضمام لفريق محل (shop_team_invite) ───────────
  Future<void> _respondShopTeamInvite(
      Map<String, dynamic> notif, bool accept) async {
    final rawData = notif['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final inviteId = (data['inviteId'] as String? ?? '').trim();
    if (inviteId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('بيانات الدعوة غير مكتملة'),
        backgroundColor: Colors.red,
      ));
      return;
    }

    try {
      await WorkerApiService.respondShopTeamInvite(
        inviteId: inviteId,
        accept: accept,
      );
      final notifId = notif['id'] as String?;
      if (notifId != null && notifId.isNotEmpty) {
        await _db.collection('notifications').doc(notifId).update({
          'isRead': true,
          'inviteStatus': accept ? 'accepted' : 'rejected',
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(accept
            ? '✅ تم قبول الدعوة والانضمام لفريق المحل بنجاح'
            : 'تم رفض دعوة الانضمام للفريق'),
        backgroundColor: accept ? Colors.green : Colors.grey,
      ));
    } on WorkerApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.message),
        backgroundColor: Colors.red,
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذّر تنفيذ الطلب، حاول مرة أخرى'),
        backgroundColor: Colors.red,
      ));
    }
  }

  // ── B4: توليد العنوان والنص من type و data للإشعارات المنظّمة ────────
  ({String title, String body}) _resolveNotificationCopy(
      Map<String, dynamic> n) {
    final storedTitle = (n['title'] as String? ?? '').trim();
    final storedBody = (n['body'] as String? ?? '').trim();
    if (storedTitle.isNotEmpty) {
      return (title: storedTitle, body: storedBody);
    }
    final type = (n['type'] as String? ?? 'general').trim();
    final rawData = n['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};

    switch (type) {
      case 'collection_invite':
        final inviter = (data['inviterName'] ?? 'أحد المستخدمين').toString();
        final colName = (data['collectionName'] ?? '').toString();
        return (
          title: 'دعوة لقائمة مشتريات 🛒',
          body: colName.isNotEmpty
              ? '$inviter يدعوك للانضمام لقائمة "$colName"'
              : '$inviter يدعوك للانضمام لقائمة مشتريات',
        );
      case 'invite_accepted':
        final accepter = (data['accepterName'] ?? 'مستخدم').toString();
        final colName = (data['collectionName'] ?? '').toString();
        return (
          title: '✅ $accepter قبل دعوتك',
          body: colName.isNotEmpty
              ? 'انضم لقائمة "$colName"'
              : 'تم الانضمام لقائمتك بنجاح',
        );
      case 'new_bid':
        final provider = (data['providerName'] ?? 'مقدم خدمة').toString();
        final price = (data['price'] ?? '').toString();
        return (
          title: '💰 عرض جديد على طلبك!',
          body: price.isNotEmpty
              ? '$provider قدّم عرضاً بـ $price جنيه'
              : '$provider قدّم عرضاً جديداً على طلبك',
        );
      case 'bid_accepted':
        return (
          title: '🎉 تم قبول عرضك!',
          body: 'صاحب الطلب وافق على عرضك. تحقق من معلومات التواصل.',
        );
      case 'new_review':
        final reviewer = (data['reviewerName'] ?? 'عميل').toString();
        final rating = (data['rating'] ?? '').toString();
        final target = (data['targetName'] ?? '').toString();
        final preview = (data['commentPreview'] ?? '').toString();
        final header = target.isNotEmpty
            ? '⭐ تقييم جديد على $target'
            : '⭐ تقييم جديد';
        final details = [
          if (rating.isNotEmpty) '$reviewer قيّم بـ $rating نجوم' else reviewer,
          if (preview.isNotEmpty) '"$preview"',
        ].join(' — ');
        return (title: header, body: details);
      case 'shop_team_invite':
        final shopName = (data['shopName'] ?? 'محل').toString();
        final role = data['role'] == 'partner' ? 'شريك' : 'عامل';
        return (
          title: 'دعوة للانضمام لفريق محل',
          body: 'تمت دعوتك للانضمام إلى "$shopName" بصلاحية $role',
        );
      default:
        return (title: 'إشعار', body: storedBody);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unreadCount = _notifications.where((n) => n['isRead'] != true).length;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0E0E1A) : const Color(0xFFF8F7FF),
      appBar: AppBar(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('الإشعارات',
                style: TextStyle(fontWeight: FontWeight.bold)),
            if (unreadCount > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$unreadCount',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ),
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        centerTitle: true,
        actions: [
          if (_notifications.isNotEmpty)
            TextButton(
              onPressed: _markAllRead,
              child: const Text('تحديد الكل',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primary))
          : _notifications.isEmpty
              ? _buildEmptyState()
              : ListView(
                  children: [
                    ..._buildGroupedNotifications(isDark),
                    const AppFooter(),
                  ],
                ),
    );
  }

  List<Widget> _buildGroupedNotifications(bool isDark) {
    final groups = <String, List<Map<String, dynamic>>>{};
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final weekAgo = today.subtract(const Duration(days: 7));

    for (final n in _notifications) {
      DateTime date = now;
      final createdAt = n['createdAt'];
      if (createdAt is Timestamp) date = createdAt.toDate();
      final d = DateTime(date.year, date.month, date.day);

      final String group;
      if (!d.isBefore(today)) {
        group = 'اليوم';
      } else if (!d.isBefore(yesterday)) {
        group = 'أمس';
      } else if (!d.isBefore(weekAgo)) {
        group = 'هذا الأسبوع';
      } else {
        group = 'أقدم';
      }
      groups.putIfAbsent(group, () => []).add(n);
    }

    const order = ['اليوم', 'أمس', 'هذا الأسبوع', 'أقدم'];
    final widgets = <Widget>[];
    for (final key in order) {
      final items = groups[key];
      if (items == null || items.isEmpty) continue;
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            key,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
              letterSpacing: 0.5,
            ),
          ),
        ),
      );
      widgets.addAll(items.map((n) => _buildNotifTile(n, isDark)));
    }
    return widgets;
  }

  Widget _buildNotifTile(Map<String, dynamic> n, bool isDark) {
    final copy = _resolveNotificationCopy(n);
    final title = copy.title;
    final body = copy.body;
    final isRead = n['isRead'] as bool? ?? false;
    final type = n['type'] as String? ?? 'general';
    final inviteStatus = n['inviteStatus'] as String?;
    final createdAt = n['createdAt'];

    DateTime? date;
    if (createdAt is Timestamp) date = createdAt.toDate();

    IconData icon;
    Color color;
    switch (type) {
      case 'collection_invite':
        icon = Icons.group_add;
        color = Colors.deepPurple;
        break;
      case 'shop_team_invite':
        icon = Icons.storefront_outlined;
        color = Colors.indigo;
        break;
      case 'invite_accepted':
        icon = Icons.check_circle;
        color = Colors.green;
        break;
      case 'offer':
      case 'new_offer':
        icon = Icons.local_offer;
        color = Colors.orange;
        break;
      case 'system':
      case 'subscription':
      case 'admin_broadcast':
        icon = Icons.info;
        color = Colors.blue;
        break;
      case 'price_drop':
        icon = Icons.trending_down;
        color = Colors.red;
        break;
      case 'new_bid':
      case 'bid_received':
      case 'bid_accepted':
        icon = Icons.handyman;
        color = Colors.teal;
        break;
      case 'complaint_reply':
        icon = Icons.support_agent;
        color = Colors.indigo;
        break;
      default:
        icon = Icons.notifications;
        color = AppTheme.primary;
    }

    final isPendingCollectionInvite =
        type == 'collection_invite' && inviteStatus == null;
    final isPendingTeamInvite =
        type == 'shop_team_invite' && inviteStatus == null;
    final isActionableInvite =
        isPendingCollectionInvite || isPendingTeamInvite;

    return Container(
      color: isRead
          ? Colors.transparent
          : (isDark ? const Color(0xFF1E1040) : const Color(0xFFF0EEFF)),
      child: Column(
        children: [
          ListTile(
            onTap: () => _onNotificationTap(n),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            title: Text(title,
                style: TextStyle(
                    fontWeight: isRead ? FontWeight.normal : FontWeight.bold,
                    fontSize: 14)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(body,
                      style: TextStyle(
                          color:
                              isDark ? Colors.grey[400] : Colors.grey[600],
                          fontSize: 12,
                          height: 1.4),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ],
                if (date != null) ...[
                  const SizedBox(height: 3),
                  Text(_formatDate(date),
                      style:
                          TextStyle(color: Colors.grey[500], fontSize: 11)),
                ],
              ],
            ),
            trailing: !isRead
                ? Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                        color: AppTheme.primary, shape: BoxShape.circle),
                  )
                : null,
          ),

          if (isActionableInvite)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => isPendingTeamInvite
                        ? _respondShopTeamInvite(n, false)
                        : _rejectInvite(n),
                    icon: const Icon(Icons.close, size: 16),
                    label:
                        const Text('رفض', style: TextStyle(fontSize: 13)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => isPendingTeamInvite
                        ? _respondShopTeamInvite(n, true)
                        : _acceptInvite(n),
                    icon: const Icon(Icons.check, size: 16),
                    label:
                        const Text('قبول', style: TextStyle(fontSize: 13)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ]),
            ),

          if ((type == 'collection_invite' || type == 'shop_team_invite') &&
              inviteStatus != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 16, 10),
              child: Row(children: [
                Icon(
                  inviteStatus == 'accepted'
                      ? Icons.check_circle
                      : Icons.cancel,
                  size: 14,
                  color: inviteStatus == 'accepted'
                      ? Colors.green
                      : Colors.grey,
                ),
                const SizedBox(width: 6),
                Text(
                  inviteStatus == 'accepted'
                      ? 'قبلت هذه الدعوة'
                      : 'رفضت هذه الدعوة',
                  style: TextStyle(
                    fontSize: 12,
                    color: inviteStatus == 'accepted'
                        ? Colors.green
                        : Colors.grey,
                  ),
                ),
              ]),
            ),

          Divider(
              height: 1,
              indent: 72,
              color: Colors.grey.withValues(alpha: 0.2)),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.notifications_none, size: 80, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text('لا توجد إشعارات حالياً',
              style: TextStyle(color: Colors.grey[500], fontSize: 16)),
          const SizedBox(height: 8),
          Text('ستصل إشعاراتك هنا عند وجودها',
              style: TextStyle(color: Colors.grey[400], fontSize: 13)),
        ],
      ),
    );
  }

  // ✅ توحيد معالجة التوجيه عند النقر على الإشعارات بكافة أنواعها ومساراتها
  Future<void> _onNotificationTap(Map<String, dynamic> n) async {
    final notifId = n['id'] as String?;
    final isRead = n['isRead'] == true;
    if (!isRead && notifId != null && notifId.isNotEmpty) {
      setState(() {
        n['isRead'] = true;
      });
      try {
        await _db
            .collection('notifications')
            .doc(notifId)
            .update({'isRead': true});
      } catch (_) {}
    }

    if (!mounted) {
      return;
    }
    final rawData = n['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final type = (n['type'] as String? ?? '').trim();
    final route = (data['route'] as String? ?? '').trim();

    if (route.startsWith('collection:') ||
        route.startsWith('collection_detail:')) {
      final colId = route.split(':').last.trim();
      if (colId.isNotEmpty) {
        Navigator.pushNamed(context, '/collection/$colId');
        return;
      }
    }
    if (type == 'collection_invite' ||
        type == 'invite_accepted' ||
        route == 'collection_detail') {
      final colId = (data['collectionId'] as String? ?? '').trim();
      if (colId.isNotEmpty) {
        Navigator.pushNamed(context, '/collection/$colId');
      } else {
        Navigator.pushNamed(context, '/favorites');
      }
      return;
    }
    if (type == 'complaint_reply' ||
        route == 'my_complaints' ||
        route == 'user_complaints') {
      Navigator.pushNamed(context, '/my_complaints');
      return;
    }
    if (route == 'merchant' || type == 'subscription') {
      Navigator.pushNamed(context, '/merchant');
      return;
    }
    if (route == 'job_ads' || type == 'job_ad') {
      Navigator.pushNamed(context, '/job_ads');
      return;
    }
    if (route == 'service_requests' ||
        route.startsWith('service_request:') ||
        type == 'new_bid' ||
        type == 'bid_received' ||
        type == 'bid_accepted') {
      final reqId = (data['requestId'] as String? ??
              (route.startsWith('service_request:')
                  ? route.substring('service_request:'.length)
                  : ''))
          .trim();
      if (type == 'new_bid' || type == 'bid_received') {
        Navigator.pushNamed(context, '/my_service_history');
      } else if (reqId.isNotEmpty) {
        Navigator.pushNamed(context, '/service_request/$reqId');
      } else {
        Navigator.pushNamed(context, '/service_requests');
      }
      return;
    }

    final shopId = (data['shopId'] as String? ?? '').trim();
    if (route.startsWith('shop:') ||
        route.startsWith('shop_details:') ||
        route == 'shop_details' ||
        shopId.isNotEmpty) {
      final targetShopId = shopId.isNotEmpty
          ? shopId
          : (route.contains(':') ? route.split(':').last.trim() : '');
      if (targetShopId.isNotEmpty) {
        Navigator.pushNamed(context, '/shop/$targetShopId');
        return;
      }
    }

    final offerId = (data['offerId'] as String? ?? '').trim();
    if (route.startsWith('offer:') ||
        route.startsWith('offer_details:') ||
        route == 'offer_details' ||
        type == 'new_offer' ||
        type == 'offer' ||
        offerId.isNotEmpty) {
      final targetOfferId = offerId.isNotEmpty
          ? offerId
          : (route.contains(':') ? route.split(':').last.trim() : '');
      if (targetOfferId.isNotEmpty) {
        Navigator.pushNamed(context, '/offer/$targetOfferId');
      } else {
        Navigator.pushNamed(context, '/offers');
      }
      return;
    }

    final productId = (data['productId'] as String? ?? '').trim();
    if (route.startsWith('product:') ||
        route.startsWith('product_details:') ||
        route == 'product_details' ||
        type == 'price_drop' ||
        productId.isNotEmpty) {
      final targetProdId = productId.isNotEmpty
          ? productId
          : (route.contains(':') ? route.split(':').last.trim() : '');
      if (targetProdId.isNotEmpty) {
        Navigator.pushNamed(context, '/product/$targetProdId');
      } else {
        Navigator.pushNamed(context, '/offers');
      }
      return;
    }
  }

  String _formatDate(DateTime d) {
    final now = DateTime.now();
    final diff = now.difference(d);
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inHours < 1) return 'منذ ${diff.inMinutes} دقيقة';
    if (diff.inDays < 1) return 'منذ ${diff.inHours} ساعة';
    if (diff.inDays < 7) return 'منذ ${diff.inDays} يوم';
    return DateHelper.stamp(d);
  }
}
