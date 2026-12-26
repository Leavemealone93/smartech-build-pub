import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// قراءة كتب المنهج (الأزهر) من ملفات ساكنة على المشروع التالت بدل فايرستور.
///
/// المسار المتحقق: `<origin>/data/public/curriculum/books/<bookId>.json`
///   الشكل: `{book, path, fields, lessons, lessonCount}`
///   - `fields` = مستند الهيكل `config/curb_<id>` بالحرف (فيه lessons meta + pages + pdfUrl + pdfSha)
///   - `lessons` = مستندات الدروس `config/curr_<id>_<i>` (فيه content كـMap بدل lesson كنص JSON)
///
/// قواعد الرفض (أي واحدة = null → الندّاد يكمّل على فايرستور زي الأول بالحرف):
///   1. الفهرس `data/public/curriculum.json` مش متاح أو مش JSON.
///   2. الملف رجّع غير 200 أو مش JSON.
///   3. `book` في الملف ≠ الـid المطلوب.
///   4. عدد الدروس في `lessons` ≠ `lessonCount` أو ≠ طول `fields.lessons`.
///   5. أي استثناء أو مهلة.
///
/// **مفيش تغيير في السلوك الافتراضي**: لو الملف مش موجود، كل حاجة بترجع للمسار القديم.
class PublicCurriculum {
  PublicCurriculum._();

  /// المشروع التالت (مش اللايف). قابل للتغيير وقت البناء من غير لمس الكود.
  static const String origin = String.fromEnvironment(
    'CURRICULUM_STATIC_ORIGIN',
    defaultValue: 'https://smartech-academy-3.pages.dev',
  );
  static const String _indexPath = '/data/public/curriculum.json';
  static const String _booksPath = '/data/public/curriculum/books';

  static const Duration _timeout = Duration(seconds: 12);

  /// رقم مراجعة الفهرس — بيدخل في رابط الملف كـcache-buster وبيتحقق منه.
  static int? _revision;
  static Map<String, dynamic>? _index;
  static bool _indexTried = false;

  /// كاش في الجلسة: كل كتاب بيتقرا مرة واحدة (الملف ممكن يوصل ٥ ميجا).
  static final Map<String, Map<String, dynamic>?> _books = {};

  /// للاختبارات فقط.
  static void resetForTest() {
    _revision = null;
    _index = null;
    _indexTried = false;
    _books.clear();
  }

  static Uri _uri(String path) => Uri.parse(origin).resolve(path);

  static Future<Map<String, dynamic>?> _getJson(Uri uri) async {
    try {
      final r = await http
          .get(uri, headers: const {'accept': 'application/json'})
          .timeout(_timeout);
      if (r.statusCode != 200) return null;
      final ct = (r.headers['content-type'] ?? '').toLowerCase();
      if (!ct.contains('json')) return null; // صفحة ٢٠٠ مش JSON = رفض
      final j = jsonDecode(r.body);
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  /// حارس النسخة: رقم `revision` من الفهرس الساكن. null = الفهرس مش متاح.
  static Future<int?> revision() async {
    if (_revision != null) return _revision;
    if (_indexTried) return _revision;
    _indexTried = true;
    final idx = await _getJson(_uri(_indexPath));
    final rev = idx?['revision'];
    final v = rev is int ? rev : int.tryParse('${rev ?? ''}');
    _revision = (v != null && v > 0) ? v : null;
    return _revision;
  }

  /// شجرة المناهج زي مستند `curricula_v1`، أو null (والندّاد يروح فايرستور).
  ///
  /// نفس الحارس: الفهرس لازم يكون متحقق (`revision > 0`) وفيه `sections` غير فاضية.
  static Future<Map<String, dynamic>?> tree() async {
    final idx = await _indexDoc();
    if (idx == null) return null;
    final sections = idx['sections'];
    if (sections is! Map || sections.isEmpty) return null;
    debugPrint('public-curriculum: tree من الملف الساكن (rev $_revision)');
    return idx;
  }

  /// الفهرس الساكن محفوظ في الجلسة: القراءة بتتكرر مرة واحدة بس.
  static Future<Map<String, dynamic>?> _indexDoc() async {
    final rev = await revision();
    if (rev == null) return null;
    if (_index != null) return _index;
    final j = await _getJson(_uri(_indexPath));
    _index = j;
    return j;
  }

  /// مستند الهيكل بشكل `curb_<id>`، أو null (والندّاد يروح فايرستور).
  static Future<Map<String, dynamic>?> book(String id) async {
    if (id.isEmpty) return null;
    if (_books.containsKey(id)) return _books[id];
    final file = await _bookFile(id);
    final meta = file?['fields'];
    _books[id] = meta is Map<String, dynamic> ? meta : null;
    return _books[id];
  }

  /// مستند درس واحد بشكل `curr_<id>_<i>` (فيه `lesson` كنص JSON زي فايرستور).
  static Future<Map<String, dynamic>?> lesson(String id, int index) async {
    if (id.isEmpty || index < 0) return null;
    final file = await _bookFile(id);
    if (file == null) return null;
    final ls = file['lessons'];
    if (ls is! List) return null;
    Map? match;
    for (final raw in ls) {
      if (raw is! Map) continue;
      if (raw['ord'] == index) { match = raw; break; }
    }
    // بعض الكتب بترقّم الدروس من ١ (مش من ٠) فـ ord مش بيطابق الفهرس.
    // الفهرس في `fields.lessons[i].i` هو المرجع، وترتيب `lessons` هو نفسه ترتيبه.
    if (match == null && index < ls.length) {
      final raw = ls[index];
      if (raw is Map) match = raw;
    }
    if (match == null) return null;
    final content = match['content'];
    final sig = match['sig'];
    if (content is! Map || sig is! String || sig.isEmpty) return null;
    return <String, dynamic>{
      'bookId': match['bookId'],
      'ord': match['ord'],
      'lessonStart': match['lessonStart'],
      'lessonEnd': match['lessonEnd'],
      'sig': sig,
      if (match['publishedAt'] != null) 'publishedAt': match['publishedAt'],
      'lesson': jsonEncode(content),
    };
  }

  static Future<Map<String, dynamic>?> _bookFile(String id) async {
    final rev = await revision();
    if (rev == null) return null; // مفيش فهرس متحقق = مفيش ملفات
    final uri = _uri('$_booksPath/$id.json').replace(queryParameters: {'b': '$rev'});
    final j = await _getJson(uri);
    if (j == null) return null;
    if ('${j['book'] ?? ''}' != id) return null;
    final count = j['lessonCount'];
    final ls = j['lessons'];
    final fields = j['fields'];
    if (count is! int || ls is! List || fields is! Map) return null;
    final ml = fields['lessons'];
    if (ls.length != count) return null;
    if (ml is List && ml.length != count) return null;
    debugPrint('public-curriculum: $id من الملف الساكن (rev $rev · $count درس)');
    return j;
  }
}
