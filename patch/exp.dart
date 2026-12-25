import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'dart:ui' show Color;

import '../state.dart';
import 'kv_prefs.dart';
import 'work_cloud.dart';

/// EXP points per action. Must match the Worker (EXP_POINTS).
const expPointsLesson = 10;
const expPointsChallenge = 25;
const expPointsLab = 40;
const expPointsLabTask = 2;

class ExpRank {
  final String name, en;
  final int min;
  final Color color;
  const ExpRank(this.name, this.en, this.min, this.color);
}

/// The eight ranks and their EXP thresholds.
const expRanks = <ExpRank>[
  ExpRank('حديدي', 'IRON', 0, Color(0xFF9AA5B1)),
  ExpRank('برونزي', 'BRONZE', 100, Color(0xFFCD7F32)),
  ExpRank('فضي', 'SILVER', 300, Color(0xFFC0C7D0)),
  ExpRank('ذهبي', 'GOLD', 700, Color(0xFFF5B301)),
  ExpRank('بلاتيني', 'PLATINUM', 1500, Color(0xFF7FD6D0)),
  ExpRank('زمردي', 'EMERALD', 3000, Color(0xFF2FBF71)),
  ExpRank('ألماسي', 'DIAMOND', 5500, Color(0xFF5CC8FF)),
  ExpRank('أسطوري', 'MYTHIC', 10000, Color(0xFFB36BFF)),
];

int expRankIndex(int exp) {
  var r = 0;
  for (var i = 0; i < expRanks.length; i++) {
    if (exp >= expRanks[i].min) r = i;
  }
  return r;
}

/// Rank descriptions from the reference panels (brand word swapped for SmarTech).
const expRankDescriptions = <String>[
  'أول خطوة على SmarTech — أول درس تخلّصه بيبدأ العدّاد.',
  'عدّيت البداية وبدأت تبني وتجرّب بإيدك.',
  'التزام حقيقي في الدروس والتحديات.',
  'مرحلة الإتقان — بتكتب وبتحلّ وتكمّل معامل.',
  'شغلك ثابت: دروس وتحديات ومعامل كل أسبوع.',
  'واحد من أنشط المتعلّمين على المنصة.',
  'مستوى نادر — مسارات ومعامل وتحديات كاملة.',
  'أعلى رتبة على SmarTech — قمة السلّم.',
];

/// One reference id per finished lesson. Course lessons are keyed by course + lesson id so the course page can count them.
String expLessonRef(Lesson l, {String? courseId, String? courseLessonId}) =>
    courseId != null && courseLessonId != null ? 'lesson:$courseId:$courseLessonId' : 'lesson:' + appState.lessonTargetId(l);

String expFmt(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class ExpApi {
  /// Latest known total for the signed-in student (null = unknown). The header chip listens to this.
  static final ValueNotifier<int?> total = ValueNotifier<int?>(null);
  static final Set<String> doneLessons = <String>{};
  static final Set<String> doneChallenges = <String>{};
  static bool loaded = false;
  static bool hidden = false;

  /// نسخة محلية من تقدّم الطالب (دروس/تحديات/إجمالي) عشان صفحة الدرس تعرف
  /// إيه اللي اتخلّص وهو أوفلاين، بدل ما كل حاجة ترجع «لسه».
  static String get _cacheKey => 'exp_cache_v1:${appState.currentEmail}';

  static Future<void> _saveLocal() async {
    try {
      final p = await KvPrefs.getInstance();
      await p.setString(
        _cacheKey,
        jsonEncode({
          'total': total.value,
          'lessons': doneLessons.toList(),
          'challenges': doneChallenges.toList(),
          'hidden': hidden,
        }),
      );
    } catch (_) {}
  }

  static Future<bool> _loadLocal() async {
    try {
      final p = await KvPrefs.getInstance();
      final raw = p.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return false;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final t = (m['total'] as num?)?.toInt();
      if (t != null) total.value = t;
      doneLessons
        ..clear()
        ..addAll([for (final x in (m['lessons'] as List? ?? const [])) '$x']);
      doneChallenges
        ..clear()
        ..addAll([for (final x in (m['challenges'] as List? ?? const [])) '$x']);
      hidden = m['hidden'] == true;
      loaded = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Reports a finished step. Returns the EXP awarded (0 when it was already counted), or null on any failure.
  static Future<int?> award(String kind, String refId, {String field = ''}) async {
    try {
      final r = await WorkCloud.call('exp-award', {'kind': kind, 'refId': refId, if (field.isNotEmpty) 'field': field});
      final t = (r['total'] as num?)?.toInt();
      if (t != null) total.value = t;
      if (kind == 'lesson') doneLessons.add(refId);
      if (kind == 'challenge') doneChallenges.add(refId);
      unawaited(_saveLocal());
      return (r['awarded'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return null;
    }
  }

  /// My finished lesson and challenge ids, my total and the hidden flag.
  static Future<Map<String, dynamic>?> mine() async {
    try {
      final r = await WorkCloud.call('exp-mine', {});
      final t = (r['total'] as num?)?.toInt();
      if (t != null) total.value = t;
      doneLessons
        ..clear()
        ..addAll([for (final x in (r['lessons'] as List? ?? const [])) '$x']);
      doneChallenges
        ..clear()
        ..addAll([for (final x in (r['challenges'] as List? ?? const [])) '$x']);
      hidden = r['hidden'] == true;
      loaded = true;
      unawaited(_saveLocal());
      return r;
    } catch (_) {
      // أوفلاين: بنرجع لنسخة الجهاز عشان الدروس اللي خلصت تفضل معلّمة.
      await _loadLocal();
      return null;
    }
  }

  static Future<Map<String, dynamic>?> leaderboard(String field) async {
    try {
      return await WorkCloud.call('leaderboard', {if (field.isNotEmpty) 'field': field});
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setHidden(bool hidden) async {
    try {
      await WorkCloud.call('exp-privacy', {'hidden': hidden});
      ExpApi.hidden = hidden;
      return true;
    } catch (_) {
      return false;
    }
  }
}
