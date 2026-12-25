import 'package:flutter/services.dart' show AssetBundle;
import 'package:http/http.dart' as http;

/// نسخة الويب: تحميل من السيرفر + كاش في الذاكرة (مفيش تخزين دائم).
class TahdirRemote {
  static const String base = 'https://smartech-academy-3.pages.dev/tahdir';
  static final Map<String, String> _mem = <String, String>{};

  static String _rel(String p) => p.startsWith('assets/') ? p.substring(7) : p;

  /// Pages بترجّع 200 + شل HTML لأي مسار مش موجود، فالـ200 لوحدها مش دليل نجاح:
  /// لازم النوع يكون JSON والمحتوى يبدأ بـ{ أو [. غير كده نكمّل للمسار التالي.
  static bool _isJson(http.Response r) {
    final ct = (r.headers['content-type'] ?? '').toLowerCase();
    final b = r.body.trimLeft();
    return ct.contains('json') && (b.startsWith('{') || b.startsWith('['));
  }

  static Future<String> load(AssetBundle bundle, String assetPath) async {
    final hit = _mem[assetPath];
    if (hit != null) return hit;
    try {
      final r = await http
          .get(Uri.parse('$base/${_rel(assetPath)}'), headers: const {'accept': 'application/json'})
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 200 && _isJson(r) && r.body.isNotEmpty) {
        _mem[assetPath] = r.body;
        return r.body;
      }
    } catch (_) {}
    // مفيش نت وأول فتح: رسالة واضحة بدل خطأ عام.
    try {
      final s = await bundle.loadString(assetPath);
      _mem[assetPath] = s;
      return s;
    } catch (_) {
      throw const TahdirOfflineFirstRun();
    }
  }
}


/// مفيش نت وأول فتح لملف منهج — الرسالة اللي المستخدم بيشوفها.
class TahdirOfflineFirstRun implements Exception {
  const TahdirOfflineFirstRun();
  @override
  String toString() => 'محتاج نت أول مرة تفتح الدرس ده. بعد كده هيفتح أوفلاين عادي.';
}
