import 'services/cred_vault.dart';
import 'services/service_failure.dart';
import 'services/kv_prefs.dart';
import 'services/single_device.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/exam_protocol.dart';
import 'services/active_exam.dart';
import 'services/exam_scoring_policy.dart';
import 'services/exam_publication.dart';
import 'services/auth_epoch.dart';
import 'services/offline_cloud_snapshot.dart';
import 'data/tahdir_access.dart';
import 'data/learn_access.dart';
import 'services/certificate_eligibility.dart';
import 'services/live_embed.dart';
import 'data/editable_texts.dart';
import 'data/answer_normalize.dart';
import 'services/remember.dart';
import 'widgets/net_img_stub.dart' if (dart.library.io) 'widgets/net_img_io.dart';
import 'widgets/common.dart';
import 'services/user_prefs.dart';
import 'services/faraon_api.dart';
import 'services/bank_question_origin.dart';
import 'data/offline_answers.dart';
import 'services/faraon_history.dart';
import 'services/faraon_local_images.dart';
import 'services/ad_image_cache.dart';
import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'services/whatsapp_templates.dart';
import 'dart:async';
import 'data/firebase_backend.dart';
import 'services/feed_paging.dart';
import 'data/course_save_confirmation.dart';
import 'services/work_cloud.dart';
import 'services/role_guard.dart';

enum UserRole { none, admin, teacher, assistant, student, parent }

/// درس - نفس شكل مستند Firestore: lessons/{id}
class Lesson {
  final List<PostAttachment> attachments;
  final String id;
  final String ownerId;
  final String title;
  final String chapter;
  final String desc;
  final int minutes;
  final String sourceType; // youtube | drive_video | drive_pdf
  final String link;
  final bool paid;
  final String publishPlace, teacherId;
  final String examName; // اسم الامتحان المربوط من بنك الأسئلة، فاضي = بدون
  const Lesson({
    required this.title,
    this.id = '',
    this.ownerId = '',
    this.chapter = '',
    this.desc = '',
    this.minutes = 0,
    this.sourceType = 'youtube',
    this.link = '',
    this.paid = true,
    this.examName = '',
    this.publishPlace='',this.teacherId='',
    this.attachments = const [],
  });
}

/// كتاب المتجر - نفس شكل مستند Firestore: books/{id}
class Book {
  final List<PostAttachment> attachments;
  final String id;
  final String ownerId;
  final String title;
  final String author;
  final String publishDate;
  final double price;
  final double? oldPrice;
  final int rating;
  final String coverUrl;
  final bool paid;
  final String saleType; // pdf | ship
  final String description;
  final bool demo;
  final String demoPdfAsset;
  const Book({
    required this.title,
    this.id = '',
    this.ownerId = '',
    this.author = '',
    this.publishDate = '',
    required this.price,
    this.oldPrice,
    this.rating = 5,
    this.coverUrl = '',
    this.paid = true,
    this.saleType = 'pdf',
    this.description = '',
    this.demo = false,
    this.demoPdfAsset = '',
    this.attachments = const [],
  });
}

class AttendanceSession {
 final String id,ownerId,title;final DateTime starts,ends;bool _closed=false;bool get closed=>_closed;
 AttendanceSession({required this.id,required this.ownerId,required this.title,required this.starts,required this.ends});
}
class AttendanceRecord {
 final String studentId,studentName,studentUid;final DateTime at;
 AttendanceRecord(this.studentId,this.studentName,this.at,{this.studentUid=''});
}
class CoursePart {
 // id: هوية دائمة تُسند عند حفظ الكورس (p_<courseId>_<i>) أو عبر الترقية الصريحة عند التحميل
 // (lp_<contentKey>[#n]). لا تُعاد كتابتها أبدًا إن كانت موجودة.
 final String id;
 final String title,youtubeUrl,pdfUrl;
 final List<BankQuestion> questions;
 final String bankExam;
 const CoursePart({this.id='',required this.title,this.youtubeUrl='',this.pdfUrl='',this.questions=const[],this.bankExam=''});
}
class AcademyCourse {
  final String id, teacherId, title, subject, stage, description, ownerId;
  final double price;
  final double? originalPrice;
  final String publishPlace;
  final bool published, demo;
  final Uint8List? cover;
  final String? coverUrl;
  final List<Lesson> lessons;
  final List<CoursePart> parts;
  const AcademyCourse({this.ownerId = '', required this.id, required this.teacherId, required this.title, required this.subject, this.stage = '', this.description = '', this.price = 0, this.originalPrice,this.publishPlace='', this.published = true, this.demo = false, this.cover, this.coverUrl, this.lessons = const [], this.parts=const[]});
}

class ContentSale {
  final String kind, itemId, itemTitle, ownerId, studentEmail, code;
  final double price;
  final DateTime time;
  const ContentSale({required this.kind,required this.itemId,required this.itemTitle,required this.ownerId,required this.studentEmail,required this.code,required this.price,required this.time});
}
class LessonRating {
  final String lessonTitle, ownerId, studentEmail;
  // courseId/lessonId: نطاق تقييمات أجزاء الكورس فقط؛ تقييمات الدروس العادية تبقى بلا تغيير.
  final String courseId, lessonId;
  final int stars;
  final DateTime time;
  const LessonRating({required this.lessonTitle,required this.ownerId,required this.studentEmail,this.courseId='',this.lessonId='',required this.stars,required this.time});
}
class LessonQuestion {
  final String id, lessonId, courseId, lessonTitle, ownerId, studentEmail, studentName, text;
  final DateTime time;
  bool answered;
  String answer, answeredBy;
  DateTime? answerTime;
  LessonQuestion({this.id='',this.lessonId='',this.courseId='',required this.lessonTitle,required this.ownerId,required this.studentEmail,required this.studentName,required this.text,required this.time,this.answered=false,this.answer='',this.answeredBy='',this.answerTime});
}
class AcademyTeacher {
  final String id, name, subject, stage, bio, ownerId;
  final String facebook, instagram, tiktok, whatsapp;
  final Uint8List? photo;
  final String? photoUrl;
  final double? rating;
  final int reviewCount;
  final bool published, demo;
  /// لحظة إنشاء الملف معلنة من العميل (microsecondsSinceEpoch بالتوقيت العالمي UTC).
  /// تُكتب مرة واحدة عند الإنشاء الفعلي فقط، ولا تُشتق ولا تُعدّل لاحقًا؛ المستندات
  /// الأقدم من هذه الإضافة تبقى بلا قيمة (تسلسلها الزمني غير معروف).
  final int? createdAt;
  const AcademyTeacher({this.ownerId = '', required this.id, required this.name, required this.subject, this.stage = '', this.bio = '', this.facebook = '', this.instagram = '', this.tiktok = '', this.whatsapp = '', this.photo, this.photoUrl, this.rating, this.reviewCount = 0, this.published = true, this.demo = false, this.createdAt});
}

class Novel extends Book {
  final String genre;
  const Novel({required super.title, super.id, super.author = '', super.attachments = const [], super.price = 0, super.paid = false, super.description = '', super.publishDate = '', super.demo = false, super.demoPdfAsset = '', this.genre = ''});
}

class PostAttachment {
  final String kind; // image, video, pdf, file
  final String name;
  final Uint8List? bytes;
  final String? url; // رابط Cloudinary الدائم بعد الرفع السحابي
  // أبعاد العرض في السلايدر (نسبة العرض × الارتفاع) - يظبطها المدير عند إضافة صور المعرض
  final int? fitW;
  final int? fitH;
  const PostAttachment({required this.kind, required this.name, this.bytes, this.url, this.fitW, this.fitH});
  Map<String,dynamic> toCloud() => {'kind':kind,'name':name,if(url!=null)'url':url,if(fitW!=null)'fitW':fitW,if(fitH!=null)'fitH':fitH};
  static List<PostAttachment> fromCloud(dynamic v) => [for(final a in (v as List? ?? [])) PostAttachment(kind:'${a['kind']??'file'}',name:'${a['name']??''}',url:sameSiteUrl(a['url']),fitW:a['fitW'] is num?(a['fitW'] as num).toInt():int.tryParse('${a['fitW']??''}'),fitH:a['fitH'] is num?(a['fitH'] as num).toInt():int.tryParse('${a['fitH']??''}'))];
  PostAttachment withUrl(String u) => PostAttachment(kind: kind, name: name, bytes: bytes, url: u, fitW: fitW, fitH: fitH);
  PostAttachment withDims(int? w, int? h) => PostAttachment(kind: kind, name: name, bytes: bytes, url: url, fitW: w, fitH: h);
}

class NewsComment {
  final String author;
  final String text;
  final DateTime time;
  const NewsComment(this.author, this.text, this.time);
}

class NewsPost {
  static int _serial = 0;
  final String id;
  final Lesson? linkedLesson;
  final String? linkedCourseId;
  final String? linkedBankExam;
  final bool story;
  final String ownerId;
  final Uint8List? authorPhoto;
  final String author;
  final String roleLabel;
  final DateTime time;
  final String text;
  final List<PostAttachment> attachments;
  final List<String> pollOptions;
  final List<int> pollVotes;
  int? myVote;
  int likes;
  bool liked;
  final List<NewsComment> comments;
  // تفاعلات الستوري: إيموجي -> مجموعة معرّفات المتفاعلين. تُزامَن مباشرة في مستند الخبر.
  final Map<String, Set<String>> reactions;
  // ردود الستوري المرسلة لصاحبها.
  final List<NewsComment> replies;
  NewsPost({
    String? id,
    this.linkedLesson,this.linkedCourseId,this.linkedBankExam,
    this.story = false,
    this.ownerId = '',
    this.authorPhoto,
    required this.author,
    required this.roleLabel,
    required this.time,
    required this.text,
    this.attachments = const [],
    this.pollOptions = const [],
    List<int>? pollVotes,
    this.myVote,
    this.likes = 0,
    this.liked = false,
    List<NewsComment>? comments,
    Map<String, Set<String>>? reactions,
    List<NewsComment>? replies,
  })  : id = id ?? 'post_${DateTime.now().microsecondsSinceEpoch}_${_serial++}', pollVotes = pollVotes ?? List.filled(pollOptions.length, 0),
        comments = comments ?? [],
        reactions = reactions ?? {},
        replies = replies ?? [];

  /// حقول التفاعل فقط (reactions/replies) - تُكتب دمجًا في مستند الخبر مباشرة حتى من غير الطاقم.
  Map<String, dynamic> storyEngagementCloud() => {
    'reactions': {for (final e in reactions.entries) e.key: e.value.toList()},
    'replies': [for (final r in replies) {'author': r.author, 'text': r.text, 'at': r.time.toIso8601String()}],
  };
}

class ChatMessage {
  final String author;
  final String text;
  final DateTime time;
  final bool mine;
  const ChatMessage({required this.author, required this.text, required this.time, this.mine = false});
}

class ChatConversation {
  final String name;
  final String roleLabel;
  final bool online;
  final List<ChatMessage> messages;
  int unread;
  DateTime time;
  ChatConversation({
    required this.name,
    required this.roleLabel,
    required this.time,
    this.online = false,
    List<ChatMessage>? messages,
    this.unread = 0,
  }) : messages = messages ?? [];
  String get lastText => messages.isEmpty ? '' : messages.last.text;
  bool get lastMine => messages.isNotEmpty && messages.last.mine;
}

class AppNotification {
  final String? postId;
  final String? recipientId;
  final String? requestId;
  final bool greeting;
  final String actor;
  final String action;
  final String kind; // comment, react, mention, post
  final DateTime time;
  final String source;
  bool read;
  AppNotification({
    this.postId,
    this.recipientId,
    this.requestId,
    this.greeting=false,
    required this.actor,
    required this.action,
    required this.kind,
    required this.time,
    this.source = '',
    this.read = false,
  });
}

class FaraonModel {
  final String id;
  final String name;
  final String provider;
  final String kind; // text, image, video
  final bool freeTier;
  final String note;
  /// موديل للفريق بس (المدير والمدرسين) - مش بيظهر للطالب ولا لولي الأمر.
  final bool staffOnly;
  /// موديل اتوقف عند المزود - مش بيتعرض في القايمة ولا بيدخل ترتيب الاحتياط.
  final bool retired;
  const FaraonModel({
    required this.id,
    required this.name,
    required this.provider,
    required this.kind,
    required this.freeTier,
    this.note = '',
    this.staffOnly = false,
    this.retired = false,
  });
}

class FaraonMessage {
  final String text;
  final bool mine;
  final DateTime time;
  final Uint8List? image;
  final bool error;
  final bool loading;
  /// نوع التوليد اللي شغال على الرسالة دي (image/search/...) - لعرض تحميل مناسب
  final String? tool;
  List<(String, String)>? sources;
  List<(String, List<String>, int)>? quiz;
  bool grounded;
  // 0=غير منطبق/مش معروف، 1=اتخزنت محلي على الجهاز، 2=التخزين المحلي فشل/مش متاح
  int localImg;
  /// مفتاح التخزين المحلي المحفوظ في السجل — بيتحمل مع الحفظ عشان مصدر الصورة المحلية ميضيعش
  String? localKey;
  String? provider;
  String? model;
  String? requested;
  bool fellBack;
  String? webSearch;
  FaraonMessage(this.text, this.time, {this.mine = false, this.image, this.error = false, this.loading = false, this.tool, this.sources, this.quiz, this.grounded = false, this.localImg = 0, this.localKey, this.provider, this.model, this.requested, this.fellBack = false, this.webSearch});
}

class FaraonChat {
  String title;
  DateTime time;
  String? id;
  bool pinned = false;
  /// نوع التوليد المستخدم في المحادثة (بحث/نصوص/صور/كود...) عشان يترجع معاها
  String? mode;
  /// موديل تنفيذ البحث المختار للمحادثة دي (لو الوضع بحث فرعون) — بيترجع معاها عند الفتح
  String? searchModel;
  /// آخر محاولة حفظ في Firestore فشلت (بيتعرض تحذير للمستخدم بدل البلع الصامت)
  bool saveFailed = false;
  bool savePending = false;
  Future<String?>? saveInflight;
  final List<FaraonMessage> messages;
  FaraonChat(this.title, this.time, {List<FaraonMessage>? messages}) : messages = messages ?? [];
}

class BankExamMeta {
 final String ownerId,teacherId,subject,stage,chapter,kind,destination,creatorName,creatorRole;final int minutes;final DateTime created=DateTime.now();
 BankExamMeta({this.creatorName='',this.creatorRole='',required this.ownerId,required this.teacherId,required this.subject,required this.stage,required this.chapter,required this.kind,required this.destination,required this.minutes});
}
class BankQuestion {
  final String id, text, explanation, chapter, section, lesson, difficulty, ownerId, createdBy;

  /// مكان السؤال: 'bank' = بنك الأسئلة · 'own' = «أسئلتي» · '' = مستند قديم قبل العلامة.
  final String origin;
  final List<String> options;
  final int correct;
  final String type,answer,subject,stage,teacherId;
  final List<String> rightItems;
  const BankQuestion({this.subject='',this.stage='',this.teacherId='',this.type='اختيار من متعدد',this.answer='',this.rightItems=const[],this.ownerId = '',this.createdBy='',this.origin='', required this.id, required this.text, required this.options, required this.correct, this.explanation = '', this.chapter = '', this.section = '', this.lesson = '', this.difficulty = 'متوسط'});
  bool get objective=>type=='اختيار من متعدد'||type=='صح وغلط';
  bool get manual=>const {'مقالي','علّل','عرّف / ما المقصود','صوّب ما تحته خط','قطعة وأسئلة عليها','استخرج','ضع في جملة مفيدة'}.contains(type);
  bool get valid {
   if(text.trim().isEmpty||text.length>5000||!['اختيار من متعدد','صح وغلط','أكمل','إجابة قصيرة','مقالي','توصيل','ترتيب','اكتب المصطلح العلمي','علّل','عرّف / ما المقصود','صوّب ما تحته خط','قطعة وأسئلة عليها','استخرج','ضع في جملة مفيدة'].contains(type))return false;
   if(objective)return options.length>=2&&options.length<=5&&options.every((o)=>o.trim().isNotEmpty)&&correct>=0&&correct<options.length;
   if(type=='توصيل')return options.length>=2&&options.length<=5&&rightItems.length==options.length&&options.every((s)=>s.trim().isNotEmpty)&&rightItems.every((s)=>s.trim().isNotEmpty)&&rightItems.toSet().length==rightItems.length;
   if(type=='ترتيب')return options.length>=2&&options.length<=5&&options.every((s)=>s.trim().isNotEmpty)&&options.toSet().length==options.length;
   return answer.trim().isNotEmpty;
  }
  String get correctAnswer=>objective?options[correct]:type=='توصيل'?List.generate(options.length,(i)=>'${options[i]} ← ${rightItems[i]}').join(' | '):type=='ترتيب'?options.join(' ← '):answer;
  bool checkText(String value)=>!manual&&answerMatches(answer,value);
  /// نسخة بنفس السؤال بعلامة مكان محددة (بتتحدد وقت الإضافة من دور اللي بيضيف).
  BankQuestion withOrigin(String value)=>BankQuestion(subject:subject,stage:stage,teacherId:teacherId,id:id,ownerId:ownerId,createdBy:createdBy,origin:value,text:text,options:options,correct:correct,explanation:explanation,chapter:chapter,section:section,lesson:lesson,difficulty:difficulty,type:type,answer:answer,rightItems:rightItems);
  BankQuestion snapshot()=>BankQuestion(subject:subject,stage:stage,teacherId:teacherId,id:id,ownerId:ownerId,createdBy:createdBy,origin:origin,text:text,options:List.unmodifiable(options),correct:correct,explanation:explanation,chapter:chapter,section:section,lesson:lesson,difficulty:difficulty,type:type,answer:answer,rightItems:List.unmodifiable(rightItems));
}

class SupportReply {
  final String body; final bool fromAdmin; final DateTime createdAt;
  SupportReply(this.body,this.fromAdmin,{DateTime? createdAt}):createdAt=createdAt??DateTime.now();
}
class SupportTicket {
  final String id,reference,subject,body,kind,submitterLabel;
  final bool anonymous;final DateTime createdAt;
  String _status='جديدة';String get status=>_status;
  final List<SupportReply> _replies=[];List<SupportReply> get replies=>List.unmodifiable(_replies);
  SupportTicket({required this.id,required this.reference,required this.subject,required this.body,required this.kind,required this.anonymous,required this.submitterLabel,DateTime? createdAt}):createdAt=createdAt??DateTime.now();
}

class ContestResult {
  final String participantId,name;final int score,total;final List<int> answers;final DateTime submittedAt;
  ContestResult({required this.participantId,required this.name,required this.score,required this.total,required List<int> answers}):answers=List.unmodifiable(answers),submittedAt=DateTime.now();
}
class ContestStanding {
  final String name;final int score,total;
  const ContestStanding(this.name,this.score,this.total);
}
class AcademyContest {
  final String id,title,description,prize;
  final List<BankQuestion> questions;
  String _status='مسودة';String get status=>_status;
  final List<ContestResult> _results=[];
  AcademyContest({required this.id,required this.title,required this.description,required this.prize,required List<BankQuestion> questions}):questions=List.unmodifiable(questions);
}

class InteractiveActivity{
 final String id,ownerId,title,subject,instructions,kind,question;final List<String> options;final int correct;bool _published=false;
 bool get published=>_published;
 InteractiveActivity({required this.id,required this.ownerId,required this.title,required this.subject,required this.instructions,required this.kind,this.question='',List<String> options=const[],this.correct=0}):options=List.unmodifiable(options);
}
class LiveMessage{
 final String id,authorId,name,text;final DateTime at;bool deleted=false;LiveMessage(this.id,this.authorId,this.name,this.text,this.at);
}
class LiveSession{
 final String id,ownerId,title,description,joinUrl;final DateTime startsAt,endsAt;String _status='draft',_replay='',_ownerRole='';bool _chat=true,_announced=false;final List<LiveMessage> _messages=[];
 String get status=>_status;String get replay=>_replay;bool get chatEnabled=>_chat;bool get announced=>_announced;String get ownerRole=>_ownerRole;
 LiveSession({required this.id,required this.ownerId,required this.title,required this.description,required this.joinUrl,required this.startsAt,required this.endsAt});
}
/// عدد المحاولات المسموح بها للعمل المجدول: القيمة الصريحة من السيرفر زي ما
/// هي، وإلا الامتحان الإلكتروني ٣ محاولات (قاعدة محمد) والواجب محاولة واحدة.
int _workMaxAttempts(Map<String, dynamic> v) {
  final n = (_cloudNum(v['maxAttempts']))?.toInt();
  if (n != null) return n;
  return '${v['kind'] ?? 'exam'}' == 'exam' ? 3 : 1;
}
class ScheduledWork {
 final String id,ownerId,title,instructions,kind,createdBy;String bankTitle='',bankDestination='',bankSubject='',bankStage='',audienceMode='',audienceGrade='';final DateTime opensAt,closesAt;final int minutes,maxAttempts;final List<BankQuestion> questions;bool _published=false;List<String> communityIds=const [];
 String scoringPolicy='';String legacyDraftId='';bool publicationConfirmed=true;
 int get scoredTotal=>scoringPolicy==examObjectivePolicy?examObjectiveTotal(questions.map((q)=>q.type).toList()):questions.length;
 bool get published=>_published;
 ScheduledWork({required this.id,required this.ownerId,required this.title,required this.instructions,required this.kind,required this.opensAt,required this.closesAt,required this.minutes,required this.maxAttempts,this.createdBy='',required List<BankQuestion> questions}):questions=List.unmodifiable(questions);
}
class GradingMark{
 final double x,y;final bool correct;const GradingMark(this.x,this.y,this.correct);
}
class WorkAttempt{
 final String id,workId,studentId,name;final DateTime startedAt,deadline;final Map<int,int> _answers={};final Map<int,String> _textAnswers={};DateTime? submittedAt;String text='';Uint8List? image;int exits=0;int? grade;String feedback='';List<GradingMark> _marks=[];Uint8List? _voice;DateTime? gradedAt;
 List<GradingMark> get marks=>List.unmodifiable(_marks);Uint8List? get voice=>_voice==null?null:Uint8List.fromList(_voice!);
 WorkAttempt({required this.id,required this.workId,required this.studentId,required this.name,required this.startedAt,required this.deadline});
 Map<String,dynamic> scoring = {};
 bool scoreFinalFor(ScheduledWork w) => submitted && examFinalScoreValid(workPolicy:w.scoringPolicy,data:scoring,grade:grade,types:w.questions.map((q)=>q.type).toList());
 bool noGradeFor(ScheduledWork w) => submitted && examNoGradeFinal(workPolicy:w.scoringPolicy,data:scoring,types:w.questions.map((q)=>q.type).toList());
 String scoreLabel(ScheduledWork w) => noGradeFor(w) ? 'لا توجد أسئلة موضوعية، فلا درجة لهذا الامتحان' : w.scoringPolicy.isNotEmpty && !scoreFinalFor(w) ? (w.scoringPolicy==examObjectivePolicy ? 'في انتظار التحقق من النتيجة' : 'في انتظار التصحيح') : grade==null ? 'في انتظار التصحيح' : 'النتيجة \u2066$grade\u2069 من \u2066${w.scoredTotal}\u2069';
 bool get submitted=>submittedAt!=null;Map<int,int> get answers=>Map.unmodifiable(_answers);Map<int,String> get textAnswers=>Map.unmodifiable(_textAnswers);
}
class CertificateInfo{
 final String workId,attemptId,title,teacherName;final int score,total,percent;final DateTime at;
 const CertificateInfo({required this.workId,required this.attemptId,required this.title,required this.teacherName,required this.score,required this.total,required this.percent,required this.at});
}
class MistakeEntry{
 final String workId,workTitle,attemptId;final int questionIndex,wrongChoice;final DateTime at;final BankQuestion question;
 const MistakeEntry({required this.workId,required this.workTitle,required this.attemptId,required this.questionIndex,required this.wrongChoice,required this.at,required this.question});
 factory MistakeEntry.fromCloud(Map<String,dynamic> m)=>MistakeEntry(workId:'${m['workId']??''}',workTitle:'${m['title']??''}',attemptId:'',questionIndex:(_cloudNum(m['questionIndex']) ?? 0).toInt(),wrongChoice:(_cloudNum(m['wrongChoice']) ?? 0).toInt(),at:DateTime.tryParse('${m['submittedAt']??''}')??DateTime.fromMillisecondsSinceEpoch(0),question:BankQuestion(id:'',text:'${m['text']??''}',options:[for(final o in (m['options'] as List? ?? const [])) '$o'],correct:(_cloudNum(m['correct']) ?? 0).toInt(),explanation:'${m['explanation']??''}'));
}
class AcademyGreeting {
  final String _recipient,_sender,name,kind,text;final DateTime at;
  String get recipientEmail=>_recipient;
  AcademyGreeting({required String recipient,String sender='admin',required this.name,required this.kind,required this.text,required this.at}):_recipient=recipient,_sender=sender;
}
class GreetingRules {
 final bool birthday,success;final int threshold;final String birthdayText,successText;
 const GreetingRules(this.birthday,this.success,this.threshold,this.birthdayText,this.successText);
}
/// قرار بذرة الإعلانات المدمجة — دالة نقية (مفيش Firebase ومفيش حالة) عشان
/// تتست لوحدها. [current] = اللي وصل من كاش الجهاز أو السيرفر، [bundled] = المدمج.
/// القاعدة: لو فيه إعلان **نشِط** بالفعل سيب الحالي زي ما هو؛ غير كده شيل
/// المنتهي/المقفول واملا من المدمج. (كاش قديم بقايمة غير نشطة كان بيمنع
/// البذرة فالبانر يختفي — ده اللي اتصلح.)
List<PlatformAd> seedBundledAdsWith(List<PlatformAd> current, List<PlatformAd> bundled, {DateTime? at}) {
  if (bundled.isEmpty) return List<PlatformAd>.of(current);
  final now = at ?? DateTime.now();
  bool live(PlatformAd a) => a.enabled && !now.isBefore(a.startsAt) && now.isBefore(a.endsAt);
  if (current.any(live)) return List<PlatformAd>.of(current);
  final out = <PlatformAd>[for (final a in current) if (live(a)) a];
  for (final b in bundled) {
    if (!out.any((a) => a.id == b.id)) out.add(b);
  }
  return out;
}

class PlatformAd {
  final String id,title,client,url,placement;final String? imageUrl;final Uint8List image;final DateTime startsAt,endsAt;final bool enabled;final int? fitW,fitH;
  /// مسار أصل محلى لصورة الإعلان (الإعلانات المدمجة فى الباندل). null = صورة من السحابة.
  final String? assetImage;
  PlatformAd({this.fitW,this.fitH,required this.id,required this.title,required this.client,required this.url,required this.placement,required Uint8List image,this.imageUrl,required this.startsAt,required this.endsAt,this.enabled=true,this.assetImage}):image=Uint8List.fromList(image).asUnmodifiableView();
  /// نفس الإعلان ببايتات صورة محفوظة على الجهاز (من كاش الإعلانات عند الفتح).
  PlatformAd withImage(Uint8List bytes) => PlatformAd(id:id,title:title,client:client,url:url,placement:placement,image:bytes,imageUrl:imageUrl,startsAt:startsAt,endsAt:endsAt,enabled:enabled,fitW:fitW,fitH:fitH,assetImage:assetImage);
}
class LocalCodesFile {
 final String ownerId,title,kind;final List<String> codes;final DateTime created;final DateTime? expiresAt;Uint8List? bytes;
 LocalCodesFile({required this.ownerId,required this.title,required this.kind,required List<String> codes,this.expiresAt}):codes=List.unmodifiable(codes),created=DateTime.now();
 String get filename=>'smartech-codes-${created.microsecondsSinceEpoch}.pdf';
}

/// قراءة متسامحة للأرقام من السحابة: يقبل num أو نصًا رقميًا، ويرجع null عند الفشل
/// بدل كسر فحص الجلسة كله لو وصل حقل رقمي بصيغة غير متوقعة.
num? _cloudNum(dynamic v) { if (v is num) return v; if (v == null) return null; return num.tryParse('$v'.trim()); }
DateTime? _cloudDate(dynamic v) {
  if (v is DateTime) return v;
  if (v is num) {
    final ms = v.abs() > 100000000000 ? v.toInt() : (v * 1000).toInt();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (v is String) return DateTime.tryParse(v);
  if (v != null) {
    // Firestore Timestamp من قناة السحب المباشر (SDK) - بدون استيراد cloud_firestore هنا.
    try { final d = (v as dynamic).toDate(); if (d is DateTime) return d; } catch (_) {}
  }
  return null;
}

class AppState extends ChangeNotifier {
  bool _displayOnlyCloudRefresh = false;
  bool get displayOnlyCloudRefresh => _displayOnlyCloudRefresh;
  void displayConfirmedConfig(void Function() apply) {
    final previous = _displayOnlyCloudRefresh;
    _displayOnlyCloudRefresh = true;
    try { apply(); } finally { _displayOnlyCloudRefresh = previous; }
  }

  Map<String,dynamic> _staffWorkIdentity(ScheduledWork w) => {
    'id':w.id,'ownerId':w.ownerId,'createdBy':w.createdBy,'title':w.title,'instructions':w.instructions,
    'kind':w.kind,'publicationConfirmed':w.publicationConfirmed,'opensAt':w.opensAt.toUtc().toIso8601String(),'closesAt':w.closesAt.toUtc().toIso8601String(),
    'minutes':w.minutes,'maxAttempts':w.maxAttempts,'published':w.published,'scoringPolicy':w.scoringPolicy,
    'legacyDraftId':w.legacyDraftId,'bankTitle':w.bankTitle,'bankDestination':w.bankDestination,
    'bankSubject':w.bankSubject,'bankStage':w.bankStage,'audienceMode':w.audienceMode,
    'audienceGrade':w.audienceGrade,'communityIds':w.communityIds,
    'questions':[for(final q in w.questions){'id':q.id,'ownerId':q.ownerId,'teacherId':q.teacherId,
      'subject':q.subject,'stage':q.stage,'chapter':q.chapter,'section':q.section,'lesson':q.lesson,
      'difficulty':q.difficulty,'type':q.type,'text':q.text,'options':q.options,'correct':q.correct,
      'answer':q.answer,'rightItems':q.rightItems,'explanation':q.explanation}]
  };
  bool sameStaffWork(ScheduledWork a, ScheduledWork b) => exactExamDocument(_staffWorkIdentity(a), _staffWorkIdentity(b));
  bool sameStaffAttempt(WorkAttempt a, WorkAttempt b) => exactExamDocument({
    'id':a.id,'workId':a.workId,'studentId':a.studentId,'name':a.name,
    'startedAt':a.startedAt.toUtc().toIso8601String(),'deadline':a.deadline.toUtc().toIso8601String(),
    'submittedAt':a.submittedAt?.toUtc().toIso8601String(),'answers':a.answers,'textAnswers':a.textAnswers,
    'grade':a.grade,'scoring':a.scoring,'exits':a.exits,'text':a.text,'feedback':a.feedback,
    'gradedAt':a.gradedAt?.toUtc().toIso8601String(),'image':a.image?.toList(),'voice':a.voice?.toList(),
    'marks':[for(final m in a.marks){'x':m.x,'y':m.y,'correct':m.correct}],
  },{
    'id':b.id,'workId':b.workId,'studentId':b.studentId,'name':b.name,
    'startedAt':b.startedAt.toUtc().toIso8601String(),'deadline':b.deadline.toUtc().toIso8601String(),
    'submittedAt':b.submittedAt?.toUtc().toIso8601String(),'answers':b.answers,'textAnswers':b.textAnswers,
    'grade':b.grade,'scoring':b.scoring,'exits':b.exits,'text':b.text,'feedback':b.feedback,
    'gradedAt':b.gradedAt?.toUtc().toIso8601String(),'image':b.image?.toList(),'voice':b.voice?.toList(),
    'marks':[for(final m in b.marks){'x':m.x,'y':m.y,'correct':m.correct}],
  });
  /// Pure display projection for an independently owned staff server read.
  /// Never merges into the private mirror or emits change notifications.
  ({List<ScheduledWork> works, List<WorkAttempt> attempts}) projectStaffResults(
      Map<String, Map<String, dynamic>> workRows,
      Map<String, Map<String, dynamic>> attemptRows) {
    final _scheduledWorks = <ScheduledWork>[];
    final _workAttempts = <WorkAttempt>[];
    final data = {'scheduled_works': workRows, 'work_attempts': attemptRows};
    final sw = data['scheduled_works'];
    if (sw != null) {
      for (final e in sw.entries.where((e)=>e.value['archived']!=true)) {
        final v = e.value;
        final w = ScheduledWork(id: e.key, ownerId: '${v['ownerId'] ?? ''}', createdBy: '${v['createdBy'] ?? ''}', title: '${v['title'] ?? ''}', instructions: '${v['instructions'] ?? ''}', kind: '${v['kind'] ?? 'exam'}', opensAt: _cloudDate(v['opensAt']) ?? DateTime.now(), closesAt: _cloudDate(v['closesAt']) ?? DateTime.now(), minutes: (_cloudNum(v['minutes']))?.toInt() ?? 30, maxAttempts: _workMaxAttempts(v), questions: [for (final q in (v['questions'] as List? ?? [])) BankQuestion(id: '${q['id'] ?? ''}', ownerId: '${q['ownerId'] ?? ''}', teacherId: '${q['teacherId'] ?? ''}', subject: '${q['subject'] ?? ''}', stage: '${q['stage'] ?? ''}', chapter: '${q['chapter'] ?? ''}', section: '${q['section'] ?? ''}', lesson: '${q['lesson'] ?? ''}', difficulty: '${q['difficulty'] ?? 'متوسط'}', type: '${q['type'] ?? 'اختيار من متعدد'}', text: '${q['text'] ?? ''}', options: [for (final o in (q['options'] as List? ?? [])) '$o'], correct: (_cloudNum(q['correct']))?.toInt() ?? 0, answer: '${q['answer'] ?? ''}', rightItems: [for (final r in (q['rightItems'] as List? ?? [])) '$r'], explanation: '${q['explanation'] ?? ''}')]);
        w._published = v['published'] == true;
        w.publicationConfirmed=true;w.legacyDraftId='${v['legacyDraftId']??''}';w.scoringPolicy='${v['scoringPolicy']??''}';
        w.bankTitle=v['bankTitle']??'';w.bankDestination=v['bankDestination']??'';w.bankSubject=v['bankSubject']??'';w.bankStage=v['bankStage']??'';
        w.audienceMode='${v['audienceMode']??''}';w.audienceGrade='${v['audienceGrade']??''}';
        w.communityIds=List.unmodifiable([for(final c in (v['communityIds'] as List? ?? const [])) '$c']);
        _scheduledWorks.add(w);
      }
    }
    final wa = data['work_attempts'];
    if (wa != null) {
      for (final e in wa.entries) {
        final v = e.value;
        final a = WorkAttempt(id: e.key, workId: '${v['workId'] ?? ''}', studentId: '${v['studentId'] ?? ''}', name: '${v['name'] ?? ''}', startedAt: DateTime.tryParse('${v['startedAt'] ?? ''}') ?? DateTime.now(), deadline: DateTime.tryParse('${v['deadline'] ?? ''}') ?? DateTime.now());
        a._answers.addAll({for (final x in (v['answers'] as List? ?? [])) if (x['c'] != null) (x['i'] as num).toInt(): (x['c'] as num).toInt()});
        a._textAnswers.addAll({for (final x in (v['answers'] as List? ?? [])) if (x['t'] != null) (x['i'] as num).toInt(): '${x['t']}'});
        final sub = '${v['submittedAt'] ?? ''}';
        if (sub.isNotEmpty) a.submittedAt = DateTime.tryParse(sub);
        a.text = '${v['text'] ?? ''}';
        a.exits = (_cloudNum(v['exits']))?.toInt() ?? 0;
        a.grade = isExamV2('${v['scoringPolicy']??''}')?strictExamScore(v['grade']):(_cloudNum(v['grade']))?.toInt();a.scoring=examScoringMetadata(v);
        a.feedback = '${v['feedback'] ?? ''}';
        final ga = '${v['gradedAt'] ?? ''}';
        if (ga.isNotEmpty) a.gradedAt = DateTime.tryParse(ga);
        _applyAttemptMedia(a,v);_workAttempts.add(a);
      }
    }
    return (works: List.unmodifiable(_scheduledWorks), attempts: List.unmodifiable(_workAttempts));
  }

  AppState() {
    _configBaseline = _copyConfig(platformConfig());
    // افتراضيات عرض مستقلة وغير قابلة للكتابة: _configBaseline تُحدَّث بقيم
    // محمّلة (خاصة أحيانًا) لحساب التحرير، فلا تصلح أساسًا لإعادة بناء العرض.
    // الافتراضي مش مصدر إعلانات: لو الإعدادات اللي وصلت مفيهاش 'ads' (لقطة ناقصة
    // أو سحب لسه ما وصلش) الإعلانات المحفوظة على الجهاز تفضل معروضة بدل ما تتمسح.
    _displayDefaults = _copyConfig(platformConfig())..remove('ads');
    // إغلاق بوابة المرآة الخاصة متزامنًا عند أي إبطال مصادقة، قبل إشعار الواجهة.
    AuthEpoch.registerInvalidator(_onAuthInvalidatedCloseGate);
  }

  // ===== بوابة عرض المرآة الخاصة (فتح الصفحة الرئيسية أولًا) =====
  /// جيل تسجيل الدخول الحالي. كل محاولة دخول/تسجيل صريحة تبدأ جيلًا جديدًا،
  /// ولو لنفس الحساب، حتى لا تلتزم نتيجة عملية قديمة في الجلسة الجديدة.
  int loginGeneration = 0;
  AuthSession? _gateSession;
  int _gateGeneration = 0;
  String _gateScope = '';
  bool _privateMirrorCurrent = false;

  /// إيصال مالك مسار خاص: جلسة + جيل + نطاق لحظة الإنشاء — يُلتقط دائمًا
  /// مهما كانت البوابة مفتوحة أو مغلقة (لا استدلال توقيتي). المسار يتعافى
  /// فقط إذا طابق إيصاله المالك الحالي عند فتح البوابة؛ إيصال قديم لا
  /// يتجدد أبدًا. التصنيف صريح: الخاص = مغلّف بـ PrivateRouteGuard (يسجّل
  /// نفسه)؛ العام لا يُسجَّل ولا يُطهَّر إطلاقًا.
  final Map<Route<dynamic>, PrivateRouteReceipt> privateRouteOwners = {};
  void registerPrivateRoute(Route<dynamic> r) => privateRouteOwners[r] =
      PrivateRouteReceipt(AuthEpoch.capture(), loginGeneration, loginScopeSignature());
  void unregisterPrivateRoute(Route<dynamic> r) => privateRouteOwners.remove(r);
  static bool _receiptMatches(PrivateRouteReceipt o, int gen, String scope) =>
      o.generation == gen &&
      o.scope == scope &&
      (o.session == null || o.session!.valid);
  /// هل إيصال المسار يطابق المالك الحاكم الحالي؟ (pending قابل للتعافي عند
  /// تحميل مطابق؛ عدم المطابقة = مالك قديم لا يتجدد).
  bool privateRouteOwnerMatches(Route<dynamic> r) {
    final o = privateRouteOwners[r];
    if (o == null) return false;
    return _receiptMatches(o, loginGeneration, loginScopeSignature());
  }
  bool privateRouteStale(Route<dynamic> r) => !privateRouteOwnerMatches(r);
  /// هل المرآة الخاصة مؤكدة للجلسة/الجيل/النطاق الحالي؟ false = إسقاطات عامة فقط.
  /// مشتقة من المالك المخزّن (فشل-إغلاق): أي جلسة/جيل/نطاق لا يطابق = مغلقة.
  bool get privateMirrorCurrent {
    if (!_privateMirrorCurrent) return false;
    if (_gateGeneration != loginGeneration) return false;
    if (_gateScope != loginScopeSignature()) return false;
    final s = _gateSession;
    if (s != null && !s.valid) return false;
    return true;
  }

  /// سبب فشل تحميل المرآة الخاصة القابل للعرض (حالة طرفية صادقة + إعادة محاولة).
  String? _privateMirrorError;
  String? get privateMirrorError => _privateMirrorError;
  void setPrivateMirrorError(String? message) {
    if (_privateMirrorError == message) return;
    _privateMirrorError = message;
    displayConfirmedConfig(notifyListeners);
  }

  /// بصمة نطاق الحساب الحالي (الدور + ربط المساعد) لمفتاح عملية تحميل الدخول.
  String loginScopeSignature() =>
      '${roleToString(role)}|${linkedTeacherEmail.trim().toLowerCase()}';

  /// بدء جيل دخول جديد: يغلق البوابة فورًا وبشكل متزامن قبل أي انتظار أو إشعار.
  int beginLoginGeneration() {
    loginGeneration++;
    _quarantinePrivateMirror();
    return loginGeneration;
  }

  void _onAuthInvalidatedCloseGate() { _quarantinePrivateMirror(); }

  /// إغلاق العرض فقط: لا يمسح أي بيانات إطلاقًا (مسودات الامتحانات والمرايا
  /// والمؤقتات تبقى كما هي)؛ يوقف فقط عرض المرآة الخاصة حتى نجاح تحميل كامل.
  void _quarantinePrivateMirror() {
    _privateMirrorCurrent = false;
    _gateSession = null;
    _gateGeneration = 0;
    _gateScope = '';
    // الإعدادات الخاصة تُسقط من العرض؛ يبقى الإسقاط العام المستقل فقط.
    _privateCfg = null;
    _privateMirrorError = null;
    _rebuildConfig(hardReset: true);
    // إشعار سلبي دائم عند كل إبطال فعلي لمالك المصادقة أو جيل دخول جديد، حتى
    // لو كانت البوابة مغلقة أصلًا: الجيل/الدورة تغيّرا فعلًا فيسقط إعفاء
    // الامتحان وتتغيّر مطابقة الإيصالات، والمراقبون الخاملون (تطهير مكدس
    // Shell والحرّاس) يجب أن يُعاد تقييمهم — إغلاق صامت ثانٍ كان يترك مسار
    // امتحان ساقط الإعفاء مركّبًا بلا تطهير. لا يُعلّم الحالة كمعدّلة ولا
    // يجدول أي دفع سحابي ولا يفتح البوابة ولا يمسح مسودّة.
    displayConfirmedConfig(notifyListeners);
  }

  /// فتح البوابة بعد نجاح تحميل دخول كامل: يقبل فقط إيصالًا يطابق الجلسة
  /// الحية وجيل الدخول الحالي ونطاق الحساب المطبّق فعلًا.
  bool openPrivateMirror(AuthSession session, int generation, String scope) {
    if (!session.valid || generation != loginGeneration) return false;
    if (scope != loginScopeSignature()) return false;
    _gateSession = session;
    _gateGeneration = generation;
    _gateScope = scope;
    _privateMirrorCurrent = true;
    _privateMirrorError = null;
    // الإعدادات الخاصة تدخل العرض الآن فقط، مع الإيصال المؤكد.
    _rebuildConfig(hardReset: true);
    // إشعار سلبي: لا يُعلّم الحالة كمعدّلة ولا يجدول أي دفع سحابي.
    displayConfirmedConfig(notifyListeners);
    return true;
  }

  // وضع «نسخة محفوظة»: التطبيق اتفتح من نسخة محلية لأن الشبكة فشلت. البوابة
  // مفتوحة للعرض والتوليد، والدفع السحابي مقفول أصلًا لأن _readyUid بيتحدد
  // بعد سحب ناجح بس. بيتشال أول ما سحب حقيقي ينجح.
  DateTime? _offlineSnapshotAt;
  DateTime? get offlineSnapshotAt => _offlineSnapshotAt;
  bool get offlineSnapshotMode => _offlineSnapshotAt != null;

  /// يفتح المرآة الخاصة من نسخة محفوظة لنفس صاحب الجلسة/الجيل/النطاق.
  /// مابيمنحش أي امتياز جديد: البيانات اللي اطبقت هي نفس اللي السحب المسموح
  /// للدور ده رجّعه وقت الحفظ.
  bool openPrivateMirrorFromSnapshot(
      AuthSession session, int generation, String scope, DateTime savedAt) {
    if (!session.valid || generation != loginGeneration) return false;
    if (scope != loginScopeSignature()) return false;
    _gateSession = session;
    _gateGeneration = generation;
    _gateScope = scope;
    _privateMirrorCurrent = true;
    _privateMirrorError = null;
    _offlineSnapshotAt = savedAt;
    _rebuildConfig(hardReset: true);
    displayConfirmedConfig(notifyListeners);
    return true;
  }

  /// سحب حقيقي نجح: البيانات بقت حديثة، نطفي وضع النسخة المحفوظة.
  void clearOfflineSnapshotMode() {
    if (_offlineSnapshotAt == null) return;
    _offlineSnapshotAt = null;
    displayConfirmedConfig(notifyListeners);
  }

  /// فتح محلي للدخول المحلي دون اتصال (مصادقة محلية ناجحة بكلمة السر/البصمة):
  /// لا يُمنح أبدًا لدور إداري (لا امتياز إداري من كاش محلي أو سيرفر).
  bool openPrivateMirrorOfflineLocal() {
    if (role == UserRole.admin || role == UserRole.teacher || role == UserRole.assistant) {
      return false;
    }
    _gateSession = null;
    _gateGeneration = loginGeneration;
    _gateScope = loginScopeSignature();
    _privateMirrorCurrent = true;
    _privateMirrorError = null;
    displayConfirmedConfig(notifyListeners);
    return true;
  }

  // عدّاد شاشات الامتحان المفتوحة فعليًا: يعفى مسار نقل الامتحان النشط وحده
  // من إغلاق المسارات الخاصة عند انغلاق البوابة (استثناء المراجع).
  int _examScreensOpen = 0;
  bool get examScreenOpen => _examScreensOpen > 0;
  /// مسار شاشة الامتحان النشطة + مالك المحاولة الأصلي + دورة المصادقة عند
  /// التسجيل: الإعفاء يُقيَّم لحظة قرار الإغلاق لا لحظة فتح الشاشة.
  Route<dynamic>? activeExamRoute;
  WorkAttempt? _activeExamAttempt;
  int _activeExamEpoch = -1;
  PrivateRouteReceipt _examReceipt =
      const PrivateRouteReceipt(null, -1, '');
  void examScreenOpened(ScheduledWork w, WorkAttempt a, int epoch) {
    _examScreensOpen++;
    unawaited(ActiveExamMarker.save(actorId, w.id, a.id));
    _activeExamAttempt = a;
    _activeExamEpoch = epoch;
    // إيصال كامل لحظة التسجيل: لا يُجدَّد لاحقًا ولا يُحيي إيصالًا قديمًا.
    _examReceipt =
        PrivateRouteReceipt(AuthEpoch.capture(), loginGeneration, loginScopeSignature());
  }
  void examScreenClosed() {
    _examScreensOpen = _examScreensOpen > 0 ? _examScreensOpen - 1 : 0;
    if (_examScreensOpen == 0) {
      unawaited(ActiveExamMarker.clear());
      activeExamRoute = null;
      _activeExamAttempt = null;
      _activeExamEpoch = -1;
      _examReceipt = const PrivateRouteReceipt(null, -1, '');
    }
    displayConfirmedConfig(notifyListeners);
  }
  bool get _examReceiptMatches =>
      _receiptMatches(_examReceipt, loginGeneration, loginScopeSignature());

  /// تطهير مالك-واعٍ للمكدس: يزيل كل مسار مسجّل إيصاله لا يطابق المالك
  /// الحالي (مالك قديم لا يتجدد) — عند الحجر أو إعادة الفتح قبل الإطار أو
  /// تبديل A→B→A بنفس الجيل على حد سواء. مسار خاص بإيصال مطابق والبوابة
  /// مغلقة يبقى مقنَّعًا (pending) ويتعافى عند تحميل مطابق. الامتحان المعفى
  /// بنفس الجلسة يبقى؛ امتحان بلا إعفاء وإيصاله غير مطابق يُزال. المسارات
  /// العامة غير مسجّلة أصلًا فلا يطالها التطهير إطلاقًا.
  /// إيصال المالك الحاكم لحظة الالتقاط لأقسام المرآة الخاصة: يُلتقط عند
  /// إنشاء القسم (مغلقًا أو مفتوحًا) ولا يتجدد أبدًا بإعادة فتح البوابة.
  PrivateRouteReceipt currentOwnerReceipt() => PrivateRouteReceipt(
      AuthEpoch.capture(), loginGeneration, loginScopeSignature());

  /// هل إيصال قسم ملتقط سابقًا ما زال يطابق المالك الحاكم الحالي؟
  /// (نفس الجيل والنطاق وجلسة صالحة — ABA بنفس الجيل يبطل الجلسة فيسقط).
  bool ownerReceiptMatches(PrivateRouteReceipt r) =>
      _receiptMatches(r, loginGeneration, loginScopeSignature());

  void purgeStalePrivateRoutes(NavigatorState nav) {
    final scope = loginScopeSignature();
    final gen = loginGeneration;
    final stale = privateRouteOwners.entries
        .where((e) => !_receiptMatches(e.value, gen, scope))
        .map((e) => e.key)
        .toList();
    for (final r in stale) {
      if (identical(r, activeExamRoute) && examRouteExemptionActive) continue;
      if (r.isActive) nav.removeRoute(r);
    }
    // مسار الامتحان قد لا يكون مسجّلًا (ركّب جذرًا في اختبار مثلًا): يُزال
    // متى سقط الإعفاء وكان إيصاله غير مطابق للمالك الحالي — نفس الجيل لا
    // ينجيه إن أُبطلت الجلسة، وانتهاء المهلة بنفس الجلسة يكتمل لأن الإعفاء حي.
    if (examScreenOpen && !examRouteExemptionActive && !_examReceiptMatches) {
      final er = activeExamRoute;
      if (er != null && er.isActive) nav.removeRoute(er);
    }
  }

  /// هل يعفى مسار الامتحان الآن؟ فقط: نفس دورة المصادقة الأصلية (إبطال
  /// المصادقة يسقط الإعفاء فورًا)، المحاولة لهذا الحساب، ولم تُسلَّم بعد.
  /// انقضاء المهلة وحده لا يسقطه: التسليم التلقائي/الإقفال يكتمل بنفس الجلسة.
  bool get examRouteExemptionActive =>
      _examScreensOpen > 0 &&
      activeExamRoute != null &&
      _activeExamAttempt != null &&
      _activeExamEpoch == AuthEpoch.currentEpoch &&
      _examReceiptMatches &&
      _activeExamAttempt!.studentId == actorId &&
      !_activeExamAttempt!.submitted;
  late Map<String, dynamic> _configBaseline;
  late final Map<String, dynamic> _displayDefaults;
  static Map<String, dynamic> _copyConfig(Map<String, dynamic> v) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(v)) as Map);

  /// Only actual local edits are writable. Unloaded/default and stale unrelated
  /// fields must never overwrite settings from another session.
  Map<String, dynamic> pendingConfigPatch() {
    final current = platformConfig();
    return {for (final e in current.entries)
      if (jsonEncode(e.value) != jsonEncode(_configBaseline[e.key]))
        e.key: e.value};
  }
  void acknowledgeConfigPatch(Map<String, dynamic> sent) {
    _configBaseline.addAll(_copyConfig(sent));
  }
  void _rememberLoadedConfig(Map<String, dynamic> loaded) {
    final current = platformConfig();
    for (final key in loaded.keys) {
      if (current.containsKey(key)) _configBaseline[key] = _copyConfig({key: current[key]})[key];
    }
  }

  /// آخر سبب فشل في استعادة الجلسة — يظهر في إعدادات البصمة عشان نعرف أي
  /// بوابة رجعت false على جهاز المستخدم بدل التخمين.
  String sessionRestoreDiag = '';
  /// الجلسة سارية في Firebase بس بروفايل المستخدم مش مقروء (كوتة/نت/مهلة).
  /// «مش قادرين نتحقق» ≠ «زائر»: بنعرض شاشة إعادة محاولة، ومفيش signOut هنا.
  bool profileUnavailable = false;
  String profileUnavailableEmail = '';
  /// سبب فشل قراءة البروفايل (لو معروف) — بيتعرض للتصنيف في شاشات المناهج.
  Object? profileUnavailableError;
  void setProfileUnavailable(String email, [Object? error]) {
    final e = email.trim();
    if (profileUnavailable && profileUnavailableEmail == e) {
      profileUnavailableError = error ?? profileUnavailableError;
      return;
    }
    profileUnavailable = true;
    profileUnavailableEmail = e;
    profileUnavailableError = error;
    notifyListeners();
  }
  void clearProfileUnavailable() {
    if (!profileUnavailable && profileUnavailableEmail.isEmpty) return;
    profileUnavailable = false;
    profileUnavailableEmail = '';
    profileUnavailableError = null;
    notifyListeners();
  }
  String sessionOpenPath = '';
  String pendingGateNotice = '';
  String logoutDiag = '';
  final Stopwatch bootClock = Stopwatch()..start();
  final List<String> bootMarks = [];
  void bootMark(String s) { if (bootMarks.length < 30) bootMarks.add('$s ${bootClock.elapsedMilliseconds}ms'); }
  /// تشخيص قراءة ملف الحساب عند الدخول (منين اتقرأ وهل كان ناقص).
  String profileApplyDiag = '';

  // تحديث تلقائي: نسخة باندل أحدث منشورة على الويب (من version.json)
  String? availableBuildVersion;
  String availableBuildApkUrl = '';
  String? _dismissedBuildVersion;
  bool get showNewVersionBanner =>
      availableBuildVersion != null &&
      availableBuildVersion != _dismissedBuildVersion;
  void setUpdateAvailable(String version, String apkUrl) {
    if (availableBuildVersion == version) return;
    availableBuildVersion = version;
    availableBuildApkUrl = apkUrl;
    notifyListeners();
  }
  void dismissNewVersionBanner() {
    _dismissedBuildVersion = availableBuildVersion;
    // تتخزن على الجهاز: بعد التثبيت/إعادة التشغيل البانر مايرجعش لنفس النسخة.
    final v = availableBuildVersion;
    if (v != null && v.isNotEmpty) {
      unawaited(KvPrefs.getInstance()
          .then((p) => p.setString('dismissed_build_version', v))
          .catchError((_) => false));
    }
    notifyListeners();
  }

  /// يُنادى مرة عند الإقلاع: البانر اللى المستخدم قفله قبل كده يفضل مقفول.
  Future<void> loadDismissedBuildVersion() async {
    try {
      final p = await KvPrefs.getInstance();
      final v = p.getString('dismissed_build_version');
      if (v != null && v.isNotEmpty && _dismissedBuildVersion != v) {
        _dismissedBuildVersion = v;
        notifyListeners();
      }
    } catch (_) {}
  }

  final List<PlatformAd> _ads=[];final Set<String> _adViews={};final Map<String,int> _adImpressions={},_adClicks={};
  List<PlatformAd> get managedAds=>role==UserRole.admin?List.unmodifiable(_ads):const [];
  List<PlatformAd> activeAds(String placement,{DateTime? at}){final now=at??DateTime.now();return List.unmodifiable(_ads.where((a)=>a.enabled && a.placement==placement && !now.isBefore(a.startsAt) && now.isBefore(a.endsAt)));}
  bool canSaveAd(PlatformAd ad){if(role!=UserRole.admin || ad.id.trim().isEmpty || ad.title.trim().isEmpty || ad.client.trim().isEmpty || ad.title.length>100 || ad.client.length>100 || !['banner','between','footer'].contains(ad.placement) || !ad.endsAt.isAfter(ad.startsAt) || (ad.image.isEmpty && ad.imageUrl==null) || ad.image.length>20*1024*1024)return false;
    final u=Uri.tryParse(ad.url);return u!=null&&u.scheme=='https'&&u.host.isNotEmpty&&u.userInfo.isEmpty;
  }
  bool saveAd(PlatformAd ad){if(!canSaveAd(ad))return false;
    final i=_ads.indexWhere((a)=>a.id==ad.id);if(i<0){_ads.add(ad);}else{_ads[i]=ad;}notifyListeners();return true;
  }
  void addFaraonPostNotice(String platform){final pl={'facebook':'فيسبوك','linkedin':'لينكدإن','instagram':'إنستغرام','whatsapp':'واتساب'}[platform]??platform;notifications.insert(0,AppNotification(actor:'فرعون',action:' عمل منشور جديد ($pl) ومحتاج موافقتك على النشر. اضغط عشان تراجعه وتعتمده.',kind:'faraon_post',time:DateTime.now(),source:'فرعون - صفحة النشر',recipientId:actorId.isEmpty?null:actorId));notifyListeners();}
  bool removeAd(String id){if(role!=UserRole.admin)return false;final before=_ads.length;_ads.removeWhere((a)=>a.id==id);if(before==_ads.length)return false;notifyListeners();return true;}
  /// كاش الإعلانات الحقيقية على الجهاز: أول إطار يعرض آخر إعلانات مؤكدة بدل ما
  /// الشريط يفضل فاضي (مفيش صورة بديلة ولا بانر مدمج — قرار محمد 2026-12-15).
  static const adsCacheKey = 'ads_cache_v1';
  Future<void> rememberConfirmedAdsCache(List<dynamic> ads) async {
    try {
      final prefs = await KvPrefs.getInstance();
      await prefs.setString(adsCacheKey, jsonEncode(ads));
    } catch (_) {}
    // صور الإعلانات كمان على تخزين التطبيق: الإعلان يرسم كامل في أول إطار بدون نت.
    unawaited(AdImageCache.save([for (final a in ads) if (a is Map && a['imageUrl'] is String) '${a['imageUrl']}']));
  }
  bool get hasExplicitPublicAds => _publicCfg['ads'] is List;

  /// بذرة الإعلانات المدمجة من الباندل: بتملى القايمة بس لو فاضية، لأن كاش
  /// الجهاز ونسخة السيرفر بيغلبوها. بتتنادى من main قبل أول إطار عشان البانر
  /// يرسم في نفس اللحظة اللي شريط المدرسين بيرسم فيها (صفر قراءة شبكة).
  void seedBundledAds(List<PlatformAd> ads) {
    if (ads.isEmpty) return;
    final next = seedBundledAdsWith(_ads, ads);
    final same = next.length == _ads.length && next.every((a) => _ads.any((b) => b.id == a.id));
    if (same) return;
    _ads..clear()..addAll(next);
    notifyListeners();
  }

  void applyConfirmedAds(List<Map<String, dynamic>> ads) {
    displayConfirmedConfig(() {
      _publicCfg = {..._publicCfg, 'ads': ads};
      if (_privateCfg != null) _privateCfg = {..._privateCfg!, 'ads': ads};
      _applyConfig({'ads': ads}, respectPendingEdits: false);
      notifyListeners();
    });
  }

  /// استرجاع كاش الإعلانات قبل أول إطار: بيرجع false لو مفيش كاش سليم.
  /// أي إعلان بايظ يتخطى لوحده (مش يفرّغ القايمة كلها)، والتاريخ بيقبل نص أو رقم
  /// أو Timestamp، وصور الإعلانات المحفوظة على الجهاز بترجع معاها فتظهر في نفس الإطار.
  Future<bool> hydrateAdsFromCache(String? raw) async {
    if (raw == null || raw.isEmpty || _ads.isNotEmpty) return false;
    final parsed = <PlatformAd>[];
    try {
      final list = jsonDecode(raw);
      if (list is! List || list.isEmpty) return false;
      int? asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
      for (final a in list) {
        if (a is! Map) continue;
        try {
          final starts = _cloudDate(a['startsAt']), ends = _cloudDate(a['endsAt']);
          if (starts == null || ends == null) continue;
          parsed.add(PlatformAd(id:'${a['id'] ?? ''}',title:'${a['title'] ?? ''}',client:'${a['client'] ?? ''}',url:'${a['url'] ?? ''}',placement:'${a['placement'] ?? 'banner'}',imageUrl:sameSiteUrl(a['imageUrl']),image:Uint8List(0),startsAt:starts,endsAt:ends,enabled:a['enabled'] ?? true,fitW:asInt(a['fitW']),fitH:asInt(a['fitH'])));
        } catch (_) {}
      }
    } catch (_) { return false; }
    if (parsed.isEmpty) return false;
    Map<String, Uint8List> images = const <String, Uint8List>{};
    try { images = await AdImageCache.load([for (final a in parsed) a.imageUrl]); } catch (_) {}
    _ads..clear()..addAll([
      for (final a in parsed)
        (a.imageUrl != null && images[a.imageUrl] != null) ? a.withImage(images[a.imageUrl]!) : a,
    ]);
    if (_ads.isEmpty) return false;
    // الكاش مش تعديل محلي: ميترفعش للسيرفر كأنه شغل المدير.
    _rememberLoadedConfig(const <String, dynamic>{'ads': true});
    notifyListeners();
    return true;
  }

  /// رجوع قائمة الإعلانات لحالتها قبل تعديل فشل تأكيده على السيرفر (عشان الشاشة متكدبش).
  void restoreAdsLocally(List<PlatformAd> ads){if(role!=UserRole.admin)return;_ads..clear()..addAll(ads);notifyListeners();}
  bool adIsActive(PlatformAd ad,{DateTime? at})=>activeAds(ad.placement,at:at).any((a)=>identical(a,ad));
  void recordAdImpression(PlatformAd ad){if(!adIsActive(ad))return;final key='${ad.id}:${actorId.isEmpty?'guest':actorId}';if(!_adViews.add(key))return;_adImpressions.update(ad.id,(n)=>n+1,ifAbsent:()=>1);notifyListeners();}
  void recordAdClick(PlatformAd ad){if(!adIsActive(ad))return;_adClicks.update(ad.id,(n)=>n+1,ifAbsent:()=>1);notifyListeners();}
  int adImpressions(String id)=>role==UserRole.admin?(_adImpressions[id]??0):0;
  int adClicks(String id)=>role==UserRole.admin?(_adClicks[id]??0):0;

  int _attendanceSequence=0;
  /// إعدادات الربط بالخدمات (Cloudinary وغيره) - بتتحفظ في config/platform على Firestore وبتتعدل من شاشة الربط للأدمن.
  /// الافتراضيات — لو الوثيقة ناقصة مفتاح، المفتاح يرجع لقيمته الافتراضية بدل ما يفضل فاضي.
  static const Map<String,String> kDefaultServiceConfig={
    'cdnProvider':'Cloudinary',
    'cdnCloudName':'ns8rx3jk',
    'cdnPreset':'Smartech_signed',
    // preset منفصل للملفات raw (PDF) عشان كل نوع يبقى له أنواع مسموحة وحد حجم.
    'cdnPresetRaw':'Smartech_signed_raw',
    // رابط عامل توقيع الرفع. فاضي = رفع غير موقّع (الوضع القديم). أول ما العامل
    // يتنشر ويتجرّب، بنحط رابطه هنا وبعدها بنقفل الـpreset المفتوح.
    'cdnSignEndpoint':'https://smartech-cdn-sign.sukoonproduction3.workers.dev/sign',
    // رابط فرعون الوكيل الذكي — مش سر (الحماية على العامل نفسه: أصل الموقع + حد يومي).
    // الزائر مش بيسحب الإعدادات من السيرفر، فلازم قيمة افتراضية هنا.
    'aiChatEndpoint':'https://smartech-ai-chat.sukoonproduction3.workers.dev/chat',
    // خدمة توليد الامتحانات (العامل smartech-ai-exams): الحماية على العامل نفسه (أصل الموقع + دور مدرّس/مدير + حد يومي).
    'aiExamEndpoint':'https://smartech-ai-exams.sukoonproduction3.workers.dev/exam',
    // مساعد المنصة (شات الطالب من نصوص الكتب): العامل الإنتاجي smartech-ask.
    // ويتغيّر من شاشة ربط الحسابات من غير أي بناء جديد.
    'askEndpoint':'https://smartech-ask.sukoonproduction3.workers.dev/ask',
  };
  final Map<String,String> _serviceConfig=Map<String,String>.of(kDefaultServiceConfig);
  Map<String,String> get serviceConfig=>Map.unmodifiable(_serviceConfig);
  // تعديل نصوص المنصة (المدير فقط): النص الأصلي دايمًا موجود، والتعديل بيتخزن في config/platform.textOverrides
  final Map<String,String> _textOverrides={};
  Map<String,String> get textOverrides=>Map.unmodifiable(_textOverrides);
  String tx(String key,String def){final v=_textOverrides[key];return (v==null||v.trim().isEmpty)?def:v;}
  void setTextOverride(String key,String value){if(role!=UserRole.admin)return;final v=value.trim();String def='';for(final e in kEditableTexts){if(e.$1==key)def=e.$3;}if(v.isEmpty||v==def){_textOverrides.remove(key);}else{_textOverrides[key]=v;}notifyListeners();}
  void resetTextOverride(String key){if(role!=UserRole.admin)return;_textOverrides.remove(key);notifyListeners();}
  // ترتيب وإخفاء أقسام الصفحة الرئيسية (المدير فقط) - الأصل: kHomeSections
  List<String> _homeOrder=[];final Set<String> _homeHidden={};
  List<String> get homeSectionOrder{final known=[for(final e in kHomeSections)e.$1];final o=[for(final i in _homeOrder)if(known.contains(i))i];for(final k in known){if(!o.contains(k))o.add(k);}return o;}
  Set<String> get homeHidden=>Set.unmodifiable(_homeHidden);
  void setHomeLayout(List<String> order,Set<String> hidden){if(role!=UserRole.admin)return;_homeOrder=List.of(order);_homeHidden..clear()..addAll(hidden);notifyListeners();}
  void resetHomeLayout(){if(role!=UserRole.admin)return;_homeOrder=[];_homeHidden.clear();notifyListeners();}
  // الأسئلة الشائعة وصفحات الخصوصية/الشروط (المدير يضيف ويعدل ويحذف) - null = الأصل
  List<Map<String,String>>? _faqs;
  static const List<Map<String,String>> defaultFaqs=[{'q':'إزاي أشتري كورس؟','a':''},{'q':'إزاي بيشتغل كود التفعيل؟','a':''},{'q':'هل أقدر أرجّع فلوسي؟','a':''}];
  List<Map<String,String>> get faqs=>List.unmodifiable(_faqs??defaultFaqs);
  bool get faqsCustom=>_faqs!=null;
  void setFaqs(List<Map<String,String>> v){if(role!=UserRole.admin)return;_faqs=[for(final e in v)if((e['q']??'').trim().isNotEmpty)<String,String>{'q':e['q']!.trim(),'a':(e['a']??'').trim()}];notifyListeners();}
  void resetFaqs(){if(role!=UserRole.admin)return;_faqs=null;notifyListeners();}
  final Map<String,String> _pageTexts={};
  String pageText(String k)=>_pageTexts[k]??'';
  void setPageText(String k,String v){if(role!=UserRole.admin)return;if(v.trim().isEmpty){_pageTexts.remove(k);}else{_pageTexts[k]=v.trim();}notifyListeners();}
  void resetAllTextOverrides(){if(role!=UserRole.admin)return;_textOverrides.clear();notifyListeners();}
  String get cloudinaryCloudName=>_serviceConfig['cdnCloudName']??'';
  String get cloudinaryPreset=>_serviceConfig['cdnPreset']??'';
  String get cloudinarySignEndpoint=>_serviceConfig['cdnSignEndpoint']??'';
  String get cloudinaryPresetRaw=>_serviceConfig['cdnPresetRaw']??'';
  void setServiceConfig(Map<String,String> values){if(role!=UserRole.admin)return;const allowed={'aiExamEndpoint','askEndpoint','aiChatEndpoint','cdnProvider','cdnCloudName','cdnPreset','cdnPresetRaw','cdnSignEndpoint','waNumber','hostUrl','hostBackup','apiKey','authDomain','projectId','storageBucket','messagingSenderId','appId'};_serviceConfig.addAll({for(final e in values.entries)if(allowed.contains(e.key))e.key:e.value});notifyListeners();}
final List<AttendanceSession> _attendanceSessions=[];final Map<String,String> _attendanceTokens={};final Map<String,Map<String,AttendanceRecord>> _attendanceRecords={};
  bool managesAttendance(AttendanceSession s)=>canManageOwned(s.ownerId);
  List<AttendanceSession> get visibleAttendanceSessions=>!privateMirrorCurrent?List.unmodifiable(const <AttendanceSession>[]):List.unmodifiable(_attendanceSessions.where((s)=>managesAttendance(s)||(role==UserRole.student&&_studentsOf(s.ownerId).contains(actorId))));
  Future<bool> createAttendanceOnline(String title,int minutes)async{
    if(!CloudBackend.signedIn)return createAttendanceSession(title,minutes);
    final r=await WorkCloud.call('attendance/create',{'title':title,'minutes':minutes});
    applyAttendanceRemote('${r['id']}',Map<String,dynamic>.from(r['session']));return true;
  }
  void applyAttendanceRemote(String id,Map<String,dynamic> d){
    final s=AttendanceSession(id:id,ownerId:d['ownerId'],title:d['title'],starts:DateTime.parse(d['starts']),ends:DateTime.parse(d['ends'])).._closed=d['closed']==true;
    _attendanceSessions.removeWhere((s)=>s.id==id);_attendanceSessions.insert(0,s);_attendanceTokens[id]=d['token']??'';notifyListeners();
  }
  Future<void> changeAttendanceOnline(AttendanceSession s,bool close)async{
    if(!CloudBackend.signedIn){if(close){closeAttendanceSession(s);}else{rotateAttendanceToken(s);}return;}
    final r=await WorkCloud.call(close?'attendance/close':'attendance/rotate',{'sessionId':s.id});
    // Keep the detail screen's session reference valid.
    s._closed=r['session']['closed']==true;_attendanceTokens[s.id]=r['session']['token']??'';notifyListeners();
  }
  Future<String> markAttendanceOnline(String payload)async{
    if(!CloudBackend.signedIn)return markAttendance(payload);
    final p=payload.trim().split('|');if(p.length!=3||p[0]!='SMARTECH_ATTENDANCE')return 'QR غير صالح.';
    final r=await WorkCloud.call('attendance/mark',{'sessionId':p[1],'token':p[2]});
    final own=await CloudBackend.pullWhere('attendance_records','studentUid',CloudBackend.uid);applyCloudSnapshot({'attendance_records':own});
    return r['duplicate']==true?'حضورك مسجل بالفعل؛ لا يوجد تكرار.':'تم تسجيل حضورك على السيرفر.';
  }
  bool createAttendanceSession(String title,int minutes,{DateTime? now}){if(!canManagePlatform||actorId.isEmpty||title.trim().isEmpty||title.length>120||![15,30,60,120].contains(minutes))return false;final start=now??DateTime.now();final s=AttendanceSession(id:'attendance_${++_attendanceSequence}',ownerId:actorId,title:title.trim(),starts:start,ends:start.add(Duration(minutes:minutes)));_attendanceSessions.insert(0,s);_attendanceTokens[s.id]=_newAttendanceToken();notifyListeners();return true;}
  String _newAttendanceToken()=>List.generate(32,(_)=>Random.secure().nextInt(16).toRadixString(16)).join();
  bool _attendanceOpen(AttendanceSession s,DateTime now)=>!s.closed&&!now.isBefore(s.starts)&&now.isBefore(s.ends);
  String? attendancePayload(AttendanceSession s,{DateTime? now})=>_attendanceSessions.contains(s)&&managesAttendance(s)&&_attendanceOpen(s,now??DateTime.now())?'SMARTECH_ATTENDANCE|${s.id}|${_attendanceTokens[s.id]}':null;
  bool rotateAttendanceToken(AttendanceSession s){if(!_attendanceSessions.contains(s)||!managesAttendance(s)||!_attendanceOpen(s,DateTime.now()))return false;_attendanceTokens[s.id]=_newAttendanceToken();notifyListeners();return true;}
  bool closeAttendanceSession(AttendanceSession s){if(!_attendanceSessions.contains(s)||!managesAttendance(s)||s.closed)return false;s._closed=true;_attendanceTokens.remove(s.id);notifyListeners();return true;}
  AttendanceRecord? myAttendance(AttendanceSession s)=>role==UserRole.student&&visibleAttendanceSessions.contains(s)?(_attendanceRecords[s.id]?[actorId]):null;
  List<AttendanceRecord> attendanceRecords(AttendanceSession s)=>managesAttendance(s)?List.unmodifiable(_attendanceRecords[s.id]?.values??<AttendanceRecord>[]):[];
  /// Local parent view data only. Never deletes server history or staff/student state.
  void clearParentViewCaches() {
    if (role != UserRole.parent) return;
    _remoteGrades.clear();
    _attendanceRecords.clear();
  }
  final List<Map<String,dynamic>> _remoteGrades=[];
  List<Map<String,dynamic>> childGrades(String uid)=>!privateMirrorCurrent?List.unmodifiable(const <Map<String,dynamic>>[]):List.unmodifiable(_remoteGrades.where((g)=>g['studentUid']==uid));
  List<AttendanceRecord> childAttendance(String uid){if(!privateMirrorCurrent||uid.isEmpty)return const<AttendanceRecord>[];return List.unmodifiable([for(final m in _attendanceRecords.values)for(final r in m.values)if(r.studentUid==uid)r]);}
  String markAttendance(String payload,{DateTime? now}){
    const denied='تعذر تسجيل الحضور: QR غير صالح أو منتهي أو الحصة غير مرتبطة بحسابك.';
    if(role!=UserRole.student||actorId.isEmpty||payload.length>300)return denied;final parts=payload.trim().split('|');if(parts.length!=3||parts[0]!='SMARTECH_ATTENDANCE')return denied;
    final s=_attendanceSessions.where((s)=>s.id==parts[1]).firstOrNull;if(s==null||!visibleAttendanceSessions.contains(s)||!_attendanceOpen(s,now??DateTime.now())||_attendanceTokens[s.id]!=parts[2])return denied;
    final records=_attendanceRecords.putIfAbsent(s.id,()=>{});if(records.containsKey(actorId))return 'حضورك مسجّل بالفعل؛ لم تتم إضافة تكرار.';
    records[actorId]=AttendanceRecord(actorId,userName.trim().isEmpty?'طالب':userName,now??DateTime.now());notifyListeners();return 'تم تسجيل حضورك محليًا لهذه الحصة.';
  }
  int _activitySequence=0;final List<InteractiveActivity> _activities=[];
  bool managesActivity(InteractiveActivity a)=>role==UserRole.admin||(role==UserRole.teacher&&actorId.isNotEmpty&&a.ownerId==actorId);
  List<InteractiveActivity> get visibleActivities=>!privateMirrorCurrent?List.unmodifiable(const <InteractiveActivity>[]):List.unmodifiable(_activities.where((a)=>managesActivity(a)||(role==UserRole.student&&a.published&&_studentsOf(a.ownerId).contains(actorId))));
  bool saveActivity({String? id,required String title,required String subject,required String instructions,required String kind,String question='',List<String> options=const[],int correct=0}){
    if(!canManagePlatform||actorId.isEmpty||title.trim().isEmpty||title.length>120||subject.trim().isEmpty||subject.length>80||instructions.length>3000||!['logic','ohm','ph','question'].contains(kind))return false;
    if(kind=='question'&&(question.trim().isEmpty||question.length>1000||options.length<2||options.length>5||options.any((o)=>o.trim().isEmpty||o.length>300)||correct<0||correct>=options.length))return false;
    final old=_activities.where((a)=>a.id==id).firstOrNull;if(id!=null&&(old==null||!managesActivity(old)||old.published))return false;
    final a=InteractiveActivity(id:old?.id??'activity_${++_activitySequence}',ownerId:old?.ownerId??actorId,title:title.trim(),subject:subject.trim(),instructions:instructions.trim(),kind:kind,question:question.trim(),options:options.map((o)=>o.trim()).toList(),correct:correct);if(old!=null)_activities.remove(old);_activities.insert(0,a);notifyListeners();return true;
  }
  bool publishActivity(InteractiveActivity a){if(!_activities.contains(a)||!managesActivity(a)||a.published)return false;a._published=true;notifyListeners();return true;}
  bool deleteActivity(InteractiveActivity a){if(!managesActivity(a)||a.published)return false;final result=_activities.remove(a);if(result)notifyListeners();return result;}
  bool logicResult(String gate,bool a,bool b)=>switch(gate){'AND'=>a&&b,'OR'=>a||b,'XOR'=>a!=b,'NOT'=>!a,_=>false};
  double? ohmCurrent(double voltage,double resistance)=>voltage.isFinite&&resistance.isFinite&&voltage>=0&&resistance>0?voltage/resistance:null;
  String phCategory(double ph)=>!ph.isFinite||ph<0||ph>14?'خارج نطاق المحاكاة':ph<7?'حمضي':ph>7?'قاعدي':'متعادل';
  final List<LiveSession> _liveSessions=[];
  /// معرفات رسائل اللايف المتغيرة محليًا منذ آخر دفع ناجح - الطالب يدفع رسائله الجديدة/المعدلة فقط حتى لا يحاول تعديل رسائل متزامنة (القواعد تمنعه) فتفشل الدفعة كلها.
  final Set<String> _dirtyLiveMessages={};
  bool liveMessageDirty(String id)=>_dirtyLiveMessages.contains(id);
  void markLiveMessagesPushed(Iterable<String> ids){_dirtyLiveMessages.removeAll(ids);}
  bool safeHttps(String value){final u=Uri.tryParse(value);return u!=null&&u.scheme=='https'&&u.host.isNotEmpty&&u.userInfo.isEmpty;}
  bool managesLive(LiveSession s)=>role==UserRole.admin||(role==UserRole.teacher&&actorId.isNotEmpty&&s.ownerId==actorId);
  bool seesLive(LiveSession s)=>managesLive(s)||(role==UserRole.student&&s.status!='draft'&&(s.ownerRole=='admin'||_studentsOf(s.ownerId).contains(actorId)||(accounts[currentEmail]?['teacherEmail']??'')==s.ownerId));
  List<LiveSession> get visibleLiveSessions=>!privateMirrorCurrent?List.unmodifiable(const <LiveSession>[]):List.unmodifiable(_liveSessions.where(seesLive));
  bool saveLiveSession({String? id,required String title,required String description,required String joinUrl,required DateTime starts,required DateTime ends}){
    if(!canManagePlatform||actorId.isEmpty||title.trim().isEmpty||title.length>120||description.length>2000||!safeHttps(joinUrl.trim())||!ends.isAfter(starts))return false;
    final old=_liveSessions.where((s)=>s.id==id).firstOrNull;if(id!=null&&(old==null||!managesLive(old)||old.status!='draft'))return false;
    final session=LiveSession(id:old?.id??'live_${actorId}_${DateTime.now().microsecondsSinceEpoch}',ownerId:old?.ownerId??actorId,title:title.trim(),description:description.trim(),joinUrl:joinUrl.trim(),startsAt:starts,endsAt:ends).._ownerRole=old?.ownerRole??(role==UserRole.admin?'admin':'teacher');if(old!=null)_liveSessions.remove(old);_liveSessions.insert(0,session);notifyListeners();return true;
  }
  bool changeLiveStatus(LiveSession s,String next,{DateTime? at}){if(!_liveSessions.contains(s)||!managesLive(s))return false;final now=at??DateTime.now();final allowed=(s.status=='draft'&&next=='scheduled')||(s.status=='scheduled'&&next=='live'&&!now.isBefore(s.startsAt)&&now.isBefore(s.endsAt))||(s.status=='live'&&next=='ended')||(['draft','scheduled','live'].contains(s.status)&&next=='cancelled');if(!allowed)return false;s._status=next;notifyListeners();return true;}
  bool deleteLiveSession(LiveSession s){if(!managesLive(s)||s.status!='draft')return false;final result=_liveSessions.remove(s);if(result)notifyListeners();return result;}
  bool canJoinLive(LiveSession s,{DateTime? at}){final now=at??DateTime.now();return _liveSessions.contains(s)&&seesLive(s)&&s.status=='live'&&!now.isBefore(s.startsAt)&&now.isBefore(s.endsAt);}
  List<LiveMessage> liveMessages(LiveSession s)=>seesLive(s)?List.unmodifiable(s._messages.where((m)=>!m.deleted)):[];
  bool setLiveChat(LiveSession s,bool enabled){if(!managesLive(s)||s.status!='live')return false;s._chat=enabled;notifyListeners();return true;}
  /// دمج خفيف للايف أثناء الجلسة: يحدث الموجود ويضيف الجديد دون مسح المسودات أو الرسائل المحلية التي لم تُدفع بعد.
  void applyLiveMerge(Map<String,dynamic> sessions,Map<String,dynamic> messages){
    final byId={for(final s in _liveSessions)s.id:s};
    for(final e in sessions.entries){
      final cur=byId[e.key];
      if(cur==null){_liveSessions.add(LiveSession(id:e.key,ownerId:e.value['ownerId']??'',title:e.value['title']??'',description:e.value['description']??'',joinUrl:e.value['joinUrl']??'',startsAt:DateTime.tryParse(e.value['startsAt']??'')??DateTime.now(),endsAt:DateTime.tryParse(e.value['endsAt']??'')??DateTime.now()).._status='${e.value['status']??'draft'}'.._replay='${e.value['replay']??''}'.._chat=e.value['chat']??true.._announced=e.value['announced']??false.._ownerRole='${e.value['ownerRole']??''}');}
      else{cur._status='${e.value['status']??cur.status}';cur._replay='${e.value['replay']??cur.replay}';cur._chat=e.value['chat']??cur._chat;cur._announced=e.value['announced']??cur._announced;cur._ownerRole='${e.value['ownerRole']??cur._ownerRole}';}
    }
    for(final e in messages.entries){
      final sid='${e.value['sessionId']??''}';
      final ses=_liveSessions.where((x)=>x.id==sid).firstOrNull;
      if(ses==null)continue;
      final cur=ses._messages.where((m)=>m.id==e.key).firstOrNull;
      if(cur==null){ses._messages.add(LiveMessage(e.key,'${e.value['authorId']??''}','${e.value['name']??''}','${e.value['text']??''}',DateTime.tryParse('${e.value['at']??''}')??DateTime.now())..deleted=e.value['deleted']??false);ses._messages.sort((a,b)=>a.at.compareTo(b.at));}
      else{cur.deleted=e.value['deleted']??cur.deleted;}
    }
    _liveNotifyOthers();
    notifyListeners();
  }

  bool sendLiveMessage(LiveSession s,String text){if(!canJoinLive(s)||!s.chatEnabled||text.trim().isEmpty||text.length>1000||actorId.isEmpty)return false;final msg=LiveMessage('lm_${actorId}_${DateTime.now().microsecondsSinceEpoch}',actorId,accounts[currentEmail]?['name']??userName,text.trim(),DateTime.now());s._messages.add(msg);_dirtyLiveMessages.add(msg.id);notifyListeners();return true;}
  bool removeLiveMessage(LiveSession s,LiveMessage m){if(!managesLive(s)||!s._messages.contains(m))return false;m.deleted=true;_dirtyLiveMessages.add(m.id);notifyListeners();return true;}
  bool setLiveReplay(LiveSession s,String url){if(!managesLive(s)||s.status!='ended'||!safeHttps(url.trim()))return false;s._replay=url.trim();notifyListeners();return true;}
  final Set<String> _liveNotified={};
  void _liveNotifyOthers(){
    if(role==UserRole.none||actorId.isEmpty)return;
    final now=DateTime.now();
    for(final s in _liveSessions){
      if(managesLive(s)||!seesLive(s)||s.endsAt.isBefore(now.subtract(const Duration(hours:6))))continue;
      final live=s.status=='live';
      if(!live&&!(s.status=='scheduled'&&s.announced))continue;
      final key='${s.id}:${live?'live':'sched'}';
      if(!_liveNotified.add(key))continue;
      notifications.insert(0,AppNotification(actor:'حصة لايف',action:live?' بدأت الآن: ${s.title}':' موعد جديد: ${s.title}',kind:'post',time:now,source:'حصص اللايف',recipientId:actorId));
    }
  }
  bool announceLive(LiveSession s){if(!managesLive(s)||s.status!='scheduled'||s.announced)return false;s._announced=true;addNewsPost(NewsPost(ownerId:s.ownerId,author:userName,roleLabel:roleName,text:'موعد حصة: ${s.title}\n${s.startsAt.year}/${s.startsAt.month}/${s.startsAt.day} ${s.startsAt.hour.toString().padLeft(2,'0')}:${s.startsAt.minute.toString().padLeft(2,'0')}\nشاهد الفيديو من هنا أو من قسم حصص اللايف.',attachments:[if(s.joinUrl.isNotEmpty)PostAttachment(kind:'video',name:s.title,url:s.joinUrl)],time:DateTime.now()));notifyListeners();return true;}

  final List<ScheduledWork> _scheduledWorks=[];final List<WorkAttempt> _workAttempts=[];
  bool canManageWork(ScheduledWork w)=>role==UserRole.admin || (role==UserRole.teacher&&actorId.isNotEmpty&&w.ownerId==actorId);
  Set<String> communityWorkIds={};
  Map<String,Map<String,dynamic>> lessonExamLinks={};
  bool canSeeWork(ScheduledWork w)=>canManageOwned(w.ownerId)||(role==UserRole.student&&w.published&&((w.audienceMode.isEmpty&&_studentsOf(w.ownerId).contains(actorId))||communityWorkIds.contains(w.id)));
  List<ScheduledWork> get visibleWorks=>!privateMirrorCurrent?List.unmodifiable(const <ScheduledWork>[]):List.unmodifiable(_scheduledWorks.where(canSeeWork));
  List<WorkAttempt> attemptsFor(ScheduledWork w)=>!canSeeWork(w)?[]:List.unmodifiable(_workAttempts.where((a)=>a.workId==w.id&&(canManageOwned(w.ownerId)||a.studentId==actorId)));
  List<MistakeEntry> mistakeBank(){final out=<MistakeEntry>[];if(!privateMirrorCurrent||role!=UserRole.student)return List.unmodifiable(out);for(final w in visibleWorks){for(final a in attemptsFor(w)){if(!a.submitted||(isExamV2(w.scoringPolicy)&&!a.scoreFinalFor(w)))continue;for(final e in a.answers.entries){final i=e.key;if(i<0||i>=w.questions.length)continue;final q=w.questions[i];if(!q.objective||e.value==q.correct)continue;out.add(MistakeEntry(workId:w.id,workTitle:w.title,attemptId:a.id,questionIndex:i,wrongChoice:e.value,at:a.submittedAt!,question:q));}}}out.sort((a,b)=>b.at.compareTo(a.at));return List.unmodifiable(out);}
  List<CertificateInfo> myCertificates(){final out=<CertificateInfo>[];if(!privateMirrorCurrent||role!=UserRole.student)return List.unmodifiable(out);for(final w in visibleWorks.where((w)=>w.kind=='exam'&&w.questions.isNotEmpty)){for(final a in attemptsFor(w)){if(!a.submitted||a.grade==null||(isExamV2(w.scoringPolicy)&&!a.scoreFinalFor(w)))continue;final total=w.scoredTotal;if(total<1)continue;final percent=certificateDisplayPercent(a.grade,total);if(!earnsCertificate(a.grade,total))continue;final teacher=teachers.where((t)=>t.ownerId==w.ownerId).firstOrNull;out.add(CertificateInfo(workId:w.id,attemptId:a.id,title:w.title,teacherName:teacher?.name.isNotEmpty==true?teacher!.name:w.ownerId,score:a.grade!,total:total,percent:percent,at:a.submittedAt!));}}out.sort((a,b)=>b.at.compareTo(a.at));return List.unmodifiable(out);}
  Future<List<MistakeEntry>> mistakeBankCloud()async{final r=await WorkCloud.call('mistakes',{});return List.unmodifiable([for(final m in (r['mistakes'] as List? ?? const [])) MistakeEntry.fromCloud((m as Map).cast<String,dynamic>())]);}
  void settleScheduledWork(ScheduledWork w){if(CloudBackend.signedIn||!canSeeWork(w))return;var changed=false;for(final a in attemptsFor(w)){if(w.kind=='exam'&&!a.submitted&&!DateTime.now().isBefore(a.deadline)){_submitWork(w,a,a.deadline);changed=true;}}if(changed)notifyListeners();}
  bool saveScheduledWork({String? id,required String title,required String instructions,required String kind,required DateTime opens,required DateTime closes,required int minutes,required int maxAttempts,required List<String> questionIds,List<String> communityIds=const []}){
    if(!privateMirrorCurrent||!canManagePlatform||actorId.isEmpty||title.trim().isEmpty||title.length>120||instructions.length>3000||!['exam','homework'].contains(kind)||!closes.isAfter(opens)||minutes<1||minutes>240||maxAttempts<1||maxAttempts>3)return false;
    final old=_scheduledWorks.where((w)=>w.id==id).firstOrNull;if(id!=null&&(old==null||!canManageOwned(old.ownerId)||old.published||_workAttempts.any((a)=>a.workId==id)))return false;
    var owner=old?.ownerId??contentOwnerId;if(old==null&&role==UserRole.admin){final owners=bankQuestions.where((q)=>questionIds.contains(q.id)).map((q)=>q.ownerId).toSet();if(owners.length>1)return false;if(owners.length==1)owner=owners.first;}final qs=<BankQuestion>[];
    if(kind=='exam'){if(questionIds.isEmpty||questionIds.toSet().length!=questionIds.length||questionIds.length>100)return false;for(final qid in questionIds){final q=bankQuestions.where((q)=>q.id==qid&&q.ownerId==owner).firstOrNull;if(q==null||!q.valid)return false;qs.add(q.snapshot());}}
    else{if(questionIds.toSet().length!=questionIds.length||questionIds.length>100)return false;for(final qid in questionIds){final q=bankQuestions.where((q)=>q.id==qid&&q.ownerId==owner).firstOrNull;if(q==null||!q.valid)return false;qs.add(q.snapshot());}}
    if(communityIds.length>10||communityIds.any((c)=>c.isEmpty||c.length>100||c.contains('/')))return false;
    final w=ScheduledWork(id:old?.id??'${kind=='exam'?'v2_':''}work_${DateTime.now().microsecondsSinceEpoch}_$owner',ownerId:owner,createdBy:old?.createdBy??actorId,title:title.trim(),instructions:instructions.trim(),kind:kind,opensAt:opens,closesAt:closes,minutes:minutes,maxAttempts:kind=='homework'?1:maxAttempts,questions:qs);w.scoringPolicy=kind=='exam'?(old==null?examPolicyForTypes(qs.map((q)=>q.type)):old.scoringPolicy):'';w.legacyDraftId=old?.legacyDraftId??'';w.communityIds=List.unmodifiable(communityIds);if(old!=null){_frozenExamPublications.remove(isolatedCopyId(old.id));_scheduledWorks.remove(old);}_scheduledWorks.insert(0,w);notifyListeners();return true;
  }
  final Map<String,Map<String,dynamic>> _frozenExamPublications={};String _frozenExamSession='';
  Future<ScheduledWork> publishWorkCloud(ScheduledWork draft) async {
    if(!_scheduledWorks.contains(draft)||!canManageOwned(draft.ownerId))throw StateError('غير مسموح بالنشر');
    if(draft.kind!='exam'){if(!publishWork(draft))throw StateError('تعذر النشر');return draft;}
    if(draft.published&&draft.publicationConfirmed)return draft;
    final session=AuthEpoch.capture();if(session==null)throw StateError('سجل دخولك من جديد');
    final policy=await resolveExamPolicy(draft.questions.map((q)=>q.type));
    await requireExamManualCapability(publishPolicy:policy);session.check(()=>StateError('تغيرت جلسة الدخول'));
    final sessionKey='${session.uid}:${session.epoch}';if(_frozenExamSession!=sessionKey){_frozenExamPublications.clear();_frozenExamSession=sessionKey;}
    final id=isolatedCopyId(draft.id);
    final document=_frozenExamPublications.putIfAbsent(id,(){
      final data=Map<String,dynamic>.from(cloudSnapshot()['scheduled_works']![draft.id]!);
      return {...data,'scoringPolicy':policy,'published':true,if(id!=draft.id)'legacyDraftId':draft.id};
    });
    draft.publicationConfirmed=false;
    await alignStoredExamDraft(id,document);
    session.check(()=>StateError('تغيرت جلسة الدخول'));
    await confirmIsolatedExamPublication(id,document);
    session.check(()=>StateError('تغيرت جلسة الدخول'));
    // The server record, not local intent, supplies the accepted published state.
    final existing=cloudSnapshot()['scheduled_works']??{};
    applyCloudSnapshot({'scheduled_works':{...existing,id:document}});
    final accepted=_scheduledWorks.firstWhere((w)=>w.id==id);
    accepted.publicationConfirmed=true;notifyListeners();return accepted;
  }
  bool publishWork(ScheduledWork w){if(w.kind=='exam')return false;if(!_scheduledWorks.contains(w)||!canManageOwned(w.ownerId)||w.published)return false;w._published=true;notifyListeners();return true;}

  bool deleteWork(ScheduledWork w){if(!canManageWork(w)||w.published||_workAttempts.any((a)=>a.workId==w.id))return false;final ok=_scheduledWorks.remove(w);_frozenExamPublications.remove(w.id);if(ok){notifyListeners();unawaited(CloudBackend.archiveDoc(isolatedExamId(w.id)?isolatedWorkCollection:'scheduled_works', w.id));}return ok;}
  WorkAttempt? beginWork(ScheduledWork w,{DateTime? at}){
    final now=at??DateTime.now();if(isExamV2(w.scoringPolicy)&&!CloudBackend.signedIn)return null;if(role!=UserRole.student||!_scheduledWorks.contains(w)||!canSeeWork(w))return null;
    final prior=attemptsFor(w);final pending=prior.where((a)=>!a.submitted).firstOrNull;if(pending!=null){if(!now.isBefore(pending.deadline)){if(w.kind=='homework')return null;_submitWork(w,pending,now);notifyListeners();}else{return pending;}}
    if(now.isBefore(w.opensAt)||!now.isBefore(w.closesAt)||attemptsFor(w).length>=w.maxAttempts)return null;final durationEnd=now.add(Duration(minutes:w.minutes));final a=WorkAttempt(id:'attempt_${DateTime.now().microsecondsSinceEpoch}_$actorId',workId:w.id,studentId:actorId,name:accounts[currentEmail]?['name']??userName,startedAt:now,deadline:w.kind=='homework'||w.closesAt.isBefore(durationEnd)?w.closesAt:durationEnd);_workAttempts.add(a);notifyListeners();return a;
  }
  WorkAttempt applyServerAttempt(Map<String,dynamic> result,{bool preserveDraft=false}) {
    final v=Map<String,dynamic>.from(result['attempt'] as Map);
    final id='${result['id']}';
    var a=_workAttempts.where((a)=>a.id==id).firstOrNull;
    a ??= WorkAttempt(id:id,workId:v['workId'],studentId:v['studentId'],name:v['name']??'',startedAt:DateTime.parse(v['startedAt']),deadline:DateTime.parse(v['deadline']));
    final draftAnswers=Map<int,int>.from(a._answers),draftText=Map<int,String>.from(a._textAnswers),draftExits=a.exits;
    a._answers..clear()..addAll({for(final x in (v['answers'] as List? ?? [])) if(x['c']!=null) (x['i'] as num).toInt():(x['c'] as num).toInt()});
    a._textAnswers..clear()..addAll({for(final x in (v['answers'] as List? ?? [])) if(x['t']!=null) (x['i'] as num).toInt():'${x['t']}'});
    a.scoring=examScoringMetadata(v);a.submittedAt=DateTime.tryParse(v['submittedAt']??'');a.grade=isExamV2('${v['scoringPolicy']??''}')?strictExamScore(v['grade']):(_cloudNum(v['grade']))?.toInt();a.text=v['text']??'';a.exits=(_cloudNum(v['exits']))?.toInt()??0;a.feedback=v['feedback']??'';
    if(preserveDraft&&!a.submitted){a._answers..clear()..addAll(draftAnswers);a._textAnswers..clear()..addAll(draftText);a.exits=draftExits;}
    _applyAttemptMedia(a,v);if(!_workAttempts.contains(a))_workAttempts.add(a);
    _reconcileFinalExamResults();notifyListeners();return a;
  }
  void _reconcileFinalExamResults(){
    if(role!=UserRole.student)return;
    for(final w in _scheduledWorks.where((w)=>w.kind=='exam'&&isExamV2(w.scoringPolicy))){
      final scored=w.scoredTotal;if(scored<1)continue; /* all-essay v3: honest no-grade, no result/notification */
      for(final a in attemptsFor(w).where((a)=>a.studentId==actorId&&a.scoreFinalFor(w)&&a.grade!=null)){
        recordExamResult(examKey:'scheduled:${w.id}:${a.id}',title:w.title,score:a.grade!,total:scored,ownerId:w.ownerId);
      }
    }
  }
  bool essayApprovalSupported=false;
  Future<Map<String,dynamic>> _examCapabilities() async {
    final session=AuthEpoch.capture();if(session==null)throw StateError('سجل دخولك من جديد');
    final j=await WorkCloud.call('exam-capabilities',{});
    session.check(()=>StateError('تغيرت جلسة الدخول'));
    return j;
  }
  bool _examServiceReady(Map<String,dynamic> j) {
    final fin=j['manualFinalization'];
    return j['protocol']==isolatedExamProtocol&&j['collections'] is Map&&(j['collections'] as Map)['works']==isolatedWorkCollection&&(j['collections'] as Map)['attempts']==isolatedAttemptCollection&&(j['collections'] as Map)['grades']==isolatedGradeCollection&&(j['collections'] as Map)['pointers']=='works_v2'&&(j['collections'] as Map)['lessonPointers']=='lesson_exam_links_v2'&&fin is Map&&j['finalizationImmutable']==true;
  }
  bool _essayPublishReady(Map<String,dynamic> j) =>
      j['protocol']==isolatedExamProtocol&&examManualPublishAdvertised(j['publishPolicies']);
  /// Policy a new exam is published with. Essays count and the teacher approves
  /// the grade once ONLY when the server confirms it finalizes manual attempts.
  /// Otherwise the exam keeps the current objective-only policy and the teacher
  /// is told essays are not counted. Publishing is never blocked.
  Future<String> resolveExamPolicy(Iterable<String> types) async {
    if(!types.any(examManualType)){essayApprovalSupported=false;return examObjectivePolicy;}
    try{essayApprovalSupported=_essayPublishReady(await _examCapabilities());}catch(_){essayApprovalSupported=false;}
    return essayApprovalSupported?examManualPolicy:examObjectivePolicy;
  }
  Future<void> requireExamManualCapability({String publishPolicy = examObjectivePolicy}) async {
    final j=await _examCapabilities();
    if(!_examServiceReady(j))throw StateError('خدمة تصحيح المقالي غير جاهزة. لم يتم النشر أو الاعتماد.');
    if(publishPolicy==examManualPolicy){
      if(!_essayPublishReady(j))throw StateError('السيرفر لا يدعم نشر امتحان بتصحيح المقالي. لم يتم النشر.');
      return;
    }
    if(j['scoringPolicy']!=examObjectivePolicy||(j['manualFinalization'] as Map)[examObjectivePolicy]!=false)throw StateError('خدمة تصحيح المقالي غير جاهزة. لم يتم النشر أو الاعتماد.');
  }
  Future<WorkAttempt> finalizeExamManual(ScheduledWork w,WorkAttempt a,List<Map<String,int>> marks) async {
    if(![UserRole.teacher,UserRole.admin].contains(role)||!canManageOwned(w.ownerId)||w.scoringPolicy!=examManualPolicy||a.scoring['scoringPolicy']!=examManualPolicy||a.scoring['gradingStatus']!='pending_manual'||!a.submitted)throw StateError('غير مسموح باعتماد هذه المحاولة');
    final session=AuthEpoch.capture();
    if(session==null)throw StateError('سجل دخولك من جديد');
    final result=await WorkCloud.call('exam-finalize',{'attemptId':a.id,'expectedRevision':a.scoring['gradingRevision'],'manualMarks':marks});
    session.check(()=>StateError('تغيرت جلسة الدخول'));return applyServerAttempt(result);
  }
  Future<WorkAttempt?> beginWorkCloud(ScheduledWork w) async {
    if(!CloudBackend.signedIn){if(isExamV2(w.scoringPolicy))throw StateError('الامتحان الجديد يحتاج جلسة سيرفر موثقة.');return beginWork(w);}
    return applyServerAttempt(await WorkCloud.call('begin',{if(isExamV2(w.scoringPolicy))'scoringPolicy':w.scoringPolicy,'workId':w.id}));
  }
  Future<bool> submitWorkCloud(ScheduledWork w,WorkAttempt a,{String text='',Uint8List? image}) async {
    if(w.kind=='exam'&&CloudBackend.enabled&&!CloudBackend.signedIn)return false;
    if(!CloudBackend.signedIn){if(isExamV2(w.scoringPolicy))throw StateError('لا توجد نتيجة رسمية دون اتصال موثق.');return submitWork(w,a,text:text,image:image);}
    if(image!=null&&image.length>500*1024)throw StateError('الصورة على السيرفر حتى 500KB.');
    if(w.kind!='exam'){
      applyServerAttempt(await WorkCloud.call('submit',{'workId':w.id,'attemptId':a.id,'answers':_cloudAnswers(w,a),'exits':a.exits,'text':text,'imageB64':image==null?'':base64Encode(image)}));
      return true;
    }
    final session=AuthEpoch.capture();
    if(session==null||!_ownsAttempt(w,a)||a.submitted||_examSubmitOwners.containsKey(a.id))return false;
    final owner=Object();_examSubmitOwners[a.id]=owner;
    final ownerReceipt=currentOwnerReceipt();
    bool current()=>session.valid&&ownerReceiptMatches(ownerReceipt)&&_ownsAttempt(w,a);
    try{
      final done=await _serializeExamTransport(a.id,()async{
        if(!current())throw StateError('تغيرت جلسة المحاولة');
        if(a.submitted)return a;
        final result=await WorkCloud.call('submit',{'workId':w.id,'attemptId':a.id,'answers':_cloudAnswers(w,a),'exits':a.exits,'text':text,'imageB64':image==null?'':base64Encode(image),if(w.scoringPolicy.isNotEmpty)'scoringPolicy':w.scoringPolicy},current:current);
        if(!current())throw StateError('تغيرت جلسة المحاولة');
        return applyServerAttempt(result);
      });
      if(!current())throw StateError('تغيرت جلسة المحاولة');
      if(done.submitted&&(isExamV2(w.scoringPolicy)?done.scoreFinalFor(w):done.grade!=null)&&w.questions.isNotEmpty)recordExamResult(examKey:'scheduled:${w.id}:${done.id}',title:w.title,score:done.grade!,total:w.scoredTotal,ownerId:w.ownerId);
      return done.submitted;
    }finally{if(identical(_examSubmitOwners[a.id],owner))_examSubmitOwners.remove(a.id);}
  }
  final Map<String,Future<void>> _examTransportTails={};
  final Map<String,Object> _examSubmitOwners={};
  final Map<String,int> _examEditRevisions={};
  Future<T> _serializeExamTransport<T>(String id,Future<T> Function() action)async{
    final previous=_examTransportTails[id]??Future<void>.value();
    final done=Completer<void>();_examTransportTails[id]=done.future;
    try{await previous;return await action();}
    finally{done.complete();if(identical(_examTransportTails[id],done.future))_examTransportTails.remove(id);}
  }
  void _examEdited(ScheduledWork w,WorkAttempt a){if(w.kind=='exam')_examEditRevisions[a.id]=(_examEditRevisions[a.id]??0)+1;}
  /// CloudSync passes only identity, never the push snapshot's older answers.
  /// Its original session must still be current, including A -> B -> A.
  Future<bool> saveWorkCloudById(String workId,String attemptId,AuthSession session)async{
    if(!session.valid)return false;
    final w=_scheduledWorks.where((w)=>w.id==workId).firstOrNull;
    final a=_workAttempts.where((a)=>a.id==attemptId&&a.workId==workId).firstOrNull;
    if(w==null||a==null||!_ownsAttempt(w,a))return false;
    if(a.submitted)return true;
    if(w.kind=='exam'&&_examSubmitOwners.containsKey(a.id))return true;
    return saveWorkCloud(w,a,expectedSession:session);
  }
  bool _ownsAttempt(ScheduledWork w,WorkAttempt a)=>role==UserRole.student&&a.studentId==actorId&&a.workId==w.id&&_workAttempts.contains(a)&&canSeeWork(w)&&(!(w.kind=='exam'&&identical(a,_activeExamAttempt))||_examReceiptMatches);
  bool answerWork(ScheduledWork w,WorkAttempt a,int index,int choice,{DateTime? at}){final now=at??DateTime.now();if(!_ownsAttempt(w,a)||a.submitted||_examSubmitOwners.containsKey(a.id)||!now.isBefore(a.deadline)||index<0||index>=w.questions.length||choice<0||choice>=w.questions[index].options.length)return false;a._answers[index]=choice;_examEdited(w,a);notifyListeners();return true;}
  ScheduledWork _blankWork(String id)=>ScheduledWork(id:id,ownerId:'',title:'',instructions:'',kind:'homework',opensAt:DateTime.fromMillisecondsSinceEpoch(0),closesAt:DateTime.fromMillisecondsSinceEpoch(0),minutes:1,maxAttempts:1,questions:const[]);
  List<Map<String,dynamic>> _cloudAnswers(ScheduledWork w,WorkAttempt a)=>[for(var i=0;i<w.questions.length;i++) if(w.questions[i].objective?a._answers.containsKey(i):(a._textAnswers[i]??'').trim().isNotEmpty) w.questions[i].objective?{'i':i,'c':a._answers[i]}:{'i':i,'t':a._textAnswers[i]!.trim()}];
  /// إجابة نصية لسؤال غير موضوعي (مقالي/أكمل/إجابة قصيرة...) داخل واجب مجدول.
  bool answerWorkText(ScheduledWork w,WorkAttempt a,int index,String text,{DateTime? at}){final now=at??DateTime.now();if(!_ownsAttempt(w,a)||a.submitted||_examSubmitOwners.containsKey(a.id)||!now.isBefore(a.deadline)||index<0||index>=w.questions.length||w.questions[index].objective||text.length>examAnswerTextLimit)return false;final t=text.trim();if(t.isEmpty)a._textAnswers.remove(index);else a._textAnswers[index]=t;_examEdited(w,a);notifyListeners();return true;}
  /// حفظ مسودة إجابات الواجب على السيرفر (أسئلة موضوعية ونصية).
  Future<bool> saveWorkCloud(ScheduledWork w,WorkAttempt a,{AuthSession? expectedSession}) async {
    if(w.kind!='exam'){
      if(expectedSession!=null&&!expectedSession.valid)return false;
      if(!CloudBackend.signedIn)return true;
      try{applyServerAttempt(await WorkCloud.call('save',{'workId':w.id,'attemptId':a.id,'answers':_cloudAnswers(w,a),'exits':a.exits},current:expectedSession==null?null:()=>expectedSession.valid));return true;}catch(_){return false;}
    }
    final session=expectedSession??AuthEpoch.capture();
    if(!CloudBackend.signedIn||session==null||!session.valid||!_ownsAttempt(w,a)||a.submitted||_examSubmitOwners.containsKey(a.id))return false;
    final ownerReceipt=currentOwnerReceipt();
    bool current()=>session.valid&&ownerReceiptMatches(ownerReceipt)&&_ownsAttempt(w,a);
    try{return await _serializeExamTransport(a.id,()async{
      if(!current()||a.submitted)return false;
      final sentRevision=_examEditRevisions[a.id]??0;
      final result=await WorkCloud.call('save',{'workId':w.id,'attemptId':a.id,'answers':_cloudAnswers(w,a),'exits':a.exits},current:current);
      if(!current())return false;
      // Restore a newer draft before notifying any UI or snapshot listeners.
      applyServerAttempt(result,preserveDraft:(_examEditRevisions[a.id]??0)!=sentRevision);
      return true;
    });}catch(_){return false;}
  }
  void recordWorkExit(ScheduledWork w,WorkAttempt a){if(!_ownsAttempt(w,a)||a.submitted)return;a.exits++;_examEdited(w,a);notifyListeners();}
  /// هل إجابة الطالب على سؤال عمل مجدول صحيحة؟ (موضوعي/نصي/توصيل/ترتيب؛ المقالي يُصحح يدويًا)
  bool workAnswerCorrect(ScheduledWork w,WorkAttempt a,int i){
    if(i<0||i>=w.questions.length)return false;
    final q=w.questions[i];
    if(q.objective)return a._answers[i]==q.correct;
    if(isExamV2(w.scoringPolicy)){if(examManualType(q.type)){if(w.scoringPolicy==examObjectivePolicy)return false;final marks=a.scoring['manualMarks'];return a.scoreFinalFor(w)&&marks is List&&marks.whereType<Map>().any((m)=>m['i']==i&&m['score']==1);}}else if(q.manual)return false;
    if(q.type=='توصيل'||q.type=='ترتيب'){
      final t=a._textAnswers[i];if(t==null)return false;
      final p=t.split(',').map((s)=>int.tryParse(s.trim())??-1).toList();
      return p.length==q.options.length&&p.indexed.every((e)=>e.$2==e.$1);
    }
    if(isExamV2(w.scoringPolicy)){return answerMatches(q.answer,a._textAnswers[i]??'');}
    return q.checkText(a._textAnswers[i]??'');
  }
  bool workAttemptAnswered(ScheduledWork w,WorkAttempt a,int i){
    if(a._answers[i]!=null)return true;
    final t=a._textAnswers[i];
    return t!=null&&t.trim().isNotEmpty;
  }
  void _submitWork(ScheduledWork w,WorkAttempt a,DateTime now){if(isExamV2(w.scoringPolicy))return;a.submittedAt=now;if(w.kind=='exam'){a.grade=[for(var i=0;i<w.questions.length;i++) workAnswerCorrect(w,a,i)].where((ok)=>ok).length;recordExamResult(examKey:'scheduled:${w.id}:${a.id}',title:w.title,score:a.grade!,total:w.questions.length,ownerId:w.ownerId);}}
  bool submitWork(ScheduledWork w,WorkAttempt a,{String text='',Uint8List? image,DateTime? at}){if(isExamV2(w.scoringPolicy))return false;final now=at??DateTime.now();if(!_ownsAttempt(w,a)||a.submitted)return false;if(w.kind=='homework'){if(!now.isBefore(a.deadline)||text.length>5000||(text.trim().isEmpty&&image==null&&a._answers.isEmpty&&a._textAnswers.isEmpty)||(image!=null&&(image.isEmpty||image.length>5*1024*1024)))return false;a.text=text.trim();a.image=image==null?null:Uint8List.fromList(image);} _submitWork(w,a,now);notifyListeners();return true;}
  List<({String workTitle,BankQuestion question,int wrong,int total})> weaknessQuestions(){
    final out=<({String workTitle,BankQuestion question,int wrong,int total})>[];
    for(final w in visibleWorks.where((w)=>w.kind=='exam'&&canManageOwned(w.ownerId))){
      final subs=attemptsFor(w).where((a)=>a.submitted&&(!isExamV2(w.scoringPolicy)||a.scoreFinalFor(w))).toList();
      for(var i=0;i<w.questions.length;i++){
        if(isExamV2(w.scoringPolicy)?examManualType(w.questions[i].type):w.questions[i].manual)continue;
        var wrong=0;for(final a in subs){if(!workAnswerCorrect(w,a,i))wrong++;}
        if(subs.isNotEmpty)out.add((workTitle:w.title,question:w.questions[i],wrong:wrong,total:subs.length));
      }
    }
    out.sort((a,b)=>b.wrong.compareTo(a.wrong));
    return out;
  }
  List<({String studentId,String name,int attempts,int wrong,int total})> weaknessByStudent(){
    final map=<String,({String studentId,String name,int attempts,int wrong,int total})>{};
    for(final w in visibleWorks.where((w)=>w.kind=='exam'&&canManageOwned(w.ownerId))){
      for(final a in attemptsFor(w).where((a)=>a.submitted&&(!isExamV2(w.scoringPolicy)||a.scoreFinalFor(w)))){
        var wrong=0;for(var i=0;i<w.questions.length;i++){if(isExamV2(w.scoringPolicy)){if(!(w.scoringPolicy==examObjectivePolicy&&examManualType(w.questions[i].type))&&!workAnswerCorrect(w,a,i))wrong++;}else{final chosen=a.answers[i];if(chosen==null||chosen!=w.questions[i].correct)wrong++;}}
        final e=map[a.studentId];
        map[a.studentId]=(studentId:a.studentId,name:a.name,attempts:(e?.attempts??0)+1,wrong:(e?.wrong??0)+wrong,total:(e?.total??0)+w.scoredTotal);
      }
    }
    final out=map.values.toList()..sort((a,b)=>b.wrong.compareTo(a.wrong));
    return out;
  }
  List<(ScheduledWork,WorkAttempt)> get gradingQueue=>[for(final w in visibleWorks.where((w)=>w.kind=='homework'&&canManageWork(w)))for(final a in attemptsFor(w).where((a)=>a.submitted))(w,a)];
  Future<bool> saveHomeworkGradeCloud(ScheduledWork w,WorkAttempt a,{required int score,required String feedback,required List<GradingMark> marks,Uint8List? voice})async{
    if(!CloudBackend.signedIn)return saveHomeworkGrade(w,a,score:score,feedback:feedback,marks:marks,voice:voice);
    if(score<0||score>100||feedback.length>3000||voice!=null&&(!validWave(voice)||voice.length>150*1024))return false;
    applyServerAttempt(await WorkCloud.call('grade',{'attemptId':a.id,'grade':score,'feedback':feedback,'marks':[for(final m in marks){'x':m.x,'y':m.y,'correct':m.correct}],'voiceB64':voice==null?'':base64Encode(voice)}));return true;
  }
  void _applyAttemptMedia(WorkAttempt a,Map<String,dynamic> v){
    a.image=(v['imageB64']??'').isEmpty?null:base64Decode(v['imageB64']);
    a._voice=(v['voiceB64']??'').isEmpty?null:base64Decode(v['voiceB64']);
    a._marks=[for(final m in (v['marks'] as List? ?? []))GradingMark((m['x'] as num).toDouble(),(m['y'] as num).toDouble(),m['correct']==true)];
    a.gradedAt=DateTime.tryParse(v['gradedAt']??'');
  }
  bool saveHomeworkGrade(ScheduledWork w,WorkAttempt a,{required int score,required String feedback,required List<GradingMark> marks,Uint8List? voice}){
    if(!canManageWork(w)||!_scheduledWorks.contains(w)||w.kind!='homework'||!_workAttempts.contains(a)||a.workId!=w.id||!a.submitted||score<0||score>100||feedback.length>3000||marks.length>200||marks.any((m)=>!m.x.isFinite||!m.y.isFinite||m.x<0||m.x>1||m.y<0||m.y>1)||(marks.isNotEmpty&&a.image==null)||(voice!=null&&!validWave(voice)))return false;
    a.grade=score;a.feedback=feedback.trim();a._marks=List.of(marks);a._voice=voice==null?null:Uint8List.fromList(voice);a.gradedAt=DateTime.now();notifyListeners();return true;
  }
  bool validWave(Uint8List data){
    if(data.length<44||data.length>5*1024*1024)return false;
    final header=ByteData.sublistView(data);String tag(int offset)=>String.fromCharCodes(data.sublist(offset,offset+4));
    if(tag(0)!='RIFF'||tag(8)!='WAVE'||header.getUint32(4,Endian.little)+8!=data.length)return false;
    var pos=12,format=false,content=false;
    while(pos+8<=data.length){final size=header.getUint32(pos+4,Endian.little),end=pos+8+size;if(end>data.length)return false;
      if(tag(pos)=='fmt '){if(size<16)return false;final code=header.getUint16(pos+8,Endian.little),channels=header.getUint16(pos+10,Endian.little),sampleRate=header.getUint32(pos+12,Endian.little);if(![1,3].contains(code)||channels<1||channels>2||sampleRate<8000||sampleRate>192000)return false;format=true;}
      if(tag(pos)=='data'){if(size==0)return false;content=true;}
      pos=end+(size%2);
    }
    return format&&content&&pos==data.length;
  }

  final Map<String,GreetingRules> _teacherGreetingRules={};
  GreetingRules? get _ownGreetingRules=>role==UserRole.teacher?_teacherGreetingRules[actorId]:null;
  final List<({String id,String ownerId,String name,String language,String code,DateTime at})> _codeSnippets=[];
  int _snippetSequence=0;
  List<({String id,String ownerId,String name,String language,String code,DateTime at})> get myCodeSnippets=>List.unmodifiable(_codeSnippets.where((s)=>s.ownerId==actorId));
  bool saveCodeSnippet(String name,String language,String code){
    final n=name.trim();
    if(actorId.isEmpty||n.isEmpty||n.length>80||code.trim().isEmpty||code.length>100*1024)return false;
    if(myCodeSnippets.length>=50)return false;
    _codeSnippets.insert(0,(id:'snippet_${++_snippetSequence}',ownerId:actorId,name:n,language:language,code:code,at:DateTime.now()));
    notifyListeners();return true;
  }
  bool deleteCodeSnippet(({String id,String ownerId,String name,String language,String code,DateTime at}) s){
    if(s.ownerId!=actorId)return false;
    final ok=_codeSnippets.remove(s);if(ok)notifyListeners();return ok;
  }

  /// أرقام واتساب الطالب وولي الأمر - للمدير والمدرّس صاحب الطالب فقط.
  String studentPhoneOf(String email)=>accounts[email]?['phone']?.trim()??'';
  String parentPhoneOf(String email)=>accounts[email]?['parentPhone']?.trim()??'';
  bool saveStudentPhones(String email,String studentPhone,String parentPhone){
    final e=email.trim().toLowerCase();
    if(!canViewStudentRecord(e))return false;
    final sp=studentPhone.trim(),pp=parentPhone.trim();
    if(sp.isNotEmpty&&!egyptianMobileOk(sp))return false;
    if(pp.isNotEmpty&&!egyptianMobileOk(pp))return false;
    final profile={...?accounts[e]};
    if(sp.isEmpty)profile.remove('phone');else profile['phone']=sp;
    if(pp.isEmpty)profile.remove('parentPhone');else profile['parentPhone']=pp;
    accounts[e]=profile;notifyListeners();return true;
  }

  /// ===== المزامنة السحابية (Firestore) =====
  /// الجزء العام من إعدادات الواجهة (بدون مفاتيح الخدمات): يُنشر في config_public/home ليشاهده الزائر.
  Map<String, dynamic> _branding = {};
  Map<String, dynamic> get branding => Map.unmodifiable(_branding);
  void applyBranding(Map<String,dynamic> value) { _branding=Map.of(value); _platformLogoUrl=value['logoUrl'] as String?; notifyListeners(); }
  Map<String, dynamic> publicHomeConfig() => {
    'branding': Map<String,dynamic>.of(_branding),
    'platformLogoUrl': _platformLogoUrl,
    'homeImages': [for (final a in homeImages) a.toCloud()],
    'galleryImages': [for (final a in galleryImages) a.toCloud()],
    'partnerLogos': [for (final a in partnerLogos) a.toCloud()],
    'ads': [for (final a in _ads) {'id': a.id, 'title': a.title, 'client': a.client, 'url': a.url, 'placement': a.placement, 'imageUrl': a.imageUrl, 'startsAt': a.startsAt.toIso8601String(), 'endsAt': a.endsAt.toIso8601String(), 'enabled': a.enabled,if(a.fitW!=null)'fitW':a.fitW,if(a.fitH!=null)'fitH':a.fitH}],
    'textOverrides': Map<String, String>.of(_textOverrides),
    'homeLayout': {'order': _homeOrder, 'hidden': _homeHidden.toList()},
    'faqs': _faqs == null ? null : [for (final f in _faqs!) Map<String, String>.of(f)],
    'pageTexts': Map<String, String>.of(_pageTexts),
  };


  /// الإعلانات بصيغة كلاود — تُستخدم فى اللقطة المحلية عشان تفضل معروفة بدون نت.
  List<Map<String, dynamic>> adsCloud([Iterable<PlatformAd>? ads]) => [
        for (final a in ads ?? _ads)
          {
            'id': a.id,
            'title': a.title,
            'client': a.client,
            'url': a.url,
            'placement': a.placement,
            'imageUrl': a.imageUrl,
            'startsAt': a.startsAt.toIso8601String(),
            'endsAt': a.endsAt.toIso8601String(),
            'enabled': a.enabled,
            if (a.fitW != null) 'fitW': a.fitW,
            if (a.fitH != null) 'fitH': a.fitH,
          }
      ];
  Map<String, dynamic> platformConfig() => {'branding': Map<String,dynamic>.of(_branding), 'platformLogoUrl':_platformLogoUrl, 'homeImages':[for(final a in homeImages) a.toCloud()], 'galleryImages':[for(final a in galleryImages) a.toCloud()], 'partnerLogos':[for(final a in partnerLogos) a.toCloud()], 'ads':[for(final a in _ads) {'id':a.id,'title':a.title,'client':a.client,'url':a.url,'placement':a.placement,'imageUrl':a.imageUrl,'startsAt':a.startsAt.toIso8601String(),'endsAt':a.endsAt.toIso8601String(),'enabled':a.enabled,if(a.fitW!=null)'fitW':a.fitW,if(a.fitH!=null)'fitH':a.fitH}], 'serviceConfig': Map<String, String>.of(_serviceConfig), 'textOverrides': Map<String, String>.of(_textOverrides), 'homeLayout': {'order': _homeOrder, 'hidden': _homeHidden.toList()}, 'faqs': _faqs == null ? null : [for (final f in _faqs!) Map<String, String>.of(f)], 'pageTexts': Map<String, String>.of(_pageTexts), 'birthdayGreetings': _birthdayGreetings, 'successGreetings': _successGreetings, 'successThreshold': _successThreshold, 'birthdayTemplate': _birthdayTemplate, 'successTemplate': _successTemplate, 'whatsAppTemplates': Map<String, String>.of(_whatsAppTemplates)};

  /// تطبيق إعدادات الواجهة العامة (config_public/home) - متاح للزائر وكل الأدوار. لا يلمس serviceConfig.
  /// هل وصلت أول إعدادات واجهة عامة (config_public/home) بنجاح منذ تشغيل التطبيق؟
  /// قبلها تعرض الأقسام المعتمدة عليها مؤشر تحميل صادقًا بدل محتوى تجريبي يوحي بأنه محتوى المنصة الفعلي.
  bool homeConfigLoaded = false;
  /// فشل تحميل أول إعدادات واجهة. لا تُضبط بعد أي تحميل ناجح: المحتوى المؤكد الأخير يبقى ظاهرًا أثناء التحديثات.
  bool homeConfigLoadFailed = false;
  /// نوع فشل تحميل الواجهة: «مفيش نت» و«الخدمة مشغولة» مش نفس الرسالة.
  ServiceFailureKind homeConfigFailureKind = ServiceFailureKind.none;
  /// فشلت قراءة config_public/home قبل أول تحميل ناجح (تُستدعى من CloudSync.pullPublic).
  void markPublicHomeConfigFailed([ServiceFailureKind kind = ServiceFailureKind.other]) {
    if (homeConfigLoaded) return;
    final changed = !homeConfigLoadFailed || homeConfigFailureKind != kind;
    homeConfigLoadFailed = true;
    homeConfigFailureKind = kind;
    if (changed) notifyListeners();
  }
  void clearPublicHomeConfigFailed() {
    if (homeConfigLoadFailed && !homeConfigLoaded) {
      homeConfigLoadFailed = false;
      homeConfigFailureKind = ServiceFailureKind.none;
      notifyListeners();
    }
  }
  /// وثيقة config_public/home غير موجودة إطلاقًا: لا يوجد محتوى محفوظ - تظهر الحالات الفارغة المصممة كما هي اليوم.
  void applyPublicHomeConfigAbsent() {
    if (!homeConfigLoaded) bootMark('home-config-absent');
    homeConfigLoaded = true;
    homeConfigLoadFailed = false;
    homeConfigFailureKind = ServiceFailureKind.none;
    notifyListeners();
  }

  void applyPublicHomeConfig(Map<String, dynamic> cfg) {
    if (!homeConfigLoaded) bootMark('home-config');
    _publicCfg = Map<String, dynamic>.from(cfg);
    _rebuildConfig();
    homeConfigLoaded = true;
    homeConfigLoadFailed = false;
    homeConfigFailureKind = ServiceFailureKind.none;
    notifyListeners();
  }

  /// الرئيسية معروضة من لقطة الجهاز المحفوظة ولم يؤكدها سحب عام ناجح في هذا
  /// التشغيل بعد. وسم صادق للواجهة: المحتوى المعروض نسخة محلية ستتحدث
  /// تلقائيًا عند أول سحب ناجح، وليست تأكيدًا طازجًا من الخادم.
  bool _publicSnapshotUnconfirmed = false;
  bool get publicSnapshotUnconfirmed => _publicSnapshotUnconfirmed;
  void markPublicSnapshotApplied() {
    if (_publicSnapshotUnconfirmed) return;
    _publicSnapshotUnconfirmed = true;
    notifyListeners();
  }
  void clearPublicSnapshotUnconfirmed() {
    if (!_publicSnapshotUnconfirmed) return;
    _publicSnapshotUnconfirmed = false;
    notifyListeners();
  }

  /// مصدرا الإعدادات محفوظان منفصلين: الإسقاط العام (config_public/home) متاح
  /// للزائر، والإعدادات الخاصة (config/platform) لا تدخل العرض إلا مع بوابة
  /// مفتوحة وتُسقط عند إغلاقها — الصفحة العامة لا تستهلك كاشًا مختلطًا.
  Map<String, dynamic> _publicCfg = {};
  Map<String, dynamic>? _privateCfg;
  /// إعادة بناء عرض الإعدادات من افتراضيات مستقلة غير قابلة للكتابة:
  /// القيم الغائبة تعود للافتراضي فلا تبقى قيمة خاصة مُجسَّدة بعد إسقاط
  /// _privateCfg، والخاصة تدخل العرض فقط مع بوابة مفتوحة.
  /// hardReset (انتقالات المالك: حجر/فتح) حتمي بالكامل — لا يحجب مرشّح
  /// التحرير مفاتيح عامة مورودة ويمسح مفاتيح serviceConfig المتقادمة.
  /// التحديث العام الدوري (soft) يحفظ مسودة تحرير إداري جارية.
  void _rebuildConfig({bool hardReset = false}) {
    final merged = <String, dynamic>{
      ..._displayDefaults,
      ..._publicCfg,
      if (_privateCfg != null && _privateMirrorCurrent) ..._privateCfg!,
    };
    // إعلانات الرئيسية عامة: المستند العام هو المصدر. نسخة خاصة قديمة/فاضية
    // للإعلانات ما تمسحش الإعلانات اللي وصلت من العام ولا المحفوظة على الجهاز.
    if (_publicCfg['ads'] is List) merged['ads'] = _publicCfg['ads'];
    _applyConfig(merged, respectPendingEdits: !hardReset);
  }

  void _applyConfig(Map<String, dynamic> cfg, {bool respectPendingEdits = true}) {
    // Do not overwrite a local edit with a poll arriving during editing.
    final pending = respectPendingEdits ? pendingConfigPatch() : const <String, dynamic>{};
    cfg = {for (final e in cfg.entries) if (!pending.containsKey(e.key)) e.key: e.value};
    if (cfg.containsKey('faqs')) {
      final fq = cfg['faqs'];
      _faqs = fq is List ? [for (final x in fq) <String,String>{'q':'${x['q'] ?? ''}','a':'${x['a'] ?? ''}'}] : null;
    }
    for (final e in {'pageTexts':_pageTexts,'textOverrides':_textOverrides,'serviceConfig':_serviceConfig,'whatsAppTemplates':_whatsAppTemplates}.entries) {
      final value = cfg[e.key];
      if (value is Map) {
        if (e.key != 'serviceConfig' || !respectPendingEdits) {
          e.value.clear();
          // الإعدادات ترجع لافتراضياتها الأول، فاللي مش مكتوب في الوثيقة ما يضيعش
          if (e.key == 'serviceConfig') e.value.addAll(kDefaultServiceConfig);
        }
        e.value.addAll({for(final x in value.entries) '${x.key}':'${x.value}'});
      }
    }
    final hl = cfg['homeLayout'];
    if (hl is Map) {
      _homeOrder = [for(final x in hl['order'] as List? ?? []) '$x'];
      _homeHidden..clear()..addAll([for(final x in hl['hidden'] as List? ?? []) '$x']);
    }
    if (cfg['branding'] is Map) _branding=Map<String,dynamic>.from(cfg['branding']);
    if (cfg.containsKey('platformLogoUrl')) _platformLogoUrl=sameSiteUrl(cfg['platformLogoUrl']);
    for (final e in {'homeImages':homeImages,'galleryImages':galleryImages,'partnerLogos':partnerLogos}.entries) {
      if (cfg[e.key] is List) { e.value..clear()..addAll(PostAttachment.fromCloud(cfg[e.key])); }
      // warm the persistent image cache so home/gallery/partner images open instantly
      for (final a in e.value) { final u=a.url; if (u!=null && u.isNotEmpty) netImgWarm(optImgUrl(u)); }
    }
    if (cfg['ads'] is List) {
      // قراءة متسامحة: التاريخ يقبل نص أو رقم أو Timestamp، والإعلان البايظ يتخطى
      // لوحده بدل ما يوقف تطبيق الإعدادات كلها أو يفرّغ الإعلانات اللي على الشاشة.
      final parsedAds = <PlatformAd>[];
      for (final a in cfg['ads']) {
        if (a is! Map) continue;
        try {
          final starts = _cloudDate(a['startsAt']), ends = _cloudDate(a['endsAt']);
          if (starts == null || ends == null) continue;
          parsedAds.add(PlatformAd(id:'${a['id'] ?? ''}',title:'${a['title'] ?? ''}',client:'${a['client'] ?? ''}',url:'${a['url'] ?? ''}',placement:'${a['placement'] ?? 'banner'}',imageUrl:sameSiteUrl(a['imageUrl']),image:Uint8List(0),startsAt:starts,endsAt:ends,enabled:a['enabled'] ?? true,fitW:a['fitW'] is num?(a['fitW'] as num).toInt():int.tryParse('${a['fitW'] ?? ''}'),fitH:a['fitH'] is num?(a['fitH'] as num).toInt():int.tryParse('${a['fitH'] ?? ''}')));
        } catch (_) {}
      }
      // قايمة فاضية من السيرفر = مفيش إعلان فعلاً (تتمسح). قايمة كلها بايظة = نخلي
      // اللي على الشاشة زي ما هو بدل ما الشريط يفرغ.
      if (parsedAds.isNotEmpty || (cfg['ads'] as List).isEmpty) _ads..clear()..addAll(parsedAds);
    }
    // تسخين صورة كل إعلان على كاش القرص أول ما الإعدادات تتطبق — نفس اللى
    // بيحصل لصور الرئيسية والمعرض والشركاء، عشان الإعلان يرسم من الكاش بدون نت.
    for (final ad in _ads) {
      final u = ad.imageUrl;
      if (u != null && u.isNotEmpty) netImgWarm(optImgUrl(u));
    }
    // الإعلانات اللي وصلت من مصدر حقيقي تتكتب على الجهاز فورًا — مش مستنية
    // نجاح حفظ اللقطة الكبيرة — عشان الفتحة الجاية تعرضها مع أول إطار.
    if (cfg['ads'] is List) unawaited(rememberConfirmedAdsCache(cfg['ads'] as List));
    if(cfg['birthdayGreetings'] is bool) _birthdayGreetings=cfg['birthdayGreetings'];
    if(cfg['successGreetings'] is bool) _successGreetings=cfg['successGreetings'];
    if(cfg.containsKey('successThreshold')) _successThreshold=_cloudNum(cfg['successThreshold'])?.toInt()??_successThreshold;
    if(cfg['birthdayTemplate'] is String) _birthdayTemplate=cfg['birthdayTemplate'];
    if(cfg['successTemplate'] is String) _successTemplate=cfg['successTemplate'];
    _rememberLoadedConfig(cfg);
  }

  /// لقطة من الحالة المحلية بشكل مستندات Firestore. الصور بتتحفظ بروابط Cloudinary، والملفات الثنائية لا تُرفع في Firestore.
  Map<String, Map<String, Map<String, dynamic>>> cloudSnapshot() {
    return {
      'teachers': {for (final t in teachers) if (!_archivedTeacherIds.contains(t.id)) t.id: {'photoUrl':t.photoUrl, 'name': t.name, 'subject': t.subject, 'stage': t.stage, 'bio': t.bio, 'facebook': t.facebook, 'instagram': t.instagram, 'tiktok': t.tiktok, 'whatsapp': t.whatsapp, 'ownerId': t.ownerId, 'rating': t.rating, 'reviewCount': t.reviewCount, 'published': t.published, 'demo': t.demo, if (t.createdAt != null) 'createdAt': t.createdAt}},
      'courses': {for (final c in courses) c.id: courseCloudDocument(c)},
      'lessons': {for (final l in lessons) lessonTargetId(l): {'attachments':[for(final a in l.attachments) a.toCloud()], 'ownerId': l.ownerId, 'title': l.title, 'chapter': l.chapter, 'desc': l.desc, 'minutes': l.minutes, 'sourceType': l.sourceType, 'link': l.paid?'':l.link, 'paid': l.paid, 'examName': l.examName, 'publishPlace': l.publishPlace, 'teacherId': l.teacherId}},
      'books': {for (final b in books.where((b) => !b.paid || b.attachments.where((a)=>a.kind=='pdf'&&(a.url??'').isNotEmpty).isEmpty || _confirmedBookSecrets.contains(bookTargetId(b)))) bookTargetId(b): {if (b.paid) 'attachmentsRedacted': true, 'attachments':[for(final a in b.attachments) (b.paid&&a.kind=='pdf'&&a.url!=null)?{'kind':a.kind,'name':a.name}:a.toCloud()], 'title': b.title, 'author': b.author, 'ownerId': b.ownerId, 'publishDate': b.publishDate, 'price': b.price, 'oldPrice': b.oldPrice, 'rating': b.rating, 'coverUrl': b.coverUrl, 'paid': b.paid, 'saleType': b.saleType, 'description': b.description, 'demo': b.demo}},
      'novels': {for (final n in novels.where((n) => !n.paid || n.attachments.where((a)=>a.kind=='pdf'&&(a.url??'').isNotEmpty).isEmpty || _confirmedNovelSecrets.contains(novelTargetId(n)))) novelTargetId(n): {if (n.paid) 'attachmentsRedacted': true, 'attachments':[for(final a in n.attachments) (n.paid&&a.kind=='pdf'&&a.url!=null)?{'kind':a.kind,'name':a.name}:a.toCloud()], 'title': n.title, 'author': n.author, 'genre': n.genre, 'price': n.price, 'paid': n.paid, 'description': n.description, 'publishDate': n.publishDate, 'demo': n.demo}},
      'news': {for (final p in newsPosts) p.id: {'ownerId': p.ownerId, 'author': p.author, 'roleLabel': p.roleLabel, 'text': p.text, 'story': p.story, if(p.linkedBankExam!=null)'linkedBankExam':p.linkedBankExam, if(p.linkedCourseId!=null)'linkedCourseId':p.linkedCourseId, 'time': p.time.toIso8601String(), 'attachments': [for (final a in p.attachments) {'kind': a.kind, 'name': a.name, if (a.url != null) 'url': a.url}]}},
      'complaints': {for (final t in _supportTickets) t.id: {'reference': t.reference, 'subject': t.subject, 'body': t.body, 'kind': t.kind, 'anonymous': t.anonymous, 'submitterLabel': t.submitterLabel, 'status': t.status, 'createdAt': t.createdAt.toIso8601String(), 'ownerId': _supportOwners[t.id] ?? '', 'replies': [for (final r in t.replies) {'body': r.body, 'fromAdmin': r.fromAdmin, 'createdAt': r.createdAt.toIso8601String()}]}},
      'attendance': {for (final s in _attendanceSessions) s.id: {'ownerId': s.ownerId, 'title': s.title, 'starts': s.starts.toIso8601String(), 'ends': s.ends.toIso8601String(), 'closed': s.closed, 'records': [for (final r in (_attendanceRecords[s.id] ?? {}).values) {'studentId': r.studentId, 'studentName': r.studentName, 'at': r.at.toIso8601String()}]}},
      'teacher_links': {for (final k in teacherStudents.keys) if (_teacherLinkEmail(k).isNotEmpty) _teacherLinkEmail(k): {'students': [for (final e in (teacherStudents[k] ?? <String>{})) e]}},
      'lesson_exam_links':Map<String,Map<String,dynamic>>.from(lessonExamLinks),
      'scheduled_works': {for (final w in _scheduledWorks) w.id: {'ownerId': w.ownerId, 'createdBy': w.createdBy, 'title': w.title, 'instructions': w.instructions, 'kind': w.kind, if(w.legacyDraftId.isNotEmpty)'legacyDraftId':w.legacyDraftId, if(w.scoringPolicy.isNotEmpty)'scoringPolicy':w.scoringPolicy, 'opensAt': w.opensAt.toUtc().toIso8601String(), 'closesAt': w.closesAt.toUtc().toIso8601String(), 'minutes': w.minutes, 'maxAttempts': w.maxAttempts, 'published': w.published, 'bankTitle':w.bankTitle,'bankDestination':w.bankDestination,'bankSubject':w.bankSubject,'bankStage':w.bankStage,'audienceMode':w.audienceMode,'audienceGrade':w.audienceGrade,'communityIds':w.communityIds, 'questions': [for (final q in w.questions) {'id': q.id, 'ownerId': q.ownerId, 'teacherId': q.teacherId, 'subject': q.subject, 'stage': q.stage, 'chapter': q.chapter, 'section': q.section, 'lesson': q.lesson, 'difficulty': q.difficulty, 'type': q.type, 'text': q.text, 'options': q.options, 'correct': q.correct, 'answer': q.answer, 'rightItems': q.rightItems, 'explanation': q.explanation}]}},
      'work_attempts': {for (final a in _workAttempts) a.id: {'workId': a.workId, 'ownerId': _scheduledWorks.where((w) => w.id == a.workId).firstOrNull?.ownerId ?? '', 'studentId': a.studentId, 'name': a.name, 'startedAt': a.startedAt.toIso8601String(), 'deadline': a.deadline.toIso8601String(), 'submittedAt': a.submittedAt?.toIso8601String() ?? '', 'answers': _cloudAnswers(_scheduledWorks.where((w)=>w.id==a.workId).firstOrNull ?? _blankWork(a.workId), a), 'text': a.text, 'exits': a.exits, if (a.grade != null) 'grade': a.grade, 'feedback': a.feedback, 'gradedAt': a.gradedAt?.toIso8601String() ?? ''}},
      'bank_questions': {for (final q in bankQuestions) q.id: {'origin': q.origin, 'ownerId': q.ownerId, 'createdBy': q.createdBy, 'teacherId': q.teacherId, 'subject': q.subject, 'stage': q.stage, 'chapter': q.chapter, 'section': q.section, 'lesson': q.lesson, 'difficulty': q.difficulty, 'type': q.type, 'text': q.text, 'options': q.options, 'correct': q.correct, 'answer': q.answer, 'rightItems': q.rightItems, 'explanation': q.explanation}},
      'grades': {for (final a in _workAttempts.where((a) => a.submitted)) a.id: {'workId': a.workId, 'studentId': a.studentId, 'name': a.name, 'grade': a.grade, 'submittedAt': a.submittedAt!.toIso8601String(), 'feedback': a.feedback}},
      'live': {for (final s in _liveSessions) s.id: {'ownerId':s.ownerId,'title':s.title,'description':s.description,'joinUrl':s.joinUrl,'startsAt':s.startsAt.toIso8601String(),'endsAt':s.endsAt.toIso8601String(),'status':s.status,'replay':s.replay,'chat':s.chatEnabled,'announced':s.announced,'ownerRole':s.ownerRole}},
      'live_messages': {for (final s in _liveSessions) for (final m in s._messages) m.id: {'sessionId':s.id,'authorId':m.authorId,'name':m.name,'text':m.text,'at':m.at.toIso8601String(),'deleted':m.deleted}},
      'users': {for (final e in accounts.entries) e.key: {if(e.value['photoUrl']!=null)'photoUrl':e.value['photoUrl'], 'name': e.value['name'] ?? '', 'email': e.value['email'] ?? e.key, 'role': e.value['role'] ?? 'student', 'phone': e.value['phone'] ?? '', 'parentPhone': e.value['parentPhone'] ?? '', if ((e.value['studentPhone'] ?? '').isNotEmpty) 'studentPhone': e.value['studentPhone'], if ((e.value['grade'] ?? '').isNotEmpty) 'grade': e.value['grade'], if ((e.value['governorate'] ?? '').isNotEmpty) 'governorate': e.value['governorate'], if ((e.value['birthday'] ?? '').isNotEmpty) 'birthday': e.value['birthday'], if ((e.value['requestedRole'] ?? '').isNotEmpty) 'requestedRole': e.value['requestedRole'], if ((e.value['topOptIn'] ?? false) == true) 'topOptIn': 'true', if ((e.value['teacherEmail'] ?? '').isNotEmpty) 'teacherEmail': e.value['teacherEmail'], if ((e.value['teacherName'] ?? '').isNotEmpty) 'teacherName': e.value['teacherName']}},
      'attendance_records': {for (final s in _attendanceSessions) for (final r in (_attendanceRecords[s.id] ?? {}).values) '${s.id}_${r.studentId}': {'sessionId': s.id, 'ownerId': s.ownerId, 'studentId': r.studentId, 'studentName': r.studentName, 'at': r.at.toIso8601String()}},
      'config': {'platform': platformConfig()},
    };
  }

  Map<String,dynamic> courseCloudDocument(AcademyCourse c) => {'parts': [for (final p in c.parts) {'id': p.id, 'title': p.title, 'youtubeUrl': p.youtubeUrl, 'pdfUrl': p.pdfUrl, 'bankExam': p.bankExam, 'questions': [for (final q in p.questions) {'id': q.id, 'ownerId': q.ownerId, 'text': q.text, 'options': q.options, 'correct': q.correct, 'explanation': q.explanation}]}], 'coverUrl':c.coverUrl, 'teacherId': c.teacherId, 'title': c.title, 'subject': c.subject, 'stage': c.stage, 'description': c.description, 'ownerId': c.ownerId, 'price': c.price, 'originalPrice': c.originalPrice, 'publishPlace': c.publishPlace, 'published': c.published, 'demo': c.demo, 'lessons': [for (final l in c.lessons) {'id':l.id,'attachments':[for(final a in l.attachments) a.toCloud()], 'title': l.title, 'chapter': l.chapter, 'desc': l.desc, 'minutes': l.minutes, 'sourceType': l.sourceType, 'link': l.paid?'':l.link, 'paid': l.paid, 'examName': l.examName, 'publishPlace': l.publishPlace, 'teacherId': l.teacherId}]};

  /// تطبيق لقطة سحابية على الحالة المحلية (دمج: السحابة تكسب عند التعارض).
  void applyCloudSnapshot(Map<String, Map<String, Map<String, dynamic>>> data) {
    final t = data['teachers'];
    if (t != null) {
      for (final e in t.entries.where((e)=>e.value['archived']==true)) {
        _archivedTeacherIds.add(e.key);
        _archivedTeacherOwners.add('${e.value['ownerId'] ?? ''}');
      }
      teachers
        ..clear()
        ..addAll([for (final e in t.entries.where((e)=>e.value['archived']!=true && !_archivedTeacherIds.contains(e.key))) AcademyTeacher(photoUrl:sameSiteUrl(e.value['photoUrl']), id: e.key, ownerId: e.value['ownerId'] ?? '', name: e.value['name'] ?? '', subject: e.value['subject'] ?? '', stage: e.value['stage'] ?? '', bio: e.value['bio'] ?? '', facebook: e.value['facebook'] ?? '', instagram: e.value['instagram'] ?? '', tiktok: e.value['tiktok'] ?? '', whatsapp: e.value['whatsapp'] ?? '', rating: (_cloudNum(e.value['rating']))?.toDouble(), reviewCount: (_cloudNum(e.value['reviewCount']))?.toInt() ?? 0, published: e.value['published'] ?? true, demo: e.value['demo'] ?? false, createdAt: validTeacherCreatedAt(e.value['createdAt']))]);
    }
    final c = data['courses'];
    if (c != null) {
      courses
        ..clear()
        ..addAll([for (final e in c.entries.where((e)=>e.value['archived']!=true)) AcademyCourse(coverUrl:sameSiteUrl(e.value['coverUrl']), id: e.key, teacherId: e.value['teacherId'] ?? '', title: e.value['title'] ?? '', subject: e.value['subject'] ?? '', stage: e.value['stage'] ?? '', description: e.value['description'] ?? '', ownerId: e.value['ownerId'] ?? '', price: (_cloudNum(e.value['price']))?.toDouble() ?? 0, originalPrice: (_cloudNum(e.value['originalPrice']))?.toDouble(), publishPlace: e.value['publishPlace'] ?? '', published: e.value['published'] ?? true, demo: e.value['demo'] ?? false, parts: [for (final p in (e.value['parts'] as List? ?? [])) CoursePart(id: p['id'] ?? '', title: p['title'] ?? '', youtubeUrl: p['youtubeUrl'] ?? '', pdfUrl: p['pdfUrl'] ?? '', bankExam: p['bankExam'] ?? '', questions: [for (final q in (p['questions'] as List? ?? [])) BankQuestion(id: q['id'] ?? '', ownerId: q['ownerId'] ?? '', text: q['text'] ?? '', options: [for (final o in (q['options'] as List? ?? [])) '$o'], correct: (_cloudNum(q['correct']))?.toInt() ?? 0, explanation: q['explanation'] ?? '')])], lessons: [for (final l in (e.value['lessons'] as List? ?? [])) Lesson(id:l['id']??'',attachments:PostAttachment.fromCloud(l['attachments']), title: l['title'] ?? '', chapter: l['chapter'] ?? '', desc: l['desc'] ?? '', minutes: (_cloudNum(l['minutes']))?.toInt() ?? 0, sourceType: l['sourceType'] ?? 'youtube', link: (('${l['link']??''}').isNotEmpty?'${l['link']??''}':_localSecretLink('course:${e.key}:${l['id']??''}')), paid: l['paid'] ?? true, examName: l['examName'] ?? '', publishPlace: l['publishPlace'] ?? '', teacherId: l['teacherId'] ?? '', ownerId: e.value['ownerId'] ?? '')])]);
    }
    final lq=data['lesson_questions'];
    if(lq!=null){lessonQuestions.clear();for(final e in lq.entries){if(e.value['archived']!=true)applyServerQuestion({'id':e.key,'question':e.value});}}
    final ls = data['lessons'];
    if (ls != null) {
      lessons
        ..clear()
        ..addAll([for (final e in ls.entries.where((e)=>e.value['archived']!=true)) Lesson(id:e.key,attachments:PostAttachment.fromCloud(e.value['attachments']), ownerId:e.value['ownerId'] ?? '', title:e.value['title'] ?? '', chapter:e.value['chapter'] ?? '', desc:e.value['desc'] ?? '', minutes:(_cloudNum(e.value['minutes']))?.toInt() ?? 0, sourceType:e.value['sourceType'] ?? 'youtube', link:(_cloudStr(e.value['link']).isNotEmpty?_cloudStr(e.value['link']):_localSecretLink('lesson:${e.key}')), paid:e.value['paid'] ?? true, examName:e.value['examName'] ?? '', publishPlace:e.value['publishPlace'] ?? '', teacherId:e.value['teacherId'] ?? '')]);
    }
    final b = data['books'];
    if (b != null) {
      books
        ..clear()
        ..addAll([for (final e in b.entries.where((e)=>e.value['archived']!=true)) Book(attachments:PostAttachment.fromCloud(e.value['attachments']), id: e.key, title: e.value['title'] ?? '', ownerId: e.value['ownerId'] ?? '', author: e.value['author'] ?? '', publishDate: e.value['publishDate'] ?? '', price: (_cloudNum(e.value['price']))?.toDouble() ?? 0, oldPrice: (_cloudNum(e.value['oldPrice']))?.toDouble(), rating: (_cloudNum(e.value['rating']))?.toInt() ?? 5, coverUrl: e.value['coverUrl'] ?? '', paid: e.value['paid'] ?? true, saleType: e.value['saleType'] ?? 'pdf', description: e.value['description'] ?? '', demo: e.value['demo'] ?? false)]);
    }
    final nv = data['novels'];
    if (nv != null) {
      novels
        ..clear()
        ..addAll([for (final e in nv.entries.where((e)=>e.value['archived']!=true)) Novel(attachments:PostAttachment.fromCloud(e.value['attachments']), id: e.key, title: e.value['title'] ?? '', author: e.value['author'] ?? '', genre: e.value['genre'] ?? '', price: (_cloudNum(e.value['price']))?.toDouble() ?? 0, paid: e.value['paid'] ?? false, description: e.value['description'] ?? '', publishDate: e.value['publishDate'] ?? '', demo: e.value['demo'] ?? false)]);
    }
    final nw = data['news'];
    if (nw != null) {
      newsPosts
        ..clear()
        ..addAll([
          for (final e in nw.entries.where((e) => e.value['archived'] != true))
            newsPostFromCloud(e.key, e.value)
        ]);
      // ترتيب واحد ثابت (الأحدث الأول) عشان السحب المحدود يفضل في مكانه.
      newsPosts.sort((a, b) => b.time.compareTo(a.time));
    }
    final tl = data['teacher_links'];
    if (tl != null) {
      // روابط مدرّس<->طالب من السيرفر: المستند مفتاحه بريد المدرّس.
      final handled = <String>{};
      for (final e in tl.entries) {
        final students = {for (final x in (e.value['students'] as List? ?? [])) '$x'};
        final matches = teachers.where((t) => t.ownerId == e.key).toList();
        if (matches.isEmpty) {
          // لا يوجد ملف مدرّس بعد: الروابط تُحفظ تحت مفتاح البريد نفسه.
          teacherStudents[e.key] = students;
          handled.add(e.key);
        }
        for (final t in matches) {
          teacherStudents[t.id] = students;
          handled.add(t.id);
        }
      }
      if (role != UserRole.teacher) {
        for (final id in teacherStudents.keys.toList()) {
          if (!handled.contains(id)) teacherStudents.remove(id);
        }
      }
    }
    final sw = data['scheduled_works'];
    if (sw != null) {
      final owners = {for (final e in sw.values) '${e['ownerId'] ?? ''}'}..removeWhere((o) => o.isEmpty);
      _scheduledWorks.removeWhere((w) => role == UserRole.admin || role == UserRole.student ? true : owners.contains(w.ownerId) || (role == UserRole.teacher && w.ownerId == actorId));
      for (final e in sw.entries.where((e)=>e.value['archived']!=true)) {
        final v = e.value;
        final w = ScheduledWork(id: e.key, ownerId: '${v['ownerId'] ?? ''}', createdBy: '${v['createdBy'] ?? ''}', title: '${v['title'] ?? ''}', instructions: '${v['instructions'] ?? ''}', kind: '${v['kind'] ?? 'exam'}', opensAt: _cloudDate(v['opensAt']) ?? DateTime.now(), closesAt: _cloudDate(v['closesAt']) ?? DateTime.now(), minutes: (_cloudNum(v['minutes']))?.toInt() ?? 30, maxAttempts: _workMaxAttempts(v), questions: [for (final q in (v['questions'] as List? ?? [])) BankQuestion(id: '${q['id'] ?? ''}', ownerId: '${q['ownerId'] ?? ''}', teacherId: '${q['teacherId'] ?? ''}', subject: '${q['subject'] ?? ''}', stage: '${q['stage'] ?? ''}', chapter: '${q['chapter'] ?? ''}', section: '${q['section'] ?? ''}', lesson: '${q['lesson'] ?? ''}', difficulty: '${q['difficulty'] ?? 'متوسط'}', type: '${q['type'] ?? 'اختيار من متعدد'}', text: '${q['text'] ?? ''}', options: [for (final o in (q['options'] as List? ?? [])) '$o'], correct: (_cloudNum(q['correct']))?.toInt() ?? 0, answer: '${q['answer'] ?? ''}', rightItems: [for (final r in (q['rightItems'] as List? ?? [])) '$r'], explanation: '${q['explanation'] ?? ''}')]);
        w._published = v['published'] == true;
        w.publicationConfirmed=true;w.legacyDraftId='${v['legacyDraftId']??''}';w.scoringPolicy='${v['scoringPolicy']??''}';
        w.bankTitle=v['bankTitle']??'';w.bankDestination=v['bankDestination']??'';w.bankSubject=v['bankSubject']??'';w.bankStage=v['bankStage']??'';
        w.audienceMode='${v['audienceMode']??''}';w.audienceGrade='${v['audienceGrade']??''}';
        w.communityIds=List.unmodifiable([for(final c in (v['communityIds'] as List? ?? const [])) '$c']);
        if(w.bankTitle.isNotEmpty){
          bankExamQuestions[w.bankTitle]=w.questions;
          if(!bankExams.contains(w.bankTitle))bankExams.add(w.bankTitle);
          bankExamOwners[w.bankTitle]=w.ownerId;
          bankExamMeta[w.bankTitle]=BankExamMeta(ownerId:w.ownerId,teacherId:w.ownerId,subject:w.bankSubject,stage:w.bankStage,chapter:'',kind:w.kind,destination:w.bankDestination,minutes:w.minutes);
        }
        _scheduledWorks.add(w);
      }
    }
    final cwi = data['community_work_ids'];
    if (cwi != null) communityWorkIds = {for (final e in cwi.keys) '$e'};
    if(data['lesson_exam_links']!=null)lessonExamLinks=Map<String,Map<String,dynamic>>.from(data['lesson_exam_links']!);
    final wa = data['work_attempts'];
    if (wa != null) {
      final ownedWorkIds = {for (final w in _scheduledWorks.where((w) => w.ownerId == actorId)) w.id};
      _workAttempts.removeWhere((a) => role == UserRole.admin ? true : (role == UserRole.student ? a.studentId == actorId : ownedWorkIds.contains(a.workId)));
      for (final e in wa.entries) {
        final v = e.value;
        final a = WorkAttempt(id: e.key, workId: '${v['workId'] ?? ''}', studentId: '${v['studentId'] ?? ''}', name: '${v['name'] ?? ''}', startedAt: DateTime.tryParse('${v['startedAt'] ?? ''}') ?? DateTime.now(), deadline: DateTime.tryParse('${v['deadline'] ?? ''}') ?? DateTime.now());
        a._answers.addAll({for (final x in (v['answers'] as List? ?? [])) if (x['c'] != null) (x['i'] as num).toInt(): (x['c'] as num).toInt()});
        a._textAnswers.addAll({for (final x in (v['answers'] as List? ?? [])) if (x['t'] != null) (x['i'] as num).toInt(): '${x['t']}'});
        final sub = '${v['submittedAt'] ?? ''}';
        if (sub.isNotEmpty) a.submittedAt = DateTime.tryParse(sub);
        a.text = '${v['text'] ?? ''}';
        a.exits = (_cloudNum(v['exits']))?.toInt() ?? 0;
        a.grade = isExamV2('${v['scoringPolicy']??''}')?strictExamScore(v['grade']):(_cloudNum(v['grade']))?.toInt();a.scoring=examScoringMetadata(v);
        a.feedback = '${v['feedback'] ?? ''}';
        final ga = '${v['gradedAt'] ?? ''}';
        if (ga.isNotEmpty) a.gradedAt = DateTime.tryParse(ga);
        _applyAttemptMedia(a,v);_workAttempts.add(a);
      }
    }
    final u = data['users'];
    if (u != null) {
      for (final e in u.entries) {
        final email = '${e.value['email'] ?? e.key}'.toLowerCase();
        if (e.value['archived'] == true) { _archivedAccountEmails.add(email); }
        if (_archivedAccountEmails.contains(email)) { accounts.remove(email); continue; }
        accounts[email] = {if(e.value['photoUrl']!=null)'photoUrl':e.value['photoUrl'], 'name': e.value['name'] ?? '', 'email': email, 'role': e.value['role'] ?? 'student', if ((e.value['topOptIn'] ?? false) == true) 'topOptIn': 'true', if ((e.value['phone'] ?? '').isNotEmpty) 'phone': e.value['phone'], if ((e.value['parentPhone'] ?? '').isNotEmpty) 'parentPhone': e.value['parentPhone'], if ((e.value['studentPhone'] ?? '').isNotEmpty) 'studentPhone': e.value['studentPhone'], if ((e.value['grade'] ?? '').isNotEmpty) 'grade': e.value['grade'], if ((e.value['governorate'] ?? '').isNotEmpty) 'governorate': e.value['governorate'], if ((e.value['birthday'] ?? '').isNotEmpty) 'birthday': e.value['birthday'], if ((e.value['requestedRole'] ?? '').isNotEmpty) 'requestedRole': e.value['requestedRole'], if ((e.value['teacherEmail'] ?? '').isNotEmpty) 'teacherEmail': e.value['teacherEmail'], if ((e.value['teacherName'] ?? '').isNotEmpty) 'teacherName': e.value['teacherName']};
 
        if(email==currentEmail.toLowerCase()&&e.value['unlocks'] is List)applyUnlocks(e.value['unlocks'] as List);
      }
    }
    final bq = data['bank_questions'];
    if (bq != null) {
      // المدير يسحب البنك كله؛ المدرّس يسحب أسئلته فقط فنستبدل المملوكة له بس.
      // This is a complete private bank snapshot for the current staff scope.
      // Never retain another teacher's rows after an Auth/account transition.
      bankQuestions.clear();
      bankQuestions.addAll([for (final e in bq.entries.where((e)=>e.value['archived']!=true && (role == UserRole.admin || (role == UserRole.teacher && actorId.isNotEmpty && e.value['ownerId'] == actorId) || (role == UserRole.assistant && linkedTeacherEmail.isNotEmpty && e.value['ownerId'] == linkedTeacherEmail)))) BankQuestion(id: e.key, origin: '${e.value['origin'] ?? ''}', ownerId: '${e.value['ownerId'] ?? ''}', createdBy: '${e.value['createdBy'] ?? ''}', teacherId: '${e.value['teacherId'] ?? ''}', subject: '${e.value['subject'] ?? ''}', stage: '${e.value['stage'] ?? ''}', chapter: '${e.value['chapter'] ?? ''}', section: '${e.value['section'] ?? ''}', lesson: '${e.value['lesson'] ?? ''}', difficulty: '${e.value['difficulty'] ?? 'متوسط'}', type: '${e.value['type'] ?? 'اختيار من متعدد'}', text: '${e.value['text'] ?? ''}', options: [for (final o in (e.value['options'] as List? ?? [])) '$o'], correct: (_cloudNum(e.value['correct']))?.toInt() ?? 0, answer: '${e.value['answer'] ?? ''}', rightItems: [for (final r in (e.value['rightItems'] as List? ?? [])) '$r'], explanation: '${e.value['explanation'] ?? ''}')]);
    }
    final cm = data['complaints'];
    if (cm != null) {
      _supportTickets
        ..clear()
        ..addAll([for (final e in cm.entries) () {
          final t = SupportTicket(id: e.key, reference: '${e.value['reference'] ?? ''}', subject: '${e.value['subject'] ?? ''}', body: '${e.value['body'] ?? ''}', kind: '${e.value['kind'] ?? 'شكوى'}', anonymous: e.value['anonymous'] == true, submitterLabel: '${e.value['submitterLabel'] ?? ''}', createdAt: DateTime.tryParse('${e.value['createdAt'] ?? ''}') ?? DateTime.now());
          t._status = '${e.value['status'] ?? 'جديدة'}';
          t._replies.addAll([for (final r in (e.value['replies'] as List? ?? [])) SupportReply('${r['body'] ?? ''}', r['fromAdmin'] == true, createdAt: DateTime.tryParse('${r['createdAt'] ?? ''}') ?? DateTime.now())]);
          return t;
        }()]);
      _supportTickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _supportOwners
        ..clear()
        ..addEntries([for (final e in cm.entries) MapEntry(e.key, '${e.value['ownerId'] ?? ''}')]);
    }
    final lv = data['live'];
    if (lv != null) {
      _liveSessions
        ..clear()
        ..addAll([for (final e in lv.entries) LiveSession(id: e.key, ownerId: e.value['ownerId'] ?? '', title: e.value['title'] ?? '', description: e.value['description'] ?? '', joinUrl: e.value['joinUrl'] ?? '', startsAt: DateTime.tryParse(e.value['startsAt'] ?? '') ?? DateTime.now(), endsAt: DateTime.tryParse(e.value['endsAt'] ?? '') ?? DateTime.now())
          .._status = '${e.value['status'] ?? 'draft'}'
          .._replay = '${e.value['replay'] ?? ''}'
          .._chat = e.value['chat'] ?? true
          .._announced = e.value['announced'] ?? false
          .._ownerRole = '${e.value['ownerRole'] ?? ''}']);
      final lm = data['live_messages'];
      if (lm != null) {
        for (final ses in _liveSessions) {
          final msgs = [for (final e in lm.entries) if (e.value['sessionId'] == ses.id) LiveMessage(e.key, '${e.value['authorId'] ?? ''}', '${e.value['name'] ?? ''}', '${e.value['text'] ?? ''}', DateTime.tryParse('${e.value['at'] ?? ''}') ?? DateTime.now())..deleted = e.value['deleted'] ?? false];
          msgs.sort((a, b) => a.at.compareTo(b.at));
          ses._messages
            ..clear()
            ..addAll(msgs);
        }
      }
    }
    final cd = data['codes'];
    if (cd != null) {
      for (final e in cd.entries) {
        if ('${e.value['kind']}' == 'course') _courseCodeTargets[e.key] = '${e.value['targetId'] ?? ''}';
        final ub = '${e.value['usedBy'] ?? ''}';
        if (ub.isNotEmpty) _courseCodeUsers[e.key] = ub;
      }
    }
    final at = data['attendance'];
    if (at != null) {
      _attendanceSessions
        ..clear()
        ..addAll([for (final e in at.entries) () {
          final s = AttendanceSession(id: e.key, ownerId: e.value['ownerId'] ?? '', title: e.value['title'] ?? '', starts: DateTime.tryParse(e.value['starts'] ?? '') ?? DateTime.now(), ends: DateTime.tryParse(e.value['ends'] ?? '') ?? DateTime.now());
          if (e.value['closed'] == true) s._closed = true;
          if(e.value['token'] is String)_attendanceTokens[e.key]=e.value['token'];
          return s;
        }()]);
      _attendanceRecords.clear();
      for (final e in at.entries) {
        final recs = <String, AttendanceRecord>{};
        for (final r in (e.value['records'] as List? ?? [])) {
          recs[r['studentId'] ?? ''] = AttendanceRecord(r['studentId'] ?? '', r['studentName'] ?? '', DateTime.tryParse(r['at'] ?? '') ?? DateTime.now(), studentUid: '${r['studentUid'] ?? ''}');
        }
        _attendanceRecords[e.key] = recs;
      }
    }
    final gr = data['grades'];
    if (gr != null) {
      _remoteGrades
        ..clear()
        ..addAll([for (final e in gr.entries) <String, dynamic>{'id': e.key, ...Map<String, dynamic>.from(e.value as Map)}]);
    }
    final ar = data['attendance_records'];
    if (ar != null) {
      for (final e in ar.entries) {
        final sid = e.value['sessionId'] ?? '';
        if (sid.isEmpty) continue;
        final recs = _attendanceRecords.putIfAbsent(sid, () => {});
        recs[e.value['studentId'] ?? ''] = AttendanceRecord(e.value['studentId'] ?? '', e.value['studentName'] ?? '', DateTime.tryParse(e.value['at'] ?? '') ?? DateTime.now(), studentUid: '${e.value['studentUid'] ?? ''}');
      }
    }
    final cfg = data['config']?['platform'];
    if (cfg != null) {
      _privateCfg = Map<String, dynamic>.from(cfg);
      _rebuildConfig();
    }
    _applyServerUnlocks();
    notifyListeners();
  }

  /// قوالب رسائل واتساب القابلة للتعديل (جلسة محلية). الإرسال يدوي دائمًا عبر wa.me.
  final Map<String,String> _whatsAppTemplates=Map.of(whatsAppDefaultTemplates);
  String whatsAppTemplate(String kind)=>_whatsAppTemplates[kind]??whatsAppDefaultTemplates[kind]??'';
  bool saveWhatsAppTemplate(String kind,String text){
    if(!canManagePlatform||!whatsAppTemplateKinds.contains(kind)||kind=='custom')return false;
    if(!whatsAppTemplateOk(text))return false;
    _whatsAppTemplates[kind]=text.trim();notifyListeners();return true;
  }
  List<String> get visibleStudentEmails{
    if(!privateMirrorCurrent)return const [];
    if(role==UserRole.admin)return accounts.values.where((m)=>m['role']=='student').map((m)=>m['email']??'').where((e)=>e.isNotEmpty).toSet().toList();
    if(role==UserRole.teacher&&actorId.isNotEmpty)return _studentsOf(actorId).toList();
    if(role==UserRole.assistant&&linkedTeacherEmail.isNotEmpty)return _studentsOf(linkedTeacherEmail).toList();
    return const [];
  }
  bool canViewStudentRecord(String email)=>privateMirrorCurrent&&canManagePlatform&&visibleStudentEmails.contains(email);
  Set<String> _studentsOf(String teacher){final ids={...teachers.where((t)=>t.ownerId==teacher).map((t)=>t.id), teacher};return {for(final id in ids)for(final email in teacherStudents[id]??<String>{})_identityRoots[email]??email};}
  bool _birthdayGreetings=true,_successGreetings=true;
  bool get birthdayGreetings=>_ownGreetingRules?.birthday??_birthdayGreetings;bool get successGreetings=>_ownGreetingRules?.success??_successGreetings;
  int _successThreshold=75;int get successThreshold=>_ownGreetingRules?.threshold??_successThreshold;
  String _birthdayTemplate='كل سنة وأنت طيب يا {name}! نتمنى لك سنة مليانة نجاح.',_successTemplate='مبروك يا {name}! نجحت في {exam} بنسبة {score}%.';
  String get birthdayTemplate=>_ownGreetingRules?.birthdayText??_birthdayTemplate;String get successTemplate=>_ownGreetingRules?.successText??_successTemplate;
  void _addGreeting(AcademyGreeting g){_greetings.insert(0,g);notifications.insert(0,AppNotification(actor:g._sender=='admin'?'SmarTech Academy':'تهنئة من المدرّس',action:' · ${g.text}',kind:'greeting',time:g.at,source:'تهنئة داخل التطبيق',recipientId:g._recipient,greeting:true));}
  final List<AcademyGreeting> _greetings=[];final Set<String> _greetingEvents={};
  List<AcademyGreeting> get visibleGreetings=>!privateMirrorCurrent?List.unmodifiable(const <AcademyGreeting>[]):List.unmodifiable(_greetings.where((g)=>role==UserRole.admin || (role==UserRole.teacher && (g._recipient==actorId || (g._sender==actorId && _studentsOf(actorId).contains(g._recipient)))) || (role==UserRole.student && actorId==g._recipient)));
  bool saveGreetingSettings({required bool birthday,required bool success,required int threshold,required String birthdayText,required String successText}){
    if(!canManagePlatform || (role==UserRole.teacher&&actorId.isEmpty) || threshold<1 || threshold>100 || birthdayText.trim().isEmpty || successText.trim().isEmpty || birthdayText.length>500 || successText.length>500)return false;
    for(final text in [birthdayText,successText]){for(final m in RegExp(r'\{([^{}]+)\}').allMatches(text)){if(!['name','exam','score'].contains(m.group(1)))return false;}}
    if(role==UserRole.teacher){_teacherGreetingRules[actorId]=GreetingRules(birthday,success,threshold,birthdayText.trim(),successText.trim());notifyListeners();return true;}
    _birthdayGreetings=birthday;_successGreetings=success;_successThreshold=threshold;_birthdayTemplate=birthdayText.trim();_successTemplate=successText.trim();notifyListeners();return true;
  }
  bool setOwnBirthday(DateTime? date){if((role!=UserRole.student&&role!=UserRole.teacher) || actorId.isEmpty || !accounts.containsKey(currentEmail))return false;final today=DateTime.now();if(date!=null && (date.isAfter(today) || date.year<1900))return false;
    if(date==null){accounts[currentEmail]!.remove('birthday');studentProfile.remove('birthday');}else{final value='${date.year.toString().padLeft(4,'0')}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}';accounts[currentEmail]!['birthday']=value;studentProfile['birthday']=value;}
    checkBirthdayGreetings();notifyListeners();return true;
  }
  int checkBirthdayGreetings({DateTime? at,String? teacherScope}){
    final now=at??DateTime.now();var count=0;
    for(final e in accounts.entries.where((a)=>a.value['role']=='student'||a.value['role']=='teacher')){final birth=DateTime.tryParse(e.value['birthday']??'');if(birth==null||birth.month!=now.month||birth.day!=now.day)continue;
      final root=_identityRoots[e.key]??e.key;
      final rules=<String,GreetingRules>{if(_birthdayGreetings)'admin':GreetingRules(true,_successGreetings,_successThreshold,_birthdayTemplate,_successTemplate),for(final entry in _teacherGreetingRules.entries)if(e.value['role']=='student' && entry.value.birthday && _studentsOf(entry.key).contains(root))entry.key:entry.value};
      for(final entry in rules.entries){if(role==UserRole.teacher){if(!((entry.key==actorId && _studentsOf(actorId).contains(root))||(entry.key=='admin'&&root==actorId)))continue;}else if(teacherScope!=null && entry.key!=teacherScope)continue;final key='birthday:${entry.key}:$root:${now.year}';if(_greetingEvents.contains(key))continue;final name=e.value['name']??'طالب';_greetingEvents.add(key);_addGreeting(AcademyGreeting(recipient:root,sender:entry.key,name:name,kind:'عيد ميلاد',text:entry.value.birthdayText.replaceAll('{name}',name).replaceAll('{exam}','').replaceAll('{score}',''),at:now));count++;}
    }
    if(count>0)notifyListeners();return count;
  }
  bool recordExamResult({required String examKey,required String title,required int score,required int total,String ownerId=''}){
    if(role!=UserRole.student || actorId.isEmpty || examKey.isEmpty || total<=0 || score<0 || score>total)return false;
    if(bankExamMeta.containsKey(title)&&examKey.startsWith('bank:')){
      if(score*100<=75*total)return false;final key='bank-success:$actorId:$examKey';if(_greetingEvents.contains(key))return false;_greetingEvents.add(key);final meta=bankExamMeta[title]!;final teacher=teachers.where((t)=>t.ownerId==meta.teacherId).firstOrNull?.name??meta.teacherId;final name=accounts[currentEmail]?['name']??userName;final percent=(score*100/total).round();final text='مبروك يا $name! حصلت على $score من $total ($percent%) في $title، مادة ${meta.subject} مع $teacher. تقدير ${percent>=90?'ممتاز':'جيد جدًا'}. تهنئة محلية تجريبية.';
      _addGreeting(AcademyGreeting(recipient:actorId,name:name,kind:'نجاح',text:text,at:DateTime.now()));newsPosts.insert(0,NewsPost(ownerId:meta.ownerId,author:meta.creatorName.isEmpty?'إدارة المنصة':meta.creatorName,roleLabel:meta.creatorRole.isEmpty?'تهنئة تلقائية':'${meta.creatorRole} • تهنئة تلقائية',time:DateTime.now(),text:text));notifyListeners();return true;
    }
    final percent=(score*100/total).round();var added=false;
    final rules=<String,GreetingRules>{'admin':GreetingRules(_birthdayGreetings,_successGreetings,_successThreshold,_birthdayTemplate,_successTemplate),if(ownerId.isNotEmpty && _teacherGreetingRules.containsKey(ownerId) && _studentsOf(ownerId).contains(actorId))ownerId:_teacherGreetingRules[ownerId]!};
    for(final entry in rules.entries){final key='success:${entry.key}:$actorId:$examKey';if(_greetingEvents.contains(key)||!entry.value.success||percent<entry.value.threshold)continue;_greetingEvents.add(key);_addGreeting(AcademyGreeting(recipient:actorId,sender:entry.key,name:userName,kind:'نجاح',text:entry.value.successText.replaceAll('{name}',userName).replaceAll('{exam}',title).replaceAll('{score}','$percent'),at:DateTime.now()));added=true;}
    if(added)notifyListeners();return added;

  }

  final List<AcademyContest> _contests=[];
  List<AcademyContest> get visibleContests=>List.unmodifiable(_contests.where((c)=>role!=UserRole.none && (role==UserRole.admin || c.status!='مسودة')));
  AcademyContest? contest(String id){if(role==UserRole.none)return null;for(final c in visibleContests){if(c.id==id)return c;}return null;}
  bool saveContest({String? id,required String title,required String description,required String prize,required List<String> questionIds}){
    if(role!=UserRole.admin || title.trim().isEmpty || title.trim().length>100 || description.trim().length>2000 || prize.trim().isEmpty || prize.trim().length>300 || questionIds.isEmpty || questionIds.toSet().length!=questionIds.length)return false;
    final qs=<BankQuestion>[];for(final id in questionIds){final matches=bankQuestions.where((q)=>q.id==id);if(matches.length!=1)return false;final q=matches.single;if(!q.objective||!q.valid)return false;qs.add(BankQuestion(id:q.id,text:q.text,options:List.unmodifiable(q.options),correct:q.correct,explanation:q.explanation,chapter:q.chapter,section:q.section,lesson:q.lesson,difficulty:q.difficulty,ownerId:q.ownerId));}
    final old=id==null?null:contest(id);if(id!=null && (old==null || old.status!='مسودة'))return false;
    final c=AcademyContest(id:id??'contest_${DateTime.now().microsecondsSinceEpoch}',title:title.trim(),description:description.trim(),prize:prize.trim(),questions:qs);
    if(old!=null)_contests.remove(old);_contests.insert(0,c);notifyListeners();return true;
  }
  bool publishContest(String id){if(role!=UserRole.admin)return false;final c=contest(id);if(c==null || c.status!='مسودة' || c.questions.isEmpty)return false;c._status='مفتوحة';notifyListeners();return true;}
  bool closeContest(String id){if(role!=UserRole.admin)return false;final c=contest(id);if(c==null || c.status!='مفتوحة')return false;c._status='انتهت';notifyListeners();return true;}
  bool deleteContest(String id){if(role!=UserRole.admin)return false;final c=contest(id);if(c==null || c.status!='مسودة')return false;_contests.remove(c);notifyListeners();return true;}
  ContestResult? myContestResult(String id){final c=contest(id);if(c==null || actorId.isEmpty)return null;for(final r in c._results){if(r.participantId==actorId)return r;}return null;}
  bool submitContest(String id,List<int> answers){
    final c=contest(id);if(role!=UserRole.student || actorId.isEmpty || c==null || c.status!='مفتوحة' || myContestResult(id)!=null || answers.length!=c.questions.length)return false;
    var score=0;for(var i=0;i<answers.length;i++){if(answers[i]<0 || answers[i]>=c.questions[i].options.length)return false;if(answers[i]==c.questions[i].correct)score++;}
    c._results.add(ContestResult(participantId:actorId,name:userName.isEmpty?'طالب':userName,score:score,total:answers.length,answers:answers));recordExamResult(examKey:'contest:${c.id}',title:c.title,score:score,total:answers.length);notifyListeners();return true;
  }
  List<ContestStanding> contestResults(String id){final c=contest(id);if(c==null || (role!=UserRole.admin && c.status!='انتهت'))return const [];return List.unmodifiable(([...c._results]..sort((a,b)=>b.score.compareTo(a.score))).map((r)=>ContestStanding(r.name,r.score,r.total)));}

  final List<SupportTicket> _supportTickets=[];
  final Map<String,String> _supportOwners={};
  int _supportSequence=0;
  bool get canUseSupport=>role!=UserRole.none && actorId.isNotEmpty;
  List<SupportTicket> get visibleSupportTickets=>List.unmodifiable(_supportTickets.where((t)=>canUseSupport && (role==UserRole.admin || _supportOwners[t.id]==actorId)));
  SupportTicket? supportTicket(String id){for(final t in visibleSupportTickets){if(t.id==id)return t;}return null;}
  SupportTicket? submitSupportTicket({required String subject,required String body,String kind='شكوى',bool anonymous=false}){
    if(!canUseSupport || subject.trim().isEmpty || subject.trim().length>100 || body.trim().isEmpty || body.trim().length>3000 || !['شكوى','اقتراح','طلب دعم'].contains(kind))return null;
    final id='support_${DateTime.now().microsecondsSinceEpoch}_${++_supportSequence}';
    final t=SupportTicket(id:id,reference:'SUP-${_supportSequence.toString().padLeft(4,'0')}',subject:subject.trim(),body:body.trim(),kind:kind,anonymous:anonymous,submitterLabel:anonymous?'مرسل مجهول':(userName.trim().isEmpty?roleName:userName));
    _supportOwners[id]=actorId;_supportTickets.insert(0,t);notifyListeners();return t;
  }
  bool replySupportTicket(String id,String body){final t=supportTicket(id);if(t==null || body.trim().isEmpty || body.trim().length>3000)return false;t._replies.add(SupportReply(body.trim(),role==UserRole.admin));if(role!=UserRole.admin && t._status=='تم الحل')t._status='قيد المتابعة';notifyListeners();return true;}
  bool setSupportStatus(String id,String status){if(role!=UserRole.admin || !['جديدة','قيد المتابعة','تم الحل'].contains(status))return false;final t=supportTicket(id);if(t==null)return false;t._status=status;notifyListeners();return true;}
  UserRole _role = UserRole.none;
  /// دورة الدخول اللي اتثبتت فيها الصلاحية الحالية. أي تغيير دخول حقيقي بيزوّد رقم الدورة،
  /// فالشاشات الحساسة تقارن الرقم بالحالي وترفض صلاحية اتثبتت لحساب قديم بدل ما تشتغل بيها.
  int get roleEpoch => _roleEpoch;
  int _roleEpoch = 0;
  UserRole get role => _role;
  set role(UserRole v) {
    final epoch = AuthEpoch.currentEpoch;
    if (v != UserRole.admin || _role != v || _roleEpoch != epoch) {
      clearRegistrationReviewState();
    }
    _role = v;
    _roleEpoch = epoch;
  }

  /// استرجاع دور سابق برقم دورته الأصلية معًا (بيستخدمه demo seed بس). استرجاع الدور لوحده
  /// بالـ setter كان بيعيد ختم صلاحية قديمة برقم الدورة الحالي، فيديها صلاحية جديدة غير مستحقة.
  void restoreRole(UserRole v, int epoch) {
    if (v != UserRole.admin || _role != v || _roleEpoch != epoch) clearRegistrationReviewState();
    _role = v;
    _roleEpoch = epoch;
  }
  bool get canManagePlatform => role == UserRole.admin || role == UserRole.teacher || role == UserRole.assistant;

  /// الدور الإداري مؤكَّد من الـcustom claim الموقّع (توكن متجدد إجباريًا).
  /// ده بيخلي المدير يتعرف حتى لو قراءة users/{uid} فشلت (حصة Firestore/انقطاع).
  bool adminByClaim = false;

  /// المدير بس اللي القفل بيتعداه: كل الدروس مفتوحة له في كل الكورسات.
  /// المدرّس والمساعد وولي الأمر والطالب بيمشوا بالترتيب (قرار محمد 2026-12-07).
  bool get adminUnlocked => role == UserRole.admin || adminByClaim;
  final Map<String,String> _identityRoots = {};
  String get actorId => _identityRoots[currentEmail] ?? currentEmail;

  /// uid بتاع فايربيس لأي إيميل (نفس اللي [actorId] بيرجّعه للحساب الحالي).
  /// بيتستخدم لما محتاجين نبعت قايمة طلاب بـ uid بتاعهم مش بإيميلهم.
  String uidForEmail(String email) => _identityRoots[email] ?? email;

  /// موافقة الطالب على ظهور اسمه وصورته في قسم أوائل الطلبة بالرئيسية (من صفحة حسابي).
  bool setTopOptIn(bool v){if(role!=UserRole.student||!accounts.containsKey(currentEmail))return false;if(v){accounts[currentEmail]!['topOptIn']='true';}else{accounts[currentEmail]!.remove('topOptIn');}notifyListeners();return true;}

  /// مرشحو أوائل الطلبة: متوسط نسب الامتحانات المسلّمة لكل طالب مع حالة موافقته على الظهور. للإدارة فقط.
  List<({String studentId, String name, String? photoUrl, int pct, int exams, bool consented})> topStudentCandidates() {
    if (!canManagePlatform) return const [];
    final works = {for (final w in _scheduledWorks) w.id: w};
    final sums = <String, int>{}; final counts = <String, int>{}; final names = <String, String>{};
    for (final a in _workAttempts.where((a) => a.submitted && a.grade != null)) {
      final w = works[a.workId];
      if (w == null || w.kind != 'exam' || w.questions.isEmpty) continue;
      if (isExamV2(w.scoringPolicy) && (!a.scoreFinalFor(w) || w.scoredTotal < 1)) continue;
      sums[a.studentId] = (sums[a.studentId] ?? 0) + (a.grade! * 100 / w.scoredTotal).round();
      counts[a.studentId] = (counts[a.studentId] ?? 0) + 1;
      if (a.name.trim().isNotEmpty) names[a.studentId] = a.name;
    }
    final out = <({String studentId, String name, String? photoUrl, int pct, int exams, bool consented})>[];
    for (final e in counts.entries) {
      final email = accounts.keys.where((k) => (_identityRoots[k] ?? k) == e.key).firstOrNull;
      final acc = email == null ? null : accounts[email];
      out.add((studentId: e.key, name: names[e.key] ?? ('${acc?['name'] ?? 'طالب'}'), photoUrl: acc?['photoUrl'] as String?, pct: (sums[e.key]! / e.value).round(), exams: e.value, consented: acc?['topOptIn'] == 'true' || acc?['topOptIn'] == true));
    }
    out.sort((a, b) => b.pct.compareTo(a.pct));
    return out;
  }
  /// بريد المدرّس المرتبط بالمساعد (يتحفظ في مستند المستخدم على Firestore).
  String get linkedTeacherEmail => role == UserRole.assistant ? (accounts[currentEmail]?['teacherEmail'] ?? '') : '';
  bool canManageOwned(String owner) => role == UserRole.admin || (role == UserRole.teacher && actorId.isNotEmpty && owner == actorId) || (role == UserRole.assistant && actorId.isNotEmpty && (owner == actorId || (linkedTeacherEmail.isNotEmpty && owner == linkedTeacherEmail)));
  /// مالك المحتوى الجديد: المساعد المرتبط بمدرّس يرفع المحتوى باسم مدرّسه ليظهر ضمن محتواه.
  String get contentOwnerId => (role == UserRole.assistant && linkedTeacherEmail.isNotEmpty) ? linkedTeacherEmail : actorId;
  /// معرّف ملف المدرّس الذي يُنسب إليه المحتوى: للمساعد ملف مدرّسه المرتبط.
  String? contentTeacherId() => role == UserRole.assistant ? teachers.where((t)=>t.ownerId==linkedTeacherEmail).firstOrNull?.id : ownTeacherId();
  String _teacherLinkEmail(String key){final t=teachers.where((t)=>t.id==key).firstOrNull;if(t!=null)return t.ownerId;return key.contains('@')?key:'';}
  final List<PostAttachment> homeImages = [];
  final List<PostAttachment> galleryImages = [];
  final List<PostAttachment> partnerLogos = [];
  bool setGalleryImages(List<PostAttachment> files) { if (role != UserRole.admin) return false; galleryImages..clear()..addAll(files); notifyListeners(); return true; }
  bool setPartnerLogos(List<PostAttachment> files) { if (role != UserRole.admin) return false; partnerLogos..clear()..addAll(files); notifyListeners(); return true; }
  bool setHomeImages(List<PostAttachment> files) { if (role != UserRole.admin) return false; homeImages..clear()..addAll(files); notifyListeners(); return true; }
  final Map<String, Set<String>> teacherStudents = {};
  bool assignStudent(String teacherId, String email) {
    if(role!=UserRole.admin)return false;
    final teachersFound = teachers.where((t) => t.id == teacherId);
    if (teachersFound.isEmpty || !canManageOwned(teachersFound.first.ownerId) || accounts[email]?['role'] != 'student') return false;
    teacherStudents.putIfAbsent(teacherId, () => {}).add(email); notifyListeners(); return true;
  }
  bool removeStudent(String email) {
    if (role == UserRole.admin && accounts[email]?['role']=='student') {
      accounts.remove(email);_localPasswordHashes.remove(email);_localPasswordSalts.remove(email);profilePhotos.remove(email);
      for(final members in teacherStudents.values){members.remove(email);}notifyListeners();return true;
    }
    if((role!=UserRole.teacher&&role!=UserRole.assistant) || actorId.isEmpty)return false;
    var changed=false;
    for(final id in {...teachers.where((t)=>t.ownerId==contentOwnerId).map((t)=>t.id), contentOwnerId}){changed=(teacherStudents[id]?.remove(email)??false)||changed;}
    if(changed)notifyListeners();return changed;
  }
  /// حذف حساب كامل: بياناته من المنصة + أرشفة مستنده على السيرفر لمنع دخوله.
  /// سجل Firebase Auth نفسه لا يمكن حذفه من التطبيق (يحتاج لوحة التحكم).
  /// سبب آخر فشل في deleteAccountFully (للعرض في رسالة الحفظ، زي المدرّس).
  String lastStudentDeleteReason = '';
  Future<bool> deleteAccountFully(String email) async {
    lastStudentDeleteReason = '';
    if (role != UserRole.admin) { lastStudentDeleteReason='not-admin'; return false; }
    final acc = accounts[email];
    if (acc == null) { lastStudentDeleteReason='student-missing'; return false; }
    if (acc['role'] != 'student') { lastStudentDeleteReason='not-student'; return false; }
    if (!CloudBackend.signedIn) { lastStudentDeleteReason='no-session'; return false; }
    final sessionUid = CloudBackend.uid, sessionEmail = currentEmail;
    if (!await CloudBackend.archiveUserConfirmed(email).timeout(const Duration(seconds: 25),onTimeout:(){lastStudentDeleteReason='timeout';return false;})) {
      if (lastStudentDeleteReason.isEmpty) lastStudentDeleteReason='not-confirmed-by-server';
      return false;
    }
    if (CloudBackend.uid != sessionUid || currentEmail != sessionEmail || role != UserRole.admin) { lastStudentDeleteReason='session-changed'; return false; }
    _archivedAccountEmails.add(email);
    accounts.remove(email);
    _localPasswordHashes.remove(email);
    _localPasswordSalts.remove(email);
    profilePhotos.remove(email);
    for (final members in teacherStudents.values) { members.remove(email); }
    notifyListeners();
    return true;
  }

  bool deleteManagedContent(Object item) {
    if(role!=UserRole.admin)return false;
    bool removed=false;
    if(item is Novel){removed=novels.remove(item);if(removed)unawaited(CloudBackend.archiveDoc('novels',novelTargetId(item)));}
    else if(item is Book){removed=books.remove(item);localCodes.removeWhere((c)=>c.content==item.title);if(removed)unawaited(CloudBackend.archiveDoc('books',bookTargetId(item)));}
    else if(item is AcademyCourse){removed=courses.remove(item);localCodes.removeWhere((c)=>c.content==item.title);if(removed)unawaited(CloudBackend.archiveDoc('courses',item.id));}
    else if(item is Lesson){if(courses.any((c)=>c.lessons.contains(item)))return false;removed=lessons.remove(item);if(removed)unawaited(CloudBackend.archiveDoc('lessons',lessonTargetId(item)));}
    else if(item is BankQuestion){if(bankExamQuestions.values.any((qs)=>qs.contains(item)))return false;removed=bankQuestions.remove(item);if(removed)unawaited(CloudBackend.archiveDoc('bank_questions',item.id));}
    else if(item is NewsPost){removed=newsPosts.remove(item);notifications.removeWhere((n)=>n.postId==item.id);if(removed)unawaited(CloudBackend.archiveDoc('news',item.id));}
    if(removed)notifyListeners();return removed;
  }
  /// رمز سبب آخر فشل في deleteTeacher (للعرض في رسالة الحفظ).
  String lastTeacherDeleteReason = '';
  Future<bool> deleteTeacher(String id) async {
    lastTeacherDeleteReason = '';
    if(role!=UserRole.admin){lastTeacherDeleteReason='not-admin';return false;}
    if(!teachers.any((t)=>t.id==id)){lastTeacherDeleteReason='teacher-missing';return false;}
    // كورسات المدرّس لا تمنع الإخفاء: تبقى ظاهرة والبيانات محفوظة.
    final teacher = teachers.firstWhere((t)=>t.id==id);
    if (accounts[teacher.ownerId]?['role'] == 'admin') { lastTeacherDeleteReason='admin-owner'; return false; }
    if (!CloudBackend.signedIn) { lastTeacherDeleteReason='no-session'; return false; }
    final sessionUid = CloudBackend.uid, sessionEmail = currentEmail;
    if (!await CloudBackend.archiveTeacherConfirmed(id).timeout(const Duration(seconds: 25),onTimeout:(){CloudBackend.teacherDeleteReason='timeout';return false;})) { lastTeacherDeleteReason = CloudBackend.teacherDeleteReason.isEmpty ? 'error' : CloudBackend.teacherDeleteReason; return false; }
    if (CloudBackend.uid != sessionUid || currentEmail != sessionEmail || role != UserRole.admin) { lastTeacherDeleteReason='session-changed'; return false; }
    // منع الدخول: أرشفة حساب المدرّس نفسه على السيرفر. الكورسات والدروس ما بتتمسحش
    // (قاعدة المالك: المدرّس يتشال وكورساته تفضل ببياناتها).
    final ownerEmail = teacher.ownerId.trim();
    if (ownerEmail.isNotEmpty) {
      final blocked = await CloudBackend.archiveTeacherAccountConfirmed(ownerEmail)
          .timeout(const Duration(seconds: 25), onTimeout: () => false);
      if (!blocked) { lastTeacherDeleteReason='account-not-archived'; return false; }
      if (CloudBackend.uid != sessionUid || currentEmail != sessionEmail || role != UserRole.admin) { lastTeacherDeleteReason='session-changed'; return false; }
    }
    _archivedTeacherIds.add(id);
    _archivedTeacherOwners.add(teacher.ownerId);
    teachers.removeWhere((t)=>t.id==id);teacherStudents.remove(id);notifyListeners();return true;
  }
  bool addStudentRecord(String name,String email) {
    final e=email.trim().toLowerCase();
    if(!canManagePlatform || name.trim().isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e))return false;
    if(accounts.containsKey(e))return false;
    if((role==UserRole.teacher||role==UserRole.assistant) && actorId.isEmpty)return false;
    accounts[e]={'name':name.trim(),'email':e,'role':'student'};
    if(role==UserRole.teacher||role==UserRole.assistant){final id=role==UserRole.assistant?(contentTeacherId()??linkedTeacherEmail):ownTeacherId();if(id==null||id.isEmpty){accounts.remove(e);return false;}teacherStudents.putIfAbsent(id,()=>{}).add(e);}
    notifyListeners();return true;
  }
  final Set<String> _archivedAccountEmails = {};
  final Set<String> _archivedTeacherIds = {};
  final Set<String> _archivedTeacherOwners = {};
  String? ownTeacherId() {
    if (role != UserRole.teacher || actorId.isEmpty) return null;
    if (_archivedTeacherOwners.contains(actorId)) return null;
    final own = teachers.where((t) => t.ownerId == actorId);
    if (own.isNotEmpty) return own.first.id;
    final id = 'teacher_$actorId';
    teachers.add(AcademyTeacher(id:id, ownerId:actorId, name:userName, subject:studentProfile['subject'] ?? 'غير محدد', createdAt:DateTime.now().microsecondsSinceEpoch));
    return id;
  }
  final List<LocalCodesFile> localCodeFiles = [];
  final List<({String code, String ownerId, String content})> localCodes = [];
  final List<ContentSale> sales = [];
  final Map<String,LessonRating> lessonRatings = {};
  bool rateLesson(Lesson l,int stars,{String? viaCourseId}){
    if(role!=UserRole.student||actorId.isEmpty||stars<1||stars>5)return false;
    if(viaCourseId==null?(!lessons.contains(l)||!canOpenLesson(l)):!_grantsCourseAccess(viaCourseId,l))return false;
    lessonRatings[_ratingKey(l,viaCourseId,actorId)]=LessonRating(lessonTitle:l.title,ownerId:l.ownerId,studentEmail:actorId,courseId:viaCourseId??'',lessonId:viaCourseId==null?'':lessonTargetId(l),stars:stars,time:DateTime.now());
    notifyListeners();return true;
  }
  int? myLessonRating(Lesson l,{String? viaCourseId})=>lessonRatings[_ratingKey(l,viaCourseId,actorId)]?.stars;
  ({double avg,int count}) lessonRatingSummary(Lesson l,{String? viaCourseId}){
    // نفس العزل للتقييمات: ملخص الدرس القديم يستثني أي تقييم مربوط بكورس/جزء
    // (courseId غير فارغ)، وتاريخ التقييمات القديم بالعنوان يبقى كما هو.
    final rs=viaCourseId==null
        ?lessonRatings.values.where((r)=>r.ownerId==l.ownerId&&r.courseId.isEmpty&&r.lessonTitle==l.title).toList()
        :lessonRatings.values.where((r)=>r.ownerId==l.ownerId&&r.courseId==viaCourseId&&r.lessonId==lessonTargetId(l)).toList();
    if(rs.isEmpty)return (avg:0,count:0);
    return (avg:rs.fold<int>(0,(t,r)=>t+r.stars)/rs.length,count:rs.length);
  }
  List<LessonRating> get visibleLessonRatings=>lessonRatings.values.where((r)=>canManageOwned(r.ownerId)).toList();
  final List<LessonQuestion> lessonQuestions = [];
  LessonQuestion applyServerQuestion(Map<String,dynamic> r){
    final d=Map<String,dynamic>.from(r['question'] as Map);final id='${r['id']}';
    final q=LessonQuestion(id:id,lessonId:d['lessonId']??'',courseId:d['courseId']??'',lessonTitle:d['lessonTitle']??'',ownerId:d['ownerId']??'',studentEmail:d['studentEmail']??'',studentName:d['studentName']??'',text:d['text']??'',time:DateTime.parse(d['time']).toLocal(),answered:d['answered']==true,answer:d['answer']??'',answeredBy:d['answeredBy']??'',answerTime:DateTime.tryParse(d['answerTime']??'')?.toLocal());
    lessonQuestions.removeWhere((old)=>old.id==id);lessonQuestions.add(q);notifyListeners();return q;
  }
  Future<bool> askLessonQuestionCloud(Lesson l,String text,{String? viaCourseId})async{
    if(!CloudBackend.signedIn)return askLessonQuestion(l,text,viaCourseId:viaCourseId);
    if(role!=UserRole.student||text.trim().isEmpty||text.length>3000)return false;
    if(viaCourseId==null?!canOpenLesson(l):!_grantsCourseAccess(viaCourseId,l))return false;
    applyServerQuestion(await WorkCloud.call('questions/ask',{'lessonId':lessonTargetId(l),if(viaCourseId!=null)'courseId':viaCourseId,'requestId':'q_${md5.convert(utf8.encode(lessonTargetId(l)+'|'+text.trim()))}','text':text}));return true;
  }
  Future<bool> answerLessonQuestionCloud(LessonQuestion q,String text)async{
    if(!CloudBackend.signedIn)return answerLessonQuestion(q,text);
    if(!canManageOwned(q.ownerId)||q.id.isEmpty||text.trim().isEmpty||text.length>3000)return false;
    applyServerQuestion(await WorkCloud.call('questions/answer',{'questionId':q.id,'text':text}));return true;
  }
  bool askLessonQuestion(Lesson l,String text,{String? viaCourseId}){
    final t=text.trim();
    if(role!=UserRole.student||actorId.isEmpty||t.isEmpty)return false;
    if(viaCourseId==null?(!lessons.contains(l)||!canOpenLesson(l)):!_grantsCourseAccess(viaCourseId,l))return false;
    lessonQuestions.add(LessonQuestion(lessonId:viaCourseId==null?'':lessonTargetId(l),courseId:viaCourseId??'',lessonTitle:l.title,ownerId:l.ownerId,studentEmail:actorId,studentName:userName,text:t,time:DateTime.now()));
    notifyListeners();return true;
  }
  bool answerLessonQuestion(LessonQuestion q,String answer){
    final a=answer.trim();
    if(!canManageOwned(q.ownerId)||a.isEmpty)return false;
    q.answered=true;q.answer=a;q.answeredBy=userName;q.answerTime=DateTime.now();
    notifyListeners();return true;
  }
  List<LessonQuestion> questionsForLesson(Lesson l,{String? viaCourseId})=>lessonQuestions.where((q){
    if(q.ownerId!=l.ownerId||!(canManageOwned(q.ownerId)||q.studentEmail==actorId))return false;
    // المسار القديم (بلا كورس): سجلات الأجزاء تحمل courseId دائمًا ولا تُطابَق بالعنوان
    // هنا أبدًا — عنوان جزء يساوي عنوان درس قديم لا ينقل تاريخ الأسئلة بين المسارين.
    if(viaCourseId==null)return q.courseId.isEmpty&&q.lessonTitle==l.title;
    // مسار الأجزاء: مطابقة صارمة بمعرّف الكورس والجزء الدائم — عقد EB4 يخزّن courseId دائمًا
    // في أسئلة الأجزاء، ولا يُقبل أي سجل بلا نطاق كورس صريح (لا استثناء فارغ).
    return q.lessonId==lessonTargetId(l)&&q.courseId==viaCourseId;
  }).toList();
  List<LessonQuestion> get visibleLessonQuestions=>lessonQuestions.where((q)=>canManageOwned(q.ownerId)).toList();
  void _recordSale(String kind,String itemId,String itemTitle,String ownerId,double price,String code){
    sales.add(ContentSale(kind:kind,itemId:itemId,itemTitle:itemTitle,ownerId:ownerId,studentEmail:actorId,code:code,price:price,time:DateTime.now()));
  }
  List<ContentSale> get visibleSales=>sales.where((s)=>canManageOwned(s.ownerId)).toList();
  double get visibleRevenue=>visibleSales.fold(0.0,(t,s)=>t+s.price);
  List<({String code, String ownerId, String content})> get visibleCodes => localCodes.where((c) => canManageOwned(c.ownerId)).toList();
  final Map<String,Object> _otherCodeTargets={};
  final Map<String,Set<String>> _otherContentAccess={};
  String _contentKey(Object item)=>item is Lesson?lessonTargetId(item):item is Book?bookTargetId(item):'\$item';
  String bookTargetId(Book b)=>b.id.isNotEmpty?b.id:'book_${b.title.hashCode}';
  String novelTargetId(Novel n)=>n.id.isNotEmpty?n.id:'novel_${n.title.hashCode}';
  String lessonTargetId(Lesson l)=>l.id.isNotEmpty?l.id:'lesson_${l.ownerId.hashCode}_${l.title.hashCode}';
  /// تحقق وقت الكتابة من ادعاء الوصول عبر كورس: الكورس موجود ونفس مالك الدرس ومفتوح
  /// لهذا الحساب فعلًا (canOpenCourse) والدرس جزء منه بمعرّف دائم مُثبَّت. جزء قديم بلا
  /// معرّف مُثبَّت لا يمنح وصولًا للتقييم أو الأسئلة إطلاقًا — لا هوية مولّدة عند القراءة.
  bool _grantsCourseAccess(String? courseId, Lesson l){
    if(courseId==null)return false;
    final tid=lessonTargetId(l);
    for(final c in courses){
      if(c.id!=courseId||c.ownerId!=l.ownerId||!canOpenCourse(c))continue;
      if(c.parts.any((p)=>p.id.isNotEmpty&&p.id==tid))return true;
    }
    return false;
  }
  bool grantsCourseLessonAccess(String? courseId, Lesson l)=>_grantsCourseAccess(courseId,l);
  String _ratingKey(Lesson l,String? viaCourseId,String actor)=>viaCourseId==null?'${l.ownerId}|${l.title}|$actor':'${l.ownerId}|$viaCourseId|${lessonTargetId(l)}|$actor';
  List<String> _serverUnlocks=[];
  /// روابط المحتوى المدفوع المعروفة محليًا لحساب الطاقم (صاحب المحتوى). تُملأ عند الحفظ/الرفع وتُستخدم لملء ما تخفيه السحابة.
  final Map<String,String> _secretLinks={};
  String _localSecretLink(String key)=>canManagePlatform?_secretLinks[key]??'':'';
  void noteSecretLink(String key,String link){if(link.isNotEmpty)_secretLinks[key]=link;}

  /// جلب رابط محتوى مدفوع من سيرفر المنصة بعد التحقق من صلاحية الفتح. يرجع null عند الفشل.
  final Map<String,String> _contentOpenCache={};
  /// أهداف الكتب المدفوعة التي تأكّد تخزين رابط PDF الخاص بها في content_secrets هذا الجهاز؛ لا يُحذف الرابط من مستند الكتاب إلا بعد هذا التأكيد.
  final Set<String> _confirmedBookSecrets={};
  final Set<String> _confirmedNovelSecrets={};
  Future<String?> fetchContentLink(String kind,String targetId,[String subId='']) async {
    final key='$kind:$targetId:$subId';
    final cached=_contentOpenCache[key]??_secretLinks['$kind:$targetId${subId.isEmpty?'':':$subId'}'];
    if(cached!=null&&cached.isNotEmpty)return cached;
    try{final j=await WorkCloud.call('content/open',{'kind':kind,'targetId':targetId,'subId':subId});final l='${j['link']??''}';if(l.isNotEmpty){_contentOpenCache[key]=l;return l;}}catch(_){}
    return null;
  }

  /// رفع روابط المحتوى المدفوع المملوكة لهذا الحساب إلى تخزين السيرفر (content_secrets). تُستدعى قبل دفع المزامنة.
  Future<void> pushContentSecrets() async {
    if(!canManagePlatform||!CloudBackend.signedIn)return;
    int fails=0;
    for(final l in lessons){
      if(!l.paid||l.link.isEmpty||!canManageOwned(l.ownerId))continue;
      noteSecretLink('lesson:${lessonTargetId(l)}',l.link);
      try{await WorkCloud.call('content/secret',{'kind':'lesson','targetId':lessonTargetId(l),'items':{'':{'link':l.link,'sourceType':l.sourceType}}});}catch(_){fails++;}
    }
    for(final b in books){
      if(!b.paid||!canManageOwned(b.ownerId))continue;
      final pdf=b.attachments.where((a)=>a.kind=='pdf'&&(a.url??'').isNotEmpty);
      if(pdf.isEmpty)continue;
      try{await WorkCloud.call('content/secret',{'kind':'book','targetId':bookTargetId(b),'items':{'':{'link':pdf.first.url!,'sourceType':'pdf'}}});_confirmedBookSecrets.add(bookTargetId(b));}catch(_){fails++;}
    }
    for(final n in novels){
      if(!n.paid)continue;
      final pdf=n.attachments.where((a)=>a.kind=='pdf'&&(a.url??'').isNotEmpty);
      if(pdf.isEmpty)continue;
      try{await WorkCloud.call('content/secret',{'kind':'novel','targetId':novelTargetId(n),'items':{'':{'link':pdf.first.url!,'sourceType':'pdf'}}});_confirmedNovelSecrets.add(novelTargetId(n));}catch(_){fails++;}
    }
    for(final c in courses){
      if(!canManageOwned(c.ownerId))continue;
      final items=<String,dynamic>{};
      for(var i=0;i<c.lessons.length;i++){final l=c.lessons[i];if(!l.paid||l.link.isEmpty)continue;final sub=l.id.isNotEmpty?l.id:'$i';noteSecretLink('course:${c.id}:$sub',l.link);items[sub]={'link':l.link,'sourceType':l.sourceType};}
      if(items.isEmpty)continue;
      try{await WorkCloud.call('content/secret',{'kind':'course','targetId':c.id,'items':items});}catch(_){fails++;}
    }
    if(fails>0)throw StateError('فشل تأمين $fails رابط محتوى مدفوع - سيُعاد المحاولة');
  }

  /// تطبيق فتحات المحتوى المحفوظة على السيرفر (users/{uid}.unlocks) للحساب الحالي.
  void applyUnlocks(List<dynamic> raw){
    _serverUnlocks=[for(final e in raw)'$e'];
    // لقطة السيرفر هي المرجع لأكواد الصفوف: تُستبدل مجموعة الحساب الحالي بالكامل
    // حتى لو جاءت فارغة — لا تبقى فتوحات قديمة بعد استبدال/إزالة سيرفرية.
    if (actorId.isNotEmpty) {
      final fromServer = <String>{};
      for (final s in _serverUnlocks) {
        final i = s.indexOf(':');
        if (i > 0 && s.substring(0, i) == 'grade') fromServer.add(s.substring(i + 1));
      }
      final prev = _gradeAccess[actorId] ?? const <String>{};
      final changed = prev.length != fromServer.length || !prev.containsAll(fromServer);
      _gradeAccess[actorId] = fromServer;
      // «تعلّم البرمجة»: نفس اللقطة ونفس قاعدة الاستبدال الكامل (فارغة = إلغاء).
      final learnFromServer = <String>{};
      for (final s in _serverUnlocks) {
        final i = s.indexOf(':');
        if (i > 0 && s.substring(0, i) == 'learn') learnFromServer.add(s.substring(i + 1));
      }
      final prevLearn = _learnAccess[actorId] ?? const <String>{};
      final learnChanged = prevLearn.length != learnFromServer.length || !prevLearn.containsAll(learnFromServer);
      _learnAccess[actorId] = learnFromServer;
      // إشعار الإلغاء أيضًا: لقطة فارغة تمحو فتوحات محلية وتستوجب إعادة بناء.
      if (changed || learnChanged) notifyListeners();
    }
    _applyServerUnlocks();
  }
  void _applyServerUnlocks(){
    if(actorId.isEmpty||_serverUnlocks.isEmpty)return;
    var changed=false;
    for(final s in _serverUnlocks){
      final i=s.indexOf(':');if(i<=0)continue;
      final kind=s.substring(0,i),target=s.substring(i+1);
      if(kind=='course'){for(final c in courses){if(c.id==target){if(!(_courseAccess[actorId]?.contains(c.id)??false)){_courseAccess.putIfAbsent(actorId,()=>{}).add(c.id);changed=true;}break;}}}
      else if(kind=='book'){for(final b in books){if(bookTargetId(b)==target){if(!(_otherContentAccess[bookTargetId(b)]?.contains(actorId)??false)){_otherContentAccess.putIfAbsent(bookTargetId(b),()=>{}).add(actorId);changed=true;}break;}}}
      else if(kind=='lesson'){for(final l in lessons){if(lessonTargetId(l)==target){if(!(_otherContentAccess[lessonTargetId(l)]?.contains(actorId)??false)){_otherContentAccess.putIfAbsent(lessonTargetId(l),()=>{}).add(actorId);changed=true;}break;}}}
      else if(kind=='grade'){if(!(_gradeAccess[actorId]?.contains(target)??false)){_gradeAccess.putIfAbsent(actorId,()=>{}).add(target);changed=true;}}
      else if(kind=='learn'){if(!(_learnAccess[actorId]?.contains(target)??false)){_learnAccess.putIfAbsent(actorId,()=>{}).add(target);changed=true;}}
    }
    if(changed)notifyListeners();
  }
  bool canOpenLesson(Lesson l)=>lessons.any((x)=>lessonTargetId(x)==lessonTargetId(l))&&(!l.paid||canManageOwned(l.ownerId)||(role==UserRole.student&&(_otherContentAccess[lessonTargetId(l)]?.contains(actorId)??false)));
  bool redeemContentCode(Object item,String input){
    if(item is AcademyCourse)return redeemCourseCode(item,input);
    if(role!=UserRole.student||actorId.isEmpty)return false;final code=input.trim().toUpperCase();if(_otherCodeTargets[code]!=item)return false;
    if(item is Book&&(!books.contains(item)||item.saleType!='pdf'))return false;if(item is Lesson&&!lessons.contains(item))return false;
    final used=_courseCodeUsers[code];if(used!=null&&used!=actorId)return false;_courseCodeUsers[code]=actorId;_otherContentAccess.putIfAbsent(_contentKey(item),()=>{}).add(actorId);
    if(item is Book)_recordSale('كتاب',item.title,item.title,item.ownerId,item.price,code);
    if(item is Lesson)_recordSale('درس',item.title,item.title,item.ownerId,0,code);
    notifyListeners();return true;
  }
  // توليد الأكواد عبر السيرفر فقط: التحقق من الملكية وتسجيل كل الأكواد ذريًا هناك؛ لا PDF بدون تسجيل مؤكد.
  Future<bool> generateContentCodes(Object item,int count,{DateTime? expiresAt}) async {
    if(item is AcademyCourse)return createCourseAccessCodes(item,count,expiresAt:expiresAt);
    final owner=item is Book?item.ownerId:item is Lesson?item.ownerId:null;
    final exists=item is Book?books.contains(item):item is Lesson?lessons.contains(item):false;
    if(!exists||owner==null||!canManagePlatform||actorId.isEmpty||!canManageOwned(owner)||count<1||count>500)return false;
    final title=item is Book?item.title:(item as Lesson).title;
    final kind=item is Book?'book':'lesson';
    final targetId=item is Book?bookTargetId(item):lessonTargetId(item as Lesson);
    List<dynamic> codes;
    try{final j=await WorkCloud.call('codes/generate',{'kind':kind,'targetId':targetId,'count':count,if(expiresAt!=null)'expiresAt':expiresAt.toUtc().toIso8601String()});codes=(j['codes'] as List?)??[];}catch(_){return false;}
    if(codes.length!=count)return false;
    for(final c in codes){final code='$c';localCodes.add((code:code,ownerId:owner,content:title));_otherCodeTargets[code]=item;}
    notifyListeners();return true;
  }
  Future<bool> createLocalCodes(String content, int count) async {
    if (!canManagePlatform || actorId.isEmpty || count < 1 || count > 50) return false;
    final ownBooks = books.where((b) => b.title == content && canManageOwned(b.ownerId));
    final ownCourses = courses.where((c) => c.title == content && canManageOwned(c.ownerId));
    if (ownBooks.isEmpty && ownCourses.isEmpty) return false;
    if(ownBooks.isEmpty&&ownCourses.length>1)return false;
    if(ownBooks.isEmpty&&ownCourses.length==1)return createCourseAccessCodes(ownCourses.single,count);
    if(ownBooks.isEmpty&&ownCourses.length>1)return false;
    final contentOwner = ownBooks.isNotEmpty ? ownBooks.first.ownerId : ownCourses.first.ownerId;
    for (var i=0;i<count;i++) { localCodes.add((code:'SM-${List.generate(12, (_) => Random.secure().nextInt(16).toRadixString(16)).join().toUpperCase()}', ownerId:contentOwner, content:content)); }
    notifyListeners(); return true;
  }
  String userName = '';
  String currentEmail = '';
  final Map<String, Uint8List> profilePhotos = {};
  Uint8List? get profilePhoto => profilePhotos[currentEmail];
  String? get profilePhotoUrl=>sameSiteUrl(accounts[currentEmail]?['photoUrl']);

  /// ملف الطالب كما هيتخزن في Firestore: users/{uid}
  Map<String, String> studentProfile = {};

  /// كتب المتجر - بتتقري من Firestore: collection books
  final List<Book> books = [];
  final Set<Book> _bookDemoAccess = {};
  /// كتبي: الكتب المدفوعة اللي الطالب فعّلها بكود (أو فتحها بكود التجربة).
  List<Book> get myBooks => newestFirstById(role == UserRole.student ? books.where((b) => b.saleType == 'pdf' && ((b.paid && b.price > 0 && canReadBook(b)) || (b.demo && _bookDemoAccess.contains(b)))).toList() : <Book>[], (b) => b.id);
  // المدير يفتح كل كتب متجر الكتب مجانًا وبلا كود (قاعدة المالك) — لا يشمل الروايات.
  // البوابة بتعتمد adminUnlocked (الدور أو الـclaim الموقّع) زي أقفال الدروس، عشان
  // فشل قراءة users/{uid} أو حصة Firestore ما يقفلش الكتب على المدير.
  bool canReadBook(Book b) => b.saleType == 'pdf' && ((adminUnlocked&&b is! Novel) || !b.paid || b.price == 0 || (role==UserRole.student&&(_otherContentAccess[bookTargetId(b)]?.contains(actorId)??false)) || (b.demo && _bookDemoAccess.contains(b)));
  bool unlockDemoBook(Book b, String code) {
    if (!b.demo || b.demoPdfAsset.isEmpty || code.trim().toUpperCase() != 'SMARTECH-DEMO') return false;
    _bookDemoAccess.add(b);
    notifyListeners();
    return true;
  }
  final List<AcademyTeacher> teachers = [];
  final List<AcademyCourse> courses = [];
  bool validCourseUrl(String value,String type){
    if(value.isEmpty)return true;final u=Uri.tryParse(value);if(u==null||u.scheme!='https'||u.userInfo.isNotEmpty)return false;
    if(type=='pdf')return u.host=='drive.google.com'&&u.pathSegments.length>=3&&u.pathSegments[0]=='file'&&u.pathSegments[1]=='d'&&u.pathSegments[2].isNotEmpty;
    return ((u.host=='www.youtube.com'||u.host=='youtube.com'||u.host=='m.youtube.com')&&((u.path=='/watch'&&(u.queryParameters['v']??'').isNotEmpty)||(u.pathSegments.length>=2&&['shorts','embed','live'].contains(u.pathSegments[0]))))||(u.host=='youtu.be'&&u.pathSegments.isNotEmpty);
  }
  final Map<String,String> _courseCodeTargets={};
  final Map<String,String> _courseCodeUsers={};
  final Map<String,Set<String>> _courseAccess={};
  bool canOpenCourse(AcademyCourse c)=>canManageOwned(c.ownerId)||(role==UserRole.student&&actorId.isNotEmpty&&(_courseAccess[actorId]?.contains(c.id)??false));
  bool canOpenCourseLesson(AcademyCourse c,Lesson l)=>c.lessons.contains(l)&&(canOpenCourse(c)||(c.parts.isEmpty&&c.price<=0&&!l.paid));
  bool redeemCourseCode(AcademyCourse c,String code){
    final key=code.trim().toUpperCase();if(role!=UserRole.student||actorId.isEmpty||!courses.contains(c)||!c.published||!(c.teacherId.isEmpty||teachers.any((t)=>t.id==c.teacherId&&t.published))||_courseCodeTargets[key]!=c.id)return false;
    final used=_courseCodeUsers[key];if(used!=null&&used!=actorId)return false;
    _courseCodeUsers[key]=actorId;_courseAccess.putIfAbsent(actorId,()=>{}).add(c.id);_recordSale('كورس',c.id,c.title,c.ownerId,c.price,key);notifyListeners();return true;
  }
  String? localCodeCourseId(String code)=>canManagePlatform?_courseCodeTargets[code]:null;

  /// تاريخ تسجيل الحساب كما في مستند users/{uid} (يُكتب بختم السيرفر). يُقرأ فقط ولا يُعدَّل محليًا.
  DateTime? accountCreatedAt;
  /// أول دخول فعلي لقسم «تعلّم البرمجة» بختم السيرفر (users/{uid}.learnStartedAt).
  /// ده مرساة الـ٣ أيام المجانية — مش تاريخ تسجيل الحساب ومش أول تحميل للتطبيق.
  /// null = لسه ما فتحش القسم، فالتجربة كلها لسه قدامه.
  DateTime? learnStartedAt;
  DateTime? _learnStampAttempt;
  bool _learnStampInFlight = false;
  /// هل نجحنا نقرأ حالة ختم learnStartedAt من مستند الحساب مرة واحدة على الأقل في
  /// الجلسة دي؟ «مقروء وطلع فاضي» (أول دخول فعلي) ≠ «مقدرناش نقرأ» (عطل/كوتة/انقطاع).
  /// القرار بيمنع الفتح الصامت في الحالة التانية بس، وأول دخول بيفضل مفتوح.
  bool _learnStampRead = false;
  Timer? _tahdirTrialTimer;
  /// مرساة زمن السيرفر: ختم ملتقط + عداد رتيب (Stopwatch) للانقضاء منذ الالتقاط.
  /// ساعة الجهاز لا تدخل الحساب بعد أول عينة — رجوعها أو تقدمها لا يؤثر، والعداد
  /// الرتيب لا يرجع أبدًا. المرساة مربوطة بجلسة الحساب التي التقطتها: تبديل الحساب
  /// (حتى A→B بدون خروج صريح) يُسقطها متزامنًا — لا يرث حساب مرساة حساب آخر،
  /// ويُستخدم زمن الجهاز مؤقتًا حتى أول تحديث سيرفري للحساب الجديد.
  /// رفض وصول مؤكد للمناهج في هذه الجلسة (401/403، مستند غائب/غير مؤهل، دور غير
  /// معروف، تبديل حساب): يُفحص قبل استثناء المدير ولا يُرفع إلا بملف مؤهل طازج.
  bool _tahdirAccessDenied = false;
  bool _tahdirConfirmedDenied = false;
  DateTime? _tahdirAnchorServer;
  AuthSession? _tahdirAnchorSession;
  final Stopwatch _tahdirElapsed = Stopwatch();
  /// «الآن» الموثوق فقط: بلا مرساة سيرفر صالحة للجلسة الحالية = لا زمن موثوق
  /// (null) — لا رجوع صامت لساعة الجهاز قد يفتح أسبوعًا بلا سند.
  DateTime? get _tahdirTrustedNow {
    final a = _tahdirAnchorServer;
    final s = _tahdirAnchorSession;
    if (a == null || s == null || !s.valid) return null;
    return tahdirAnchoredNow(a, _tahdirElapsed.elapsed);
  }
  /// قبول مرساة يعيد جدولة مؤقّت الانتهاء فورًا بتاريخ التسجيل الموثوق الموجود
  /// (حتى لو قراءة المستند التالية فشلت) ويُشعر الشاشات: تصحيح المتبقي من 6 أيام
  /// لساعة لا ينتظر نجاح القراءة.
  void _anchorTahdirServerClock(DateTime serverStamp, {Duration preElapsed = Duration.zero}) {
    _tahdirAnchorServer = tahdirAdoptAnchor(serverStamp, preElapsed, _tahdirTrustedNow);
    _tahdirAnchorSession = AuthEpoch.capture();
    _tahdirElapsed..reset()..start();
    // إعادة الجدولة فقط بلا إشعار: الإشعار الواحد يأتي بعد تطبيق لقطة الصلاحية
    // المتماسكة، فلا تنفتح منحة أُلغيت سيرفريًا في نافذة بين المرساة والقراءة.
    _scheduleTahdirTrialExpiry();
  }
  /// إسقاط المرساة يلغي المؤقّت فورًا — لا مؤقّت يعمل على زمن غير موثوق.
  void _dropTahdirAnchor() {
    _tahdirAnchorServer = null;
    _tahdirAnchorSession = null;
    _tahdirElapsed..stop()..reset();
    _tahdirTrialTimer?.cancel();
    _tahdirTrialTimer = null;
  }
  /// تغيير دخول حقيقي (حتى A→B بدون خروج): إسقاط المرساة + تقديم جيل التحديث +
  /// فصل الرحلة الجارية — نتيجة A تُهمَل، وB يبدأ تحديثه الخاص فورًا ولا يرث
  /// رحلة ولا مرساة ولا مؤقّت A.
  void _onTahdirAuthChanged() {
    _tahdirConfirmedDenied = false;
    _dropTahdirAnchor();
    _tahdirRefreshGen++;
    _tahdirRefreshFlight = null;
    // تبديل حساب حقيقي: لا دور ولا فتح من الحساب السابق حتى ملف مؤهل طازج للجديد.
    _tahdirAccessDenied = true;
    learnStartedAt = null;
    _learnStampRead = false;
    _learnStampAttempt = null;
  }

  /// تحديث مركزي من السيرفر لصلاحية المناهج. مدمج (المركزي والقارئ يتقاسمان
  /// رحلة واحدة — لا كتابتان/قراءتان متزامنتان) ومتسلسل بجيل: نتيجة أقدم أو جلسة
  /// مبدّلة لا تُطبَّق أبدًا، فلا «إحياء» لفتح أُلغي سيرفريًا بلقطة متأخرة.
  /// سياسة النتائج: غياب مؤكد للمستند = إبطال فوري (إغلاق آمن)؛ انقطاع/فشل =
  /// إبقاء آخر حالة موثقة مع سبب محفوظ للتشخيص (لا ابتلاع صامت).
  int _tahdirRefreshGen = 0;
  Future<void>? _tahdirRefreshFlight;
  String _lastTahdirRefreshNote = '';
  String get lastTahdirRefreshNote => _lastTahdirRefreshNote;

  /// آخر تحديث فشل لأن السيرفر مشغول (كوتة قاعدة البيانات خلصت) — منفصل عن
  /// انقطاع الشبكة وعن مشكلة في الحساب، عشان نص البوابة يقول الحقيقة.
  bool _tahdirStoreBusy = false;
  bool get tahdirStoreBusy => _tahdirStoreBusy;

  Future<void> refreshTahdirAccessFromServer() {
    final f = _tahdirRefreshFlight;
    if (f != null) return f;
    final gen = ++_tahdirRefreshGen;
    late final Future<void> run;
    run = _refreshTahdirAccess(gen).whenComplete(() {
      if (identical(_tahdirRefreshFlight, run)) _tahdirRefreshFlight = null;
    });
    _tahdirRefreshFlight = run;
    return run;
  }

  /// إبطال مؤكد لصلاحية المناهج: علم جلسة + إسقاط المرساة والتاريخ والفتوحات
  /// بإشعار واحد — العلم يُفحص قبل استثناء المدير ويُرفع فقط بملف مؤهل طازج.
  void _denyTahdirAccess(String note) {
    _tahdirStoreBusy = false;
    _tahdirConfirmedDenied = true;
    _tahdirAccessDenied = true;
    _dropTahdirAnchor();
    setAccountCreatedAt(null);
    learnStartedAt = null;
    _learnStampRead = false;
    applyUnlocks(const []);
    _lastTahdirRefreshNote = note;
    notifyListeners();
  }

  Future<void> _refreshTahdirAccess(int gen) async {
    final session = AuthEpoch.capture();
    final authed = role != UserRole.none && CloudBackend.signedIn && session != null;
    bool stale() => gen != _tahdirRefreshGen || (session != null && !session.valid);
    DateTime? stamp;
    Stopwatch? sampleGap;
    var timeStatus = '';
    var docReason = '';
    final res = await tahdirRefreshDrive(
      authenticated: authed,
      stale: stale,
      sampleTimeStatus: () async {
        final t = await WorkCloud.serverTimeSample();
        stamp = t.stamp;
        timeStatus = t.status;
        sampleGap = Stopwatch()..start(); // فجوة الالتقاط→الاعتماد لا تمدّ الأسبوع
        return t.status;
      },
      fetchDoc: () async {
        final r = await CloudBackend.myUserDocFromServer();
        docReason = r.reason;
        return TahdirDocSnap(
          reachable: r.reachable,
          exists: r.exists,
          forbidden: r.reason.startsWith('forbidden:'),
          reason: r.reason,
          doc: r.doc ?? const <String, dynamic>{},
        );
      },
      onDeny: _denyTahdirAccess,
      onKeep: (n) => _lastTahdirRefreshNote = n,
    );
    _tahdirStoreBusy = timeStatus == 'busy' ||
        docReason.contains('resource-exhausted') ||
        docReason.contains('STORE_BUSY');
    if (stale() || res.decision == null) return;
    // تطبيق لقطة مقبولة بترتيب متماسك: يُرفع الرفض ويُصالَح الدور مع الطازج
    // الموثَّق، ثم التاريخ والفتوحات، ثم تُعتمد المرساة بفجوة الالتقاط.
    _tahdirAccessDenied = false;
    _tahdirConfirmedDenied = false;
    _tahdirStoreBusy = false;
    role = roleFromString(res.decision!.role);
    setAccountCreatedAt(res.doc['createdAt']);
    setLearnStartedAt(res.doc['learnStartedAt']);
    _learnStampRead = true; // قراءة ناجحة للمستند: حالة الختم بقت معروفة
    applyUnlocks(res.doc['unlocks'] is List ? res.doc['unlocks'] as List : const []);
    if (timeStatus == 'ok' && stamp != null) _anchorTahdirServerClock(stamp!, preElapsed: sampleGap!.elapsed);
    _lastTahdirRefreshNote = timeStatus == 'ok' ? 'ok' : 'ok(time-$timeStatus)';
    notifyListeners();
  }



  /// مراقبة دورة حياة التطبيق مركزيًا: عند الاستئناف يُعاد تقييم الصلاحية من
  /// بيانات السيرفر — إغلاق التطبيق وفتحه بعد انتهاء الأسبوع لا يُبقي المحتوى.
  bool _tahdirLifecycleBound = false;
  void _ensureTahdirLifecycle() {
    if (_tahdirLifecycleBound) return;
    _tahdirLifecycleBound = true;
    // إسقاط المرساة متزامنًا مع أي تغيير دخول حقيقي — قبل أي إشعار واجهة.
    AuthEpoch.registerInvalidator(_onTahdirAuthChanged);
    try {
      WidgetsBinding.instance.addObserver(_TahdirLifecycleObserver());
    } catch (_) {}
  }
  void setAccountCreatedAt(dynamic raw) {
    DateTime? v;
    if (raw is DateTime) { v = raw; }
    else if (raw == null) { v = null; }
    else {
      try { final d = (raw as dynamic).toDate(); v = d is DateTime ? d : null; }
      catch (_) { v = DateTime.tryParse('$raw'); }
    }
    accountCreatedAt = v;
    _scheduleTahdirTrialExpiry();
  }

  /// ختم أول دخول لقسم «تعلّم البرمجة» كما وصل من مستند المستخدم (Timestamp سيرفر).
  /// غياب الحقل على السيرفر **مش** بيمسح ختمًا محليًا مؤكدًا (ممكن يكون اتكتب بعد
  /// لحظة القراءة)؛ التبديل بين الحسابات والإبادة الصريحة بيمسحوه في مكانهم.
  void setLearnStartedAt(dynamic raw) {
    final v = CloudBackend.parseLearnStartedAt(raw);
    if (v == null || v == learnStartedAt) return;
    learnStartedAt = v;
    _scheduleTahdirTrialExpiry();
  }

  /// مؤقّت محدود واحد يُطلق لحظة انتهاء أسبوع المناهج (من تاريخ الحساب المتماسك)
  /// ويُشعِر المراقبين: كل شاشة مفتوحة على محتوى الصف تعيد تقييم صلاحيتها
  /// وتُقفَل فورًا — لا يبقى عرض مفتوح بلا صلاحية لأجل غير مسمى.
  /// (بوابة السيرفر مستقلة وتبقى هي المرجع الحاسم.)
  void _scheduleTahdirTrialExpiry() {
    _tahdirTrialTimer?.cancel();
    _tahdirTrialTimer = null;
    final now = _tahdirTrustedNow;
    if (now == null) return; // بلا زمن موثوق لا مؤقّت — يُعاد الربط عند قبول مرساة
    final deadlines = <DateTime>[];
    // تجربة المناهج: من تاريخ التسجيل (٧ أيام).
    final c = accountCreatedAt;
    if (c != null && !c.isAfter(now.add(const Duration(minutes: 5)))) {
      final start = c.isAfter(now) ? now : c;
      deadlines.add(start.add(const Duration(days: tahdirTrialDays)));
    }
    // تجربة «تعلّم البرمجة»: من أول دخول فعلي للقسم (٣ أيام) — مش من التسجيل.
    final ls = learnStartedAt;
    if (ls != null && !ls.isAfter(now.add(const Duration(minutes: 5)))) {
      final start = ls.isAfter(now) ? now : ls;
      deadlines.add(start.add(const Duration(days: learnTrialDays)));
    }
    deadlines.removeWhere((d) => !d.isAfter(now));
    deadlines.sort();
    if (deadlines.isEmpty) return;
    _tahdirTrialTimer = Timer(deadlines.first.difference(now), () {
      notifyListeners();
      _scheduleTahdirTrialExpiry();
    });
  }

  /// صفوف المناهج الدراسية المفتوحة بكود لكل حساب (من users/{uid}.unlocks نوع grade).
  final Map<String, Set<String>> _gradeAccess = {};
  static const tahdirTrialDays = 7;
  // حساب بلا تاريخ تسجيل موثوق لا يُمنح أسبوعًا جديدًا (مطبَّق داخل tahdirTrialDecision).
  // ملاحظة: Auth metadata.creationTime لا يثبت التسجيل الأصلي (3 حسابات أعيد إنشاؤها
  // جماعيًا 2026-11-09) فلا يُستخدم كمرساة — الفجوة مبلَّغة للمالك.
  bool get tahdirTrialActive {
    if (_tahdirAccessDenied) return false;
    final now = _tahdirTrustedNow;
    // بلا مرساة سيرفر موثوقة (قبل أول عينة، انقطاع، إعادة تشغيل أوفلاين): الأسبوع
    // «ينتظر» ولا يُمنح من ساعة الجهاز — فتوحات الأكواد المخزنة لا تتأثر بهذا.
    if (now == null) return false;
    return tahdirTrialDecision(
      isAdmin: role == UserRole.admin,
      signedIn: role != UserRole.none && actorId.isNotEmpty,
      accountCreatedAt: accountCreatedAt,
      now: now,
      trialDays: tahdirTrialDays,
    );
  }

  /// فتح صف المناهج: المدير دائمًا (طلب المالك)، غيره داخل الأسبوع المجاني أو بكود الصف.
  TahdirGateStatus tahdirStatusForGrade(String targetId) {
    final session = AuthEpoch.capture();
    return tahdirGateStatus(
      allowed: canOpenTahdirGrade(targetId),
      hasValidSession: session != null && session.valid,
      confirmedDenied: _tahdirConfirmedDenied,
      createdAt: accountCreatedAt,
      trustedNow: _tahdirTrustedNow,
      trialDays: tahdirTrialDays,
      storeBusy: _tahdirStoreBusy,
    );
  }

  bool canOpenTahdirGrade(String targetId) {
    // المدير يعدّي من غير أي بوابة (طلب المالك): يكفيه وجود جلسة Firebase حيّة —
    // مفيش انتظار لإيصال AuthEpoch ولا بوابة أسبوع/كود ولا حالة إنكار سابقة.
    if (role == UserRole.admin && CloudBackend.signedIn) return true;
    // جلسة سارية «الآن» شرط مستقل عن كاش الدور: مدير مخزّن بلا جلسة صالحة لا يفتح.
    final s = AuthEpoch.capture();
    return tahdirCanOpenGrade(
      accessDenied: _tahdirAccessDenied,
      hasValidSession: s != null && s.valid,
      isAdmin: role == UserRole.admin,
      trialActive: tahdirTrialActive,
      hasGradeCode: _gradeAccess[actorId]?.contains(targetId) ?? false,
    );
  }

  /// فتح صف من المناهج الدراسية بكود عبر السيرفر — لكل الأدوار المسجلة (طالب/مدرّس/مساعد/ولي أمر).
  /// النتيجة: ok|own|used|expired|wrong|offline
  Future<String> redeemTahdirGradeCode(String targetId, String code) async {
    final key = code.trim().toUpperCase();
    // التقط الحساب والجلسة قبل الانتظار: نتيجة متأخرة لا تُطبَّق على حساب بديل.
    final actor = actorId;
    final session = AuthEpoch.capture();
    // بدون جلسة مصادقة حية لا استرداد: النتيجة يجب أن تُربط بالحساب الذي بدأ العملية فقط.
    if (role == UserRole.none || actor.isEmpty || key.isEmpty || session == null) return 'wrong';
    String r;
    try { final j = await WorkCloud.call('codes/redeem', {'code': key, 'kind': 'grade', 'targetId': targetId}); r = '${j['result'] ?? 'offline'}'; }
    catch (_) { return 'offline'; }
    if (!session.valid) return 'offline'; // تبدّل الحساب/الجلسة أثناء التحقق — لا تُطبَّق النتيجة
    if (r == 'ok' || r == 'own') { _gradeAccess.putIfAbsent(actor, () => {}).add(targetId); notifyListeners(); }
    return r;
  }
  /// فتح كورس/مسار «تعلّم البرمجة» بكود عبر السيرفر — لكل الأدوار المسجلة
  /// (طالب/مدرّس/مساعد/ولي أمر)، مثل المناهج. النتيجة: ok|own|used|expired|wrong|offline
  Future<String> redeemLearnCode(String targetId, String code) async {
    final key = code.trim().toUpperCase();
    final actor = actorId;
    final session = AuthEpoch.capture();
    if (role == UserRole.none || actor.isEmpty || key.isEmpty || targetId.isEmpty || session == null) return 'wrong';
    String r;
    try { final j = await WorkCloud.call('codes/redeem', {'code': key, 'kind': 'learn', 'targetId': targetId}); r = '${j['result'] ?? 'offline'}'; }
    catch (e) { return isServerBusy(e) ? 'busy' : 'offline'; }
    if (!session.valid) return 'offline'; // تبدّل الحساب/الجلسة أثناء التحقق — لا تُطبَّق النتيجة
    if (r == 'ok' || r == 'own') { _learnAccess.putIfAbsent(actor, () => {}).add(targetId); notifyListeners(); }
    return r;
  }

  /// كورسات ومسارات «تعلّم البرمجة» المفتوحة بكود لكل حساب
  /// (من users/{uid}.unlocks نوع learn).
  final Map<String, Set<String>> _learnAccess = {};

  /// هل تجربة «تعلّم البرمجة» (٣ أيام من أول دخول فعلي للقسم) لسه سارية؟
  /// نفس مرساة الزمن الموثوقة للمناهج — بلا ساعة جهاز ولا تجربة لحساب غير موثوق.
  bool get learnTrialActive {
    if (_tahdirAccessDenied) return false;
    final now = _tahdirTrustedNow;
    if (now == null) return false;
    // «مقدرناش نقرأ ختم الحساب» مش «لسه ما دخلش القسم»: بلا قراءة ناجحة واحدة
    // ومفيش ختم محلي مؤكد، ما بنسمحش بالفتح الصامت (غير المدير).
    if (role != UserRole.admin && !_learnStampRead && learnStartedAt == null) {
      return false;
    }
    return learnTrialDecision(
      isAdmin: role == UserRole.admin,
      signedIn: role != UserRole.none && actorId.isNotEmpty,
      firstEntryAt: learnStartedAt,
      now: now,
    );
  }

  /// بدء ساعة الـ٣ أيام عند أول دخول فعلي للقسم — مش عند التسجيل ولا التحميل.
  /// بتتنده من صفحة القسم نفسها ومن حارس البوابة، وآمنة للتكرار: الختم يتكتب مرة
  /// واحدة على الحساب (users/{uid}.learnStartedAt) بزمن سيرفر.
  /// بلا زمن سيرفر موثوق ما بنكتبش ختمًا (ساعة الجهاز مرفوضة)، وبنعيد المحاولة
  /// بعد ١٠ دقايق على الأكثر بدل ما نضرب Firestore في كل فتحة.
  Future<void> ensureLearnTrialStarted() async {
    if (role == UserRole.none || actorId.isEmpty) return;
    if (role == UserRole.admin) return; // المدير مفتوح دايمًا، مفيش تجربة تُستهلك
    if (_tahdirAccessDenied || learnStartedAt != null) return;
    if (_learnStampInFlight) return;
    final now = _tahdirTrustedNow;
    if (now == null) return;
    final last = _learnStampAttempt;
    if (last != null && now.difference(last).abs() < const Duration(minutes: 10)) return;
    final session = AuthEpoch.capture();
    final actor = actorId;
    _learnStampInFlight = true;
    _learnStampAttempt = now;
    try {
      final stamped = await CloudBackend.stampLearnStartedAt(now);
      if (stamped == null) return;
      // نتيجة متأخرة لا تُطبَّق على حساب بديل أو جلسة انتهت.
      if (session == null || !session.valid || actorId != actor) return;
      learnStartedAt = stamped;
      _learnStampRead = true;
      _scheduleTahdirTrialExpiry();
      notifyListeners();
    } catch (_) {
      // فشل الكتابة مش بيمنع الاستخدام: التجربة تُحسب كأنها ما بدأتش، ونعيد المحاولة.
    } finally {
      _learnStampInFlight = false;
    }
  }

  /// الأيام الباقية من تجربة «تعلّم البرمجة» للعرض (شريحة/نص) — null لو لسه
  /// ما بدأتش أو خلصت. العرض فقط، مش قرار وصول.
  int? get learnTrialDaysLeftNow {
    final now = _tahdirTrustedNow;
    if (now == null) return null;
    return learnTrialDaysLeft(firstEntryAt: learnStartedAt, now: now);
  }

  /// فتح كورس/مسار في «تعلّم البرمجة»: المدير دائمًا، غيره داخل الـ٣ أيام أو بكود.
  bool canOpenLearnTarget(String targetId) {
    if (role == UserRole.admin && CloudBackend.signedIn) return true;
    final s = AuthEpoch.capture();
    return learnCanOpen(
      accessDenied: _tahdirAccessDenied,
      hasValidSession: s != null && s.valid,
      isAdmin: role == UserRole.admin,
      trialActive: learnTrialActive,
      hasCode: _learnAccess[actorId]?.contains(targetId) ?? false,
    );
  }

  /// حالة العرض لبوابة «تعلّم البرمجة» (allowed/pending/denied/expired) — ٣ أيام من أول دخول.
  TahdirGateStatus learnStatusForTarget(String targetId) {
    final session = AuthEpoch.capture();
    return learnGateStatus(
      allowed: canOpenLearnTarget(targetId),
      hasValidSession: session != null && session.valid,
      confirmedDenied: _tahdirConfirmedDenied,
      firstEntryAt: learnStartedAt,
      trustedNow: _tahdirTrustedNow,
      storeBusy: _tahdirStoreBusy,
    );
  }
  /// فتح كورس بكود عبر السيرفر (معاملة ذرية: استخدام واحد لكل كود). النتيجة: ok|own|used|wrong|offline
  Future<String> redeemCourseCodeOnline(AcademyCourse c,String code) async {
    final key=code.trim().toUpperCase();
    final actor=actorId, session=AuthEpoch.capture();
    bool current()=>session?.valid==true && actorId==actor && role==UserRole.student;
    if(role!=UserRole.student||actorId.isEmpty||!courses.contains(c)||!c.published||!(c.teacherId.isEmpty||teachers.any((t)=>t.id==c.teacherId&&t.published)))return 'wrong';
    if(!current())return 'offline';
    String r;try{final j=await WorkCloud.call('codes/redeem',{'code':key,'kind':'course','targetId':c.id});r='${j['result']??'offline'}';}catch(_){return 'offline';}
    if(!current())return 'offline';
    if(r=='ok'||r=='own'){_courseCodeUsers[key]=actor;_courseAccess.putIfAbsent(actor,()=>{}).add(c.id);if(r=='ok')_recordSale('كورس',c.id,c.title,c.ownerId,c.price,key);notifyListeners();}
    return r;
  }
  /// فتح كتاب PDF بكود عبر السيرفر. النتيجة: ok|own|used|wrong|offline
  Future<String> redeemBookCodeOnline(Book b,String code) async {
    final key=code.trim().toUpperCase();
    final actor=actorId, session=AuthEpoch.capture();
    bool current()=>session?.valid==true && actorId==actor && role==UserRole.student;
    if(role!=UserRole.student||actorId.isEmpty||!books.contains(b)||b.saleType!='pdf')return 'wrong';
    if(!current())return 'offline';
    String r;try{final j=await WorkCloud.call('codes/redeem',{'code':key,'kind':'book','targetId':bookTargetId(b)});r='${j['result']??'offline'}';}catch(_){return 'offline';}
    if(!current())return 'offline';
    if(r=='ok'||r=='own'){_courseCodeUsers[key]=actor;_otherContentAccess.putIfAbsent(bookTargetId(b),()=>{}).add(actor);if(r=='ok')_recordSale('كتاب',b.title,b.title,b.ownerId,b.price,key);notifyListeners();}
    return r;
  }
  /// فتح درس مدفوع بكود عبر السيرفر (معاملة ذرية: استخدام واحد لكل كود). النتيجة: ok|own|used|wrong|offline
  Future<String> redeemLessonCodeOnline(Lesson l,String code) async {
    final key=code.trim().toUpperCase();
    final actor=actorId, session=AuthEpoch.capture();
    bool current()=>session?.valid==true && actorId==actor && role==UserRole.student;
    if(role!=UserRole.student||actorId.isEmpty||!lessons.contains(l))return 'wrong';
    if(!current())return 'offline';
    String r;try{final j=await WorkCloud.call('codes/redeem',{'code':key,'kind':'lesson','targetId':lessonTargetId(l)});r='${j['result']??'offline'}';}catch(_){return 'offline';}
    if(!current())return 'offline';
    if(r=='ok'||r=='own'){_courseCodeUsers[key]=actor;_otherContentAccess.putIfAbsent(lessonTargetId(l),()=>{}).add(actor);if(r=='ok')_recordSale('درس',l.title,l.title,l.ownerId,0,key);notifyListeners();}
    return r;
  }
  Future<bool> createCourseAccessCodes(AcademyCourse c,int count,{DateTime? expiresAt}) async {
    if(!courses.contains(c)||!canManagePlatform||actorId.isEmpty||!canManageOwned(c.ownerId)||count<1||count>500)return false;
    List<dynamic> codes;
    try{final j=await WorkCloud.call('codes/generate',{'kind':'course','targetId':c.id,'count':count,if(expiresAt!=null)'expiresAt':expiresAt.toUtc().toIso8601String()});codes=(j['codes'] as List?)??[];}catch(_){return false;}
    if(codes.length!=count)return false;
    for(final cd in codes){final code='$cd';localCodes.add((code:code,ownerId:c.ownerId,content:c.title));_courseCodeTargets[code]=c.id;}
    notifyListeners();return true;
  }
  bool canSaveCourse(AcademyCourse course) {
    if (!canManageOwned(course.ownerId) || (role == UserRole.teacher && course.lessons.any((l) => l.ownerId != actorId)) || !course.price.isFinite || course.price < 0 || (course.originalPrice != null && (!course.originalPrice!.isFinite || course.originalPrice! < course.price || course.originalPrice! < 0)) || !(teachers.any((t) => t.id == course.teacherId)||(role==UserRole.admin&&['news','home'].contains(course.publishPlace)&&course.teacherId.isEmpty))) return false;
    if(!['','teacher','news','home'].contains(course.publishPlace)||(role==UserRole.teacher&&course.publishPlace=='teacher')||(role==UserRole.admin&&course.parts.isNotEmpty&&course.publishPlace.isEmpty))return false;
    if(course.publishPlace=='teacher'&&!teachers.any((t)=>t.id==course.teacherId&&t.published))return false;
    if(course.parts.length>20||course.parts.any((p)=>p.title.trim().isEmpty||p.title.length>120||!validCourseUrl(p.youtubeUrl,'youtube')||!validCourseUrl(p.pdfUrl,'pdf')||(p.youtubeUrl.isEmpty&&p.pdfUrl.isEmpty&&p.questions.isEmpty&&p.bankExam.isEmpty)||p.questions.any((q)=>!q.objective||q.text.trim().isEmpty||q.options.length<2||q.correct<0||q.correct>=q.options.length||(role==UserRole.teacher&&q.ownerId!=actorId))))return false;
    final index = courses.indexWhere((c) => c.id == course.id);
    if (index >= 0 && !canManageOwned(courses[index].ownerId)) return false;
    if (role == UserRole.teacher && !teachers.any((t) => t.id == course.teacherId && t.ownerId == actorId)) return false;
    return true;
  }
  bool saveCourse(AcademyCourse course) {
    if(!canSaveCourse(course))return false;
    final index=courses.indexWhere((c)=>c.id==course.id);
    if (index < 0) { courses.add(course); } else { courses[index] = course; }
    if(course.published&&course.publishPlace=='news'&&!newsPosts.any((p)=>p.linkedCourseId==course.id))newsPosts.insert(0,NewsPost(author:userName,ownerId:actorId,roleLabel:roleName,time:DateTime.now(),text:'كورس جديد: ${course.title}\n${course.description}',linkedCourseId:course.id));
    notifyListeners();
    return true;
  }
  Future<CourseSaveResult> saveCourseConfirmed(AcademyCourse course,{Map<String,dynamic>? newsDocument}) async {
    final session=AuthEpoch.capture(), actor=actorId;
    bool current()=>session?.valid==true && actorId==actor && canManageOwned(course.ownerId);
    if(!current())return const CourseSaveResult(CourseSaveStatus.sessionChanged);
    final items=<String,dynamic>{};
    for(var i=0;i<course.lessons.length;i++) {
      final l=course.lessons[i];if(!l.paid||l.link.isEmpty)continue;
      final sub=l.id.isNotEmpty?l.id:'$i';items[sub]={'link':l.link,'sourceType':l.sourceType};
    }
    return finishCourseSave(current:current,
      course:()=>CloudBackend.createCourseConfirmed(course.id,courseCloudDocument(course),allowCreate:canSaveCourse(course)),
      secrets:items.isEmpty?null:()async {
        if(!current())return false;
        final ack=await WorkCloud.call('content/secret',{'kind':'course','targetId':course.id,'items':items});
        return ack['ok']==true;
      },
      news:newsDocument==null?null:()=>CloudBackend.createCourseNewsConfirmed('news_${course.id}',newsDocument),
      accept:(){
    // Server acknowledgement is the authority. Later local validation drift must
    // not turn an already committed course into a false local save failure.
    displayConfirmedConfig(() {
      final index=courses.indexWhere((c)=>c.id==course.id);
      if(index<0){courses.add(course);}else{courses[index]=course;}
      if(newsDocument!=null && !newsPosts.any((p)=>p.id=='news_${course.id}'))newsPosts.insert(0,NewsPost(id:'news_${course.id}',ownerId:course.ownerId,author:newsDocument['author'],roleLabel:newsDocument['roleLabel'],text:newsDocument['text'],time:DateTime.parse(newsDocument['time']),linkedCourseId:course.id));
      notifyListeners();
    });
      });
  }
  /// رابط واتساب من رقم موبايل مسجّل (مصري 01xxxxxxxxx أو بصيغة دولية). فاضي لو الرقم غير صالح.
  static String whatsAppLinkForPhone(String phone) {
    var d = phone.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.startsWith('0') && d.length == 11) d = '20${d.substring(1)}';
    return d.length >= 10 ? 'https://wa.me/$d' : '';
  }

  bool saveTeacher(AcademyTeacher teacher) {
    if (role != UserRole.admin) return false;
    final index = teachers.indexWhere((t) => t.id == teacher.id);
    if (index < 0) { teachers.add(teacher); } else {
      // استمارة تعديل مفتوحة من قبل آخر سحب قد تحمل createdAt قديمًا أو بلا قيمة؛
      // القيمة الحالية (المتقاربة من السيرفر) تتقدم دائمًا عند التحديث حتى لا
      // يعيد حفظ قديم كتابة لحظة الإنشاء الحالية.
      final cur = teachers[index];
      teachers[index] = AcademyTeacher(ownerId: teacher.ownerId, id: teacher.id, name: teacher.name, subject: teacher.subject, stage: teacher.stage,
        bio: teacher.bio, facebook: teacher.facebook, instagram: teacher.instagram, tiktok: teacher.tiktok, whatsapp: teacher.whatsapp,
        photoUrl: teacher.photoUrl, photo: teacher.photo, rating: teacher.rating, reviewCount: teacher.reviewCount,
        published: teacher.published, demo: teacher.demo, createdAt: cur.createdAt ?? teacher.createdAt);
    }
    notifyListeners();
    return true;
  }

  /// حفظ المدرّس لملفه العام بنفسه (روابط التواصل + النبذة + الصورة فقط).
  /// الباقي يتثبت من النسخة الحالية حتى لا يتغير محليًا، والقواعد ترفض أي تعديل خارج النطاق على السيرفر.
  AcademyTeacher? saveOwnTeacherProfile({required String bio, required String facebook, required String instagram, required String tiktok, String? photoUrl, Uint8List? photo}) {
    if (role != UserRole.teacher && role != UserRole.assistant) return null;
    final own = teachers.where((t) => t.ownerId == contentOwnerId && t.ownerId.isNotEmpty);
    if (own.isEmpty) return null;
    final cur = own.first;
    final updated = AcademyTeacher(ownerId: cur.ownerId, id: cur.id, name: cur.name, subject: cur.subject, stage: cur.stage,
      bio: bio.trim(), facebook: facebook.trim(), instagram: instagram.trim(), tiktok: tiktok.trim(),
      whatsapp: whatsAppLinkForPhone(accounts[cur.ownerId]?['phone'] ?? ''), published: cur.published,
      photoUrl: photoUrl ?? cur.photoUrl, photo: photo ?? cur.photo, rating: cur.rating, reviewCount: cur.reviewCount, demo: cur.demo, createdAt: cur.createdAt);
    teachers[teachers.indexWhere((t) => t.id == cur.id)] = updated;
    notifyListeners();
    return updated;
  }

  /// تحديث رابط واتساب على ملف المدرّس العام لما رقم موبايله يتغير من "تعديل بياناتي".
  AcademyTeacher? refreshOwnTeacherWhatsApp([String? phoneOverride]) {
    if (role != UserRole.teacher && role != UserRole.assistant) return null;
    final own = teachers.where((t) => t.ownerId == contentOwnerId && t.ownerId.isNotEmpty);
    if (own.isEmpty) return null;
    final cur = own.first;
    final link = whatsAppLinkForPhone(phoneOverride ?? accounts[cur.ownerId]?['phone'] ?? '');
    if (link == cur.whatsapp) return null;
    final updated = AcademyTeacher(ownerId: cur.ownerId, id: cur.id, name: cur.name, subject: cur.subject, stage: cur.stage, bio: cur.bio,
      facebook: cur.facebook, instagram: cur.instagram, tiktok: cur.tiktok, whatsapp: link, published: cur.published,
      photoUrl: cur.photoUrl, photo: cur.photo, rating: cur.rating, reviewCount: cur.reviewCount, demo: cur.demo, createdAt: cur.createdAt);
    teachers[teachers.indexWhere((t) => t.id == cur.id)] = updated;
    notifyListeners();
    return updated;
  }
  final List<Novel> novels = [];
  bool addNovel(Novel n) {
    if (role != UserRole.admin || n.title.trim().isEmpty || !n.price.isFinite || n.price < 0 || (n.paid && n.price <= 0)) return false;
    if (n.id.isEmpty) n = Novel(id: 'novel_${DateTime.now().microsecondsSinceEpoch}', title: n.title, author: n.author, genre: n.genre, price: n.price, paid: n.paid, description: n.description, publishDate: n.publishDate, demo: n.demo, demoPdfAsset: n.demoPdfAsset, attachments: n.attachments);
    novels.add(n); notifyListeners(); return true;
  }
  bool canReadNovel(Novel n) => canReadBook(n);
  bool unlockDemoNovel(Novel n, String code) => unlockDemoBook(n, code);

  /// الدروس المنشورة - Firestore: collection lessons
  final List<Lesson> lessons = [];

  /// الامتحانات المحفوظة في بنك الأسئلة (أسماء) - Firestore: collection bank_exams
  final List<String> bankExams = [];
  final List<BankQuestion> bankQuestions = [];
  List<BankQuestion> get visibleBankQuestions => bankQuestions.where((q) => canManageOwned(q.ownerId)).toList();
  final Map<String,BankExamMeta> bankExamMeta={};
  final Map<String, String> bankExamOwners = {};
  Map<String, List<BankQuestion>> get visibleBankExams => Map.fromEntries(bankExamQuestions.entries.where((e) => canManageOwned(bankExamOwners[e.key] ?? '')));
  final Map<String, List<BankQuestion>> bankExamQuestions = {};
  bool get canAuthorQuestions => role == UserRole.admin || role == UserRole.teacher || role == UserRole.assistant;
  bool saveBankQuestion(BankQuestion q) {
    if (!canAuthorQuestions || !canManageOwned(q.ownerId) || !q.valid || bankQuestions.any((v)=>v.id==q.id)) return false;
    bankQuestions.add(q.origin.isNotEmpty ? q : q.withOrigin(bankQuestionOriginForRole(isAdmin: role == UserRole.admin))); notifyListeners(); return true;
  }
  bool updateBankQuestion(BankQuestion q){final i=bankQuestions.indexWhere((e)=>e.id==q.id);if(i<0||!canAuthorQuestions||!canManageOwned(bankQuestions[i].ownerId)||!canManageOwned(q.ownerId)||!q.valid)return false;bankQuestions[i]=q;notifyListeners();return true;}
  bool deleteBankQuestion(BankQuestion q){if(!canAuthorQuestions||!canManageOwned(q.ownerId))return false;final ok=bankQuestions.remove(q);if(ok){notifyListeners();unawaited(CloudBackend.archiveDoc('bank_questions', q.id));}return ok;}
  bool importBankQuestions(List<BankQuestion> questions){if(!canAuthorQuestions||actorId.isEmpty||questions.isEmpty||questions.length>500||questions.any((q)=>!canManageOwned(q.ownerId)||!q.valid||bankQuestions.any((e)=>e.id==q.id))||questions.map((q)=>q.id).toSet().length!=questions.length)return false;bankQuestions.addAll([for(final q in questions) q.origin.isNotEmpty ? q : q.withOrigin(bankQuestionOriginForRole(isAdmin: role == UserRole.admin))]);notifyListeners();return true;}
  List<BankQuestion> generateExamSelection({required int count,String difficulty='',String lesson='',int? seed}){
    if(!canAuthorQuestions||actorId.isEmpty||count<1||count>100)return [];
    final pool=bankQuestions.where((q)=>(role==UserRole.admin||q.ownerId==contentOwnerId)&&(difficulty.isEmpty||q.difficulty==difficulty)&&(lesson.isEmpty||q.lesson==lesson)&&q.valid).toList();
    final unique=<String,BankQuestion>{};for(final q in pool){unique.putIfAbsent(q.id,()=>q);}final qs=unique.values.toList();if(qs.length<count)return [];qs.shuffle(seed==null?Random.secure():Random(seed));return List.unmodifiable(qs.take(count));
  }
  bool publishBankExam({required String name,required String teacher,required String subject,required String stage,required String chapter,Set<String>? chapters,required Set<String> sections,required Set<String> lessons,required int count,required int minutes,required String destination,required bool homework,required bool random}){
   if(!canAuthorQuestions||actorId.isEmpty||name.trim().isEmpty||name.length>120||bankExamQuestions.containsKey(name.trim())||subject.isEmpty||stage.isEmpty||chapter.isEmpty||teacher.isEmpty||!canManageOwned(teacher)||count<1||count>100||minutes<1||minutes>240||!['news','teacher','linked'].contains(destination)||(destination=='teacher'&&(role!=UserRole.admin||!teachers.any((t)=>t.ownerId==teacher)))||(destination=='news'&&role==UserRole.assistant))return false;
   final pool=visibleBankQuestions.where((q)=>q.ownerId==teacher&&q.subject==subject&&q.stage==stage&&(chapters??{chapter}).contains(q.chapter)&&(sections.isEmpty||sections.contains(q.section)||sections.contains('${q.chapter} > ${q.section}'))&&(lessons.isEmpty||lessons.contains(q.lesson)||lessons.contains('${q.chapter} > ${q.section} > ${q.lesson}'))&&q.valid).toList();if(pool.length<count)return false;
   if(random)pool.shuffle(Random.secure());final picked=pool.take(count).map((q)=>q.snapshot()).toList();
   if(CloudBackend.signedIn && homework)return false;
   if(CloudBackend.signedIn){
     final w=ScheduledWork(id:'v2_bank_${DateTime.now().microsecondsSinceEpoch}_$teacher',ownerId:teacher,createdBy:actorId,title:name.trim(),instructions:'',kind:'exam',opensAt:DateTime.now(),closesAt:DateTime.now().add(const Duration(days:365)),minutes:minutes,maxAttempts:3,questions:picked);
     w.scoringPolicy=examObjectivePolicy;w.publicationConfirmed=false;w._published=false;w.bankTitle=name.trim();w.bankDestination=destination;w.bankSubject=subject;w.bankStage=stage;_scheduledWorks.add(w);
   }
   final title=name.trim();bankExamQuestions[title]=List.unmodifiable(picked);bankExams.add(title);bankExamOwners[title]=contentOwnerId;bankExamMeta[title]=BankExamMeta(creatorName:userName,creatorRole:roleName,ownerId:contentOwnerId,teacherId:teacher,subject:subject,stage:stage,chapter:chapter,kind:homework?'homework':'exam',destination:destination,minutes:minutes);
   if(destination=='news')newsPosts.insert(0,NewsPost(ownerId:actorId,author:userName,roleLabel:roleName,time:DateTime.now(),text:'${homework?'واجب':'امتحان'}: $title - $subject - $stage',linkedBankExam:title));notifyListeners();return true;
  }
  ScheduledWork? cloudBankWork(String title)=>visibleWorks.where((w)=>w.bankTitle==title).firstOrNull;
  bool canTakeBankExam(String title){final meta=bankExamMeta[title];return role==UserRole.student&&meta!=null&&bankExamQuestions.containsKey(title);}
  bool composeBankExam(String name, List<String> ids, {bool random = false}) {
    if (!canAuthorQuestions || name.trim().isEmpty || bankExamQuestions.containsKey(name.trim())) return false;
    final selected = visibleBankQuestions.where((q) => ids.contains(q.id)).toList();
    if (selected.length != ids.toSet().length) return false;
    if (selected.isEmpty) return false;
    if (random) selected.shuffle();
    bankExamOwners[name.trim()] = contentOwnerId;
    bankExams.add(name.trim()); bankExamQuestions[name.trim()] = List.unmodifiable(selected.map((q)=>q.snapshot()));
    notifyListeners(); return true;
  }

  /// حسابات مسجلة بالبريد - نفس شكل Firestore: users/{email}
  final Map<String, Map<String, String>> accounts = {};
  String _platformName='SmarTech Academy',_platformTagline='',_updateVersion='',_updateText='',_updateUrl='';
  Uint8List? _platformLogo;
  String? _platformLogoUrl;
  String? get platformLogoUrl=>_platformLogoUrl;
  bool _updateEnabled=false;int _updateRevision=0;
  final Map<String,int> _dismissedUpdates={};
  String get platformName=>_platformName;String get platformTagline=>_platformTagline;
  Uint8List? get platformLogo=>_platformLogo==null?null:Uint8List.fromList(_platformLogo!);
  String get updateVersion=>_updateVersion;String get updateText=>_updateText;String get updateUrl=>_updateUrl;bool get updateEnabled=>_updateEnabled;
  bool get visibleUpdate=>_updateEnabled && _dismissedUpdates[actorId.isEmpty?'guest':actorId]!=_updateRevision;
  void dismissUpdate(){_dismissedUpdates[actorId.isEmpty?'guest':actorId]=_updateRevision;notifyListeners();}
  bool saveGeneralSettings({required String name,required String tagline,required Uint8List? logo,String? logoUrl,required bool updateEnabled,required String version,required String updateText,required String updateUrl,required bool dark,required double font}){
    final uri=Uri.tryParse(updateUrl.trim());
    if(role!=UserRole.admin || name.trim().isEmpty || name.trim().length>60 || tagline.length>160 || version.length>30 || updateText.length>500 || !font.isFinite || font<0.85 || font>1.3 || (logo!=null&&(logo.isEmpty||logo.length>5*1024*1024)) || (updateEnabled&&(version.trim().isEmpty||updateText.trim().isEmpty)) || (updateUrl.trim().isNotEmpty&&(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty)))return false;
    if(_updateEnabled!=updateEnabled||_updateVersion!=version.trim()||_updateText!=updateText.trim()||_updateUrl!=updateUrl.trim())_updateRevision++;
    _platformLogoUrl=logoUrl;_platformName=name.trim();_platformTagline=tagline.trim();_platformLogo=logo==null?null:Uint8List.fromList(logo);_updateEnabled=updateEnabled;_updateVersion=version.trim();_updateText=updateText.trim();_updateUrl=updateUrl.trim();darkMode=dark;fontScale=font;notifyListeners();return true;
  }
  bool darkMode = false;
  bool fullscreen = false;
  bool biometricEnabled = false;
  String biometricEmail = '';
  String rememberedEmail = '';
  /// المستخدم فتح قسم الدروس والكورسات قبل كده — بنفتحه أوفلاين بدل ما نقفله.
  bool coursesSeen = false;

  static const _bioEnabledKey = 'bio_enabled_v1';
  static const _bioEmailKey = 'bio_email_v1';
  static const _lastEmailKey = 'last_email_v1';
  static const _coursesSeenKey = 'courses_seen_v1';

  /// بتتنادى مرة واحدة من main() قبل runApp.
  Future<void> loadDeviceSession() async {
    try {
      final p = await KvPrefs.getInstance();
      biometricEnabled = p.getBool(_bioEnabledKey) ?? false;
      biometricEmail = p.getString(_bioEmailKey) ?? '';
      rememberedEmail = p.getString(_lastEmailKey) ?? '';
      coursesSeen = p.getBool(_coursesSeenKey) ?? false;
    } catch (_) {}
  }

  void setBiometricEmail(String email) {
    biometricEmail = email;
    unawaited(KvPrefs.getInstance()
        .then((p) => p.setString(_bioEmailKey, email))
        .catchError((_) => false));
  }

  /// أول فتحة ناجحة لقسم الدروس والكورسات: بنتعلم إن القسم اتفتح مرة عشان يفضل يفتح أوفلاين.
  void markCoursesSeen() {
    if (coursesSeen) return;
    coursesSeen = true;
    unawaited(KvPrefs.getInstance()
        .then((p) => p.setBool(_coursesSeenKey, true))
        .catchError((_) => false));
  }

  void setRememberedEmail(String email) {
    rememberedEmail = email;
    unawaited(KvPrefs.getInstance()
        .then((p) => p.setString(_lastEmailKey, email))
        .catchError((_) => false));
  }
  double fontScale = 1.0;
  int themePreset = 0;
  int? themeColor;
  String themeId = 'glass';
  int lightAccent = 0;
  String fontFamily = 'Tajawal';
  bool userFontSet = false;
  void refresh() => notifyListeners();
  bool soundOn = true;

  /// Auth listener clears only the private question bank, not public content.
  void clearPrivateBankQuestions() {
    if (bankQuestions.isEmpty) return;
    bankQuestions.clear();
    notifyListeners();
  }

  void login(UserRole r, String name, {Object? createdAt}) {
    if (role != r) bankQuestions.clear();
    clearParentViewCaches(); // Leaving a parent session, before role changes.
    role = r;
    clearParentViewCaches(); // Entering a parent session, before observers build.
    userName = name;
    // يُضبط مع الدور والحساب ذريًا قبل الإشعار الواحد — لا لحظة ترى دورًا جديدًا بتاريخ قديم.
    setAccountCreatedAt(createdAt);
    checkBirthdayGreetings();
    notifyListeners();
    unawaited(UserPrefs.loadLocal());
  }

  void setBiometric(bool v) {
    biometricEnabled = v;
    if (!v) unawaited(CredVault.clear());
    notifyListeners();
    unawaited(KvPrefs.getInstance()
        .then((p) => p.setBool(_bioEnabledKey, v))
        .catchError((_) => false));
  }

  final Map<String, String> _localPasswordHashes = {};
  final Map<String, String> _localPasswordSalts = {};
  void setLocalPassword(String email, String password) {
    final salt = List.generate(24, (_) => Random.secure().nextInt(256)).join(',');
    _localPasswordSalts[email.toLowerCase()] = salt;
    _localPasswordHashes[email.toLowerCase()] = sha256.convert(utf8.encode('$salt:$password')).toString();
  }
  bool authenticateLocal(String email, String password) {
    final e = email.trim().toLowerCase(), salt = _localPasswordSalts[email.trim().toLowerCase()];
    final account = accounts[e];
    if (account == null || salt == null || _localPasswordHashes[e] != sha256.convert(utf8.encode('$salt:$password')).toString()) return false;
    // مقفول افتراضيًا: دور مش معروف أو حساب مش active ما يدخلش من الكاش المحلي.
    if (!accountMayEnterLocally(account)) return false;
    final role = roleFromString(account['role'] ?? '');
    if (role == UserRole.none) return false;
    currentEmail = e; studentProfile = Map.from(account);
    login(role, account['name'] ?? '');
    return true;
  }
  void registerAccount(String email, Map<String, String> profile) {
    // applyCloudProfile calls this before login() and it notifies observers.
    // Purge before changing the visible account, including same-role switches.
    if (currentEmail.trim().toLowerCase() != email.trim().toLowerCase()) {
      bankQuestions.clear();
    }
    clearParentViewCaches();
    accounts[email.toLowerCase()] = profile;
    currentEmail = email.toLowerCase();
    studentProfile = Map.from(profile);
    notifyListeners();
  }

  /// انتقال ذري كامل لتسجيل الدخول السحابي: الحساب والدور والاسم وتاريخ
  /// الإنشاء ولقطة الفتوحات تُضبط كلها قبل إشعار واحد — لا لحظة وسيطة يرى
  /// فيها المراقبون بريدًا جديدًا بدور/تاريخ/فتوحات الحساب السابق.
  /// unlocks: لقطة السيرفر الموثوقة؛ غياب المفتاح = لا فتوحات (إلغاء كامل).
  void applySignedInProfile(
    String email,
    Map<String, String> profile, {
    required UserRole role,
    required String name,
    Object? createdAt,
    List<dynamic>? unlocks,
  }) {
    if (currentEmail.trim().toLowerCase() != email.trim().toLowerCase()) {
      bankQuestions.clear();
    }
    clearParentViewCaches();
    accounts[email.toLowerCase()] = profile;
    currentEmail = email.toLowerCase();
    studentProfile = Map.from(profile);
    if (this.role != role) bankQuestions.clear();
    this.role = role;
    clearParentViewCaches();
    // مستند المدير name فيه فاضي وfullName متعبّي، فنستخدم fullName كاحتياط بدل ما الاسم يطلع فاضي.
    final _fallbackName = name.trim().isNotEmpty ? name : '${profile['fullName'] ?? ''}'.trim();
    userName = _fallbackName;
    setAccountCreatedAt(createdAt);
    applyUnlocks(unlocks ?? const []);
    checkBirthdayGreetings();
    notifyListeners();
    unawaited(UserPrefs.loadLocal());
    _ensureTahdirLifecycle();
    unawaited(refreshTahdirAccessFromServer());
  }

  String roleToString(UserRole r) {
    switch (r) {
      case UserRole.admin: return 'admin';
      case UserRole.teacher: return 'teacher';
      case UserRole.assistant: return 'assistant';
      case UserRole.parent: return 'parent';
      case UserRole.student: return 'student';
      // مقفول: الدور المجهول ما يتحولش لـ'student' (كان بيخلي بوابة الطالب تقبله).
      default: return '';
    }
  }

  /// أي قيمة دور غير معروفة أو فاضية = [UserRole.none] (مقفول)، مش طالب.
  /// راجع `lib/services/role_guard.dart`: الفشل في تحديد الدور ما يفتحش حساب.
  UserRole roleFromString(String s) {
    switch (normalizeRole(s)) {
      case kRoleAdmin: return UserRole.admin;
      case kRoleTeacher: return UserRole.teacher;
      case kRoleAssistant: return UserRole.assistant;
      case kRoleParent: return UserRole.parent;
      case kRoleStudent: return UserRole.student;
      default: return UserRole.none;
    }
  }

  String roleNameOf(UserRole r) {
    switch (r) {
      case UserRole.admin: return 'المدير';
      case UserRole.teacher: return 'المدرّس';
      case UserRole.assistant: return 'مساعد المدرّس';
      case UserRole.parent: return 'ولي الأمر';
      case UserRole.student: return 'الطالب';
      case UserRole.none: return 'زائر';
    }
  }

  bool publishLesson(Lesson l){
    if(!canManagePlatform||actorId.isEmpty||l.title.trim().isEmpty||l.title.length>200||l.desc.length>5000||l.minutes<0||l.minutes>1440)return false;
    if(role==UserRole.admin){if(!['teacher','news','home'].contains(l.publishPlace))return false;if(l.publishPlace=='teacher'&&!teachers.any((t)=>t.id==l.teacherId&&t.published&&t.ownerId==l.ownerId))return false;}
    if(role==UserRole.teacher){if(l.ownerId!=actorId||!['','news','home'].contains(l.publishPlace)||l.teacherId!=ownTeacherId())return false;}
    if(l.publishPlace!='teacher'&&role==UserRole.admin&&l.ownerId!=actorId)return false;
    if(l.link.isNotEmpty&&!(l.sourceType=='hosted_video'?hostedVideoUrl(l.link)!=null:(l.sourceType=='youtube'?validCourseUrl(l.link,'youtube'):validCourseUrl(l.link,'pdf'))))return false;
    if(l.id.isEmpty)l=Lesson(id:'lesson_${DateTime.now().microsecondsSinceEpoch}',attachments:l.attachments,ownerId:l.ownerId,title:l.title,chapter:l.chapter,desc:l.desc,minutes:l.minutes,sourceType:l.sourceType,link:l.link,paid:l.paid,publishPlace:l.publishPlace,teacherId:l.teacherId,examName:l.examName);
    lessons.add(l);
    if(l.publishPlace=='news')newsPosts.insert(0,NewsPost(author:userName,ownerId:actorId,roleLabel:roleName,time:DateTime.now(),text:'درس جديد: ${l.title}\n${l.desc}',linkedLesson:l));notifyListeners();return true;
  }
  List<Lesson> get homePublishedLessons=>newestFirstById(lessons.where((l)=>l.publishPlace=='home'),(l)=>l.id);
  List<Lesson> publishedTeacherLessons(String id)=>newestFirstById(lessons.where((l)=>l.teacherId==id&&['teacher',''].contains(l.publishPlace)),(l)=>l.id);
  void addLesson(Lesson l) {
    if (!canManageOwned(l.ownerId)) return;
    lessons.add(l);
    notifyListeners();
  }

  void addBankExam(String name) {
    bankExams.add(name);
    notifyListeners();
  }

  bool addBook(Book b) {
    if (!canManageOwned(b.ownerId)) return false;
    if (b.id.isEmpty) b = Book(id: 'book_${DateTime.now().microsecondsSinceEpoch}', title: b.title, ownerId: b.ownerId, author: b.author, publishDate: b.publishDate, price: b.price, oldPrice: b.oldPrice, rating: b.rating, coverUrl: b.coverUrl, paid: b.paid, saleType: b.saleType, description: b.description, demo: b.demo, demoPdfAsset: b.demoPdfAsset, attachments: b.attachments);
    // الغلاف اللي اترفع فعلًا (له رابط Cloudinary) بيتسجّل في coverUrl كمان،
    // فيفضل ظاهر في مستند السيرفر ونشر المجتمع، ومن غير ما نلمس أي بيانات قديمة.
    b = _bookWithCoverFromAttachments(b);
    books.add(b); notifyListeners(); return true;
  }

  /// يرجّع نسخة الكتاب ومعاها coverUrl مبني من أول صورة غلاف مرفوعة، لو كان فاضي.
  Book _bookWithCoverFromAttachments(Book b) {
    if (b.coverUrl.isNotEmpty) return b;
    final covers = b.attachments.where((a) => a.kind == 'image' && (a.url ?? '').isNotEmpty);
    if (covers.isEmpty) return b;
    return Book(id: b.id, ownerId: b.ownerId, title: b.title, author: b.author, publishDate: b.publishDate, price: b.price, oldPrice: b.oldPrice, rating: b.rating, coverUrl: covers.first.url!, paid: b.paid, saleType: b.saleType, description: b.description, demo: b.demo, demoPdfAsset: b.demoPdfAsset, attachments: b.attachments);
  }

  /// المدير/المالك يغيّر غلاف كتاب موجود من غير حذفه وإعادة إضافته.
  /// بيحتفظ بملفات الـPDF وكل بيانات الكتاب، وبيستبدل صور الغلاف بس.
  /// الصور لازم تكون مرفوعة (لها رابط) وإلا مفيش تغيير — نفس قاعدة نموذج الإضافة.
  bool setBookCover(Book b, List<PostAttachment> coverFiles) {
    if (!canManageOwned(b.ownerId)) return false;
    final key = bookTargetId(b);
    final i = books.indexWhere((x) => bookTargetId(x) == key);
    if (i < 0) return false;
    final images = coverFiles.where((f) => f.kind == 'image' && (f.url ?? '').isNotEmpty).toList();
    if (images.isEmpty) return false;
    final kept = b.attachments.where((a) => a.kind != 'image').toList();
    books[i] = Book(id: b.id, ownerId: b.ownerId, title: b.title, author: b.author, publishDate: b.publishDate, price: b.price, oldPrice: b.oldPrice, rating: b.rating, coverUrl: images.first.url!, paid: b.paid, saleType: b.saleType, description: b.description, demo: b.demo, demoPdfAsset: b.demoPdfAsset, attachments: [...images, ...kept]);
    notifyListeners();
    return true;
  }

  void registerStudent(String name, Map<String, String> profile) {
    clearParentViewCaches();
    role = UserRole.student;
    userName = name;
    studentProfile = profile;
    currentEmail = (profile['email'] ?? '').toLowerCase();
    accounts[currentEmail] = profile;
    biometricEmail = profile['email'] ?? '';
    checkBirthdayGreetings();notifyListeners();
  }

  bool updateLocalProfile({required String name, required String phone, required String email, String password = '', Uint8List? photo, String? photoUrl}) {
    final e = email.trim().toLowerCase();
    if (role == UserRole.none || name.trim().isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e) || (e != currentEmail && accounts.containsKey(e)) || (password.isNotEmpty && password.length < 6)) return false;
    final old = currentEmail;
    final profile = {...?accounts[old],if(photoUrl!=null)'photoUrl':photoUrl, 'name': name.trim(), 'phone': phone.trim(), 'email': e, 'role': roleToString(role)};
    if (e != old) {
      _identityRoots[e] = _identityRoots[old] ?? old;
      accounts.remove(old);
      final hash = _localPasswordHashes.remove(old), salt = _localPasswordSalts.remove(old);
      if (hash != null && salt != null) { _localPasswordHashes[e] = hash; _localPasswordSalts[e] = salt; }
      final previousPhoto = profilePhotos.remove(old); if (previousPhoto != null) profilePhotos[e] = previousPhoto;
      if (biometricEmail == old) biometricEmail = e;
    }
    currentEmail = e; accounts[e] = profile; studentProfile = Map.from(profile); userName = name.trim();
    if (photo != null) profilePhotos[e] = photo;
    if (password.isNotEmpty) setLocalPassword(e, password);
    notifyListeners(); return true;
  }

  void logout() {
    // إغلاق متزامن للبوابة وإبطال أي تحميل دخول جارٍ قبل أي مسح أو إشعار.
    beginLoginGeneration();
    // النسخة المحلية ملك صاحب الحساب؛ الخروج بيمسحها عشان جهاز مشترك
    // بين مدرسين مايفضلش فيه بنك حد تاني.
    unawaited(OfflineCloudSnapshot.clear(CloudBackend.uid));
    SingleDevice.stop();
    _frozenExamPublications.clear();_frozenExamSession='';lessonExamLinks={};
    bankQuestions.clear();
    clearRegistrationReviewState();
    clearParentViewCaches(); // Clear while the outgoing role is still known.
    unawaited(RememberedSession.clear());
    unawaited(ActiveExamMarker.clear()); // never carry an open-exam marker to the next account
    currentEmail = ''; studentProfile = {};
    accountCreatedAt = null;
    _tahdirTrialTimer?.cancel();
    _tahdirTrialTimer = null;
    _dropTahdirAnchor();
    _serverUnlocks = [];
    faraonChats.clear(); currentFaraonChat = null; _historyUid = null;
    themeColor = null; userFontSet = false; fontFamily = 'Tajawal'; fontScale = 1.0; darkMode = UserPrefs.deviceDark;
    role = UserRole.none;
    userName = '';
    // بعد الخروج: مفيش إيميل قديم محفوظ ولا باسورد ولا دخول بالبصمة
    // (قاعدة 12-06): خانات الدخول تتفضّى والباسورد مايتحفظش.
    rememberedEmail = '';
    biometricEmail = '';
    biometricEnabled = false;
    unawaited(KvPrefs.getInstance().then((p) async {
      await p.remove(_lastEmailKey);
      await p.remove(_bioEmailKey);
      await p.remove(_bioEnabledKey);
    }).catchError((_) => false));
    notifyListeners();
  }

  void toggleDark() {
    darkMode = !darkMode;
    unawaited(UserPrefs.rememberDevice(darkMode));
    notifyListeners();
  }

  void setThemePreset(int i) {
    themePreset = i;
    notifyListeners();
  }

  void setFullscreen(bool v) {
    fullscreen = v;
    notifyListeners();
  }

  void toggleSound() {
    soundOn = !soundOn;
    notifyListeners();
  }

  void setFontScale(double v) {
    fontScale = v;
    notifyListeners();
  }

  String get roleName {
    switch (role) {
      case UserRole.admin: return 'المدير';
      case UserRole.teacher: return 'المدرّس';
      case UserRole.assistant: return 'مساعد المدرّس';
      case UserRole.student: return 'الطالب';
      case UserRole.parent: return 'ولي الأمر';
      case UserRole.none: return 'زائر';
    }
  }

  bool get canPostNews => role == UserRole.admin || role == UserRole.teacher;

  /// منشورات مجتمع الأخبار - Firestore: collection news_posts
  final List<NewsPost> newsPosts = [];

  /// فيد رسائل اللايف بيتقرا ٢٠ في المرة (حد + دوران بـstartAfterDocument)
  /// بدل سحب `live_messages` كلها في كل فتحة لشاشة اللايف.
  final FeedPager livePager = FeedPager(CloudBackend.pullLiveMessagesPage);

  /// مؤشر مستقل لكل حصة: رسائل الحصة الواحدة بتتقرا لوحدها (٢٠ في الصفحة)،
  /// مش من نافذة عامة على كل الحصص.
  final Map<String, FeedPager> _liveSessionPagers = {};
  final Set<String> _liveSessionLoaded = {};
  final Set<String> _liveSessionLoading = {};
  final Map<String, String> _liveSessionError = {};

  FeedPager _livePagerFor(String sid) => _liveSessionPagers.putIfAbsent(
        sid,
        () => FeedPager(
          ({int limit = FeedPaging.pageSize, after}) => CloudBackend
              .pullLiveMessagesPage(limit: limit, after: after, sessionId: sid),
        ),
      );

  /// مؤشر الحصة، أو المؤشر العام لو فهرس فايرستور المركّب مش منشور بعد.
  FeedPager _livePagerFor2(String sid) => CloudBackend.liveSessionIndexMissing
      ? livePager
      : _livePagerFor(sid);

  bool liveHasMore(String sid) =>
      _liveSessionPagers[sid]?.hasMore ?? !CloudBackend.liveSessionIndexMissing;
  bool liveLoading(String sid) => _liveSessionLoading.contains(sid);
  String liveError(String sid) => _liveSessionError[sid] ?? '';

  /// أول ما شاشة الحصة تتفتح: أحدث ٢٠ رسالة من الحصة دي نفسها. لو الحصص لسه
  /// ما وصلتش من السيرفر، بنستنى لحظة ونعيد (الرسايل بتربط بالحصة بالـid).
  Future<void> ensureLiveSessionMessages(String sid) async {
    if (sid.isEmpty || _liveSessionLoaded.contains(sid)) return;
    for (var attempt = 0; attempt < 4; attempt++) {
      if (_liveSessions.any((s) => s.id == sid)) break;
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    _liveSessionLoaded.add(sid);
    await loadOlderLiveMessages(sid);
  }

  /// تحميل الصفحة الأقدم من رسائل حصة واحدة وضمّها للمحمّل. بترجع عدد
  /// الرسائل اللي اتضافت فعلًا (صفر = مفيش أقدم، أو في تحميل شغّال).
  Future<int> loadOlderLiveMessages(String sid,
      {int limit = FeedPaging.pageSize}) async {
    if (sid.isEmpty || _liveSessionLoading.contains(sid)) return 0;
    final pager = _livePagerFor2(sid);
    if (!pager.hasMore) return 0;
    _liveSessionLoading.add(sid);
    _liveSessionError.remove(sid);
    notifyListeners();
    var added = 0;
    try {
      final page = await pager.next(limit: limit);
      final before = <String>{
        for (final s in _liveSessions)
          for (final m in s._messages) m.id
      };
      for (final id in page.docs.keys) {
        if (!before.contains(id)) added++;
      }
      // نفس مسار الدمج اللي بتستخدمه المزامنة: بيضيف الجديد بس ومش بيمسح حاجة.
      applyLiveMerge(const <String, dynamic>{}, page.docs);
    } catch (_) {
      _liveSessionError[sid] = 'تعذر تحميل رسائل أقدم. جرّب تاني.';
    } finally {
      _liveSessionLoading.remove(sid);
      notifyListeners();
    }
    return added;
  }

  void addNewsPost(NewsPost p) {
    if (!canPostNews) return;
    newsPosts.insert(0, p);
    notifications.insert(0, AppNotification(actor:p.author, action:' نشر منشورًا جديدًا: ${p.text}', kind:'post', time:p.time, source:'آخر الأخبار', postId:p.id));
    notifyListeners();
  }

  bool canDeleteNewsPost(NewsPost p) => canManageOwned(p.ownerId);
  void deleteNewsPost(NewsPost p) {
    if (!canDeleteNewsPost(p)) return;
    newsPosts.remove(p);
    unawaited(CloudBackend.archiveDoc('news', p.id));
    notifyListeners();
  }

  static const storyReactionEmojis = ['❤️', '👍', '😂'];

  String? myStoryReaction(NewsPost p) {
    for (final e in p.reactions.entries) {
      if (e.value.contains(actorId)) return e.key;
    }
    return null;
  }

  int storyReactionCount(NewsPost p, String emoji) => p.reactions[emoji]?.length ?? 0;

  /// تفاعل مع ستوري: نفس الإيموجي مرة ثانية يلغيه. يتسجل بمعرّف الحساب ويُدفع مباشرة لمستند الخبر.
  void reactToStory(NewsPost p, String emoji) {
    if (role == UserRole.none || actorId.isEmpty || !p.story || !newsPosts.contains(p) || !storyReactionEmojis.contains(emoji)) return;
    final before = myStoryReaction(p);
    for (final set in p.reactions.values) { set.remove(actorId); }
    if (before != emoji) p.reactions.putIfAbsent(emoji, () => <String>{}).add(actorId);
    if (before != emoji && p.ownerId.isNotEmpty && p.ownerId != actorId) {
      notifications.insert(0, AppNotification(actor: userName.isEmpty ? roleName : userName, action: ' تفاعل $emoji مع الستوري بتاعتك', kind: 'react', time: DateTime.now(), source: 'آخر الأخبار', recipientId: p.ownerId, postId: p.id));
    }
    notifyListeners();
    unawaited(CloudBackend.pushCollection('news', {p.id: p.storyEngagementCloud()}));
  }

  /// رد على ستوري يوصل لصاحبها: يتخزن في مستند الخبر نفسه ويظهر له في عارض الستوري.
  void replyToStory(NewsPost p, String text) {
    final t = text.trim();
    if (role == UserRole.none || actorId.isEmpty || !p.story || !newsPosts.contains(p) || t.isEmpty || t.length > 500) return;
    final name = userName.isEmpty ? roleName : userName;
    p.replies.add(NewsComment(name, t, DateTime.now()));
    if (p.ownerId.isNotEmpty && p.ownerId != actorId) {
      notifications.insert(0, AppNotification(actor: name, action: ' رد على الستوري بتاعتك: $t', kind: 'comment', time: DateTime.now(), source: 'آخر الأخبار', recipientId: p.ownerId, postId: p.id));
    }
    notifyListeners();
    unawaited(CloudBackend.pushCollection('news', {p.id: p.storyEngagementCloud()}));
  }

  void toggleLikeNewsPost(NewsPost p) {
    p.liked = !p.liked;
    p.likes += p.liked ? 1 : -1;
    notifyListeners();
  }

  void addNewsComment(NewsPost p, String text) {
    p.comments.add(NewsComment(userName.isEmpty ? roleName : userName, text, DateTime.now()));
    notifyListeners();
  }

  void voteNewsPoll(NewsPost p, int i) {
    if (p.myVote != null || i < 0 || i >= p.pollVotes.length) return;
    p.myVote = i;
    p.pollVotes[i]++;
    notifyListeners();
  }
  /// المحادثات - Firestore: collection chats
  final List<ChatConversation> chats = [];

  int get unreadChats => !privateMirrorCurrent ? 0 : chats.fold(0, (sum, c) => sum + c.unread);

  void markChatRead(ChatConversation c) {
    if (c.unread == 0) return;
    c.unread = 0;
    notifyListeners();
  }

  void sendChatMessage(ChatConversation c, String text) {
    c.messages.add(ChatMessage(
      author: userName.isEmpty ? roleName : userName,
      text: text,
      time: DateTime.now(),
      mine: true,
    ));
    c.time = DateTime.now();
    notifyListeners();
  }

  /// الإشعارات - Firestore: collection notifications
  final List<AppNotification> notifications = [];

  /// طلبات الإضافة (تسجيلات جديدة بانتظار موافقة المدير) - تُسحب للمدير فقط.
  /// Firestore: collection registration_requests
  final Map<String, Map<String, dynamic>> registrationRequests = {};
  final Set<String> _seenRegistrationIds = {};

  /// Drop admin-only review data on session/role changes. General notices stay.
  void clearRegistrationReviewState({bool notify = false}) {
    final changed = registrationRequests.isNotEmpty || _seenRegistrationIds.isNotEmpty ||
        notifications.any((n) => n.kind == 'registration');
    registrationRequests.clear();
    _seenRegistrationIds.clear();
    notifications.removeWhere((n) => n.kind == 'registration');
    if (notify && changed) displayConfirmedConfig(notifyListeners);
  }

  /// يخزّن طلبات الإضافة ويولّد إشعارًا للمدير عند كل طلب جديد.
  void applyRegistrationRequests(Map<String, Map<String, dynamic>> reqs) {
    if (role != UserRole.admin || roleEpoch != AuthEpoch.currentEpoch || actorId.isEmpty) {
      clearRegistrationReviewState(notify: true);
      return;
    }
    registrationRequests
      ..clear()
      ..addAll(reqs);
    var added = false;
    for (final e in reqs.entries) {
      if (_seenRegistrationIds.contains(e.key)) continue;
      _seenRegistrationIds.add(e.key);
      added = true;
      final d = e.value;
      final rr = '${d['requestedRole'] ?? 'student'}';
      final rl = rr == 'teacher' ? 'مدرّس' : rr == 'assistant' ? 'مساعد مدرّس' : 'طالب';
      var t = DateTime.now();
      final c = '${d['createdAt'] ?? ''}';
      if (c.isNotEmpty) t = DateTime.tryParse(c) ?? t;
      notifications.insert(0, AppNotification(
        actor: '${d['name'] ?? 'شخص جديد'}',
        action: ' حاول يسجّل حساب $rl - اضغط لمراجعة الطلب.',
        kind: 'registration',
        time: t,
        source: 'طلبات الإضافة',
        requestId: e.key,
        recipientId: actorId,
      ));
    }
    if (added || reqs.isNotEmpty) notifyListeners();
  }

  List<AppNotification> get visibleNotifications => !privateMirrorCurrent ? List.unmodifiable(const <AppNotification>[]) : List.unmodifiable(notifications.where((n) {
    if (n.kind == 'registration' &&
        (role != UserRole.admin || roleEpoch != AuthEpoch.currentEpoch || actorId.isEmpty)) return false;
    return n.recipientId == null ||
        (role != UserRole.none && actorId.isNotEmpty && n.recipientId == actorId);
  }));
  int get unreadNotifications => visibleNotifications.where((n) => !n.read).length;

  void setNotificationRead(AppNotification n, bool v) {
    if (!visibleNotifications.contains(n) || n.read == v) return;
    n.read = v;
    notifyListeners();
  }

  void deleteNotification(AppNotification n) {
    if(!visibleNotifications.contains(n))return;
    notifications.remove(n);
    notifyListeners();
  }

  /// موديلات فرعون - الأسماء متأكد منها من مصادرها الرسمية (أكتوبر 2026)
  /// Firestore: config/faraon_models
  final List<FaraonModel> faraonModels = const [
    FaraonModel(id: 'qwen_38', name: 'Qwen 3.8 27B', provider: 'Cloudflare', kind: 'text', freeTier: true, note: 'نصوص وتفكير وكود - ضمن الحصة المجانية اليومية'),
    FaraonModel(id: 'qwen_30', name: 'Qwen3 30B A3B', provider: 'Cloudflare', kind: 'text', freeTier: true, note: 'اتوقف عند Cloudflare في 2026-11-20 - بديله Llama 4 Scout', retired: true),
    FaraonModel(id: 'cf_llama4', name: 'Llama 4 Scout 17B', provider: 'Cloudflare', kind: 'text', freeTier: true, note: 'بديل Qwen3 30B اللي اتوقف - مجاني ضمن الحصة اليومية'),
    FaraonModel(id: 'qwen_coder', name: 'Qwen2.5 Coder 32B', provider: 'Cloudflare', kind: 'text', freeTier: true, note: 'متخصص في البرمجة - ضمن الحصة المجانية اليومية'),
    FaraonModel(id: 'zai_45', name: 'GLM 4.5 Flash', provider: 'Z.ai', kind: 'text', freeTier: true, note: 'سريع وعربي مصري كويس - مجاني'),
    FaraonModel(id: 'gemini_flash', name: 'Gemini 3.1 Flash', provider: 'Google', kind: 'text', freeTier: true, note: 'مجاني بمفتاح AI Studio - حدود يومية'),
    FaraonModel(id: 'gemini_pro', name: 'Gemini 3 Pro', provider: 'Google', kind: 'text', freeTier: true, note: 'مش مربوط على السيرفر - مش بيتنفذ، متوقف لحد ما يتربط', retired: true),
    FaraonModel(id: 'groq_120', name: 'GPT-OSS 120B', provider: 'Groq', kind: 'text', freeTier: true, note: 'الأقوى والأسرع - مصري كويس جدًا - مجاني'),
    FaraonModel(id: 'cf_mistral', name: 'Mistral Small 3.1', provider: 'Cloudflare', kind: 'text', freeTier: true, note: 'عربي نضيف ويقرا الصور - مجاني'),
    FaraonModel(id: 'groq_20', name: 'GPT-OSS 20B', provider: 'Groq', kind: 'text', freeTier: true, note: 'سريع جدًا - أخف في الجودة - مجاني'),
    FaraonModel(id: 'mistral', name: 'Mistral Large', provider: 'Mistral', kind: 'text', freeTier: false, note: 'غير متاح: الحد المجاني للحساب صفر حاليًا'),
    FaraonModel(id: 'openrouter', name: 'OpenRouter - موديلات مجانية', provider: 'OpenRouter', kind: 'text', freeTier: true, note: 'مجاني - مقفول على المدير والمدرسين بس (قرار محمد 2026-12-07)', staffOnly: true),
    FaraonModel(id: 'nemotron_ultra', name: 'Nemotron 3 Ultra', provider: 'NVIDIA', kind: 'text', freeTier: true, note: 'الأقوى في القايمة - للمدير والمدرسين بس (شروط NVIDIA)', staffOnly: true),
    FaraonModel(id: 'pollinations', name: 'Pollinations', provider: 'Pollinations', kind: 'text', freeTier: true, note: 'مجاني بدون مفتاح - بحدود'),
    FaraonModel(id: 'gpt_astra', name: 'GPT-6 Astra', provider: 'OpenAI', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح OpenAI من الأدمن'),
    FaraonModel(id: 'gpt_sol', name: 'GPT-6.1 Sol', provider: 'OpenAI', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح OpenAI من الأدمن'),
    FaraonModel(id: 'gpt_luna', name: 'GPT-6 Luna', provider: 'OpenAI', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح OpenAI من الأدمن'),
    FaraonModel(id: 'claude_opus', name: 'Claude Opus 5.5', provider: 'Anthropic', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح Anthropic من الأدمن'),
    FaraonModel(id: 'claude_sonnet', name: 'Claude Sonnet 5.5', provider: 'Anthropic', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح Anthropic من الأدمن'),
    FaraonModel(id: 'claude_haiku', name: 'Claude Haiku 5.5', provider: 'Anthropic', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح Anthropic من الأدمن'),
    FaraonModel(id: 'grok', name: 'Grok 4.7', provider: 'xAI', kind: 'text', freeTier: false, note: 'مدفوع - مفتاح xAI من الأدمن'),
    FaraonModel(id: 'deepseek_pro', name: 'DeepSeek V4 Pro', provider: 'DeepSeek', kind: 'text', freeTier: false, note: 'مدفوع (رخيص) - مفتاح DeepSeek من الأدمن'),
    FaraonModel(id: 'deepseek_flash', name: 'DeepSeek Flash', provider: 'DeepSeek', kind: 'text', freeTier: false, note: 'مدفوع (رخيص) - مفتاح DeepSeek من الأدمن'),
    FaraonModel(id: 'nano_banana_2', name: 'Nano Banana 2.1', provider: 'Google', kind: 'image', freeTier: false, note: 'Gemini 3.1 Flash Image - مدفوع في الـAPI، مش مجاني'),
    FaraonModel(id: 'cf_flux', name: 'FLUX Schnell', provider: 'Cloudflare', kind: 'image', freeTier: true, note: 'سريع وجودة عالية - مجاني'),
    FaraonModel(id: 'pollinations_img', name: 'Pollinations - Flux', provider: 'Pollinations', kind: 'image', freeTier: true, note: 'مجاني بدون مفتاح - بحدود'),
    FaraonModel(id: 'nano_banana_pro', name: 'Nano Banana Pro', provider: 'Google', kind: 'image', freeTier: false, note: 'Gemini 3 Pro Image - مدفوع في الـ API'),
    FaraonModel(id: 'imagen', name: 'Imagen 4', provider: 'Google', kind: 'image', freeTier: false, note: 'مدفوع - مفتاح Google بفوترة'),
    FaraonModel(id: 'gpt_image', name: 'GPT Image', provider: 'OpenAI', kind: 'image', freeTier: false, note: 'مدفوع - مفتاح OpenAI من الأدمن'),
    FaraonModel(id: 'veo', name: 'Veo 3.1', provider: 'Google', kind: 'video', freeTier: false, note: 'مدفوع بالثانية - مفيش مزود فيديو مجاني حاليًا'),
    FaraonModel(id: 'sora', name: 'Sora 2', provider: 'OpenAI', kind: 'video', freeTier: false, note: 'مدفوع - مفتاح OpenAI من الأدمن'),
  ];

  /// ترتيب الاحتياط التلقائي لكل نوع - بيتحكم فيه المدير من شاشة الربط
  /// Firestore: config/faraon_chains
  final Map<String, List<String>> faraonChains = {
    'text': ['groq_120', 'qwen_38', 'cf_mistral', 'cf_llama4', 'qwen_coder', 'groq_20', 'zai_45', 'openrouter', 'gemini_flash', 'pollinations'],
    'image': ['cf_flux', 'pollinations_img'],
    'video': ['veo'],
  };

  /// auto_<kind> أو id موديل محدد
  String faraonModelId = 'auto_text';

  /// فاضل كام رسالة نصية من الحد اليومي المجاني (آخر قيمة رجعت من الخدمة)
  int? faraonTextRemaining;
  /// فاضل كام طلب لكل نوع (text/code/image) النهارده
  final Map<String, int> faraonRemaining = {};

  FaraonModel faraonModelById(String id) =>
      faraonModels.firstWhere((m) => m.id == id, orElse: () => faraonModels.first);

  void selectFaraonModel(String id) {
    faraonModelId = id;
    notifyListeners();
  }

  /// موديل تنفيذ البحث لما الوضع «بحث فرعون»: null = تلقائي
  String? faraonSearchModelId;
  void selectFaraonSearchModel(String? id) {
    faraonSearchModelId = id;
    notifyListeners();
  }

  /// الموديلات اللي تظهر للمستخدم حسب دوره: المدير والمدرس بيشوفوا موديلات الفريق كمان.
  bool get faraonStaff => role == UserRole.admin || role == UserRole.teacher;

  /// توفر الموديلات على السيرفر (id → متاح؟). فاضي = لسه مش معروف، وبنعتبر الكل متاح.
  /// مصدره worker فرعون (kind: models) — عشان أي موديل مش شغال خالص يتشال من القايمة بدل ما يخدع.
  Map<String, bool> faraonModelAvailability = {};
  DateTime? _faraonAvailabilityAt;

  Future<void> refreshFaraonModelAvailability({bool force = false}) async {
    final at = _faraonAvailabilityAt;
    if (!force && at != null && DateTime.now().difference(at).inSeconds < 600) return;
    _faraonAvailabilityAt = DateTime.now();
    final live = await FaraonApi.models();
    if (live == null) return;
    faraonModelAvailability = live;
    // لو الموديل المختار نفسه بقى مش متاح، نرجع للتلقائي بدل ما يفضل مختار ومش شغال
    if (faraonModelAvailability[faraonModelId] == false) faraonModelId = 'auto_text';
    notifyListeners();
  }

  /// اسم الموديل من غير ما نقع على أول موديل في القايمة لو الـid مش معروف.
  String faraonModelNameOr(String id) {
    for (final m in faraonModels) {
      if (m.id == id) return m.name;
    }
    return id;
  }

  /// هل المستخدم الحالي يشوف الموديل ده في القايمة؟ (المتوقف، موديلات الفريق، والمش متاح بتتفلتر)
  bool faraonCanSee(FaraonModel m) =>
      !m.retired && (faraonStaff || !m.staffOnly) && (faraonModelAvailability[m.id] ?? true);

  /// قايمة الموديلات لنوع معين، من غير المتوقف، ومع موديلات الفريق للمدير والمدرس بس.
  List<FaraonModel> faraonModelsFor(String kind) =>
      faraonModels.where((m) => m.kind == kind && faraonCanSee(m)).toList();

  /// ضيف/شيل موديل من ترتيب الاحتياط التلقائي (من شاشة قايمة الموديلات).
  void toggleFaraonChain(String kind, String id) {
    final chain = faraonChains[kind];
    if (chain == null) return;
    if (chain.contains(id)) {
      chain.remove(id);
    } else {
      chain.add(id);
    }
    notifyListeners();
  }

  void moveFaraonModel(String kind, int i, int dir) {
    final chain = faraonChains[kind]!;
    final j = i + dir;
    if (j < 0 || j >= chain.length) return;
    final t = chain[i];
    chain[i] = chain[j];
    chain[j] = t;
    notifyListeners();
  }

  /// محادثات فرعون - Firestore: collection faraon_chats
  final List<FaraonChat> faraonChats = [];
  int? currentFaraonChat;

  FaraonChat? get activeFaraonChat =>
      currentFaraonChat != null && currentFaraonChat! < faraonChats.length
          ? faraonChats[currentFaraonChat!]
          : null;

  String? _historyUid;

  /// فشل آخر تحميل لمحادثات فرعون من السحابة. القايمة فاضية + فشل ≠ «مفيش
  /// محادثات»: المستخدم ممكن يكون عنده محادثات وقراءتها هي اللي فشلت.
  Object? faraonHistoryError;

  /// إعادة محاولة تحميل محادثات فرعون بعد فشل (زر «إعادة المحاولة»).
  Future<void> retryFaraonHistory() async {
    final uid = CloudBackend.uid;
    if (uid.isEmpty) return;
    _historyUid = null;
    faraonHistoryError = null;
    await loadFaraonHistory(uid);
    notifyListeners();
  }

  Future<void> loadFaraonHistory(String? uid) async {
    if (uid == null || _historyUid == uid) return;
    _historyUid = uid;
    try {
      final rows = await FaraonHistory.load();
      faraonHistoryError = null;
      for (final r in rows) {
        if (faraonChats.any((c) => c.id == r['id'])) continue;
        final t = r['time'];
        final c = FaraonChat('${r['title']}', t == null ? DateTime.now() : (t as dynamic).toDate() as DateTime);
        c.id = r['id'] as String?;
        c.pinned = r['pinned'] == true;
        c.mode = r['mode'] as String?;
        c.searchModel = r['sm'] as String?;
        for (final m in (r['messages'] as List? ?? const [])) {
          if (m is Map) {
            Uint8List? img;
            if (m['i'] is String && (m['i'] as String).isNotEmpty) {
              try { img = base64Decode(m['i'] as String); } catch (_) {}
            }
            var localOk = 0;
            String? savedLocalKey;
            if (img == null && m['il'] == 3) localOk = 3; // فشل حفظ معروف وقت التوليد
            if (m['ik'] is String && (m['ik'] as String).startsWith('$uid|')) {
              // صورة محلية على الجهاز ده لنفس المستخدم بس — المفتاح بيتحفظ مع الرسالة حتى لو الصورة مش موجودة هنا
              savedLocalKey = m['ik'] as String;
              if (img == null) {
                img = await FaraonLocalImages.get(savedLocalKey);
                localOk = img != null ? 1 : 2;
              }
            }
            if ('${m['t']}'.isEmpty && img == null && localOk != 2 && localOk != 3) continue; // صورة قديمة مش متخزنة - من غير صف فاضي (لو محلية وفشلت بتظهر بحالة الفشل)
            final msg = FaraonMessage('${m['t']}', DateTime.now(), mine: m['m'] == true, error: m['e'] == true, image: img, localImg: localOk, localKey: savedLocalKey, provider: m['p'] is String ? m['p'] as String : null, model: m['pm'] is String ? m['pm'] as String : null, requested: m['rq'] is String ? m['rq'] as String : null, fellBack: m['fb'] == true, webSearch: m['ws'] is String ? m['ws'] as String : null);
            if (m['src'] is List) msg.sources = [for (final src in (m['src'] as List)) if (src is Map) ('${src['t']}', '${src['u']}') else if (src is List && src.length >= 2) ('${src[0]}', '${src[1]}')];
            if (m['q'] is List) msg.quiz = [for (final q in (m['q'] as List)) if (q is Map && q['o'] is List) ('${q['q']}', [for (final o in (q['o'] as List)) '$o'], (_cloudNum(q['c']))?.toInt() ?? 0)];
            if (m['g'] != null) msg.grounded = m['g'] == true;
            c.messages.add(msg);
          }
        }
        // محادثات قديمة قبل حفظ المود: لو فيها مصادر/اختبار يبقى كانت بحث فرعون
        c.mode ??= c.messages.any((m) => (m.sources?.isNotEmpty ?? false) || (m.quiz?.isNotEmpty ?? false)) ? 'search' : null;
        faraonChats.add(c);
      }
      _sortFaraonChats();
      notifyListeners();
    } catch (e) {
      // مش «مفيش محادثات» — التحميل فشل. بنسجّل السبب عشان الشاشة تقوله.
      faraonHistoryError = e;
      _historyUid = null;
      notifyListeners();
    }
  }

  void _sortFaraonChats() {
    final active = activeFaraonChat;
    faraonChats.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.time.compareTo(a.time);
    });
    if (active != null) currentFaraonChat = faraonChats.indexOf(active);
  }

  /// آخر صورة فشل حفظها المحلي — الواجهة بتعرض تحذير فوري وبتنضف الحقل
  FaraonMessage? faraonLocalSaveFailed;
  final Set<FaraonMessage> _localFailNotified = {};
  void clearFaraonLocalSaveFailed() { faraonLocalSaveFailed = null; }

  Future<void> _saveFaraonChat(FaraonChat c) async {
    // حد Firestore للمستند 1MB: ميزانية إجمالية لكل الصور في المحادثة (base64 بيكبّر ~4/3)
    // الأولوية للأحدث؛ اللي مش بيسعه المستند بينزل بدون صورة، مش بيضيع الرسالة النصية
    final uid = _historyUid ?? '';
    if (c.id == null && uid.isNotEmpty) c.id = FaraonHistory.newId();
    const imgBudget = 650 * 1024;
    var imgUsed = 0;
    final persistImg = <FaraonMessage, String>{};
    final localKeys = <FaraonMessage, String>{};
    for (final m in c.messages.reversed) {
      final im = m.image;
      if (im == null || im.isEmpty) continue;
      if (im.length > 400 * 1024) {
        // صورة أكبر من حد المستند: تتخزن محلي على الجهاز ده بس (مش مزامنة)
        if (uid.isNotEmpty && c.id != null) {
          // حماية: أي فشل/استثناء في التخزين المحلي ميعطلش حفظ النص والمحادثة
          try {
            final k = FaraonLocalImages.keyFor(uid, c.id!, im);
            // سقف زمني صارم: أي علقان في التخزين المحلي ميعطلش حفظ النص/المحادثة ولا التنبيه
            final ok = await FaraonLocalImages.put(k, im).timeout(const Duration(seconds: 8), onTimeout: () => false);
            // 1 = اتخزنت محلي، 3 = الحفظ المحلي فشل (ماتخزنتش في أي حتة)
            m.localImg = ok ? 1 : 3;
            if (ok) { localKeys[m] = k; m.localKey = k; }
          } catch (_) {
            m.localImg = 3;
          }
        } else {
          m.localImg = 3;
        }
        continue;
      }
      m.localImg = 0;
      m.localKey = null; // الصورة هتتحفظ مضمّنة في السجل - مفيش مفتاح محلي
      final b = base64Encode(im);
      if (imgUsed + b.length > imgBudget) continue;
      imgUsed += b.length;
      persistImg[m] = b;
    }
    if (uid.isNotEmpty && c.id != null) {
      // حافظ على مفاتيح الرسائل اللي لسه في المحادثة حتى لو صورتها مش في الذاكرة دلوقتي
      final keep = {...localKeys.values, for (final m in c.messages) if (m.localKey != null) m.localKey!};
      try { await FaraonLocalImages.reconcile(uid, c.id!, keep).timeout(const Duration(seconds: 8), onTimeout: () {}); } catch (_) {}
    }
    for (final m in c.messages) {
      if (m.localImg == 3 && m.image != null && !_localFailNotified.contains(m)) {
        _localFailNotified.add(m);
        faraonLocalSaveFailed = m;
        notifyListeners();
      }
    }
    final ms = [for (final m in c.messages) if (!m.loading && (m.text.isNotEmpty || persistImg.containsKey(m) || localKeys.containsKey(m) || m.localImg == 3 || m.localKey != null)) {
      't': m.text.length > 6000 ? m.text.substring(0, 6000) : m.text, 'm': m.mine, 'e': m.error,
      if (persistImg[m] != null) 'i': persistImg[m],
      if (localKeys[m] != null) 'ik': localKeys[m] else if (m.localKey != null && m.image == null) 'ik': m.localKey,
      if (m.localImg == 3) 'il': 3,
      if (m.sources != null && m.sources!.isNotEmpty) 'src': [for (final src in m.sources!) {'t': src.$1, 'u': src.$2}],
      if (m.quiz != null && m.quiz!.isNotEmpty) 'q': [for (final q in m.quiz!) {'q': q.$1, 'o': q.$2, 'c': q.$3}],
      if (m.provider != null && m.provider!.isNotEmpty) 'p': m.provider,
      if (m.model != null && m.model!.isNotEmpty) 'pm': m.model,
      if (m.requested != null && m.requested!.isNotEmpty) 'rq': m.requested,
      if (m.fellBack) 'fb': true,
      if (m.webSearch != null) 'ws': m.webSearch,
      'g': m.grounded,
    }];
    // سلسلة الحفظ لكل محادثة: لو فيه حفظ لسه شغال، استناه الأول — من غير كده أول كتابة بطيئة
    // (id لسه null) تتكرر كمستند جديد وتظهر المحادثة مرتين
    final inflight = c.saveInflight;
    if (inflight != null) { try { c.id ??= await inflight; } catch (_) {} }
    final fut = FaraonHistory.save(id: c.id, title: c.title, time: c.time, pinned: c.pinned, messages: ms, mode: c.mode, searchModel: c.searchModel);
    c.saveInflight = fut;
    try {
      c.id = await fut.timeout(const Duration(seconds: 12));
      if (c.saveFailed || c.savePending) { c.saveFailed = false; c.savePending = false; notifyListeners(); }
    } on TimeoutException {
      // مش فشل مؤكد: الكتابة لسه جارية وغالبًا بتكمّل في الخلفية — اعرض "لسه بيتحفظ" وحدّث بالنتيجة الحقيقية لما تخلص
      debugPrint('faraon chat save slow (>12s), waiting for the real outcome');
      if (!c.savePending) { c.savePending = true; notifyListeners(); }
      fut.then((fid) {
        c.id ??= fid;
        if (c.savePending || c.saveFailed) { c.savePending = false; c.saveFailed = false; notifyListeners(); }
      }).catchError((e) {
        // فشل حقيقي بعد الانتظار: سجّله واعرض تحذير عدم الحفظ
        debugPrint('faraon chat save failed after wait: $e');
        c.savePending = false;
        if (!c.saveFailed) { c.saveFailed = true; notifyListeners(); }
      });
    } catch (e) {
      // ممنوع البلع الصامت: سجّل الخطأ واعرض تحذير مرئي في المحادثة
      debugPrint('faraon chat save failed: $e');
      c.savePending = false;
      if (!c.saveFailed) { c.saveFailed = true; notifyListeners(); }
    }
    if (identical(c.saveInflight, fut)) c.saveInflight = null;
  }

  void removeFaraonMessage(FaraonChat c, FaraonMessage m) {
    if (!c.messages.remove(m)) return;
    c.time = DateTime.now();
    notifyListeners();
    _saveFaraonChat(c);
  }

  void toggleFaraonPin(FaraonChat c) {
    c.pinned = !c.pinned;
    _sortFaraonChats();
    notifyListeners();
    _saveFaraonChat(c);
  }

  Future<void> deleteFaraonChat(FaraonChat c) async {
    final active = activeFaraonChat;
    faraonChats.remove(c);
    currentFaraonChat = (active == null || active == c) ? null : faraonChats.indexOf(active);
    notifyListeners();
    if (c.id != null) { try { await FaraonHistory.delete(c.id!); } catch (_) {} }
    final uid = _historyUid;
    if (uid != null && c.id != null) { await FaraonLocalImages.deleteChat(uid, c.id!); }
  }

  void newFaraonChat() {
    faraonChats.insert(0, FaraonChat('محادثة جديدة', DateTime.now()));
    currentFaraonChat = 0;
    notifyListeners();
  }

  void openFaraonChat(int i) {
    currentFaraonChat = i;
    final cht = faraonChats[i];
    final m = cht.mode;
    if (m != null && m != faraonModelId) faraonModelId = m;
    if (m == 'search') faraonSearchModelId = cht.searchModel;
    notifyListeners();
  }

  bool faraonBusy = false;

  Future<void> sendFaraonMessage(String text, {String? forceModel}) async {
    if (faraonBusy) return;
    if (activeFaraonChat == null) newFaraonChat();
    final c = activeFaraonChat!;
    final model = forceModel ?? faraonModelId;
    c.mode = model;
    if (model == 'search') c.searchModel = faraonSearchModelId;
    c.messages.add(FaraonMessage(text, DateTime.now(), mine: true));
    if (c.title == 'محادثة جديدة') {
      c.title = text.length > 28 ? '${text.substring(0, 28)}...' : text;
    }
    c.time = DateTime.now();
    if (model == 'auto_video') {
      c.messages.add(FaraonMessage('توليد الفيديو مش متاح لسه: مفيش مزود فيديو مجاني ثابت. المتاح دلوقتي: نصوص، برامج وكود، وصور.', DateTime.now(), error: true));
      notifyListeners();
      return;
    }
    if (model == 'ask_curriculum' || model == 'video_edit' || model == 'voice') {
      c.messages.add(FaraonMessage('الأداة دي ليها شاشة مستقلة. افتحها من نوع التوليد في القايمة اللي فوق.', DateTime.now(), error: true));
      notifyListeners();
      return;
    }
    final kind = model == 'search' ? 'search' : model == 'auto_image' ? 'image' : model == 'auto_code' ? 'code' : 'text';
    if (kind == 'text') {
      final offline = matchOfflineAnswer(text, role);
      if (offline != null) {
        c.messages.add(FaraonMessage(offline, DateTime.now()));
        notifyListeners();
        return;
      }
    }
    faraonBusy = true;
    c.messages.add(FaraonMessage('', DateTime.now(), loading: true, tool: kind));
    notifyListeners();
    final hist = <(String, bool)>[];
    if (kind == 'code') {
      // كود: السياق بس من آخر رد كود (للتعديل عليه)، عشان طلبات تانية مالهاش علاقة ما تتلخبطش
      final ms = c.messages.where((m) => !(m.loading || m.error || m.image != null || m.text.isEmpty)).toList();
      var start = ms.length - 1;
      for (var k = ms.length - 2; k >= 0; k--) {
        if (!ms[k].mine && (ms[k].text.contains('```') || ms[k].text.contains('<html') || ms[k].text.contains('<!DOCTYPE'))) {
          start = k > 0 ? k - 1 : k;
          break;
        }
      }
      for (var k = start; k < ms.length; k++) {
        final t = ms[k].text;
        hist.add((t.length > 5500 ? t.substring(0, 5500) : t, ms[k].mine));
      }
    } else if (kind != 'image') {
      for (final m in c.messages) {
        if (m.loading || m.error || m.image != null || m.text.isEmpty) continue;
        hist.add((m.text.length > 5500 ? m.text.substring(0, 5500) : m.text, m.mine));
      }
    } else if (kind == 'search') {
      for (final m in c.messages) {
        if (m.loading || m.error || m.image != null || m.text.isEmpty) continue;
        hist.add((m.text.length > 1500 ? m.text.substring(0, 1500) : m.text, m.mine));
      }
    } else {
      hist.add((text, true));
    }
    final recent = kind == 'search' ? hist.sublist(hist.length > 4 ? hist.length - 4 : 0) : (hist.length > 10 ? hist.sublist(hist.length - 10) : hist);
    const pickable = {'qwen_38', 'qwen_coder', 'groq_120', 'groq_20', 'cf_mistral', 'zai_45', 'gemini_flash', 'openrouter', 'pollinations', 'cf_flux', 'pollinations_img', 'cf_llama4', 'nemotron_ultra'};
    // البحث بيستخدم موديل البحث المختار (لو موجود)، غير كده الموديل المختار للوضع الحالي
    final effModel = kind == 'search' ? faraonSearchModelId : (pickable.contains(model) ? model : null);
    final r = await FaraonApi.generate(kind, recent, model: effModel != null && pickable.contains(effModel) ? effModel : null);
    if (r.remaining != null) { faraonTextRemaining = r.remaining; faraonRemaining[kind] = r.remaining!; }
    final i = c.messages.indexWhere((m) => m.loading);
    final msg = r.error != null
        ? FaraonMessage(r.error!, DateTime.now(), error: true)
        : FaraonMessage(r.text ?? '', DateTime.now(), image: r.image, sources: r.sources, quiz: r.quiz, grounded: r.grounded, provider: r.provider, model: r.model, requested: r.requested, fellBack: r.fellBack, webSearch: r.webSearch);
    if (i >= 0) { c.messages[i] = msg; } else { c.messages.add(msg); }
    faraonBusy = false;
    c.time = DateTime.now();
    _sortFaraonChats();
    notifyListeners();
    _saveFaraonChat(c);
  }

  Future<String?> sendFaraonAttachment(String fileName, Uint8List bytes, {required bool isImage, String mime = ''}) async {
    if (faraonBusy) return 'استنى الرد الحالي يخلص الأول';
    if (activeFaraonChat == null) newFaraonChat();
    final c = activeFaraonChat!;
    c.messages.add(FaraonMessage(isImage ? 'رفع صورة: $fileName' : 'رفع ملف: $fileName', DateTime.now(), mine: true));
    if (c.title == 'محادثة جديدة') c.title = fileName.length > 28 ? '${fileName.substring(0, 28)}...' : fileName;
    c.time = DateTime.now();
    faraonBusy = true;
    c.messages.add(FaraonMessage('', DateTime.now(), loading: true));
    notifyListeners();
    final r = isImage ? await FaraonApi.extractMedia(bytes, mime) : await FaraonApi.extractPdf(bytes);
    final i = c.messages.indexWhere((m) => m.loading);
    final msg = r.error != null
        ? FaraonMessage(r.error!, DateTime.now(), error: true)
        : FaraonMessage(isImage ? 'ده اللي قدرت أقرأه من الصورة:\n${r.text ?? ''}' : 'نص الملف المستخرج:\n${r.text ?? ''}', DateTime.now());
    if (i >= 0) { c.messages[i] = msg; } else { c.messages.add(msg); }
    faraonBusy = false;
    c.time = DateTime.now();
    _sortFaraonChats();
    notifyListeners();
    _saveFaraonChat(c);
    return null;
  }

  /// دمج/تعديل صورتين مرجعيتين (الأولى مرجع القطعة، التانية الشخص) - نتيجة مولدة مع تنبيه إن التفاصيل ممكن تتغير
  Future<String?> sendFaraonImageEdit(String prompt, Uint8List first, Uint8List second) async {
    if (faraonBusy) return 'استنى الرد الحالي يخلص الأول';
    if (activeFaraonChat == null) newFaraonChat();
    final c = activeFaraonChat!;
    final label = prompt.isEmpty ? 'تعديل الصورتين بالذكاء الاصطناعي' : prompt;
    c.messages.add(FaraonMessage(label, DateTime.now(), mine: true, image: first));
    if (c.title == 'محادثة جديدة') c.title = 'تعديل صورتين';
    c.time = DateTime.now();
    faraonBusy = true;
    c.messages.add(FaraonMessage('', DateTime.now(), loading: true, tool: 'image'));
    notifyListeners();
    final r = await FaraonApi.imageEdit(first, second, prompt);
    if (r.remaining != null) faraonRemaining['image_edit'] = r.remaining!;
    final i = c.messages.indexWhere((m) => m.loading);
    final msg = r.error != null
        ? FaraonMessage(r.error!, DateTime.now(), error: true)
        : FaraonMessage('اتولدت من الصورتين. تنبيه: التفاصيل ممكن تتغيّر عن الأصل - النتيجة للتصور مش نسخة مطابقة.', DateTime.now(), image: r.image, provider: r.provider);
    if (i >= 0) { c.messages[i] = msg; } else { c.messages.add(msg); }
    faraonBusy = false;
    c.time = DateTime.now();
    _sortFaraonChats();
    notifyListeners();
    _saveFaraonChat(c);
    return null;
  }

  /// صورة مست staged + سؤال المستخدم عليها (مش رفع فوري)
  Future<String?> sendFaraonImageQuestion(String fileName, Uint8List bytes, {required String mime, required String question}) async {
    if (faraonBusy) return 'استنى الرد الحالي يخلص الأول';
    if (activeFaraonChat == null) newFaraonChat();
    final c = activeFaraonChat!;
    c.messages.add(FaraonMessage(question, DateTime.now(), mine: true, image: bytes));
    if (c.title == 'محادثة جديدة') c.title = question.length > 28 ? '${question.substring(0, 28)}...' : question;
    c.time = DateTime.now();
    faraonBusy = true;
    c.messages.add(FaraonMessage('', DateTime.now(), loading: true));
    notifyListeners();
    final r = await FaraonApi.extractMedia(bytes, mime, question: question);
    final i = c.messages.indexWhere((m) => m.loading);
    final msg = r.error != null
        ? FaraonMessage(r.error!, DateTime.now(), error: true)
        : FaraonMessage(r.text ?? '', DateTime.now());
    if (i >= 0) { c.messages[i] = msg; } else { c.messages.add(msg); }
    faraonBusy = false;
    c.time = DateTime.now();
    _sortFaraonChats();
    notifyListeners();
    _saveFaraonChat(c);
    return null;
  }

  bool get isStaff => role == UserRole.admin || role == UserRole.teacher || role == UserRole.assistant;
}

/// قيمة نصية آمنة من السيرفر أو من النسخة المحفوظة: أي نوع غير نص بيرجع فاضي
/// بدل ما يعمل TypeError في وسط التحميل.
String _cloudStr(dynamic v) => v is String ? v : '';

final appState = AppState();

/// Demo/static files that Firestore stores with the old web.app address load from the current site instead (new hosting origin, no cross-origin block).
String? sameSiteUrl(dynamic u){
  if(u is! String||u.isEmpty)return u as String?;
  const old='https://smartech-academy-391d2.web.app/';
  if(u.startsWith(old)&&Uri.base.scheme=='https'&&Uri.base.host.isNotEmpty&&Uri.base.host!='localhost'&&Uri.base.origin!=old.substring(0,old.length-1)){return Uri.base.origin+'/'+u.substring(old.length);}
  return u;
}

class _TahdirLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) appState.refreshTahdirAccessFromServer();
  }
}

/// لحظة إنشاء عنصر كتالوج من مُعرّفه، فقط حين يكون المُعرّف من النمط الذي تولّده
/// المنصة نفسها عند الإضافة: book_/novel_/lesson_/teacher_/course_ متبوعة بـ
/// microsecondsSinceEpoch. أي مُعرّف آخر (تجريبي، مستورد، احتياطي hashCode) يرجع
/// null — تسلسله الزمني غير معروف ولا يُخترع له تاريخ.
DateTime? catalogIdCreatedAt(String id) {
  final m = RegExp(r'^(?:book|novel|lesson|teacher|course)_(\d+)$').firstMatch(id);
  if (m == null) return null;
  final digits = m.group(1)!;
  // الشكل المعروف فقط: ما تولّده مسارات الإنشاء الخمسة في المنصة (microsecondsSinceEpoch).
  // محتوى المنصة كله منذ الإطلاق بخانات 16 (2001–2286)؛ 17–18 للمستقبل البعيد. معرّفات
  // hashCode الاحتياطية 10 خانات كحد أقصى (2^31-1)، ولا مسار آخر في الكود ينتج هذا الشكل.
  // الحد الأعلى 18 يبقي القيمة داخل نطاق DateTime الآمن. أي شكل آخر = تسلسل غير معروف.
  if (digits.length < 16 || digits.length > 18) return null;
  final us = int.tryParse(digits);
  if (us == null) return null;
  return DateTime.fromMicrosecondsSinceEpoch(us);
}

/// الحد الأدنى المقبول لحقل createdAt على مستند المدرّس: 2020-01-01T00:00:00Z
/// (1577836800000000 microsecondsSinceEpoch) — المنصة أحدث من ذلك بكثير، وأي قيمة
/// أصغر خطأ كتابة أو وحدة قياس مختلفة (ميلي/ثواني). الحد الأعلى: الآن + 24 ساعة
/// سماحية لانحراف ساعة جهاز العميل. القبول: عدد صحيح فقط ضمن النطاق؛ أي نوع أو
/// قيمة أخرى تُهمل ويُعامل المستند كبلا تاريخ. الوحدة: microsecondsSinceEpoch UTC.
const int _minTeacherCreatedAtUs = 1577836800000000;
const int _teacherClockSkewUs = 86400000000;
int? validTeacherCreatedAt(Object? v, [int? nowUs]) {
  // غير المنتهية (NaN/±∞) وأي قيمة فوق حد العدد الصحيح الدقيق في JS (2^53-1، حيث int في dart2js هو double) تُرفض قبل التحويل حتى لا يرمي التحويل استثناء ولا تفقد القيمة دقتها.
  if (v is! num || !v.isFinite || v.abs() > 9007199254740991 || v != v.roundToDouble()) return null;
  final n = v.toInt();
  final upper = (nowUs ?? DateTime.now().microsecondsSinceEpoch) + _teacherClockSkewUs;
  if (n < _minTeacherCreatedAtUs || n > upper) return null;
  return n;
}

/// اللحظة الزمنية الفعلية لترتيب مدرّس: حقل createdAt إن وُجد وكان صالحًا، وإلا
/// اللحظة المستخرجة من المُعرّف (معرّفات teacher_<microseconds>). القيم من
/// المصدرين تُقارن رقميًا معًا — لا أفضلية نطاق لمصدر على الآخر.
/// ملاحظة أمانة: createdAt لحظة إنشاء محلية معلنة من جهاز العميل عند الإنشاء،
/// وليست لحظة نشر موثقة من السيرفر؛ انحراف ساعة الجهاز أو تأخر المزامنة قد
/// يبدل ترتيب متساويين تقريبًا.
DateTime? teacherEffectiveCreatedAt(AcademyTeacher t) {
  final us = validTeacherCreatedAt(t.createdAt);
  if (us != null) return DateTime.fromMicrosecondsSinceEpoch(us);
  return catalogIdCreatedAt(t.id);
}

/// نسخة عرض مرتبة من الأحدث للأقدم للمدرّسين عبر teacherEffectiveCreatedAt.
/// نفس ضمانات newestFirstById: بلا تاريخ بعد المؤرَّخين بترتيبهم النسبي (لا
/// يُوصفون بالأقدم)، والمتساوون يحافظون على ترتيبهم، وبلا تعديل للقوائم الأصلية.
List<AcademyTeacher> newestFirstTeachers(Iterable<AcademyTeacher> items) {
  final list = items.toList();
  final keys = [for (final e in list) teacherEffectiveCreatedAt(e)];
  final order = [for (var i = 0; i < list.length; i++) i];
  order.sort((a, b) {
    final ta = keys[a], tb = keys[b];
    if (ta == null && tb == null) return a.compareTo(b);
    if (ta == null) return 1;
    if (tb == null) return -1;
    final c = tb.compareTo(ta);
    return c != 0 ? c : a.compareTo(b);
  });
  return [for (final i in order) list[i]];
}

/// نسخة عرض مرتبة من الأحدث للأقدم حسب لحظة الإنشاء المستخرجة من المُعرّف.
/// العناصر بلا لحظة معروفة تأتي بعد المؤرَّخة مع الحفاظ على ترتيبها النسبي الحالي
/// (لا تُوصف بأنها الأقدم — تسلسلها الزمني غير معروف)، والمتساوية في الوقت تحافظ
/// على ترتيبها أيضًا. لا يعدّل القوائم الأصلية ولا أي ارتباطات أو فهارس.
List<T> newestFirstById<T>(Iterable<T> items, String Function(T) idOf) {
  final list = items.toList();
  final keys = [for (final e in list) catalogIdCreatedAt(idOf(e))];
  final order = [for (var i = 0; i < list.length; i++) i];
  order.sort((a, b) {
    final ta = keys[a], tb = keys[b];
    if (ta == null && tb == null) return a.compareTo(b);
    if (ta == null) return 1;
    if (tb == null) return -1;
    final c = tb.compareTo(ta);
    return c != 0 ? c : a.compareTo(b);
  });
  return [for (final i in order) list[i]];
}

/// إيصال مالك مسار خاص غير قابل للتغيير: جلسة + جيل + نطاق لحظة الدفع.
class PrivateRouteReceipt {
  final AuthSession? session;
  final int generation;
  final String scope;
  const PrivateRouteReceipt(this.session, this.generation, this.scope);
}

/// بناء منشور من مستند Firestore — نفس التحويل المستخدم في
/// [AppState.applyCloudSnapshot].
NewsPost newsPostFromCloud(String id, Map<String, dynamic> v) => NewsPost(
      id: id,
      ownerId: v['ownerId'] ?? '',
      author: v['author'] ?? '',
      roleLabel: v['roleLabel'] ?? '',
      text: v['text'] ?? '',
      story: v['story'] ?? false,
      linkedBankExam: v['linkedBankExam'],
      linkedCourseId: v['linkedCourseId'],
      time: DateTime.tryParse(v['time'] ?? '') ?? DateTime.now(),
      attachments: [
        for (final a in (v['attachments'] as List? ?? []))
          PostAttachment(
            kind: '${a['kind'] ?? 'file'}',
            name: '${a['name'] ?? ''}',
            url: (a['url'] as String?)?.isNotEmpty == true
                ? a['url'] as String
                : null,
          )
      ],
      reactions: {
        for (final r in (v['reactions'] as Map? ?? {}).entries)
          '${r.key}': {for (final x in (r.value as List? ?? [])) '$x'}
      },
      replies: [
        for (final r in (v['replies'] as List? ?? []))
          NewsComment(
            '${r['author'] ?? ''}',
            '${r['text'] ?? ''}',
            DateTime.tryParse('${r['at'] ?? ''}') ?? DateTime.now(),
          )
      ],
    );
