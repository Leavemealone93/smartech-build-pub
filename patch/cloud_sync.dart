import 'dart:async';
import 'static_users_index.dart';
import 'dart:convert';
import 'read_stat.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, AppLifecycleState;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;

import '../state.dart';
import '../services/local_snapshot.dart';
import '../services/net_status.dart';
import '../services/service_failure.dart';
import 'firebase_backend.dart';
import '../services/work_cloud.dart';
import '../services/exam_protocol.dart';
import 'top_students.dart';
import '../services/private_load_deadline.dart';
import '../services/bank_static.dart';
import '../services/auth_epoch.dart';
import '../services/student_review_snapshot.dart';
import '../services/offline_cloud_snapshot.dart';
import '../services/exam_offline_cache.dart';
import '../services/public_json.dart';
import '../services/feed_paging.dart';
import '../services/firestore_paging.dart';
import 'paged_collections.dart';

/// نتيجة عملية تحميل دخول واحدة، مرتبطة بالجلسة والجيل ونطاق الملف.
enum LoginLoadStatus { success, partial, ineligible, cancelled, busyJoinTimeout, quotaPaused, timedOut }

class LoginLoadResult {
  final LoginLoadStatus status;
  final String uid;
  final int generation;
  final String scopeSignature;
  final List<String> failureKeys;
  final bool retryable;
  const LoginLoadResult(this.status,
      {this.uid = '',
      this.generation = 0,
      this.scopeSignature = '',
      this.failureKeys = const [],
      this.retryable = false});
}

class _LoginFence {
  final AuthSession session;
  final int generation;
  final String scope;
  const _LoginFence(this.session, this.generation, this.scope);
}

/// عملية تحميل دخول مسجّلة بمالكها الكامل.
class _LoginOp {
  final Future<LoginLoadResult> future;
  final AuthSession session;
  final int generation;
  final Object lockToken;
  const _LoginOp(this.future, this.session, this.generation, this.lockToken);
}

/// نتيجة داخلية للبنية المشتركة: الالتزامات الخاصة تُجمّع (staged) في وضع
/// الدخول ولا تُطبَّق إلا بعد نجاح كامل مع سياج الجلسة/الجيل/النطاق.
class _PullOutcome {
  String end = 'ok'; // ok | busy | joinTimeout | ineligible | cancelled
  /// الدخول ده اتعرض من لقطة الجهاز، واللقطة عدّى عليها أكتر من [staffCacheTtl].
  bool staffCacheStale = false;
  final List<String> errs = [];
  final List<void Function()> staged = [];
  void commit(void Function() m, bool stage) {
    if (stage) {
      staged.add(m);
    } else {
      m();
    }
  }
}

/// نتيجة قراءة نطاق امتحانات واحد (القديم أو المعزول) - للقراءة المتوازية.
class _NsRead {
  final Map<String, Map<String, dynamic>>? rows;
  final Object? error;
  const _NsRead(this.rows, this.error);
}

/// مزامنة الحالة المحلية مع Firestore بحسب الدور:
/// - سحب عند تسجيل الدخول السحابي، ودفع مؤجل (3 ثوانٍ) بعد أي تعديل محلي.
/// - الطالب/ولي الأمر: يدفعوا مستندهم الشخصي فقط ويسحبوا المحتوى العام + سجلاتهم.
/// - الطاقم (مدرّس/مساعد/مدير): دفع وسحب المجموعات حسب صلاحيات القواعد.
/// الأخطاء تتجمع لكل مجموعة من غير ما توقف الباقي.
class CloudSync {
  CloudSync._();
  static Timer? _debounce;
  static Timer? _livePoll;
  /// اشتراكات اللايف الحية: أول دفعة بتقرأ المجموعة مرة، وبعدها اللي اتغيّر بس.
  static StreamSubscription? _liveSessionsSub;
  static StreamSubscription? _liveMessagesSub;
  static StreamSubscription? _reqSub;
  static Map<String, Map<String, dynamic>> _liveSessionsRows = const {};
  static Map<String, Map<String, dynamic>> _liveMessagesRows = const {};
  /// شاشات اللايف المفتوحة حاليًا: السحب الدوري للايف شغال بس لما يكون فيه شاشة مفتوحة.
  static int _liveScreenRefs = 0;
  /// فحص المحتوى العام كل ٣٠ دقيقة: قراءة مستند نسخة واحدة، والسحب الكامل بس لو اتغير.
  static const publicPollInterval = Duration(minutes: 60);
  /// كل قد إيه بنسحب اللايف — بس والشاشة مفتوحة.
  static const livePollInterval = Duration(seconds: 120); // كان ٤٥ث — تقليل حرق الطلبات
  /// في مسار السحب الاحتياطي: الرسايل بتتسحب «الجديد بس»، والسحب الكامل
  /// (للحذف/التعديل) كل الفترة دي — بدل سحب المجموعة كلها كل ٤٥ ثانية.
  static const liveFullReconcile = Duration(minutes: 15);
  static String _liveSince = '';
  static DateTime? _liveFullAt;
  /// المجموعات العامة اللي بتتسحب كاملة وبتتخزن في اللقطة.
  static const publicCollections = LocalSnapshot.publicCollections;
  /// مستند نسخة المحتوى العام: قراءة واحدة تحل محل سحب المجموعات كاملة.
  static const contentVersionDoc = 'content_version';
  /// حد أمان: حتى لو النسخة ما اتغيرتش، سحب كامل كل ٦ ساعات.
  /// حد الأمان لسحب كامل احتياطي. الفحص بالرقم (قراءة واحدة) بيمسك أي تغيير،
  /// فالحد ده شبكة أمان للأجهزة اللي كاشها باظ — كان ٦ ساعات وخلّى كل فتح
  /// بعد ٦ ساعات يسحب المحتوى كله، فبقى ٧ أيام مع بقاء مسار «تحديث كامل» يدوي.
  static const versionSafetyWindow = Duration(days: 7);
  /// صلاحية لقطة الطاقم على الجهاز: خلالها الفتح بيعرض من الجهاز فورًا بدون
  /// سحب للمجموعات الثقيلة. بعدها بنفتح من اللقطة برضه ونسحب في الخلفية.
  static const Duration staffCacheTtl = Duration(minutes: 15);
  /// مستند config الوحيد اللي التطبيق بيحتاجه عند الدخول.
  static const configBootstrapDoc = 'platform';
  /// آخر خطأ في ختم نسخة المحتوى (تشخيص فقط — ما بيوقفش الدفع).
  static String lastVersionBumpError = '';
  static bool _started = false;
  static DateTime? lastPush;
  static DateTime? lastPull;
  static String _lastSyncError = '';
  static String get lastSyncError => _automaticReadsPaused &&
      !_lastSyncError.contains(_quotaPauseNotice)
      ? [_quotaPauseNotice, if (_lastSyncError.isNotEmpty) _lastSyncError].join(' | ')
      : _lastSyncError;
  static set lastSyncError(String value) {
    _lastSyncError = value;
    // التفصيل بيتسجل في الكونسول للتشخيص، والشاشة بتفضل تعرض الجملة العامة.
    if (value.isNotEmpty) {
      // ignore: avoid_print
      print('SMX_SYNC_ERR: $value');
    }
  }

  static bool _pulling = false;
  // Page-local project quota latch. Auth changes must not reset it.
  static bool _automaticReadsPaused = false;
  static bool _automaticReadBusy = false;
  static bool _manualReadBusy = false;
  /// مالكا أقفال القراءة اليدوية (رمز لكل عملية): إزالة عملية قديمة معلّقة
  /// تحرر أقفالها دون أن يمسح finally الخاص بها أقفال مالك جديد.
  static Object? _manualReadOwner;
  static Object? _pullOwner;
  static void _releasePulling(Object token) {
    if (identical(_pullOwner, token)) { _pullOwner = null; _pulling = false; }
  }
  static void _forceReleaseStaleLocks(Object token) {
    if (identical(_manualReadOwner, token)) { _manualReadOwner = null; _manualReadBusy = false; }
    if (identical(_pullOwner, token)) { _pullOwner = null; _pulling = false; }
  }
  static Completer<void>? _automaticReadDone;
  static void _finishAutomaticRead() {
    _automaticReadBusy = false;
    _automaticReadDone?.complete();
    _automaticReadDone = null;
  }
  static const _quotaPauseNotice =
      'توقف التحديث التلقائي بسبب حد القراءة السحابية. البيانات المحفوظة لم تُحذف.';

  /// نوع آخر فشل قراءة — الواجهة بتقراه عشان تفرّق بين «مفيش نت» و«الخدمة مشغولة».
  static ServiceFailureKind lastReadFailureKind = ServiceFailureKind.none;

  /// true لما مزامنة الامتحانات ترجع من الكاش لأن الخدمة مشغولة (429/1027/503).
  /// الواجهة بتعرض شريط «بتشوف آخر نسخة» بدل صفحة فاضية.
  static bool examSyncStale = false;

  static void _readFailed(Object error) {
    lastReadFailureKind = classifyServiceFailure(error, deviceOnline: isOnlineNow());
    // ignore: avoid_print
    print('SMT_FIRESTORE_READ_FAILED: $error');
    if (error is FirebaseException && error.code == 'resource-exhausted') {
      final firstPause = !_automaticReadsPaused;
      _automaticReadsPaused = true;
      lastSyncError = _quotaPauseNotice;
      if (firstPause) appState.displayConfirmedConfig(appState.refresh);
    }
  }

  static bool _beginAutomaticRead() {
    // Background/hidden app: no automatic reads (saves Firestore read quota).
    final lc = WidgetsBinding.instance.lifecycleState;
    if (lc == AppLifecycleState.paused || lc == AppLifecycleState.hidden) return false;
    if (!CloudBackend.enabled || _automaticReadsPaused ||
        _automaticReadBusy || _manualReadBusy || _pulling) return false;
    _automaticReadBusy = true;
    _automaticReadDone = Completer<void>();
    return true;
  }

  static bool _dirty = false;
  static String _readyUid = '';

  /// بصمة آخر حالة معروفة لكل مستند (من نسخة الجهاز بعد آخر سحب ناجح، أو بعد
  /// آخر كتابة مؤكدة). الدفعة بتقارن بيها وبتبعت اللي اتغير بس: المستند المطابق
  /// مش محتاج قراءة ولا كتابة. بتتفضّى مع تغيير الحساب، ومش بتتحفظ على القرص.
  static final Map<String, Map<String, int>> _serverHash = {};
  /// بصمة مستند المستخدم الحالي (مفتاحه uid مش إيميل، فله مدخله الخاص).
  static int? _meHash;
  /// ختم studentUid المعروف لكل محاولة ('' = اتسأل عليه ومفيش ختم). الختم ملك
  /// الخدمة وبيتغيرش، فبنحتفظ بيه في الذاكرة بدل ما نسأل الوركر في كل دفعة.
  static final Map<String, String> _gradeStamps = {};
  /// فوق العدد ده البصمة بتتحسب على كل مستند في كل دفعة وتبقى أغلى من الفايدة
  /// (بنك الأسئلة ١١٬٥١٠): المجموعات الكبيرة بتفضل على سلوكها القديم.
  static const int _hashFilterMaxDocs = 1500;

  /// سلسلة قانونية بمفاتيح مرتبة: نفس المحتوى = نفس البصمة مهما اختلف ترتيب الحقول.
  static Object? _canonicalJson(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: _canonicalJson(v[k])};
    }
    if (v is List) return [for (final e in v) _canonicalJson(e)];
    return v;
  }

  /// بصمة محتوى المستند.
  /// - grades: بدون studentUid (الختم ملك السيرفر وبيتغير لوحده بعد كل حل،
  ///   فلو دخل في البصمة كل دفعة هتبان «متغيرة»).
  /// - users: بدون role/requestedRole (القواعد بتمنع تغييرهما، والدفعة بتشيلهم
  ///   قبل الكتابة، فالمقارنة لازم تكون على نفس الشكل).
  static int _contentHash(String col, Map<String, dynamic> doc) {
    try {
      Map<String, dynamic> view = doc;
      if (col == 'grades') view = Map<String, dynamic>.of(doc)..remove('studentUid');
      if (col == 'users') view = Map<String, dynamic>.of(doc)..remove('role')..remove('requestedRole');
      return jsonEncode(_canonicalJson(view)).hashCode;
    } catch (_) {
      return 0; // قيمة مش قابلة للترميز: نعتبره متغير (الأمان أولى من التوفير)
    }
  }

  /// المستندات اللي اتغيرت فعلًا عن آخر حالة معروفة. لو مفيش مرجع للمجموعة
  /// (أول دفعة بعد الدخول، أو سحب ناقص) بنرجّع الكل — نفس السلوك القديم.
  static Map<String, Map<String, dynamic>> _changedRows(
      String col, Map<String, Map<String, dynamic>> rows) {
    final known = _serverHash[col];
    if (known == null || known.isEmpty) return rows;
    if (rows.length > _hashFilterMaxDocs) return rows;
    return {
      for (final e in rows.entries)
        if (known[e.key] != _contentHash(col, e.value)) e.key: e.value,
    };
  }

  static void _rememberRows(String col, Map<String, Map<String, dynamic>> rows) {
    if (rows.length > _hashFilterMaxDocs) return;
    final h = _serverHash.putIfAbsent(col, () => <String, int>{});
    for (final e in rows.entries) {
      h[e.key] = _contentHash(col, e.value);
    }
  }

  /// يثبّت الحالة المحلية الحالية كمرجع بعد سحب ناجح: اللي على الجهاز وقتها
  /// هو نفسه اللي على السيرفر، فأي تعديل بعده بيبان كفرق.
  static void seedServerBaseline(Iterable<String> cols) {
    try {
      final snap = appState.cloudSnapshot();
      for (final col in cols) {
        final rows = snap[col];
        if (rows == null || rows.length > _hashFilterMaxDocs) continue;
        _serverHash[col] = {
          for (final e in rows.entries) e.key: _contentHash(col, e.value),
        };
      }
      final me = snap['users']?[appState.currentEmail];
      if (me != null) _meHash = _contentHash('users', Map<String, dynamic>.of(me));
      // أختام الدرجات بتيجي مع محاولات العمل المسحوبة من الخدمة: بنحتفظ بيها
      // عشان ما نسألش الوركر عنها تاني.
      for (final e in (snap['work_attempts'] ?? <String, Map<String, dynamic>>{}).entries) {
        final uid = e.value['studentUid'];
        if (uid is String && uid.isNotEmpty) _gradeStamps[e.key] = uid;
      }
    } catch (_) {}
  }

  /// اختبارات فقط: هل فيه مرجع محفوظ للمجموعة؟
  static bool testHasBaseline(String col) => (_serverHash[col]?.isNotEmpty ?? false);
  static Timer? _publicPoll; // ignore: unused_field — اتشال السحب الدوري، الحقل باقي للتوافق
  static Timer? _reqPoll;

  /// الاشتراكات الحية للمحتوى العام: بدل ما نسحب الست مجموعات كل ٥ دقايق
  /// (٧٤ مستند × ٢٨٨ مرة في اليوم لكل جهاز)، فايربيز بيبعت بس المستندات اللي
  /// اتغيّرت. أول دفعة بتقرأ المجموعة مرة واحدة — نفس تكلفة السحب الحالي.
  /// مهلة إعادة فتح الاشتراكات بعد أي خطأ: ١، ٢، ٤، ٨، ١٥، ٣٠ دقيقة وبعدها
  /// تفضل على ٣٠. ونفاد الكوتة بينطّ على ٣٠ دقيقة على طول — إعادة المحاولة
  /// والكوتة مقفولة مش بتجيب حاجة وبتحرق قراءات.
  static Timer? _publicWatchRetry;
  static int _publicWatchRetryStep = -1;
  static const List<int> _publicWatchRetryLadder = [1, 2, 4, 8, 15, 30];

  static final Map<String, StreamSubscription<Map<String, Map<String, dynamic>>>> _publicWatch = {};
  static final Map<String, Map<String, Map<String, dynamic>>> _publicWatchRows = {};
  static final Map<String, Completer<void>> _publicWatchReady = {};

  /// سقف إجمالي لانتظار أول دفعة من كل الاشتراكات في التحميل الأول: ٥ ثواني
  /// للمجموعات الست مع بعض، مش ٢٠ ثانية لكل مجموعة.
  static DateTime? _publicFirstBudgetStart;
  static const Duration _publicFirstBudget = Duration(seconds: 5);

  /// تراجع تصاعدي لمحاولات أول تحميل: كل محاولة سحبة عامة كاملة، فالمحاولة
  /// الثابتة كل ١٠ ثواني بتحرق كوتة Firestore لو التحميل فشل.
  static DateTime _nextFirstLoadAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  static int _firstLoadAttempts = 0;

  /// المجموعات العامة الست: نفس الشكل من القراءة العامة ومن قراءة الدخول.
  static const Set<String> _publicCollections = {
    'teachers', 'courses', 'lessons', 'books', 'novels', 'news',
    // بنك الأسئلة مش هنا: ١١٬٧٧٨ مستند مش بيتحملوا في ملف واحد (بند ٢: bank_static).
    'curriculum_books',
  };

  /// لقطة المحتوى العام من آخر سحبة ناجحة (بلا uid): تسجيل الدخول بعد فتح
  /// التطبيق بثواني كان يعيد قراءة نفس الست مجموعات، فكان الفتح الواحد
  /// بيسحب المحتوى العام مرتين. نعيد استخدام اللقطة لو عمرها أقل من ٣ دقايق.
  static final Map<String, (DateTime, Map<String, Map<String, dynamic>>)> _publicReadCache = {};
  static const Duration _publicReadCacheTtl = Duration(minutes: 3);
  static Future<Map<String, Map<String, dynamic>>> _cachedPublicPull(
      String col, Future<Map<String, Map<String, dynamic>>> Function() fetch,
      {void Function(bool fromStatic)? onStatic}) async {
    final hit = _publicReadCache[col];
    if (hit != null && DateTime.now().difference(hit.$1) < _publicReadCacheTtl) return hit.$2;
    // المحتوى العام الثابت على الـCDN: لو المانيفست مطابق لنسخة فايرستور
    // (وحديث)، المجموعة بتتقرا من الملف — صفر قراءات. أي شك = فايرستور زي الأول.
    final fixed = await PublicJson.rows(col);
    if (fixed != null) {
      onStatic?.call(true);
      _publicReadCache[col] = (DateTime.now(), fixed);
      return fixed;
    }
    // ملف ثابت مش موجود/مرفوض: بنكمّل على فايرستور، وبنعرف إن ده حصل.
    ReadStat.add(0, 'cdn-miss:$col');
    final r = await fetch();
    _publicReadCache[col] = (DateTime.now(), r);
    return r;
  }

  /// أحدث ٥٠ منشور بدل سحب مجموعة news كاملة (سقف ثابت، من غير صفحات).
  static Future<Map<String, Map<String, dynamic>>> _newsLatest() =>
      CloudBackend.pullNewsLatest();

  /// لو الملف الثابت على الـCDN جاب المنشورات كاملة، مفيش داعي لسقف فايرستور.
  static void Function(bool)? _newsStaticHook(String col) => col == 'news'
      ? (bool fromStatic) {
          if (fromStatic) ReadStat.add(0, 'cdn:news');
        }
      : null;

  /// إعدادات المنصة كمستند واحد بدل سحب مجموعة config كاملة: التطبيق بياخد من
  /// السحبة العامة مستند config/platform بس، وباقي مستندات config (كتالوج الكتب
  /// curb_*) بتتقرا مستند-مستند عند فتح الشاشة اللي محتاجاها ومعاها كاش محلي.
  /// سحب المجموعة كاملة كان بيكلف ١٢٧٣ قراءة في كل تسجيل دخول من غير استخدام.
  static Future<Map<String, Map<String, dynamic>>> _platformConfigOnly() async {
    final platform = await CloudBackend.getDocServer('config', 'platform');
    return platform == null ? <String, Map<String, dynamic>>{} : {'platform': platform};
  }
  static int _localRevision = 0;
  static bool Function() _refreshFence({bool edits = true}) {
    final uid = CloudBackend.uid, email = CloudBackend.email;
    final role = appState.role, revision = _localRevision;
    final session = AuthEpoch.capture();
    return () => CloudBackend.uid == uid && CloudBackend.email == email &&
        appState.role == role && (session == null ? !CloudBackend.signedIn : session.valid) &&
        (!edits || revision == _localRevision);
  }

  /// مستندات المستخدمين السحابية (uid -> doc) بعد آخر سحب طاقم - لشاشة إدارة الحسابات.
  static Map<String, Map<String, dynamic>> cloudUsers = {};

  // ===== بنك الأسئلة: تحميل عند الحاجة فقط =====
  static bool _bankLoaded = false;
  static String _bankScope = '';
  /// بنك الأسئلة من الملفات الساكنة: `bank_tree.json` (1,188 درس) + ملف لكل درس
  /// (`bank_lessons/<md5(key)[:24]>.json`). الدروس اللي مالها ملف (٦٣٨) بتتجاب من
  /// فايرستور بالمفاتيح دي بس. أي شك (مانيفست مش مطابق، شجرة فاضية) = null
  /// والندّاد يكمّل بسحب المجموعة زي الأول بالحرف.
  ///
  /// الحل الدائم: توليد الـ٦٣٨ ملف الناقصة في النشرة، وبعدها الفولباك ده مش هيتنفّذ.
  static Future<Map<String, Map<String, dynamic>>?> bankRowsFromStatic() async {
    final tree = await BankStatic.tree();
    if (tree == null) return null;
    final docs = BankStatic.docs(tree);
    if (docs.isEmpty) return null;
    final out = <String, Map<String, dynamic>>{};
    final missing = <String>[];
    for (final key in docs.keys) {
      final lesson = await BankStatic.lesson(key);
      final qs = lesson?['questions'];
      if (lesson == null || qs is! List) {
        missing.add(key);
        continue;
      }
      for (var i = 0; i < qs.length; i++) {
        final q = qs[i];
        if (q is! Map) continue;
        final m = Map<String, dynamic>.from(q);
        final id = '${m['id'] ?? '${key}#$i'}';
        m['id'] = id;
        // حقول الوصف من ملف الدرس — بنك الأسئلة بيرتّب بالمرحلة/المادة/الباب/الدرس.
        m.putIfAbsent('chapter', () => '${lesson['chapter'] ?? ''}');
        m.putIfAbsent('lesson', () => '${lesson['lesson'] ?? ''}');
        m.putIfAbsent('subject', () => '${lesson['subject'] ?? ''}');
        m.putIfAbsent('stage', () => '${lesson['stage'] ?? ''}');
        m.putIfAbsent('ownerId', () => '${lesson['ownerId'] ?? ''}');
        out[id] = m;
      }
    }
    if (missing.isNotEmpty) {
      // الفولباك لفايرستور مش حرج: لو الكوتة/الشبكة وقعت، نكمّل بالملفات
      // الساكنة بدل ما نكسر شاشة بنك الأسئلة.
      try {
        final fromCloud =
            await CloudBackend.pullWhereIn('bank_questions', 'lesson', missing);
        out.addAll(fromCloud);
      } catch (_) {}
    }
    if (out.isEmpty) return null;
    ReadStat.add(0, 'cdn:bank_questions');
    return out;
  }

  static Future<void>? _bankInFlight;
  static String _bankError = '';

  /// نطاق الحساب الحالي — التحميل بيتلغي لو اتغيّر الحساب/الدور/المدرّس المرتبط.
  static String get _bankCurrentScope =>
      '${CloudBackend.uid}|${appState.role.name}|${appState.role == UserRole.assistant ? appState.linkedTeacherEmail : appState.actorId}';

  static bool get bankLoaded => _bankLoaded && _bankScope == _bankCurrentScope;
  static bool get bankLoading => _bankInFlight != null;
  static String get bankLoadError => _bankError;

  /// يسحب بنك الأسئلة مرة واحدة عند أول حاجة له (المدير: الكل، المدرّس
  /// والمساعد: ملكهم بس). آمن للتكرار: محاولة واحدة مشتركة في نفس الوقت.
  static Future<void> ensureBankQuestions({bool force = false}) async {
    if (appState.role == UserRole.none) return;
    final scope = _bankCurrentScope;
    if (!force && _bankLoaded && _bankScope == scope) return;
    // لقطة محلية فيها أسئلة بالفعل = مش محتاجين سحب تاني دلوقتي.
    if (!force && appState.bankQuestions.isNotEmpty) { markBankLoaded(); return; }
    final running = _bankInFlight;
    if (running != null) return running;
    final isAdmin = appState.role == UserRole.admin;
    final owner = appState.role == UserRole.assistant
        ? appState.linkedTeacherEmail
        : appState.actorId;
    if (!isAdmin && owner.isEmpty) return;
    final fut = () async {
      try {
        // الملفات الساكنة الأول (شجرة + ملف لكل درس). أي شك = فايرستور زي الأول.
        final staticRows = await bankRowsFromStatic();
        final rows = staticRows ??
            (isAdmin
                ? await CloudBackend.pullCollection('bank_questions')
                : await CloudBackend.pullWhere('bank_questions', 'ownerId', owner));
        if (_bankCurrentScope != scope) return; // تبدّل الحساب أثناء السحب
        appState.displayConfirmedConfig(
            () => appState.applyCloudSnapshot({'bank_questions': rows}));
        seedServerBaseline(const ['bank_questions']);
        _bankLoaded = true;
        _bankScope = scope;
        _bankError = '';
      } catch (e) {
        _bankError = e is TimeoutException ? 'timeout' : '${e.runtimeType}';
      } finally {
        _bankInFlight = null;
        appState.notifyListeners();
      }
    }();
    _bankInFlight = fut;
    return fut;
  }

  /// بعد أي تعديل محلي على البنك (إضافة/حذف) بنعتبره محمّل عشان ما نعيدش السحب.
  static void markBankLoaded() {
    _bankLoaded = true;
    _bankScope = _bankCurrentScope;
  }

  static bool get _sessionMatches => CloudBackend.signedIn && CloudBackend.email.isNotEmpty && CloudBackend.email == appState.currentEmail.trim().toLowerCase();

  static bool get _isStaff =>
      appState.role == UserRole.admin ||
      appState.role == UserRole.teacher ||
      appState.role == UserRole.assistant;

  static List<String> _pushCols() {
    switch (appState.role) {
      case UserRole.admin:
        return const [
          'teachers',
          'courses',
          'lessons',
          'books',
          'novels',
          'news',
          'attendance',
          'grades',
          'attendance_records',
          'config',
          'live',
          'live_messages',
          'complaints',
          'bank_questions',
          'teacher_links',
          'scheduled_works',
          'work_attempts',
        ];
      case UserRole.teacher:
        return const [
          'courses',
          'lessons',
          'books',
          'news',
          'attendance',
          'grades',
          'attendance_records',
          'live',
          'live_messages',
          'complaints',
          'bank_questions',
          'teacher_links',
          'scheduled_works',
          'work_attempts',
        ];
      case UserRole.assistant:
        // مثل المدرّس في نطاق مدرّسه المرتبط، بدون الأخبار واللايف والدرجات (بدون منح جديدة).
        return const [
          'courses',
          'lessons',
          'books',
          'attendance',
          'attendance_records',
          'live_messages',
          'complaints',
          'bank_questions',
          'teacher_links',
          'scheduled_works',
          'work_attempts',
        ];
      default:
        return const [
          'live_messages',
          'complaints',
          'work_attempts',
        ]; // رسائل شات اللايف: دمج إضافي فقط، لا حذف
    }
  }

  /// نفس سحبة التشغيل الأولى (بدون قراءة إضافية) — بتستنى عليها شاشة الإقلاع
  /// لما مفيش لقطة محفوظة، عشان الإعلانات تبقى معروفة قبل أول فريم للرئيسية.
  static Future<void>? get firstPublicPull => _firstPull;
  static Future<void>? _firstPull;
  static void start() {
    if (_started || !CloudBackend.enabled) return;
    _started = true;
    appState.addListener(_onChanged);
    // المحتوى العام (أخبار/كورسات/دروس/كتب/إعلانات/شركاء) يظهر للجميع بما فيهم الزائر:
    // سحب أولي كامل عند التشغيل، وبعد كده فحص نسخة كل [publicPollInterval].
    // السحب الكامل بس في وضع القياس القديم؛ الافتراضي فحص نسخة أولًا.
    _firstPull = pullPublic(forceFull: ReadStat.legacyLiveReads);
    unawaited(_firstPull!);
    // لو أول تحميل للواجهة العامة اتلغى (مثلًا لأن استعادة الجلسة اشتغلت في نفس الوقت)
    // أو فشل، نعيد المحاولة بتراجع تصاعدي (١٠ث ← ٢٠ ← ٤٠ ← ٨٠ ← ١٦٠ ← ٣٠٠ كحد أقصى)
    // بدل كل ١٠ ثواني: كل محاولة سحبة كاملة، والثابتة كانت بتحرق الكوتة اليومية
    // لو السيرفر واقف. لو قفل الحصة اشتغل ننتظر ٥ دقايق بين المحاولات.
    Timer.periodic(const Duration(seconds: 10), (t) {
      if (appState.homeConfigLoaded) { t.cancel(); return; }
      final now = DateTime.now();
      if (now.isBefore(_nextFirstLoadAttempt)) return;
      unawaited(pullPublic());
      _firstLoadAttempts++;
      final step = _firstLoadAttempts > 5 ? 5 : _firstLoadAttempts;
      var seconds = 10 * (1 << step);
      if (seconds > 300) seconds = 300;
      if (_automaticReadsPaused) seconds = 300;
      // لو الوركر في تهدئة (429/1027) استنى لحد ما تخلص — إعادة المحاولة الفورية بتزيد الحرق.
      final quietUntil = WorkCloud.quietUntil;
      final next = now.add(Duration(seconds: seconds));
      _nextFirstLoadAttempt = quietUntil.isAfter(next) ? quietUntil : next;
    });
    // مفيش سحب دوري كل ٥ دقايق: الاشتراك الحي بيتكفّل بالتحديثات.
    // أول دفعة من الاشتراك هي نفسها أول قراءة للمجموعة، فمفيش قراءة مضاعفة.
    CloudBackend.authChanges().listen((u) {
      // Account-scoped notice: never carried to another account, role or sign-out.
      if (legacyIsolatedQuarantine.isNotEmpty) {
        legacyIsolatedQuarantine = const [];
        appState.displayConfirmedConfig(appState.refresh);
      }
      // Real Auth events invalidate staff-private bank rows even if no explicit
      // AppState.logout() occurred. This is display-only, never a library push.
      appState.displayConfirmedConfig(() => appState.clearPrivateBankQuestions());
      appState.clearParentViewCaches();
      appState.displayConfirmedConfig(() => appState.clearRegistrationReviewState(notify: true));
      _stopReqWatch();
      _readyUid = '';
      _serverHash.clear();
      _meHash = null;
      _gradeStamps.clear();
      // Login explicitly pulls after applying the authenticated profile.
    });
    // اللايف بقى على شاشة اللايف بس (enterLiveScreen/leaveLiveScreen) — مش طول ما التطبيق مفتوح.
    // فحص المحتوى العام: قراءة مستند نسخة واحد، والسحب الكامل بس لو النسخة اتغيرت.
    _publicPoll ??= Timer.periodic(publicPollInterval, (_) => unawaited(pullPublic()));
    // طلبات الإضافة تصل للمدير شبه لحظيًا: فحص كل دقيقة أثناء تسجيل دخوله.
    // كل ١٠ دقايق بدل ٣: طالب جديد يستنى دقايق مش مشكلة، والكوتة أهم.
    _reqPoll ??= Timer.periodic(const Duration(seconds: 600), (_) {
      // الاشتراك الحي شغال = مش محتاجين السحب الكامل ده خالص.
      if (_reqSub != null) return;
      if (CloudBackend.signedIn && appState.role == UserRole.admin)
        unawaited(_pullRegistrationRequests());
    });
  }

  /// قرار السحب العام: هل لازم ننزّل المجموعات الستة كاملة؟
  /// يتخطى السحب بس لو اللقطة المحلية كاملة، والنسخة المحلية = نسخة السيرفر،
  /// وعدّى أقل من [versionSafetyWindow] على آخر سحب كامل. أي شك = سحب كامل.
  static bool shouldPullPublicContent({
    required int? localVersion,
    required int? remoteVersion,
    required bool snapshotComplete,
    required DateTime? lastFullPull,
    required DateTime now,
  }) {
    if (!snapshotComplete) return true;
    if (localVersion == null || remoteVersion == null) return true;
    if (localVersion != remoteVersion) return true;
    if (lastFullPull == null) return true;
    if (now.difference(lastFullPull) >= versionSafetyWindow) return true;
    return false;
  }

  /// مجموعات المحتوى العام اللي تتسحب في تسجيل الدخول: اللي رقمها اتغيّر بس،
  /// وكودات التفعيل للمدير دايمًا. `live_messages` مش هنا: بتتقرا عند فتح شاشة
  /// اللايف باشتراك حي، وسحبها في كل دخول كان بيكلّف كل رسايل اللايف.
  static Set<String> loginPublicCollectionsToPull({
    required Set<String> changed,
    required bool isAdmin,
  }) =>
      {
        ...changed.where(publicCollections.contains),
        if (isAdmin) 'codes',
      };

  /// قرار فحص النسخة نفسه: الفحص بيتخطى لو اللقطة كاملة وآخر فحص ناجح كان
  /// أقل من [publicPollInterval]. السحب اليدوي أو غياب اللقطة بيفرضوا الفحص.
  static bool publicCheckDue({
    required DateTime? lastCheck,
    required bool snapshotComplete,
    required DateTime now,
    bool force = false,
  }) {
    if (force) return true;
    if (!snapshotComplete) return true;
    if (lastCheck == null) return true;
    if (now.difference(lastCheck) >= publicPollInterval) return true;
    return false;
  }

  /// خريطة أرقام المجموعات (`m` في مستند النسخة). فاضية = مستند نسخة قديم.
  static Map<String, int> _asVersionMap(Object? raw) {
    if (raw is! Map) return const <String, int>{};
    final out = <String, int>{};
    raw.forEach((k, v) {
      final n = _asVersion(v);
      if (n != null) out['$k'] = n;
    });
    return out;
  }

  /// أي مجموعات عامة لازم تتنزّل دلوقتي؟
  /// رقم لكل مجموعة: بننزّل اللي رقمه اتغير بس. أي شك (لقطة ناقصة، رقم مفقود،
  /// مستند نسخة قديم بلا خريطة، أو عدّى حد الأمان) = سحب كامل زي الأول.
  static Set<String> publicCollectionsToPull({
    required int? localVersion,
    required int? remoteVersion,
    required Map<String, int> localVersions,
    required Map<String, int> remoteVersions,
    required bool snapshotComplete,
    required DateTime? lastFullPull,
    required DateTime now,
    bool forceFull = false,
  }) {
    if (forceFull) return publicCollections;
    if (!snapshotComplete) return publicCollections;
    if (lastFullPull == null) return publicCollections;
    if (now.difference(lastFullPull) >= versionSafetyWindow)
      return publicCollections;
    if (remoteVersions.isEmpty) {
      // مستند النسخة القديم: رقم واحد لكل المحتوى — نفس السلوك السابق.
      if (localVersion == null || remoteVersion == null) return publicCollections;
      return localVersion == remoteVersion
          ? const <String>{}
          : publicCollections;
    }
    final out = <String>{};
    for (final col in publicCollections) {
      if (localVersions[col] != remoteVersions[col]) out.add(col);
    }
    return out;
  }

  /// «تحديث كامل لكل الأجهزة»: يرفع رقم كل مجموعة عامة مرة واحدة، فأي جهاز
  /// بيسحب المحتوى كامل في أول فتح بعده — مسار نجاة لجهاز كاشه باظ من غير
  /// ما نستنى حد الأمان. المدير بس (القواعد بتمنع غيره).
  static Future<int> forceFullPublicRefresh() async {
    if (!CloudBackend.signedIn) throw StateError('Not signed in');
    final n = await CloudBackend.bumpPublicContentVersion(cols: publicCollections);
    _publicReadCache.clear();
    return n;
  }

  /// رقم النسخة ممكن يرجع int أو نص حسب مين كتبه.
  static int? _asVersion(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}');
  }

  /// شاشة اللايف بتبلّغ هنا عند الفتح. اشتراك حي واحد بدل سحب المجموعتين كل
  /// [livePollInterval]، مهما كان عدد الشاشات المفتوحة (العدّاد بيمنع تشغيل أكتر
  /// من اشتراك). الاشتراك بيقرا المجموعة مرة واحدة وبعدها المستندات اللي اتغيّرت بس.
  static void enterLiveScreen() {
    if (_liveScreenRefs++ != 0) return;
    _liveSince = '';
    _liveFullAt = null;
    if (!CloudBackend.signedIn) { _startLivePoll(); return; }
    _startLiveWatch();
  }

  /// اشتراك حي على المجموعتين. أي فشل (حصة/صلاحية/شبكة) بيرجع للسحب الدوري
  /// القديم بنفس السلوك بالظبط، فالشاشة ما بتقفش.
  static void _startLiveWatch() {
    _livePoll?.cancel();
    _livePoll = null;
    _liveSessionsRows = const {};
    _liveMessagesRows = const {};
    void onError(Object e) {
      _readFailed(e);
      _stopLiveWatch();
      _startLivePoll();
    }
    try {
      _liveSessionsSub = CloudBackend.watchCollection('live').listen((rows) {
        _liveSessionsRows = rows;
        _applyLiveRows();
      }, onError: onError);
      // رسائل اللايف: اشتراك بحد (٢٠ رسالة) بدل الاشتراك على المجموعة كلها —
      // كان بيسحب كل رسائل كل الحصص من الأول في كل فتحة للشاشة.
      _liveMessagesSub = CloudBackend.watchCollectionLimited('live_messages',
              limit: FeedPaging.pageSize)
          .listen((rows) {
        _liveMessagesRows = rows;
        _applyLiveRows();
      }, onError: onError);
    } catch (e) {
      onError(e);
    }
  }

  static void _stopLiveWatch() {
    final a = _liveSessionsSub, b = _liveMessagesSub;
    _liveSessionsSub = null;
    _liveMessagesSub = null;
    _liveSessionsRows = const {};
    _liveMessagesRows = const {};
    if (a != null) unawaited(a.cancel());
    if (b != null) unawaited(b.cancel());
  }

  /// الاشتراكين مستقلين: بنطبّق آخر نسخة من الاتنين مع بعض، فرسالة وصلت قبل
  /// جلستها ما تضيعش لما الجلسة توصل بعدها.
  static void _applyLiveRows() {
    if (!_sessionMatches) return;
    if (_automaticReadsPaused) { _stopLiveWatch(); return; }
    final refreshCurrent = _refreshFence();
    if (!refreshCurrent()) return;
    final sessions = _liveSessionsRows, messages = _liveMessagesRows;
    if (sessions.isEmpty && messages.isEmpty) return;
    appState.displayConfirmedConfig(
        () => appState.applyLiveMerge(sessions, messages));
  }

  static void _startLivePoll() {
    _livePoll ??= Timer.periodic(livePollInterval, (_) {
      if (CloudBackend.signedIn) unawaited(_pullLiveLight());
    });
  }

  /// شاشة اللايف بتبلّغ هنا عند الخروج: آخر شاشة تقفل = الاشتراك يقف خالص.
  static void leaveLiveScreen() {
    if (_liveScreenRefs == 0) return;
    _liveScreenRefs--;
    if (_liveScreenRefs > 0) return;
    _stopLiveWatch();
    _livePoll?.cancel();
    _livePoll = null;
    _liveSince = '';
    _liveFullAt = null;
  }

  /// للاختبارات: هل السحب الدوري الاحتياطي للايف شغال دلوقتي؟
  static bool get testLivePollingActive => _livePoll != null;

  /// للاختبارات: هل الاشتراك الحي للايف مفتوح دلوقتي؟
  static bool get testLiveWatchActive =>
      _liveSessionsSub != null || _liveMessagesSub != null;

  static bool _acceptingConfirmedRecord = false;
  /// Updating local UI from an acknowledged write must not start a library push.
  static void acceptConfirmedNovel(Novel novel) {
    _acceptingConfirmedRecord = true;
    try {
      if (!appState.novels.any((n) => n.id == novel.id)) {
        appState.addNovel(novel);
      }
    } finally { _acceptingConfirmedRecord = false; }
  }

  /// A local edit made while a pull held _pulling raised _dirty but scheduled no push.
  /// Called after the pull releases (and after the staged login sets _readyUid).
  static void _schedulePendingPush() {
    if (_dirty && CloudBackend.signedIn && _readyUid == CloudBackend.uid && _sessionMatches) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 3), () => unawaited(pushNow()));
    }
  }

  static void _onChanged() {
    if (_acceptingConfirmedRecord) return;
    if (appState.displayOnlyCloudRefresh) return;
    _localRevision++;
    if (!_sessionMatches || _readyUid != CloudBackend.uid) return;
    _dirty = true;
    if (_pulling) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () => unawaited(pushNow()));
  }

  /// سحب المحتوى العام فقط - يعمل للزائر بدون تسجيل دخول ولكل الأدوار المسجلة.
  /// لا يمسح تعديلات محلية لم تُدفع بعد (_dirty)، ولا يلمس مجموعات الطاقم الخاصة.
  /// إعادة محاولة يدوية من زر الرئيسية: تصفّر علم الفشل وتسحب من جديد.
  static Future<void> retryPublicNow() async {
    appState.clearPublicHomeConfigFailed();
    // سحب يدوي من المستخدم: بيفرض فحص النسخة حتى لو عدّى أقل من ساعة.
    await pullPublic(forceCheck: true);
  }

  /// يفتح اشتراكًا حيًا للمجموعة (مرة واحدة لكل جلسة) ويرجّع أول دفعة.
  /// لو الاشتراك ما جابش بيانات، بنرجع للسحب المباشر — نفس سلوك النهاردة بالظبط.
  static Future<Map<String, Map<String, dynamic>>> _publicRows(String col) async {
    _ensurePublicWatch(col);
    final ready = _publicWatchReady[col];
    if (ready != null && !ready.isCompleted) {
      final start = _publicFirstBudgetStart ??= DateTime.now();
      final left = _publicFirstBudget - DateTime.now().difference(start);
      if (left > Duration.zero) {
        await ready.future.timeout(left, onTimeout: () {});
      }
    }
    final rows = _publicWatchRows[col];
    // مجموعة فاضية من الكاش المحلي مش دليل: بنرجع للسحب المباشر بدل ما نمسح
    // المحتوى اللي على الشاشة.
    if (rows != null && rows.isNotEmpty) return rows;
    return CloudBackend.pullPublicCollection(col);
  }

  static void _ensurePublicWatch(String col) {
    // الاشتراك الحي على مجموعة كاملة = قراءة كل مستنداتها في كل فتح/إعادة اتصال.
    // مقفول افتراضيًا؛ فحص النسخة هو اللي بيجيب التغييرات. `?live=1` للقياس بس.
    if (!ReadStat.legacyLiveReads) return;
    if (_publicWatch.containsKey(col) || !CloudBackend.enabled || _automaticReadsPaused) return;
    final ready = Completer<void>();
    _publicWatchReady[col] = ready;
    try {
      _publicWatch[col] = CloudBackend.watchPublicCollection(col).listen(
        (rows) {
          _publicWatchRows[col] = rows;
          if (!ready.isCompleted) ready.complete();
          // قفل الحصة أو تعديل محلي شغّال: ما نطبّقش تحديث خارجي على حالة معدَّلة.
          if (_automaticReadsPaused || _dirty) return;
          final refreshCurrent = _refreshFence();
          if (!refreshCurrent()) return;
          if (rows.isEmpty) return;
          final one = <String, Map<String, Map<String, dynamic>>>{col: rows};
          appState.displayConfirmedConfig(() => appState.applyCloudSnapshot(one));
          unawaited(LocalSnapshot.savePublic(collections: one));
        },
        onError: (Object e) {
          // نقفل الاشتراكات، نسيب الكاش معروض، ونجدول إعادة فتح بمهلة.
          if (!ready.isCompleted) ready.complete();
          final quota = e is FirebaseException && e.code == 'resource-exhausted';
          _readFailed(e);
          _stopPublicWatch();
          _schedulePublicWatchRetry(quota: quota);
        },
      );
    } catch (_) {
      if (!ready.isCompleted) ready.complete();
      _stopPublicWatch();
    }
  }

  static void _schedulePublicWatchRetry({bool quota = false}) {
    _publicWatchRetry?.cancel();
    _publicWatchRetryStep = quota ? _publicWatchRetryLadder.length - 1 : _publicWatchRetryStep + 1;
    if (_publicWatchRetryStep >= _publicWatchRetryLadder.length) {
      _publicWatchRetryStep = _publicWatchRetryLadder.length - 1;
    }
    final minutes = _publicWatchRetryLadder[_publicWatchRetryStep];
    _publicWatchRetry = Timer(Duration(minutes: minutes), () => unawaited(_reopenPublicWatch()));
  }

  /// إعادة فتح الاشتراكات بعد المهلة: لو الكوتة مقفولة بنعمل قراءة واحدة
  /// خفيفة كل ٣٠ دقيقة بدل سحب كامل، وأول ما ترجع بنفك القفل ونفتح من جديد.
  static Future<void> _reopenPublicWatch() async {
    if (_publicWatch.isNotEmpty) return;
    if (_automaticReadsPaused) {
      try {
        await CloudBackend.getPublicDoc('config_public', 'home');
        _automaticReadsPaused = false;
        lastSyncError = '';
      } catch (e) {
        _readFailed(e);
        _schedulePublicWatchRetry(
            quota: e is FirebaseException && e.code == 'resource-exhausted');
        return;
      }
    }
    _publicWatchRetryStep = -1;
    await pullPublic();
    // لو الاشتراكات ما فتحتش (التطبيق في الخلفية أو قراءة شغالة)، بندول
    // المحاولة تاني بدل ما نقف خالص.
    if (_publicWatch.isEmpty) _schedulePublicWatchRetry();
  }

  /// يقفل كل الاشتراكات الحية (نفاد كوتة، خروج، أو التخلص من الخدمة).
  static void _stopPublicWatch() {
    for (final s in _publicWatch.values) { unawaited(s.cancel()); }
    _publicWatch.clear();
    _publicWatchReady.clear();
  }

  /// واجهة عامة للإغلاق من شاشة/خدمة بتخلص.
  static void stopPublicWatch() {
    _publicWatchRetry?.cancel();
    _publicWatchRetry = null;
    _publicWatchRetryStep = -1;
    _stopPublicWatch();
  }

  static Future<void> pullPublic({bool forceFull = false, bool forceCheck = false}) async {
    if (_dirty || !_beginAutomaticRead()) return;
    _pulling = true;
    final refreshCurrent = _refreshFence();
    // A silent SDK read can remain pending forever. Fail the initial display,
    // not the transport: keep the busy lock until that read really settles.
    var firstHomeFlightExpired = false;
    bool flightCurrent() => !firstHomeFlightExpired && refreshCurrent();
    final firstHomeDeadline = appState.homeConfigLoaded ? null : Timer(
      const Duration(seconds: 30),
      () {
        // Public-home display readiness is page-wide, not account-private.
        // Ordinary auth settlement must not cancel its terminal feedback.
        // Data adoption remains fenced separately by flightCurrent().
        if (appState.homeConfigLoaded) return;
        firstHomeFlightExpired = true;
        appState.displayConfirmedConfig(() => appState.markPublicHomeConfigFailed(lastReadFailureKind));
      },
    );
    try {
      // نافذة الفحص: جوّه الساعة وباللقطة الكاملة، الفتح الدافي بيقرا من لقطة
      // الجهاز بالكامل — مفيش قراءة للرئيسية ولا للأوائل ولا لفحص النسخة.
      final ({
        int? version,
        Map<String, int> versions,
        DateTime? lastFullPull,
        DateTime? lastCheck,
        bool complete
      }) meta = forceFull
          ? (
              version: null,
              versions: const <String, int>{},
              lastFullPull: null,
              lastCheck: null,
              complete: false
            )
          : await LocalSnapshot.readSyncMeta();
      final checkDue = publicCheckDue(
        lastCheck: meta.lastCheck,
        snapshotComplete: meta.complete,
        now: DateTime.now(),
        force: forceFull || forceCheck,
      );
      // إعدادات الواجهة أولًا قبل المجموعات: الرئيسية تكتمل بأسرع قراءة،
      // وبعد نجاحها تُحفظ لقطة الجهاز حتى تفتح منها المرات القادمة فورًا.
      var homeConfirmed = false;
      int? earlyVersion;
      if (!checkDue) {
        // جوّه النافذة: الرئيسية من اللقطة المحلية، ومفيش قراءة.
        homeConfirmed = meta.complete;
      } else {
      // تقليل القراءات: مستند النسخة أولًا (قراءة واحدة). لو النسخة ما اتغيرتش
      // ومن قرينا الإعدادات في آخر ٦ ساعات، منقراهاش تاني — الفحص الفاضي بقى
      // قراءة واحدة في الساعة بدل ثلاث.
      try {
        final v = await CloudBackend.getPublicDoc('config_public', contentVersionDoc);
        earlyVersion = _asVersion(v?['v']);
      } catch (e) { _readFailed(e); }
      if (!flightCurrent() || _automaticReadsPaused) return;
      final homeDue = _lastHomeRead == null ||
          DateTime.now().difference(_lastHomeRead!) >= const Duration(hours: 6);
      if (!homeDue && earlyVersion != null && meta.complete && earlyVersion == meta.version) {
        // مفيش جديد ومفيش داعي نقرا الإعدادات: صفر قراءات زيادة.
        homeConfirmed = true;
      } else {
      try {
        final home = await CloudBackend.getPublicDoc('config_public', 'home');
        if (!flightCurrent()) return;
        firstHomeDeadline?.cancel();
        if (home != null) appState.displayConfirmedConfig(() => appState.applyPublicHomeConfig(home));
        else appState.displayConfirmedConfig(() => appState.applyPublicHomeConfigAbsent());
        // الرئيسية وحدها لا تكفي لإزالة وسم «لقطة»: المجموعات ما زالت من الجهاز حتى تنجح كلها.
        homeConfirmed = true;
        _lastHomeRead = DateTime.now();
        // An explicit empty ads list is a confirmed deletion, not a fallback.
        unawaited(LocalSnapshot.savePublic(home: home, homeAbsent: home == null));
      } catch (e) { _readFailed(e); if (flightCurrent()) appState.displayConfirmedConfig(() => appState.markPublicHomeConfigFailed(lastReadFailureKind)); }
      }
      }
      if (!flightCurrent() || _automaticReadsPaused) return;
      // فحص النسخة: قراءة واحدة بتقول إذا كان المحتوى اتغير، بدل سحب ٧٤ مستند.
      // مستند النسخة بيرفعه المدير بعد أي نشر؛ لو مش موجود أو القراءة فشلت
      // بنسحب كامل — السلوك القديم هو الاحتياطي دايمًا.
      // والفحص نفسه بيتخطى لو آخر فحص ناجح عدّى أقل من ساعة: المحتوى العام
      // بيتقرأ من لقطة الجهاز، والتحديث بالسحب اليدوي أو بعد الساعة.
      int? remoteVersion;
      var remoteVersions = const <String, int>{};
      if (checkDue) {
        // الزائر (مش مسجّل): مفيش قراءة `content_version` من فايرستور خالص —
        // رقم النسخة من المانيفست الثابت. قبل كده كان بيقرا فايرستور الأول،
        // ولما يرجع 429 بيتقفل السحب كله والملفات الثابتة ما بتتطلبش أبدًا.
        if (!CloudBackend.signedIn) {
          final manV = await PublicJson.warmUp();
          if (manV != null) {
            remoteVersion = manV;
            ReadStat.add(0, 'cdn:manifest-version');
          } else {
            ReadStat.add(0, 'cdn:manifest-missing');
          }
        } else if (earlyVersion != null) {
          remoteVersion = earlyVersion;
        } else {
          try {
            final v = await CloudBackend.getPublicDoc('config_public', contentVersionDoc);
            remoteVersion = _asVersion(v?['v']);
            remoteVersions = _asVersionMap(v?['m']);
          } catch (e) { _readFailed(e); }
          if (!flightCurrent()) return;
        }
      }
      // نسخة فايرستور المرجعية: الملفات الثابتة تُقبل بس لو نفس رقم النسخة.
      PublicJson.expectVersion(remoteVersion);
      BankStatic.expectVersion(remoteVersion);
      final colsToPull = !checkDue
          ? const <String>{}
          : publicCollectionsToPull(
              localVersion: meta.version,
              remoteVersion: remoteVersion,
              localVersions: meta.versions,
              remoteVersions: remoteVersions,
              snapshotComplete: meta.complete,
              lastFullPull: meta.lastFullPull,
              now: DateTime.now(),
              forceFull: forceFull,
            );
      final pullNeeded = colsToPull.isNotEmpty;
      final data = <String, Map<String, Map<String, dynamic>>>{};
      _publicFirstBudgetStart = null;
      if (pullNeeded) {
        // الزائر ومصدره ملفات ثابتة: إيقاف قراءات فايرستور (429) مش سبب يمنع
        // السحب من الـCDN. المسجّل زى ما هو بالحرف.
        final staticVisitor = !CloudBackend.signedIn && PublicJson.hasVersion;
        for (final col in colsToPull) {
          if (!flightCurrent()) break;
          if (_automaticReadsPaused && !staticVisitor) break;
          try {
            data[col] = await _cachedPublicPull(
              col,
              () => col == 'news' ? _newsLatest() : _publicRows(col),
              onStatic: _newsStaticHook(col),
            );
          } catch (e) { _readFailed(e); }
        }
        if (!flightCurrent()) return;
        if (data.isNotEmpty) {
          appState.displayConfirmedConfig(() => appState.applyCloudSnapshot(data));
          unawaited(LocalSnapshot.savePublic(collections: data));
        }
      }
      // تأكيد المجموعات: اللقطة محلية كاملة + كل اللي طلبناه في السحبة دي نجح.
      final collectionsConfirmed = meta.complete && data.length == colsToPull.length;
      if (checkDue && !_automaticReadsPaused) {
        // وقت آخر فحص ناجح: الفتحة الجاية خلال الساعة بتقرا المحتوى العام من الجهاز.
        unawaited(LocalSnapshot.saveSyncMeta(lastCheck: DateTime.now()));
      }
      if (pullNeeded && collectionsConfirmed) {
        final mergedVersions = <String, int>{...meta.versions};
        for (final col in data.keys) {
          final rv = remoteVersions[col];
          if (rv != null) mergedVersions[col] = rv;
        }
        unawaited(LocalSnapshot.saveSyncMeta(
          version: remoteVersion,
          versions: mergedVersions,
          lastFullPull: colsToPull.length == publicCollections.length
              ? DateTime.now()
              : meta.lastFullPull,
        ));
      }
      if (_automaticReadsPaused) {
        // قفل الحصة أوقف السحب قبل اكتماله: أظهر حالة فشل صادقة بدل مؤشر تحميل لا ينتهي. لا قراءات/إعادة محاولة/فك قفل هنا.
        appState.displayConfirmedConfig(() => appState.markPublicHomeConfigFailed(lastReadFailureKind));
        return;
      }
      if (checkDue) {
      try {
        // Same document and null semantics as TopStudents.load(), but errors
        // must reach the quota latch and the result must pass the refresh fence.
        final top = await CloudBackend.getPublicDoc('config_public', 'top_students');
        if (!flightCurrent()) return;
        topStudents.apply(top);
        // الوسم يزول فقط لما كل جزء معروض من اللقطة (الرئيسية، المجموعات الست، الأوائل) اتأكد في هذه السحبة.
        if (homeConfirmed && collectionsConfirmed) appState.displayConfirmedConfig(() => appState.clearPublicSnapshotUnconfirmed());
        unawaited(LocalSnapshot.savePublic(top: top, topAbsent: top == null));
      } catch (e) { _readFailed(e); }
      }
    } finally {
      firstHomeDeadline?.cancel();
      _finishAutomaticRead();
      _pulling = false;
      // تعديل محلي حصل أثناء السحب: أعد جدولة دفعه حتى لا يضيع.
      if (_dirty && CloudBackend.signedIn && _readyUid == CloudBackend.uid) {
        _debounce?.cancel();
        _debounce = Timer(
          const Duration(seconds: 3),
          () => unawaited(pushNow()),
        );
      }
    }
  }

  static Future<void> _pullRegistrationRequests() async {
    if (!_sessionMatches || appState.role != UserRole.admin || !_beginAutomaticRead()) return;
    final refreshCurrent = _refreshFence();
    try {
      // الاشتراك أولًا: أول دفعة منه هي نفسها قراءة المجموعة كاملة، وبنطبّقها.
      // قبل كده كنا بنسحب المجموعة كاملة وبعدين نفتح الاشتراك (اللي بيعيد قراءتها
      // كاملة تاني) = قراءتين لنفس المجموعة في كل مرة.
      if (_ensureReqWatch(applyFirst: true)) return;
      final requests = await CloudBackend.pullCollection('registration_requests');
      if (!refreshCurrent()) return;
      appState.displayConfirmedConfig(() => appState.applyRegistrationRequests(requests));
    } catch (e) { _readFailed(e); }
    finally { _finishAutomaticRead(); }
  }

  /// اشتراك حي على طلبات التسجيل للمدير. بيرجع true لو الاشتراك اتفتح (أو كان
  /// مفتوح)، وساعتها أول دفعة منه هي مصدر البيانات: مفيش سحب كامل قبلها.
  static bool _ensureReqWatch({bool applyFirst = false}) {
    if (_reqSub != null) return true;
    if (!CloudBackend.signedIn || appState.role != UserRole.admin) return false;
    var first = true;
    try {
      _reqSub = CloudBackend.watchCollection('registration_requests').listen(
        (rows) {
          final isFirst = first;
          first = false;
          if (!_sessionMatches || _automaticReadsPaused) return;
          if (appState.role != UserRole.admin) return;
          // مسار السحب اليدوي طبّق نفس المحتوى قبل فتح الاشتراك: نتخطى أول دفعة
          // تطبيقًا (القراءة اتحسبت على العميل بأي حال).
          if (isFirst && !applyFirst) return;
          final refreshCurrent = _refreshFence();
          if (!refreshCurrent()) return;
          appState.displayConfirmedConfig(
              () => appState.applyRegistrationRequests(rows));
        },
        onError: (Object e) { _readFailed(e); _stopReqWatch(); },
        cancelOnError: true,
      );
      return true;
    } catch (e) { _stopReqWatch(); return false; }
  }

  static void _stopReqWatch() {
    final s = _reqSub;
    _reqSub = null;
    if (s != null) unawaited(s.cancel());
  }

  /// للاختبارات: هل اشتراك طلبات التسجيل مفتوح دلوقتي؟
  static bool get testRegistrationWatchActive => _reqSub != null;

  static Future<void> _pullLiveLight() async {
    if (!_sessionMatches || !_beginAutomaticRead()) return;
    final refreshCurrent = _refreshFence();
    try {
      // الجلسات: مستند لكل حصة — سحب كامل رخيص ومحتاجه للعرض.
      final sessions = await CloudBackend.pullCollection('live');
      if (!refreshCurrent() || _automaticReadsPaused) return;
      // الرسايل: الجديد بس بعد آخر وقت شفناه. السحب الكامل (للحذف/التعديل)
      // مرة أول ما الشاشة تفتح، وبعدين كل [liveFullReconcile] — مش كل ٤٥ ثانية.
      final due = _liveFullAt == null ||
          DateTime.now().difference(_liveFullAt!) >= liveFullReconcile;
      final Map<String, Map<String, dynamic>> messages;
      if (due || _liveSince.isEmpty) {
        // أول قراءة: أحدث صفحة (٢٠ رسالة) بدل المجموعة كلها. الأقدم بيتقرا
        // لما المستخدم يطلبه من شاشة الحصة.
        messages = (await appState.livePager.next()).docs;
        _liveFullAt = DateTime.now();
      } else {
        messages = await CloudBackend.pullCollectionSince(
            'live_messages', 'at', _liveSince);
      }
      if (!refreshCurrent()) return;
      for (final e in messages.entries) {
        final at = '${e.value['at'] ?? ''}';
        if (at.compareTo(_liveSince) > 0) _liveSince = at;
      }
      appState.displayConfirmedConfig(
          () => appState.applyLiveMerge(sessions, messages));
    } catch (e) { _readFailed(e); }
    finally { _finishAutomaticRead(); }
  }

  /// يربط الدرجات وسجلات الحضور بـ uid الطالب وuid ولي أمره قبل الدفع (للطاقم).
  /// دليل المستخدمين عبر الوركر بأقل صلاحية (المدرّس: طلابه المرتبطون فقط)؛ يسقط إلى السحب المباشر عند فشل الوركر.
  static Future<Map<String, Map<String, dynamic>>?>
  _pullUsersDirectory({void Function(Object)? onError}) async {
    try {
      final j = await WorkCloud.call('users/directory', {}, timeout: const Duration(seconds: 100));
      final list = j['users'];
      if (list is! List) {
        onError?.call(StateError('Users directory response missing'));
        return null;
      }
      final out = <String, Map<String, dynamic>>{};
      for (final u in list) {
        if (u is Map && u['uid'] != null) {
          final m = Map<String, dynamic>.of(u.cast<String, dynamic>());
          m.remove('uid');
          out['${u['uid']}'] = m;
        }
      }
      return out;
    } catch (e) {
      onError?.call(e);
      // البند ٣: لو دليل المستخدمين من الوركر وقع (1027/حصة/شبكة)، لوحة التحكم
      // تقرا من ملف ساكن بدل ما تفضل فاضية. الملف بيتنشر مع الموقع:
      // static/users_index.json — نفس شكل رد الوركر.
      try {
        final fallback = await StaticUsersIndex.load();
        if (fallback != null && fallback.isNotEmpty) return fallback;
      } catch (_) {
        // مفيش ملف ساكن كمان — نرجّع null زي الأول.
      }
      return null;
    }
  }

  /// ختم studentUid للدرجات اللي لسه من غير ختم — بدون سحب مجموعة work_attempts.
  /// الختم ملك الخدمة: بنجيبه من الوركر (`grades/resolve`) للي محتاج بس، مش من
  /// بريد ذاتي التعديل. قبل كده كانت كل دفعة بتسحب المجموعة كاملة (أكبر مصدر
  /// قراءات في الدفعة)، ودلوقتي بتقرا صفر مستندات من فايرستور هنا.
  static Future<void> _enrichWithUids(
    Map<String, Map<String, Map<String, dynamic>>> snap,
  ) async {
    final grades = snap['grades'] ?? <String, Map<String, dynamic>>{};
    if (grades.isEmpty) return;
    final localAttempts = snap['work_attempts'] ?? <String, Map<String, dynamic>>{};
    // اللي عنده ختم معروف (من السحب أو من سؤال سابق) بيتكتب على طول. واللي
    // محاولته المحلية معروفة ومش مُسلَّمة أو مش متصحّحة مش هيتدفع أصلًا.
    final missing = <String>[];
    for (final e in grades.entries) {
      final stamp = e.value['studentUid'];
      if (stamp is String && stamp.isNotEmpty) continue;
      final known = _gradeStamps[e.key];
      if (known != null) {
        if (known.isNotEmpty) e.value['studentUid'] = known;
        continue;
      }
      final local = localAttempts[e.key];
      if (local != null &&
          (local['submittedAt'] == '' || local['grade'] is! num)) continue;
      missing.add(e.key);
    }
    if (missing.isEmpty) return;
    final stillCurrent = _refreshFence(edits: false);
    final owner = appState.contentOwnerId;
    for (var start = 0; start < missing.length; start += 4) {
      if (!stillCurrent() || !_sessionMatches || appState.contentOwnerId != owner) {
        throw StateError('Grade identity resolution session changed');
      }
      final end = start + 4 < missing.length ? start + 4 : missing.length;
      final result = await WorkCloud.call('grades/resolve', {'attemptIds': missing.sublist(start, end)});
      if (!stillCurrent() || !_sessionMatches || appState.contentOwnerId != owner) {
        throw StateError('Grade identity resolution session changed');
      }
      final resolved = result['attempts'];
      if (resolved is! Map) throw StateError('Grade identity response missing');
      for (final e in resolved.entries) {
        if (e.value is! Map) continue;
        if (!missing.sublist(start, end).contains(e.key)) continue;
        final row = grades['${e.key}'];
        final uid = (e.value as Map)['studentUid'];
        final stamp = uid is String ? uid : '';
        _gradeStamps['${e.key}'] = stamp; // '' = اتسأل ومفيش ختم
        if (row != null && stamp.isNotEmpty) row['studentUid'] = stamp;
      }
      // اللي الوركر مردش عليه خالص: بنسجّل إنه اتسأل عشان ما نكررش السؤال كل دفعة.
      for (final id in missing.sublist(start, end)) {
        _gradeStamps.putIfAbsent(id, () => '');
      }
    }
  }

  static Future<void> pushNow() async {
    _readCache.clear();
    _publicReadCache.clear();
    if (!_sessionMatches || _pulling || _readyUid != CloudBackend.uid)
      return;
    final attemptPushSession=AuthEpoch.capture();
    final errs = <String>[];
    final gradeWriteCurrent = _refreshFence(edits: false);
    final gradeWriteOwner = appState.contentOwnerId;
    try {
      var snap = appState.cloudSnapshot();
      if (_isStaff) {
        // تأمين روابط المحتوى المدفوع بيتنادى بس لما المحتوى نفسه اتغير: كان
        // بيتنادى مع كل دفعة (نداء لكل درس/كتاب/رواية مدفوعة) من غير داعي.
        final contentDirty = ['courses', 'lessons', 'books', 'novels']
            .any((c) => _changedRows(c, snap[c] ?? <String, Map<String, dynamic>>{}).isNotEmpty);
        if (contentDirty) {
          // روابط المحتوى المدفوع تُرفع لتخزين السيرفر أولًا؛ النسخ العامة في Firestore تُخزّن بدونها.
          // اللقطة تُبنى من جديد بعد تأكيد الأسرار حتى تُضمَّن العناصر المؤمَّنة حديثًا في نفس الدورة.
          try {
            await appState.pushContentSecrets();
            snap = appState.cloudSnapshot();
          } catch (e) {
            errs.add('content_secrets: $e');
            snap = appState.cloudSnapshot();
          }
        }
        // الإثراء بعد بناء اللقطة النهائية: لو اتعمل قبل إعادة البناء تُفقد أختام studentUid/parentUid.
        // وبيتنادى بس لما الدرجات اتغيرت فعلًا.
        if (_changedRows('grades', snap['grades'] ?? <String, Map<String, dynamic>>{}).isNotEmpty) {
          try {
            await _enrichWithUids(snap);
          } catch (e) {
            errs.add('enrich: $e');
          }
        }
      }
      var publicContentChanged = false;
      final changedPublicCols = <String>{};
      for (final col in _pushCols()) {
        if (!_sessionMatches || _readyUid != CloudBackend.uid) return;
        try {
          if (col == 'config') {
            final patch = appState.pendingConfigPatch();
            if (patch.isNotEmpty) {
              await CloudBackend.pushConfigPatch(
                patch,
                appState.publicHomeConfig().keys.toSet(),
              );
              appState.acknowledgeConfigPatch(patch);
            }
            continue;
          }
          if (col == 'attendance' || col == 'attendance_records')
            continue; // Attendance is service-owned.
          var docs = snap[col] ?? {};
          // الطالب يدفع رسائله المتغيرة محليًا فقط: الدفعة ذرية، ودفع رسالة متزامنة سلفًا يُعتبر تعديلًا ممنوعًا بالقواعد فيُسقط الدفعة كلها.
          if (col == 'bank_questions' && appState.role != UserRole.admin) {
            docs = {
              for (final e in docs.entries)
                if (e.value['ownerId'] == appState.contentOwnerId)
                  e.key: e.value,
            };
          }
          if (col == 'teacher_links' && appState.role != UserRole.admin) {
            docs = {
              for (final e in docs.entries)
                if (e.key == appState.contentOwnerId) e.key: e.value,
            };
          }
          if (col == 'scheduled_works' && appState.role != UserRole.admin) {
            docs = {
              for (final e in docs.entries)
                if (e.value['ownerId'] == appState.contentOwnerId)
                  e.key: e.value,
            };
          }
          if (col == 'work_attempts' && appState.role != UserRole.admin) {
            docs = {
              for (final e in docs.entries)
                if (appState.role == UserRole.student
                    ? e.value['studentId'] == appState.actorId
                    : e.value['ownerId'] == appState.contentOwnerId)
                  e.key: e.value,
            };
          }
          // المحتوى العام (كورسات/دروس/كتب/روايات/أخبار): غير المدير يدفع مستنداته المملوكة فقط
          // حتى لا يكتب نسخة محلية قديمة فوق نشر أحدث من مدير أو مدرّس آخر.
          if (['courses', 'lessons', 'books', 'novels', 'news'].contains(col) &&
              appState.role != UserRole.admin) {
            docs = {
              for (final e in docs.entries)
                if (e.value['ownerId'] == appState.contentOwnerId)
                  e.key: e.value,
            };
          }
          if (col == 'live_messages' && appState.role == UserRole.student) {
            docs = {
              for (final e in docs.entries)
                if (e.value['authorId'] == appState.actorId &&
                    appState.liveMessageDirty(e.key))
                  e.key: e.value,
            };
          }
          if (col == 'work_attempts' && appState.role != UserRole.student) {
            continue; /* grades use acknowledged service writes */
          }
          // الدفعة تكتب اللي اتغير بس: المستند المطابق لآخر حالة معروفة على
          // السيرفر مش محتاج قراءة (أرشيف/منشور) ولا كتابة.
          docs = _changedRows(col, docs);
          if (docs.isEmpty) continue;
          // المحذوف يفضل محذوف: لا ندفع مستندًا أُرشف على السيرفر (حذفه مدير/مدرّس)
          // وإلا أعادت نسخة محلية قديمة نشره من تلقاء نفسها.
          if (['teachers', 'courses', 'lessons', 'books', 'novels', 'news'].contains(col)) {
            try {
              final archived = await CloudBackend.pullArchivedIds(col);
              if (archived.isNotEmpty)
                docs = {
                  for (final e in docs.entries)
                    if (!archived.contains(e.key)) e.key: e.value,
                };
            } catch (_) {}
          }

          if (col == 'work_attempts' && appState.role == UserRole.student) {
            for (final e in docs.entries.where(
              (e) => e.value['submittedAt'] == '',
            )) {
              if(attemptPushSession==null||!attemptPushSession.valid||!_sessionMatches)return;
              final saved=await appState.saveWorkCloudById('${e.value['workId']}',e.key,attemptPushSession);
              if(!attemptPushSession.valid||!_sessionMatches)return;
              if(!saved)errs.add('work_attempts: draft save not confirmed');
              if(saved)_rememberRows('work_attempts',{e.key:e.value});
            }
          } else if (col == 'grades') {
            // Isolated-exam (v2_) results are service-owned (work_attempts_v2 and
            // grades_v2). The legacy grades mirror never carries them, so they are
            // neither identity-stamped nor pushed, and are not counted as unresolved.
            docs = {
              for (final e in docs.entries)
                if (!isolatedExamId('${e.value['workId'] ?? ''}')) e.key: e.value,
            };
            // Exact source/user verification in rules costs document accesses.
            // Four distinct-student mirrors fit the tested request budget;
            // larger batches can be rejected despite every row being valid.
            final unresolved = docs.entries.where((e) =>
                e.value['studentUid'] is! String ||
                (e.value['studentUid'] as String).isEmpty).length;
            if (unresolved > 0) errs.add('grades: $unresolved identity stamp(s) unresolved; existing mirrors preserved');
            final entries = docs.entries.where((e) =>
                e.value['studentUid'] is String &&
                (e.value['studentUid'] as String).isNotEmpty).toList(growable: false);
            for (var start = 0; start < entries.length; start += 4) {
              if (!gradeWriteCurrent() ||
                  appState.contentOwnerId != gradeWriteOwner ||
                  !_sessionMatches || _readyUid != CloudBackend.uid) return;
              final end = start + 4 < entries.length ? start + 4 : entries.length;
              final chunk = Map<String, Map<String, dynamic>>.fromEntries(entries.sublist(start, end));
              await CloudBackend.pushCollection(col, chunk);
              _rememberRows(col, chunk);
            }
          } else if (col == 'scheduled_works') {
            // Published works are immutable. Do not let a harmless serialization
            // difference on an old work reject the batch containing a new exam.
            // Isolated-exam rows (v2_) never go to the legacy collection (it rejects
            // them and its reader fails on a foreign namespace). Legacy rows are
            // still pushed unchanged.
            final legacyDocs = {
              for (final e in docs.entries)
                if (!isolatedExamId(e.key)) e.key: e.value,
            };
            if (legacyDocs.isNotEmpty) {
              // المدير: بنقرا المستندات اللي بندفعها بس بدل سحب كل الأعمال
              // المنشورة قبلها (نفس القرار، قراءات بعدد اللي بندفعه).
              final existing = appState.role == UserRole.admin
                  ? await CloudBackend.pullDocsByIds(col, legacyDocs.keys)
                  : await CloudBackend.pullWhere(
                      col,
                      'ownerId',
                      appState.contentOwnerId,
                    );
              for (final e in legacyDocs.entries) {
                if (!shouldPushScheduledWork(existing[e.key], e.value)) continue;
                // One refused row must not stop the other rows. The error stays
                // visible in lastSyncError and the row is not hidden.
                try {
                  await CloudBackend.pushCollection(col, {e.key: e.value});
                  _rememberRows(col, {e.key: e.value});
                } catch (x) {
                  errs.add('scheduled_works/${e.key}: $x');
                }
              }
            }
            // Unpublished isolated drafts are saved to their own namespace
            // (scheduled_exams_v2, owner-readable, rules allow create/update only
            // while unpublished). Published isolated rows are service-owned and
            // never written here. Unknown state (failed read) writes nothing.
            final draftDocs = {
              for (final e in docs.entries)
                if (isolatedExamId(e.key) && e.value['published'] != true)
                  e.key: e.value,
            };
            if (draftDocs.isNotEmpty) {
              Map<String, Map<String, dynamic>>? existingV2;
              try {
                existingV2 = appState.role == UserRole.admin
                    ? await CloudBackend.pullDocsByIds(
                        isolatedWorkCollection, draftDocs.keys)
                    : await CloudBackend.pullWhere(
                        isolatedWorkCollection,
                        'ownerId',
                        appState.contentOwnerId,
                      );
              } catch (x) {
                errs.add('$isolatedWorkCollection: $x');
              }
              if (existingV2 != null) {
                for (final e in draftDocs.entries) {
                  final cur = existingV2[e.key];
                  if (!shouldPushIsolatedDraft(cur, e.value)) continue;
                  try {
                    await CloudBackend.pushCollection(
                        isolatedWorkCollection, {e.key: e.value});
                    _rememberRows(isolatedWorkCollection, {e.key: e.value});
                  } catch (x) {
                    errs.add('$isolatedWorkCollection/${e.key}: $x');
                  }
                }
              }
            }
          } else {
            final written = await CloudBackend.pushCollection(col, docs);
            if (written > 0) {
              // بنثبّت بصمة اللي اتكتب فعلًا بس (الدفعة الواحدة بحد ٤٠٠ مستند).
              final done = <String, Map<String, dynamic>>{};
              var i = 0;
              for (final e in docs.entries) {
                if (i++ >= written) break;
                done[e.key] = e.value;
              }
              _rememberRows(col, done);
            }
            if (written > 0 && publicCollections.contains(col)) {
              publicContentChanged = true;
              changedPublicCols.add(col);
            }
          }
          if (col == 'live_messages')
            appState.markLiveMessagesPushed(docs.keys);
        } catch (e) {
          errs.add('$col: $e');
        }
      }
      // ختم نسخة المحتوى العام: التطبيقات التانية بتقرأ الرقم (قراءة واحدة) وتعرف
      // إن فيه جديد من غير سحب المجموعات. القواعد بتسمح بالكتابة للمدير بس،
      // وفشل الختم ما يوقفش الدفع — حد الأمان ٦ ساعات بيغطيه.
      if (publicContentChanged && appState.role == UserRole.admin) {
        try {
          // أرقام المجموعات اللي اتغيرت بس: الطالب بينزّل اللي اتغير، مش كل حاجة.
          await CloudBackend.bumpPublicContentVersion(cols: changedPublicCols);
        } catch (e) { lastVersionBumpError = '$e'; }
      }
      // مستند المستخدم الحالي فقط - بدون role/requestedRole (القواعد تمنع تغييرهما ذاتيًا)
      final me = snap['users']?[appState.currentEmail];
      if (me != null && _sessionMatches && _readyUid == CloudBackend.uid) {
        final safe = Map<String, dynamic>.of(me)
          ..remove('role')
          ..remove('requestedRole');
        // مستندي أنا: بيتدفع بس لما يتغير عن آخر حالة معروفة.
        if (_meHash != _contentHash('users', safe)) {
          try {
            await CloudBackend.pushCollection('users', {CloudBackend.uid: safe});
            _meHash = _contentHash('users', safe);
          } catch (e) {
            errs.add('users: $e');
          }
        }
      }
      if (errs.isEmpty) {
        lastPush = DateTime.now();
        lastSyncError = '';
        _dirty = false;
      } else {
        lastSyncError = errs.join(' | ');
      }
    } catch (e) {
      lastSyncError = '$e';
    }
  }

  /// صفوف أعمال المدرّس/المدير من النطاقين: القديم والمعزول v2. كل نطاق ناجح
  /// يستبدل صفوفه فقط؛ فشل نطاق يُبقي صفوفه الحالية ولا يحذف النطاق الآخر.
  /// Isolated-id (v2_) rows found inside the LEGACY scheduled_works response.
  /// They are never merged into legacy rows and never deleted; this list is the
  /// visible record of them (diagnostics / status surfaces read it).
  static List<String> legacyIsolatedQuarantine = const [];
  /// قرار الدفع لصف امتحان مجدول: المنشور على السيرفر ما بيتبدلش أبدًا.
  /// موجود في دالة لوحده عشان يختبر، والقراءة بقت للمستند نفسه مش للمجموعة.
  static bool shouldPushScheduledWork(
          Map<String, dynamic>? existing, Map<String, dynamic> incoming) =>
      existing?['published'] != true;

  /// قرار الدفع لمسودة معزولة: المنشور أو المؤرشف ما بيتبدلش، والمطابق بالظبط
  /// ما بيتدفعش تاني. null = مفيش نسخة على السيرفر، فبتتدفع.
  static bool shouldPushIsolatedDraft(
      Map<String, dynamic>? existing, Map<String, dynamic> incoming) {
    if (existing == null) return true;
    if (existing['published'] == true || existing['archived'] == true) {
      return false;
    }
    return !exactExamDocument(incoming, existing);
  }

  static Future<Map<String,Map<String,dynamic>>> _staffExamRows(String legacy,String isolated,bool admin,String owner,List<String> errs, {PrivateLoadDeadline? deadline, void Function(void Function())? stageCommit}) async {
    Future<T> read<T>(Future<T> Function() start) => deadline == null ? start() : deadline.read(start);
    var rows=Map<String,Map<String,dynamic>>.from(appState.cloudSnapshot()[legacy]??{});
    final works=isolated=='scheduled_exams_v2';
    var foreign=<String,Map<String,dynamic>>{};
    // النطاقان مستقلان: يُقرآن معًا ثم يُدمجان بنفس الترتيب (القديم ثم v2).
    final nsReads = await Future.wait<_NsRead>([
      for(final v2 in [false,true])
        () async {
          final col=v2?isolated:legacy;
          try{
            return _NsRead(await read(() => admin?CloudBackend.pullCollection(col):CloudBackend.pullWhere(col,'ownerId',owner)), null);
          }catch(e){
            if (deadline != null && !deadline.active) rethrow;
            return _NsRead(null, e);
          }
        }(),
    ]);
    for(final v2 in [false,true]){
      final ns=nsReads[v2?1:0];
      if(ns.error!=null){_readFailed(ns.error!);errs.add('${v2?isolated:legacy}: ${ns.error}');continue;}
      final fresh=ns.rows!;
      if(works&&!v2){
        // Quarantine, do not fail the whole legacy read: legitimate legacy rows keep
        // refreshing, foreign-namespace rows stay untouched on the server.
        foreign={for(final e in fresh.entries)if(isolatedExamId(e.key))e.key:e.value};
        rows=mergeExamNamespace(rows,{for(final e in fresh.entries)if(!isolatedExamId(e.key))e.key:e.value},isolated:false);
      }else{
        // Unpublished isolated drafts not yet saved to the cloud must survive a
        // successful read (they exist only on this device until the draft push).
        final localDrafts={if(v2&&works)for(final e in rows.entries)if(isolatedExamId(e.key)&&e.value['published']!=true&&!fresh.containsKey(e.key))e.key:e.value};
        rows=mergeExamNamespace(rows,fresh,isolated:v2);
        rows={...rows,...localDrafts};
      }
    }
    if(works && (deadline == null || deadline.active)){
      final nextQuarantine=(foreign.keys.toList()..sort());
      final changedQuarantine=nextQuarantine.length!=legacyIsolatedQuarantine.length||!nextQuarantine.every(legacyIsolatedQuarantine.contains);
      void applyQuarantine() {
        legacyIsolatedQuarantine=nextQuarantine;
        if(changedQuarantine)appState.displayConfirmedConfig(appState.refresh);
      }
      if(stageCommit != null) { stageCommit(applyQuarantine); } else { applyQuarantine(); }
    }
    return rows;
  }

  /// مزامنة امتحانات الطالب من النطاقين: /sync القديم و /v2/sync المعزول.
  /// كل نطاق يُدمج في مفاتيحه فقط؛ لا نطاق يمحو الآخر.
  static Future<Map<String,Map<String,Map<String,dynamic>>>> _studentExamSync(List<String> errs, {PrivateLoadDeadline? deadline}) async {
    Future<T> read<T>(Future<T> Function() start) => deadline == null ? start() : deadline.read(start);
    final cache=appState.cloudSnapshot();
    examSyncStale=false;
    var works=Map<String,Map<String,dynamic>>.from(cache['scheduled_works']??{});
    var attempts=Map<String,Map<String,dynamic>>.from(cache['work_attempts']??{});
    var links=Map<String,Map<String,dynamic>>.from(cache['lesson_exam_links']??{});
    var ids=appState.communityWorkIds.toList();
    final extra=<String,Map<String,Map<String,dynamic>>>{};
    for(final v2 in [false,true]){
      try{
        final remote=await read(() => WorkCloud.call(v2?'v2/sync':'sync',{}));
        if(v2&&remote['protocol']!=isolatedExamProtocol)throw StateError('Invalid exam protocol');
        final w=protocolRows(remote['scheduled_works']),a=protocolRows(remote['work_attempts']);
        final lessonLinks=v2?protocolRows(remote['lesson_exam_links']):null;
        final freshIds=remote['community_work_ids'];if(freshIds is! List||freshIds.any((id)=>id is! String||isolatedExamId(id)!=v2))throw StateError('Invalid exam audience namespace');
        works=mergeExamNamespace(works,w,isolated:v2);
        attempts=mergeExamNamespace(attempts,a,isolated:v2);
        ids=[for(final id in ids)if(isolatedExamId(id)!=v2)id,...freshIds];
        if(v2&&lessonLinks!=null)links=lessonLinks;
        if(!v2){for(final col in ['teacher_links','attendance','attendance_records'])if(remote[col] is Map)extra[col]={for(final e in (remote[col] as Map).entries)'${e.key}':Map<String,dynamic>.from(e.value as Map)};}
      }catch(e){
        // 429/1027 أو خدمة مشغولة = الخدمة نفسها واقفة، مش جلسة بايظة:
        // نكمل بآخر نسخة محفوظة بدل ما نرمي استثناء يوقّع التحميل كله.
        final busy = e is WorkQuotaException ||
            classifyServiceFailure(e, deviceOnline: isOnlineNow()) == ServiceFailureKind.busy ||
            '$e'.contains('1027');
        if (!busy && deadline != null && !deadline.active) rethrow;
        _readFailed(e);
        if (busy) examSyncStale = true;
        errs.add('${v2?'v2/':''}sync: $e');
      }
    }
    return {'scheduled_works':works,'work_attempts':attempts,'lesson_exam_links':links,'community_work_ids':{for(final id in ids)id:<String,dynamic>{}},...extra};
  }

  /// كتابة ملف المدرّس العام مباشرة على السيرفر (قراءة-دمج-كتابة):
  /// يحافظ على باقي الحقول كما هي على السيرفر حتى يمر شرط القواعد الذي يسمح للمدرّس/المساعد
  /// بتعديل روابط التواصل والنبذة والصورة فقط. يرجع null عند النجاح أو نص الخطأ.
  static Future<String?> pushTeacherSocials(AcademyTeacher t) async {
    if (!CloudBackend.signedIn) return 'غير مسجل الدخول';
    try {
      final server = await CloudBackend.getDoc('teachers', t.id);
      final cur = server[t.id];
      if (cur == null || cur['archived'] == true) return 'ملف المدرّس محذوف أو غير موجود';
      final merged = Map<String, dynamic>.of(cur);
      merged['facebook'] = t.facebook;
      merged['instagram'] = t.instagram;
      merged['tiktok'] = t.tiktok;
      merged['whatsapp'] = t.whatsapp;
      merged['bio'] = t.bio;
      if (t.photoUrl != null) merged['photoUrl'] = t.photoUrl;
      await CloudBackend.pushCollection('teachers', {t.id: merged});
      return null;
    } catch (e) {
      return '$e';
    }
  }

  /// Review refresh must not wait for unrelated library/config collections.
  /// No offline fallback: current server audience and exact attempt are required.
  static Future<({ScheduledWork work, WorkAttempt attempt, bool Function() current})>
      pullStudentReview(String workId, String attemptId) async {
    if (!_sessionMatches || appState.role != UserRole.student) {
      throw StateError('سجل دخولك كطالب من جديد');
    }
    final current = _refreshFence(edits: false);
    final uid = CloudBackend.uid, email = CloudBackend.email;
    final remote = await WorkCloud.call(isolatedExamId(workId)?'v2/sync':'sync', {})
        .timeout(const Duration(seconds: 15));
    if (!current() || !_sessionMatches || appState.role != UserRole.student) {
      throw StateError('تغيرت جلسة الدخول. افتح المراجعة من جديد');
    }
    if(isolatedExamId(workId)){
      final legacy=await WorkCloud.call('sync',{}).timeout(const Duration(seconds:15));
      if(!current())throw StateError('تغيرت جلسة الدخول. افتح المراجعة من جديد');
      remote['teacher_links']=legacy['teacher_links'];
    }
    final data = studentReviewSnapshot(remote, uid: uid, email: email,
        workId: workId, attemptId: attemptId);
    if(isolatedExamId(workId))data['lesson_exam_links']=protocolRows(remote['lesson_exam_links']);
    final cached=appState.cloudSnapshot();
    for(final col in ['scheduled_works','work_attempts']) {data[col]=mergeExamNamespace(Map<String,Map<String,dynamic>>.from(cached[col]??{}),Map<String,Map<String,dynamic>>.from(data[col]??{}),isolated:isolatedExamId(workId));}
    final oldIds=appState.communityWorkIds.where((id)=>isolatedExamId(id)!=isolatedExamId(workId));
    data['community_work_ids']!.addAll({for(final id in oldIds)id:<String,dynamic>{}});
    appState.displayConfirmedConfig(() => appState.applyCloudSnapshot(data));
    // Bind the validated pair synchronously. A concurrent older general pull
    // must not replace this review's objects between completion and navigation.
    final work = appState.visibleWorks.where((w) => w.id == workId).firstOrNull;
    final attempt = work == null ? null : appState.attemptsFor(work)
        .where((a) => a.id == attemptId && a.submitted).firstOrNull;
    if (work == null || attempt == null || !current()) {
      throw StateError('المراجعة غير متاحة لهذه المحاولة الآن');
    }
    return (work: work, attempt: attempt, current: current);
  }

  /// مفاتيح فشل مسموح بعرضها (أسماء مجموعات مغلقة) — بلا نصوص أخطاء خام.
  static const Set<String> _failureKeyAllowlist = {
    'deadline', 'profile', 'profile_recheck', 'directory', 'exams', 'questions',
    'public_config', 'users', 'complaints', 'teachers', 'courses', 'lessons',
    'books', 'novels', 'news', 'config', 'live', 'live_messages', 'codes',
    'grades', 'attendance', 'attendance_records', 'bank_questions',
    'registration_requests', 'teacher_links', 'scheduled_works',
    'work_attempts', 'lesson_questions', 'community_work_ids',
  };
  static List<String> _failureKeys(List<String> errs) {
    final out = <String>{};
    for (final e in errs) {
      final key = e.split(':').first.trim();
      out.add(_failureKeyAllowlist.contains(key) ? key : 'other');
    }
    return List.unmodifiable(out);
  }

  /// Last failure kind of the users-directory read (shown in the load-error text for diagnosis; no raw error text).
  static String lastDirErr = '';

  /// تنفيذ قراءات مستقلة بحد أقصى للتوازي: كل قراءة تحتفظ بمعالجة الخطأ
  /// الخاصة بها، والحمل على السيرفر يبقى محدودًا (لا انفجار طلبات).
  static const int _maxParallelReads = 6;
  static Future<void> _readAllBounded(List<Future<void> Function()> tasks) async {
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= tasks.length) return;
        await tasks[i]();
      }
    }
    await Future.wait([
      for (var i = 0; i < _maxParallelReads && i < tasks.length; i++) worker(),
    ]);
  }

  /// Per-session read cache for the heavy admin collections (saves Firestore reads on retries/reloads).
  /// Cleared on every push and every pullNow, and keyed by uid. TTL 20 minutes. Memory only.
  static final Map<String, (DateTime, Map<String, Map<String, dynamic>>)> _readCache = {};
  /// آخر قراءة لإعدادات الواجهة (home) — بتحدد إيقاع الـ٦ ساعات بدل كل فحص.
  static DateTime? _lastHomeRead;
  /// كاش كوليكشن live (الجلسات): سحب كامل في كل مرة كان بيستهلك قراءات بلا داعي.
  static (DateTime, Map<String, Map<String, dynamic>>)? _liveCache;
  static Future<Map<String, Map<String, dynamic>>> _cachedLive(
      Future<Map<String, Map<String, dynamic>>> Function() fetch) async {
    final hit = _liveCache;
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 10)) {
      return hit.$2;
    }
    final r = await fetch();
    _liveCache = (DateTime.now(), r);
    return r;
  }
  static Future<Map<String, Map<String, dynamic>>?> _cachedRead(String key, Future<Map<String, Map<String, dynamic>>?> Function() fetch) async {
    final k = '${CloudBackend.uid}|$key';
    final hit = _readCache[k];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 20)) return hit.$2;
    final r = await fetch();
    if (r != null) _readCache[k] = (DateTime.now(), r);
    return r;
  }

  static Future<Map<String, Map<String, dynamic>>> _cachedPull(String key, Future<Map<String, Map<String, dynamic>>> Function() fetch) async => (await _cachedRead(key, fetch))!;

  static Future<void> pullNow({bool resumeAutomatic = false}) async {
    _readCache.clear();
    _publicReadCache.clear();
    _liveCache = null;
    _lastHomeRead = null;
    // تحديث يدوي = صفحات جديدة من الأول: المؤشرات القديمة ما تكمّلش على بيانات
    // اتبدلت، وإلا الصفحة اللي بعدها تبدأ من مكان مش موجود.
    PagedCollections.reset();
    await _pullImpl(resumeAutomatic: resumeAutomatic, login: null);
  }

  /// عملية تحميل الدخول المملوكة الحالية: مفتاحها uid|epoch|generation|scope
  /// (المالك الكامل). الانضمام لعملية مكافئة تمامًا فقط؛ مالك قديم معلّق
  /// (جلسة/جيل لم يعودا حيين) يُزال فورًا ولا يحجب مالكًا جديدًا؛ مالك حي
  /// مختلف = مشغول قابل لإعادة المحاولة، ولا يُحسب نجاحًا أبدًا.
  static final Map<String, _LoginOp> _loginLoadOps = {};

  static Future<LoginLoadResult> loginLoad({required AuthSession session, required int generation, required String scopeSignature}) {
    final uid = CloudBackend.uid;
    if (uid.isEmpty || !session.valid || generation != appState.loginGeneration) {
      return Future.value(LoginLoadResult(LoginLoadStatus.cancelled, uid: uid, generation: generation, scopeSignature: scopeSignature));
    }
    final key = '$uid|${session.epoch}|$generation|$scopeSignature';
    final existing = _loginLoadOps[key];
    if (existing != null) return existing.future;
    final staleOps = _loginLoadOps.values.where((op) =>
        !op.session.valid || op.generation != appState.loginGeneration).toList();
    for (final op in staleOps) {
      // حرر أقفال القراءة المحجوزة بمالك معلّق فورًا: لا busy أبدي للجيل الجديد؛
      // finally الخاص بالعملية القديمة لن يمس أقفال المالك الجديد (فحص الهوية).
      _forceReleaseStaleLocks(op.lockToken);
      _loginLoadOps.remove(_loginLoadOps.entries.firstWhere((e) => identical(e.value, op)).key);
    }
    if (_loginLoadOps.isNotEmpty) {
      return Future.value(LoginLoadResult(LoginLoadStatus.busyJoinTimeout, uid: uid, generation: generation, scopeSignature: scopeSignature, retryable: true));
    }
    final lockToken = Object();
    late Future<LoginLoadResult> future;
    future = _loginLoadRun(session: session, generation: generation, scopeSignature: scopeSignature, uid: uid, lockToken: lockToken).whenComplete(() {
      if (identical(_loginLoadOps[key]?.future, future)) _loginLoadOps.remove(key);
    });
    _loginLoadOps[key] = _LoginOp(future, session, generation, lockToken);
    return future;
  }

  /// إعادة المحاولة المملوكة الوحيدة لفتح البوابة: نفس إيصال loginLoad الصارم
  /// (سيرفر + جيل + نطاق) للجلسة الحية الحالية — لا مسار أضعف يفتح البوابة.
  static Future<LoginLoadResult> retryLoginLoad() {
    final gen = appState.loginGeneration;
    final scope = appState.loginScopeSignature();
    // الزرار لازم يشتغل في كل الحالات: لو الخلفية لسه مش جاهزة (فتحة باردة على
    // الويب، أو Firebase لسه ما اتهيأش) الاستثناء كان بيطلع من onPressed ويبان
    // كأن الزرار «بايظ» (TypeError في الكونسول). بنرجّع نتيجة قابلة لإعادة
    // المحاولة بدل ما نرمي.
    try {
      final s = AuthEpoch.capture();
      if (s == null || !s.valid || !CloudBackend.signedIn) {
        return Future.value(LoginLoadResult(LoginLoadStatus.cancelled, generation: gen, scopeSignature: scope));
      }
      return loginLoad(session: s, generation: gen, scopeSignature: scope);
    } catch (_) {
      return Future.value(LoginLoadResult(LoginLoadStatus.partial,
          generation: gen, scopeSignature: scope, failureKeys: const ['retry-unavailable'], retryable: true));
    }
  }

  /// أهلية وثيقة المستخدم بالسياسة القانونية المعروفة نفسها: مؤرشف أو
  /// معلّق/مرفوض = غير مؤهل؛ غياب الحالة = نشط. لا قواعد أشد تُخترع هنا.
  static bool canonicallyEligibleUserDoc(Map<String, dynamic> doc) {
    if (doc['archived'] == true) return false;
    final st = '${doc['status'] ?? 'active'}';
    return st != 'pending' && st != 'rejected';
  }

  static Future<LoginLoadResult> _loginLoadRun({required AuthSession session, required int generation, required String scopeSignature, required String uid, required Object lockToken}) async {
    final deadline = PrivateLoadDeadline(const Duration(seconds: 180), isCurrent: () => session.valid && appState.loginGeneration == generation && appState.loginScopeSignature() == scopeSignature);
    LoginLoadResult expiredResult() {
      final current = session.valid && appState.loginGeneration == generation && appState.loginScopeSignature() == scopeSignature;
      return LoginLoadResult(current ? LoginLoadStatus.timedOut : LoginLoadStatus.cancelled, uid: uid, generation: generation, scopeSignature: scopeSignature, failureKeys: current ? const ['deadline'] : const [], retryable: current);
    }
    try {
    final outcome = await _pullImpl(resumeAutomatic: false, login: _LoginFence(session, generation, scopeSignature), lockToken: lockToken, deadline: deadline);
    if (!deadline.active) {
      return expiredResult();
    }
    final LoginLoadStatus status;
    switch (outcome.end) {
      case 'busy':
      case 'joinTimeout':
        status = LoginLoadStatus.busyJoinTimeout;
        break;
      case 'ineligible':
        status = LoginLoadStatus.ineligible;
        break;
      case 'cancelled':
        status = LoginLoadStatus.cancelled;
        break;
      default:
        if (_automaticReadsPaused) {
          status = LoginLoadStatus.quotaPaused;
        } else {
          status = outcome.errs.isEmpty ? LoginLoadStatus.success : LoginLoadStatus.partial;
        }
    }
    final result = LoginLoadResult(status,
        uid: uid,
        generation: generation,
        scopeSignature: scopeSignature,
        failureKeys: _failureKeys(outcome.errs),
        retryable: status == LoginLoadStatus.busyJoinTimeout ||
            status == LoginLoadStatus.partial ||
            status == LoginLoadStatus.quotaPaused);
    if (status != LoginLoadStatus.success) return result;
    // الالتزام الذري: لا التزام ولا فتح بوابة إن تغيّرت الجلسة أو الجيل أو النطاق.
    if (!session.valid || appState.loginGeneration != generation ||
        appState.loginScopeSignature() != scopeSignature) {
      return LoginLoadResult(LoginLoadStatus.cancelled, uid: uid, generation: generation, scopeSignature: scopeSignature);
    }
    for (final m in outcome.staged) { m(); }
    if (!appState.openPrivateMirror(session, generation, scopeSignature)) {
      return LoginLoadResult(LoginLoadStatus.cancelled, uid: uid, generation: generation, scopeSignature: scopeSignature);
    }
    // الحالة المحلية بعد سحب ناجح = الحالة اللي على السيرفر: دي بصمة المرجع
    // اللي الدفعات الجاية بتقارن بيها، فأول دفعة بعد الدخول بتدفع التعديلات بس.
    seedServerBaseline(_pushCols());
    // لقطة قديمة: البوابة اتفتحت بالفعل، والسحب الكامل بيكمل في الخلفية.
    if (outcome.staffCacheStale) {
      final refreshUid = uid;
      unawaited(Future<void>.delayed(const Duration(seconds: 3), () async {
        if (!CloudBackend.signedIn || CloudBackend.uid != refreshUid) return;
        if (!isOnlineNow()) return;
        await pullNow(resumeAutomatic: true);
      }));
    }
    // جاهزية الدفع القديمة تُضبط فقط بعد التزام ذري فعلي وفتح بوابة ناجح.
    _readyUid = uid;
    _schedulePendingPush();
    return result;
    } on TimeoutException {
      return expiredResult();
    } finally {
      deadline.close();
      _forceReleaseStaleLocks(lockToken);
    }
  }

  static Future<_PullOutcome> _pullImpl({bool resumeAutomatic = false, _LoginFence? login, Object? lockToken, PrivateLoadDeadline? deadline}) async {
    Future<T> read<T>(Future<T> Function() start) => deadline == null ? start() : deadline.read(start);
    final token = lockToken ?? Object();
    final outcome = _PullOutcome();
    final stage = login != null;
    bool loginFence() => login == null ||
        (login.session.valid && appState.loginGeneration == login.generation && (deadline == null || deadline.active));
    if (!_sessionMatches || _manualReadBusy) {
      if (stage) outcome.end = 'busy';
      return outcome;
    }
    _manualReadBusy = true;
    _manualReadOwner = token;
    var ownsPulling = false;
    // Only a completed current profile recheck may resume a deferred dirty push.
    // Staged login still schedules only after its atomic commit/openPrivateMirror.
    bool Function()? pendingPushFence;
    try {
    final waitingFence = _refreshFence(edits: false);
    try {
      await read(() async { await _automaticReadDone?.future.timeout(const Duration(seconds: 15)); });
    } on TimeoutException {
      if (deadline != null && !deadline.active) rethrow;
      lastSyncError = 'التحديث الحالي لم ينته بعد. حاول التحديث اليدوي لاحقًا.';
      appState.displayConfirmedConfig(appState.refresh);
      outcome.end = 'joinTimeout';
      return outcome;
    }
    if (_pulling) {
      if (stage) outcome.end = 'busy';
      return outcome;
    }
    if (!_sessionMatches || !waitingFence() || !loginFence()) {
      if (stage) outcome.end = 'cancelled';
      return outcome;
    }
    final recoveryCurrent = _refreshFence();
    ownsPulling = true;
    _pulling = true;
    _pullOwner = token;
    final pullUid = CloudBackend.uid;
    final pullScope = appState.loginScopeSignature();
    final authCurrent = _refreshFence(edits: false);
    final errs = outcome.errs;
    final data = <String, Map<String, Map<String, dynamic>>>{};
    // الدور والبريد الرسميان من مستند المستخدم - appState.role قد لا يكون اتطبّق بعد (سباق توقيت مع مستمع المصادقة).
    Map<String, dynamic>? meDoc;
    try {
      meDoc = await read(() => CloudBackend.myUserDoc());
    } catch (e) { if (deadline != null && !deadline.active) rethrow; _readFailed(e); errs.add('profile: $e'); }
    if (resumeAutomatic && meDoc == null) errs.add('profile: missing');
    if (meDoc == null && (appState.role == UserRole.assistant ||
        appState.role == UserRole.teacher || appState.role == UserRole.admin)) {
      if (CloudBackend.uid == pullUid && _sessionMatches && authCurrent() && loginFence()) {
        outcome.commit(() => appState.displayConfirmedConfig(() => appState.bankQuestions.clear()), stage);
      }
      lastSyncError = 'Staff profile unavailable; private bank cleared';
      _releasePulling(token);
      // استثناء أثناء قراءة الملف = انقطاع قابل لإعادة المحاولة (جزئي)؛ الغياب
      // بلا استثناء = غير مؤهل. لا التزام في الحالتين والبوابة تبقى مغلقة.
      if (stage) outcome.end = errs.any((e) => e.startsWith('profile:')) ? 'ok' : 'ineligible';
      return outcome;
    }
    final cloudRole = '${meDoc?['role'] ?? ''}';
    // Do not continue using a stale local staff role after the own profile
    // has changed role. No role is granted here; normal auth/profile flow owns it.
    final localRoleName = appState.role == UserRole.assistant ? 'assistant'
        : appState.role == UserRole.teacher ? 'teacher'
        : appState.role == UserRole.admin ? 'admin' : '';
    if (localRoleName.isNotEmpty && cloudRole != localRoleName) {
      if (CloudBackend.uid == pullUid && _sessionMatches && authCurrent() && loginFence()) {
        outcome.commit(() {
          appState.bankQuestions.clear();
          appState.displayConfirmedConfig(() => appState.applyCloudSnapshot({
            'users': {pullUid: {...?meDoc, 'email': CloudBackend.email}},
          }));
        }, stage);
      }
      lastSyncError = 'Staff role changed; private bank cleared, authenticate profile again';
      _releasePulling(token);
      if (stage) outcome.end = 'ineligible';
      return outcome;
    }
    final cloudEmail = '${meDoc?['email'] ?? ''}'.toLowerCase();
    final staffDoc =
        cloudRole == 'admin' ||
        cloudRole == 'teacher' ||
        cloudRole == 'assistant';
    final isStaff = staffDoc;
    if (CloudBackend.uid != pullUid || !_sessionMatches || !authCurrent() || !loginFence()) {
      _releasePulling(token);
      if (stage) outcome.end = 'cancelled';
      return outcome;
    }
    final linkedTeacher = cloudRole == 'assistant'
        ? '${meDoc?['teacherEmail'] ?? ''}'.trim().toLowerCase()
        : '';
    final ownerEmail = cloudRole == 'assistant'
        ? linkedTeacher
        : (cloudEmail.isNotEmpty ? cloudEmail : appState.actorId);
    // Resolve the link from this request's current own profile, not an older
    // directory cache. Purge the old private bank before waiting on new queries.
    if (cloudRole == 'assistant' &&
        (appState.linkedTeacherEmail != linkedTeacher || linkedTeacher.isEmpty ||
         appState.bankQuestions.any((q) => q.ownerId != linkedTeacher))) {
      outcome.commit(() => appState.displayConfirmedConfig(() => appState.applyCloudSnapshot({
        'users': {pullUid: {...?meDoc, 'email': CloudBackend.email}},
        'bank_questions': <String, Map<String, dynamic>>{},
      })), stage);
    }
    // وضع الدخول: النطاق الفعلي المقروء من السيرفر يجب أن يطابق نطاق العملية.
    if (login != null && '$cloudRole|$linkedTeacher' != login.scope) {
      _releasePulling(token);
      outcome.end = 'cancelled';
      return outcome;
    }
    // المحتوى العام في الدخول: فحص نسخة واحد (قراءة واحدة) وبعدها بنسحب اللي
    // رقمه اتغيّر بس، بدل سحب الست مجموعات كاملة في كل تسجيل دخول.
    // لقطة ناقصة أو فحص فشل = سحب كامل زي الأول بالظبط.
    Set<String> publicToPull = {'teachers','courses','lessons','books','novels','news',
      if (cloudRole == 'admin') 'codes'};
    var publicFullPull = true;
    var publicVersions = const <String, int>{};
    int? publicTotalVersion;
    DateTime? publicLastFullPull;
    try {
      final meta = await read(() => LocalSnapshot.readSyncMeta());
      publicLastFullPull = meta.lastFullPull;
      final v = await read(
          () => CloudBackend.getPublicDoc('config_public', contentVersionDoc));
      publicTotalVersion = _asVersion(v?['v']);
      publicVersions = _asVersionMap(v?['m']);
      PublicJson.expectVersion(publicTotalVersion);
      BankStatic.expectVersion(publicTotalVersion);
      final changed = publicCollectionsToPull(
        localVersion: meta.version,
        remoteVersion: publicTotalVersion,
        localVersions: meta.versions,
        remoteVersions: publicVersions,
        snapshotComplete: meta.complete,
        lastFullPull: meta.lastFullPull,
        now: DateTime.now(),
      );
      publicToPull = loginPublicCollectionsToPull(
          changed: changed, isAdmin: cloudRole == 'admin');
      publicFullPull = changed.length == publicCollections.length;
    } catch (e) { _readFailed(e); }
    final publicFailed = <String>{};
    await Future.wait([
      // config مستند واحد دايمًا. live (الجلسات) تتسحب للعرض، وlive_messages
      // بتتقرا عند فتح شاشة اللايف بالاشتراك الحي.
      for (final col in ['config', 'live', ...publicToPull])
        Future<void>(() async {
          try {
            data[col] = await read(() => col == 'codes'
                ? _cachedPull(col, () => CloudBackend.pullCollection(col))
                : col == 'config'
                    ? _platformConfigOnly()
                    : col == 'live'
                        ? _cachedLive(() => CloudBackend.pullCollection(col))
                        : _publicCollections.contains(col)
                        ? _cachedPublicPull(
                            col,
                            () => col == 'news'
                                ? _newsLatest()
                                : CloudBackend.pullCollection(col),
                            onStatic: _newsStaticHook(col))
                        : CloudBackend.pullCollection(col));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            publicFailed.add(col);
            _readFailed(e); errs.add('$col: $e');
          }
        }),
    ]);
    // نثبّت النسخة بعد نجاح كل اللي طلبناه: الفتحة الجاية بتقارن الرقم وما بتسحبش.
    if (publicToPull.isNotEmpty && publicFailed.isEmpty && !_automaticReadsPaused) {
      unawaited(LocalSnapshot.saveSyncMeta(
        version: publicTotalVersion,
        versions: {...publicVersions},
        lastFullPull: publicFullPull ? DateTime.now() : publicLastFullPull,
      ));
    }
    // لقطة الطاقم: نفس البيانات اللي اتسحبت آخر مرة واتحفظت على الجهاز. لو
    // موجودة، بنعرضها فورًا وبنستغنى عن سحب المجموعات الثقيلة (درجات/أعمال/
    // محاولات/أسئلة/شكاوى/طلبات/حضور/أكواد). القرار محافظ: أي لقطة أقدم من
    // [staffCacheTtl] بتتفتح برضه لكن مع سحب كامل في الخلفية بعد ما التطبيق يفتح.
    // اللقطة للدخول بس: التحديث اليدوي/الخلفي لازم يسحب من السيرفر فعلًا.
    var useStaffCache = false;
    if (isStaff && stage) {
      try {
        final meta = await read(() => OfflineCloudSnapshot.meta(pullUid));
        final at = DateTime.tryParse('${meta?['savedAt'] ?? ''}');
        if (at != null) {
          final age = DateTime.now().difference(at);
          if (age >= Duration.zero && age < const Duration(days: 3)) {
            final cached = await read(() => OfflineCloudSnapshot.load(pullUid));
            if (cached != null && cached.isNotEmpty) {
              // اللي اتقرا طازة في الفتحة دي (إعدادات/محتوى عام/لايف) بيكسب:
              // اللقطة بتكمّل اللي ما اتسحبش بس.
              for (final e in cached.entries) {
                data.putIfAbsent(e.key, () => e.value);
              }
              useStaffCache = true;
              outcome.staffCacheStale = age >= staffCacheTtl;
            }
          }
        }
      } catch (_) {}
    }
    if (isStaff && !useStaffCache) {
      // Non-admin grading uses owner-scoped work_attempts, not global grade mirrors.
      // Clear any old cross-account grade cache rather than retaining stale data.
      if (cloudRole != 'admin') data['grades'] = {};
      final isAdmin = cloudRole == 'admin';
      // قراءات الطاقم مستقلة عن بعضها: تُنفَّذ معًا بحد أقصى للتوازي بدل سلسلة
      // واحدة، فيصبح الزمن عدد الجولات × زمن القراءة بدل مجموع كل القراءات.
      // كل مهمة تحتفظ بمعالجة الخطأ الخاصة بها، والالتزام (stage) كما هو بعدها.
      Map<String, Map<String, dynamic>>? pulledRequests;
      final staffTasks = <Future<void> Function()>[];
      for (final col in [
        'users',
        if (isAdmin) 'grades',
        'attendance',
        'attendance_records',
      ]) {
        staffTasks.add(() async {
          try {
            data[col] = col == 'users'
                ? (isAdmin
                    // المدير: دليل المستخدمين من الوركر (مش قراءات Firestore).
                    // السقوط لسحب المجموعة كاملة اتشال من الدخول — كان بيقرا كل
                    // مستندات users مع كل فتح لما الوركر يتأخر. شاشة إدارة
                    // الحسابات عندها سحبها الخاص عند الحاجة.
                    ? (await read(() => _cachedRead('dir', () => _pullUsersDirectory(onError: (e) { if (loginFence() && authCurrent()) { _readFailed(e); lastDirErr = e is TimeoutException ? 'timeout' : e is StateError ? (e.message.contains('السيرفر') ? 'http-${WorkCloud.lastHttp}' : 'state') : '${e.runtimeType}'; errs.add('directory: $e'); } }))) ??
                       <String, Map<String, dynamic>>{})
                    // المدرّس/المساعد: طلبته بس (users/{uid}.teacherEmail) بدل
                    // سحب كل مستخدمي المنصة مع كل دخول.
                    : (ownerEmail.isEmpty
                        ? <String, Map<String, dynamic>>{}
                        : await read(() => _cachedPull('users', () => CloudBackend.pullWhere('users', 'teacherEmail', ownerEmail)))))
                : ['attendance', 'attendance_records'].contains(col) &&
                      cloudRole != 'admin'
                ? await read(() => CloudBackend.pullWhere(col, 'ownerId', ownerEmail))
                : await read(() => isAdmin ? _cachedPull(col, () => CloudBackend.pullCollection(col)) : CloudBackend.pullCollection(col));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            // سرد users للمدرّس/المساعد محجوب بالقواعد عن قصد (السرد للمدير فقط،
            // والطاقم بيستخدم /users/directory). الحجب هنا حالة متوقعة: يتسجل
            // في اللوج بس، ومايدخلش في errs اللي بيرسم تنبيه المزامنة.
            final expectedUsersDenied = col == 'users' && !isAdmin &&
                e is FirebaseException && e.code == 'permission-denied';
            if (expectedUsersDenied) {
              print('SMX_SYNC_EXPECTED: users permission-denied (staff scope)');
              data[col] = <String, Map<String, dynamic>>{};
            } else {
              _readFailed(e); errs.add('$col: $e');
            }
          }
        });
      }
      // بنك الأسئلة **مش** بيتسحب مع الدخول: كان أكبر مستهلك للكوتة (كل مستند
      // في المجموعة لكل مدرّس/مساعد/مدير مع كل فتح). بيتسحب عند الحاجة فقط
      // عبر [ensureBankQuestions] لما حد يفتح البنك أو منشئ الامتحان.
      if (isAdmin || cloudRole == 'teacher' || cloudRole == 'assistant') {
        if (cloudRole == 'assistant' && ownerEmail.isEmpty) {
          data['bank_questions'] = <String, Map<String, dynamic>>{};
        }
        if (isAdmin) {
          staffTasks.add(() async {
            try {
              // طلبات التسجيل بتتقرا صفحة أولى بس (٣٠) والباقي بـ«حمّل المزيد»
              // في شاشة الطلبات — كانت بتتسحب كاملة مع كل دخول مدير.
              pulledRequests = (await read(() => CollectionPageReader(
                      collection: 'registration_requests',
                      pageSize: PagingLimits.admin)
                  .fetch()))
                  .docs;
            } catch (e) { if (deadline != null && !deadline.active) rethrow;
              _readFailed(e); errs.add('registration_requests: $e');
            }
          });
        }
        staffTasks.add(() async {
          try {
            data['teacher_links'] = isAdmin
                ? await read(() => CloudBackend.pullCollection('teacher_links'))
                : await read(() => CloudBackend.getDoc('teacher_links', ownerEmail));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            _readFailed(e); errs.add('teacher_links: $e');
          }
        });
        staffTasks.add(() async {
          try {
            data['scheduled_works'] = await read(() => _staffExamRows('scheduled_works','scheduled_exams_v2',isAdmin,ownerEmail,errs, deadline: deadline, stageCommit: stage ? (m) => outcome.commit(m, true) : null));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            _readFailed(e); errs.add('scheduled_works: $e');
          }
        });
        staffTasks.add(() async {
          try {
            data['work_attempts'] = await read(() => _staffExamRows('work_attempts','work_attempts_v2',isAdmin,ownerEmail,errs, deadline: deadline, stageCommit: stage ? (m) => outcome.commit(m, true) : null));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            _readFailed(e); errs.add('work_attempts: $e');
          }
        });
        staffTasks.add(() async {
          try {
            data['lesson_exam_links'] = isAdmin
                ? await read(() => CloudBackend.pullCollection('lesson_exam_links_v2'))
                : await read(() => CloudBackend.pullWhere('lesson_exam_links_v2','ownerId',ownerEmail));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            _readFailed(e); errs.add('lesson_exam_links_v2: $e');
          }
        });
      }
      await _readAllBounded(staffTasks);
      // Admin: when the worker directory failed (e.g. 503) but the direct users read succeeded, the user list is complete: not a partial load.
      if (isAdmin && data['users'] != null && !errs.any((x) => x.startsWith('users:'))) errs.removeWhere((x) => x.startsWith('directory:'));
      if (data['users'] != null) {
        final pulledUsers = data['users']!;
        outcome.commit(() { cloudUsers = pulledUsers; }, stage);
      }
      if (pulledRequests != null && authCurrent()) {
        final requests = pulledRequests!;
        outcome.commit(() => appState.displayConfirmedConfig(() => appState.applyRegistrationRequests(requests)), stage);
      }
    } else if (!isStaff) {
      try {
        final me = await read(() => CloudBackend.myUserDoc());
        if (me != null) data['users'] = {CloudBackend.uid: me};
        else if (resumeAutomatic) errs.add('users: own profile missing');
      } catch (e) { if (deadline != null && !deadline.active) rethrow;
        _readFailed(e); errs.add('users: $e');
      }
      if (appState.role == UserRole.parent) {
        outcome.commit(() => appState.clearParentViewCaches(), stage);
        // Parent records are never pulled by historical parentUid. The dedicated
        // session-bound parent view fetches a read-time-checked server feed.
        data['grades'] = {};
        data['attendance_records'] = {};
      } else {
        // Student grade screens consume authenticated service work_attempts below.
        // Legacy mirror studentUid is not authority, and a collection query cannot
        // prove its same-ID source binding in Firestore rules. Never retain a
        // previous account's mirror cache or fall back to that global collection.
        data['grades'] = {};
        try {
          data['attendance_records'] = await read(() => CloudBackend.pullWhere(
              'attendance_records', 'studentUid', CloudBackend.uid));
        } catch (e) { if (deadline != null && !deadline.active) rethrow; _readFailed(e); errs.add('attendance_records: $e'); }
      }
      if (cloudRole == 'student') {
        try {
          data.addAll(await read(() => _studentExamSync(errs, deadline: deadline)));
        } catch (e) { if (deadline != null && !deadline.active) rethrow;
          _readFailed(e); errs.add('exams: $e');
        }
      }
    }
    // القراءتان مستقلتان (شكاوى + أسئلة الدروس): تُنفَّذان معًا بدل التتابع.
    // ومن اللقطة بنستغنى عنهم برضه (نفس بيانات آخر سحب).
    if (!useStaffCache) await Future.wait([
      () async {
        try {
          data['complaints'] = appState.role == UserRole.admin
              ? await read(() => PagedCollections.firstPage('complaints',
                  pageSize: PagingLimits.list))
              : await read(() => PagedCollections.firstPage('complaints',
                  equalTo: {'ownerId': appState.actorId},
                  pageSize: PagingLimits.list));
        } catch (e) { if (deadline != null && !deadline.active) rethrow;
          _readFailed(e); errs.add('complaints: $e');
        }
      }(),
      if (cloudRole == 'admin' ||
          cloudRole == 'teacher' ||
          cloudRole == 'student' ||
          cloudRole == 'assistant')
        () async {
          try {
            data['lesson_questions'] = cloudRole == 'admin'
                ? await read(() => PagedCollections.firstPage('lesson_questions',
                    pageSize: PagingLimits.list))
                : cloudRole == 'student'
                    // أسئلة الطالب نفسه: قايمة صغيرة وبيحتاجها كلها في الدرس.
                    ? await read(() => CloudBackend.pullWhere(
                        'lesson_questions', 'studentEmail', ownerEmail))
                    : await read(() => PagedCollections.firstPage('lesson_questions',
                        equalTo: {'ownerId': ownerEmail},
                        pageSize: PagingLimits.list));
          } catch (e) { if (deadline != null && !deadline.active) rethrow;
            _readFailed(e); errs.add('questions: $e');
          }
        }(),
    ]);
    if (CloudBackend.uid != pullUid || !_sessionMatches || !authCurrent() || !loginFence()) {
      _releasePulling(token);
      if (stage) outcome.end = 'cancelled';
      return outcome;
    }
    if (staffDoc) {
      // Revalidate every staff role after awaited reads. A server-only role
      // downgrade does not change Auth UID/epoch or the local role fence.
      // وضع الدخول: إعادة التحقق من السيرفر مباشرة — الانقطاع ≠ الغياب المؤكد.
      Map<String, dynamic>? latest;
      var recheckUnreachable = false;
      if (login != null) {
        final srv = await read(() => CloudBackend.myUserDocFromServer());
        if (!srv.reachable) {
          recheckUnreachable = true;
          errs.add('profile_recheck');
        } else if (srv.exists) {
          latest = srv.doc;
        }
      } else {
        try { latest = await read(() => CloudBackend.myUserDoc()); } catch (e) { if (deadline != null && !deadline.active) rethrow; _readFailed(e); errs.add('profile_recheck: $e'); }
      }
      if (CloudBackend.uid != pullUid || !_sessionMatches || !authCurrent() || !loginFence()) {
        _releasePulling(token);
        if (stage) outcome.end = 'cancelled';
        return outcome;
      }
      if (recheckUnreachable) {
        // لا التزام بلا إعادة تحقق مكتملة: جزئي قابل لإعادة المحاولة والبوابة مغلقة.
        _releasePulling(token);
        return outcome;
      }
      final latestLink = '${latest?['teacherEmail'] ?? ''}'.trim().toLowerCase();
      // الحد النهائي: نفس أهلية شاشة الدخول (مؤرشف/معلّق/مرفوض) + الدور والربط.
      if (latest == null || !canonicallyEligibleUserDoc(latest) ||
          latest['role'] != cloudRole ||
          (cloudRole == 'assistant' && latestLink != linkedTeacher)) {
        outcome.commit(() => appState.displayConfirmedConfig(() => appState.applyCloudSnapshot({
          if (latest != null) 'users': {pullUid: {...latest, 'email': CloudBackend.email}},
          'bank_questions': <String, Map<String, dynamic>>{},
        })), stage);
        lastSyncError = 'Staff scope changed or could not be revalidated; sync again';
        _releasePulling(token);
        if (stage) outcome.end = 'ineligible';
        return outcome;
      }
      // Fresh own profile wins over any stale entry in the directory response.
      data.putIfAbsent('users', () => <String, Map<String, dynamic>>{})[pullUid] =
          {...latest, 'email': CloudBackend.email};
    } else if (login != null) {
      // حد الأهلية النهائي لغير الإداريين في وضع الدخول: إثبات سيرفر مباشر —
      // الانقطاع = جزئي قابل لإعادة المحاولة بلا التزام، والغياب المؤكد أو
      // مؤرشف/معلّق/مرفوض = غير مؤهل.
      final srv = await read(() => CloudBackend.myUserDocFromServer());
      if (CloudBackend.uid != pullUid || !_sessionMatches || !authCurrent() || !loginFence()) {
        _releasePulling(token);
        outcome.end = 'cancelled';
        return outcome;
      }
      if (!srv.reachable) {
        errs.add('profile_final');
        _releasePulling(token);
        return outcome;
      }
      if (!srv.exists || srv.doc == null || !canonicallyEligibleUserDoc(srv.doc!)) {
        _releasePulling(token);
        outcome.end = 'ineligible';
        return outcome;
      }
    }
    pendingPushFence = () => authCurrent() && appState.loginScopeSignature() == pullScope;
    if (resumeAutomatic && errs.isEmpty) {
      try {
        // نافذة الستين دقيقة: جوّه النافذة وباللقطة الكاملة، الرئيسية والأوائل
        // بيتقروا من لقطة الجهاز — مفيش قراءة شبكة في كل فتح.
        final hm = await LocalSnapshot.readSyncMeta();
        final pubDue = publicCheckDue(
            lastCheck: hm.lastCheck,
            snapshotComplete: hm.complete,
            now: DateTime.now());
        if (pubDue) {
          final home = await read(() => CloudBackend.getPublicDoc('config_public', 'home'));
          if (!authCurrent() || !recoveryCurrent() || _dirty || !_sessionMatches) return outcome;
          if (home != null) appState.displayConfirmedConfig(() => appState.applyPublicHomeConfig(home));
          final top = await read(() => CloudBackend.getPublicDoc('config_public', 'top_students'));
          if (!authCurrent() || !recoveryCurrent() || _dirty || !_sessionMatches) return outcome;
          topStudents.apply(top);
          unawaited(LocalSnapshot.saveSyncMeta(lastCheck: DateTime.now()));
        }
      } catch (e) { if (deadline != null && !deadline.active) rethrow; _readFailed(e); errs.add('public_config: $e'); }
    }
    if (!authCurrent() || !_sessionMatches || !loginFence()) {
      if (stage) outcome.end = 'cancelled';
      return outcome;
    }
    if (data.isNotEmpty) {
      outcome.commit(() => appState.displayConfirmedConfig(() {
        // Evaluated at APPLY time. If the user created or edited anything after this
        // pull started, the fetched works are older than local state: skip them (the
        // dirty push saves the local draft, the next pull refreshes). Never overwrite.
        // A staged login/restore load runs for seconds and ANY appState notification
        // bumps _localRevision, which made recoveryCurrent() false and silently dropped
        // the student's exams (attempts and audience ids were still applied). Students
        // author no works, and the login gate is closed until this commit, so there is
        // no local edit to protect: keep the fetched works for a student staged load.
        final studentStaged = stage && appState.role == UserRole.student;
        if (!studentStaged && !recoveryCurrent()) data.remove('scheduled_works');
        appState.applyCloudSnapshot(data);
      }), stage);
      if (errs.isEmpty) lastPull = DateTime.now();
      // سحب ناجح كامل (تحديث يدوي/استئناف) = الحالة المحلية هي حالة السيرفر:
      // بنحدّث البصمة عشان الدفعة الجاية ما تعيدش دفع اللي اتسحب.
      if (!stage && errs.isEmpty) seedServerBaseline(_pushCols());
    }
    // نسخة محلية للفتح من غير نت: بتتحفظ لأصحاب الأدوار اللي بيشوفوا البنك بس
    // (مدير/مدرس/مساعد)، وبمحتوى السحب المسموح للدور ده بالظبط (المدرس سحب
    // أسئلته هو بس)، والطالب مالوش نسخة أصلاً.
    // البيانات بقت حديثة: وضع النسخة المحفوظة يتطفي لأي دور — مش للأدوار الإدارية بس،
    // وإلا الطالب بيفضل شايف شريط «نسخة محفوظة» وإعادة المحاولة الناجحة مش بتخرجه منه.
    if (errs.isEmpty && data.isNotEmpty) appState.clearOfflineSnapshotMode();
    if (errs.isEmpty && data.isNotEmpty) ExamOfflineCache.clearFromCacheFlag();
    // لقطة الفتح من الجهاز مش سحب جديد: ما بنعيدش حفظها بتاريخ جديد، وإلا
    // اللقطة تفضل «حديثة» على طول والسحب في الخلفية ما يحصلش أبدًا.
    if (errs.isEmpty &&
        data.isNotEmpty &&
        !useStaffCache &&
        (appState.role == UserRole.admin ||
            appState.role == UserRole.teacher ||
            appState.role == UserRole.assistant)) {
      final snapUid = CloudBackend.uid;
      final snapData = <String, Map<String, Map<String, dynamic>>>{
        for (final e in data.entries) e.key: e.value,
      };
      unawaited(OfflineCloudSnapshot.save(snapUid, snapData));
    }
    // امتحانات الطالب: نسخة محلية بلا مفاتيح إجابات، عشان القائمة والامتحان
    // اللي فتحه يفضلوا يفتحوا من غير نت (التصحيح والتسليم على السيرفر).
    if (errs.isEmpty && data.isNotEmpty && appState.role == UserRole.student) {
      final studentWorks = data['scheduled_works'];
      if (studentWorks != null && studentWorks.isNotEmpty) {
        unawaited(ExamOfflineCache.save(CloudBackend.uid, studentWorks));
      }
    }
    if (resumeAutomatic && errs.isEmpty && authCurrent() && recoveryCurrent() && !_dirty && _sessionMatches) {
      _automaticReadsPaused = false;
    }
    // في وضع الدخول لا تُسرَّب تفاصيل الأعطال الخام للعرض: الواجهة تعرض
    // رسالة طرفية عامة مع إعادة محاولة مملوكة.
    // التفصيل بيتسجل في اللوج للتشخيص، والشاشة بتفضل تعرض الجملة العامة.
    if (stage && errs.isNotEmpty) {
      // ignore: avoid_print
      print('SMX_SYNC_ERR_STAGE: ${errs.join(' | ')}');
    }
    lastSyncError = _automaticReadsPaused
        ? _quotaPauseNotice
        : stage
            ? (errs.isEmpty ? '' : 'partial')
            : errs.join(' | ');
    _releasePulling(token);
    // _readyUid (جاهزية الدفع القديمة) لا تُضبط من مسار الدخول المُقيَّد هنا؛
    // تُضبط فقط بعد الالتزام الذري الفعلي في _loginLoadRun — لا دفع بلا بيانات.
    if (!stage) _readyUid = pullUid;
    // Staff-only notice: a non-staff role never keeps a stale list.
    if (legacyIsolatedQuarantine.isNotEmpty && !(appState.role == UserRole.admin || appState.role == UserRole.teacher || appState.role == UserRole.assistant)) {
      legacyIsolatedQuarantine = const [];
    }
    return outcome;
    } finally {
      if (ownsPulling) _releasePulling(token);
      // Includes dirty/revision cancellation during the public-config awaits.
      // Never schedule for a stale auth/scope, an unverified profile, or login staging.
      if (!stage && !_pulling && pendingPushFence?.call() == true) {
        _schedulePendingPush();
      }
      if (identical(_manualReadOwner, token)) {
        _manualReadOwner = null;
        _manualReadBusy = false;
      }
      if (_automaticReadsPaused && loginFence()) lastSyncError = _quotaPauseNotice;
    }
  }

  /// خطاف اختبار فقط: يصفّر مزلاج الإيقاف الحصصي بين الاختبارات.
  static void testResetQuotaLatch() { _automaticReadsPaused = false; }
  /// اختبارات فقط: هل عُلّمت الحالة كمعدّلة (دفع مجدول/مطلوب)؟ النشر السلبي
  /// (بوابة/حجر/حالة خطأ) يجب أن يبقيها false؛ التعديل الحقيقي يرفعها.
  static bool get testDirty => _dirty;
  static void testClearDirty() { _dirty = false; }
  /// اختبارات فقط: تمرير إشعار appState لمعالج التغيير الفعلي دون start().
  static void testOnChanged() { _onChanged(); }
}
