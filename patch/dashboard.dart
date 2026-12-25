import 'labs_catalog_screen.dart';
import '../services/sync_reason_ar.dart';
import 'study_rooms.dart';
import 'attendance_d1.dart';
import '../data/d1_attendance.dart';
import '../data/d1_student_data.dart';
import '../widgets/results_d1_card.dart';
import 'photo_homework.dart';
import 'referrals.dart';
import 'study_planner.dart';
import 'class_comparison.dart';
import 'student_points.dart';
import 'qr_attendance.dart';
import 'platform_bot.dart';
import 'account.dart';
import 'mistakes_bank.dart';
import 'certificates.dart';
import '../data/cloud_sync.dart';
import '../data/firebase_backend.dart';
import 'package:flutter/material.dart';
import '../widgets/published_lesson.dart';
import '../widgets/glass.dart';
import 'whatsapp_contact.dart';
import '../theme.dart';
import '../state.dart';
import '../data/features.dart';
import '../widgets/common.dart';
import '../widgets/private_mirror_gate.dart';
import 'linkage.dart';
import 'lesson_questions.dart';
import 'student_record.dart';
import 'whatsapp_bulk.dart';
import 'question_editor.dart';
import 'admin_forms.dart';
import 'books.dart' show MyBooksScreen;
import 'teacher_profile.dart';
import 'leaderboard.dart';
import 'extras.dart';
import 'teachers.dart';
import 'courses.dart';
import 'news.dart';
import 'platform_management.dart';
import 'support.dart';
import 'contests.dart';
import 'greetings.dart';
import 'ads.dart';
import 'general_settings.dart';
import 'scheduled_work.dart';
import 'grading.dart';
import 'exam_generator.dart';
import 'image_studio_screen.dart';
import 'live_sessions.dart';
import 'interactive_content.dart';
import 'sales.dart';
import 'ratings.dart';
import 'weakness.dart';
import 'parent_dashboard.dart';
import 'islamiat.dart';
import 'labs_screen_native.dart' if (dart.library.js_interop) 'labs_screen.dart';
import 'science_labs_screen.dart';
import 'science_labs_admin.dart';
import '../data/science_labs.dart';
import 'python_course_screen.dart';
import 'sandbox_screen.dart';

class DashboardScreen extends StatelessWidget {
  final UserRole role;
  const DashboardScreen({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    // تسخين صفحات المعامل والكورسات في الخلفية عشان تفتح فورًا بدون أي شاشة تحميل (لا تأثير على الويب).
    warmWebLabs();
    ScienceLabsSource.warm();
    // المرآة الخاصة بقت إشعار مش بوابة: البلاطات بتترسم فورًا من الحالة المحلية
    // المتاحة، وشريط MirrorStatusNotice فوقها بيقول إن المزامنة لسه شغالة.
    // البيانات نفسها محمية في مكانها: كل getter في state.dart بيرجّع فاضي وهو مش
    // متزامن، وكل شاشة خاصة ليها PrivateRouteGuard، فمفيش بيانات قديمة بتتسرّب.
    if(role==UserRole.parent)return const ParentDashboardScreen();
    if(role==UserRole.admin || role==UserRole.teacher){
      if(appState.role!=role)return const Center(child:Text('غير مسموح'));
      return ListView(padding:const EdgeInsets.all(16),children:[GlassTitleBar(role==UserRole.admin?'لوحة تحكم المدير':'لوحة تحكم المدرّس',plain:true),const MirrorStatusNotice(label:'جاري تحميل لوحة التحكم…'),const SizedBox(height:8),Builder(builder:(_){if(!CloudBackend.signedIn)return Text('الجلسة مش متصلة بالسيرفر — مفيش مزامنة دلوقتي.',style:const TextStyle(fontSize:12,color:Color(0xFFFBBF24)));final err=CloudSync.lastSyncError;final lp=CloudSync.lastPush??CloudSync.lastPull;final t=lp==null?'لسه':'${lp.hour.toString().padLeft(2,'0')}:${lp.minute.toString().padLeft(2,'0')}';final q=CloudSync.legacyIsolatedQuarantine.length;final status=Text(err.isNotEmpty?'تنبيه مزامنة: ${syncReasonAr(err, fallback: 'بعض البيانات لم تتزامن بعد.')}':'آخر مزامنة ناجحة مع السيرفر: $t',style:TextStyle(fontSize:12,color:err.isNotEmpty?const Color(0xFFF87171):const Color(0xFF4ADE80)));if(q==0)return status;return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[status,const SizedBox(height:4),Text('ملاحظة: تم الاحتفاظ بـ $q عنصر قديم كما هو على السيرفر دون دمج أو حذف.',style:const TextStyle(fontSize:12,color:Color(0xFFFBBF24)))]);}),const SizedBox(height:12),const PlatformManagementMenu(grid:true),const SizedBox(height:12),OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:BorderSide(color:const Color(0xFFA855F7).withValues(alpha:0.6)),padding:const EdgeInsets.symmetric(vertical:14)),onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StudyRoomsScreen())),icon:const Icon(Icons.forum),label:const Text('غرف المذاكرة النصية')),if(D1Attendance.enabled)const SizedBox(height:12),if(D1Attendance.enabled)OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:BorderSide(color:const Color(0xFF22D3EE).withValues(alpha:0.6)),padding:const EdgeInsets.symmetric(vertical:14)),onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AttendanceD1Screen(isTeacher:true,ownerId:appState.actorId,students:[for(final e in appState.accounts.entries)if((e.value['role']??'')=='student')(uid:appState.uidForEmail(e.key),name:((e.value['name']??'').isEmpty)?e.key:(e.value['name']??''))]))),icon:const Icon(Icons.fact_check),label:const Text('الحضور بالـ QR (D1)')),]);
    }
    final (title, sourceItems) = switch (role) {
      UserRole.admin => ('لوحة تحكم المدير - كل الصلاحيات', adminFeatures),
      UserRole.teacher => ('لوحة تحكم المدرّس', teacherFeatures),
      UserRole.assistant => ('لوحة تحكم مساعد المدرّس', assistantFeatures),
      UserRole.student => ('دروسي وأدواتي', studentFeatures),
      UserRole.parent => ('متابعة ابني', parentFeatures),
      UserRole.none => ('', const <FeatureItem>[]),
    };
    final items=(role==UserRole.admin || role==UserRole.teacher)?<FeatureItem>[]:sourceItems.where((f)=>f.title!='مختبرات علمية'||ScienceLabsSource.isVisible).toList();
    if (role == UserRole.none) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        TouchCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IslamiatScreen())),
          child: Container(
            decoration: glassCardDeco(neon1: const Color(0xFF2DD4BF), neon2: const Color(0xFF0D9488)),
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              neonBadge(Icons.mosque_rounded, const Color(0xFF2DD4BF), const Color(0xFF0D9488), size: 56, iconSize: 28),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الإسلاميات', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: wc())),
                SizedBox(height: 3),
                Text('القرآن الكريم والأذكار والحديث الشريف - متاح للزائر', style: TextStyle(fontSize: 12, color: wc(0.7))),
              ])),
              Icon(Icons.chevron_left_rounded, color: wc(0.7)),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        const EmptyState(
          icon: Icons.login_rounded,
          title: 'سجل دخول الأول',
          message: 'الصفحة دي ليها محتوى حسب نوع حسابك.\nسجل دخول كطالب أو ولي أمر أو مدرّس عشان تشوفها.',
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: GlassTitleBar(title,plain:true),
      ),
      const MirrorStatusNotice(label:'جاري تحميل لوحة التحكم…'),
      if(role==UserRole.student && (D1StudentData.enabled || D1Attendance.enabled))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (D1StudentData.enabled)
              SizedBox(height: 176, child: SingleChildScrollView(child: const ResultsD1Card(limit: 3))),
            if (D1Attendance.enabled)
              Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AttendanceD1Screen(isTeacher: false, ownerId: appState.actorId))),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF22D3EE)),
                icon: const Icon(Icons.qr_code_2), label: const Text('حضوري بالـ QR'))),
          ]),
        ),
      Expanded(
        child: LayoutBuilder(builder: (context, gb) {
          // ارتفاع البطاقة يتكيف مع العرض المتاح حتى لا ينقطع محتواها في المقاسات الضيقة
          final cardW = (gb.maxWidth - 28 - 12) / 2;
          final ratio = (cardW / 178).clamp(0.6, 1.05);
          return GridView.builder(
          padding: const EdgeInsets.all(14),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: ratio),
          itemCount: items.length,
          itemBuilder: (_, i) {
            final f = items[i];
            const palette = [
              (Color(0xFFA855F7), Color(0xFF7C3AED)),
              (Color(0xFF22D3EE), Color(0xFF0284C7)),
              (Color(0xFFF472B6), Color(0xFFC026D3)),
              (Color(0xFF818CF8), Color(0xFF4F46E5)),
              (Color(0xFF2DD4BF), Color(0xFF0D9488)),
            ];
            final (n1, n2) = palette[i % palette.length];
            return TouchCard(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => legacyFeaturePage(f))),
              child: Container(
                decoration: glassCardDeco(neon1: n1, neon2: n2),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisAlignment: MainAxisAlignment.center, children: [
                    f.title=='المعامل'
                        ? Image.asset('assets/icons/feat_labs.png', width: 62, height: 62)
                        : (f.title=='محرر الأكواد' || f.title=='محرر الأكواد المتطور')
                        ? Image.asset('assets/icons/tool_code.png', width: 62, height: 62, errorBuilder: (_, __, ___) => neonBadge(f.icon, n1, n2, size: 62, iconSize: 30))
                        : f.title=='تعلّم البرمجة'
                        ? Image.asset('assets/icons/feat_python.png', width: 62, height: 62, errorBuilder: (_, __, ___) => neonBadge(f.icon, n1, n2, size: 62, iconSize: 30))
                        : neonBadge(f.icon, n1, n2, size: 62, iconSize: 30),
                    const SizedBox(height: 12),
                    Text(f.title, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3, color: wc())),
                    const SizedBox(height: 4),
                    Text(f.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: wc().withValues(alpha: 0.65), height: 1.4)),
                  ]),
                ),
              ),
            );
          },
          );
        }),
      ),
    ]);
  }
}

class FeaturePlaceholderScreen extends StatelessWidget {
  final FeatureItem item;
  const FeaturePlaceholderScreen({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(item.title, style: const TextStyle(fontSize: 17))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(gradient: AppColors.bannerGradient, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: wc().withValues(alpha: 0.2), shape: BoxShape.circle),
              child: AnimatedFeatureIcon(item.icon, size: 36, color: wc()),
            ),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, style: TextStyle(color: wc(), fontSize: 19, fontWeight: FontWeight.w800)),
              Text(item.subtitle, style: TextStyle(color: wc().withValues(alpha: 0.85), fontSize: 13, height: 1.5)),
            ])),
          ]),
        ),
        const SizedBox(height:14),OutlinedButton.icon(onPressed:()=>openPlatformWhatsApp(context,message:'استفسار عن قسم ${item.title} في SmarTech Academy.'),icon:glassIconOr(Icons.chat_rounded),label:const Text('استفسار عبر واتساب الإدارة')),
        const SizedBox(height: 20),
        const Text('لسه تحت التجهيز - هيحتوي على:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final b in item.bullets)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              glassIconOr(Icons.check_circle_rounded, color: AppColors.skyBlue, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(b, style: const TextStyle(fontSize: 14, height: 1.5))),
            ]),
          ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.35), style: BorderStyle.solid),
          ),
          child: Column(children: [
            Icon(Icons.inbox_rounded, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text('المكان فاضي', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: wc(0.7))),
            const SizedBox(height: 4),
            Text('القسم ده لسه مش مفعّل في النسخة الحالية، ومفيش بيانات هنا.',
                style: TextStyle(fontSize: 13, color: wc(0.54))),
          ]),
        ),
      ]),
    );
  }
}

Widget legacyFeaturePage(FeatureItem f) => glassTheme(_legacyFeatureBody(f));
Widget _legacyFeatureBody(FeatureItem f) =>f.title=='ساحة التجربة'?const SandboxScreen():f.title=='تعلّم البرمجة'?const PythonCoursesScreen():f.title=='المعامل'?const LabsCatalogScreen():f.title=='مختبرات علمية'?const LabsCatalogScreen(set:'science'):f.title=='إدارة مختبرات علمية'?const ScienceLabsAdminScreen():f.title=='محرر الأكواد'?WebLabScreen(lab:kCodeLab):f.title=='محرر الأكواد المتطور'?WebLabScreen(lab:kCodeProLab):f.title=='الإسلاميات'?const IslamiatScreen():f.title=='غرف المذاكرة النصية'?const StudyRoomsScreen():(f.title=='الشات بوت والمدرّس الافتراضي'||f.title=='الشات بوت')?const PlatformBotScreen():f.title=='بنك أخطائي'?const MistakesBankScreen():f.title=='شهاداتي'?const CertificatesScreen():f.title=='نقاطي وصدارتي'?const StudentPointsScreen():f.title=='مقارنتي بالفصل'?const ClassComparisonScreen():f.title=='جدول المذاكرة الذكي'?const StudyPlannerScreen():f.title=='حل واجبي بالصورة'?PhotoHomeworkScreen():f.title=='ادعُ صاحبك'?ReferralsScreen():f.title=='ملفي الشخصي'?Scaffold(appBar:AppBar(title:Text('ملفي الشخصي')),body:AccountScreen()):['الحضور بالـ QR','الحضور والغياب','تسجيل حضور QR','تسجيل الحضور'].contains(f.title)?QrAttendanceScreen(): (f.title=='المحتوى التفاعلي'||f.title=='المعمل الافتراضي والمحاكيات')?InteractiveContentScreen():f.title=='البث المباشر'||f.title=='حصص اللايف'?const LiveSessionsScreen():f.title=='توليد امتحان بالذكاء الاصطناعي'?const ExamGeneratorScreen():f.title=='توليد الصور'?const ImageStudioScreen():f.title=='تصحيح الواجبات'?const GradingScreen():f.title=='رفع المحتوى'?const LessonAdminScreen():(f.title=='الامتحانات والواجبات المجدولة'||f.title=='امتحاناتي')?const ScheduledWorkScreen():f.title=='الإعدادات العامة'?const GeneralSettingsScreen():f.title=='إدارة الإعلانات'?const AdsManagementScreen():f.title=='التهنئات التلقائية'?const GreetingsScreen():f.title=='المسابقات والجوائز'?const ContestsScreen():f.title=='الشكاوى والاقتراحات'?const SupportScreen():f.title == 'ربط الحسابات والخدمات'
                      ? const ServiceLinkageScreen()
                      : (f.title == 'إدارة المدرّسين') ? const TeachersDirectory()
                      : (f.title == 'أكواد الكورسات' || f.title == 'أكواد كورساتي') ? const OwnedCodesScreen()
                      : f.title == 'النشر في الأخبار' ? glassPageScaffold(title:'النشر في الأخبار',body:const NewsScreen())
                      : f.title == 'التقويم الأكاديمي' ? const CalendarScreen()
                      : f.title == 'كتبي' ? const MyBooksScreen()
                      : f.title == 'مبيعاتي' ? const SalesScreen()
                      : f.title == 'تقييماتي' ? const RatingsScreen()
                      : f.title == 'تحليل نقاط الضعف' ? const WeaknessScreen()
                      : (f.title == 'أسئلة الدروس' || f.title == 'الرد على الأسئلة') ? const LessonQuestionsScreen()
                      : f.title == 'سجل الطالب' ? const StudentRecordScreen()
                      : f.title == 'رسالة جماعية واتساب' ? const WhatsAppBulkScreen()
                      : f.title == 'إدارة الطلاب' ? const LocalStudentsScreen()
                      : f.title == 'إضافة كورسات' ? const CourseEditorScreen()
                      : f.title == 'إضافة كتب' ? const BookAdminScreen()
                      : f.title == 'إضافة دروس' ? const LessonAdminScreen()
                      : f.title == 'عمل امتحانات أو واجبات' ? const ScheduledWorkScreen()
                      : (f.title == 'لوحة الإحصائيات' || f.title == 'لوحة الإحصاءات') ? const LocalOverviewScreen(stats:true)
                      : f.title == 'إدارة كل المحتوى' ? const LocalOverviewScreen()
                      : f.title == 'امتحاناتي'
                          ? const ScheduledWorkScreen()
                          : f.title == 'دروسي وفيديوهاتي'
                              ? const MyLessonsScreen()
                              : f.title == 'بنك الأسئلة'
                                  ? const QuestionBankScreen()
                                  : f.title == 'إدارة الكورسات' ? const CourseEditorScreen()
                                  : f.title == 'رفع الروايات' ? const NovelAdminScreen()
                                  : f.title == 'متجر الكتب'
                                      ? const BookAdminScreen()
                                      : f.title == 'رفع درس فيديو'
                                          ? const LessonAdminScreen()
                                          : (f.title == 'أكواد الطلاب' || f.title == 'إنشاء أكواد تفعيل' || f.title == 'الأكواد')
                                              ? const OwnedCodesScreen()
                                              : f.title == 'الشحن والأكواد'
                                                  ? const RedeemScreen()
                                                  : f.title == 'ربط الأجهزة'
                                                      ? const DeviceBindingScreen()
                                                      : f.title == 'سجل المدفوعات'
                                                          ? const PaymentsLogScreen()
                                                          : f.title == 'إشعارات الطلاب'
                                                              ? const NotifyScreen()
                                                              : f.title == 'النسخ الاحتياطي'
                                                                  ? const BackupScreen()
                                                                  : f.title == 'النشر والتوزيع'
                                                                      ? const DistributionScreen()
                                                                      : f.title == 'بروفايل المدرّس'
                                                                          ? (appState.role == UserRole.admin ? const TeachersDirectory() : const TeacherProfileScreen())
                                                                          : (f.title == 'لوحة الشرف والإنجازات' || f.title == 'لوحة الشرف')
                                                                              ? const LeaderboardScreen()
                                                                              : f.title == 'درجات أبنائي'
                                                                                  ? const ParentGradesScreen()
                                                                                  : (f.title == 'حصص لايف' || f.title == 'جدولة حصة لايف')
                                                                                      ? const LiveClassScreen()
                                                                                      : (f.title == 'محرر الأكواد' || f.title == 'محرر الأكواد الاحترافي')
                                                                                          ? const CodeEditorScreen()
                                                                                          : f.title == 'تحليل مستواي'
                                                                                              ? const AnalyticsScreen()
                                                                                              : f.title == 'الحضور والغياب'
                                                                                                  ? const AttendanceScreen()
                                                                                                  : f.title == 'التقويم'
                                                                                                      ? const CalendarScreen()
                                                                                                      : f.title == 'أكواد الخصم'
                                                                                                          ? const DiscountScreen()
                                                                                                          : f.title == 'تحدي الكود اليومي'
                                                                                                              ? const DailyChallengeScreen()
                                                                                                              : FeaturePlaceholderScreen(item: f);
