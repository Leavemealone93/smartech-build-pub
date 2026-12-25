// مصدر محتوى الدرس للتطبيق — بيقرا نفس المحتوى المنشور على المنصة.
//
// مفيش نسخة تانية من المحتوى ومفيش تعديل فيه: التطبيق بيجيب نفس الصفحات اللي
// الطالب بيفتحها على الويب، وبيقرا منها بلوكات JSON اللي أصلاً موجودة جواها:
//   - lesson.json
//   - <script type="application/json" id="labdata">  (المعمل)
//   - const CFG={...}; const T=[...];                (الامتحان)
// ولو النت قطع، بيرجع لنسخة محفوظة مع التطبيق (assets/course_lessons) لنفس الدرس.
//
// النتيجة: شاشات Flutter أصلية 100% — من غير WebView ومن غير تغيير في المحتوى.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../data/course_lesson_models.dart';
import '../data/freelance_exam.dart';
import 'kv_prefs.dart';

/// مضيف المنصة الأساسي. نفس اللي التطبيق بيفتحه في الشل.
const String kCoursePlatformBase = 'https://smartech-academy.pages.dev';

/// نسخة البيلد بتتحقن في الرابط عشان الكاش ميرجعش نسخة قديمة (نفس فكرة withBuildTag).
String courseCacheBust = '';

class CourseContentException implements Exception {
  final String message;
  const CourseContentException(this.message);
  @override
  String toString() => message;
}

/// حزمة محتوى درس واحد: الدرس + معمله + امتحان مستواه (لو محدد).
class CourseLessonBundle {
  final CourseLesson lesson;
  final LabData? lab;
  final LevelExam? exam;
  final bool offline;

  /// المضيف اللي الدرس اتقرا منه فعلاً (الرئيسي أو المشروع التاني).
  final String origin;

  /// مسار الدرس على المنصة، مثال: /labs/lesson-python-print/
  final String lessonPath;

  const CourseLessonBundle({
    required this.lesson,
    this.lab,
    this.exam,
    this.offline = false,
    this.origin = kCoursePlatformBase,
    this.lessonPath = '',
  });

  /// رابط مقطع الصوت على نفس المضيف اللي جاب منه الدرس.
  String audioUrl(String segmentId) => '$origin$lessonPath' 'audio/$segmentId.mp3';

  /// رابط المقطع الفعلي: الرابط اللي الدرس حدده بنفسه لو موجود، وإلا المبني من المسار.
  String audioUrlFor(LessonSegment seg) =>
      (seg.audio != null && seg.audio!.isNotEmpty) ? seg.audio! : audioUrl(seg.id);
}

class CourseLessonSource {
  CourseLessonSource._();

  static final Map<String, CourseLessonBundle> _cache = <String, CourseLessonBundle>{};

  /// أصل (scheme://host) مصدر الدرس: المضيف بتاع المسار لو المسار كامل، وإلا الأساس.
  /// دروس المشروع التاني بتيجي كاملة من smartech-academy-2، ولو بنينا روابطها على
  /// الأساس الثابت بترجع صفحة HTML بحالة 200 بدل الـJSON والصوت (فشل صامت).
  static String originOf(String urlOrPath) {
    final p = urlOrPath.trim();
    if (!p.startsWith('http')) return kCoursePlatformBase;
    final u = Uri.parse(p);
    if (u.host.isEmpty) return kCoursePlatformBase;
    return '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}';
  }

  /// يحوّل مسار درس نسبي (زي ../lesson-x/ أو lesson-x/) لمطلق على نفس مضيف الدرس.
  static String resolveLessonUrl(
    String urlOrPath, {
    required String baseOrigin,
    required String basePath,
  }) {
    final p = urlOrPath.trim();
    if (p.startsWith('http')) return p;
    final base = Uri.parse('$baseOrigin$basePath');
    return base.resolve(p).toString();
  }

  /// عميل HTTP قابل للاستبدال في التستات.
  static http.Client httpClient = http.Client();

  /// هل الملف الصوتي موجود فعلاً وبيرجع صوت مش صفحة HTML؟
  /// بعض المسارات بترجع 200 بمحتوى HTML، فالمشغّل بيفشل من غير ما يقول حاجة.
  static Future<bool> audioAvailable(String url, {Duration timeout = const Duration(seconds: 10)}) async {
    try {
      final res = await httpClient.head(Uri.parse(url)).timeout(timeout);
      if (res.statusCode != 200 && res.statusCode != 206) return false;
      final ct = (res.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html')) return false;
      if (ct.isEmpty) return true;
      return ct.startsWith('audio/') || ct.startsWith('application/octet-stream');
    } catch (_) {
      return false;
    }
  }

  /// مسار صفحة الدرس على المنصة، مثال: /labs/lesson-python-print/
  /// أو المسار الكامل https://smartech-academy.pages.dev/labs/lesson-python-print/
  static String normalizeLessonPath(String urlOrPath) {
    var p = urlOrPath.trim();
    if (p.startsWith('http')) {
      final u = Uri.parse(p);
      p = u.path;
    }
    if (!p.startsWith('/')) p = '/$p';
    if (!p.endsWith('/')) p = '$p/';
    return p;
  }

  static Uri _uri(String path, {String? origin}) {
    final base = path.startsWith('http') ? path : '${origin ?? kCoursePlatformBase}$path';
    final u = Uri.parse(base);
    if (courseCacheBust.isEmpty) return u;
    return u.replace(queryParameters: {...u.queryParameters, 'v': courseCacheBust});
  }

  /// [expectJson] بيمنع قبول صفحة HTML بحالة 200 كأنها بيانات الدرس.
  static Future<String> _get(String path, {String? origin, bool expectJson = false}) async {
    final res = await httpClient.get(_uri(path, origin: origin)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw CourseContentException('الصفحة مش راجعة (${res.statusCode})');
    }
    final body = utf8.decode(res.bodyBytes);
    if (expectJson) {
      final ct = (res.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html') || body.trimLeft().startsWith('<')) {
        throw const CourseContentException('المحتوى مش متاح على المضيف ده (صفحة بدل بيانات)');
      }
    }
    return body;
  }

  /// تحميل حزمة الدرس كاملة.
  /// [examPath] اختياري: مسار امتحان المستوى (زي /labs/python-course/exams/exam-L1).
  static Future<CourseLessonBundle> load(String lessonUrlOrPath, {String? examPath}) async {
    final origin = originOf(lessonUrlOrPath);
    final path = normalizeLessonPath(lessonUrlOrPath);
    final key = '$origin$path';
    final cached = _cache[key];
    if (cached != null) return cached;

    CourseLesson lesson;
    var offline = false;
    final savedKey = 'lesson_json_v1:$key';
    try {
      final text = await _get('${path}lesson.json', origin: origin, expectJson: true);
      lesson = CourseLesson.fromJson(jsonDecode(text) as Map<String, dynamic>);
      // نسخة على الجهاز بعد أول فتحة: الدرس يفتح أوفلاين من غير نت.
      if (text.length <= 400000) {
        unawaited(KvPrefs.getInstance().then((p) => p.setString(savedKey, text)).catchError((_) => false));
      }
    } catch (e, st) {
      // أوفلاين: النسخة المحفوظة على الجهاز الأول، وبعدها النسخة المرفقة مع التطبيق.
      // لو مفيش حاجة محفوظة، بنرمي الخطأ الأصلي (سبب المشكلة الحقيقي) مش خطأ الأصل.
      CourseLesson? fromDevice;
      try {
        final saved = (await KvPrefs.getInstance()).getString(savedKey);
        if (saved != null && saved.isNotEmpty) {
          fromDevice = CourseLesson.fromJson(jsonDecode(saved) as Map<String, dynamic>);
        }
      } catch (_) {
        fromDevice = null;
      }
      if (fromDevice != null) {
        lesson = fromDevice;
        offline = true;
      } else {
        final asset = _assetForLesson(path);
        CourseLesson? fromAsset;
        if (asset != null) {
          try {
            fromAsset = CourseLesson.fromJson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
          } catch (_) {
            fromAsset = null;
          }
        }
        if (fromAsset == null) {
          Error.throwWithStackTrace(e, st);
        }
        lesson = fromAsset!;
        offline = true;
      }
    }

    LabData? lab;
    final labRef = lesson.lab;
    if (labRef != null && labRef.url.isNotEmpty) {
      try {
        lab = parseLabData(await _get(_absoluteLabPath(labRef.url), origin: origin));
      } catch (_) {
        lab = await _assetLabFor(lesson.id);
      }
    }

    LevelExam? exam;
    if (examPath != null && examPath.isNotEmpty) {
      try {
        exam = await loadExam(examPath, origin: origin);
      } catch (_) {
        exam = null;
      }
    }

    final bundle = CourseLessonBundle(
      lesson: lesson,
      lab: lab,
      exam: exam,
      offline: offline,
      origin: origin,
      lessonPath: path,
    );
    _cache[key] = bundle;
    return bundle;
  }

  static void clearCache() => _cache.clear();

  static String _absoluteLabPath(String url) {
    if (url.startsWith('http')) return url;
    if (url.startsWith('/')) return url;
    return '/labs/$url';
  }

  // ── قراءة بلوكات JSON من صفحات الويب الحالية ──────────────────────────

  static final RegExp _labBlock = RegExp(
    r'<script[^>]*id="labdata"[^>]*>([\s\S]*?)</script>',
    caseSensitive: false,
  );

  /// استخراج داتا المعمل من صفحته (نفس البلوك اللي الصفحة بتقرا منه).
  static LabData parseLabData(String html) {
    final m = _labBlock.firstMatch(html);
    if (m == null) throw const CourseContentException('مفيش داتا معمل في الصفحة');
    final meta = RegExp(r'<script[^>]*id="labmeta"[^>]*>([\s\S]*?)</script>', caseSensitive: false).firstMatch(html);
    final json = jsonDecode(m.group(1)!.trim()) as Map<String, dynamic>;
    if (meta != null) {
      try {
        json['_meta'] = jsonDecode(meta.group(1)!.trim());
      } catch (_) {}
    }
    return LabData.fromJson(json);
  }

  /// استخراج الامتحان من صفحته (CFG + T).
  /// تحميل امتحان المستوى.
  ///
  /// بالترتيب: بنك JSON جنب الصفحة (`exam-L<n>.json`)، وبعده الصفحة نفسها
  /// (const CFG + const T) للامتحانات القديمة، وبعده النسخة المحفوظة مع التطبيق.
  static Future<LevelExam> loadExam(String examPath, {String? origin}) async {
    final clean = examPath.replaceAll(RegExp(r'\.html$'), '');
    final bankPath = clean.endsWith('.json') ? clean : '$clean.json';
    try {
      final raw = await _get(bankPath, origin: origin, expectJson: true);
      final exam = LevelExam.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (exam.questions.isNotEmpty) return exam;
    } catch (_) {
      // مفيش بنك منشور على المسار ده: بنكمّل على الصفحة القديمة.
    }
    try {
      return parseExam(await _get(clean, origin: origin));
    } catch (_) {
      // الصفحة كمان مش بتفهم (literal غير T): النسخة المحفوظة مع التطبيق.
    }
    final asset = await _assetExamFor(clean);
    if (asset != null) return asset;
    throw const CourseContentException('الامتحان مش متاح');
  }

  static LevelExam parseExam(String html) {
    final cfgText = _objectAfter(html, 'CFG', '{', '}');
    final listText = _objectAfter(html, 'T', '[', ']');
    if (cfgText != null && listText != null) {
      return LevelExam.fromJson(<String, dynamic>{
        'cfg': jsonDecode(cfgText),
        'questions': jsonDecode(listText),
      });
    }
    // امتحانات مسار الفريلانس (Media Buying / تصميم الجرافيك) بتعرّف أسئلتها في
    // `const Q=[…]` بدل CFG/T. نفس الشكل اللي LevelExam بيقراه، فشاشة الامتحان
    // والتصحيح مش بيتغيروا.
    final freelance = freelanceExamJson(html);
    if (freelance != null) return LevelExam.fromJson(freelance);
    throw const CourseContentException('مفيش داتا امتحان في الصفحة');
  }

  /// بياخد نص الـliteral اللي بعد `const <name>=` مع مطابقة الأقواس ومراعاة النصوص.
  static String? _objectAfter(String src, String name, String open, String close) {
    final re = RegExp('const\\s+$name\\s*=\\s*');
    final m = re.firstMatch(src);
    if (m == null) return null;
    final start = src.indexOf(open, m.end);
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var quote = '';
    var escaped = false;
    for (var i = start; i < src.length; i++) {
      final c = src[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == '\\') {
          escaped = true;
        } else if (c == quote) {
          inString = false;
        }
        continue;
      }
      if (c == '"' || c == "'") {
        inString = true;
        quote = c;
        continue;
      }
      if (c == open) depth++;
      if (c == close) {
        depth--;
        if (depth == 0) return src.substring(start, i + 1);
      }
    }
    return null;
  }


  // ── امتحان المستوى المرتبط بالدرس ─────────────────────────────────────

  static final Map<String, String?> _examPathCache = <String, String?>{};

  /// مجلد كل كورس على المنصة (زي ما هو منشور).
  static const Map<String, String> _courseDirBySlug = <String, String>{
    'python': '/labs/python-course/',
    'cyber': '/labs/cyber-course/',
    'ai': '/labs/ai-course/',
    'cs50': '/labs/cs50-course/',
    'robotics': '/labs/robotics-course/',
    'js': '/labs/javascript-course/',
    'javascript': '/labs/javascript-course/',
    'ds': '/labs/ds-ai-course/',
    'vibe': '/labs/vibe-course/',
    'marketing': '/labs/marketing-course/',
    'media-buying': '/labs/freelance-course/media-buying/',
    'graphic-design': '/labs/freelance-course/graphic-design/',
  };

  /// كورسات امتحاناتها مستضافة على مشروع تاني (مسار مطلق).
  /// التسويق الرقمي دروسه على المشروع الأساسي وامتحاناته على المشروع التاني.
  static const Map<String, String> _examBaseOverride = <String, String>{
    '/labs/marketing-course/': 'https://smartech-academy-2.pages.dev/labs/freelance-course/',
  };

  static final Map<String, Map<String, dynamic>?> _courseJsonCache = <String, Map<String, dynamic>?>{};

  /// مفاتيح الكورسات من الأطول للأقصر، عشان ai-automations تسبق ai.
  static final List<String> _courseKeysByLength = _courseDirBySlug.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));

  /// بيدوّر على امتحان مستوى الدرس من course.json بتاع الكورس.
  /// مثال: /labs/lesson-python-print/  →  /labs/python-course/exams/exam-L1
  /// و /labs/lesson-1/  →  /labs/vibe-course/exams/exam-L1 (دروس Vibe مساراتها أرقام).
  /// بيرجع null لو الدرس مش تابع لكورس فيه امتحانات (زي دروس التحضير).
  static Future<String?> resolveExamPath(String lessonUrlOrPath) async {
    final origin = originOf(lessonUrlOrPath);
    final path = normalizeLessonPath(lessonUrlOrPath);
    final key = '$origin$path';
    if (_examPathCache.containsKey(key)) return _examPathCache[key];
    String? result;
    try {
      final parts = path.split('/').where((s) => s.isNotEmpty).toList();
      if (parts.length >= 2 && parts[0] == 'labs') {
        final dir = parts[parts.length - 1]; // lesson-<...>
        final slugs = _slugCandidates(dir);
        if (slugs.isNotEmpty) {
          final candidates = <String>[];
          // ١) الدرس جوه مجلد الكورس: /labs/<course>/lesson-<n>/
          if (parts.length >= 3) {
            candidates.add('/labs/${parts.sublist(1, parts.length - 1).join('/')}/');
          }
          // ٢) من اسم الدرس: lesson-<course>-<slug> أو lesson-<n> (Vibe أرقام).
          for (final s in slugs) {
            if (RegExp(r'^[0-9]+$').hasMatch(s)) {
              if (!candidates.contains(_courseDirBySlug['vibe'])) {
                candidates.add(_courseDirBySlug['vibe']!);
              }
              continue;
            }
            for (final slugKey in _courseKeysByLength) {
              final dir = _courseDirBySlug[slugKey]!;
              if (s == slugKey || s.startsWith('$slugKey-')) {
                if (!candidates.contains(dir)) candidates.add(dir);
              }
            }
          }
          for (final base in candidates) {
            final level = await _levelOfLesson(origin, base, slugs);
            // 0 = الدرس موجود في الكورس ده بس في مستوى تحضيري (مفيش امتحان):
            // بنقف هنا عشان ما نروحش لكورس تاني فيه درس بنفس الاسم.
            if (level == 0) break;
            if (level != null && level > 0) {
              final examBase = _examBaseOverride[base] ?? base;
              result = '${examBase}exams/exam-L$level';
              break;
            }
          }
        }
      }
    } catch (_) {
      result = null;
    }
    _examPathCache[key] = result;
    return result;
  }

  /// أسماء محتملة للدرس في course.json من اسم المجلد (lesson-<...>).
  static List<String> _slugCandidates(String dir) {
    if (!dir.startsWith('lesson-')) return const <String>[];
    final rest = dir.substring('lesson-'.length);
    if (rest.isEmpty) return const <String>[];
    final out = <String>[rest];
    // lesson-<course>-<slug>: الكورس ممكن يكون مركّب (ai-automations / cs50 / ds)
    final parts = rest.split('-');
    for (var i = 1; i < parts.length; i++) {
      final tail = parts.sublist(i).join('-');
      if (tail.isNotEmpty && !out.contains(tail)) out.add(tail);
    }
    return out;
  }

  /// رقم المستوى اللي فيه درس اسمه واحد من [slugs] (أو null).
  static Future<int?> _levelOfLesson(String origin, String base, List<String> slugs) async {
    final key = '$origin$base';
    Map<String, dynamic>? json;
    if (_courseJsonCache.containsKey(key)) {
      json = _courseJsonCache[key];
    } else {
      try {
        json = jsonDecode(await _get('${base}course.json', origin: origin, expectJson: true)) as Map<String, dynamic>;
      } catch (_) {
        json = null;
      }
      _courseJsonCache[key] = json;
    }
    if (json == null) return null;
    var foundAt = 0;
    for (final level in (json['levels'] as List? ?? const [])) {
      if (level is! Map) continue;
      final levelId = (level['id'] as num?)?.toInt() ?? 0;
      for (final unit in (level['units'] as List? ?? const [])) {
        if (unit is! Map) continue;
        for (final lesson in (unit['lessons'] as List? ?? const [])) {
          if (lesson is! Map) continue;
          final slug = (lesson['slug'] ?? '').toString();
          if (!slugs.contains(slug)) continue;
          if (levelId > 0) return levelId;
          foundAt = levelId; // مستوى تحضيري: مفيش امتحان
        }
      }
    }
    return foundAt == 0 ? null : foundAt;
  }

  // ── نسخ محفوظة مع التطبيق (أوفلاين) ──────────────────────────────────

  static String? _assetForLesson(String path) {
    // /labs/lesson-python-print/  →  assets/course_lessons/lesson-python-print.json
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final slug = parts[parts.length - 1];
    return 'assets/course_lessons/$slug.json';
  }

  static Future<LabData?> _assetLabFor(String lessonId) async {
    const map = <String, String>{
      'python-print': 'assets/course_lessons/lab-3.json',
    };
    final asset = map[lessonId];
    if (asset == null) return null;
    try {
      return LabData.fromJson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<LevelExam?> _assetExamFor(String examPath) async {
    const map = <String, String>{
      '/labs/python-course/exams/exam-L1': 'assets/course_lessons/exam-PY-L1.json',
    };
    final asset = map[examPath.replaceAll(RegExp(r'\.html$'), '')];
    if (asset == null) return null;
    try {
      return LevelExam.fromJson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
