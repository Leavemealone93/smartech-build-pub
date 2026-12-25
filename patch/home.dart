import '../widgets/exp_chip.dart';
import '../widgets/card_slider.dart';
import '../widgets/partner_logo_slider.dart';
import 'courses.dart';
import 'teachers.dart';
import '../data/top_students.dart';
import '../widgets/published_lesson.dart';
import 'dart:async';
import '../data/cloud_sync.dart';
import '../services/net_status.dart';
import '../services/service_failure.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/footer.dart';
import 'role_select.dart';
import 'pages.dart';
import 'ads.dart';
import 'general_settings.dart';
import 'news.dart';
import 'scheduled_work.dart' show workDate;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// اسم الترحيب: الاسم الحالي، وإلا الاسم المحفوظ في البروفايل (name أو fullName).
  /// ممنوع نرجع «أهلاً بيك» والاسم موجود في أي مصدر محلي.
  String _greetName() {
    final u = appState.userName.trim();
    if (u.isNotEmpty) return u;
    final p = appState.accounts[appState.currentEmail.toLowerCase()];
    final saved = '${p?['name'] ?? ''}'.trim();
    if (saved.isNotEmpty) return saved;
    final full = '${p?['fullName'] ?? ''}'.trim();
    if (full.isNotEmpty) return full;
    return 'بيك';
  }

  PageController _bannerC = PageController(viewportFraction: 0.4);
  int _bannerCount = 0;
  final _scroll = ScrollController();
  int _bannerPage = 0;
  Timer? _timer;
  Set<ImageProvider<Object>> _warmedBannerImages = {};

  void _warmBannerImages() {
    // The current card, the partly visible neighbour, and the next card.
    // Use the existing public config, not a second read from Firestore.
    final providers = appState.activeAds('banner').take(3)
        .map(homeAdWarmProvider).whereType<ImageProvider<Object>>().toSet();
    for (final provider in providers.difference(_warmedBannerImages)) {
      unawaited(precacheHomeAdImage(provider, context));
    }
    _warmedBannerImages = providers;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warmBannerImages();
  }

  @override
  void initState() {
    super.initState();
    appState.addListener(_onHomeStateChanged);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_bannerC.hasClients || appState.homeImages.length < 2) return;
      final next = (_bannerC.page ?? _bannerC.initialPage.toDouble()).round() + 1;
      _bannerC.animateToPage(next, duration: const Duration(milliseconds: 500), curve: Curves.easeOut);
    });
  }

  // This route may remain a canonical const child of the application shell.
  // Own its notification subscription so public-load state repaints in place.
  void _onHomeStateChanged() {
    if (!mounted) return;
    _warmBannerImages();
    setState(() {});
  }

  @override
  void dispose() { appState.removeListener(_onHomeStateChanged); _timer?.cancel(); _bannerC.dispose(); _scroll.dispose(); super.dispose(); }

  Widget _startBox(BuildContext context, bool small) {
    return Container(
      padding: EdgeInsets.all(small ? 14 : 20),
      decoration: glassCardDeco(radius: 20, glow: 0.15),
      child: Column(children: [
        Text('جاهز تبدأ؟', style: TextStyle(fontSize: small ? 16 : 20, fontWeight: FontWeight.w800, color: wc())),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: ElevatedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoleSelectScreen())),
            icon: glassIconOr(Icons.login_rounded),
            label: const FittedBox(fit: BoxFit.scaleDown, child: Text('دخول طالب', maxLines: 1, softWrap: false)))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoleSelectScreen())),
            icon: const Icon(Icons.person_add_rounded),
            label: const FittedBox(fit: BoxFit.scaleDown, child: Text('تسجيل جديد', maxLines: 1, softWrap: false)))),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) =>
      // العرض المتاح بعد البانل الجانبي (أو عرض الشاشة على الموبايل) — كل الحسابات
      // والأبعاد بتتظبط على المساحة الفعلية دي، مش على عرض الشاشة الكلي.
      LayoutBuilder(builder: (context, cons) => _body(context, cons.maxWidth));

  Widget _body(BuildContext context, double availableWidth) {
    final loggedIn = appState.role != UserRole.none;
    // مقطوع النت ومفيش نسخة محفوظة: نعرض الحالات الفارغة المصممة بدل مؤشر
    // تحميل بيلف على الفاضي — الرئيسية تفتح وتشتغل من غير نت.
    final homeReady = appState.homeConfigLoaded || !isOnlineNow();
    // قرار محمد (2026-12-20): تخطيط واحد للرئيسية على كل المقاسات — نفس تخطيط
    // الموبايل بالحرف (نفس ترتيب الأقسام ونفس الكروت ونفس عددهم في الصف)، والفرق
    // إن كل حاجة أكبر بنسبة من **العرض المتاح بعد البانل**، والمحتوى بيمتد على
    // العرض كله — مفيش عمود ضيق في النص ولا فراغ على الجنبين. الحد الأقصى ٢٫٥× بس
    // عشان النص ميبقاش ضخم على شاشات عريضة جدًا.
    const double phoneBaseWidth = 390; // عرض الموبايل المرجعي
    final k = (availableWidth / phoneBaseWidth).clamp(0.8, 6.0); // نسبة التكبير

    final Map<String, List<Widget>> secs = {
      'welcome': [
        // ─── ترحيب بالاسم وصورة الحساب - لكل الأدوار والزائر بنفس الترتيب ───
        Padding(
            // هامش من الحرف عشان دايرة الصورة متبقاش ملزوقة فى حرف الشاشة.
            // هامش بداية أكبر (٢٢) عشان دايرة الصورة تبان كاملة مش مقطوعة من حرف الشاشة.
            padding: const EdgeInsetsDirectional.fromSTEB(22, 6, 14, 6),
            child: Row(children: [
              // مساحة ثابتة ٤٦×٤٦ حوالين الدايرة: مفيش أب يقدر يضغطها أو يقصها.
              SizedBox(
                width: 46, height: 46,
                child: Center(
                  child: netAvatar(appState.profilePhotoUrl, appState.profilePhoto, 19, glassIconOr(Icons.person_rounded, color: const Color(0xFF22D3EE))),
                ),
              ),
              const SizedBox(width: 10),
              Text('أهلاً ${_greetName()}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: wc())),
              const Spacer(),
              const ExpChip(),
            ]),
          ),
        const SizedBox(height: 40),
      ],
      'banner': [
        const SizedBox(height: 24),
        // بانر الإعلانات: نفس قسم بانر الصور والمدرّسين وأول عنصر فيه (بطلب المالك 2026-12-18)
        HomeAdSlot(placement:'banner', bottomGap: bannerGapFromUrl(24)),
        // ─── بانر مربعات: تابلت بالطول فقط - صورتين ونص وأسهم يمين وشمال (بطلب المالك) ───
        ...[
        LayoutBuilder(builder: (_, bc) {
          final h = bc.maxWidth * 0.4;
          final count = appState.homeImages.length;
          if (_bannerCount != count) {
            final old = _bannerC;
            _bannerCount = count;
            _bannerPage = 0;
            _bannerC = PageController(viewportFraction: 0.4, initialPage: count > 1 ? count * 10000 : 0);
            WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
          }
          return SizedBox(
            height: h,
            child: Stack(children: [
              PageView.builder(
                controller: _bannerC,
                padEnds: false,
                itemCount: count > 1 ? null : count,
                onPageChanged: (i) => setState(() => _bannerPage = count > 0 ? i % count : 0),
                itemBuilder: (_, i) => appState.homeImages.isNotEmpty ? Padding(padding: const EdgeInsets.symmetric(horizontal:6),child:ClipRRect(borderRadius:BorderRadius.circular(20),child:attachmentImage(appState.homeImages[i % count],fit:BoxFit.cover))) : Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(gradient: AppColors.bannerGradient, borderRadius: BorderRadius.circular(20)),
                  child: Stack(children: [
                    PositionedDirectional(end: -20, bottom: -20,
                        child: glassIconOr(Icons.campaign_rounded, size: 130, color: wc().withValues(alpha: 0.12))),
                    Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      glassIconOr(Icons.image_rounded, color: wc(0.7), size: 34),
                      const SizedBox(height: 8),
                      Text('بانر إعلان ${i + 1}', style: TextStyle(color: wc(), fontSize: 18, fontWeight: FontWeight.w800)),
                      Text('مكان صور وعروض الكورسات', style: TextStyle(color: wc().withValues(alpha: 0.85), fontSize: 13)),
                    ])),
                  ]),
                ),
              ),
            ]),
          );
        }),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < (appState.homeImages.isEmpty ? 3 : appState.homeImages.length); i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: _bannerPage == i ? 22 : 7, height: 7,
              decoration: BoxDecoration(
                color: _bannerPage == i ? const Color(0xFF22D3EE) : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(4)),
            ),
        ]),
        ],
        const SizedBox(height: 24),
      ],
      'live': [
        // ─── شريط لايف الآن ───
      ],
      'countdown': [
        // صندوق العد التنازلي اتشال بطلب المالك
      ],
      'start': [
        // ─── ابدأ الآن ─── (بتظهر لكل الحسابات)
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: _startBox(context, false),
          ),
      ],
      'stats': [
        // ─── عدادات متحركة ───
        // مسافة فاضية حوالي ١ سم فوق العدادات و١ سم تحتها (بطلب المالك)، بدون عنوان.
        const SizedBox(height: 63),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final st in [
              (Icons.school_rounded, 'طالب', _weeklyStat(2000, 1)),
              (Icons.person_rounded, 'مدرّس', _weeklyStat(70, 2)),
              (Icons.play_circle_rounded, 'درس', _weeklyStat(455, 3)),
              (Icons.quiz_rounded, 'امتحان', _weeklyStat(860, 4)),
            ])
              _SessionStat(value: st.$3, label: st.$2, icon: st.$1),
          ]),
        ),
        const SizedBox(height: 63),
        const HomeAdSlot(placement:'between'),
      ],
      'gallery': [
        // ─── معرض صور المنصة (بدون عنوان - أسهم يمين وشمال) ───
        // قبل أول تحميل ناجح لإعدادات الواجهة: مؤشر تحميل صادق بدل بطاقات تجريبية تبدو كمحتوى فعلي.
        if (!homeReady && appState.galleryImages.isEmpty) _HomeConfigPendingStrip() else const _GallerySlider(),
      ],
      'teachers': [
        // ─── المدرسون (سلايدر صور تلقائي) ───
        // طلب محمد 2026-12-19: القسم يظهر دايمًا حتى لو فاضي — العنوان + حالة
        // فاضية، بدل ما السكشن كله يختفي ويبان كأنه اتشال.
        SectionTitle(appState.tx('menu_teachers','المدرّسون'), titleColor: Colors.white, onMore: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TeachersPage()))),
        if (appState.teachers.any((t) => t.published))
          const _RealTeachersSlider()
        else
          const EmptyStrip(icon: Icons.person_rounded, text: 'المدرّسون هيظهروا هنا أول ما يتضاف مدرّس منشور', square: true, loop: true),
      ],
      'subjects': [
        // ─── المواد ───
        const SectionTitle('المواد', titleColor: Colors.white),
        // المواد: على قد عرض الصفحة بالظبط، كل المواد ظاهرة مرة واحدة بدون سكرول أفقي، بالأيقونات الزجاجية
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(builder: (context, bc) {
            const subjects = [
              (Icons.code_rounded, 'برمجة', 'assets/icons/tool_code.png'),
              (Icons.science_rounded, 'كيمياء', 'assets/icons/icon_051_flask.png'),
              (Icons.electric_bolt_rounded, 'فيزياء', 'assets/icons/icon_068_bolt.png'),
              (Icons.eco_rounded, 'أحياء', 'assets/icons/icon_069_leaf.png'),
              (Icons.calculate_rounded, 'رياضيات', 'assets/icons/tool_calculator.png'),
              (Icons.language_rounded, 'لغات', 'assets/icons/icon_070_globe.png'),
            ];
            final gap = bc.maxWidth < 500 ? 2.0 : 8.0;
            final tile = ((bc.maxWidth - gap * (subjects.length - 1)) / subjects.length).clamp(40.0, 260.0);
            final fs = (tile * 0.2).clamp(10.0, 16.0);
            return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final s in subjects)
                SizedBox(width: tile, child: Column(children: [
                  Container(
                    width: tile, height: tile,
                    child: Image.asset(s.$3, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(s.$1, color: const Color(0xFF22D3EE), size: tile * 0.6)),
                  ),
                  SizedBox(height: tile * 0.04),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(s.$2, maxLines: 1, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700, color: wc()))),
                ])),
            ]);
          }),
        ),
        const HomeAdSlot(placement:'between'),
        // الكورسات المثبّتة على الواجهة بتظهر جوه سلايدر «أحدث الكورسات» بس - ممنوع كارت لوحده برة الأقسام (اتفاق 2026-11-11).
        if(appState.homePublishedLessons.isNotEmpty)...[const SectionTitle('دروس الواجهة الخارجية', titleColor: Colors.white),for(final l in appState.homePublishedLessons)PublishedLessonCard(lesson:l)],
      ],
      'courses': [
        // ─── أحدث الكورسات ───
        // طلب محمد 2026-12-19: القسم يظهر دايمًا حتى لو فاضي (عنوان + حالة فاضية).
        SectionTitle('أحدث الكورسات', titleColor: Colors.white, onMore: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CoursesPage()))),
        if (visibleCourses().isNotEmpty)
          const _RealCoursesStrip()
        else
          const EmptyStrip(icon: Icons.school_rounded, text: 'أحدث الكورسات هتظهر هنا أول ما ينشر كورس', square: true, loop: true),
      ],
      'toppers': [
        // ─── أوائل الطلبة ───
        const SectionTitle('أوائل الطلبة', titleColor: Colors.white),
        AnimatedBuilder(animation: topStudents, builder: (context, _) => topStudents.list.isNotEmpty
            ? const _TopStudentsStrip()
            : const EmptyStrip(icon: Icons.emoji_events_rounded, text: 'صور وأسماء أوائل الطلبة هتظهر هنا', square: true, loop: true)),
      ],
      'achievements': [
        // ─── بطاقات إنجاز الطالب ───
        if (loggedIn && appState.role == UserRole.student) ...[
          const SectionTitle('إنجازاتك', titleColor: Colors.white),
          const EmptyStrip(icon: Icons.military_tech_rounded, text: 'بطاقات إنجازك: شارات، شهادات، سلسلة المذاكرة'),
        ],
        const HomeAdSlot(placement:'between'),
      ],
      'why': [
        // ─── ليه SmarTech ───
        SectionTitle('ليه ${appState.platformName}؟', titleColor: Colors.white),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final w in const [
              (Icons.verified_rounded, 'شرح مبسط'),
              (Icons.shield_rounded, 'محتوى محمي'),
              (Icons.emoji_events_rounded, 'نقاط وجوائز'),
              (Icons.support_agent_rounded, 'متابعة مستمرة'),
            ])
              // بدون برواز: الأيقونة تملأ عرض البلاطة (تكبير قوي لحد مقاس الصفحة) والعنوان يفضل مكانه
              Expanded(child: LayoutBuilder(builder: (context, c) {
                final iconSize = c.maxWidth * 0.92;
                return Column(children: [
                  glassIconOr(w.$1, color: const Color(0xFF22D3EE), size: iconSize),
                  const SizedBox(height: 8),
                  Text(w.$2, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: wc())),
                ]);
              })),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      'features': [
        // ─── مميزات المنصة (كروت بالرسومات) ───
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _FeatureCardsGrid(),
        ),
      ],
      'reviews': [
        // ─── آراء الطلاب ───
        const SectionTitle('آراء الطلاب وأولياء الأمور', titleColor: Colors.white),
        const EmptyStrip(icon: Icons.format_quote_rounded, text: 'شريط متحرك بآراء الطلاب وأولياء الأمور', loop: true),
      ],
      'faq': [
        // ─── أسئلة شائعة سريعة ───
        const SectionTitle('أسئلة شائعة', titleColor: Colors.white),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: [
            for (final f in appState.faqs) _FaqTile(q: f['q'] ?? '', a: f['a'] ?? ''),
          ]),
        ),
      ],
      'partners': [
        // ─── شركاء النجاح ───
        const SectionTitle('شركاء النجاح', titleColor: Colors.white),
        if (!homeReady && appState.partnerLogos.isEmpty) _HomeConfigPendingStrip() else if (appState.partnerLogos.isEmpty) const EmptyStrip(icon: Icons.handshake_rounded, text: 'لوجوهات شركاء النجاح') else PartnerLogoSlider(logos:List.of(appState.partnerLogos)),
      ],
      'news': [
        // ─── شريط الأخبار: بيعرض آخر الأخبار ومواعيد اللايف الحقيقية ───
        const SectionTitle('آخر الأخبار ومواعيد اللايف', titleColor: Colors.white),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: _NewsLiveStrip(),
        ),
      ],
    };
    // المحتوى بيتبني بعرض الفون المرجعي (٣٩٠) بالحرف وبعدين بيتكبّر هندسيًا
    // بالنسبة k — فالتابلت والكمبيوتر بياخدوا نفس أبعاد الكروت ونفس النسب
    // بالظبط × k (كل بكسل في التخطيط، مش النص بس).
    return LayoutBuilder(builder: (context, cons) {
      final bodyHeight = cons.maxHeight.isFinite ? cons.maxHeight / k : 0.0;
      return Transform.scale(
        scale: k,
        alignment: Alignment.topCenter,
        // OverflowBox بيثبّت المحتوى على ٣٩٠ بالحرف مهما كان عرض الشاشة،
        // فالتكبير بـ k بيحصل مرة واحدة بس وبيساوى عرض الشاشة بالظبط —
        // من غير ما المحتوى يطلع بره الحدود ويتقص من الجناب.
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minWidth: phoneBaseWidth,
          maxWidth: phoneBaseWidth,
          minHeight: bodyHeight > 0 ? bodyHeight : 0.0,
          maxHeight: bodyHeight > 0 ? bodyHeight : double.infinity,
          child: SizedBox(
            width: phoneBaseWidth,
            height: bodyHeight > 0 ? bodyHeight : null,
            child: ListView(controller: _scroll, children: [
                const PlatformUpdateBanner(),

                const SizedBox(height: 2),
                for (final id in ((kDebugMode || const bool.fromEnvironment('QA_PREVIEW')) && Uri.base.queryParameters['screen'] == 'sliderpreview' ? ['gallery', for (final e in appState.homeSectionOrder) if (e != 'gallery') e] : appState.homeSectionOrder)) if (!appState.homeHidden.contains(id) && secs[id] != null && (id != 'banner' || appState.homeImages.isNotEmpty)) ...secs[id]!,
                const HomeAdSlot(placement:'footer'),
                const AppFooter(),
              ]),
          ),
        ),
      );
    });
  }
}


// ─── شريط آخر الأخبار ومواعيد اللايف: بيقرأ آخر المنشورات والحصص المجدولة الحقيقية من appState ───
class _NewsLiveStrip extends StatelessWidget {
  const _NewsLiveStrip();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final posts = appState.newsPosts.where((p) => !p.story).take(2).toList();
        final lives = appState.visibleLiveSessions
            .where((s) => s.status == 'scheduled' || s.status == 'live')
            .toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        final upcoming = lives.take(2).toList();
        void openNews() => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => glassPageScaffold(
                    title: 'آخر الأخبار', body: const NewsScreen())));
        if (posts.isEmpty && upcoming.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: glassCardDeco(radius: 16, glow: 0.15),
            child: Row(children: [
              glassIconOr(Icons.campaign_rounded,
                  color: const Color(0xFF22D3EE)),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      'لا توجد أخبار بعد - آخر خبر ومواعيد البث المباشر هتظهر هنا',
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: wc().withValues(alpha: 0.85)))),
            ]),
          );
        }
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: glassCardDeco(radius: 16, glow: 0.15),
          child: Column(children: [
            for (final ls in upcoming)
              InkWell(
                onTap: openNews,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    glassIconOr(
                        ls.status == 'live'
                            ? Icons.videocam_rounded
                            : Icons.schedule_rounded,
                        color: const Color(0xFF22D3EE)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            ls.status == 'live'
                                ? 'لايف دلوقتي: ${ls.title}'
                                : 'موعد لايف: ${ls.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: wc()))),
                    const SizedBox(width: 8),
                    Text(workDate(ls.startsAt),
                        style: TextStyle(
                            fontSize: 11.5,
                            color: wc().withValues(alpha: 0.7))),
                  ]),
                ),
              ),
            for (final p in posts) ...[
              if (upcoming.isNotEmpty || !identical(p, posts.first))
                Divider(color: wc(0.18), height: 12),
              InkWell(
                onTap: openNews,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    glassIconOr(Icons.campaign_rounded,
                        color: const Color(0xFF22D3EE)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(p.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: wc().withValues(alpha: 0.9))),
                          Text('${p.author} · ${timeAgo(p.time)}',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  color: wc().withValues(alpha: 0.6))),
                        ])),
                  ]),
                ),
              ),
            ],
          ]),
        );
      },
    );
  }
}

class _FaqTile extends StatelessWidget {
  final String q;
  final String a;
  const _FaqTile({required this.q, this.a = ''});
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: glassCardDeco(radius: 14, glow: 0.12),
      child: ExpansionTile(
        iconColor: wc(0.7), collapsedIconColor: wc(0.7),
        title: Text(q, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: wc())),
        children: [Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(a.isEmpty ? 'الإجابة هتتضاف من لوحة تحكم المدير' : a, style: TextStyle(fontSize: 13, color: wc().withValues(alpha: 0.7))),
        )],
      ),
    );
  }
}

// ignore: unused_element
class _TeachersPhotoSlider extends StatefulWidget {
  const _TeachersPhotoSlider();
  @override
  State<_TeachersPhotoSlider> createState() => _TeachersPhotoSliderState();
}

class _TeachersPhotoSliderState extends State<_TeachersPhotoSlider> {
  final _c = PageController(viewportFraction: 0.44);
  int _page = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_c.hasClients) return;
      _page = (_page + 1) % 5;
      _c.animateToPage(_page, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() { _t?.cancel(); _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(
      height: 216,
      child: PageView.builder(
        controller: _c,
        itemCount: 5,
        itemBuilder: (_, i) => Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: const Color(0xB31B0F38),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleAvatar(radius: 32, backgroundColor: Colors.white12,
                child: glassIconOr(Icons.person_rounded, color: const Color(0xFF22D3EE), size: 34)),
            const SizedBox(height: 8),
            Text('صورة مدرّس', style: TextStyle(fontSize: 12, color: wc().withValues(alpha: 0.7))),
            Text('الاسم - المادة - التقييم', style: TextStyle(fontSize: 10.5, color: wc(0.54))),
          ]),
        ),
      ),
    ), _PageDots(controller: _c, count: 5)]);
  }
}

/// صفحة البداية للسلايدرات اللا نهائية: منتصف المدى عشان اللف يشتغل،
/// وعدّاد الصفحة لازم يبدأ من نفس الرقم عشان أول حركة تكمّل من مكانها.
int autoStartPage(int itemCount) => 5000 * (itemCount == 0 ? 1 : itemCount);

class EmptyStrip extends StatefulWidget {
  final IconData icon;
  final String text;
  final bool square;
  final bool loop;
  /// حركة تلقائية كل ثانيتين + نقاط + لف لا نهائي (نفس أسلوب سلايدر الكورسات/المدرسين).
  final bool auto;
  const EmptyStrip({super.key, required this.icon, required this.text, this.square = false, this.loop = false, this.auto = false});
  @override
  State<EmptyStrip> createState() => EmptyStripState();
}

class EmptyStripState extends State<EmptyStrip> {
  static const int cells = 3;
  PageController? _c;
  int _page = 0;
  Timer? _t;
  /// للاختبار: رقم الصفحة الحالي.
  @visibleForTesting
  int get testPage => _page;
  /// للاختبار: هل الحركة التلقائية شغالة؟
  @visibleForTesting
  bool get testAutoActive => _t != null;

  @override
  void initState() {
    super.initState();
    if (!widget.auto) return;
    _page = autoStartPage(cells);
    _c = PageController(viewportFraction: 0.8, initialPage: _page);
    _t = Timer.periodic(const Duration(seconds: 2), (_) {
      final c = _c;
      if (c == null || !c.hasClients) return;
      _page = _page + 1;
      c.animateToPage(_page, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // تخطيط الفون بالحرف على كل المقاسات: الأبعاد الثابتة بتتكبر بنفس نسبة
    // تكبير الصفحة (عرض المساحة المتاحة ÷ ٣٩٠)، فعدد الكروت في الشاشة يفضل زي
    // الفون والنص ميفيضش بره الكروت.
    return LayoutBuilder(builder: (context, bc) {
      final k = (bc.maxWidth / 390).clamp(1.0, 2.5);
      if (widget.auto && _c != null) {
        final h = bc.maxWidth * 0.8;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: h,
            child: PageView.builder(
              controller: _c,
              itemCount: cells * 10000,
              onPageChanged: (i) => _page = i,
              itemBuilder: (_, __) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _cell(null, true),
              ),
            ),
          ),
          KeyedSubtree(key: const ValueKey('empty-strip-dots'), child: _PageDots(controller: _c!, count: cells)),
        ]);
      }
      if (widget.loop) {
        return _ArrowStrip(itemCount: 3, itemStep: 162 * k, height: 200 * k, loop: true, arrows: false, itemBuilder: (_, __) => _cell(150 * k));
      }
      return SizedBox(
        height: 200 * k,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: 16 * k),
          itemCount: 3,
          itemBuilder: (_, __) => _cell(150 * k),
        ),
      );
    });
  }

  Widget _cell([double? w, bool fill = false]) {
    return Container(
          width: fill ? double.infinity : (w ?? 150),
          margin: const EdgeInsetsDirectional.only(end: 12),
          decoration: BoxDecoration(
            color: const Color(0xB31B0F38),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(widget.icon, color: const Color(0xFF22D3EE), size: 30),
            const SizedBox(height: 10),
            Text(widget.text, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: wc().withValues(alpha: 0.7), height: 1.5)),
          ]),
        );
  }
}


// ─── شريط «نسخة الجهاز»: يظهر فقط لما الرئيسية تعرض آخر لقطة محفوظة على
// الجهاز قبل أول تأكيد شبكي ناجح في هذا التشغيل، ويختفي بعد أول تحديث ناجح ───
class _HomeConfigPendingStrip extends StatefulWidget {
  const _HomeConfigPendingStrip();
  @override
  State<_HomeConfigPendingStrip> createState() => _HomeConfigPendingStripState();
}

class _HomeConfigPendingStripState extends State<_HomeConfigPendingStrip> {
  Timer? _t;
  int _sec = 0;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _sec++);
    });
  }
  @override
  void dispose() { _t?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final failed = appState.homeConfigLoadFailed;
    final slow = !failed && _sec >= 8;
    final failKind = appState.homeConfigFailureKind;
    final msg = failed
        ? '${serviceFailureTitle(failKind)}. ${serviceFailureBody(failKind)}'
        : slow
            ? 'جاري تحميل محتوى المنصة… الاتصال بطيء (${_sec} ث). بنكمّل المحاولة تلقائيًا.'
            : 'جاري تحميل محتوى المنصة…';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: glassCardDeco(radius: 18, glow: 0.12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (!failed) ...[
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF22D3EE))),
            const SizedBox(width: 12),
          ] else ...[
            glassIconOr(Icons.cloud_off_rounded, color: const Color(0xFF22D3EE), size: 24),
            const SizedBox(width: 10),
          ],
          Flexible(child: Text(msg,
            textAlign: TextAlign.center,
            style: TextStyle(color: wc().withValues(alpha: 0.9), fontSize: 14, fontWeight: FontWeight.w600),
          )),
        ]),
        if (failed || slow) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () { setState(() => _sec = 0); unawaited(CloudSync.retryPublicNow()); },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
          ),
        ],
      ]),
    );
  }
}


// ─── معرض صور المنصة بأسهم ───
class _GallerySlider extends StatefulWidget {
  const _GallerySlider();
  @override
  State<_GallerySlider> createState() => _GallerySliderState();
}

class _GallerySliderState extends State<_GallerySlider> {
  late final PageController _c;
  Timer? _t;
  int get _count => appState.galleryImages.isEmpty ? 5 : appState.galleryImages.length;
  // بداية من منتصف نطاق كبير عشان الحركة تفضل ماشية في الاتجاهين من غير نهاية ظاهرة
  int get _initial => 10000 * _count;

  @override
  void initState() {
    super.initState();
    _c = PageController(viewportFraction: 0.6, initialPage: _initial);
    _auto();
  }

  void _auto() {
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_c.hasClients || _count == 0) return;
      _c.animateToPage(_c.page!.round() + 1, duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() { _t?.cancel(); _c.dispose(); super.dispose(); }

  // نسبة أبعاد الصورة: اللي ضبطها المدير عند الإضافة، وإلا 4×3
  // البرواز: إطار بنسبة أبعاد الصورة بالظبط والصورة كاملة جواه (contain) - لا قص ولا تمدد
  Widget _framed(int i, Widget child) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: glassCardDeco(radius: 18, glow: 0.12),
        padding: const EdgeInsets.all(4),
        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: child),
      );

  Widget _gImage(int i) => _framed(i, appState.galleryImages.isNotEmpty
      ? attachmentImage(appState.galleryImages[i % appState.galleryImages.length], fit: BoxFit.contain, width: double.infinity, height: double.infinity)
      : Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.skyBlue.withValues(alpha: 0.55), const Color(0xFF22D3EE).withValues(alpha: 0.75)],
              begin: Alignment.topRight, end: Alignment.bottomLeft),
          ),
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            glassIconOr(Icons.photo_library_rounded, color: wc(0.7), size: 34),
            const SizedBox(height: 6),
            Text('صورة من المنصة', style: TextStyle(color: wc().withValues(alpha: 0.9), fontSize: 13, fontWeight: FontWeight.w700)),
          ])),
        ));

  @override
  Widget build(BuildContext context) {
    // تخطيط الفون بالحرف على كل المقاسات (برواز بنسبة الصورة + نقاط + حركة).
    return LayoutBuilder(builder: (context, bc) {
      final pageW = bc.maxWidth * 0.6 - 12;
      final targetH = (pageW * 4 / 3).clamp(150.0, 640.0);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          height: targetH,
          child: PageView.builder(
            controller: _c,
            itemBuilder: (_, i) => _gImage(i),
          ),
        ),
        _PageDots(controller: _c, count: _count),
      ]);
    });
  }

}

/// رقم واجهة شكلي: بيتغير كل أسبوع بنسبة بسيطة حوالين القيمة الأساسية،
/// وبيفضل ثابت طول الأسبوع (مولّد حتمي بذرة من رقم الأسبوع).
int _weeklyStat(int base, int slot) {
  final now = DateTime.now();
  final week = now.difference(DateTime(now.year, 1, 1)).inDays ~/ 7;
  var seed = (now.year * 100 + week) * 1103515245 + 12345 + slot * 7919;
  seed = seed & 0x7fffffff;
  final factor = 0.9 + (seed % 1000) / 1000 * 0.2;
  return (base * factor).round();
}

class _SessionStat extends StatefulWidget {
  final int value;
  final String label;
  final IconData icon;
  const _SessionStat({required this.value, required this.label, required this.icon});
  @override
  State<_SessionStat> createState() => _SessionStatState();
}
class _SessionStatState extends State<_SessionStat> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400), value: 1.0);
  ScrollPosition? _pos;
  bool _visible = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (!identical(p, _pos)) {
      _pos?.removeListener(_check);
      _pos = p;
      _pos?.addListener(_check);
    }
  }
  /// العداد يبدأ من الصفر ويعدّ لفوق كل مرة يدخل الشاشة (طلب المالك: العداد يتحرك وأنا طالع ونازل).
  void _check() {
    if (!mounted) return;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return;
    final top = ro.localToGlobal(Offset.zero).dy;
    final bottom = top + ro.size.height;
    final h = MediaQuery.sizeOf(context).height;
    final nowVisible = bottom > 0 && top < h;
    if (nowVisible && !_visible) {
      _c.forward(from: 0);
    }
    _visible = nowVisible;
  }
  @override
  void dispose() { _pos?.removeListener(_check); _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Column(children: [
    Icon(widget.icon, color: const Color(0xFF22D3EE), size: 30),
    const SizedBox(height: 6),
    AnimatedBuilder(animation: _c, builder: (context, _) {
      final t = Curves.easeOut.transform(_c.value);
      final shown = (widget.value * t).round();
      return Text('$shown', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: wc()));
    }),
    Text(widget.label, style: TextStyle(fontSize: 13, color: wc().withValues(alpha: 0.75))),
  ]);
}

// ─── كروت المميزات بالرسومات المسطحة ───
class _FeatureCardsGrid extends StatelessWidget {
  const _FeatureCardsGrid();

  static const _cards = [
    ('online', 'فصول اونلاين', 'بيئة تعليمية تسمح للمعلمين والطلاب بالتواصل والتفاعل عن طريق مقاطع فيديو مسجلة وحصص مباشرة واختبارات عامة في مكان واحد لتحقيق اعلى مستوى من جودة التعليم.'),
    ('center', 'فصول سنتر', 'الفصل الاونلاين والفصل على ارض الواقع معًا في ما يسمى بالتعليم المدمج حيث يحضر الطلاب محاضراتهم على أرض الواقع ويواصلون تجربتهم عبر الإنترنت.'),
    ('reviews', 'مراجعات', 'جدد ذاكرتك واستخدم الطريق السريع لجميع المواد التي ستجعلك مستعدًا للامتحانات النهائية بأفضل طريقة ممكنة.'),
    ('exams', 'امتحانات', 'قيم نفسك بالامتحانات الأسبوعية والشهرية اونلاين في كل فصول التعلم الخاصة بك من أفضل المدرسين في هذا المجال.'),
  ];

  static const _wideIconStyle = [
    (Icons.videocam_rounded, Color(0xFF38BDF8)),
    (Icons.groups_rounded, Color(0xFFA78BFA)),
    (Icons.menu_book_rounded, Color(0xFFFBBF24)),
    (Icons.quiz_rounded, Color(0xFF34D399)),
  ];

  @override
  Widget build(BuildContext context) {
    // تخطيط الفون بالحرف (صفّين × كارتين) على كل المقاسات.
    return Column(children: [
      for (var r = 0; r < 2; r++)
        Padding(
          padding: EdgeInsets.only(bottom: r == 0 ? 14 : 0),
          child: IntrinsicHeight(
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _card(_cards[r * 2], _wideIconStyle[r * 2])),
              const SizedBox(width: 14),
              Expanded(child: _card(_cards[r * 2 + 1], _wideIconStyle[r * 2 + 1])),
            ],
            ),
          ),
        ),
    ]);
  }


  // أيقونة شفافة مجسمة: تدرج لوني فاتح لغامق + ظل متوهج بنفس اللون
  Widget _glassIcon(IconData icon, Color color, double size) => Stack(alignment: Alignment.center, children: [
        Icon(icon, size: size, color: color.withValues(alpha: 0.35)),
        ShaderMask(
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Colors.white.withValues(alpha: 0.95), color, Color.lerp(color, Colors.black, 0.35)!],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(r),
          blendMode: BlendMode.srcIn,
          child: Icon(icon, size: size, color: wc()),
        ),
      ]);

  Widget _card((String, String, String) c, (IconData, Color) st) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      decoration: glassCardDeco(radius: 24, glow: 0.15),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: 108, child: Center(child: _glassIcon(st.$1, st.$2, 76))),
        const SizedBox(height: 8),
        Text(c.$2, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: wc())),
        const SizedBox(height: 6),
        Text(c.$3, textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: wc().withValues(alpha: 0.8), height: 1.65)),
      ]),
    );
  }
}

// ─── رسومات مسطحة بنفس ستايل المرجع ───


// المدرّسون الحقيقيون (المنشورون فقط): أي مدرّس يتضاف أو يسجّل ويتفعّل بيظهر هنا تلقائي، والضغط يفتح صفحته.
class _RealTeachersSlider extends StatefulWidget {
  const _RealTeachersSlider();
  @override
  State<_RealTeachersSlider> createState() => _RealTeachersSliderState();
}
class _RealTeachersSliderState extends State<_RealTeachersSlider> {
  List<AcademyTeacher> get _list => newestFirstTeachers(appState.teachers.where((t) => t.published));
  Widget _tCard(AcademyTeacher t) {
    final img = t.photoUrl != null && t.photoUrl!.isNotEmpty ? NetworkImage(t.photoUrl!) as ImageProvider : (t.photo != null ? MemoryImage(t.photo!) : null);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PublicTeacherScreen(teacherId: t.id))),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xB31B0F38),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
        ),
        child: Column(children: [
          Expanded(flex: 4, child: SizedBox(width: double.infinity, child: img != null
              ? Image(image: img, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: wc(0.12), child: glassIconOr(Icons.person_rounded, color: Color(0xFF22D3EE), size: 64)))
              : Container(color: wc(0.12), child: glassIconOr(Icons.person_rounded, color: Color(0xFF22D3EE), size: 64)))),
          Container(height: 1, color: AppColors.skyBlue.withValues(alpha: 0.4)),
          // الاسم والمادة جوه FittedBox: التكبير على الشاشات الكبيرة بيكبّر النص
          // أسرع من مساحة الشريط السفلي، فالنص بيصغر لوحده بدل ما يفيض.
          Expanded(flex: 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(t.name, maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: wc())),
            const SizedBox(height: 2),
            Text(t.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: wc().withValues(alpha: 0.7))),
          ])))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list.isEmpty) return const SizedBox.shrink();
    // نفس السلايدر الموحّد المستخدم في «الصور» و«الإعلانات» — الشكل والحركة من مكان واحد.
    return CardSlider(
      itemCount: list.length,
      aspect: 4 / 3,
      itemBuilder: (_, i) => _tCard(list[i]),
    );
  }
}

// أحدث الكورسات الحقيقية: كل كورس منشور بيظهر تلقائي، والضغط يفتح صفحته، ومقفول بكود لحد ما الطالب يفعّله.
class _RealCoursesStrip extends StatefulWidget {
  const _RealCoursesStrip();
  @override
  State<_RealCoursesStrip> createState() => _RealCoursesStripState();
}
class _RealCoursesStripState extends State<_RealCoursesStrip> {
  late final PageController _c;
  int _page = 0;
  Timer? _t;
  // المثبّت على الواجهة (مكان النشر: الصفحة الرئيسية) ييجي أول السلايدر، وبعده الأحدث نشرًا.
  List<dynamic> get _list {
    final all = visibleCourses(); // visibleCourses أصبحت مرتبة من الأحدث للأقدم — إزالة reversed حتى لا ينعكس الترتيب مرتين
    final seen = <String>{};
    final pinned = all.where((c) => c.publishPlace == 'home' && seen.add(c.id)).toList();
    final rest = all.where((c) => c.publishPlace != 'home' && seen.add(c.id)).toList();
    return [...pinned, ...rest].take(12).toList();
  }
  @override
  void initState() {
    super.initState();
    final n0 = _list.length;
    _page = autoStartPage(n0);
    _c = PageController(viewportFraction: 0.8, initialPage: _page);
    _t = Timer.periodic(const Duration(seconds: 2), (_) {
      final n = _list.length;
      if (!_c.hasClients || n < 2) return;
      _page = _page + 1;
      _c.animateToPage(_page, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    });
  }
  @override
  void dispose() { _t?.cancel(); _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    // تخطيط الفون بالحرف: كارت وربع ظاهرين + حركة تلقائية + نقاط، والارتفاع
    // نسبة من عرض المساحة المتاحة زي الفون بالظبط.
    return LayoutBuilder(builder: (context, bc) {
      final h = bc.maxWidth * 0.8;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: h,
          child: PageView.builder(
            controller: _c,
            itemCount: list.length * 10000,
            onPageChanged: (i) => _page = i,
            itemBuilder: (_, i) => _courseCard(context, list[i % list.length]),
          ),
        ),
        _PageDots(controller: _c, count: list.length),
      ]);
    });
  }

  Widget _courseCard(BuildContext context, dynamic c, [double? cw]) {
          final unlocked = appState.canOpenCourse(c);
          final cover = c.coverUrl != null && c.coverUrl!.isNotEmpty ? Image.network(c.coverUrl!, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, __, ___) => _coverPlaceholder()) : (c.cover != null ? Image.memory(c.cover!, fit: BoxFit.cover, width: double.infinity) : null);
          AcademyTeacher? teacher;
          for (final t in appState.teachers) { if (t.id == c.teacherId) { teacher = t; break; } }
          final timg = teacher != null && teacher.photoUrl != null && teacher.photoUrl!.isNotEmpty ? NetworkImage(teacher.photoUrl!) as ImageProvider : (teacher != null && teacher.photo != null ? MemoryImage(teacher.photo!) : null);
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseDetailsScreen(courseId: c.id))),
            child: Container(
              width: cw,
              margin: const EdgeInsetsDirectional.only(end: 12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xB31B0F38),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
              ),
              child: Stack(fit: StackFit.expand, children: [
                Column(children: [
                  // صورة الكورس - تلتين الكارت
                  Expanded(flex: 2, child: cover ?? _coverPlaceholder()),
                  // البيانات - التلت التحتاني
                  Expanded(flex: 1, child: Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(c.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF22D3EE)))),
                      Text(c.price <= 0 ? 'مجاني' : '${c.price.toStringAsFixed(c.price % 1 == 0 ? 0 : 1)} ج', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.price <= 0 ? const Color(0xFF4ADE80) : Colors.white)),
                    ]),
                    const SizedBox(height: 3),
                    Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: wc(), height: 1.2)),
                    if ((c.stage as String).isNotEmpty) ...[const SizedBox(height: 2), Text(c.stage, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: wc().withValues(alpha: 0.7)))],
                    const Spacer(),
                    Row(children: [
                      CircleAvatar(radius: 11, backgroundColor: Colors.white24, backgroundImage: timg, child: timg == null ? glassIconOr(Icons.person_rounded, size: 13, color:wc(0.7)) : null),
                      const SizedBox(width: 6),
                      Expanded(child: Text(courseTeacherName(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: wc()))),
                    ]),
                  ]))),
                ]),
                Positioned(top: 8, right: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, size: 11, color: wc()), const SizedBox(width: 3), Text(unlocked ? 'مفتوح' : 'مقفول', style: TextStyle(color: wc(), fontSize: 10))]))),
              ]),
            ),
          );
  }

  static Widget _coverPlaceholder() => Container(
    width: double.infinity,
    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [pal.card, Color(0xFF143D5C)])),
    child: Center(child: glassIconOr(Icons.video_library_rounded, color: AppColors.skyBlue, size: 40)),
  );
}


// أوائل الطلبة: القائمة اللي المدير نشرها من نتائج حقيقية، بنفس مقاس المربع، والاسم والصورة بموافقة الطالب.
class _TopStudentsStrip extends StatelessWidget {
  const _TopStudentsStrip();
  @override
  Widget build(BuildContext context) {
    final list = topStudents.list;
    // تخطيط الفون بالحرف على كل المقاسات (مربع + أسهم + لفّ لا نهائي).
    return LayoutBuilder(builder: (context, bc) {
      final k = (bc.maxWidth / 390).clamp(1.0, 2.5);
      return _ArrowStrip(itemCount: list.length, itemStep: 150 * k, height: 200 * k, loop: true, arrows: false, itemBuilder: (_, i) => _topCard(list[i], i, 150 * k));
    });
  }

  Widget _topCard(Map<String, dynamic> t, int i, double width) {
          final url = '${t['photoUrl'] ?? ''}';
          final img = url.isNotEmpty ? NetworkImage(url) : null;
          return Container(
            width: width,
            margin: const EdgeInsetsDirectional.only(end: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xB31B0F38),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(alignment: Alignment.bottomLeft, children: [
                CircleAvatar(radius: 34, backgroundColor: Colors.white12, backgroundImage: img,
                    child: img == null ? glassIconOr(Icons.person_rounded, color: const Color(0xFF22D3EE), size: 32) : null),
                Container(padding: const EdgeInsets.all(5), decoration: const BoxDecoration(color: Colors.amber, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
              ]),
              const SizedBox(height: 8),
              Text('${t['name'] ?? ''}', maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: wc())),
              Text('${t['pct'] ?? 0}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF22D3EE))),
            ]),
          );
  }
}



// ─── شريط بأسهم يمين وشمال (للشاشات العريضة) ───
class _ArrowStrip extends StatefulWidget {
  final int itemCount;
  final double itemStep;
  final double height;
  final IndexedWidgetBuilder itemBuilder;
  final bool loop, arrows;
  const _ArrowStrip({required this.itemCount, required this.itemStep, required this.height, required this.itemBuilder, this.loop = false, this.arrows = false});
  @override
  State<_ArrowStrip> createState() => _ArrowStripState();
}

class _ArrowStripState extends State<_ArrowStrip> {
  late final ScrollController _sc;
  Timer? _loopTimer;
  @override
  void initState() {
    super.initState();
    _sc = ScrollController(initialScrollOffset: widget.loop ? widget.itemStep * widget.itemCount * 10000 : 0);
    _loopTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_sc.hasClients || !mounted || widget.itemCount < 2) return;
      final mx = _sc.position.maxScrollExtent;
      if (widget.loop) {
        _sc.animateTo(_sc.offset + widget.itemStep, duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
      } else {
        final nx = _sc.offset + widget.itemStep;
        _sc.animateTo(_sc.offset >= mx - 2 ? 0.0 : nx.clamp(0.0, mx), duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
      }
    });
  }
  @override
  void dispose() { _loopTimer?.cancel(); _sc.dispose(); super.dispose(); }

  void _go(int dir) {
    if (!_sc.hasClients) return;
    final target = (_sc.offset + dir * widget.itemStep).clamp(0.0, _sc.position.maxScrollExtent);
    _sc.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  Widget _arrow(IconData icon, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 36, height: 36,
          decoration: BoxDecoration(
            color: wc().withValues(alpha: 0.92),
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 8)],
          ),
          child: Icon(icon, size: 17, color: const Color(0xFF22D3EE)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ارتفاع الشريط بيكبر مع نسبة تكبير النص (الرئيسية بتتظبط على المساحة بعد
    // البانل) عشان مفيش محتوى يتقطع جوه الكروت.
    final stripHeight = widget.height * MediaQuery.textScalerOf(context).scale(1.0);
    return Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(
      height: stripHeight,
      child: Stack(children: [
        ListView.builder(
          controller: _sc,
          scrollDirection: Axis.horizontal,
          itemExtent: widget.loop ? widget.itemStep : null,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: widget.loop ? null : widget.itemCount,
          itemBuilder: (context, i) => widget.itemBuilder(context, widget.loop ? i % widget.itemCount : i),
        ),
        if (widget.arrows) Align(
          alignment: AlignmentDirectional.centerStart,
          child: _arrow(Icons.arrow_back_ios_new_rounded, () => _go(-1)),
        ),
        if (widget.arrows) Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _arrow(Icons.arrow_forward_ios_rounded, () => _go(1)),
        ),
      ]),
    ), if (widget.itemCount > 1) AnimatedBuilder(animation: _sc, builder: (_, __) {
      var cur = 0;
      if (_sc.hasClients && _sc.position.haveDimensions) {
        cur = (_sc.offset / widget.itemStep).round();
        final mx = _sc.position.maxScrollExtent;
        if (!widget.loop && _sc.offset >= mx - 2) cur = widget.itemCount - 1;
        cur = cur % widget.itemCount;
      }
      return _DotsRow(count: widget.itemCount, cur: cur);
    })]);
  }
}

class _DotsRow extends StatelessWidget {
  final int count, cur;
  const _DotsRow({required this.count, required this.cur});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (var i = 0; i < count && i < 20; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: cur == i ? 22 : 7, height: 7,
          decoration: BoxDecoration(
            color: cur == i ? const Color(0xFF22D3EE) : Colors.grey.shade300,
            borderRadius: BorderRadius.circular(4)),
        ),
    ]),
  );
}

class _PageDots extends StatelessWidget {
  final PageController controller;
  final int count;
  const _PageDots({required this.controller, required this.count});
  @override
  Widget build(BuildContext context) {
    if (count < 2) return const SizedBox.shrink();
    return AnimatedBuilder(animation: controller, builder: (_, __) {
      var p = controller.initialPage;
      if (controller.hasClients && controller.position.haveDimensions) p = (controller.page ?? 0).round();
      return _DotsRow(count: count, cur: p % count);
    });
  }
}
