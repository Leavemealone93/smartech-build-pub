import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../state.dart';
import '../data/learn_access.dart';
import '../data/learn_cards.dart';
import '../data/opened_lessons_store.dart';
import '../data/firebase_backend.dart' show CloudBackend;
import '../data/d1_client.dart' show D1Rejected, D1Unavailable;
import '../data/d1_student_data.dart' show D1StudentData;
import 'labs_screen_native.dart' if (dart.library.js_interop) 'labs_screen.dart' show WebLabEntry, WebLabScreen;
import 'freelance_tracks_screen.dart';
import 'learn_gate.dart';
import 'inapp_web.dart';
import 'role_select.dart' show RoleSelectScreen;
import 'freelance_native_courses.dart' show isVerifiedNativeLessonUrl;
import '../data/claude_course.dart' show ClaudeCourseStore;
import 'claude_course_screen.dart' show ClaudeCourseScreen;

// كل بيانات الكورسات والدروس بتتحمّل من PROD: نسخة TEST ناقصة (مسار /labs/f/ بتاع
// معامل الروبوتات و/pages دروس كتير مش موجودة) فكانت الـiframe بترجع هيكل المنصة
// كامل جوه الدرس. اتأكدنا بالبايت: PROD /labs/f/lab-robotics-l1-1.html = 46394B «معمل»،
// TEST نفس المسار = 17160B «SmarTech Academy».
const _kTestOrigin = 'https://smartech-academy.pages.dev';
const _kCourseBase = '/labs/python-course/';
/// المشروع التاني على Cloudflare Pages — عليه كورس جافاسكريبت وVibe وAI Automations.
const _kSecondOrigin = 'https://smartech-academy-2.pages.dev';

/* ===== ألوان صفحة الهَب (hub.css) — نفس لوحة الموقع بالظبط ===== */
const _kBg = Color(0xFF0A1020);
const _kFg = Color(0xFFEEF2FF);
const _kMuted = Color(0xFF9FB0D3);
const _kAccent = Color(0xFF2DD4BF);
const _kAmber = Color(0xFFF59E0B);
const _kOk = Color(0xFF34D399);
const _kDoneGreen = Color(0xFF4ADE80);
const _kBtnText = Color(0xFF06211E);
final _kGlass = Colors.white.withValues(alpha: .07);
final _kLine = Colors.white.withValues(alpha: .14);

/* ================= نموذج الكورس (من course.json) ================= */

class PyLesson {
  final int n;
  final String slug;
  final String title;
  final bool ready;
  const PyLesson(this.n, this.slug, this.title, this.ready);
}

class PyUnit {
  final String name;
  final List<PyLesson> lessons;
  const PyUnit(this.name, this.lessons);
}

class PyLevel {
  final int id;
  final String name;
  final String state;
  final int count;
  final List<PyUnit> units;
  const PyLevel(this.id, this.name, this.state, this.count, this.units);

  List<PyLesson> get readyLessons => [for (final u in units) ...u.lessons.where((l) => l.ready)];
}

class PyCourse {
  final String title;
  final String subtitle;
  final String teacher;
  final String voiceNote;
  final List<PyLevel> levels;
  final String lessonBase;
  PyCourse(this.title, this.subtitle, this.teacher, this.voiceNote, this.levels, this.lessonBase);

  int get totalLessons => levels.fold(0, (a, l) => a + l.count);

  /// الترتيب المسطّح للدروس الجاهزة عبر المستويات — نفس ترتيب PyGate على الموقع.
  late final List<String> order = [
    for (final l in levels)
      for (final u in l.units)
        for (final lesson in u.lessons)
          if (lesson.ready) lesson.slug,
  ];

  String lessonPath(String slug) => '$lessonBase$slug/';
}

final Map<String, PyCourse> _courseCaches = {};

/// القاعدة ممكن تكون مسار نسبي على نفس الموقع (بايثون/الروبوتات/…) أو لينك
/// كامل على مشروع Pages تاني (جافاسكريبت وVibe على academy-2). نرجّعها لينك كامل.
String courseOrigin(String base) {
  var b = base.trim();
  if (b.isEmpty) b = _kCourseBase;
  final abs = b.startsWith('http')
      ? b
      : (kIsWeb ? Uri.base.resolve(b).toString() : '$_kTestOrigin$b');
  return abs.endsWith('/') ? abs : '$abs/';
}

/// مجموعة التقدّم بتاعة كل كورس (اسمها من gate.js بتاع صفحة الكورس).
String progressCollectionFor(String base) {
  final b = base.toLowerCase();
  if (b.contains('javascript')) return 'jsCourseProgress';
  if (b.contains('vibe')) return 'vibeCourseProgress';
  if (b.contains('ds-ai')) return 'dsaiCourseProgress';
  if (b.contains('ai-course') || b.contains('ai-automations')) return 'aiCourseProgress';
  return 'pythonCourseProgress';
}

/// قراءة course.json من الكورس. أي رد مش ملف كورس (زي شل المنصة اللي بيرجع
/// على أي مسار مش موجود) يعتبر فشل، عشان ما نعرضش صفحة المنصة بدل الكورس.
Future<Map<String, dynamic>> _fetchCourseJson(String courseBase) async {
  final r = await http.get(Uri.parse('${courseBase}course.json')).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  final j = jsonDecode(utf8.decode(r.bodyBytes));
  if (j is! Map<String, dynamic> || !j.containsKey('levels')) throw Exception('not a course');
  return j;
}

Future<PyCourse> loadPythonCourse({bool force = false, String base = _kCourseBase, String lessonBase = '/labs/lesson-python-'}) async {
  // كورس بايثون صفحات دروسه على المسار /labs/lesson-python-<slug>/.
  // لو الكارت في Firestore لسه شايل المسار العام /labs/lesson- الدروس بتفتح على
  // مسار مش موجود، وPages بيرجّع شل المنصة، فالطالب يشوف صفحة المنصة بدل الدرس.
  if (lessonBase == '/labs/lesson-' && base.contains('/labs/python-course/')) {
    lessonBase = '/labs/lesson-python-';
  }
  if (_courseCaches[base] != null && !force) return _courseCaches[base]!;
  var courseBase = courseOrigin(base);
  Map<String, dynamic> j;
  try {
    j = await _fetchCourseJson(courseBase);
  } catch (_) {
    // كورسات المشروع التاني (جافاسكريبت/Vibe/AI Automations) مش موجودة على PROD؛
    // المسار النسبي كان بيروح لـPROD فالصفحة ترجع شل المنصة بدل ملف الكورس.
    // بنجرّب المشروع التاني قبل ما نطلع «مش قادر أحمّل الكورس».
    if (base.trim().startsWith('http')) rethrow;
    courseBase = courseOrigin('$_kSecondOrigin$base');
    j = await _fetchCourseJson(courseBase);
  }
  // مسار الدروس من ملف الكورس نفسه (lessons_base) بدل ما نكتبه لكل كورس في الكود.
  final rawLessons = '${j['lessons_base'] ?? ''}'.trim();
  final resolvedLessonBase =
      rawLessons.isEmpty ? lessonBase : Uri.parse(courseBase).resolve(rawLessons).toString();
  final c = PyCourse(
    '${j['title'] ?? 'تعلّم البرمجة: بايثون'}',
    '${j['subtitle'] ?? ''}',
    '${j['teacher'] ?? ''}',
    '${j['voice_note'] ?? ''}',
    [
      for (final l in (j['levels'] as List? ?? const []))
        PyLevel(
          (l['id'] as num).toInt(),
          '${l['name']}',
          '${l['state']}',
          (l['count'] as num?)?.toInt() ?? 0,
          [
            for (final u in (l['units'] as List? ?? const []))
              PyUnit(
                '${u['name']}',
                [
                  for (final x in (u['lessons'] as List? ?? const []))
                    PyLesson((x['n'] as num?)?.toInt() ?? 0, '${x['slug']}', '${x['title']}', x['ready'] == true),
                ],
              ),
          ],
        ),
    ],
    resolvedLessonBase,
  );
  _courseCaches[base] = c;
  return c;
}

/* ================= التقدّم (نفس منطق PyGate) ================= */

class PyProgress {
  final bool openAll;
  final Set<String> done;

  /// دروس المستخدم فتحها قبل كده — تفضل مفتوحة له دايمًا حتى لو الترتيب اتغير
  /// أو اللي قبلها ما خلصش (قرار محمد 2026-12-07).
  final Set<String> opened;
  const PyProgress(this.openAll, this.done, [this.opened = const <String>{}]);

  bool isDone(String slug) => done.contains(slug);

  bool isUnlocked(List<String> order, String slug) {
    if (openAll) return true;
    if (opened.contains(slug)) return true;
    final i = order.indexOf(slug);
    if (i < 0) return false;
    if (i == 0) return true;
    // الامتحان (exam-*) ما بيمنعش التقدم — نفس قاعدة PyGate على الموقع:
    // بنتخطاه ونبص على آخر درس حقيقي قبله.
    var j = i - 1;
    while (j >= 0 && order[j].startsWith('exam-')) {
      j--;
    }
    if (j < 0) return true;
    return done.contains(order[j]);
  }

  /// أول درس متاح ولسه ما اتحلّش — نفس firstOpenSlug في PyGate (من غير امتحانات).
  String firstOpen(List<String> order) {
    final ord = [for (final s in order) if (!s.startsWith('exam-')) s];
    var i = 0;
    for (; i < ord.length; i++) {
      if (!isUnlocked(ord, ord[i])) break;
      if (!isDone(ord[i])) return ord[i];
    }
    if (ord.isEmpty) return '';
    return ord[i == 0 ? 0 : (i - 1).clamp(0, ord.length - 1)];
  }
}

/// المدير بس هو اللي كل الدروس متاحة له؛ المدرّس والمساعد وولي الأمر
/// بيمشوا زي الطالب بالترتيب (فتح المستوى/الدرس بعد إتمام اللي قبله).
Future<PyProgress> loadPythonProgress({String collection = 'pythonCourseProgress'}) async {
  const openRoles = {UserRole.admin};
  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
  // «المفتوح يفضل مفتوح» محليًا — بيُقرأ قبل أي شبكة عشان يشتغل حتى لو Firestore واقع.
  final localOpened = await OpenedLessonsStore.load(uid, scope: collection);
  if (openRoles.contains(appState.role) || appState.adminByClaim) return PyProgress(true, const {}, localOpened);
  // الدور من الـclaim الموقّع أولًا: لو Firestore رجّع 429/فشل، المدير ما يتقفلش.
  final claim = await CloudBackend.roleClaim();
  if (claim == 'admin' || claim == 'owner') {
    appState.adminByClaim = true;
    return PyProgress(true, const {}, localOpened);
  }
  if (uid.isEmpty) return PyProgress(false, const {}, localOpened);
  // نسخة محلية من التقدّم: لو Firestore رجّع 429 (الحصة الحرة) أو النت وقع،
  // الدروس اللي الطالب خلّصها ما تقفلش تاني وتظهر «مقفول».
  final cachedDone = await ProgressCache.load(uid, scope: collection);
  // D1 أولًا لما المفتاح متشغّل. لو D1 مش متاح (شبكة/حصة/1027) بنرجع لفايرستور
  // — ده مسموح للقراءة بس، والبيانات بتيجي من نسخة قديمة. الكتابة عمرها ما
  // بترجع لفايرستور (شوف _markOpenedOnAccount).
  if (D1StudentData.enabled) {
    try {
      final d1 = await D1StudentData.loadCourseProgress(collection);
      final p = lessonsFromDoc(d1.lessons);
      if (p.done.isNotEmpty) await ProgressCache.save(uid, p.done, scope: collection);
      if (p.opened.isNotEmpty) await OpenedLessonsStore.mergeAll(uid, p.opened, scope: collection);
      return PyProgress(false, p.done, {...localOpened, ...p.opened});
    } on D1Unavailable {
      // fallback to Firestore below
    } on D1Rejected {
      // fallback to Firestore below
    }
  }
  try {
    final doc = await FirebaseFirestore.instance.collection(collection).doc(uid).get().timeout(const Duration(seconds: 15));
    final p = lessonsFromDoc(doc.data()?['lessons'] as Map?);
    if (p.done.isNotEmpty) await ProgressCache.save(uid, p.done, scope: collection);
    if (p.opened.isNotEmpty) await OpenedLessonsStore.mergeAll(uid, p.opened, scope: collection);
    return PyProgress(false, p.done, {...localOpened, ...p.opened});
  } catch (_) {
    return PyProgress(false, cachedDone, localOpened);
  }
}

/* ===== لوجو بايثون — نفس رسمة icons.js اختيار 1 (بدون فلاتر الظل) ===== */
const _kPyLogoSvg = '''
<svg viewBox="0 0 200 200"><defs>
<linearGradient id="gb" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7cc4ff"/><stop offset="1" stop-color="#1e5bd8"/></linearGradient>
<linearGradient id="gy" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffe27a"/><stop offset="1" stop-color="#f59e0b"/></linearGradient>
<linearGradient id="glass" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset=".5" stop-color="#fff" stop-opacity=".08"/><stop offset="1" stop-color="#fff" stop-opacity=".2"/></linearGradient>
<linearGradient id="tile" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2a4a9a"/><stop offset="1" stop-color="#0c1a3d"/></linearGradient>
</defs>
<rect x="20" y="20" width="160" height="160" rx="42" fill="url(#tile)"/>
<rect x="20" y="20" width="160" height="160" rx="42" fill="url(#glass)" stroke="#fff" stroke-opacity=".45" stroke-width="2"/>
<g transform="translate(22 12) scale(.82)">
<path d="M98 40h-20c-22 0-24 10-24 20v14h46v6H44c-14 0-26 8-26 28 0 22 12 28 24 28h14v-18c0-12 10-22 22-22h38c10 0 18-8 18-18V60c0-12-8-20-22-20z" fill="url(#gb)"/>
<path d="M102 160h20c22 0 24-10 24-20v-14h-46v-6h56c14 0 26-8 26-28 0-22-12-28-24-28h-14v18c0 12-10 22-22 22H84c-10 0-18 8-18 18v16c0 12 8 20 22 20z" fill="url(#gy)" transform="translate(-14 0)"/>
<circle cx="84" cy="56" r="5" fill="#fff"/><circle cx="116" cy="144" r="5" fill="#fff"/></g>
<ellipse cx="100" cy="38" rx="62" ry="12" fill="#fff" opacity=".22"/></svg>''';

/* ================= شاشة تعلّم البرمجة — قائمة الكورسات (أيقونات) ================= */

/// لوحة التحكم ← تعلّم البرمجة: صفحة فيها أيقونة كل كورس برمجة. ضغطة على الأيقونة تفتح صفحة الكورس.
class PythonCoursesScreen extends StatefulWidget {
  /// مدمجة جوه تبويب تانى؟ الافتراضى false = فتح القسم نفسه (بداية التجربة).
  final bool embedded;
  const PythonCoursesScreen({super.key, this.embedded = false});

  @override
  State<PythonCoursesScreen> createState() => _PythonCoursesScreenState();
}

class _PythonCoursesScreenState extends State<PythonCoursesScreen> {
  List<LearnCard> allCards = defaultLearnCards;
  /// كروت القسم الفعلية: نفس الدالة اللي بتغذّي إدارة الأكواد (learn_cards.dart)،
  /// عشان أي كورس بيتعرض هنا يبقى له كود يتولّد هناك.
  List<LearnCard> get cards => effectiveLearnCards(allCards);
  bool _loading = true;
  bool _remoteDone = false;

  @override
  void initState() {
    super.initState();
    // فتح القسم نفسه = أول دخول فعلي: من هنا تبدأ الـ٣ أيام المجانية (ختم سيرفر).
    // الشاشة المدمجة في تبويب «الكورسات» مش بداية عدّاد — البداية عند فتح القسم.
    if (!widget.embedded) unawaited(appState.ensureLearnTrialStarted());
    _loading = false; // نعرض الكروت فورًا: المحفوظة لو موجودة، وإلا الافتراضية
    LearnCardsStore.loadCached().then((c) {
      if (!mounted || c == null || _remoteDone) return;
      setState(() => allCards = c);
    });
    LearnCardsStore.fetchRemote().then((r) {
      if (!mounted) return;
      _remoteDone = true;
      if (r == null) return;
      setState(() => allCards = r);
    });
  }

  Future<void> _editCards() async {
    if (!_remoteDone) {
      final r = await LearnCardsStore.fetchRemote();
      if (r != null) allCards = r;
    }
    if (!mounted) return;
    final saved = await Navigator.of(context).push<List<LearnCard>>(
        MaterialPageRoute(
            builder: (_) => LearnCardsEditorScreen(initial: List.of(allCards))));
    if (saved != null) setState(() => allCards = saved);
  }

  /// كل كورس بيفتح بنفس شاشة بايثون: نفس التصميم، بيانات الكورس، أيقونته،
  /// ومجموعة التقدّم بتاعته.
  void _openCourse(BuildContext context, String base, String icon,
      {String lessonBase = ''}) {
    final b = base.toLowerCase();
    final isPython = b.isEmpty || b.contains('python-course');
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => PythonCourseScreen(
                  base: base,
                  lessonBase: lessonBase,
                  logoAsset: isPython ? null : icon,
                  progressCollection: progressCollectionFor(base),
                )));
  }

  Future<void> _openTarget(BuildContext context, LearnCard c) async {
    final isFreelance = learnCardIsFreelanceCard(targetType: c.targetType, base: c.base);
    // بوابة قسم «تعلّم البرمجة»: ٣ أيام من أول دخول فعلي للقسم، وبعدها كود لكل كورس.
    // كارت فريلانس مستثنى لأن فتحه بيعرض المسارات، وكل مسار ليه بوابته وكوده.
    if (!isFreelance) {
      final ok = await ensureLearnAccess(
        context,
        target: learnTargetForCard(cardCode: c.code, cardTitle: c.title, isFreelance: false),
        label: c.title,
      );
      if (!ok || !context.mounted) return;
    }
    if (c.targetType == 'claude') {
      ClaudeCourseStore.load().then((course) {
        if (!context.mounted) return;
        Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ClaudeCourseScreen(course: course)));
      });
      return;
    }
    if (c.targetType == 'freelance' || c.base.contains('/labs/freelance-course')) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FreelanceTracksScreen()));
      return;
    }
    if (c.targetType == 'url') {
      // كارت الكورس ممكن يكون متسجّل كلينك صفحة الكورس على الموقع. بدل ما نفتحه
      // في WebView (وبيطلع فاضي لو المسار مش على نفس المشروع)، بنفتح نفس مكوّن
      // الكورس بتاع بايثون بالبيانات بتاعة الكورس ده.
      if (c.url.contains('/labs/') && c.url.contains('-course/')) {
        _openCourse(context, c.url, courseIconAssetFor(c));
        return;
      }
      if (c.url.isNotEmpty) openInAppOrExternal(context, url: c.url, title: c.title);
      return;
    }
    if (c.base.isEmpty && c.url.isNotEmpty) {
      // كارت من الداتا جاى برابط صفحة الكورس من غير base (زي JavaScript).
      if (c.url.contains('/labs/') && c.url.contains('-course/')) {
        _openCourse(context, c.url, courseIconAssetFor(c));
        return;
      }
      openInAppOrExternal(context, url: c.url, title: c.title);
      return;
    }
    _openCourse(context, c.base, courseIconAssetFor(c), lessonBase: c.lessonBase);
  }

  Widget _tile(BuildContext context, LearnCard c) {
    final soon = c.targetType == 'soon';
    final tile = _glassCard(
      context,
      courseIconAssetFor(c),
      c.title,
      Color(c.glow),
      () => soon ? _showSoon(context, c) : _openTarget(context, c),
      imageUrl: c.imageUrl,
      badge: soon && c.badge.isEmpty ? 'قريبًا' : c.badge,
    );
    if (!_lockedCard(c)) return tile;
    // قفل صغير على الكارت اللي محتاج كود — أيقونة بس (النص الكامل في الشريحة فوق).
    return Stack(children: [
      tile,
      Positioned(
        top: 8,
        left: 8,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0B0820).withValues(alpha: .72),
            border: Border.all(color: Color(c.glow).withValues(alpha: .75)),
          ),
          child: Icon(Icons.lock_rounded, size: 13, color: Color(c.glow)),
        ),
      ),
    ]);
  }

  /// كارت «قريبًا»: مش بيفتح ومش بيتقفل — بيقول للمستخدم إن الكورس لسه بيتجهّز.
  void _showSoon(BuildContext context, LearnCard c) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${c.title}: قريبًا'),
      duration: const Duration(seconds: 3),
    ));
  }

  /// هل الكارت محتاج كود دلوقتي؟ عرض فقط (أيقونة قفل) — القرار الحاسم في البوابة.
  /// كارت الفريلانس مستثنى: فتحه بيعرض المسارات، وكل مسار ليه بوابته وكوده.
  bool _lockedCard(LearnCard c) {
    if (c.targetType == 'soon') return false;
    if (appState.role == UserRole.none || appState.role == UserRole.admin) return false;
    if (learnCardIsFreelanceCard(targetType: c.targetType, base: c.base)) return false;
    final target = learnTargetForCard(cardCode: c.code, cardTitle: c.title, isFreelance: false);
    if (target.isEmpty) return false;
    return !appState.canOpenLearnTarget(target);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _kBg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(0.6, -1.0), radius: 1.3, colors: [Color(0xFF1B2F66), Colors.transparent]),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(-1.0, 1.0), radius: 1.2, colors: [Color(0xFF0D4A4A), Colors.transparent]),
              ),
            ),
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  const SizedBox(height: 6),
                  Row(children: [
                    const Expanded(
                        child: Text('تعلّم البرمجة',
                            style: TextStyle(
                                color: _kFg,
                                fontSize: 23,
                                fontWeight: FontWeight.w800))),
                    // شريحة الأيام الباقية: عرض فقط، والقرار الحاسم في بوابة الكورس.
                    if (appState.role != UserRole.admin && appState.learnTrialDaysLeftNow != null)
                      LearnTrialChip(daysLeft: appState.learnTrialDaysLeftNow!),
                    if (appState.role == UserRole.admin)
                      TextButton.icon(
                        onPressed: _editCards,
                        icon: const Icon(Icons.edit_note_rounded, size: 20),
                        label: const Text('تعديل الكروت'),
                      ),
                  ]),
                  // سطر واحد بيقول العدّاد من إمتى — عشان الطالب ما يستغربش لما يقفل.
                  if (appState.role != UserRole.admin && appState.learnTrialDaysLeftNow != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        kLearnTrialNote,
                        style: TextStyle(color: _kFg.withValues(alpha: .62), fontSize: 11.5, height: 1.7),
                      ),
                    ),
                  // الزائر: الكورسات محتاجة حساب — «سجل الآن» ظاهرة قبل ما يفتح أى درس.
                  if (appState.role == UserRole.none)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Material(
                        color: const Color(0xFF12302C),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          key: const ValueKey('python-signup-now'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(children: [
                              const Icon(Icons.person_add_alt_1_rounded, color: Color(0xFF66C6B6), size: 22),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text('الكورسات والدروس بتفتح بحساب. سجّل الآن وابدأ من أول درس.',
                                    style: TextStyle(color: Color(0xFFE6F4F1), fontSize: 12.5, height: 1.6)),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                decoration: BoxDecoration(
                                    color: const Color(0xFF66C6B6), borderRadius: BorderRadius.circular(10)),
                                child: const Text('سجل الآن',
                                    style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 12.5)),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
                    decoration: BoxDecoration(color: _kGlass, border: Border.all(color: _kLine), borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 30, offset: const Offset(0, 10), spreadRadius: -14)]),
                    child: _loading
                        ? const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
                        : Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 16, children: [for (final c in cards) _tile(context, c)]), // معاد بناؤه من اللايف: ترتيب البطاقات السبع
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _courseTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/py-180.png',
        'Python',
        const Color(0xFF3B82F6),
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PythonCourseScreen())),
      );

  Widget _roboticsTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_060_robot.png',
        'Robotics',
        const Color(0xFFA855F7),
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PythonCourseScreen(base: '/labs/robotics-course/', lessonBase: '/labs/lesson-'))),
      );

  Widget _cyberTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_072_shieldlock.png',
        'الأمن السيبراني',
        const Color(0xFF10B981),
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PythonCourseScreen(base: '/labs/cyber-course/', lessonBase: '/labs/lesson-'))),
      );

  // ===== معاد بناؤه من اللايف (vibe17): أربع بطاقات إضافية، الروابط منسوخة زي ما هي =====
  Widget _aiTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_ai_brain.png',
        'الذكاء الاصطناعي',
        const Color(0xFF3B82F6),
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PythonCourseScreen(base: '/labs/ai-course/', lessonBase: '/labs/lesson-ai-'))),
      );

  Widget _cs50Tile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_cs50_grad.png',
        'CS50',
        const Color(0xFF10B981),
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PythonCourseScreen(base: '/labs/cs50-course/', lessonBase: '/labs/lesson-cs50-'))),
      );

  Widget _vibeTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_vibe_ai.png',
        'Vibe Coding',
        const Color(0xFFA855F7),
        () => _openCourse(context, 'https://smartech-academy-2.pages.dev/labs/vibe-course/', 'assets/icons/icon_vibe_ai.png'),
      );

  Widget _automationsTile(BuildContext context) => _glassCard(
        context,
        'assets/icons/icon_ai_brain.png',
        'AI Automations',
        const Color(0xFF3B82F6),
        () => _openCourse(context, 'https://smartech-academy-2.pages.dev/labs/ai-automations-course/', 'assets/icons/icon_ai_brain.png'),
      );

  /// أكبر حجم خط (لغاية [base]) يخلي عنوان الكارت داخل عرض الكارت وارتفاعه،
  /// ومن غير ما أطول كلمة فيه تتقطع نصين. بيرجع [base] نفسه لو العنوان داخل.
  static double _titleSize(String text, double maxW, double maxH, double base) {
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    for (var size = base; size > 13; size -= 1) {
      final style = TextStyle(fontSize: size, fontWeight: FontWeight.w800, height: 1.15);
      var widest = 0.0;
      for (final w in words) {
        final one = TextPainter(text: TextSpan(text: w, style: style), textDirection: TextDirection.rtl)..layout();
        if (one.width > widest) widest = one.width;
      }
      if (widest > maxW) continue;
      final block = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: maxW);
      if (block.height <= maxH) return size;
    }
    return 13;
  }

  /// بطاقة بأيقونة زجاجية نيون بدون ترقيم، بنفس ستايل بطاقات المعامل (بطلب المالك).
  /// [badge] شارة صغيرة (مثال «مسار») — الكارت اللي عليها بيتلوّن بلون توهجه.
  Widget _glassCard(BuildContext context, String asset, String label, Color glow, VoidCallback onTap, {String imageUrl = '', String badge = ''}) {
    // عرض الشبكة = min(عرض النافذة-56، 1160)، عمودان تحت 1000 وثلاثة من 1000، فجوة 16.
    // محمد: فون وتابلت كارتين في الصف، كمبيوتر تلاتة (2026-12-03).
    final vw = MediaQuery.of(context).size.width;
    var gw = vw - 56;
    if (gw > 1160) gw = 1160;
    final cols = gw < 1000 ? 2 : 3;
    final cw = ((gw - (cols - 1) * 16) / cols).floorToDouble() - 2;
    // على الفون الكارت ضيق (أقل من 260) فالعناوين الطويلة بسطرين أو تلاتة لازم تدخل جوه الكارت.
    final narrowTile = cw < 260;
    // سقف ارتفاع 200: على التابلت (كارتين والكارت عريض) لو الارتفاع = العرض بيتحول
    // لمربع كبير وفاضي، فبنسقّفه بدل ما نكبّر الكارت على الفاضي.
    final ch = narrowTile ? 196.0 : ((cols == 2 && gw >= 560) ? (cw < 200 ? cw : 200.0) : 160.0);
    final fs = narrowTile ? 22.0 : 28.0;
    const padH = 10.0, padT = 22.0, padB = 20.0, icon = 60.0, gap = 14.0;
    final track = badge.isNotEmpty;
    // كارت المسار: الشارة جنب الاسم، فالاسم بياخد عرض أقل بس الارتفاع زي أي كارت.
    final chipW = track ? 56.0 : 0.0;
    final textW = cw - padH * 2;
    final textH = ch - padT - padB - icon - gap;
    return SizedBox(
      width: cw,
      height: ch,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(padH, padT, padH, padB),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: track
                  ? [Color.lerp(glow, const Color(0xFF2B1003), .28)!, Color.lerp(glow, const Color(0xFF150801), .62)!]
                  : const [Color(0xFF1E1550), Color(0xFF120D33)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
                color: track ? glow.withValues(alpha: .85) : const Color(0xFF6D4FD8).withValues(alpha: .75),
                width: 1.5),
            boxShadow: [BoxShadow(color: glow.withValues(alpha: .28), blurRadius: 22, spreadRadius: -4)],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: icon,
              height: icon,
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: glow.withValues(alpha: .45), blurRadius: 34, spreadRadius: -2)]),
              child: imageUrl.isNotEmpty
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(26),
                      child: Image.network(imageUrl,
                          width: icon,
                          height: icon,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Image.asset(asset,
                              width: icon, height: icon, fit: BoxFit.contain)))
                  : asset.isEmpty
                      ? const Icon(Icons.code_rounded, color: Colors.white, size: 34)
                      : asset.contains('py-180')
                          ? ClipRRect(borderRadius: BorderRadius.circular(26), child: Transform.scale(scale: 1.3, child: Image.asset(asset, width: icon, height: icon)))
                          : Image.asset(asset, width: icon, height: icon, fit: BoxFit.contain),
            ),
            const SizedBox(height: gap),
            // العنوان في نص الكارت دايمًا، وبأكبر حجم خط ممكن من غير قص ومن غير
            // ما كلمة تتقطع نصين (محمد 2026-12-03: مفيش كلمة تطلع برة الكارت).
            // الأيقونة والعنوان كتلة واحدة في نص الكارت — مش العنوان لوحده في نص
            // المساحة الفاضية، عشان الكارت العريض ميبقاش فيه فراغ كبير.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: textH),
              child: SizedBox(
                width: textW,
                child: track
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                          child: Text(label,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: _kFg, fontWeight: FontWeight.w800, fontSize: _titleSize(label, textW - chipW - 6, textH, fs), height: 1.15)),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                          decoration: BoxDecoration(
                            color: glow.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: glow.withValues(alpha: .7)),
                          ),
                          child: Text(badge, style: TextStyle(color: glow, fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                      ])
                    : Text(label,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _kFg, fontWeight: FontWeight.w800, fontSize: _titleSize(label, textW, textH, fs), height: 1.15)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/* ================= شاشة الهَب — تعلّم البرمجة: بايثون ================= */

class PythonCourseScreen extends StatefulWidget {
  final String base;
  final String lessonBase;
  /// أيقونة الكورس في الهيدر (null = لوجو بايثون).
  final String? logoAsset;
  final String progressCollection;
  /// كورس جاهز في الذاكرة (كورس Claude native) بدل التحميل من course.json.
  final PyCourse? presetCourse;
  /// فتح درس بكود الكورس نفسه (Claude native) بدل صفحة الويب.
  final void Function(BuildContext ctx, String slug)? lessonOpener;
  /// أزرار إضافية في الهيرو (مثال: معامل Claude والمشروع النهائي).
  final List<(String, IconData, VoidCallback)> extraActions;
  const PythonCourseScreen({
    super.key,
    this.base = _kCourseBase,
    this.lessonBase = '/labs/lesson-python-',
    this.logoAsset,
    this.progressCollection = 'pythonCourseProgress',
    this.presetCourse,
    this.lessonOpener,
    this.extraActions = const [],
  });
  @override
  State<PythonCourseScreen> createState() => _PythonCourseScreenState();
}

class _PythonCourseScreenState extends State<PythonCourseScreen> {
  late Future<List<Object>> _f = _load();
  final Set<int> _openLevels = {0};

  @override
  void initState() {
    super.initState();
    _guardLearnAccess();
  }

  /// حراسة على مستوى صفحة الكورس نفسها: أي طريق يفتح الكورس (كارت، رابط، شاشة
  /// قديمة) بيعدّي على نفس بوابة «تعلّم البرمجة» — المحتوى ما يفتحش بمجرد إن
  /// الحساب مسجّل. في الحالة الطبيعية البوابة عدّت خلاص، فمفيش أي حوار.
  Future<void> _guardLearnAccess() async {
    if (widget.presetCourse != null) return; // كورس Claude native — بوابته على الكارت
    if (appState.role == UserRole.none || appState.role == UserRole.admin) return;
    final target = learnTargetForBase(widget.base);
    if (target.isEmpty) return;
    if (appState.canOpenLearnTarget(target)) return;
    unawaited(appState.ensureLearnTrialStarted());
    final ok = await showLearnGate(
      context,
      target: target,
      label: learnLabelForBase(widget.base),
      kindLabel: 'كورس',
    );
    if (!ok && mounted) Navigator.of(context).maybePop();
  }

  Future<List<Object>> _load() async {
    final p = await loadPythonProgress(collection: widget.progressCollection);
    final preset = widget.presetCourse;
    if (preset != null) return [preset, p];
    return [await loadPythonCourse(base: widget.base, lessonBase: widget.lessonBase), p];
  }

  void _retry() => setState(() => _f = _load());

  Future<void> _refreshProgress() async {
    final p = await loadPythonProgress(collection: widget.progressCollection);
    final course = widget.presetCourse ?? _courseCaches[widget.base];
    if (mounted && course != null) setState(() => _f = Future.value([course, p]));
  }

  /// حفظ «الدرس اتفتح» على الحساب نفسه (نفس مستند التقدّم) عشان يفضل مفتوح
  /// على أي جهاز. فشل الحفظ (حصة Firestore / النت) مش بيمنع فتح الدرس.
  Future<void> _markOpenedOnAccount(String collection, String slug) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || slug.isEmpty) return;
    // الكتابة على D1 بس. لو D1 وقع، الطابور المحلي بيمسكها وتتبعت لما يرجع —
    // مفيش أي كتابة على فايرستور في المسار ده.
    if (D1StudentData.enabled) {
      await D1StudentData.markLessonOpened(collection, slug);
      return;
    }
    try {
      await FirebaseFirestore.instance.collection(collection).doc(uid).set({
        'lessons': {
          slug: {'opened': true},
        },
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  String _lessonTitle(PyCourse course, String slug) {
    for (final l in course.levels) {
      for (final u in l.units) {
        for (final x in u.lessons) {
          if (x.slug == slug) return x.title;
        }
      }
    }
    return course.title;
  }

  void _openLesson(PyCourse course, String slug) {
    // «المفتوح يفضل مفتوح»: الدرس اللي اتفتح بيتسجل لحساب المستخدم.
    // النطاق = مجموعة تقدّم الكورس نفسه (بايثون/جافاسكريبت/…)؛ كان مثبّت على
    // pythonCourseProgress فكورس جافاسكريبت كان بيسجّل في المكان الغلط ومايفضلش مفتوح.
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty && slug.isNotEmpty) {
      OpenedLessonsStore.mark(uid, slug, scope: widget.progressCollection);
      if (appState.role != UserRole.admin && !appState.adminByClaim) {
        _markOpenedOnAccount(widget.progressCollection, slug);
      }
    }
    final opener = widget.lessonOpener;
    if (opener != null) {
      opener(context, slug);
      _refreshProgress();
      return;
    }
    final title = _lessonTitle(course, slug);
    final lessonUrl = course.lessonPath(slug);
    // الدروس اللي محتواها اتأكدنا إنه بيتقرا كامل (المعمل + الكويزات + امتحان
    // المستوى) بتفتح شاشة أصلية. أي درس تاني بيفضل على صفحته زي الأول.
    if (isVerifiedNativeLessonUrl(lessonUrl) &&
        openNativeCourseLesson(lessonUrl, onClosed: _refreshProgress)) {
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WebLabScreen(lab: WebLabEntry('py-$slug', title, course.title, course.lessonPath(slug), Icons.code_rounded), bare: true),
      ),
    ).then((_) => _refreshProgress());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _kBg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(0.6, -1.0), radius: 1.3, colors: [Color(0xFF1B2F66), Colors.transparent]),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(-1.0, 1.0), radius: 1.2, colors: [Color(0xFF0D4A4A), Colors.transparent]),
              ),
            ),
            SafeArea(
              child: FutureBuilder<List<Object>>(
                future: _f,
                builder: (c, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator(color: _kAccent));
                  }
                  if (s.hasError || s.data == null) {
                    return Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Text('مش قادر أحمّل الكورس. اتأكد من النت وجرّب تاني.', style: TextStyle(color: _kMuted)),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _retry, child: const Text('إعادة المحاولة')),
                      ]),
                    );
                  }
                  final course = s.data![0] as PyCourse;
                  final prog = s.data![1] as PyProgress;
                  return _hub(context, course, prog);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hub(BuildContext context, PyCourse course, PyProgress prog) {
    final wide = MediaQuery.of(context).size.width > 700;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _glass(
          padding: const EdgeInsets.all(18),
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  _logo(),
                  const SizedBox(width: 18),
                  Expanded(child: _heroText(course, prog, wide)),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _logo(),
                  const SizedBox(height: 18),
                  _heroText(course, prog, wide),
                ]),
        ),
        const SizedBox(height: 14),
        _glass(padding: EdgeInsets.zero, child: _stats(course, wide)),
        const SizedBox(height: 14),
        for (var i = 0; i < course.levels.length; i++) ...[
          _levelRow(course, prog, i),
          if (i < course.levels.length - 1) const SizedBox(height: 14),
        ],
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _logo() => widget.logoAsset == null
      ? SvgPicture.string(_kPyLogoSvg, width: 96, height: 96)
      : ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset(widget.logoAsset!, width: 96, height: 96, fit: BoxFit.contain),
        );

  Widget _heroText(PyCourse course, PyProgress prog, bool wide) {
    final signedIn = FirebaseAuth.instance.currentUser != null;
    final resume = !prog.openAll && signedIn && prog.done.isNotEmpty;
    final first = prog.firstOpen(course.order);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(course.title, style: TextStyle(color: _kFg, fontWeight: FontWeight.w800, fontSize: wide ? 28 : 23, height: 1.3)),
      const SizedBox(height: 6),
      Text(course.subtitle, style: const TextStyle(color: _kMuted, fontSize: 15, height: 1.7)),
      const SizedBox(height: 12),
      Material(
        color: _kAccent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: first.isEmpty ? null : () => _openLesson(course, first),
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(resume ? 'كمّل من حيث وقفت' : 'ابدأ المستوى الأول', style: const TextStyle(color: _kBtnText, fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ),
      ),
      for (final a in widget.extraActions) ...[
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: a.$3,
          icon: Icon(a.$2, size: 18, color: _kAccent),
          label: Text(a.$1, style: const TextStyle(color: _kAccent, fontWeight: FontWeight.w700)),
        ),
      ],
    ]);
  }

  Widget _stats(PyCourse course, bool wide) {
    final cells = <(String, String)>[
      ('المعلم', course.teacher),
      ('المستويات', '${course.levels.length}'),
      ('الدروس', '${course.totalLessons} درس'),
      ('التمارين', '2 لكل درس'),
      // «مجاني» بتتقال لما الكورس فعلًا مفتوح للحساب ده دلوقت۔
      // قبل كده كانت ثابتة والبوابة بتقفل المحتوى — تناقض واضح للمستخدم.
      ('الوصول',
          (appState.role == UserRole.admin || appState.learnTrialActive) ? 'مجاني' : 'بكود'),
    ];
    Widget cell((String, String) c) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.$1, style: const TextStyle(color: _kMuted, fontSize: 12)),
            const SizedBox(height: 3),
            Text(c.$2, style: const TextStyle(color: _kFg, fontSize: 17, fontWeight: FontWeight.w700)),
          ]),
        );
    final dividerH = Divider(height: 1, thickness: 1, color: _kLine);
    final dividerV = Container(width: 1, color: _kLine);
    if (wide) {
      return IntrinsicHeight(
        child: Row(children: [
          for (var i = 0; i < cells.length; i++) ...[
            Expanded(child: cell(cells[i])),
            if (i < cells.length - 1) dividerV,
          ],
        ]),
      );
    }
    final rows = <List<(String, String)?>>[
      [cells[0], cells[1]],
      [cells[2], cells[3]],
      [cells[4], null],
    ];
    return Column(children: [
      for (var r = 0; r < rows.length; r++) ...[
        IntrinsicHeight(
          child: Row(children: [
            Expanded(child: cell(rows[r][0]!)),
            dividerV,
            Expanded(child: rows[r][1] != null ? cell(rows[r][1]!) : const SizedBox.shrink()),
          ]),
        ),
        if (r < rows.length - 1) dividerH,
      ],
    ]);
  }

  /* ===== صف مستوى على خط الزمن ===== */

  Widget _levelRow(PyCourse course, PyProgress prog, int i) {
    final l = course.levels[i];
    final open = _openLevels.contains(i);
    final soon = l.state == 'soon';
    final ready = l.readyLessons;
    final doneN = ready.where((x) => prog.isDone(x.slug)).length;
    final lvlLocked = l.units.isNotEmpty && !l.units.expand((u) => u.lessons).any((x) => x.ready && prog.isUnlocked(course.order, x.slug));

    final String badgeText;
    final bool badgeOk;
    if (soon) {
      badgeText = 'قريبًا';
      badgeOk = false;
    } else if (lvlLocked) {
      badgeText = '🔒 مقفول';
      badgeOk = false;
    } else if (doneN > 0) {
      badgeText = '$doneN/${ready.length} خلصت';
      badgeOk = true;
    } else {
      badgeText = '${ready.length}/${l.count} جاهز';
      badgeOk = true;
    }

    // IntrinsicHeight لازم هنا: Row بـstretch جوه ListView (ارتفاع غير محدود) بيرمي
    // استثناء layout فيخلي باقي المستويات تختفي (الباج اللي المالك لاحظه: مستوى ١ بس).
    return IntrinsicHeight(
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 44,
          child: Stack(children: [
            if (i > 0)
              Positioned(top: 0, height: 14, right: 20, child: Container(width: 3, color: _kAccent.withValues(alpha: .55))),
            if (i < course.levels.length - 1)
              Positioned(top: 54, bottom: 0, right: 20, child: Container(width: 3, color: _kAccent.withValues(alpha: .55))),
            Positioned(
              top: 14,
              right: 2,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: soon ? null : const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF6FF2DD), Color(0xFF0D8F86)]),
                  color: soon ? Colors.white.withValues(alpha: .12) : null,
                  boxShadow: soon ? null : [BoxShadow(color: const Color(0xFF0D8F86).withValues(alpha: .5), blurRadius: 14, offset: const Offset(0, 6), spreadRadius: -4)],
                ),
                child: Center(child: Text('${l.id}', style: TextStyle(color: soon ? _kMuted : const Color(0xFF062B27), fontWeight: FontWeight.w800, fontSize: 18))),
              ),
            ),
          ]),
        ),
        Expanded(
          child: _glass(
            padding: EdgeInsets.zero,
            child: Column(children: [
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() => open ? _openLevels.remove(i) : _openLevels.add(i)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(children: [
                    Flexible(
                      fit: FlexFit.loose,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.name, style: TextStyle(color: _kFg, fontWeight: FontWeight.w800, fontSize: wide(context) ? 19 : 16)),
                        const SizedBox(height: 3),
                        Text('${l.count} درس · ${l.count * 2} تمرين', style: const TextStyle(color: _kMuted, fontSize: 13)),
                      ]),
                    ),
                    const SizedBox(width: 14),
                    _badge(badgeText, badgeOk),
                    const Expanded(child: SizedBox()),
                    AnimatedRotation(
                      turns: open ? .5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.keyboard_arrow_down_rounded, color: _kMuted),
                    ),
                  ]),
                ),
              ),
              if (open) ...[
                Divider(height: 1, thickness: 1, color: _kLine),
                if (soon)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text('🔒 يتفتح بعد ما تخلّص المستوى ${l.id - 1}. الدروس قيد الإعداد.', style: const TextStyle(color: _kMuted, fontSize: 14)),
                  )
                else
                  for (final u in l.units) _unitBlock(course, prog, u),
              ],
            ]),
          ),
        ),
      ],
      ),
    );
  }

  bool wide(BuildContext c) => MediaQuery.of(c).size.width > 700;

  Widget _unitBlock(PyCourse course, PyProgress prog, PyUnit u) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(u.name, style: const TextStyle(color: _kAccent, fontSize: 14, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 6),
        for (final l in u.lessons) _lessonRow(course, prog, l),
        const SizedBox(height: 6),
      ]),
    );
  }

  Widget _lessonRow(PyCourse course, PyProgress prog, PyLesson l) {
    final unlocked = l.ready && prog.isUnlocked(course.order, l.slug);
    final done = prog.isDone(l.slug);
    final stateText = !l.ready
        ? 'جاري التجهيز'
        : done
            ? 'اتشاف ✓'
            : unlocked
                ? '▶ ابدأ'
                : 'مقفول';
    return Opacity(
      opacity: l.ready && !unlocked ? .75 : (!l.ready ? .6 : 1),
      child: InkWell(
        onTap: unlocked
            ? () => _openLesson(course, l.slug)
            : () {
                if (!l.ready) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('🔒 الدرس ده مقفول — خلّص الدرس اللي قبله الأول وهيتفتح لوحده'),
                  duration: Duration(seconds: 2),
                ));
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .08)))),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? _kOk : Colors.white.withValues(alpha: .1),
              ),
              child: Center(
                child: done
                    ? const Text('✓', style: TextStyle(color: Color(0xFF052E1B), fontWeight: FontWeight.w800, fontSize: 14))
                    : (!l.ready || !unlocked)
                        ? (!l.ready ? Text('${l.n}', style: const TextStyle(color: _kMuted, fontSize: 12, fontWeight: FontWeight.w700)) : const Text('🔒', style: TextStyle(fontSize: 12)))
                        : Text('${l.n}', style: const TextStyle(color: _kFg, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(l.title, style: const TextStyle(color: _kFg, fontWeight: FontWeight.w600, fontSize: 14))),
            const SizedBox(width: 8),
            Text(stateText, style: TextStyle(color: done ? _kDoneGreen : _kMuted, fontSize: 12)),
          ]),
        ),
      ),
    );
  }

  Widget _badge(String t, bool ok) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: (ok ? _kOk : _kAmber).withValues(alpha: ok ? .15 : .18),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: (ok ? _kOk : _kAmber).withValues(alpha: .4)),
        ),
        child: Text(t, style: TextStyle(color: ok ? _kOk : _kAmber, fontSize: 11, fontWeight: FontWeight.w700)),
      );

  Widget _glass({required Widget child, required EdgeInsetsGeometry padding}) => Container(
        padding: padding,
        decoration: BoxDecoration(color: _kGlass, border: Border.all(color: _kLine), borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 30, offset: const Offset(0, 10), spreadRadius: -14)]),
        child: child,
      );
}

/* ===== «تعلّم البرمجة»: شريحة التجربة — عرض فقط، القرار الحاسم في بوابة الكورس ===== */

/// سطر توضيح العدّاد تحت عنوان القسم.
const String kLearnTrialNote =
    'الـ٣ أيام المجانية بتبدأ من أول ما تفتح القسم — مش من التسجيل. بعد كده كل كورس بيفتح بكود.';

/// شريحة «متبقي X يوم من التجربة».
class LearnTrialChip extends StatelessWidget {
  final int daysLeft;
  const LearnTrialChip({super.key, required this.daysLeft});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF7C6CF0).withValues(alpha: .16),
          border: Border.all(color: const Color(0xFF7C6CF0).withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          'متبقي ${daysLeft == 1 ? 'يوم' : daysLeft == 2 ? 'يومين' : '$daysLeft أيام'} من التجربة',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFB3A5FF), fontSize: 11.5, fontWeight: FontWeight.w800),
        ),
      );
}
