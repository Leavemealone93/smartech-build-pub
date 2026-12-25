import 'labs_catalog_screen.dart';
import '../services/kv_prefs.dart';
import 'learn_play.dart';
import 'platform_management.dart' show OwnedCodesScreen;
import '../widgets/platform_logo.dart';
import '../widgets/glass.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import '../state.dart';
import '../data/firebase_backend.dart';
import '../data/tahdir_tools.dart' show kTahdirCard, kTahdirBorder, kTahdirPurple;
import '../services/local_profile_snapshot.dart';
import '../services/login_offers.dart';
import 'home.dart';
import 'news.dart';
import 'platform_bot.dart';
import 'faraon.dart';
import '../widgets/offline_gate.dart';
import 'pages.dart';
import 'community.dart';
import 'chats.dart';
import 'notifications.dart';
import 'dashboard.dart';
import 'python_course_screen.dart';
import 'labs_screen_native.dart' if (dart.library.js_interop) 'labs_screen.dart';
import 'islamiat.dart';
import 'educational_sections.dart';
import 'mulazem.dart';
import 'question_editor.dart';
import 'account.dart';
import 'role_select.dart';
import 'dart:async';
import '../services/active_exam.dart';
import 'scheduled_work.dart' show WorkAttemptScreen;

/// حماية الأقسام من الزائر: المناهج الدراسية، تعلم البرمجة، المعامل، تجهيز المذكرات، فرعون.
/// الزائر يتحوّل لتسجيل الدخول، وبعد الدخول يرجع للقسم اللي كان عايزه.
String? pendingAfterLogin;
DateTime? _pendingAt;
void clearPendingAfterLogin() { pendingAfterLogin = null; _pendingAt = null; }
bool guestGate(BuildContext context, String key) {
  if (appState.role != UserRole.none) return false;
  pendingAfterLogin = key;
  _pendingAt = DateTime.now();
  // قرار محمد ٢٥ ديسمبر ٢٠٢٦: أي حساب زائر يفتح أي حاجة في المنصة → رسالة
  // «سجل الآن» بزرار واحد → اختيار الدور → شاشة الدخول.
  // الاستثناء الوحيد: إسلاميات وروايات (مفتوحين، بدون رسالة وبدون علامة مائية).
  showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: kTahdirCard,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: kTahdirBorder)),
        content: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'سجل الآن',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: wc()),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('guest-signup-now'),
              style: FilledButton.styleFrom(
                backgroundColor: kTahdirPurple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(dctx);
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const RoleSelectScreen()));
              },
              child: const Text('سجل الآن',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
          ),
        ],
      ),
    ),
  );
  return true;
}
/// البنود المفتوحة للزائر (قرار المالك 2026-12-14): المناهج الدراسية، تعلّم
/// البرمجة، المعامل، فرعون. الشاشات نفسها بتعرض «سجل الآن» عند أى محتوى محتاج
/// حساب، بدل ما البند يرمى الزائر على شاشة اختيار الدور. المتبقى محجوب عن
/// الزائر: تجهيز المذكرات بس.
String? _guardKeyForTarget(int t) => t == -4 ? 'mulazem' : t == -9 ? 'labs' : null;
/// قرار محمد (2026-12-20، فحص الأدوار): الزائر بيفتح القسم من أى مسار — القائمة
/// الجانبية، الشريط السفلى، أو كروت الرئيسية — وبيشوف «سجل الآن» جوه القسم،
/// بدل ما التنقل يرجّعه على شاشة اختيار الدور. المحجوب عنه أدوات شغل مش محتوى:
/// تجهيز المذكرات (-4)، بنك الأسئلة (-5)، إدارة الأكواد (-6).
// قرار محمد ٢٥ ديسمبر ٢٠٢٦: كل الأقسام مقفولة على الزائر برسالة «سجل الآن»،
// ما عدا إسلاميات (-2) وروايات. الرئيسية لسه مؤجلة بقراره.
const Set<int> kGuestBlockedTargets = {-3, -4, -5, -6, -7, -8, -9};
bool guestCanOpenTarget(int t) => !kGuestBlockedTargets.contains(t);

/// الزائر: تسجيل الدخول مطلوب لأدوات الشغل المحجوبة بس.
bool guestGateTarget(BuildContext context, int t) {
  if (appState.role != UserRole.none) return false;
  if (guestCanOpenTarget(t)) return false;
  return guestGate(context, _guardKeyForTarget(t) ?? 'nav_$t');
}

class ShellScreen extends StatefulWidget {
  final int initialTab;
  const ShellScreen({super.key, this.initialTab = 0});
  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  late int _tab = widget.initialTab;

  // تطهير مالك-واعٍ للمسارات الخاصة عند أي إشعار بوابة (فتح أو إغلاق):
  // يزيل فقط المسارات المملوكة لجيل دخول غير الحالي، فلا تنجو مرآة مالك
  // قديم إن أُغلقت البوابة ثم أُعيد فتحها قبل الإطار، ولا تُلغي إعادة الفتح
  // تطهير المالك القديم، ولا تُمس مسارات المالك الجديد أو العامة إطلاقًا.
  // بلا مرايا حالة محلية ولا أرتال قابلة للإلغاء.
  @override
  void initState() {
    super.initState();
    appState.bootMark('shell');
    appState.addListener(_gateWatch);
    // عروض ما بعد الدخول (بصمة/مفتاح مرور) تُنفَّذ من هذه الوجهة الحية بعد
    // أول إطار مرسوم فعلًا — لا من شاشة الدخول التي أُهملت بالانتقال.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) LoginOffers.runPending(context);
      if (mounted) _runPendingDest();
      if (mounted) unawaited(_resumeOpenExam());
    });
  }

  void _runPendingDest() {
    final k = pendingAfterLogin;
    final at = _pendingAt;
    if (k == null || appState.role == UserRole.none) return;
    clearPendingAfterLogin();
    if (at == null || DateTime.now().difference(at).inMinutes > 30) return;
    Widget? page;
    if (k == 'curricula') page = const EducationalSectionsScreen();
    if (k == 'python') page = const PythonCoursesScreen();
    if (k == 'labs') page = const LabsCatalogScreen();
    if (k == 'mulazem' && canOpenMulazem) page = const MulazemHomeScreen();
    if (k == 'faraon') { setState(() => _tab = 3); return; }
    if (page != null) { final w = page; Navigator.of(context).push(MaterialPageRoute(builder: (_) => w)); }
  }

  void _gated(String key, VoidCallback go) {
    // الزائر بيفتح القسم ويشوف «سجل الآن» جوه (قرار محمد 2026-12-20، فحص الأدوار).
    // المحجوب عنه: تجهيز المذكرات — أداة شغل مش محتوى.
    if (key == 'mulazem' && appState.role == UserRole.none) {
      Navigator.pop(context);
      guestGate(context, key);
    } else { go(); }
  }

  @override
  void dispose() {
    appState.removeListener(_gateWatch);
    super.dispose();
  }

  // After a reload the private data comes back in the background. Reopen the
  // exam attempt that was open before the reload once its exam row and attempt
  // are loaded. The marker is cleared only when the exam and attempt are loaded
  // AND the attempt is truly gone, submitted or expired (or the actor differs);
  // while the exam list is empty or the exam row is missing we keep the marker
  // and retry on the next appState notification (_gateWatch).
  bool _resumeDone = false;
  bool _resumeBusy = false;
  Map<String, String>? _resumeMarker;
  bool _resumeMarkerLoaded = false;
  Future<void> _resumeOpenExam() async {
    if (_resumeDone || _resumeBusy) return;
    if (appState.role != UserRole.student || !appState.privateMirrorCurrent) return;
    _resumeBusy = true;
    try {
      if (!_resumeMarkerLoaded) {
        _resumeMarker = await ActiveExamMarker.load();
        _resumeMarkerLoaded = true;
      }
      final m = _resumeMarker;
      if (m == null) { _resumeDone = true; return; }
      if (!mounted || !appState.privateMirrorCurrent) return;
      if (m['actor'] != appState.actorId) {
        _resumeDone = true;
        await ActiveExamMarker.clear();
        return;
      }
      for (final w in appState.visibleWorks) {
        if (w.id != m['work'] || w.kind != 'exam') continue;
        // The exam row is loaded. Look for the attempt.
        for (final a in appState.attemptsFor(w)) {
          if (a.id != m['attempt']) continue;
          if (a.submitted || !DateTime.now().isBefore(a.deadline)) {
            _resumeDone = true;
            await ActiveExamMarker.clear();
            return;
          }
          if (appState.examScreenOpen) { _resumeDone = true; return; }
          _resumeDone = true;
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => WorkAttemptScreen(work: w, attempt: a)));
          return;
        }
        // Exam row present but the attempt is not in the loaded attempts: keep
        // waiting only while attempts for this exam are empty (not loaded yet).
        if (appState.attemptsFor(w).isNotEmpty) {
          _resumeDone = true;
          await ActiveExamMarker.clear();
        }
        return;
      }
      // Exam row not loaded (empty list or other exams only): keep the marker, retry later.
    } finally {
      _resumeBusy = false;
    }
  }

  void _gateWatch() {
    if (!mounted) return;
    unawaited(_resumeOpenExam());
    // بعد الإطار: أزل مسارات المالك القديم (إن وجدت) وأبقِ كل ما عداه.
    // الامتحان المعفى بنفس الجلسة يُقيَّم لحظة التنفيذ داخل state.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      appState.purgeStalePrivateRoutes(Navigator.of(context));
    });
  }
  // موضع زر فرعون شات بوت العائم - المستخدم يقدر يسحبه فوق وتحت
  double _botFabBottom = 96;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final role = appState.role;
        final tab2Label = role == UserRole.student
            ? appState.tx('nav_courses_student','دروسي')
            : role == UserRole.parent
                ? appState.tx('nav_child_parent','ابني')
                : appState.tx('nav_dashboard','لوحة التحكم');
        final screenW = MediaQuery.sizeOf(context).width;
        final wide = screenW >= 700;
        // على تاب فرعون والشاشات المتوسطة (تابلت): بانل مضغوط أيقونات-بس عشان الشات ياخد مساحته.
        final compactPanel = _tab == 3 && screenW < 1100;
        final pages = [
          const HomeScreen(),
          DashboardScreen(role: role),
          const NewsScreen(),
          const OfflineGate(section: 'فرعون', child: FaraonScreen()),
          const AccountScreen(),
          if (wide) ...[
            const TeachersPage(embedded: true),
            const CoursesPage(embedded: true),
            const AboutPage(embedded: true),
            const ContactPage(embedded: true),
            const ChatsListScreen(embedded: true),
            const NotificationsScreen(embedded: true),
            const BookStorePage(),
            const NovelsPage(),
            const CommunityListScreen(embedded: true),
            const LearnPlayScreen(),
          ],
        ];
        if (_tab >= pages.length) _tab = 0;
        final titles = [appState.tx('nav_home','الرئيسية'), tab2Label, 'آخر الأخبار', appState.tx('nav_faraon','فرعون'), appState.tx('nav_account','حسابي'), appState.tx('menu_teachers','المدرّسون'), 'الكورسات', 'من نحن', 'تواصل معنا', 'الرسائل', 'الإشعارات', 'متجر الكتب', 'روايات', 'المجتمع', 'العب واتعلم'];
        final appBar = AppBar(
            backgroundColor: pal.light ? pal.bar : pal.card,
            foregroundColor: pal.light ? pal.card : Colors.white,
            elevation: 0,
            leadingWidth: wide ? null : 84,
            leading: wide ? null : Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: const [
                SizedBox(width: 48, child: DrawerButton()),
                PlatformLogo(size: 32),
              ],
            ),
            centerTitle: wide ? null : false,
            bottom: wide ? PreferredSize(
              preferredSize: const Size.fromHeight(1.4),
              child: Container(
                height: 1.4,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFA855F7), Color(0xFF22D3EE)],
                  ),
                ),
              ),
            ) : null,
            titleSpacing: wide ? null : 0,
            title: wide
                ? Text(titles[_tab], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))
                : FittedBox(fit: BoxFit.scaleDown, child: Text(appState.platformName, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20))),
            actions: [
              IconButton(
                tooltip: 'بحث سريع',
                icon: glassIconOr(Icons.search_rounded, size: wide ? 30 : 24),
                onPressed: () => showSearch(context: context, delegate: QuickSearch()),
              ),
              IconButton(
                tooltip: 'الإشعارات',
                icon: Badge(
                  isLabelVisible: appState.unreadNotifications > 0,
                  backgroundColor: const Color(0xFFE41E3F),
                  textColor: Colors.white,
                  textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11),
                  label: Text('${appState.unreadNotifications}'),
                  child: glassIconOr(Icons.notifications_none_rounded, size: wide ? 30 : 24),
                ),
                onPressed: () {
                  if (wide) {
                    setState(() => _tab = 10);
                  } else {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
                  }
                },
              ),
              IconButton(
                tooltip: 'الرسائل',
                icon: Badge(
                  isLabelVisible: appState.unreadChats > 0,
                  backgroundColor: const Color(0xFFE41E3F),
                  textColor: Colors.white,
                  textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11),
                  label: Text('${appState.unreadChats}'),
                  child: glassIconOr(Icons.messenger_outline_rounded, size: wide ? 30 : 24),
                ),
                onPressed: () {
                  if (wide) {
                    setState(() => _tab = 9);
                  } else {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatsListScreen()));
                  }
                },
              ),
            ],
          );
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: wide ? null : appBar,
          drawer: wide ? null : Drawer(
            backgroundColor: pal.card,
            child: SafeArea(
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                  child: Row(children: [
                    const PlatformLogo(size: 42),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(appState.platformName, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: wc(), fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onLongPress: () async {
                          final uid = CloudBackend.uid;
                          final snap = uid.isEmpty ? false : await LocalProfileSnapshot.exists(uid);
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: const Text('تشخيص الجلسة'),
                              content: SelectableText(
                                  'uid: ${uid.isEmpty ? '-' : uid}\n'
                                  'email: ${CloudBackend.email}\n'
                                  'role: ${appState.role.name}\n'
                                  'name: ${appState.userName.isEmpty ? '(فاضي)' : appState.userName}\n'
                                  'photo: ${appState.profilePhotoUrl == null ? 'لا' : 'نعم'}\n'
                                  'signedIn: ${CloudBackend.signedIn}\n'
                                  'localSnapshot: $snap\n'
                                  'openPath: ${appState.sessionOpenPath.isEmpty ? '-' : appState.sessionOpenPath}\n'
                                  'restoreDiag: ${appState.sessionRestoreDiag.isEmpty ? '-' : appState.sessionRestoreDiag}\n'
                                  'logoutDiag: ${appState.logoutDiag.isEmpty ? '-' : appState.logoutDiag}\n'
                                  'kv: ${KvPrefs.flags()}\n'
                                  'boot: ${appState.bootMarks.join(' | ')}'),
                            ),
                          );
                        },
                        child: Text(appState.role == UserRole.none ? 'زائر' : '${appState.roleName} - ${appState.userName}',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: wc().withValues(alpha: 0.6), fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ])),
                  ]),
                ),
                Divider(color: wc().withValues(alpha: 0.1), height: 1),
                const SizedBox(height: 8),
                Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  _item(0, Icons.dashboard_rounded, appState.tx('nav_dashboard','لوحة التحكم'), () { setState(() => _tab = 1); Navigator.pop(context); }),
                  _item(1, Icons.home_rounded, 'الصفحة الرئيسية', () { setState(() => _tab = 0); Navigator.pop(context); }, guestFree: true), // مؤجلة بقرار محمد
                  _item(7, Icons.newspaper_rounded, 'آخر الأخبار', () { setState(() => _tab = 2); Navigator.pop(context); }),
                  _item(4, Icons.groups_2_rounded, 'المجتمع', () => _open(const CommunityListScreen())),
                  _item(0, Icons.mosque_rounded, 'إسلاميات', () => _open(const IslamiatScreen()), guestFree: true),
                  _item(0, Icons.school_rounded, 'المناهج الدراسية', () => _gated('curricula', () => _open(const EducationalSectionsScreen()))),
                  _item(0, Icons.code_rounded, 'تعلم البرمجة', () => _gated('python', () => _open(const PythonCoursesScreen()))),
                  _item(0, Icons.science_rounded, 'المعامل', () => _gated('labs', () => _open(const LabsCatalogScreen()))),
                  _item(0, Icons.biotech_rounded, 'مختبرات علمية', () => _gated('labs', () => _open(const LabsCatalogScreen(set: 'science')))),
                  if(canOpenMulazem)_item(0, Icons.edit_note_rounded, 'تجهيز المذكرات', () => _gated('mulazem', () => _open(const MulazemHomeScreen()))),
                  if(appState.canManagePlatform)_item(0, Icons.quiz_rounded, 'بنك الأسئلة', () => _open(const QuestionBankScreen())),
                  _item(0, Icons.sports_esports_rounded, 'العب واتعلم', () => _open(const LearnPlayScreen())),
                  _item(5, Icons.menu_book_rounded, 'روايات', () => _open(const NovelsPage()), guestFree: true),
                  _item(0, Icons.auto_awesome_rounded, appState.tx('nav_faraon','فرعون'), () => _gated('faraon', () { setState(() => _tab = 3); Navigator.pop(context); })),
                  _item(5, Icons.groups_rounded, appState.tx('menu_teachers','المدرّسون'), () => _open(const TeachersPage())),
                  _item(6, Icons.video_library_rounded, 'الكورسات', () => _open(const CoursesPage())),
                  if(appState.privateMirrorCurrent&&(appState.role==UserRole.admin||appState.role==UserRole.teacher||appState.role==UserRole.assistant))_item(6, Icons.vpn_key_rounded, 'إدارة الأكواد', () => _open(const OwnedCodesScreen())),
                  _item(4, Icons.storefront_rounded, 'متجر الكتب', () => _open(const BookStorePage())),
                  _item(1, Icons.info_rounded, 'من نحن', () => _open(const AboutPage())),
                  _item(2, Icons.call_rounded, 'تواصل معنا', () => _open(const ContactPage())),
                  _item(3, Icons.person_rounded, appState.tx('nav_account','حسابي'), () { setState(() => _tab = 4); Navigator.pop(context); }),
                ])),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: appState.role == UserRole.none
                      ? _authButton(Icons.login_rounded, 'دخول / تسجيل', const [Color(0xFFA855F7), Color(0xFF7C3AED)], () {
                          clearPendingAfterLogin();
                          Navigator.pop(context);
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoleSelectScreen()));
                        })
                      : _authButton(Icons.logout_rounded, 'تسجيل خروج', const [Color(0xFFFB7185), Color(0xFFE11D48)], () {
                          appState.logout();
                          Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(builder: (_) => const RoleSelectScreen()), (_) => false);
                        }),
                ),
              ]),
            ),
          ),
          body: LiquidBg(child: LayoutBuilder(builder: (context, bc) {
            final content = wide
                ? Row(children: [
                    _SidePanel(current: _tab, tab2Label: tab2Label, compact: compactPanel, onSelect: (i) { setState(() => _tab = i); }),
                    Expanded(child: Column(children: [
                      SizedBox(height: appBar.preferredSize.height + MediaQuery.paddingOf(context).top, child: appBar),
                      // هامش ١ سم يمين وشمال للمحتوى على الشاشات العريضة (بطلب المالك)
                      Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 38), child: pages[_tab])),
                    ])),
                  ])
                : pages[_tab];
            final maxBottom = (bc.maxHeight - 72).clamp(8.0, double.infinity);
            return Stack(fit: StackFit.expand, children: [
              content,
              // على تاب فرعون نفسه الزرار ده ملوش لازمة وبيغطي زرار الإرسال.
              Positioned(
                bottom: _botFabBottom.clamp(8.0, maxBottom),
                left: 16,
                child: GestureDetector(
                  onVerticalDragUpdate: (d) => setState(() {
                    _botFabBottom = (_botFabBottom - d.delta.dy).clamp(8.0, maxBottom);
                  }),
                  child: FloatingActionButton(
                    heroTag: 'bot',
                    tooltip: 'فرعون شات بوت - اسحبني فوق أو تحت',
                    backgroundColor: AppColors.skyBlue,
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlatformBotScreen())),
                    child: const PlatformLogo(size: 46),
                  ),
                ),
              ),
            ]);
          })),
          bottomNavigationBar: wide ? null : BottomNavigationBar(
            backgroundColor: pal.light ? pal.bar : pal.card,
            selectedItemColor: pal.navSel,
            unselectedItemColor: pal.light ? const Color(0xFF4B5563) : wc(0.54),
            currentIndex: _tab,
            // الزائر بيتنقّل عادى بين التابات (قرار محمد 2026-12-20، فحص الأدوار)؛
            // المحتوى اللي محتاج حساب بيعرض «سجل الآن» جوه الشاشة نفسها.
            onTap: (i) => setState(() => _tab = i),
            items: [
              BottomNavigationBarItem(icon: glassIconOr(Icons.home_rounded, size: 26), label: appState.tx('nav_home','الرئيسية')),
              BottomNavigationBarItem(
                  icon: role == UserRole.student
                      ? glassIconOr(Icons.play_circle_rounded)
                      : role == UserRole.parent
                          ? glassIconOr(Icons.child_care_rounded)
                          : glassIconOr(Icons.dashboard_rounded, size: 26),
                  label: tab2Label),
              BottomNavigationBarItem(icon: glassIconOr(Icons.newspaper_rounded, size: 26), label: appState.tx('nav_news','الأخبار')),
              BottomNavigationBarItem(icon: glassIconOr(Icons.auto_awesome_rounded, size: 27), label: appState.tx('nav_faraon','فرعون')),
              BottomNavigationBarItem(icon: glassIconOr(Icons.person_rounded, size: 26), label: appState.tx('nav_account','حسابي')),
            ],
          ),
        );
      },
    );
  }

  Widget _item(int i, IconData icon, String title, VoidCallback onTap, {bool guestFree = false}) {
    final (n1, n2) = _menuPalette[i % _menuPalette.length];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: pal.card.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA855F7).withValues(alpha: 0.16), width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        // الزائر: البنود المستثناة بس (إسلاميات · روايات · من نحن · تواصل معنا ·
        // الرئيسية المؤجلة) بتفتح له؛ الباقي بيشوف «سجل الآن» (قرار ٢٥ ديسمبر).
        onTap: () {
          if (!guestFree && appState.role == UserRole.none) {
            Navigator.pop(context);
            guestGate(context, title);
            return;
          }
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            _menuTile(n1, n2, icon, size: 36, iconSize: 19),
            const SizedBox(width: 12),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: wc().withValues(alpha: 0.92), fontWeight: FontWeight.w700, fontSize: 13.5))),
          ]),
        ),
      ),
    );
  }

  Widget _authButton(IconData icon, String label, List<Color> g, VoidCallback onTap) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: g),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: wc().withValues(alpha: 0.18), width: 1),
        boxShadow: [BoxShadow(color: g.first.withValues(alpha: 0.45), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(width: 38, height: 38,
                decoration: BoxDecoration(color: wc().withValues(alpha: 0.22), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 20, color: wc())),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: TextStyle(color: wc(), fontWeight: FontWeight.w800, fontSize: 14.5))),
          ]),
        ),
      ),
    );
  }

  void _open(Widget page) {
    Navigator.pop(context);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }
}

const _menuPalette = [
  (Color(0xFFA855F7), Color(0xFF7C3AED)),
  (Color(0xFF22D3EE), Color(0xFF0284C7)),
  (Color(0xFFF472B6), Color(0xFFC026D3)),
  (Color(0xFF818CF8), Color(0xFF4F46E5)),
  (Color(0xFF2DD4BF), Color(0xFF0D9488)),
  (Color(0xFFFBBF24), Color(0xFFD97706)),
  (Color(0xFF34D399), Color(0xFF059669)),
];

const kMenuPalette = _menuPalette;

Widget kMenuTile(Color n1, Color n2, IconData icon, {double size = 38, double iconSize = 20}) =>
    _menuTile(n1, n2, icon, size: size, iconSize: iconSize);

Widget _menuTile(Color n1, Color n2, IconData icon, {double size = 38, double iconSize = 20}) {
  final glassAsset = kGlassIconAssets[icon.codePoint];
  if (glassAsset != null) {
    return SizedBox(width: size, height: size, child: Image.asset(glassAsset, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [n1, n2], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: wc(), size: iconSize),
    )));
  }
  return Container(
    width: size, height: size,
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: [n1, n2], begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(12),
      boxShadow: [BoxShadow(color: n1.withValues(alpha: 0.45), blurRadius: 10, spreadRadius: -3)],
    ),
    child: Icon(icon, color: wc(), size: iconSize),
  );
}

class QuickSearch extends SearchDelegate<String> {
  static const _suggestions = [
    'الكورسات', 'المدرّسون', 'متجر الكتب', 'روايات', 'الأخبار',
    'فرعون', 'لوحة التحكم', 'الأسئلة الشائعة', 'تواصل معنا',
  ];
  @override
  String get searchFieldLabel => 'ابحث في الدروس والكورسات...';
  @override
  List<Widget> buildActions(BuildContext context) => [
        IconButton(
          icon: glassIconOr(Icons.mic_rounded),
          tooltip: 'بحث صوتي',
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('البحث الصوتي هيتفعّل قريب'),
              behavior: SnackBarBehavior.floating,
            ));
          },
        ),
        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => query = ''),
      ];
  @override
  Widget buildLeading(BuildContext context) =>
      IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: () => close(context, ''));
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);
  @override
  Widget buildSuggestions(BuildContext context) {
    final q = query.trim();
    final list = q.isEmpty ? _suggestions : _suggestions.where((e) => e.contains(q)).toList();
    if (list.isEmpty) {
      return const Center(child: Text('لا توجد نتائج - المحتوى لسه هيتضاف'));
    }
    return ListView(children: [
      for (final s in list)
        ListTile(
          leading: glassIconOr(Icons.search_rounded, color: Color(0xFF1B3FA0)),
          title: Text(s),
          onTap: () => close(context, s),
        ),
    ]);
  }
}

// ─── لوحة التنقل الجانبية للتابلت والشاشات الواسعة ───
class _SidePanel extends StatelessWidget {
  final int current;
  final String tab2Label;
  final ValueChanged<int> onSelect;
  final bool compact;
  const _SidePanel({required this.current, required this.tab2Label, required this.onSelect, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, int)>[
      (Icons.dashboard_rounded, appState.tx('nav_dashboard','لوحة التحكم'), 1),
      (Icons.home_rounded, 'الصفحة الرئيسية', 0),
      (Icons.newspaper_rounded, 'آخر الأخبار', 2),
      (Icons.groups_2_rounded, 'المجتمع', 13),
      (Icons.mosque_rounded, 'إسلاميات', -2),
      // المناهج الدراسية ظاهرة للزائر كمان (قرار المالك 2026-12-14): الصفحة
      // نفسها بتعرض «سجل الآن» للزائر بدل ما ترجّعه لشاشة Welcome (لوب).
      (Icons.school_rounded, 'المناهج الدراسية', -3),
      (Icons.code_rounded, 'تعلم البرمجة', -7),
      (Icons.science_rounded, 'المعامل', -8),
      (Icons.biotech_rounded, 'مختبرات علمية', -9),
      if(canOpenMulazem)(Icons.edit_note_rounded, 'تجهيز المذكرات', -4),
      if(appState.canManagePlatform)(Icons.quiz_rounded, 'بنك الأسئلة', -5),
      (Icons.sports_esports_rounded, 'العب واتعلم', 14),
      (Icons.menu_book_rounded, 'روايات', 12),
      (Icons.auto_awesome_rounded, 'فرعون', 3),
      (Icons.groups_rounded, 'المدرّسون', 5),
      (Icons.video_library_rounded, 'الكورسات', 6),
      if(appState.privateMirrorCurrent&&(appState.role==UserRole.admin||appState.role==UserRole.teacher||appState.role==UserRole.assistant))(Icons.vpn_key_rounded, 'إدارة الأكواد', -6),
      (Icons.storefront_rounded, 'متجر الكتب', 11),
      (Icons.info_rounded, 'من نحن', 7),
      (Icons.call_rounded, 'تواصل معنا', 8),
      (Icons.person_rounded, 'حسابي', 4),
    ];
    final guest = appState.role == UserRole.none;
    if (compact) {
      return Container(
        width: 78,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [pal.card, pal.scaffold],
          ),
          border: Border(left: BorderSide(color: wc().withValues(alpha: 0.08), width: 1)),
        ),
        child: SafeArea(
          child: Column(children: [
            const Padding(padding: EdgeInsets.fromLTRB(0, 18, 0, 10), child: PlatformLogo(size: 38)),
            Divider(color: wc().withValues(alpha: 0.1), height: 1),
            const SizedBox(height: 8),
            Expanded(child: ListView(children: [for (var i = 0; i < items.length; i++) _compactItem(context, items[i].$1, items[i].$2, items[i].$3)])),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.04)]),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: wc().withValues(alpha: 0.12), width: 1),
                ),
                child: IconButton(
                  tooltip: guest ? 'دخول / تسجيل' : 'تسجيل خروج',
                  onPressed: () {
                    if (guest) {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoleSelectScreen()));
                    } else {
                      appState.logout();
                      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const RoleSelectScreen()), (_) => false);
                    }
                  },
                  icon: Icon(guest ? Icons.login_rounded : Icons.logout_rounded, color: guest ? const Color(0xFFA855F7) : const Color(0xFFFB7185), size: 22),
                ),
              ),
            ),
          ]),
        ),
      );
    }
    return Container(
      width: MediaQuery.sizeOf(context).width * 0.25,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [pal.card, pal.scaffold],
        ),
        border: Border(left: BorderSide(color: wc().withValues(alpha: 0.08), width: 1)),
      ),
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
            child: Row(children: [
              const PlatformLogo(size: 38),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: double.infinity, child: FittedBox(
                  fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart,
                  child: Text(appState.platformName, maxLines: 1, softWrap: false,
                      style: TextStyle(color: wc(), fontWeight: FontWeight.w800, fontSize: 14.5)))),
                const SizedBox(height: 2),
                // الاسم أساسي والدور ثانوي: «الاسم · الدور». لو الاسم مش موجود بنعرض الدور لوحده.
                (guest || appState.userName.isEmpty)
                    ? Text(guest ? 'زائر' : appState.roleName,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: wc().withValues(alpha: 0.6), fontSize: 11, fontWeight: FontWeight.w600))
                    : Text.rich(TextSpan(children: [
                        TextSpan(text: appState.userName,
                            style: TextStyle(color: wc().withValues(alpha: 0.92), fontSize: 12, fontWeight: FontWeight.w700)),
                        TextSpan(text: ' · ${appState.roleName}',
                            style: TextStyle(color: wc().withValues(alpha: 0.55), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ]), maxLines: 1, overflow: TextOverflow.ellipsis),
              ])),
            ]),
          ),
          Divider(color: wc().withValues(alpha: 0.1), height: 1),
          const SizedBox(height: 8),
          Expanded(child: ListView(children: [for (var i = 0; i < items.length; i++) _navItem(context, i, items[i].$1, items[i].$2, items[i].$3)])),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: guest
                ? _authGlass(Icons.login_rounded, 'دخول / تسجيل', const [Color(0xFFA855F7), Color(0xFF7C3AED)], () {
                    clearPendingAfterLogin();
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoleSelectScreen()));
                  })
                : _authGlass(Icons.logout_rounded, 'تسجيل خروج', const [Color(0xFFFB7185), Color(0xFFE11D48)], () {
                    appState.logout();
                    Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const RoleSelectScreen()), (_) => false);
                  }),
          ),
        ]),
      ),
    );
  }

  Widget _compactItem(BuildContext context, IconData icon, String label, int target) {
    final sel = current == target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 14),
      child: Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => guestGateTarget(context, target) ? null : target == -2
              ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IslamiatScreen()))
              : target == -6 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OwnedCodesScreen())) : target == -5 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuestionBankScreen())) : target == -4 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MulazemHomeScreen())) : target == -3 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EducationalSectionsScreen())) : target == -7 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PythonCoursesScreen())) : target == -8 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LabsCatalogScreen())) : target == -9 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LabsCatalogScreen(set: 'science'))) : onSelect(target),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 48,
            decoration: BoxDecoration(
              gradient: sel
                  ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7C3AED), Color(0xFF22D3EE)])
                  : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.04)]),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: sel ? Colors.white.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.12), width: 1),
              boxShadow: sel ? [BoxShadow(color: const Color(0xFF7C3AED).withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4))] : null,
            ),
            child: Icon(icon, size: 22, color: wc().withValues(alpha: sel ? 1.0 : 0.8)),
          ),
        ),
      ),
    );
  }

  Widget _authGlass(IconData icon, String label, List<Color> g, VoidCallback onTap) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: g),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: wc().withValues(alpha: 0.18), width: 1),
        boxShadow: [BoxShadow(color: g.first.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(children: [
            Container(width: 36, height: 36,
                decoration: BoxDecoration(color: wc().withValues(alpha: 0.22), borderRadius: BorderRadius.circular(11)),
                child: Icon(icon, size: 19, color: wc())),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: TextStyle(color: wc(), fontWeight: FontWeight.w800, fontSize: 14))),
          ]),
        ),
      ),
    );
  }

  Widget _navItem(BuildContext context, int i, IconData icon, String label, int idx) {
    final sel = current == idx;
    final (n1, n2) = _menuPalette[i % _menuPalette.length];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: sel ? null : pal.card.withValues(alpha: 0.55),
          gradient: sel
              ? const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF7C3AED)])
              : null,
          border: Border.all(color: sel ? Colors.white.withValues(alpha: 0.18) : const Color(0xFFA855F7).withValues(alpha: 0.14), width: 1),
          boxShadow: sel
              ? [BoxShadow(color: const Color(0xFFA855F7).withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4))]
              : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => guestGateTarget(context, idx) ? null : idx == -2
              ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IslamiatScreen()))
              : idx == -6 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OwnedCodesScreen())) : idx == -5 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuestionBankScreen())) : idx == -4 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MulazemHomeScreen())) : idx == -3 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EducationalSectionsScreen())) : idx == -7 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PythonCoursesScreen())) : idx == -8 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LabsCatalogScreen())) : idx == -9 ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LabsCatalogScreen(set: 'science'))) : onSelect(idx),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              if (sel)
                Container(width: 36, height: 36,
                    decoration: BoxDecoration(color: wc().withValues(alpha: 0.22), borderRadius: BorderRadius.circular(11)),
                    child: Center(child: glassIconOr(icon, size: 24)))
              else
                _menuTile(n1, n2, icon, size: 36, iconSize: 19),
              const SizedBox(width: 10),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(
                color: sel ? Colors.white : Colors.white.withValues(alpha: 0.88),
                fontWeight: sel ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5))),
              if (sel)
                Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF22D3EE), shape: BoxShape.circle)),
            ]),
          ),
        ),
      ),
    );
  }
}
