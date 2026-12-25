import 'dart:io';

import 'package:flutter/services.dart' show AssetBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// نسخة الأجهزة (Android/iOS/Desktop): تحميل من السيرفر + تخزين دائم على الجهاز.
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
    final rel = _rel(assetPath);
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/tahdir/$rel');
      if (await f.exists()) {
        final s = await f.readAsString();
        if (s.isNotEmpty) { _mem[assetPath] = s; return s; }
      }
    } catch (_) {}
    try {
      final r = await http
          .get(Uri.parse('$base/$rel'), headers: const {'accept': 'application/json'})
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 200 && _isJson(r) && r.body.isNotEmpty) {
        _mem[assetPath] = r.body;
        try {
          final dir = await getApplicationSupportDirectory();
          final f = File('${dir.path}/tahdir/$rel');
          await f.parent.create(recursive: true);
          await f.writeAsString(r.body);
        } catch (_) {}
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
