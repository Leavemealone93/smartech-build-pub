// SmarTech — attendance screens backed by D1 (item 6).
//
// Teacher: create a session, show the rotating QR, mark students by hand,
// read the session report. Student: scan/enter the QR payload and mark.
//
// Built on the existing pieces: the D1 attendance API (lib/data/d1_attendance.dart)
// and the same QR payload idea as the current screen (screens/qr_attendance.dart).
// Off unless the build sets --dart-define=D1_ATTENDANCE=true.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/d1_attendance.dart';
import '../data/d1_client.dart';
import '../data/d1_student_data.dart';
import '../widgets/glass.dart';

/// `sessionId|token` — what the QR carries.
String attendanceQrPayload(String sessionId, String token) => '$sessionId|$token';

({String sessionId, String token})? parseAttendanceQr(String raw) {
  final List<String> parts = raw.trim().split('|');
  if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) return null;
  return (sessionId: parts[0], token: parts[1]);
}

class AttendanceD1Screen extends StatefulWidget {
  const AttendanceD1Screen({
    super.key,
    required this.isTeacher,
    required this.ownerId,
    this.students = const <({String uid, String name})>[],
  });

  final bool isTeacher;
  final String ownerId;
  final List<({String uid, String name})> students;

  @override
  State<AttendanceD1Screen> createState() => _AttendanceD1ScreenState();
}

class _AttendanceD1ScreenState extends State<AttendanceD1Screen> {
  late final D1Attendance _api = D1Attendance(D1StudentData.api);
  final TextEditingController _title = TextEditingController();
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final Map<String, String> _marks = <String, String>{};
  Timer? _rotator;
  D1AttendanceSession? _session;
  String? _feedback;
  bool _busy = false;

  @override
  void dispose() {
    _rotator?.cancel();
    _title.dispose();
    _subject.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _feedback = 'اكتب عنوان الحصة');
      return;
    }
    setState(() => _busy = true);
    try {
      final D1AttendanceSession s = await _api.createSession(
        ownerId: widget.ownerId,
        title: _title.text.trim(),
        subject: _subject.text.trim().isEmpty ? null : _subject.text.trim(),
      );
      setState(() {
        _session = s;
        _feedback = 'الحصة اتفتحت — اعرض الـQR على الطلاب';
      });
      _startRotation();
    } on D1Unavailable {
      setState(() => _feedback = 'D1 مش متاح دلوقتي — جرّب تاني');
    } on D1Rejected catch (e) {
      setState(() => _feedback = 'مرفوض: ${e.message}');
    } finally {
      setState(() => _busy = false);
    }
  }

  void _startRotation() {
    _rotator?.cancel();
    _rotator = Timer.periodic(const Duration(seconds: 30), (_) async {
      final D1AttendanceSession? s = _session;
      if (s == null || !s.isOpen) return;
      try {
        final String? t = await _api.rotate(s.sessionId);
        if (mounted && t != null) {
          setState(() => _session = D1AttendanceSession(
                sessionId: s.sessionId,
                ownerId: s.ownerId,
                title: s.title,
                subject: s.subject,
                startsAt: s.startsAt,
                minutes: s.minutes,
                endsAt: s.endsAt,
                state: s.state,
                token: t,
              ));
        }
      } on D1Unavailable {
        // keep the old token; the next tick retries
      }
    });
  }

  Future<void> _close() async {
    final D1AttendanceSession? s = _session;
    if (s == null) return;
    _rotator?.cancel();
    try {
      await _api.close(s.sessionId);
      setState(() => _feedback = 'الحصة اتقفلت');
    } on D1Unavailable {
      setState(() => _feedback = 'تعذر الإغلاق — جرّب تاني');
    }
  }

  Future<void> _mark(String uid, String name, String status) async {
    final D1AttendanceSession? s = _session;
    if (s == null) return;
    setState(() => _busy = true);
    try {
      await _api.markManually(
        sessionId: s.sessionId,
        ownerId: s.ownerId,
        students: <Map<String, String>>[
          <String, String>{'uid': uid, 'name': name, 'status': status},
        ],
      );
      setState(() => _marks[uid] = status);
    } on D1Unavailable {
      setState(() => _feedback = 'D1 مش متاح — العلام ماتحفظش');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _markMe() async {
    final ({String sessionId, String token})? parsed = parseAttendanceQr(_code.text);
    if (parsed == null) {
      setState(() => _feedback = 'الكود مش مفهوم — امسح QR من جديد');
      return;
    }
    setState(() => _busy = true);
    try {
      final bool ok = await _api.markByQr(sessionId: parsed.sessionId, token: parsed.token);
      setState(() => _feedback = ok ? 'تم تسجيل حضورك' : 'ماتسجلش — اطلب QR جديد من المدرس');
    } on D1Unavailable {
      setState(() => _feedback = 'مفيش اتصال — جرّب تاني');
    } on D1Rejected catch (e) {
      setState(() => _feedback = switch (e.message) {
        'stale_token' => 'الـQR قديم — اطلب من المدرس يعرضه تاني',
        'outside_window' => 'وقت الحصة خلص',
        'session_closed' => 'الحصة مقفولة',
        _ => 'مرفوض: ${e.message}',
      });
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!D1Attendance.enabled) {
      return glassPageScaffold(
        title: 'الحضور',
        body: const Center(child: Text('الحضور على D1 مش متفعّل في البناء ده')),
      );
    }
    return glassPageScaffold(
      title: widget.isTeacher ? 'الحضور — المدرس' : 'الحضور',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (widget.isTeacher) ..._teacher(context) else ..._student(context),
          if (_feedback != null) Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(_feedback!, style: TextStyle(fontWeight: FontWeight.bold, color: wc())),
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        ],
      ),
    );
  }

  List<Widget> _teacher(BuildContext context) {
    final D1AttendanceSession? s = _session;
    return <Widget>[
      if (s == null) ...<Widget>[
        TextField(controller: _title, style: TextStyle(color: wc()), decoration: const InputDecoration(labelText: 'عنوان الحصة', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        TextField(controller: _subject, style: TextStyle(color: wc()), decoration: const InputDecoration(labelText: 'المادة', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add),
          label: const Text('افتح حصة'),
        ),
      ] else ...<Widget>[
        Container(
          decoration: glassCardDeco(neon1: const Color(0xFF22D3EE), neon2: const Color(0xFF0284C7)),
          padding: const EdgeInsets.all(14),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(s.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: wc())),
                Text('${s.subject ?? ''} · ${s.minutes} دقيقة · ${s.isOpen ? 'مفتوحة' : 'مقفولة'}',
                    style: TextStyle(fontSize: 12.5, color: wc(0.75))),
                const SizedBox(height: 8),
                if (s.isOpen && s.token != null)
                  Center(
                    child: QrImageView(
                      data: attendanceQrPayload(s.sessionId, s.token!),
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    OutlinedButton(onPressed: _busy ? null : _close, child: const Text('إغلاق الحصة')),
                  ],
                ),
              ],
            ),
        ),
        const SizedBox(height: 8),
        Text('الطلاب (${widget.students.length})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: wc(0.85))),
        for (final ({String uid, String name}) st in widget.students)
          ListTile(
            dense: true,
            title: Text(st.name, style: TextStyle(color: wc())),
            subtitle: Text(_marks[st.uid] ?? 'لم يُسجَّل', style: TextStyle(color: wc(0.7))),
            trailing: Wrap(
              spacing: 4,
              children: <Widget>[
                for (final String v in const <String>['present', 'late', 'absent'])
                  ChoiceChip(
                    label: Text(switch (v) { 'present' => 'حاضر', 'late' => 'متأخر', _ => 'غايب' }),
                    selected: _marks[st.uid] == v,
                    onSelected: _busy ? null : (_) => _mark(st.uid, st.name, v),
                  ),
              ],
            ),
          ),
      ],
    ];
  }

  List<Widget> _student(BuildContext context) {
    return <Widget>[
      Text('امسح QR اللي المدرس عارضه، أو الصق الكود هنا.', style: TextStyle(fontSize: 13.5, color: wc(0.85))),
      const SizedBox(height: 8),
      TextField(
        controller: _code,
        maxLines: 2,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: wc()),
        decoration: const InputDecoration(labelText: 'كود الحضور', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _busy ? null : _markMe,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('سجّل حضوري'),
      ),
    ];
  }
}
