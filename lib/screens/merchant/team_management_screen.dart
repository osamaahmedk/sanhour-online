// lib/screens/merchant/team_management_screen.dart
// ✅ إدارة أعضاء الفريق والدعوات المعلقة عبر Cloudflare Worker (manageShopTeam)
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import '../../models/shop.dart';
import '../../services/worker_api_service.dart';
import '../../utils/constants.dart';
import '../../utils/logger.dart';

class TeamManagementScreen extends StatefulWidget {
  final Shop shop;
  const TeamManagementScreen({super.key, required this.shop});

  @override
  State<TeamManagementScreen> createState() => _TeamManagementScreenState();
}

class _TeamManagementScreenState extends State<TeamManagementScreen> {
  List<Map<String, dynamic>> _teamMembers = [];
  List<Map<String, dynamic>> _pendingInvites = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTeam();
  }

  Future<void> _loadTeam() async {
    setState(() => _isLoading = true);
    try {
      final data = await WorkerApiService.manageShopTeam({
        'shopId': widget.shop.id,
        'action': 'list',
      });
      final rawMembers =
          (data['members'] is List) ? data['members'] as List : [];

      final invites = <Map<String, dynamic>>[];
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentUid != null && currentUid.isNotEmpty) {
        try {
          final invSnap = await FirebaseFirestore.instance
              .collection('shop_team_invites')
              .where('shopId', isEqualTo: widget.shop.id)
              .where('inviterId', isEqualTo: currentUid)
              .where('status', isEqualTo: 'pending')
              .get();
          for (final doc in invSnap.docs) {
            final map = Map<String, dynamic>.from(doc.data());
            map['id'] = doc.id;
            invites.add(map);
          }
        } catch (e) {
          AppLogger.error('loadPendingInvites error', e);
        }
      }

      if (mounted) {
        setState(() {
          _teamMembers = rawMembers
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
          _pendingInvites = invites;
          _isLoading = false;
        });
      }
    } catch (e) {
      AppLogger.error('loadTeam error', e);
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addMember(String phone, String role) async {
    try {
      final candidates = AppConstants.phoneLookupCandidates(phone);
      if (candidates.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('أدخل رقم هاتف مصري صحيح'),
            backgroundColor: Colors.red));
        return;
      }

      await WorkerApiService.manageShopTeam({
        'shopId': widget.shop.id,
        'action': 'add',
        'phone': phone.trim(),
        'role': role,
      });

      if (!mounted) return;
      final roleLabel = role == 'partner' ? 'شريك' : 'عامل';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '📩 تم إرسال دعوة للعضو ($roleLabel) — بانتظار موافقته من الإشعارات'),
          backgroundColor: Colors.green));
      await _loadTeam();
    } on WorkerApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('حدث خطأ، حاول مجدداً'),
          backgroundColor: Colors.red));
    }
  }

  Future<void> _cancelInvite(String inviteId) async {
    try {
      await FirebaseFirestore.instance
          .collection('shop_team_invites')
          .doc(inviteId)
          .delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تم إلغاء الدعوة المعلقة'),
        backgroundColor: Colors.orange,
      ));
      await _loadTeam();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تعذّر إلغاء الدعوة، حاول مجدداً'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Future<void> _removeMember(String userId) async {
    try {
      await WorkerApiService.manageShopTeam({
        'shopId': widget.shop.id,
        'action': 'remove',
        'userId': userId,
      });
    } on WorkerApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red));
      return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تعذّرت إزالة العضو، حاول مجدداً'),
          backgroundColor: Colors.red));
      return;
    }
    if (!mounted) return;
    await _loadTeam();
  }

  void _showAddDialog() {
    final phoneCtrl = TextEditingController();
    String selectedRole = 'worker';

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
                title: const Text('دعوة عضو للفريق'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'رقم هاتف العضو',
                      hintText: '01xxxxxxxxx',
                      prefixIcon: Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Align(
                      alignment: Alignment.centerRight,
                      child: Text('الصلاحية:',
                          style: TextStyle(fontWeight: FontWeight.bold))),
                  const SizedBox(height: 8),
                  RadioGroup<String>(
                    groupValue: selectedRole,
                    onChanged: (v) {
                      if (v != null) setS(() => selectedRole = v);
                    },
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<String>(
                          title: Text('عامل (Worker)'),
                          subtitle: Text('إضافة وتعديل المنتجات والعروض فقط'),
                          value: 'worker',
                          activeColor: Color(0xFF5E35B1),
                        ),
                        RadioListTile<String>(
                          title: Text('شريك (Partner)'),
                          subtitle:
                              Text('صلاحيات كاملة ما عدا الاشتراك والفريق'),
                          value: 'partner',
                          activeColor: Color(0xFF5E35B1),
                        ),
                      ],
                    ),
                  ),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('إلغاء')),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5E35B1),
                        foregroundColor: Colors.white),
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (phoneCtrl.text.trim().isNotEmpty) {
                        _addMember(phoneCtrl.text.trim(), selectedRole);
                      }
                    },
                    child: const Text('إرسال دعوة'),
                  ),
                ],
              )),
    ).whenComplete(() => phoneCtrl.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final isEmptyAll = _teamMembers.isEmpty && _pendingInvites.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('فريق العمل'),
        backgroundColor: const Color(0xFF5E35B1),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_outlined),
            tooltip: 'دعوة عضو',
            onPressed: _showAddDialog,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadTeam,
              child: isEmptyAll
                  ? _buildEmpty()
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (_pendingInvites.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text(
                              'دعوات معلقة بانتظار الموافقة',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.orange,
                              ),
                            ),
                          ),
                          ..._pendingInvites.map(_buildPendingInviteCard),
                          const SizedBox(height: 16),
                        ],
                        if (_teamMembers.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text(
                              'أعضاء الفريق الحاليون',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          ..._teamMembers.map(_buildMemberCard),
                        ],
                      ],
                    ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF5E35B1),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add),
        label: const Text('دعوة عضو'),
        onPressed: _showAddDialog,
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.group_outlined, size: 80, color: Colors.grey[300]),
        const SizedBox(height: 16),
        const Text('لا يوجد أعضاء في الفريق',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text('ادعُ شريكاً أو عاملاً للمساعدة في إدارة المتجر',
            style: TextStyle(color: Colors.grey[500])),
      ]),
    );
  }

  Widget _buildPendingInviteCard(Map<String, dynamic> invite) {
    final role = invite['role'] as String? ?? 'worker';
    final isPartner = role == 'partner';
    final inviteeName = (invite['inviteeName'] as String? ?? '').trim();
    final inviteePhone = (invite['inviteePhone'] as String? ?? '').trim();
    final displayTitle = inviteeName.isNotEmpty
        ? inviteeName
        : (inviteePhone.isNotEmpty ? inviteePhone : 'عضو مدعو');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.orange.withValues(alpha: 0.4)),
      ),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: Colors.orange.withValues(alpha: 0.12),
          child: const Icon(Icons.hourglass_top_rounded, color: Colors.orange),
        ),
        title: Text(displayTitle,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (inviteePhone.isNotEmpty && inviteeName.isNotEmpty)
              Text(inviteePhone, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              isPartner
                  ? '🤝 دعوة شريك — بانتظار قبول العضو'
                  : '👷 دعوة عامل — بانتظار قبول العضو',
              style: TextStyle(
                color: Colors.orange[800],
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        trailing: TextButton.icon(
          onPressed: () => _cancelInvite(invite['id'].toString()),
          icon: const Icon(Icons.close, size: 16, color: Colors.red),
          label: const Text('إلغاء', style: TextStyle(color: Colors.red)),
        ),
      ),
    );
  }

  Widget _buildMemberCard(Map<String, dynamic> member) {
    final role = member['shopRole'] as String? ?? 'worker';
    final isPartner = role == 'partner';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: isPartner
              ? const Color(0xFF5E35B1).withValues(alpha: 0.1)
              : Colors.orange.withValues(alpha: 0.1),
          child: Icon(
            isPartner ? Icons.supervisor_account : Icons.person,
            color: isPartner ? const Color(0xFF5E35B1) : Colors.orange,
          ),
        ),
        title: Text(member['name'] ?? 'مستخدم',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(member['phone'] ?? '', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: isPartner
                  ? const Color(0xFF5E35B1).withValues(alpha: 0.1)
                  : Colors.orange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              isPartner
                  ? '🤝 شريك — صلاحيات كاملة'
                  : '👷 عامل — منتجات وعروض فقط',
              style: TextStyle(
                color:
                    isPartner ? const Color(0xFF5E35B1) : Colors.orange[800],
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ]),
        trailing: IconButton(
          icon: const Icon(Icons.person_remove_outlined, color: Colors.red),
          onPressed: () => _confirmRemove(member),
        ),
      ),
    );
  }

  void _confirmRemove(Map<String, dynamic> member) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('إزالة العضو'),
        content: Text('هل تريد إزالة ${member['name']} من الفريق؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(context);
              _removeMember(member['id']);
            },
            child: const Text('إزالة'),
          ),
        ],
      ),
    );
  }
}
