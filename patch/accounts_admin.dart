import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/auth_epoch.dart';
import '../services/sync_reason_ar.dart';
import '../state.dart';
import '../data/cloud_sync.dart';
import '../data/firebase_backend.dart';
import '../services/users_role_audit.dart';
import '../widgets/glass.dart';
import '../widgets/private_mirror_gate.dart';
import '../widgets/delete_impact.dart';
import '../services/teacher_account_visibility.dart';
import '../services/net_status.dart' show isOnlineNow;
import '../services/firestore_paging.dart';

/// إدارة الحسابات والأدوار (للمدير فقط):
/// عرض كل حسابات Firestore، ترقية الأدوار، وربط المساعدين بالمدرّسين.
/// كل التعديلات تتكتب مباشرة في قاعدة البيانات الحقيقية.
class AccountsAdminScreen extends StatefulWidget {
  const AccountsAdminScreen({super.key});
  @override
  State<AccountsAdminScreen> createState() => _AccountsAdminScreenState();
}

class _AccountsAdminScreenState extends State<AccountsAdminScreen> {
  Map<String, Map<String, dynamic>> _users = {};
  /// بريد صاحب كل حساب مدرّس -> معرّف ملف المدرّس النشط (غير المؤرشف).
  Map<String, String> _teacherIdByOwner = {};
  /// حسابات مدرّسين اتحذفوا: ملفهم مؤرشف ومفيش ملف نشط، فمش بيظهروا هنا.
  Set<String> _hiddenTeacherEmails = {};
  bool _loading = true;
  String _error = '';
  /// قراءة الحسابات على صفحات: القايمة كانت بتتسحب كلها (كل مستخدمي المنصة)
  /// في كل فتحة للشاشة. دلوقتي أول ٣٠، والباقي بـ«حمّل المزيد».
  final CollectionPageReader _usersReader =
      CollectionPageReader(collection: 'users', pageSize: PagingLimits.admin);
  DocumentSnapshot<Map<String, dynamic>>? _usersCursor;
  bool _usersHasMore = true;
  bool _usersMore = false;
  int _usersTotal = -1;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// مالك النداء الكامل: جلسة المصادقة + جيل البوابة + بصمة الهوية/النطاق
  /// لحظة الاستدعاء. تبديل A→B→A بنفس الجيل أو إبطال مصادقة أثناء الانتظار
  /// لا يمرّ أبدًا: كل مركّبة يجب أن تطابق عند كل سياج.
  bool _ownerStillValid(AuthSession? s, int gen, String scope) =>
      s != null &&
      s.valid &&
      appState.loginGeneration == gen &&
      appState.loginScopeSignature() == scope &&
      appState.privateMirrorCurrent;

  Future<void> _refresh() async {
    // مالك غير قابل للتغيير ملتقط عند الاستدعاء: نتيجة قراءة بدأت تحت مالك
    // سابق لا تُلتزم بعد تبديل الحساب/الجيل حتى لو أعيد فتح البوابة لاحقًا.
    final ownerSession = AuthEpoch.capture();
    final ownerGen = appState.loginGeneration;
    final ownerScope = appState.loginScopeSignature();
    setState(() { _loading = true; _error = ''; });
    try {
      final page = await _usersReader.fetch();
      final users = page.docs;
      if (!mounted || !_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
      // ملفات المدرّسين بتقرأ معاها عشان المدرّس المحذوف يختفي من القائمة دي كمان،
      // مش بس من قائمة المدرّسين (شكوى 2026-11-23: «مفروض ملقاش المدرسين هنا»).
      Map<String, Map<String, dynamic>> teacherDocs = const {};
      try {
        teacherDocs = await CloudBackend.pullCollection('teachers');
      } catch (_) {
        teacherDocs = const {};
      }
      if (!mounted || !_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
      final visibility = teacherAccountVisibility(teacherDocs);
      setState(() {
        _users = users;
        _usersCursor = page.last;
        _usersHasMore = page.hasMore;
        _teacherIdByOwner = visibility.teacherIdByOwner;
        _hiddenTeacherEmails = visibility.hiddenEmails;
        CloudSync.cloudUsers = users;
        _loading = false;
      });
      unawaited(_countUsers());
    } catch (e) {
      if (!mounted || !_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  String _roleLabel(String r) {
    switch (r) {
      case 'admin': return 'المدير';
      case 'teacher': return 'مدرّس';
      case 'assistant': return 'مساعد مدرّس';
      case 'parent': return 'ولي أمر';
      default: return 'طالب';
    }
  }

  Future<void> _setRole(String uid, String role) async {
    // حارس قبل الاستدعاء + مالك كامل ملتقط: لا كتابة بصلاحية مالك لم يعد حيًا.
    final ownerSession = AuthEpoch.capture();
    final ownerGen = appState.loginGeneration;
    final ownerScope = appState.loginScopeSignature();
    if (!_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
    final err = await CloudBackend.adminUpdateUser(uid, {'role': role, if (role != 'assistant') ...{'teacherEmail': '', 'teacherName': ''}});
    if (!mounted || !_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err == null ? 'اتحفظ الدور الجديد: ${_roleLabel(role)}' : 'مش قادرين نحفظ: $err')));
    if (err == null) _refresh();
  }

  Future<void> _linkTeacher(String uid, String teacherEmail) async {
    final t = _users.entries.where((e) => e.value['email'] == teacherEmail);
    final teacherName = t.isEmpty ? '' : '${t.first.value['name'] ?? ''}';
    if (!appState.privateMirrorCurrent) return;
    final ownerSession = AuthEpoch.capture();
    final ownerGen = appState.loginGeneration;
    final ownerScope = appState.loginScopeSignature();
    if (!_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
    final err = await CloudBackend.adminUpdateUser(uid, {'teacherEmail': teacherEmail, 'teacherName': teacherName});
    if (!mounted || !_ownerStillValid(ownerSession, ownerGen, ownerScope)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err == null ? 'اتربط المساعد بالمدرّس: $teacherName' : 'مش قادرين نحفظ: $err')));
    if (err == null) _refresh();
  }

  /// حذف حساب مدرّس من نفس الشاشة: بيستخدم نفس مسار الحذف المختبَر
  /// (appState.deleteTeacher) اللي بيتأكد من السيرفر، ولو الملف مش محمّل في
  /// الحالة المحلية بينادي الأرشفة المؤكدة مباشرة.
  Future<DeleteResult> _deleteTeacherAccount(String email) async {
    final teacherId = _teacherIdByOwner[email];
    if (teacherId == null || teacherId.isEmpty) {
      return const DeleteResult.failed('مفيش ملف مدرّس نشط مرتبط بالحساب ده. حدّث القائمة الأول.');
    }
    final inState = appState.teachers.any((t) => t.id == teacherId);
    final ok = inState
        ? await appState.deleteTeacher(teacherId)
        : await CloudBackend.archiveTeacherConfirmed(teacherId);
    if (!ok) {
      final rawReason = inState ? appState.lastTeacherDeleteReason : CloudBackend.teacherDeleteReason;
      final reason = rawReason.isEmpty ? '' : syncReasonAr(rawReason, fallback: 'السبب غير معروف');
      return DeleteResult.failed(reason.isEmpty ? 'السيرفر مردّش التأكيد' : 'السبب: $reason');
    }
    return const DeleteResult.confirmed();
  }

  /// عدّ الحسابات تجميعيًا على السيرفر (قراءة واحدة لكل ١٠٠٠) بدل ما نقرا
  /// المستندات كلها عشان نعرف العدد.
  Future<void> _countUsers() async {
    final n = await countCollection('users');
    if (!mounted) return;
    setState(() => _usersTotal = n);
  }

  /// الصفحة اللي بعدها من الحسابات (startAfter، مش offset).
  Future<void> _loadMoreUsers() async {
    if (_usersMore || !_usersHasMore) return;
    setState(() => _usersMore = true);
    try {
      final page = await _usersReader.fetch(after: _usersCursor);
      if (!mounted) return;
      setState(() {
        _users.addAll(page.docs);
        _usersCursor = page.last ?? _usersCursor;
        _usersHasMore = page.hasMore;
        CloudSync.cloudUsers = _users;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر تحميل بقية الحسابات. جرّب تاني.')));
      }
    } finally {
      if (mounted) setState(() => _usersMore = false);
    }
  }

  Widget _accountsFooter(BuildContext context) {
    if (!_usersHasMore) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 20),
        child: Center(
            child: Text(
                _usersTotal >= 0
                    ? 'كل الحسابات ظاهرة (${_users.length} من $_usersTotal)'
                    : 'كل الحسابات ظاهرة (${_users.length})',
                style: TextStyle(fontSize: 12, color: wc(0.6)))),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 20),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: _usersMore ? null : _loadMoreUsers,
          icon: _usersMore
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.expand_more_rounded, size: 18),
          label: Text(_usersTotal >= 0
              ? 'حمّل المزيد (${_users.length} من $_usersTotal)'
              : 'حمّل المزيد (${_users.length})'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (appState.role != UserRole.admin) return const Scaffold(body: Center(child: Text('للإدارة فقط')));
    final teachers = _users.entries.where((e) => e.value['role'] == 'teacher').toList();
    final sorted = _users.entries
        .where((e) => !_hiddenTeacherEmails.contains('${e.value['email'] ?? ''}'))
        .toList()
      ..sort((a, b) => '${a.value['name']}'.compareTo('${b.value['name']}'));
    // حارس المسار الخاص: يغلق هذه الشاشة تفاعليًا عند انغلاق بوابة المرآة.
    return PrivateRouteGuard(
      child: Scaffold(
      appBar: AppBar(title: const Text('إدارة الحسابات والأدوار'), actions: [
        IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('مش قادرين نقرأ الحسابات: $_error', textAlign: TextAlign.center, style: TextStyle(color: wc(0.7)))))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (!isOnlineNow())
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0x1AF59E0B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0x66F59E0B)),
                      ),
                      child: Text('مفيش نت: القايمة دي من آخر مزامنة محفوظة على الجهاز. الحذف والتعديل مش بيتمّوا غير لما النت يرجع.',
                          style: TextStyle(fontSize: 12.5, height: 1.6, color: wc(0.85))),
                    ),
                  Text('التسجيل الذاتي بيعمل حساب طالب أو ولي أمر. من هنا بترقّي مدرّس أو مساعد أو مدير، وبترابط كل مساعد بمدرّسه. التعديل بيتكتب مباشرة في قاعدة البيانات.',
                      style: TextStyle(fontSize: 12.5, height: 1.6, color: wc(0.7))),
                  Builder(builder: (context) {
                    // تدقيق الأدوار: بيقرا من نفس السحب اللي فوق، صفر قراءات زيادة.
                    final audit = RoleAudit.fromUsers(_users);
                    final clean = audit.missingCount == 0;
                    return Container(
                      key: const ValueKey('role_audit_card'),
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: clean ? const Color(0x1A22C55E) : const Color(0x1AF59E0B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: clean ? const Color(0x5522C55E) : const Color(0x66F59E0B)),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(audit.summary, key: const ValueKey('role_audit_summary'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        if (!clean) ...[
                          const SizedBox(height: 6),
                          Text('دي الحسابات اللي هتتقفل لو إصلاح الدور اتنشر — راجعها قبل أي باك‑فيل:', style: TextStyle(fontSize: 11.5, height: 1.5, color: wc(0.7))),
                          const SizedBox(height: 4),
                          for (final m in audit.missing.take(80))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text('• $m', style: TextStyle(fontSize: 11.5, color: wc(0.75))),
                            ),
                          if (audit.missingCount > 80)
                            Text('... و${audit.missingCount - 80} غيرهم', style: TextStyle(fontSize: 11.5, color: wc(0.6))),
                        ],
                      ]),
                    );
                  }),
                  if (_hiddenTeacherEmails.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('${_hiddenTeacherEmails.length} حساب مدرّس محذوف مش ظاهر في القائمة. حذفه بيخفي ملفه من كل القوائم وبيحفظ بياناته.',
                          style: const TextStyle(fontSize: 12, height: 1.6, color: Colors.orange)),
                    ),
                  const SizedBox(height: 12),
                  for (final e in sorted) ...[
                    Builder(builder: (context) {
                      final uid = e.key;
                      final u = e.value;
                      final role = '${u['role'] ?? 'student'}';
                      final req = '${u['requestedRole'] ?? ''}';
                      final links = <String>[
                        if ('${u['phone'] ?? ''}'.isNotEmpty) 'موبايل: ${u['phone']}',
                        if ('${u['parentPhone'] ?? ''}'.isNotEmpty) 'ولي الأمر: ${u['parentPhone']}',
                        if ('${u['studentPhone'] ?? ''}'.isNotEmpty) 'الطالب: ${u['studentPhone']}',
                        'UID: $uid',
                        if ('${u['teacherPhone'] ?? ''}'.isNotEmpty) 'موبايل المدرّس: ${u['teacherPhone']}',
                        if ('${u['subject'] ?? ''}'.isNotEmpty) 'المادة: ${u['subject']}',
                        if ('${u['school'] ?? ''}'.isNotEmpty) 'المدرسة: ${u['school']}',
                        if ('${u['governorate'] ?? ''}'.isNotEmpty) 'المحافظة: ${u['governorate']}',
                        if ('${u['teacherName'] ?? ''}'.isNotEmpty) 'مدرّسه: ${u['teacherName']}',
                        if ('${u['teacherName'] ?? ''}'.isEmpty && '${u['teacherEmail'] ?? ''}'.isNotEmpty) 'مدرّسه: ${u['teacherEmail']}',
                      ].join(' • ');
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: glassCardDeco(radius: 16, glow: 0.18),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text('${u['name'] ?? ''}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: wc()))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(color: const Color(0xFF7C3AED).withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF7C3AED))),
                                child: Text(_roleLabel(role), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: wc())),
                              ),
                            ]),
                            Text('${u['email'] ?? ''}', style: TextStyle(fontSize: 12.5, color: wc(0.7))),
                            if (links.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(links, style: TextStyle(fontSize: 12, color: wc(0.7)))),
                            if (req.isNotEmpty && req != role)
                              Padding(padding: const EdgeInsets.only(top: 4), child: Text('طالب دور: ${_roleLabel(req)}', style: const TextStyle(fontSize: 12.5, color: Colors.orange, fontWeight: FontWeight.w700))),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              DropdownButton<String>(
                                value: role,
                                dropdownColor: pal.card,
                                iconEnabledColor: wc(0.7),
                                style: TextStyle(color: wc(), fontSize: 14),
                                underline: Container(height: 1, color: wc(0.24)),
                                hint: Text('الدور', style: TextStyle(color: wc(0.54))),
                                items: const [
                                  DropdownMenuItem(value: 'student', child: Text('طالب')),
                                  DropdownMenuItem(value: 'parent', child: Text('ولي أمر')),
                                  DropdownMenuItem(value: 'teacher', child: Text('مدرّس')),
                                  DropdownMenuItem(value: 'assistant', child: Text('مساعد مدرّس')),
                                  DropdownMenuItem(value: 'admin', child: Text('مدير')),
                                ],
                                onChanged: (v) { if (v != null && v != role) _setRole(uid, v); },
                              ),
                              if (role == 'assistant' && teachers.isNotEmpty)
                                DropdownButton<String>(
                                  value: teachers.any((t) => t.value['email'] == u['teacherEmail']) ? '${u['teacherEmail']}' : null,
                                  dropdownColor: pal.card,
                                  iconEnabledColor: wc(0.7),
                                  style: TextStyle(color: wc(), fontSize: 14),
                                  underline: Container(height: 1, color: wc(0.24)),
                                  hint: Text('اربط بمدرّس', style: TextStyle(color: wc(0.54))),
                                  items: [for (final t in teachers) DropdownMenuItem(value: '${t.value['email']}', child: Text('${t.value['name']}'))],
                                  onChanged: (v) { if (v != null) _linkTeacher(uid, v); },
                                ),
                              if (role == 'teacher')
                                DeleteActionButton(
                                  spec: teacherDeleteImpact('${u['name'] ?? ''}'),
                                  tooltip: 'حذف حساب المدرّس',
                                  commit: () => _deleteTeacherAccount('${u['email'] ?? ''}'),
                                  onDeleted: () {
                                    if (!mounted) return;
                                    setState(() {
                                      _hiddenTeacherEmails.add('${u['email'] ?? ''}');
                                      _users.remove(uid);
                                    });
                                  },
                                ),
                            ]),
                          ]),
                        ),
                      );
                    }),
                  ],
                  if (sorted.isEmpty) Padding(padding: EdgeInsets.all(24), child: Text('لا توجد حسابات مسجلة بعد.', textAlign: TextAlign.center, style: TextStyle(color: wc(0.7)))),
                  if (_users.isNotEmpty) _accountsFooter(context),
                ]),
      ),
    );
  }
}

