import 'dart:async';
import 'tahdir_partial_entry.dart';
import 'dart:convert';
import 'tahdir_source_identity.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../services/auth_epoch.dart';
import '../services/curricula_store.dart';
import '../services/offline_doc_cache.dart';
import '../services/public_curriculum.dart';
import '../services/curricula_management.dart';
import 'tahdir_catalog.dart';
import 'tahdir_content_display.dart';
import 'tahdir_lessons.dart';
import 'tahdir_sources.dart';

// الكتب والفروع المنشورة فقط (من لوحة التحكم). الهيكل في config/curricula_v1 (منشور بس)،
// وكل كتاب في config/curb_<id> ودروسه في config/curr_<id>_<ترتيب الدرس>.
// المسودات وأسماء المراحل والمواد اللي ما اتنشرتش مش هنا أبدًا: على جهاز المدير فقط.
//
// عزل الحسابات: الكاش الديناميكي تابع للجلسة (الحساب + دورة الدخول من AuthEpoch). الجلسة
// بتتمسك وقت الاشتراك وبتراجع بعد كل await؛ أي استكمال من جلسة بطلت بيتساقط من غير ما يلمس
// الكاش. قبل أي اشتراك جديد لحساب مختلف الكاش الخاص بالحساب بيتفضّى بالكامل، فمفيش خلط
// بين حسابين. المقرر الثابت (tahdirLessons) وترقيم الصفوف (_gradeN) ثابتين على الجهاز
// ومبيتمسحوش.

String tahdirDynStaticStageId(String title) => 'static:$title';
String tahdirDynStaticGradeId(int n) => 'static:$n';

final Map<String, List<TahdirUnit>> tahdirDynUnits = {};
final Map<String, int> tahdirDynPageCount = {};
final Map<String, String> tahdirDynPdfUrls = {};
final Map<String, String> tahdirDynPdfShas = {};
final ValueNotifier<int> tahdirDynRev = ValueNotifier<int>(0);

/// نطاق كاش المنهج في OfflineDocCache (قاعدة واحدة مشتركة مع باقي الأقسام).
const kCurriculaOfflineArea = 'curriculum';

/// إشعار الواجهة بشكل آمن زمنيًا: الإبطال نفسه متزامن، لكن النبضة ممكن تيجي أثناء build
/// (مثلًا من معالج تغيير الدخول)، والمستمعين بيعملوا setState. بنبعته فورًا لما التوقيت
/// آمن، وبندمج النبضات لآخر الفريم لما مش آمن. الإشعار المدمج بيغطي كل التغييرات لأن
/// المستمعين بيقروا الحالة الحالية عند التنفيذ، فمفيش إشعار بيتفقد. من غير Binding
/// (اختبارات VM) بنبعت فورًا.
bool _revPending = false;
void _bumpRev() {
  SchedulerPhase? phase;
  try {
    phase = WidgetsBinding.instance.schedulerPhase;
  } catch (_) {
    phase = null;
  }
  if (phase == null || phase == SchedulerPhase.idle || phase == SchedulerPhase.postFrameCallbacks) {
    tahdirDynRev.value++;
    return;
  }
  if (_revPending) return;
  _revPending = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _revPending = false;
    tahdirDynRev.value++;
  });
}
CurriculaDoc _doc = CurriculaDoc.empty;
StreamSubscription<Map<String, dynamic>?>? _dynSub;
AuthSession? _dynSess;
bool _started = false;
bool _dynFailed = false;
bool _inAuthChange = false;
final Map<String, int> _gradeN = {};
final Map<int, String> _gradeNames = {};

int _nOf(String section, String stageId, CurGrade g) {
  final k = '$section|$stageId|${g.id}';
  final n = _gradeN.putIfAbsent(k, () => 100 + _gradeN.length);
  _gradeNames[n] = g.title;
  return n;
}

/// اسم صف مضاف (رقمه >= 100)، أو null.
String? tahdirDynGradeName(int n) => _gradeNames[n];

/// حالة فشل ظاهرة: آخر اشتراك مات (شبكة/صلاحيات). إعادة دخول الشاشة بينده tahdirDynStart
/// فبتعيد المحاولة — مفيش إعادة اشتراك ذاتية من جوه المعالج (مفيش لوب).
bool get tahdirDynFailed => _dynFailed;

/// بدائل للاختبار فقط (مفيش Firebase حقيقي). الجلسة بتتحاكى بـ AuthEpoch.testBegin/testEvent.
Stream<Map<String, dynamic>?> Function()? testConfigStream;
Future<Map<String, dynamic>?> Function(String docId)? testDocGet;

/// للاختبار فقط: بيرجّع كل الحالة الديناميكية للصفر.
void tahdirDynTestReset() {
  _dynSub?.cancel();
  _dynSub = null;
  AuthEpoch.unregisterInvalidator(_onAuthChange);
  _dynSess = null;
  _started = false;
  _dynFailed = false;
  _inAuthChange = false;
  _clearAccountScoped();
  _gradeN.clear();
  _gradeNames.clear();
}

List<TahdirUnit>? tahdirUnitsOf(String file) => tahdirLessons[file] ?? tahdirDynUnits[file];

String _managementStageId(String section, String originalTitle, [String? stageId]) {
  if (stageId != null) return stageId;
  if ((section == 'school' && const ['ابتدائي', 'إعدادي', 'ثانوي', 'البكالوريا المصرية'].contains(originalTitle)) ||
      (section == 'azhar' && const ['ابتدائي', 'إعدادي', 'ثانوي'].contains(originalTitle))) return tahdirDynStaticStageId(originalTitle);
  return _stage(section, originalTitle)?.id ?? tahdirDynStaticStageId(originalTitle);
}
String tahdirManagedStageTitle(String section, String originalTitle, {String? stageId}) => CurManagement.title(_doc.management,
    CurManagement.stage(section, _managementStageId(section, originalTitle, stageId)), originalTitle);
bool tahdirStageArchived(String section, String originalTitle, {String? stageId}) => CurManagement.archived(_doc.management,
    CurManagement.stage(section, _managementStageId(section, originalTitle, stageId)));

TahdirBook? tahdirProjectStaticBook(String section, String stageTitle, int gradeN, TahdirBook b, {String? stageId}) {
  if (b.file.startsWith('dyn:')) {
    // An already-open added-grade route can contain an old projection. Re-project from current identity.
    final st = _stage(section, stageTitle, stageId: _managementStageId(section, stageTitle, stageId));
    if (st == null) return null;
    for (final g in st.grades) {
      for (final current in _booksOf(g, section, st.id)) {
        if (current.file == b.file) return current;
      }
    }
    return null;
  }
  final id = _managementStageId(section, stageTitle, stageId);
  final base = b.subject.split(' - ').first;
  final key = CurManagement.subject(section, id, tahdirDynStaticGradeId(gradeN), base);
  if (tahdirStageArchived(section, stageTitle, stageId: stageId) || CurManagement.archived(_doc.management, key)) return null;
  final shown = CurManagement.title(_doc.management, key, base);
  return TahdirBook('$shown${b.subject.substring(base.length)}', b.lang, b.file, b.term, b.pages);
}

/// Group by the complete managed label, never by splitting a user's edited name.
/// Static and dynamic records retain their original source identity and book title suffix.
String tahdirManagedSubjectBase(String section, String stageTitle, int gradeN, TahdirBook b, {String? stageId}) {
  final id = _managementStageId(section, stageTitle, stageId);
  if (b.file.startsWith('dyn:')) {
    final st = _stage(section, stageTitle, stageId: id);
    for (final g in st?.grades ?? const <CurGrade>[]) {
      for (final j in g.subjects) {
        if (j.books.any((book) => 'dyn:${book.id}' == b.file)) {
          return CurManagement.title(_doc.management, CurManagement.subject(section, id, g.id, j.title), j.title);
        }
      }
    }
  } else {
    final catalog = section != 'school' ? const <TahdirGrade>[] : switch (id) {
      'static:ابتدائي' => tahdirPrimary, 'static:إعدادي' => tahdirPrep,
      'static:ثانوي' => tahdirSec, 'static:البكالوريا المصرية' => tahdirBac, _ => const <TahdirGrade>[]};
    for (final g in catalog.where((g) => g.n == gradeN)) {
      for (final original in g.books.where((original) => original.file == b.file)) {
        final base = original.subject.split(' - ').first;
        return CurManagement.title(_doc.management, CurManagement.subject(section, id, 'static:$gradeN', base), base);
      }
    }
  }
  return b.subject.split(' - ').first; // Legacy, unmanaged item with no catalog identity.
}

List<TahdirBook> _booksOf(CurGrade g, String section, String stageId) {
  if (CurManagement.archived(_doc.management, CurManagement.stage(section, stageId))) return const [];
  // بصمات الكتب الثابتة في نفس الصف: اسم ملف الـPDF، والعنوان المطبَّع + عدد الصفحات.
  // الكتاب المنشور من اللوحة اللي هو نفس الكتاب الثابت بيتشال، عشان ما يظهرش مرتين
  // (شكوى محمد ٢٠٢٦-١٢-٢٠: كورس «فرعون» مكرر).
  final staticFiles = <String>{};
  final staticTitles = <String>{};
  if (section == 'school') {
    final catalog = switch (stageId) {
      'static:ابتدائي' => tahdirPrimary,
      'static:إعدادي' => tahdirPrep,
      'static:ثانوي' => tahdirSec,
      'static:البكالوريا المصرية' => tahdirBac,
      _ => const <TahdirGrade>[],
    };
    final gradeN = _nOf(section, stageId, g);
    for (final sg in catalog.where((x) => x.n == gradeN)) {
      for (final b in sg.books) {
        staticFiles.add(tahdirPdfBasename(b.file));
        staticTitles.add('${tahdirTitleKey(b.subject)}|${b.pages}');
      }
    }
  }
  final seenShas = <String>{};
  final out = <TahdirBook>[];
  for (final j in g.subjects) {
    if (CurManagement.archived(_doc.management, CurManagement.subject(section, stageId, g.id, j.title))) continue;
    for (final b in j.books) {
      final file = 'dyn:${b.id}';
      if (b.status != 'published') continue;
      if (b.id == tahdirPartialEntryId &&
          !(section == 'azhar' && stageId == 'static:ثانوي' && g.id == 'static:1' && j.id == 'az34_motalea_partial_v1')) continue;
      final pages = tahdirDynPageCount[file];
      if (pages == null) continue;
      final base = tahdirPdfBasename(tahdirDynPdfUrls[file] ?? '');
      if (base.isNotEmpty && staticFiles.contains(base)) continue;
      final sha = tahdirDynPdfShas[file] ?? '';
      if (sha.isNotEmpty && !seenShas.add(sha)) continue;
      final title = tahdirJoinedBookTitle(
          CurManagement.title(_doc.management, CurManagement.subject(section, stageId, g.id, j.title), j.title), b.title);
      if (staticTitles.contains('${tahdirTitleKey(title)}|$pages')) continue;
      out.add(TahdirBook(title, 'ar', file, 1, pages));
    }
  }
  return out;
}

CurStage? _stage(String section, String title, {String? stageId}) => (_doc.sections[section] ?? const <CurStage>[])
    .where((s) => stageId != null ? s.id == stageId : s.title == title).firstOrNull;

/// كتب منشورة تحت صف ثابت (رقمه n) في مرحلة بالاسم ده.
List<TahdirBook> tahdirDynBooksFor(String stageTitle, int gradeN, {String section = 'school', String? stageId}) {
  final st = _stage(section, stageTitle, stageId: _managementStageId(section, stageTitle, stageId));
  final g = st?.grades.where((x) => x.id == tahdirDynStaticGradeId(gradeN)).firstOrNull;
  return g == null ? const [] : _booksOf(g, section, st!.id);
}

/// صفوف مضافة (مش من الكتالوج) تحت مرحلة، ومعاها كتبها المنشورة. بتظهر بس لو فيها كتاب منشور.
List<TahdirGrade> tahdirDynGradesFor(String stageTitle, {String section = 'school', String? stageId}) {
  final st = _stage(section, stageTitle, stageId: _managementStageId(section, stageTitle, stageId));
  if (st == null) return const [];
  return [
    for (final g in st.grades)
      if (!g.id.startsWith('static:') && _booksOf(g, section, st.id).isNotEmpty) TahdirGrade(_nOf(section, st.id, g), g.title, _booksOf(g, section, st.id)),
  ];
}

/// مراحل الأزهر: مفاتيحها `static:<اسم المرحلة>` لكنها مش من الكتالوج الثابت،
/// فبتترجع من الشجرة المنشورة زي ما هي (بدون تخطي البادئة `static:`) بصفوفها وكتبها.
List<({String id, String title, List<TahdirGrade> grades})> tahdirAzharStages({CurriculaDoc? doc}) {
  final tree = doc ?? _doc;
  final out = <({String id, String title, List<TahdirGrade> grades})>[];
  for (final s in tree.sections['azhar'] ?? const <CurStage>[]) {
    if (CurManagement.archived(tree.management, CurManagement.stage('azhar', s.id))) continue;
    final gs = [
      for (final g in s.grades)
        if (_booksOf(g, 'azhar', s.id).isNotEmpty)
          TahdirGrade(_nOf('azhar', s.id, g), g.title, _booksOf(g, 'azhar', s.id)),
    ];
    if (gs.isNotEmpty) out.add((id: s.id, title: s.title, grades: gs));
  }
  return out;
}

/// مراحل مضافة (مش من الكتالوج الثابت) في قسم، فيها صفوف عليها كتب منشورة.
List<({String id, String title, List<TahdirGrade> grades})> tahdirDynStages(String section) {
  final out = <({String id, String title, List<TahdirGrade> grades})>[];
  for (final s in _doc.sections[section] ?? const <CurStage>[]) {
    if (s.id.startsWith('static:')) continue;
    final gs = [for (final g in s.grades) if (_booksOf(g, section, s.id).isNotEmpty) TahdirGrade(_nOf(section, s.id, g), g.title, _booksOf(g, section, s.id))];
    if (gs.isNotEmpty) out.add((id: s.id, title: s.title, grades: gs));
  }
  return out;
}

/// Exact current published membership for games. No title/fallback matching.
/// More than one owning subject is ambiguous, so return no membership.
String? tahdirDynGameSubjectId(String section, String stageId, String gradeId, String file) {
  if (!file.startsWith('dyn:') || file.length <= 4) return null;
  final found = <String>[];
  for (final stage in _doc.sections[section] ?? const <CurStage>[]) {
    if (stage.id != stageId || CurManagement.archived(_doc.management,
        CurManagement.stage(section, stageId))) continue;
    for (final grade in stage.grades) {
      if (grade.id != gradeId) continue;
      for (final subject in grade.subjects) {
        if (CurManagement.archived(_doc.management,
            CurManagement.subject(section, stageId, gradeId, subject.title))) continue;
        for (final book in subject.books) {
          if (book.status == 'published' && 'dyn:${book.id}' == file &&
              tahdirDynPageCount.containsKey(file)) found.add(subject.id);
        }
      }
    }
  }
  return found.length == 1 && found.single.isNotEmpty ? found.single : null;
}

String? tahdirDynPdfUrl(String file) => tahdirDynPdfUrls[file];
String? tahdirDynPdfSha(String file) => tahdirDynPdfShas[file];

/// بيبدأ (أو بيجدد) متابعة الهيكل المنشور للحساب الحالي: بيسمع config/curricula_v1 (للمسجلين بس
/// بقواعد config الحالية) وبيحمّل الكتب المنشورة. الشاشات بتندهه مع كل دخول.
/// - مفيش مستخدم داخل: مفيش قفل ولا اشتراك، وأول دخول بعد التسجيل بينده تاني.
/// - نفس الحساب والاشتراك سليم: مفيش أي إجراء.
/// - حساب اتغير أو الاشتراك مات: اشتراك جديد بعد فضّي كاش الحساب السابق بالكامل.
void tahdirDynStart() {
  tahdirDynLoader = _ensure;
  tahdirDynLessonLoader = _ensureLesson;
  // تسجيل مرة واحدة في طبقة الإبطال القانونية: أي تغيير دخول حقيقي بيفضّي الكاش فورًا
  // ومتزامن وقبل أي إشعار للواجهة (من غير دخول شاشة ولا استنى خطأ من فايرستور).
  // وكمان القراءة نفسها متقفلة بالـ epoch، فالأمان مش معتمد على ترتيب التسجيل أصلًا.
  AuthEpoch.registerInvalidator(_onAuthChange);
  // معالج تغيير الدخول بيكمّل الإجراء بنفسه؛ دخول متداخل من listener متزامن بيتجاهل.
  if (_inAuthChange) return;
  final sess = AuthEpoch.capture();
  if (sess == null) {
    // بداية وإحنا مش مسجلين: غير قافلة. لو فيه اشتراك لجلسة قديمة بطلت، نقفله ونفضّي كاشها.
    if (_dynSess != null && !_dynSess!.valid) {
      _dynSub?.cancel();
      _dynSub = null;
      _dynSess = null;
      _started = false;
      _dynFailed = false;
      _clearAccountScoped();
      _bumpRev();
    }
    return;
  }
  if (_started && !_dynFailed && _dynSess != null && _dynSess!.uid == sess.uid && _dynSess!.valid) return;
  _subscribe(sess);
}

/// تغيير دخول حقيقي (خروج، A->B، A->null->A): اقفل اشتراك الحساب فورًا وافضّي كاشه وسجّل
/// الجلب الشغّال كملغي، متزامن، من غير ما تستنى دخول شاشة. لو فيه حساب جديد داخل، اشترك
/// ليه فورًا من نفس المسار. مستحيل يتعاود دخوله من جوه نفسه (capture/_sync ممكن يبلّغوا).
void _onAuthChange() {
  if (_inAuthChange) return;
  _inAuthChange = true;
  try {
    _dynSub?.cancel();
    _dynSub = null;
    _dynSess = null;
    _started = false;
    _dynFailed = false;
    _clearAccountScoped();
    tahdirSourcesInvalidateDyn();
    _bumpRev();
    final sess = AuthEpoch.capture();
    // كاش المنهج الدائم تابع للحساب: أي حساب تاني بيتشال، والحساب الحالي بيفضل.
    unawaited(OfflineDocCache.clearArea(kCurriculaOfflineArea, exceptUid: sess?.uid));
    if (sess != null) _subscribe(sess);
  } finally {
    _inAuthChange = false;
  }
}

void _subscribe(AuthSession sess) {
  _started = true;
  _dynSess = sess;
  _dynFailed = false;
  _dynSub?.cancel();
  _dynSub = null;
  // قبل التحميل الجديد: كاش الحساب السابق بيتشال كله (المقرر الثابت وترقيم الصفوف بيفضلوا).
  _clearAccountScoped();
  _bumpRev();
  // آخر نسخة محفوظة على الجهاز تتطبق فورًا: القسم يفتح أوفلاين قبل ما الشبكة ترد.
  unawaited(_restoreTreeFromCache(sess));
  unawaited(_loadTree(sess));
}

/// الشجرة من الملف الساكن الأول (المشروع التالت) — صفر قراءة فايرستور في الحالة العادية.
/// فايرستور قراءة واحدة بس (`.get()`، مش اشتراك حي) لو الملف الساكن مش متاح.
Future<void> _loadTree(AuthSession sess) async {
  Map<String, dynamic>? data;
  final hooked = testConfigStream != null || testDocGet != null;
  if (!hooked) {
    try {
      data = await PublicCurriculum.tree();
    } catch (_) {
      data = null;
    }
    if (!identical(_dynSess, sess) || !sess.valid) return;
  }
  if (data == null) {
    try {
      if (testConfigStream != null) {
        data = await testConfigStream!().first;
      } else if (testDocGet != null) {
        data = await testDocGet!(CurriculaStore.docId);
      } else {
        data = (await FirebaseFirestore.instance
            .collection('config')
            .doc(CurriculaStore.docId)
            .get())
            .data();
      }
    } catch (_) {
      data = null;
    }
  }
  if (!identical(_dynSess, sess) || !sess.valid) return;
  if (data == null) {
    // مفيش ساكن ومفيش شبكة: آخر نسخة محفوظة على الجهاز.
    await _restoreTreeFromCache(sess);
    if (!identical(_dynSess, sess) || !sess.valid) return;
    _dynFailed = true;
    _bumpRev();
    return;
  }
  await _applyTreeData(sess, data);
}

/// يطبّق شجرة واحدة: يحفظها على الجهاز، يحمّل بيانات الكتب المنشورة، وبعدين يعرضها.
Future<void> _applyTreeData(AuthSession sess, Map<String, dynamic> data) async {
  CurriculaDoc doc;
  try {
    doc = CurriculaDoc.fromMap(data);
  } catch (_) {
    return; // مستند تالف: آخر مستند سليم بيفضل كما هو.
  }
  // [offline-cache] الشجرة بتتحفظ على الجهاز فورًا، قبل تحميل بيانات الكتب.
  unawaited(_cacheTree(sess, data, doc));
  for (final list in doc.sections.values) {
    for (final st in list) {
      for (final g in st.grades) {
        for (final j in g.subjects) {
          for (final b in j.books) {
            if (b.status == 'published') await _loadMeta(b.id, sess);
            if (!sess.valid || !identical(_dynSess, sess)) return;
          }
        }
      }
    }
  }
  if (!sess.valid || !identical(_dynSess, sess)) return;
  _doc = doc;
  _bumpRev();
  // تحديث تاني بعد اكتمال بيانات الكتب (بيشذب المستندات اللي اتشالت من المنشور).
  unawaited(_cacheTree(sess, data, doc));
}

/// فضّي كل حاجة خاصة بالحساب من الكاش الديناميكي. المقرر الثابت وترقيم الصفوف مش بتتلمس.
void _clearAccountScoped() {
  tahdirDynUnits.clear();
  tahdirDynPageCount.clear();
  tahdirDynPdfUrls.clear();
  tahdirDynPdfShas.clear();
  tahdirVerifiedSources.removeWhere((k, v) => k.startsWith('dyn:'));
  _doc = CurriculaDoc.empty;
}

/// نسخة آمنة للتخزين: بيانات فايرستور فيها Timestamp وGeoPoint وDocumentReference مش
/// بتتحول لـJSON، وjsonEncode بيرمي عليها فالكاش كان بيفشل من غير ما يبان سبب.
Object? _jsonSafe(Object? v) {
  if (v == null || v is String || v is num || v is bool) return v;
  if (v is Timestamp) return v.millisecondsSinceEpoch;
  if (v is DateTime) return v.millisecondsSinceEpoch;
  if (v is GeoPoint) return {'lat': v.latitude, 'lng': v.longitude};
  if (v is DocumentReference) return v.path;
  if (v is List) return v.map(_jsonSafe).toList();
  if (v is Map) {
    final out = <String, Object?>{};
    v.forEach((k, val) => out['$k'] = _jsonSafe(val));
    return out;
  }
  return v.toString();
}

/// احفظ الشجرة المنشورة على الجهاز، واشذب بيانات كتب اتشالت من المنشور.
/// الكتاب اللي لسه منشور بيفضل محفوظ، واللي اتشال بيتشال معاه بياناته وبيتساب لحد ما السقف يطرده.
Future<void> _cacheTree(AuthSession sess, Map<String, dynamic>? data, CurriculaDoc doc) async {
  if (testConfigStream != null || testDocGet != null || data == null) {
    debugPrint('[offline-cache] tree SKIP hook=${testConfigStream != null || testDocGet != null} data=${data != null}');
    return;
  }
  final uid = sess.uid;
  final published = <String>{};
  for (final list in doc.sections.values) {
    for (final st in list) {
      for (final g in st.grades) {
        for (final j in g.subjects) {
          for (final b in j.books) {
            if (b.status == 'published') published.add(b.id);
          }
        }
      }
    }
  }
  debugPrint('[offline-cache] tree WRITE uid=$uid published=${published.length} chars=${data.toString().length}');
  await OfflineDocCache.put(kCurriculaOfflineArea, uid, CurriculaStore.docId, _jsonSafe(data));
  debugPrint('[offline-cache] tree WRITTEN published=${published.length} unavailable=${OfflineDocCache.unavailable}');
  if (!sess.valid) return;
  await OfflineDocCache.deleteMissing(kCurriculaOfflineArea, uid, (docId) {
    if (docId == CurriculaStore.docId) return true;
    if (docId.startsWith('curb_')) return published.contains(docId.substring(5));
    for (final id in published) {
      if (docId.startsWith('curr_${id}_')) return true;
    }
    return false;
  });
}

/// طبّق آخر شجرة محفوظة على الجهاز (لو موجودة) عشان القسم يفتح من غير نت.
/// مفيش رجوع لورا: لو الشبكة وصلت الأول، النسخة المحفوظة بتتساقط.
Future<bool> _restoreTreeFromCache(AuthSession sess) async {
  if (testConfigStream != null || testDocGet != null) return false;
  final raw = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, CurriculaStore.docId);
  if (raw == null || !sess.valid || !identical(_dynSess, sess)) return false;
  if (_doc.sections.isNotEmpty) return true;
  final CurriculaDoc doc;
  try {
    doc = CurriculaDoc.fromMap(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return false;
  }
  if (doc.sections.isEmpty) return false;
  for (final list in doc.sections.values) {
    for (final st in list) {
      for (final g in st.grades) {
        for (final j in g.subjects) {
          for (final b in j.books) {
            if (b.status == 'published') await _loadMeta(b.id, sess);
            if (!sess.valid || !identical(_dynSess, sess)) return false;
          }
        }
      }
    }
  }
  if (_doc.sections.isNotEmpty) return true; // الشبكة وصلت أثناء الاسترجاع: الأحدث هو اللي اتعرض.
  _doc = doc;
  _bumpRev();
  return true;
}

Future<void> _loadMeta(String id, AuthSession sess) async {
  final file = 'dyn:$id';
  if (tahdirDynUnits.containsKey(file)) return;
  if(id==tahdirPartialEntryId){
    if(!sess.valid)return;
    tahdirDynUnits[file]=const [TahdirUnit('مقتطف حرفي جزئي',[
      TahdirLesson(tahdirPartialLessonTitle,60,sourceKey:tahdirPartialEntryKey,endPage:60,printedStart:60,printedEnd:60,recordKind:'literal_excerpt',pdfNative:true)])];
    // Actual source PDF page count, not claimed supplied-content coverage.
    tahdirDynPageCount[file]=127;
    return;
  }
  try {
    Map<String, dynamic>? m;
    var online = true;
    try {
      // الملف الساكن الأول (المشروع التالت). مفيش ملف = المسار القديم بالحرف.
      m = testDocGet == null ? await PublicCurriculum.book(id) : null;
      if (m == null) {
        m = testDocGet != null
            ? await testDocGet!('curb_$id')
            : (await FirebaseFirestore.instance.collection('config').doc('curb_$id').get()).data();
      }
    } catch (_) {
      online = false;
      m = null;
    }
    if (m == null && testDocGet == null) {
      // مفيش شبكة: نجرب النسخة المحفوظة على الجهاز.
      final raw = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, 'curb_$id');
      if (raw != null) {
        try { m = jsonDecode(raw) as Map<String, dynamic>; } catch (_) { m = null; }
      }
    } else if (online && m != null && testDocGet == null) {
      unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, 'curb_$id', _jsonSafe(m)));
    }
    // الجلسة بطلت أثناء القراءة: مفيش كتابة في كاش مش تابع للحساب الحالي.
    if (!sess.valid) return;
    if (m == null) return;
    final units = <TahdirUnit>[];
    String? cur;
    var bucket = <TahdirLesson>[];
    for (final l in tahdirDisplayRecords(m)) {
      final u = '${l['u'] ?? ''}';
      if (cur != null && u != cur) { units.add(TahdirUnit(cur.isEmpty ? '${m['title']}' : cur, bucket)); bucket = []; }
      cur = u;
      bucket.add(TahdirLesson('${l['t']}', l['s'] as int, sourceKey:l['sourceKey'] as int?, endPage: l['e'] as int?, recordKind: '${l['recordKind'] ?? ''}', pdfNative: m['curatedSchema']=='curated-content-v1'));
    }
    if (cur != null && bucket.isNotEmpty) units.add(TahdirUnit(cur.isEmpty ? '${m['title']}' : cur, bucket));
    final pageCount = (m['pages'] as num?)?.toInt() ?? 0;
    final url = '${m['pdfUrl'] ?? ''}';
    final sha = '${m['pdfSha'] ?? ''}';
    if (!sess.valid) return; // مراجعة أخيرة قبل الكتابة في الكاش المشترك.
    tahdirDynUnits[file] = units;
    tahdirDynPageCount[file] = pageCount;
    if (url.isNotEmpty) tahdirDynPdfUrls[file] = url;
    if (sha.isNotEmpty) tahdirDynPdfShas[file] = sha;
  } catch (_) {}
}

/// بيبني الكتاب من بيانات الهيكل ومستندات الدروس، أو بيرجّع null لو أي درس ناقص أو تالف
/// أو مختلف عن الهيكل. مفيش كتاب ناقص بيظهر للطالب بصمت، ومفيش حاجة بتتمسح من المنشور.
Map<int, TahdirLessonSource>? tahdirDynAssemble(String file, Map<String, dynamic> meta, List<Map<String, dynamic>?> docs) {
  // الشكل المنشور (publishBook): meta.lessons[i] = {s,e,t,u,sh,i,sig}، ومستند الدرس = {bookId,ord,lessonStart,sig,lesson}.
  // كل الحقول دي لازم تكون موجودة وبالنوع الصح وبالقيمة المتوقعة، وغير كده الكتاب مش كامل.
  final ml = meta['lessons'];
  final bookId = meta['bookId'];
  if (ml is! List || ml.isEmpty || docs.length != ml.length || bookId is! String || bookId.isEmpty) return null;
  if (file != 'dyn:$bookId') return null;
  final lessons = <Map<String, dynamic>>[];
  final keys=<int>{}, recordIds=<String>{};
  int? intOf(Object? v) => v is int ? v : null;
  for (var i = 0; i < ml.length; i++) {
    final m = ml[i], d = docs[i];
    if (m is! Map || d == null) return null;
    final s = intOf(m['s']), e = intOf(m['e']), mi = intOf(m['i']);
    final msig = m['sig'], dsig = d['sig'];
    if (s == null || e == null || e < s || mi != i || m['t'] is! String) return null;
    if (msig is! String || msig.isEmpty || dsig is! String || dsig != msig) return null;
    if (d['bookId'] != bookId || intOf(d['ord']) != i || intOf(d['lessonStart']) != s) return null;
    final raw = d['lesson'];
    if (raw is! String) return null;
    Object? dec;
    try { dec = jsonDecode(raw); } catch (_) { return null; }
    if (dec is! Map<String, dynamic>) return null;
    if (intOf(dec['lessonStart']) != s || intOf(dec['lessonEnd']) != e) return null;
    try {
      final key=tahdirRecordKey(m,s);
      if(key!=tahdirRecordKey(d,s) || key!=tahdirRecordKey(dec,s) ||
         m['sourceRecordId']!=d['sourceRecordId'] || m['sourceRecordId']!=dec['sourceRecordId'] ||
         !keys.add(key) || (m['sourceRecordId']!=null && !recordIds.add(m['sourceRecordId'] as String)))return null;
    }on FormatException{return null;}
    lessons.add(dec);
  }
  try {
    final bookMode = lessons.isNotEmpty && lessons.first['contentMode'] is String ? lessons.first['contentMode'] as String : 'own_wording';
    final book = tahdirBookFromJson({'file': file, 'title': meta['title'], 'contentMode': bookMode, 'lessons': lessons});
    if (book.length != ml.length) return null;
    // درس واحد معطوب مايقفلش الكتاب كله: بيفضل في الخريطة بحالة خطأ، وشاشة الدرس
    // بتعرض سببه، وباقي الدروس بتفتح عادي. سجل مش موجود بالهوية دي = الكتاب نفسه
    // مش متسق، وده بيفضل مرفوض.
    for (final l in ml) {
      final lm = l as Map;
      final key = tahdirRecordKey(lm, lm['s'] as int);
      final source = book[key];
      if (source == null) return null;
      if (source.sourceValidationError.isNotEmpty) {
        debugPrint('tahdir: درس معطوب في $file — index=${lm['i']} '
            'start=${lm['s']} end=${lm['e']} «${lm['t']}» — '
            '${tahdirLessonParseFailures['$file#$key'] ?? 'سبب غير مسجّل'} — '
            'الدروس الأخرى متاحة');
      }
    }
    return book;
  } catch (_) {
    return null;
  }
}

/// يجمّع **درسًا واحدًا** من مستنده بنفس تحقّقات [tahdirDynAssemble] الصارمة
/// (توقيع الهيكل، هوية السجل، الحدود) من غير ما يقرا باقي مستندات الكتاب.
Map<int, TahdirLessonSource>? tahdirDynAssembleOne(String file, Map<String, dynamic> meta, Map<String, dynamic> doc, int index) {
  final ml = meta['lessons'];
  final bookId = meta['bookId'];
  if (ml is! List || bookId is! String || bookId.isEmpty) return null;
  if (file != 'dyn:$bookId') return null;
  if (index < 0 || index >= ml.length) return null;
  int? intOf(Object? v) => v is int ? v : null;
  final m = ml[index];
  if (m is! Map) return null;
  final s = intOf(m['s']), e = intOf(m['e']), mi = intOf(m['i']);
  final msig = m['sig'], dsig = doc['sig'];
  if (s == null || e == null || e < s || mi != index || m['t'] is! String) return null;
  if (msig is! String || msig.isEmpty || dsig is! String || dsig != msig) return null;
  if (doc['bookId'] != bookId || intOf(doc['ord']) != index || intOf(doc['lessonStart']) != s) return null;
  final raw = doc['lesson'];
  if (raw is! String) return null;
  Object? dec;
  try { dec = jsonDecode(raw); } catch (_) { return null; }
  if (dec is! Map<String, dynamic>) return null;
  if (intOf(dec['lessonStart']) != s || intOf(dec['lessonEnd']) != e) return null;
  final int key;
  try {
    key = tahdirRecordKey(m, s);
    if (key != tahdirRecordKey(doc, s) || key != tahdirRecordKey(dec, s) ||
        m['sourceRecordId'] != doc['sourceRecordId'] || m['sourceRecordId'] != dec['sourceRecordId']) return null;
  } on FormatException { return null; }
  try {
    final bookMode = dec['contentMode'] is String ? dec['contentMode'] as String : 'own_wording';
    final book = tahdirBookFromJson({'file': file, 'title': meta['title'], 'contentMode': bookMode, 'lessons': [dec]});
    if (book.length != 1) return null;
    final source = book[key];
    if (source == null) return null;
    if (source.sourceValidationError.isNotEmpty) {
      debugPrint('tahdir: الدرس معطوب في $file#$key — '
          '${tahdirLessonParseFailures['$file#$key'] ?? 'سبب غير مسجّل'} — بيتعرض بخطئه');
    }
    return book;
  } catch (_) {
    return null;
  }
}

/// جلب درس واحد: مستند الهيكل (curb_) + مستند الدرس المفتوح بس.
Future<Map<int, TahdirLessonSource>> _ensureLesson(String file, int identityKey) async {
  if(tahdirIsPartialEntry(file))return const {};
  final sess = AuthEpoch.capture();
  if (sess == null) return const {};
  final id = file.substring(4);
  final fs = FirebaseFirestore.instance.collection('config');
  Map<String, dynamic>? m;
  Map<String, dynamic>? doc;
  var index = -1;
  int? indexOfLesson(Map<String, dynamic> meta) {
    final ml = meta['lessons'];
    if (ml is! List) return null;
    for (var i = 0; i < ml.length; i++) {
      final l = ml[i];
      if (l is! Map) continue;
      final s = l['s'];
      if (s is! int) continue;
      try {
        if (tahdirRecordKey(l, s) == identityKey) return i;
      } on FormatException { continue; }
    }
    return null;
  }
  String docIdOf(Map<String, dynamic> meta, int i) {
    final lm = (meta['lessons'] as List)[i] as Map;
    return 'curr_${id}_${lm['i'] ?? lm['s']}';
  }
  try {
    // الهيكل والدرس من الملف الساكن الأول؛ أي نقص = فايرستور زي الأول.
    m = await PublicCurriculum.book(id);
    if (m == null) m = (await fs.doc('curb_$id').get()).data();
    if (m != null && sess.valid) {
      final i = indexOfLesson(m);
      if (i != null) {
        index = i;
        final docId = docIdOf(m, i);
        doc = await PublicCurriculum.lesson(id, i);
        if (doc == null) doc = (await fs.doc(docId).get()).data();
        if (doc != null) unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, docId, _jsonSafe(doc)));
      }
    }
  } catch (_) {
    m = null;
    doc = null;
    index = -1;
  }
  if (!sess.valid) return const {};
  if (m == null) {
    final rawMeta = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, 'curb_$id');
    if (rawMeta == null) return const {};
    try { m = jsonDecode(rawMeta) as Map<String, dynamic>; } catch (_) { return const {}; }
    final i = indexOfLesson(m);
    if (i != null) {
      index = i;
      final raw = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, docIdOf(m, i));
      if (raw != null) { try { doc = jsonDecode(raw) as Map<String, dynamic>; } catch (_) { doc = null; } }
    }
  }
  if (!sess.valid) return const {};
  if (m == null) return const {};
  // درس مش موجود في الهيكل المنشور: مفيش قراءة ولا خطأ، الشاشة بتتعامل مع غياب المصدر زي الأول.
  if (index < 0) return const {};
  if (doc == null) throw StateError('DYN_LESSON_MISSING');
  final one = tahdirDynAssembleOne(file, m, doc, index);
  if (one == null) throw StateError('DYN_LESSON_INVALID');
  final merged = <int, TahdirLessonSource>{...?tahdirVerifiedSources[file], ...one};
  tahdirVerifiedSources[file] = merged;
  tahdirMarkVerifiedEpoch(file, sess.epoch);
  return merged;
}

Future<Map<int, TahdirLessonSource>> _ensure(String file) async {
  if(tahdirIsPartialEntry(file))return const {}; // Not a whole-book teaching source.
  // جلب عند الطلب من قارئ التحضير: لو الجلسة بطلت أثناء الجلب منرجّع فاضي من غير تخزين،
  // فمفيش مصدر متخزن من شغل حساب قديم.
  final sess = AuthEpoch.capture();
  if (sess == null) return const {}; // مفيش جلب ولا تخزين وإحنا مش مسجلين.
  final id = file.substring(4);
  final fs = FirebaseFirestore.instance.collection('config');
  Map<String, dynamic>? m;
  final docs = <Map<String, dynamic>?>[];
  try {
    // الساكن الأول (المشروع التالت) — صفر قراءات فايرستور لو الكتاب منشور ساكنًا.
    // نفس نمط قارئ الكارت (٥٢٦) وقارئ الدرس (٧٠٢): ساكن → فايرستور → كاش محلي.
    m = await PublicCurriculum.book(id);
    if (m != null && sess.valid) {
      final ls = m['lessons'] as List? ?? const [];
      for (var i = 0; i < ls.length; i++) {
        final l = ls[i];
        if (l is! Map) { docs.add(null); continue; }
        final docId = 'curr_${id}_${l['i'] ?? l['s']}';
        var d = await PublicCurriculum.lesson(id, i);
        d ??= (await fs.doc(docId).get()).data();
        docs.add(d);
        if (d != null) unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, docId, _jsonSafe(d)));
      }
      unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, 'curb_$id', _jsonSafe(m)));
    }
    if (m == null) {
      m = (await fs.doc('curb_$id').get()).data();
      if (m != null && sess.valid) {
        for (final l in (m['lessons'] as List? ?? const [])) {
          if (l is! Map) { docs.add(null); continue; }
          final docId = 'curr_${id}_${l['i'] ?? l['s']}';
          final d = (await fs.doc(docId).get()).data();
          docs.add(d);
          if (d != null) unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, docId, _jsonSafe(d)));
        }
        unawaited(OfflineDocCache.put(kCurriculaOfflineArea, sess.uid, 'curb_$id', _jsonSafe(m)));
      }
    }
  } catch (_) {
    // الشبكة وقعت: نكمّل من النسخة المحفوظة على الجهاز.
    m = null;
    docs.clear();
  }
  if (!sess.valid) return const {};
  if (m == null) {
    final rawMeta = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, 'curb_$id');
    if (rawMeta == null) return const {};
    try { m = jsonDecode(rawMeta) as Map<String, dynamic>; } catch (_) { return const {}; }
    for (final l in (m['lessons'] as List? ?? const [])) {
      if (l is! Map) { docs.add(null); continue; }
      final raw = await OfflineDocCache.read(kCurriculaOfflineArea, sess.uid, 'curr_${id}_${l['i'] ?? l['s']}');
      if (raw == null) { docs.add(null); continue; }
      try { docs.add(jsonDecode(raw) as Map<String, dynamic>); } catch (_) { docs.add(null); }
    }
  }
  if (!sess.valid) return const {};
  final book = tahdirDynAssemble(file, m, docs);
  // كتاب ناقص: بنرجّع خطأ (الشاشة بتعرض حالة "مفيش مصدر" الحالية) وما بنخزّنوش، فالمحاولة الجاية تجرّب تاني.
  if (book == null) throw StateError('DYN_BOOK_INCOMPLETE');
  tahdirVerifiedSources[file] = book;
  tahdirMarkDynFull(file);
  tahdirMarkVerifiedEpoch(file, sess.epoch);
  return book;
}

/// Mixed reviewed records are parts, not all lessons.
bool tahdirHasCuratedParts(String file) => (tahdirDynUnits[file] ?? const <TahdirUnit>[]).any((u)=>u.lessons.any((l)=>l.pdfNative));
String tahdirContentNoun(String file) => tahdirHasCuratedParts(file) ? 'جزء' : 'درس';
String tahdirBookPageNoun(String file) => tahdirHasCuratedParts(file) ? 'صفحة PDF' : 'صفحة';
