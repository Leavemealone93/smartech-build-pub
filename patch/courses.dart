import 'dart:convert';
import '../services/work_cloud.dart';
import '../services/net_status.dart' show isOnlineNow;
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MissingPluginException;
import '../data/firebase_backend.dart';
import '../data/course_save_confirmation.dart';
import '../services/auth_epoch.dart';
import '../data/course_save_draft.dart';
import '../data/course_operation_lock.dart';
import 'scheduled_work.dart';
import '../widgets/bank_exam_composer.dart';
import '../widgets/page_tour.dart';
import 'bsim_index.dart';
import 'exams_list.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import '../widgets/glass.dart';
import '../widgets/private_mirror_gate.dart';
import '../widgets/question_rich_text.dart';
import 'whatsapp_contact.dart';
import 'lesson_embed.dart';
import 'course_pdf_screen.dart';
import '../services/live_embed.dart';
import 'package:file_picker/file_picker.dart';
import '../state.dart';
import '../services/community_api.dart';
import '../widgets/file_pick.dart';
import 'teachers.dart';
import 'lesson.dart';
import 'exam.dart';
import 'tracks.dart';
import '../services/exp.dart';
import 'package:url_launcher/url_launcher.dart';
import 'inapp_web.dart';

List<AcademyCourse> visibleCourses({String? teacherId, String query = '', String subject = '',bool forDirectory=true}) {
  final visibleTeachers = appState.teachers.where((t) => t.published).map((t) => t.id).toSet();
  final q = teacherSearchKey(query);
  return newestFirstById(appState.courses.where((c) => c.published && (c.teacherId.isEmpty||visibleTeachers.contains(c.teacherId))&&(!forDirectory||c.publishPlace!='news')
    && (teacherId == null || c.teacherId == teacherId)
    && (subject.isEmpty || c.subject == subject)
    && teacherSearchKey('${c.title} ${c.subject} ${c.stage} ${courseTeacherName(c)}').contains(q)), (c) => c.id);
}
String courseTeacherName(AcademyCourse c) {
  final ts = appState.teachers.where((t) => t.id == c.teacherId);
  return ts.isEmpty ? (c.teacherId.isEmpty?'إدارة المنصة':'المدرّس غير متاح') : ts.first.name;
}
class CoursesDirectory extends StatefulWidget {
  final bool embedded;
  final String? teacherId;
  const CoursesDirectory({super.key, this.embedded = false, this.teacherId});
  @override
  State<CoursesDirectory> createState() => _CoursesDirectoryState();
}
class _CoursesDirectoryState extends State<CoursesDirectory> {
  String query = '', subject = '';
  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: appState, builder: (context, _) {
    final all = visibleCourses(teacherId: widget.teacherId);
    // أول مرة يشوف فيها كورسات: بنعلم الحالة عشان القسم يفتح أوفلاين بعدين.
    if (all.isNotEmpty) appState.markCoursesSeen();
    final subjects = all.map((c) => c.subject).toSet().toList()..sort();
    final selected = subjects.contains(subject) ? subject : '';
    final shown = visibleCourses(teacherId: widget.teacherId, query: query, subject: selected);
    final colors = Theme.of(context).colorScheme;
    final body = LayoutBuilder(builder: (context, bounds) => ListView(padding: const EdgeInsets.all(18), children: [
      const TracksEntryButton(),
      const ExamsEntryButton(),
      const BSimsEntryButton(),
      Container(padding: const EdgeInsets.all(22), decoration: glassCardDeco(radius: 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [glassIconOr(Icons.video_library_rounded, color: wc(), size: 30), SizedBox(width: 12), Expanded(child: Text('ابدأ رحلة تعلّمك', style: TextStyle(fontSize: 25, color: wc(), fontWeight: FontWeight.w800)))]),
        const SizedBox(height: 10), Text(widget.teacherId == null ? 'اختار الكورس المناسب، وشوف محتواه قبل ما تبدأ.' : 'كورسات المدرّس اللي اخترته، في مكان واحد.', style: TextStyle(color: wc(), height: 1.6)),
        const SizedBox(height: 14), Text('${all.length} كورس متاح', style: TextStyle(color: wc(), fontWeight: FontWeight.w700)),
      ])),
      if (all.any((c) => c.demo)) const Padding(padding: EdgeInsets.only(top: 14), child: Text('معاينة التصميم - الكورسات والأسعار التالية أمثلة، وليست عروضًا حقيقية.', style: TextStyle(color: Colors.deepOrange, fontSize: 12))),
      if (appState.role == UserRole.admin) Padding(padding: const EdgeInsets.only(top: 14), child: FilledButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CourseEditorScreen())), icon: glassIconOr(Icons.add_rounded), label: const Text('إضافة كورس'))),
      const SizedBox(height: 18), TextField(onChanged: (v) => setState(() => query = v), decoration: InputDecoration(hintText: 'ابحث بكورس أو مدرّس أو مادة', prefixIcon: glassIconOr(Icons.search), filled: true, fillColor: colors.surface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: colors.outlineVariant)))),
      const SizedBox(height: 12), if (subjects.isNotEmpty) Wrap(spacing: 8, runSpacing: 4, children: [ChoiceChip(label: const Text('كل المواد'), selected: selected.isEmpty, onSelected: (_) => setState(() => subject = '')), for (final s in subjects) ChoiceChip(label: Text(s), selected: s == selected, onSelected: (_) => setState(() => subject = s))]),
      const SizedBox(height: 18), Row(children: [const Expanded(child: Text('اختار كورسك', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))), Text('${shown.length} نتيجة', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12))]), const SizedBox(height: 14),
      if (shown.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 38), child: Column(children: [Icon(Icons.video_library_outlined, size: 55, color: colors.primary), const SizedBox(height: 15), Text(all.isEmpty ? 'لسه مفيش كورسات مضافة' : 'مفيش نتائج للبحث ده', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)), const SizedBox(height: 8), Text(all.isEmpty ? (isOnlineNow() ? 'الكورسات هتظهر هنا لما يتم إضافتها ونشرها.' : 'مفيش نسخة محفوظة على الجهاز — افتح القسم مرة وأنت متصل عشان يشتغل أوفلاين.') : 'جرّب كلمة تانية أو اختار كل المواد.', textAlign: TextAlign.center)])),
      // موبايل كارت في الصف، تابلت 2، ديسكتوب 3
      for (var i = 0, cols = MediaQuery.of(context).size.width >= 1024 ? 3 : (MediaQuery.of(context).size.width >= 600 ? 2 : 1); i < shown.length; i += cols)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var j = 0; j < cols; j++) ...[
            if (j > 0) const SizedBox(width: 14),
            Expanded(child: i + j < shown.length ? CourseWideCard(course: shown[i + j]) : const SizedBox()),
          ],
        ])),
      if (all.isNotEmpty) const Text('الكورسات المنشورة بتتسجّل على السيرفر تلقائيًا وتوصل للطلاب فورًا.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 11)), const SizedBox(height: 16),
    ]));
    return widget.embedded ? glassTheme(body) : glassPageScaffold(title: 'الكورسات', body: body);
  });
}
class CourseCover extends StatelessWidget {
  final AcademyCourse course;
  final double height;
  const CourseCover({super.key, required this.course, this.height = 130});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(borderRadius: BorderRadius.circular(18), child: course.coverUrl != null ? Image.network(course.coverUrl!,width:double.infinity,height:height,fit:BoxFit.cover,errorBuilder:(_,_,_)=>const Icon(Icons.broken_image_outlined)) : course.cover != null ? Image.memory(course.cover!, width: double.infinity, height: height, fit: BoxFit.cover) : Container(width: double.infinity, height: height, decoration: BoxDecoration(gradient: LinearGradient(colors: [colors.primary, colors.secondary])), child: Stack(children: [
      Positioned(left: -15, bottom: -18, child: Icon(Icons.play_circle_fill_rounded, size: 145, color: wc().withValues(alpha: .1))),
      Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.ondemand_video_rounded, color: wc(), size: 34), const SizedBox(height: 8), Text(course.subject, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: wc()))])),
      Positioned(right: 12, top: 12, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: wc(), borderRadius: BorderRadius.circular(20)), child: Text(course.price == 0 ? 'مجاني' : 'بكود شراء', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: colors.primary)))),
    ])));
  }
}
class CoursePrice extends StatelessWidget {
 final AcademyCourse course; final double fontSize;
 const CoursePrice({super.key,required this.course,this.fontSize=19});
 @override Widget build(BuildContext context)=>Wrap(spacing:10,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
 if(course.originalPrice!=null&&course.originalPrice!>course.price)Text('${course.originalPrice!.toStringAsFixed(course.originalPrice!%1==0?0:2)} ج.م',style:TextStyle(decoration:TextDecoration.lineThrough,color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:fontSize-3)),
 Text(course.price==0?'مجاني':'${course.price.toStringAsFixed(course.price%1==0?0:2)} ج.م',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w800,fontSize:fontSize))]);
}
class CourseCard extends StatelessWidget {
  final AcademyCourse course;
  const CourseCard({super.key, required this.course});
  @override
  Widget build(BuildContext context) {
    final c = course, colors = Theme.of(context).colorScheme;
    return Card(margin: EdgeInsets.zero, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: colors.outlineVariant.withValues(alpha: .6))), child: InkWell(borderRadius: BorderRadius.circular(20), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CourseDetailsScreen(courseId: c.id))), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CourseCover(course: c), const SizedBox(height: 14), Text(c.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)), const SizedBox(height: 8), Text(courseTeacherName(c), style: TextStyle(color: colors.primary, fontWeight: FontWeight.w700, fontSize: 13)), const SizedBox(height: 8),
      Text('${c.stage}${c.stage.isEmpty ? '' : ' · '}${c.parts.length+c.lessons.length} جزء / درس', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)), const SizedBox(height: 14),
      Row(children: [Expanded(child: CoursePrice(course:c)), const Text('تفاصيل الكورس', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)), const Icon(Icons.chevron_left_rounded, size: 19)]),
    ]))));
  }
}

// كارت الكورس العريض لصفحة "كل الكورسات" - نفس لغة كارت الهوم المعتمد بعرض الصفحة كلها
class CourseWideCard extends StatelessWidget {
  final AcademyCourse course;
  const CourseWideCard({super.key, required this.course});
  @override
  Widget build(BuildContext context) {
    final c = course;
    final unlocked = appState.canOpenCourse(c);
    final cover = c.coverUrl != null && c.coverUrl!.isNotEmpty
        ? Image.network(c.coverUrl!, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, __, ___) => _wideCoverPlaceholder(c))
        : (c.cover != null ? Image.memory(c.cover!, fit: BoxFit.cover, width: double.infinity) : null);
    AcademyTeacher? teacher;
    for (final t in appState.teachers) { if (t.id == c.teacherId) { teacher = t; break; } }
    final timg = teacher != null && teacher.photoUrl != null && teacher.photoUrl!.isNotEmpty
        ? NetworkImage(teacher.photoUrl!) as ImageProvider
        : (teacher != null && teacher.photo != null ? MemoryImage(teacher.photo!) : null);
    return LayoutBuilder(builder: (context, bc) {
      final w = bc.maxWidth;
      final coverH = w * 9 / 16; // أغلفة الكورسات 16:9 - من غير قصّ للصورة
      const dataH = 142.0;
      final h = coverH + dataH;
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CourseDetailsScreen(courseId: c.id))),
        child: Container(
          width: w, height: h,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xB31B0F38),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.3)),
          ),
          child: Stack(fit: StackFit.expand, children: [
            Column(children: [
              // الغلاف - تلتين الكارت
              SizedBox(width: double.infinity, height: coverH, child: cover ?? _wideCoverPlaceholder(c)),
              // البيانات - الجزء التحتاني بارتفاع ثابت
              SizedBox(height: dataH, child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(c.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF22D3EE)))),
                  if (c.originalPrice != null && c.originalPrice! > c.price)
                    Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: Text('${c.originalPrice!.toStringAsFixed(c.originalPrice! % 1 == 0 ? 0 : 1)} ج', style: TextStyle(fontSize: 12, decoration: TextDecoration.lineThrough, color: wc(0.54)))),
                  Text(c.price <= 0 ? 'مجاني' : '${c.price.toStringAsFixed(c.price % 1 == 0 ? 0 : 1)} ج', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.price <= 0 ? const Color(0xFF4ADE80) : Colors.white)),
                ]),
                const SizedBox(height: 4),
                Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: wc(), height: 1.25)),
                if (c.stage.isNotEmpty) ...[const SizedBox(height: 3), Text(c.stage, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: wc().withValues(alpha: 0.7)))],
                const Spacer(),
                Row(children: [
                  CircleAvatar(radius: 13, backgroundColor: Colors.white24, backgroundImage: timg, child: timg == null ? glassIconOr(Icons.person_rounded, size: 15, color:wc(0.7)) : null),
                  const SizedBox(width: 8),
                  Expanded(child: Text(courseTeacherName(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: wc()))),
                ]),
              ]))),
            ]),
            if (c.parts.length + c.lessons.length > 0) Positioned(top: 10, left: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
              child: Text(courseBadgeText(c), style: TextStyle(color: wc(), fontSize: 11)))),
            Positioned(top: 10, right: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, size: 13, color: wc()), const SizedBox(width: 4), Text(unlocked ? 'مفتوح' : 'مقفول', style: TextStyle(color: wc(), fontSize: 11))]))),
          ]),
        ),
      );
    });
  }
}

Widget _wideCoverPlaceholder(AcademyCourse c) => Container(
  width: double.infinity,
  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [pal.card, pal.card])),
  child: Stack(children: [
    Positioned(left: -15, bottom: -18, child: Icon(Icons.play_circle_fill_rounded, size: 145, color: wc().withValues(alpha: .1))),
    Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.ondemand_video_rounded, color: wc(), size: 40), const SizedBox(height: 8), Text(c.subject, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: wc()))])),
  ]),
);

/// نطاق لوني ثابت للشكل المعتمد لصفحة الكورس وصفحة الجزء: بنفسلجي المنصة
/// 0xFFA855F7 بغض النظر عن لون الثيم الشخصي، دون تغيير أي إعداد عام.
ThemeData approvedCourseTheme(BuildContext context) => Theme.of(context).copyWith(
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFA855F7), primary: const Color(0xFFA855F7), brightness: Brightness.dark),
);

int courseDoneCount(AcademyCourse c) {
  var n = 0;
  for (var i = 0; i < c.lessons.length; i++) {
    final l = c.lessons[i];
    if (ExpApi.doneLessons.contains(expLessonRef(l, courseId: c.id, courseLessonId: l.id.isNotEmpty ? l.id : '$i'))) n++;
  }
  return n;
}

/// "N% مكتمل" + "ابدأ الكورس" / "أكمل الكورس", counted from the student's finished lessons.
class CourseProgressRow extends StatefulWidget {
  final AcademyCourse course;
  const CourseProgressRow({super.key, required this.course});
  @override
  State<CourseProgressRow> createState() => _CourseProgressRowState();
}

class _CourseProgressRowState extends State<CourseProgressRow> {
  @override
  void initState() {
    super.initState();
    if (appState.role == UserRole.student && !ExpApi.loaded) {
      ExpApi.mine().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    if (c.lessons.isEmpty) return const SizedBox.shrink();
    final done = courseDoneCount(c);
    final pct = (100 * done / c.lessons.length).round();
    int next = 0;
    for (var i = 0; i < c.lessons.length; i++) {
      final l = c.lessons[i];
      if (!ExpApi.doneLessons.contains(expLessonRef(l, courseId: c.id, courseLessonId: l.id.isNotEmpty ? l.id : '$i'))) {
        next = i;
        break;
      }
    }
    return Row(children: [
      FilledButton(
        onPressed: () {
          final l = c.lessons[next];
          if (!appState.canOpenCourseLesson(c, l)) {
            showCourseActivation(context);
          } else {
            Navigator.push(context, MaterialPageRoute(builder: (_) => LessonScreen(title: l.title, lesson: l, courseId: c.id, courseLessonId: l.id.isNotEmpty ? l.id : '$next')));
          }
        },
        child: Text(done > 0 ? 'أكمل الكورس' : 'ابدأ الكورس'),
      ),
      const SizedBox(width: 12),
      if (done > 0) Text('$pct% مكتمل', style: const TextStyle(color: Colors.amber, fontSize: 13)),
    ]);
  }
}

class CourseDetailsScreen extends StatelessWidget {
  final String courseId;
  const CourseDetailsScreen({super.key, required this.courseId});
  @override
  Widget build(BuildContext context) => PageTour(tourKey: 'course', steps: const [
        TourStep('صفحة الكورس', 'اسم الكورس ووصفه، والمعلم، والمدة، والمستوى، وعدد الدروس، وهل هو مجاني ولا مدفوع.'),
        TourStep('المنهج', 'دروس الكورس مقسّمة أقسام. اللي خلصته متعلّم بعلامة صح.'),
        TourStep('عايز الشرح تاني؟', 'الزرار ده بيرجّع الدليل ده في أي وقت.'),
      ], child: _inner(context));

  Widget _inner(BuildContext context) => Theme(data: approvedCourseTheme(context), child: AnimatedBuilder(animation: appState, builder: (context, _) {
    final matches = visibleCourses(forDirectory:false).where((c) => c.id == courseId);
    if (matches.isEmpty) return glassPageScaffold(title: 'الكورس', body: const Center(child: Text('الكورس غير متاح.')));
    final c = matches.first, colors = Theme.of(context).colorScheme;
    return glassPageScaffold(title: 'تفاصيل الكورس', body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: ListView(padding: const EdgeInsets.all(20), children: [
      CourseCover(course: c, height: 190), const SizedBox(height: 20), if (c.demo) const Text('كورس تجريبي لمعاينة التصميم - ليس عرضًا للبيع.', style: TextStyle(color: Colors.deepOrange, fontSize: 12)), const SizedBox(height: 8),
      Text(c.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 25, height: 1.4)), const SizedBox(height: 8),
      ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.person_outline, color: colors.primary), title: Text(courseTeacherName(c), style: TextStyle(color: colors.primary, fontWeight: FontWeight.w700)), subtitle: Text(c.stage), trailing: const Icon(Icons.chevron_left), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PublicTeacherScreen(teacherId: c.teacherId)))),
      const SizedBox(height: 10), CourseProgressRow(course: c), CourseTrackLine(courseId: c.id),
      const SizedBox(height: 14), const Text('عن الكورس', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)), const SizedBox(height: 8), Text(c.description.isEmpty ? 'الوصف لم يُضف بعد.' : c.description, style: const TextStyle(height: 1.8, fontSize: 14)), const SizedBox(height: 20),
      Row(children: [Expanded(child: Text('01 / المنهج', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))), Text('${courseDoneCount(c)} / ${c.parts.length+c.lessons.length}', style: const TextStyle(fontFamily: 'monospace'))]), const SizedBox(height: 10),
      if (c.lessons.isEmpty&&c.parts.isEmpty) const Padding(padding: EdgeInsets.all(15), child: Text('مفيش دروس مضافة للكورس لسه.')),
      for (var i = 0; i < c.parts.length; i++) Card(elevation: 0, child: ListTile(leading: Container(width: 40, height: 40, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.primary, width: 1.6)), child: Icon(!appState.canOpenCourse(c) ? Icons.lock_outline_rounded : Icons.play_arrow_rounded, color: Theme.of(context).colorScheme.primary, size: 22)), title: Text('${i + 1}. ${c.parts[i].title}'), subtitle: coursePartRowSubtitle(context, c.parts[i]), onTap: () {
        unawaited(openReconciledCoursePart(context,c,c.parts[i]));
      })),
      for (var i = 0; i < c.lessons.length; i++) Card(elevation: 0, child: ListTile(leading: Icon(!appState.canOpenCourseLesson(c,c.lessons[i]) ? Icons.lock_outline_rounded : (ExpApi.doneLessons.contains(expLessonRef(c.lessons[i], courseId: c.id, courseLessonId: c.lessons[i].id.isNotEmpty?c.lessons[i].id:'$i')) ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded), color: ExpApi.doneLessons.contains(expLessonRef(c.lessons[i], courseId: c.id, courseLessonId: c.lessons[i].id.isNotEmpty?c.lessons[i].id:'$i')) ? Colors.green : colors.primary), title: Text('${i + 1}. ${c.lessons[i].title}'), subtitle: Text('${c.lessons[i].minutes} دقيقة'), onTap: () {
        if (!appState.canOpenCourseLesson(c,c.lessons[i])) { showCourseActivation(context); } else { Navigator.push(context, MaterialPageRoute(builder: (_) => LessonScreen(title: c.lessons[i].title, lesson: c.lessons[i], courseId: c.id, courseLessonId: c.lessons[i].id.isNotEmpty?c.lessons[i].id:'$i'))); }
      })),
      const SizedBox(height: 18), CoursePrice(course:c,fontSize:25), const SizedBox(height: 12),
      OutlinedButton.icon(onPressed:()=>openPlatformWhatsApp(context,message:'استفسار عن الكورس أو الكود: ${c.title}'),icon:glassIconOr(Icons.chat_rounded),label:const Text('استفسار عن الكورس عبر واتساب')),
      if(c.price>0||c.parts.isNotEmpty)CourseCodeField(course:c),
      const SizedBox(height: 8), const Text('لا يتم تحصيل أي مبلغ داخل المنصة. الدفع والحصول على الكود يتم مباشرة مع المدرّس.', style: TextStyle(color: Colors.grey, fontSize: 11), textAlign: TextAlign.center),
    ]))));
  }));
}
void showCourseActivation(BuildContext context) => showDialog(context: context, builder: (_) => AlertDialog(title: const Text('تفعيل الكورس بكود'), content: const Text('الكورس مقفول. أدخل كود التفعيل في خانة فتح الكورس أسفل صفحة الكورس. التحقق بيتم على سيرفر المنصة والكود بيشتغل مرة واحدة لحساب طالب واحد.'), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('تمام'))]));

/// اسم الحصة بالترتيب بين فيديوهات الكورس (حد الأجزاء 20 في التحقق).
String courseSessionOrdinal(int n){
  const ord=['الأولى','الثانية','الثالثة','الرابعة','الخامسة','السادسة','السابعة','الثامنة','التاسعة','العاشرة','الحادية عشرة','الثانية عشرة','الثالثة عشرة','الرابعة عشرة','الخامسة عشرة','السادسة عشرة','السابعة عشرة','الثامنة عشرة','التاسعة عشرة','العشرون'];
  return n>=1&&n<=ord.length?ord[n-1]:'$n';
}

/// مفتاح ثابت لجزء الكورس مستقل عن ترتيب الأجزاء (FNV-1a على بيانات الجزء):
/// إعادة الترتيب لا تنقل تاريخ الأسئلة/التقييم بين الأجزاء؛ تعديل العنوان أو
/// الرابط يفصل التاريخ القديم بدل نقله لجزء آخر. ليس بديلًا عن id دائم للجزء -
/// انظر مقترح الترحيل في المراجعة.
/// تحويل جزء كورس (عنوان + فيديو يوتيوب + PDF + امتحان) إلى درس يُعرض بصفحة الدرس
/// نفسها، حتى تسير كورسات الأجزاء في نفس مسار الكورس التجريبي: كورس ← درس ← فيديو.
/// نموذج عرض فقط: paid=false لأن فتح الكورس تحقق منه صف التفاصيل قبل الدخول،
/// والوصول الفعلي محكوم بـ canOpenCourse وليس بفتح درس منفصل.
Lesson lessonFromCoursePart(AcademyCourse c, CoursePart part) => Lesson(
  id: part.id,
  title: part.title,
  ownerId: c.ownerId,
  chapter: '',
  desc: '',
  minutes: 0,
  sourceType: 'youtube',
  link: part.youtubeUrl,
  paid: false,
  publishPlace: c.publishPlace,
  teacherId: c.teacherId,
  examName: part.bankExam,
  attachments: [if (part.pdfUrl.isNotEmpty) PostAttachment(kind: 'pdf', name: 'ملزمة الدرس', url: part.pdfUrl)],
);

/// شارات الجزء تحت عنوانه كما في المعاينة المعتمدة: شارة PDF ممتلئة وشارة
/// الامتحان بإطار، ببيانات حقيقية فقط، بلا اختراع مدة أو باب أو وصف.
Widget? coursePartRowSubtitle(BuildContext context, CoursePart part) {
  final colors = Theme.of(context).colorScheme;
  Widget chip(String label, {required Color fg, bool filled = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: filled ? fg.withValues(alpha: .22) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: fg.withValues(alpha: filled ? .7 : .8)),
    ),
    child: Text(label, style: TextStyle(fontSize: 11, height: 1.3, color: filled ? colors.onSurface : fg)),
  );
  final chips = <Widget>[
    if (part.pdfUrl.isNotEmpty) chip('PDF من جوجل درايف', fg: const Color(0xFF22D3EE)),
    if (part.bankExam.isNotEmpty) chip('امتحان: ${part.bankExam}', fg: colors.onSurfaceVariant),
    if (part.questions.isNotEmpty) chip('امتحان الجزء (${part.questions.length} سؤال)', fg: colors.onSurfaceVariant),
  ];
  return chips.isEmpty ? null : Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 6, runSpacing: 4, children: chips));
}

class CoursePartTile extends StatelessWidget {
 final AcademyCourse course;final CoursePart part;const CoursePartTile({super.key,required this.course,required this.part});
 Future<void> open(BuildContext context,String url,bool isPdf)async{if(!appState.canOpenCourse(course))return;final receipt=appState.currentOwnerReceipt();final embed=isPdf?driveEmbedUrl(url):youtubeEmbedUrl(url);if(kIsWeb&&embed!=null){Navigator.push(context,MaterialPageRoute(builder:(_)=>isPdf?CoursePdfScreen(title:part.title,pdfUrl:url,fallbackEmbedUrl:embed):LessonEmbedScreen(title:part.title,embedUrl:embed,isPdf:isPdf)));return;}final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('فتح رابط خارجي'),content:SelectableText('$url\nالرابط يعمل خارج التطبيق؛ صلاحية الملف أو الفيديو يحددها صاحبه.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('فتح الرابط'))]));if(yes!=true||!appState.canOpenCourse(course)||!appState.ownerReceiptMatches(receipt))return;await openInAppOrExternal(context, url: url, title: part.title);}
 @override Widget build(BuildContext context){final unlocked=appState.canOpenCourse(course);return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[ListTile(contentPadding:EdgeInsets.zero,title:Text(part.title),leading:Icon(unlocked?Icons.lock_open:Icons.lock),subtitle:Text(unlocked?'المحتوى مفتوح محليًا':'محتوى الجزء مقفول بالكامل حتى إدخال الكود الصحيح')),PrivateMirrorSection(builder:(ctx){if(!appState.canOpenCourse(course))return const SizedBox.shrink();return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(part.youtubeUrl.isNotEmpty)OutlinedButton.icon(onPressed:()=>open(context,part.youtubeUrl,false),icon:glassIconOr(Icons.play_circle),label:Text('الحصة ${courseSessionOrdinal(course.parts.where((p)=>p.youtubeUrl.isNotEmpty).toList().indexOf(part)+1)}')),if(part.pdfUrl.isNotEmpty)OutlinedButton.icon(onPressed:()=>open(context,part.pdfUrl,true),icon:glassIconOr(Icons.picture_as_pdf),label:const Text('PDF من جوجل درايف')),if(part.bankExam.isNotEmpty)PrivateMirrorSection(builder:(ctx){if(!appState.bankExamQuestions.containsKey(part.bankExam))return const SizedBox.shrink();return OutlinedButton.icon(onPressed:(){if(appState.canOpenCourse(course)){if(CloudBackend.signedIn){final w=appState.cloudBankWork(part.bankExam);if(w==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الامتحان غير متاح لحسابك. حدّث امتحاناتك أو راجع المدرس.')));return;}Navigator.push(context,MaterialPageRoute(builder:(_)=>WorkDetailScreen(work:w)));return;}Navigator.push(context,MaterialPageRoute(builder:(_)=>ExamScreen(title:part.bankExam,questions:appState.bankExamQuestions[part.bankExam]!,minutes:appState.bankExamMeta[part.bankExam]?.minutes??60)));}},icon:glassIconOr(Icons.quiz),label:Text('امتحان الجزء: ${part.bankExam} (${appState.bankExamQuestions[part.bankExam]!.length} سؤال)'));}),if(part.questions.isNotEmpty)OutlinedButton.icon(onPressed:(){if(appState.canOpenCourse(course))Navigator.push(context,MaterialPageRoute(builder:(_)=>ExamScreen(title:'${course.title} - ${part.title}',questions:part.questions,questionCount:part.questions.length)));},icon:glassIconOr(Icons.quiz),label:Text('امتحان الجزء (${part.questions.length} سؤال)'))]);})])));}
}
class CourseCodeField extends StatefulWidget {
 final AcademyCourse course;const CourseCodeField({super.key,required this.course});
 @override State<CourseCodeField> createState()=>_CourseCodeFieldState();
}
class _CourseCodeFieldState extends State<CourseCodeField>{
 final code=TextEditingController();String message='';bool busy=false;
 @override void dispose(){code.dispose();super.dispose();}
 @override Widget build(BuildContext context){final c=widget.course;return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('التحقق من الكود يتم على سيرفر المنصة: الكود يشتغل مرة واحدة فقط ويرتبط بحساب طالب واحد. الفتح بيحتاج نت.'),if(appState.canManageOwned(c.ownerId))const Text('توليد الأكواد من لوحة التحكم > إدارة الأكواد فقط')else if(!appState.canOpenCourse(c))...[TextField(controller:code,decoration:const InputDecoration(labelText:'ادخل الكود',border:OutlineInputBorder()),textDirection:TextDirection.ltr),FilledButton(onPressed:busy?null:()async{setState((){busy=true;message='';});final r=await appState.redeemCourseCodeOnline(c,code.text);if(!mounted)return;setState((){busy=false;message=switch(r){'ok'=>'تم فتح الكورس لهذا الحساب','own'=>'الكورس مفتوح لحسابك بالفعل','expired' => 'انتهت صلاحية هذا الكود. اطلب كودًا جديدًا من المدرّس.', 'used'=>'الكود ده اتستخدم قبل كده لحساب آخر. المحتوى ما زال مقفولًا.','offline'=>'التحقق محتاج اتصال بالنت. المحتوى ما زال مقفولًا.','busy'=>'السيرفر مشغول دلوقتي فمقدرناش نتأكد من الكود. المحتوى لسه مقفول — جرّب تاني بعد شوية.',_=>'الكود غير صحيح لهذا الكورس. المحتوى ما زال مقفولًا.'};});},child:Text(busy?'جارٍ التحقق...':'فتح الكورس')),if(message.isNotEmpty)Text(message)]else const Text('الكورس مفتوح لحسابك')]);}
}
class PartDraft {
 final title=TextEditingController(),youtube=TextEditingController(),pdf=TextEditingController();
 final Set<String> questions={};String bankExam='';
 bool get hasData=>title.text.isNotEmpty||youtube.text.isNotEmpty||pdf.text.isNotEmpty||questions.isNotEmpty||bankExam.isNotEmpty;
 void dispose(){title.dispose();youtube.dispose();pdf.dispose();}
}
class CourseEditorScreen extends StatelessWidget {
  const CourseEditorScreen({super.key});
  @override
  Widget build(BuildContext context)=>StreamBuilder<void>(stream:AuthEpoch.changed,builder:(context,_)=>AnimatedBuilder(animation:appState,builder:(context,_) {
    final session=AuthEpoch.capture();
    return _CourseEditorBody(key:ValueKey('${session?.uid}|${session?.epoch}|${appState.actorId}'),uid:session?.uid??'',epoch:session?.epoch??-1,actor:appState.actorId);
  }));
}
class _CourseEditorBody extends StatefulWidget {
  final String uid,actor;final int epoch;
  const _CourseEditorBody({super.key,required this.uid,required this.actor,required this.epoch});
  @override State<_CourseEditorBody> createState()=>_CourseEditorScreenState();
}
class _CourseEditorScreenState extends State<_CourseEditorBody> {
  bool get _sameEditorOwner {final s=AuthEpoch.capture();return s?.uid==widget.uid && s?.epoch==widget.epoch && appState.actorId==widget.actor;}
  final title = TextEditingController(), subject = TextEditingController(), stage = TextEditingController(), description = TextEditingController(), price = TextEditingController(), originalPrice = TextEditingController();
  final form = GlobalKey<FormState>(), cover = GlobalKey<FilePickFieldState>();
  String? teacherId,publishPlace;
  final selectedLessons = <Lesson>{};
  final countController=TextEditingController(text:'1');
  final parts=<PartDraft>[PartDraft()];
  List<Community> myCommunities = [];
  final selectedCommunities = <String>{};

  @override
  void initState() {
    super.initState();
    _loadPending();
    if (appState.role == UserRole.teacher || appState.role == UserRole.admin || appState.role == UserRole.assistant) {
      CommunityApi.myCommunities(isStaff: true, uid: widget.uid)
          .then((v) { if (mounted) setState(() => myCommunities = v); })
          .catchError((_) {});
    }
  }

  Map<String, dynamic> _communityCourseMap(AcademyCourse c) => {
    'title': c.title, 'subject': c.subject, 'stage': c.stage,
    'description': c.description, 'teacherId': c.teacherId,
    'ownerId': c.ownerId, 'price': c.price,
    'originalPrice': c.originalPrice, 'publishPlace': c.publishPlace,
    'published': c.published, 'demo': c.demo, 'coverUrl': c.coverUrl,
    'parts': [for (final p in c.parts) {
      'title': p.title, 'youtubeUrl': p.youtubeUrl, 'pdfUrl': p.pdfUrl,
      'bankExam': p.bankExam,
      'questions': [for (final q in p.questions) {
        'id': q.id, 'ownerId': q.ownerId, 'text': q.text,
        'options': q.options, 'correct': q.correct,
        'explanation': q.explanation}]}],
  };

  Future<void> changeCount()async{final count=int.tryParse(countController.text);if(count==null||count<1||count>20){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اكتب عدد أجزاء من1 إلى20')));return;}if(count<parts.length&&parts.skip(count).any((p)=>p.hasData)){final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('حذف الأجزاء الزائدة؟'),content:const Text('العدد الجديد سيحذف بيانات الأجزاء الزائدة من المسودة.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف الأجزاء الزائدة'))]));if(yes!=true){countController.text='${parts.length}';return;}}setState((){while(parts.length>count){parts.removeLast().dispose();}while(parts.length<count){parts.add(PartDraft());}});}
  bool published = true;
  bool _saving=false,_loadingPending=true,_checkpointFailed=false,_canDiscardRejected=false;
  String _checkpointError='';bool _hasUnreadable=false;
  CourseSaveDraft? _pending;
  final String _draftId='course_${DateTime.now().microsecondsSinceEpoch}';
  Future<void> _loadPending()async {
    final session=AuthEpoch.capture(),actor=appState.actorId;
    try {
      if(session==null)throw StateError('sign-in');
      final d=await CourseSaveDraft.load(session.uid,actor).timeout(const Duration(seconds:12));
      if(!mounted)return;
      if(!session.valid||appState.actorId!=actor){setState(()=>_loadingPending=false);return;}
      final safe=d!=null&&await d.canDiscardRejected();
      if(!mounted||!session.valid||appState.actorId!=actor)return;
      setState((){_pending=d;_loadingPending=false;_canDiscardRejected=safe;_checkpointFailed=false;_checkpointError='';});
    }catch(e){
      if(!mounted)return;
      var unreadable=false;
      try{unreadable=session!=null&&await CourseSaveDraft.unreadableCount(session.uid,actor)>0;}catch(_){}
      if(!mounted)return;
      setState((){_checkpointFailed=true;_loadingPending=false;_hasUnreadable=unreadable;
        _checkpointError=e is TimeoutException?'التحقق من المسودة المحلية خد وقت أطول من المتوقع':e is MissingPluginException||e is UnsupportedError?'التخزين المحلي على هذا الجهاز مش متاح':'تعذر قراءة مسودة الحفظ المحلية';});
    }
  }

  /// إعادة المحاولة بعد فشل قراءة المسودة المحلية: الحقول مش مقفولة، بس الحفظ مقفول لحد ما نعرف
  /// حالة أي حفظ سابق. الزرار ده بيعيد القراءة من غير ما يمسح أي بيانات.
  Future<void> _retryPending()async{
    if(_saving)return;
    setState((){_checkpointFailed=false;_loadingPending=true;_checkpointError='';});
    await _loadPending();
  }

  /// مسودة محفوظة بصيغة غير قابلة للقراءة (بعد تحديث كود مثلًا) مينفعش تتأكد أبدًا؛
  /// بنمسحها بعد تأكيد صريح من المدير بدل ما تقفل الشاشة للأبد.
  Future<void> _clearUnreadableCheckpoint()async{
    if(_saving)return;
    final session=AuthEpoch.capture();if(session==null)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('مسح مسودة تالفة'),content:const Text('في مسودة حفظ محفوظة على الجهاز بصيغة مش قابلة للقراءة، فمينفعش تتأكد ولا تتحذف من الشاشة العادية. مسحها بيمسح بياناتها المحلية بس ومش بيمسح أي كورس من السيرفر.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('امسح المسودة التالفة'))]));
    if(yes!=true||!mounted)return;
    try{
      await CourseSaveDraft.clearUnreadable(session.uid,appState.actorId);
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اتمسحت المسودة التالفة من الجهاز. تقدر تضيف كورس من جديد.')));
      await _retryPending();
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر مسح المسودة التالفة؛ جرّب تحديث الصفحة أو متصفح حديث.')));}
  }

  /// مخرج صريح لمسودة حفظ نتيجتها على السيرفر مش متأكدة: المدير بيفتح صفحة الكورسات،
  /// يتأكد بنفسه الكورس موجود ولا لأ، وبعدها بس يقرر يحذف المسودة المحلية.
  Future<void> _abandonPending(String reason)async{
    final draft=_pending;if(draft==null||_saving)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('حذف المسودة غير المؤكدة'),
      content:Text(reason=='saved'
        ?'هتفترض إن الكورس اتحفظ فعلًا على السيرفر. لو مش متأكد، افتح صفحة الكورسات الأول واتأكد. حذف المسودة بيمنع إعادة تأكيدها من هنا، ومش بيمسح الكورس لو موجود.'
        :'هتفترض إن الكورس مش موجود على السيرفر. لو الكورس موجود فعلًا وبدأت حفظ جديد، ممكن يتعمل كورس مكرر. حذف المسودة مش بيمسح أي حاجة من السيرفر.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف المسودة'))]));
    if(yes!=true||!mounted)return;
    setState(()=>_saving=true);
    try{
      await draft.abandon();
      if(!mounted)return;
      setState((){_pending=null;_canDiscardRejected=false;_saving=false;});
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اتمسحت المسودة المحلية؛ الشاشة رجعت للعمل وتقدر تضيف كورس من جديد.')));
    }catch(_){
      if(!mounted)return;
      setState(()=>_saving=false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر حذف المسودة المحلية؛ جرّب تاني.')));
    }
  }
  Future<void> _confirmPendingCourse() async {
    if(_saving||_pending==null)return;
    final session=AuthEpoch.capture(),draft=_pending!;
    bool current()=>session?.valid==true && session!.uid==draft.uid && appState.actorId==draft.actor;
    if(!current()){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ارجع للحساب الذي بدأ الحفظ قبل تأكيد هذه المسودة.')));return;}
    setState(()=>_saving=true);
    CourseSaveResult result;
    try {
      result=await draft.runLocked(()async{
        if(!current())return const CourseSaveResult(CourseSaveStatus.sessionChanged);
        final course=draft.course();
        final saved=await appState.saveCourseConfirmed(course,newsDocument:draft.news);
        if(saved.status!=CourseSaveStatus.saved)return saved;
        return finishCourseDestinations(current:current,destinations:[for(final cid in draft.communities)()=>CommunityApi.publishCourseConfirmed(cid,course.id,_communityCourseMap(course),session!)],clear:draft.clear);
      });
    }on CourseOperationLockUnavailable{result=const CourseSaveResult(CourseSaveStatus.unknown,'unsupported-operation-lock');}catch(_) {result=const CourseSaveResult(CourseSaveStatus.unknown,'checkpoint-or-followthrough');}
    if(!mounted)return;
    var safe=false;
    try{safe=await readCourseDiscardabilitySafely(draft.canDiscardRejected);}
    finally{if(mounted)setState((){_saving=false;_canDiscardRejected=safe;});}
    if(!mounted)return;
    if(!current()||result.status==CourseSaveStatus.sessionChanged){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الجلسة اتغيرت. المسودة محفوظة لهذا الحساب؛ ارجع له وأعد تأكيد نفس العملية.')));return;}
    if(result.status==CourseSaveStatus.saved){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم تأكيد حفظ الكورس ووجهات النشر المختارة على السيرفر')));Navigator.pop(context);return;}
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result.detail=='unsupported-operation-lock'?'هذا المتصفح لا يدعم تأكيد الحفظ الآمن. المسودة في بيانات هذا المتصفح فقط؛ احتفظ بها وحدّث نفس المتصفح ثم أعد التأكيد، ولا تبدأ نسخة جديدة.':result.status==CourseSaveStatus.rejected?'السيرفر رفض الحفظ. لم نعرض نجاحًا؛ احتفظنا بنفس المسودة ومعرفها للمراجعة.':result.detail.startsWith('course-saved')?'الكورس محفوظ، لكن تأكيد بعض المحتوى أو وجهات النشر لم يكتمل. أعد تأكيد نفس المسودة.':'لم يتأكد اكتمال العملية. المسودة محفوظة لهذا الحساب؛ أعد تأكيدها قبل إنشاء كورس جديد.')));
  }
  @override
  void dispose() { for (final c in [title, subject, stage, description, price, originalPrice]) { c.dispose(); } countController.dispose();for(final p in parts){p.dispose();}super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('إضافة كورس')), body: !_sameEditorOwner?const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('الجلسة اتغيّرت. اقفل الصفحة وارجع افتح «إضافة كورس» تاني.', textAlign: TextAlign.center))):!appState.canManagePlatform ? const Center(child: Text('للإدارة والمدرّس فقط')) : Form(key: form, child: ListView(padding: const EdgeInsets.all(20), children: [
    if(_checkpointFailed)Padding(padding:const EdgeInsets.only(bottom:12),child:Container(decoration:BoxDecoration(border:Border.all(color:Colors.redAccent),borderRadius:BorderRadius.circular(12)),padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('تعذر التحقق من مسودة الحفظ المحلية',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:6),
      Text('$_checkpointError. عشان كده الحفظ مقفول مؤقتًا لحد ما نتأكد مفيش حفظ سابق لسه معلّق — الكتابة واختيار الغلاف شغالين عادي.',style:const TextStyle(color:Colors.grey,fontSize:12)),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.icon(icon:glassIconOr(Icons.refresh),label:const Text('إعادة المحاولة'),onPressed:_saving?null:()async{await _retryPending();}),
        if(_hasUnreadable)OutlinedButton.icon(icon:glassIconOr(Icons.delete_outline),label:const Text('امسح المسودة التالفة'),onPressed:_saving?null:()async{await _clearUnreadableCheckpoint();}),
      ]),
    ]))),
    if(_loadingPending)Padding(padding:const EdgeInsets.only(bottom:12),child:Row(children:[const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)),const SizedBox(width:8),const Expanded(child:Text('جارٍ التحقق من مسودة حفظ سابقة… الحقول شغالة، والحفظ هيفتح بعد التحقق.',style:TextStyle(fontSize:12,color:Colors.grey)))])),
    if(_canDiscardRejected&&_pending!=null)TextButton(onPressed:_saving?null:()async{final d=_pending!,session=AuthEpoch.capture();setState(()=>_saving=true);try{await d.discardRejected();if(mounted&&session?.valid==true)setState((){_pending=null;_canDiscardRejected=false;});}on CourseOperationLockUnavailable{if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('المسودة في بيانات هذا المتصفح فقط. احتفظ بها وحدّث نفس المتصفح لدعم الحفظ الآمن؛ لا تمسح بياناته أو تبدأ نسخة جديدة.')));}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لا يمكن ترك مسودة لها حفظ غير مؤكد. أعد تأكيد نفس العملية.')));}finally{if(mounted)setState(()=>_saving=false);}},child:const Text('بدء مسودة جديدة بعد رفض مؤكد بلا حفظ')),
    if(_pending!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:Container(decoration:BoxDecoration(border:Border.all(color:Colors.amber),borderRadius:BorderRadius.circular(12)),padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text('مسودة محفوظة: ${_pending!.document['title']} - سيتم تأكيد نفس العملية، وليس الحقول الجديدة.',style:const TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:6),const Text('سبب القفل: يوجد حفظ سابق لم يتأكد وصوله للسيرفر بعد. زرار الحفظ مربوط بنفس العملية المحفوظة، لكن الحقول والغلاف مفتوحين للكتابة والاختيار عادي — لو عايز تبدأ كورس جديد استخدم «الكورس مش موجود — ابدأ من جديد» تحت.',style:TextStyle(color:Colors.grey,fontSize:12)),const SizedBox(height:8),Text('العنوان: ${_pending!.document['title']??''}'),Text('المادة: ${_pending!.document['subject']??''} - المرحلة: ${_pending!.document['stage']??''}'),Text('السعر: ${_pending!.document['price']??0} جنيه${_pending!.document['originalPrice']!=null?' (قبل الخصم: ${_pending!.document['originalPrice']})':''}'),Text('مكان النشر: ${_pending!.document['publishPlace']=='teacher'?'عند مدرّس':_pending!.document['publishPlace']=='news'?'آخر الأخبار':_pending!.document['publishPlace']=='home'?'الواجهة الخارجية':'بدون اختيار'} - نشر للزوار: ${_pending!.document['published']==true?'نعم':'لا'}'),Text('الأجزاء: ${(_pending!.document['parts'] as List? ?? const []).length} - الدروس المربوطة: ${(_pending!.document['lessons'] as List? ?? const []).length}'),const SizedBox(height:4),const Text('الحالة: نتيجة الحفظ على السيرفر لم تتأكد بعد. زر إعادة التأكيد يتابع نفس العملية المحفوظة بنفس معرّفها - لا يبدأ عملية جديدة - وقد يستغرق التأكيد بعض الوقت.',style:TextStyle(color:Colors.grey,fontSize:12)),const SizedBox(height:8),FilledButton.icon(icon:glassIconOr(Icons.refresh),label:Text(_saving?'جاري تأكيد الحفظ':'إعادة تأكيد نفس المسودة'),onPressed:_saving||_loadingPending||_checkpointFailed?null:()async{await _confirmPendingCourse();}),
        const SizedBox(height:8),
        const Text('لو إعادة التأكيد مش بتحل: افتح صفحة الكورسات واتأكد الكورس موجود ولا لأ، وبعدها اختار:',style:TextStyle(color:Colors.grey,fontSize:12)),
        const SizedBox(height:4),
        Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton(onPressed:_saving?null:()async{await _abandonPending('saved');},child:const Text('الكورس موجود — احذف المسودة')),
          OutlinedButton(onPressed:_saving?null:()async{await _abandonPending('absent');},child:const Text('الكورس مش موجود — ابدأ من جديد')),
        ])]))),
    AbsorbPointer(absorbing:_saving,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('الحفظ يتأكد من السيرفر أولًا؛ إعداد النشر يحدد ظهوره للطلاب.', style: TextStyle(color: Colors.grey, fontSize: 12)), const SizedBox(height: 15),
    FilePickField(key: cover, keepAlive: true, label: 'اختيار غلاف الكورس', hint: 'بعد الاختيار هتقدر تحدد أبعاد الصورة ووضعها المناسب', type: FileType.image, kind: 'image', framing: true, framingAspect: 16 / 9), const SizedBox(height: 16),
    for (final f in [(title, 'عنوان الكورس'), (subject, 'المادة'), (stage, 'المرحلة'), (description, 'وصف الكورس'), (price, 'السعر بعد الخصم بالجنيه (0 للمجاني)')]) Padding(padding: const EdgeInsets.only(bottom: 16), child: TextFormField(controller: f.$1, maxLines: f.$1 == description ? 3 : 1, keyboardType: f.$1 == price ? TextInputType.number : TextInputType.text, validator: (v) => f.$1 == price ? (double.tryParse(v ?? '') == null || !double.parse(v!).isFinite || double.parse(v) < 0 ? 'اكتب سعرًا صحيحًا' : null) : f.$1 != stage && (v?.trim().isEmpty ?? true) ? 'الحقل مطلوب' : null, decoration: InputDecoration(labelText: f.$2, border: const OutlineInputBorder()))),
    TextFormField(controller:originalPrice,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'السعر الأصلي بالجنيه (اختياري بدون خصم)',border:OutlineInputBorder()),validator:(v){if(v==null||v.trim().isEmpty)return null;final n=double.tryParse(v),after=double.tryParse(price.text);return n==null||!n.isFinite||n<0||after==null||n<after?'السعر الأصلي لازم يساوي أو يزيد عن السعر بعد الخصم':null;}),const SizedBox(height:16),
    DropdownButtonFormField<String>(initialValue:publishPlace,isExpanded:true,decoration:InputDecoration(labelText:appState.role==UserRole.admin?'مكان النشر (إجباري)':'مكان النشر (اختياري)',border:const OutlineInputBorder()),items:[if(appState.role==UserRole.admin)const DropdownMenuItem(value:'teacher',child:Text('عند مدرّس')),if(appState.role==UserRole.teacher||appState.role==UserRole.assistant)const DropdownMenuItem(value:'',child:Text('بدون اختيار - كورسات المدرّس')),const DropdownMenuItem(value:'news',child:Text('آخر الأخبار')),const DropdownMenuItem(value:'home',child:Text('الواجهة الخارجية'))],onChanged:(v)=>setState(()=>publishPlace=v),validator:(v)=>appState.role==UserRole.admin&&(v==null||v.isEmpty)?'اختار مكان النشر':null),const SizedBox(height:16),
    const Text('عند مدرّس: في صفحته ودليل الكورسات. آخر الأخبار: منشور يفتح تفاصيل الكورس. الواجهة الخارجية: كارت في الرئيسية ودليل الكورسات. بدون اختيار للمدرّس: صفحته ودليل الكورسات. كل المحتوى مقفول للطالب حتى الكود المحلي.'),
    if (appState.role == UserRole.admin&&publishPlace=='teacher') DropdownButtonFormField<String>(initialValue: teacherId, isExpanded: true, decoration: const InputDecoration(labelText: 'المدرّس', border: OutlineInputBorder()), items: [for (final t in appState.teachers.where((t) => t.published)) DropdownMenuItem(value: t.id, child: Text(t.name))], onChanged: (v) => setState(() => teacherId = v), validator: (v) => v == null ? 'أضف مدرّس واختاره أولًا' : null),
    const SizedBox(height:16),const Text('كورس واحد وسعر واحد؛ العدد التالي للأجزاء داخله'),
    TextFormField(controller:countController,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'عدد أجزاء الكورس (1 إلى20)',border:OutlineInputBorder()),onChanged:(_){final n=int.tryParse(countController.text);if(n!=null&&n>=parts.length&&n<=20)changeCount();}),OutlinedButton(onPressed:changeCount,child:const Text('تطبيق عدد الأجزاء')),
    for(var i=0;i<parts.length;i++)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('الجزء ${i+1}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:20)),TextFormField(controller:parts[i].title,decoration:const InputDecoration(labelText:'عنوان الجزء'),validator:(v)=>(v?.trim().isEmpty??true)?'اكتب عنوان الجزء':null),TextFormField(controller:parts[i].youtube,decoration:const InputDecoration(labelText:'رابط يوتيوب HTTPS'),validator:(v)=>appState.validCourseUrl(v?.trim()??'','youtube')?null:'اكتب رابط فيديو يوتيوب صحيح'),TextFormField(controller:parts[i].pdf,decoration:const InputDecoration(labelText:'رابط ملف PDF من جوجل درايف'),validator:(v)=>appState.validCourseUrl(v?.trim()??'','pdf')?null:'اكتب رابط drive.google.com/file/d/...'),Row(children:[Expanded(child:Text(parts[i].bankExam.isEmpty?'امتحان الجزء من بنك الأسئلة (اختياري)':'الامتحان المربوط: ${parts[i].bankExam}')),TextButton.icon(icon:glassIconOr(Icons.quiz),label:Text(parts[i].bankExam.isEmpty?'عمل امتحان':'تغيير الامتحان'),onPressed:()async{final created=await showBankExamComposer(context);if(created!=null&&mounted){setState(()=>parts[i].bankExam=created);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم الرفع بنجاح: تم إنشاء الامتحان من البنك وربطه بالجزء')));}}),if(parts[i].bankExam.isNotEmpty)IconButton(tooltip:'إزالة الامتحان',icon:const Icon(Icons.close),onPressed:()=>setState(()=>parts[i].bankExam=''))]),
      if(appState.bankQuestions.where((q)=>appState.canManageOwned(q.ownerId)).isNotEmpty)const Text('أسئلة يدوية للجزء من بنك أسئلتك (اختياري)',style:TextStyle(fontWeight:FontWeight.bold)),
      Builder(builder:(ctx){
        final mine=appState.bankQuestions.where((q)=>appState.canManageOwned(q.ownerId)).toList(growable:false);
        if(mine.isEmpty)return const SizedBox.shrink();
        return SizedBox(height:280,child:ListView.builder(itemCount:mine.length,itemBuilder:(ctx,k){
          final q=mine[k];
          return CheckboxListTile(dense:true,title:QuestionText(q.text),value:parts[i].questions.contains(q.id),onChanged:(v)=>setState(()=>v==true?parts[i].questions.add(q.id):parts[i].questions.remove(q.id)));
        }));
      })]))),
    const Text('رابط PDF ليس رفعًا للملف؛ ضيف رابط ملف موجود عندك. الروابط لا تثبت نوع الملف أو صلاحية الوصول. روابط المحتوى لا تظهر للطالب قبل فتح الكورس.'),
    const SizedBox(height: 18), const Text('اربط الدروس المضافة بالكورس', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
    if (appState.lessons.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('أضف الدروس من لوحة التحكم أولًا.')),
    Builder(builder:(ctx){
      final mine=appState.lessons.where((l)=>appState.canManageOwned(l.ownerId)).toList(growable:false);
      if(mine.isEmpty)return const SizedBox.shrink();
      return SizedBox(height:280,child:ListView.builder(itemCount:mine.length,itemBuilder:(ctx,k){
        final l=mine[k];
        return CheckboxListTile(title: Text(l.title), value: selectedLessons.contains(l), onChanged: (v) => setState(() => v == true ? selectedLessons.add(l) : selectedLessons.remove(l)));
      }));
    }),
    if (myCommunities.isNotEmpty) ...[
      const SizedBox(height: 8),
      const Text('إتاحة الكورس داخل مجتمع (اختياري — يصل لأعضائه بدون كود)',
          style: TextStyle(fontWeight: FontWeight.bold)),
      for (final cm in myCommunities)
        CheckboxListTile(
          dense: true,
          title: Text(cm.name),
          value: selectedCommunities.contains(cm.id),
          onChanged: (v) => setState(() => v == true
              ? selectedCommunities.add(cm.id)
              : selectedCommunities.remove(cm.id)),
        ),
    ],
    SwitchListTile(title: const Text('نشر للزوار'), value: published, onChanged: (v) => setState(() => published = v)),
    ])),
    FilledButton.icon(icon: glassIconOr(Icons.save_outlined), label: Text(_saving?'جاري تأكيد الحفظ':_loadingPending?'جاري استعادة المسودة':_checkpointFailed?'تعذر حفظ المسودة محليًا':_pending!=null?'إعادة تأكيد نفس المسودة':'حفظ ونشر الكورس'), onPressed: _saving||_loadingPending||_checkpointFailed?null:() async {
      if(_pending!=null){await _confirmPendingCourse();return;}
      if (!form.currentState!.validate()){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('راجع الحقول المطلوبة والرسائل تحتها، خصوصًا وصف الكورس وعنوان كل جزء والروابط. لم نبدأ الحفظ.')));return;}
      if(int.tryParse(countController.text)!=parts.length){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('طبّق عدد الأجزاء أولًا')));return;}
      if (appState.role == UserRole.teacher || appState.role == UserRole.assistant) teacherId = appState.contentTeacherId() ?? '';
      if(appState.role==UserRole.admin&&publishPlace!='teacher')teacherId='';
      if (teacherId == null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اختار المدرس المرتبط بالكورس أولًا. لم نبدأ الحفظ.')));return;}
      if(parts.any((p)=>p.youtube.text.trim().isEmpty&&p.pdf.text.trim().isEmpty&&p.questions.isEmpty&&p.bankExam.isEmpty)){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أضف فيديو أو PDF أو أسئلة لكل جزء')));return;}
      final courseParts=parts.indexed.map((e){final p=e.$2;return CoursePart(id:'p_${_draftId}_${e.$1}',title:p.title.text.trim(),youtubeUrl:p.youtube.text.trim(),pdfUrl:p.pdf.text.trim(),bankExam:p.bankExam,questions:List.unmodifiable(appState.bankQuestions.where((q)=>p.questions.contains(q.id)&&appState.canManageOwned(q.ownerId)).map((q)=>BankQuestion(id:q.id,ownerId:q.ownerId,text:q.text,options:List.unmodifiable(q.options),correct:q.correct,explanation:q.explanation))));}).toList();
      // ثبات المعرفات: تُولّد مرة واحدة لحظة الحفظ من مواضع الأجزاء النهائية
      // (إضافة/حذف/إعادة ترتيب داخل النموذج تسبق هذه اللحظة)، ومسار الإنشاء فقط —
      // يستحيل تصادمها مع كورس آخر لأن _draftId طابع ميكروثانية فريد لكل نموذج.
      if(({for(final p in courseParts) p.id}).length!=courseParts.length){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر توليد معرفات فريدة للأجزاء. لم نبدأ الحفظ.')));return;}
      if(cover.currentState?.readyToSave(context)==false)return;
      final files = cover.currentState?.files ?? [];
      final newCourseId = _draftId;
      final builtCourse = AcademyCourse(ownerId:appState.contentOwnerId, id: newCourseId, teacherId: teacherId!, title: title.text.trim(), subject: subject.text.trim(), stage: stage.text.trim(), description: description.text.trim(), publishPlace:publishPlace??'',price: double.parse(price.text), originalPrice:originalPrice.text.trim().isEmpty?null:double.parse(originalPrice.text), published: published, coverUrl:files.isEmpty?null:files.first.url, cover: files.isEmpty ? null : files.first.bytes, lessons: selectedLessons.toList(),parts:List.unmodifiable(courseParts));
      if(!appState.canSaveCourse(builtCourse)){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('راجع البيانات ومكان النشر والروابط')));return;}
      final session=AuthEpoch.capture();if(session==null)return;
      final draft=CourseSaveDraft.capture(appState,builtCourse,session.uid,selectedCommunities);
      setState(()=>_saving=true);
      try{await draft.persist();}on CourseOperationLockUnavailable{if(mounted){setState(()=>_saving=false);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('هذا المتصفح لا يدعم تأكيد الحفظ الآمن. لم نبدأ الرفع؛ يمكنك نقل بيانات هذه المسودة الجديدة يدويًا إلى متصفح حديث مدعوم.')));}return;}catch(_){if(mounted)setState(()=>_saving=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر حفظ المسودة محليًا؛ لم نبدأ الرفع.')));return;}
      if(!mounted)return;
      setState((){_saving=false;_pending=draft;});
      if(!session.valid)return;
      await _confirmPendingCourse();
    }),
  ])));
}

final Set<String> _coursePartReadsInFlight = <String>{};
Map<String,dynamic> _coursePartReadPayload(CoursePart p) => {
  'id':p.id,'title':p.title,'youtubeUrl':p.youtubeUrl,'pdfUrl':p.pdfUrl,'bankExam':p.bankExam,
  'questions':[for(final q in p.questions){'id':q.id,'ownerId':q.ownerId,'text':q.text,'options':q.options,'correct':q.correct,'explanation':q.explanation}]
};
Future<void> openReconciledCoursePart(BuildContext context,AcademyCourse course,CoursePart clicked) async {
  if(!appState.canOpenCourse(course)){showCourseActivation(context);return;}
  final session=AuthEpoch.capture(),actor=appState.actorId;
  final key='${session?.uid}:${session?.epoch}:${course.id}:${jsonEncode(_coursePartReadPayload(clicked)..remove('id'))}';
  if(!_coursePartReadsInFlight.add(key))return;
  CoursePart selected=clicked;
  AcademyCourse currentCourse=course;
  bool current()=>context.mounted && appState.actorId==actor && (session==null?AuthEpoch.capture()==null:session.valid);
  try {
    if(session!=null){
      try {
        final result=await WorkCloud.call('courses/parts/reconcile',{'courseId':course.id,'expectedPart':_coursePartReadPayload(clicked)});
        if(!current())return;
        if(result['ok']!=true||result['course'] is! Map||result['partId'] is! String)throw StateError('course-context');
        final raw=(result['course'] as Map).cast<String,dynamic>();
        if(raw['ownerId']!=course.ownerId)throw StateError('course-owner');
        final all=appState.cloudSnapshot()['courses']!;
        all[course.id]=raw;
        appState.displayConfirmedConfig(()=>appState.applyCloudSnapshot({'courses':all}));
        final courses=appState.courses.where((c)=>c.id==course.id).toList();
        if(courses.length!=1||!appState.canOpenCourse(courses.single))return;
        currentCourse=courses.single;
        final parts=currentCourse.parts.where((p)=>p.id==result['partId']).toList();
        if(parts.length!=1||result['partId']==''&&result['enrolled']==true)throw StateError('course-part');
        selected=parts.single;
      } catch (_) {
        if(!current())return;
        // Playback stays available. Never attach uncertain context to old QA/rating.
        selected=CoursePart(title:clicked.title,youtubeUrl:clicked.youtubeUrl,pdfUrl:clicked.pdfUrl,bankExam:clicked.bankExam,questions:clicked.questions);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تأكيد سياق الجزء للأسئلة والتقييم الآن. الفيديو والمحتوى متاحان، وافتح الجزء من جديد لإعادة التحقق.')));
      }
    }
    if(!current()||!appState.canOpenCourse(currentCourse))return;
    await Navigator.push(context,MaterialPageRoute(builder:(_)=>LessonScreen(title:selected.title,lesson:lessonFromCoursePart(currentCourse,selected),courseId:currentCourse.id,courseLessonId:selected.id,fromCoursePart:true,showVideo:selected.youtubeUrl.isNotEmpty,inlineQuestions:selected.questions,inlineExamTitle:'${currentCourse.title} - ${selected.title}')));
  } finally {_coursePartReadsInFlight.remove(key);}
}

/// Cover badge: lesson count, plus total length when the lessons carry minutes (sum of the lesson minutes the teacher entered).
String courseBadgeText(AcademyCourse c) {
  final count = c.parts.length + c.lessons.length;
  final mins = c.lessons.fold<int>(0, (a, l) => a + (l.minutes > 0 ? l.minutes : 0));
  if (mins <= 0) return '$count درس';
  final len = mins >= 60 ? '${(mins / 60).toStringAsFixed(mins % 60 == 0 ? 0 : 1)} ساعة' : '$mins دقيقة';
  return '$count درس · $len';
}
