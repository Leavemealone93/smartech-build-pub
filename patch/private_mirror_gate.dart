import 'dart:async';

import 'package:flutter/material.dart';
import '../state.dart';
import '../data/cloud_sync.dart';
import '../data/firebase_backend.dart';
import '../services/auth_epoch.dart';
import '../services/net_status.dart';
import '../services/service_failure.dart';
import '../services/offline_cloud_snapshot.dart';

/// حالة صادقة أثناء إغلاق بوابة المرآة الخاصة: مؤشر تحميل أثناء المحاولة،
/// أو حالة طرفية مسماة بزر إعادة محاولة حي يملك إيصال loginLoad الصارم نفسه.
/// تفاعلي: يعيد البناء من إشعار appState نفسه (لا إعادة تركيب يدوية).
class PrivateMirrorPending extends StatefulWidget {
  const PrivateMirrorPending({super.key, this.onRetry});

  /// إجراء إعادة المحاولة؛ الافتراضي إيصال تحميل الدخول الصارم للجلسة الحية.
  final VoidCallback? onRetry;

  @override
  State<PrivateMirrorPending> createState() => _PrivateMirrorPendingState();
}

/// لا دوران أبدي: بعد 20 ثانية يظهر تنبيه إن التحميل بطيء مع زر إعادة محاولة،
/// وبعد 45 ثانية تتحول الشاشة لرسالة صريحة «السيرفر مشغول» بنفس الزر.
class _PrivateMirrorPendingState extends State<PrivateMirrorPending> {
  static const Duration _slowAfter = Duration(seconds: 45);
  static const Duration _stuckAfter = Duration(seconds: 45);
  /// بعد ٨ ثواني: سطر واضح إن النت بطيء والتطبيق لسه بيحمّل (مش سكوت ٤٥ ثانية).
  static const Duration _noticeAfter = Duration(seconds: 8);

  /// لحظة أول ظهور للبوابة لنفس الجيل/النطاق (مش لحظة تركيب الودجت).
  /// أي إعادة بناء أو إعادة تركيب — تنقّل، إشعار appState، تبديل شجرة —
  /// كانت بتصفّر المؤقتين وترجّع الدوران من أوله، وده أقصر طريق لدوران
  /// لا نهائي لو الصفحة بتتبني من جديد كل شوية. العدّاد بقى مربوط بالبداية.
  static final Map<String, DateTime> _pendingSince = <String, DateTime>{};
  late final String _pendingKey =
      '${appState.loginGeneration}|${appState.loginScopeSignature()}';
  DateTime _since = DateTime.now();
  Timer? _tick;
  /// إعادة محاولة تلقائية بتباعد أسّي — مش حلقة كل ثانية.
  Timer? _autoRetry;
  int _autoAttempts = 0;
  bool _slow = false;
  bool _notice = false;
  bool _preRetryDone = false;
  bool _stuck = false;
  /// أوفلاين ومفيش نسخة محفوظة على الجهاز: رسالة فورية بدل انتظار ٤٥ ثانية.
  bool _offlineFirstRun = false;

  @override
  void initState() {
    super.initState();
    _since = _pendingSince.putIfAbsent(_pendingKey, () => DateTime.now());
    if (_pendingSince.length > 8) {
      final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
      _pendingSince.removeWhere((_, v) => v.isBefore(cutoff));
    }
    _startTimers();
    unawaited(_offlineFirstBoot());
  }

  /// أول إطار أوفلاين: نجرب النسخة المحفوظة؛ لو مفيش، نعرض رسالة فورية
  /// بدل ما نستنى ٢٠ و٤٥ ثانية على سيرفر مش موجود أصلًا.
  Future<void> _offlineFirstBoot() async {
    await _trySnapshot();
    if (!mounted) return;          // اتفتحت النسخة المحفوظة والشاشة اتبدلت
    if (isOnlineNow()) { unawaited(_trySnapshot()); return; }
    _tick?.cancel();
    setState(() => _offlineFirstRun = true);
  }

  static String _two(int v) => v < 10 ? '0$v' : '$v';
  static String _fmt(DateTime d) =>
      '${d.year}/${_two(d.month)}/${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

  /// قبل ما نعرض «السيرفر مشغول»: لو فيه نسخة محلية لنفس الحساب، افتح بيها
  /// فورًا (نفس الإيصال: جلسة + جيل + نطاق) وورّي شريط صريح إن دي نسخة محفوظة.
  Future<void> _trySnapshot() async {
    final session = AuthEpoch.capture();
    final generation = appState.loginGeneration;
    final scope = appState.loginScopeSignature();
    if (session == null || !session.valid) return;
    final uid = CloudBackend.uid;
    if (uid.isEmpty) return;
    final cached = await OfflineCloudSnapshot.load(uid);
    if (cached == null || !mounted) return;
    if (appState.loginGeneration != generation ||
        appState.loginScopeSignature() != scope) return;
    final m = await OfflineCloudSnapshot.meta(uid);
    final at = DateTime.tryParse('${m?['savedAt']}')?.toLocal();
    appState.displayConfirmedConfig(() => appState.applyCloudSnapshot(cached));
    final opened = appState.openPrivateMirrorFromSnapshot(
        session, generation, scope, at ?? DateTime.now());
    if (!opened || !mounted) return;
    _tick?.cancel();
    _pendingSince.remove(_pendingKey);
    final stamp = at == null ? '' : ' من ${_fmt(at)}';
    ScaffoldMessenger.maybeOf(context)?.showMaterialBanner(MaterialBanner(
      backgroundColor: const Color(0xFF6D28D9),
      content: Text(
        'بتشغل من نسخة محفوظة$stamp. أي تعديل دلوقتي مش هيتحفظ على السيرفر لحد ما النت يرجع.',
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            ScaffoldMessenger.maybeOf(context)?.hideCurrentMaterialBanner();
            _retry();
          },
          child: const Text('جرّب تاني', style: TextStyle(color: Colors.white)),
        ),
      ],
    ));
  }

  /// تيك واحد كل ثانية بيحسب المدة من لحظة بدء الانتظار. مش مؤقتات منفصلة
  /// بتتبني من الصفر، فإعادة التركيب مش بتأجّل الرسالة.
  void _startTimers() {
    _tick?.cancel();
    _syncFromElapsed(notify: false);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _syncFromElapsed());
  }

  void _syncFromElapsed({bool notify = true}) {
    if (!mounted) return;
    final elapsed = DateTime.now().difference(_since);
    final notice = elapsed >= _noticeAfter;
    final slow = elapsed >= _slowAfter;
    final stuck = elapsed >= _stuckAfter;
    if (notice == _notice && slow == _slow && stuck == _stuck) return;
    // محاولة تلقائية واحدة قبل إعلان «نسخة محفوظة» — بدل ما نستسلم من أول مرة.
    if (stuck && !_preRetryDone && !appState.privateMirrorCurrent) {
      _preRetryDone = true;
      _retry();
    }
    if (!notify) {
      _notice = notice;
      _slow = slow;
      _stuck = stuck;
      return;
    }
    setState(() {
      _slow = slow;
      _stuck = stuck;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _autoRetry?.cancel();
    // البوابة اتفتحت فعلًا: نمسح البداية عشان الدخول الجاي يبدأ من الصفر.
    if (appState.privateMirrorCurrent) _pendingSince.remove(_pendingKey);
    super.dispose();
  }

  void _retry() {
    final session = AuthEpoch.capture();
    final generation = appState.loginGeneration;
    final scope = appState.loginScopeSignature();
    bool current() => session != null && session.valid &&
        generation == appState.loginGeneration &&
        scope == appState.loginScopeSignature();
    appState.setPrivateMirrorError(null);
    // إعادة المحاولة اليدوية بتبدأ عدّاد جديد — المستخدم طلب المحاولة دلوقتي.
    _since = DateTime.now();
    _pendingSince[_pendingKey] = _since;
    if (mounted) setState(_startTimers);
    // الزرار ميرميش استثناء أبدًا: لو المزامنة نفسها فشلت بشكل متزامن (فتحة
    // باردة/خلفية لسه مش جاهزة) بنعرض حالة الخطأ تاني بدل ما الاستثناء يطلع
    // من onPressed ويبان الزرار بايظ.
    Future<dynamic> attempt;
    try {
      attempt = CloudSync.retryLoginLoad();
    } catch (e) {
      appState.setPrivateMirrorError('تعذر بدء المزامنة. جرّب تاني بعد لحظة.');
      return;
    }
    unawaited(attempt.then((r) {
      if (!current()) return;
      if (r.status == LoginLoadStatus.success) {
        _autoAttempts = 0;
        _autoRetry?.cancel();
        appState.setPrivateMirrorError(null);
        // التحميل الحقيقي نجح: الشريط يتشال ووضع النسخة المحفوظة يتطفي — وإلا الزرار
        // يبان كأنه ماعملش حاجة والإحساس يفضل إنك على نسخة قديمة.
        appState.clearOfflineSnapshotMode();
        if (mounted) ScaffoldMessenger.maybeOf(context)?.hideCurrentMaterialBanner();
      } else if (r.status != LoginLoadStatus.cancelled) {
        final secs = _scheduleAutoRetry();
        appState.setPrivateMirrorError(_busy()
            ? 'خدمة المنصة مشغولة مؤقتًا — بتشوف آخر نسخة محفوظة من بياناتك. بنحاول تلقائيًا كل $secs ثانية.'
            : 'تعذر إكمال تحميل بعض البيانات (${r.status.name}: ${r.failureKeys.join(",")}${r.failureKeys.contains('directory') && CloudSync.lastDirErr.isNotEmpty ? ' / ${CloudSync.lastDirErr}' : ''}). اضغط إعادة المحاولة.');
      }
    }, onError: (e) {
      if (!current()) return;
      final secs = _scheduleAutoRetry();
      appState.setPrivateMirrorError(_busy()
          ? 'خدمة المنصة مشغولة مؤقتًا — بتشوف آخر نسخة محفوظة من بياناتك. بنحاول تلقائيًا كل $secs ثانية.'
          : 'تعذر إكمال تحميل بعض البيانات (error: ${e.runtimeType}). اضغط إعادة المحاولة.');
    }));
  }

  /// الخدمة نفسها مشغولة (كوتة/503) ولا جلسة بايظة؟ المصدر واحد للتسمية.
  static bool _busy() =>
      CloudSync.examSyncStale ||
      CloudSync.lastReadFailureKind == ServiceFailureKind.busy;

  /// إعادة محاولة تلقائية واحدة في كل مرة بتباعد أسّي: ٢، ٤، ٨… بحد أقصى ٦٠ ثانية.
  /// بترجّع عدد الثواني عشان الشريط يقوله للمستخدم.
  int _scheduleAutoRetry() {
    final int exp = _autoAttempts.clamp(0, 6).toInt();
    final int secs = (1 << exp).clamp(2, 60).toInt();
    _autoAttempts++;
    _autoRetry?.cancel();
    if (!mounted) return secs;
    _autoRetry = Timer(Duration(seconds: secs), () {
      if (mounted && appState.privateMirrorError != null) _retry();
    });
    return secs;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final err = appState.privateMirrorError;
        final quotaHint = CloudSync.lastSyncError.contains('حد القراءة');
        final stuck = _stuck && err == null;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err == null && !stuck && !_offlineFirstRun)
                  const CircularProgressIndicator()
                else
                  const Icon(Icons.sync_problem_rounded, size: 40),
                const SizedBox(height: 12),
                Text(
                  err ??
                      (_offlineFirstRun
                          ? 'محتاج نت أول مرة بس. بعد أول دخول، التطبيق بيفتح أوفلاين عادي.'
                          : stuck
                              ? 'السيرفر مشغول دلوقتي، جرّب تاني بعد شوية.'
                              : 'جاري تحميل بياناتك...'),
                  textAlign: TextAlign.center,
                ),
                if (err == null && _notice && !stuck) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'النت بطيء والتطبيق لسه بيحمّل بياناتك — استنى شوية.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
                if (quotaHint) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'السيرفر وصل لحد التحميل اليومي، وهيرجع لوحده بعد شوية.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
                if (err != null || stuck || _offlineFirstRun) ...[
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: widget.onRetry ?? _retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('جرّب تاني'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// حارس مسار خاص تفاعلي: أي شاشة خاصة مفتوحة فعلًا تُغلق نفسها عند انغلاق
/// البوابة (تسجيل دخول جديد/إبطال جلسة/خروج) بدل أن تحتفظ بمرآة قديمة،
/// وتعرض حالة الانتظار الصادقة إذا بُنيت والبوابة مغلقة. الاستثناء الوحيد
/// هو مسار نقل الامتحان النشط، ولا يمر عبر هذا الحارس أصلًا.
class PrivateRouteGuard extends StatefulWidget {
  const PrivateRouteGuard({super.key, required this.child});
  final Widget child;

  @override
  State<PrivateRouteGuard> createState() => _PrivateRouteGuardState();
}

class _PrivateRouteGuardState extends State<PrivateRouteGuard> {
  Route<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    appState.addListener(_watch);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = ModalRoute.of(context);
    if (r != null && !identical(r, _route)) {
      _route = r;
      // سجّل إيصال المالك لحظة إنشاء المسار — دائمًا، سواء البوابة مفتوحة أو
      // مغلقة (دفع مباشر/ردّ مجدول أثناء الإغلاق لا يتسرب). يُلتقط مرة واحدة
      // لكل نسخة مسار: إعادة فتح البوابة أو إعادة البناء لا تجدّد إيصالًا قديمًا.
      appState.registerPrivateRoute(r);
    }
  }

  @override
  void dispose() {
    final r = _route;
    if (r != null) appState.unregisterPrivateRoute(r);
    appState.removeListener(_watch);
    super.dispose();
  }

  /// مالك قديم؟ إيصال المسار لا يطابق المالك الحاكم الحالي (جيل/نطاق مختلف
  /// أو جلسة مبطلة) — لا يتجدد أبدًا حتى لو أُعيد فتح البوابة قبل الإطار.
  bool get _staleOwner {
    final r = _route;
    return r != null && appState.privateRouteStale(r);
  }

  void _watch() {
    if (!mounted) return;
    // إعادة بناء دائمًا عند كل إشعار: المطابق المقنَّع يظهر فور فتح بوابته
    // (الإغلاق السابق تركه على حجاب الانتظار)، والقديم يُقنَّع في نفس الجولة.
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // إغلاق ذاتي دقيق: فقط المسار الملتقط نفسه، وحصرًا حين يكون نشطًا
      // وما زال الحالي. maybePop عامًّا قد يُسقط مسارًا آخر معفيًا (الامتحان
      // النشط) إذا سبقه التطهير المركزي بإزالة مسارنا ولم يُلغَ تركيبنا بعد؛
      // والمالك غير الحاكم يُزال بمساره الخاص لا بإسقاط الحالي أبدًا.
      if (_staleOwner && _route!.isActive && _route!.isCurrent) {
        Navigator.of(context).maybePop();
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      ((appState.privateMirrorCurrent || appState.privateMirrorError != null) && !_staleOwner)
          ? widget.child
          : const Scaffold(body: SafeArea(child: PrivateMirrorPending()));
}

/// قسم خاص داخل شاشة هجينة (كتالوج عام + أقسام خاصة). آمن-للمالك:
/// يلتقط إيصال مالك كاملًا (جلسة + جيل + نطاق) لحظة إنشائه — مغلقًا أو
/// مفتوحًا — ولا يتجدد أبدًا بإعادة فتح البوابة. العرض كسول: الودجت الخاص
/// يُبنى فقط تحت مالك حاكم مطابق، فيُعاد حل بياناته ونصوصه وردوده طازجة في
/// كل بناء؛ قسم بإيصال قديم (خروج/جيل جديد/ABA بنفس الحساب) لا يعيد عرض
/// طفله أو ردوده إطلاقًا — يبقى مقنَّعًا بينما الكتالوج العام يعيش.
class PrivateMirrorSection extends StatefulWidget {
  const PrivateMirrorSection({super.key, required this.builder, this.placeholder});

  /// بناء كسول للإسقاط الخاص: يُستدعى فقط عند بوابة مفتوحة وإيصال مطابق،
  /// فيقرأ مرايا المالك الحالي لحظة البناء (لا التقاط مبكر لردود المالك القديم).
  final WidgetBuilder builder;

  /// ما يظهر مكان القسم وهو مقنَّع؛ الافتراضي صف «يتطلب تسجيل الدخول».
  final Widget? placeholder;

  @override
  State<PrivateMirrorSection> createState() => _PrivateMirrorSectionState();
}

class _PrivateMirrorSectionState extends State<PrivateMirrorSection> {
  /// إيصال المالك لحظة إنشاء القسم: لا يتجدد أبدًا. يُسنَد صراحة في initState —
  /// late-بالتهيئة كسول عند أول قراءة، وبناءُ المقنَّع يقصر الدائرة قبل قراءته
  /// فيلتقط مالكًا لاحقًا خطأً (ثقب الإغلاق-عند-التركيب).
  late final PrivateRouteReceipt _receipt;

  void _watch() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _receipt = appState.currentOwnerReceipt();
    appState.addListener(_watch);
  }

  @override
  void dispose() {
    appState.removeListener(_watch);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!appState.privateMirrorCurrent ||
        !appState.ownerReceiptMatches(_receipt)) {
      return widget.placeholder ?? const _PrivateSectionLocked();
    }
    // مالك مطابق حاكم: بناء كسول طازج يحل بيانات المالك الحالي وردوده.
    return widget.builder(context);
  }
}

class _PrivateSectionLocked extends StatelessWidget {
  const _PrivateSectionLocked();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(Icons.lock_outline, size: 18),
          SizedBox(width: 8),
          Text('هذا القسم يتطلب تسجيل الدخول', style: TextStyle(fontSize: 13)),
        ]),
      );
}


/// شريط حالة المرآة الخاصة: مش بيحجب الشاشة. بيعرض سبينر ونص «جاري التحميل»،
/// وبعد ٥ ثواني بدون اكتمال بيضيف سطر إن المزامنة بطيئة وزرار «جرّب تاني»
/// (نفس إيصال تحميل الدخول الصارم اللي البوابة بتستخدمه). بيختفي تمامًا لحظة
/// ما [appState.privateMirrorCurrent] يبقى true، فالشكل النهائي ما بيتغيّرش.
class MirrorStatusNotice extends StatefulWidget {
  const MirrorStatusNotice({super.key, this.label = 'جاري تحميل بياناتك…'});

  /// نص السطر الأساسي؛ الشاشات بتحط اسم الشاشة زي «جاري تحميل لوحة التحكم…».
  final String label;

  @override
  State<MirrorStatusNotice> createState() => _MirrorStatusNoticeState();
}

class _MirrorStatusNoticeState extends State<MirrorStatusNotice> {
  static const Duration _slowAfter = Duration(seconds: 5);

  Timer? _slowTimer;
  bool _slow = false;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
    _armSlowTimer();
  }

  void _armSlowTimer() {
    _slowTimer?.cancel();
    _slowTimer = Timer(_slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() {
      _retrying = true;
      _slow = false;
    });
    _armSlowTimer();
    try {
      await CloudSync.retryLoginLoad();
    } catch (_) {
      // الفشل بيظهر في سطر حالة المزامنة، مش هنا.
    }
    if (mounted) setState(() => _retrying = false);
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (appState.privateMirrorCurrent) return const SizedBox.shrink();
    // مزامنة ناجحة وصلت خلاص (فيها وقت) = مفيش حاجة بتتحمّل، فالشريط يختفي فورًا
    // حتى لو بوابة المرآة لسه بتقفل. مفيش رسالة «بطيئة» تفضل قدام المستخدم.
    final DateTime? syncedAt = CloudSync.lastPush ?? CloudSync.lastPull;
    if (syncedAt != null && CloudSync.lastSyncError.isEmpty) return const SizedBox.shrink();
    // جلسة مش حية (انتهت، أو اتلغت بعد تغيير كلمة السر): مفيش تحميل هيبدأ أصلًا،
    // فالشريط لازم يقول الحقيقة ويوري طريق للدخول بدل ما يلف على الفاضي للأبد.
    if (!CloudBackend.signedIn) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1B1830),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.45)),
          ),
          child: Row(children: [
            const Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFFFBBF24)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'الجلسة مش متصلة بالسيرفر — سجّل دخول من جديد عشان المزامنة تشتغل.',
                style: TextStyle(fontSize: 12.5, color: Colors.white),
              ),
            ),
            TextButton.icon(
              onPressed: () async {
                try {
                  await CloudBackend.signOut();
                } catch (_) {}
              },
              icon: const Icon(Icons.login_rounded, size: 16),
              label: const Text('تسجيل الدخول', style: TextStyle(fontSize: 12)),
            ),
          ]),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1830),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFA855F7).withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFA855F7)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _slow ? '${widget.label} لسه شغال…' : widget.label,
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                ),
              ),
            ]),
            if (_slow) ...[
              const SizedBox(height: 6),
              Row(children: [
                const Expanded(
                  child: Text(
                    'المحتوى شغال، والبيانات بتتحدّث لوحدها.',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ),
                TextButton.icon(
                  onPressed: _retrying ? null : _retry,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('جرّب تاني', style: TextStyle(fontSize: 12)),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
