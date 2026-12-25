import '../services/kv_prefs.dart';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_backend.dart';

/// كارت «تعلّم البرمجة» — بيانات، مش كود.
/// المصدر: Firestore → config_public/learn_cards (مستند واحد فيه مصفوفة cards).
/// الترتيب = ترتيب المصفوفة. لو المستند فاضي أو النت وقع، بترجع الكروت السبعة
/// الافتراضية بنفس الشكل والروابط، فالصفحة متبقاش فاضية أبدًا.
class LearnCard {
  /// مفتاح الكارت الثابت (python, ds-ai, javascript, …) — الرسم بيمشي عليه.
  final String code;
  final String title;
  final String iconAsset; // أيقونة مدمجة (افتراضي)
  final String imageUrl; // صورة من Storage/Firestore — بتغلب الأيقونة لو موجودة
  final int glow; // لون التوهج
  final String targetType; // course | url
  final String base; // course
  final String lessonBase; // course
  final String url; // url
  final bool published;

  /// شارة صغيرة على الكارت (مثال: «مسار») — فاضية = مفيش شارة.
  /// الكارت اللي عليه شارة بيتلوّن بلون توهجه (كارت مسار فريلانس برتقالي).
  final String badge;

  const LearnCard({
    this.code = '',
    required this.title,
    this.iconAsset = '',
    this.imageUrl = '',
    this.glow = 0xFF3B82F6,
    this.targetType = 'course',
    this.base = '',
    this.lessonBase = '/labs/lesson-',
    this.url = '',
    this.published = true,
    this.badge = '',
  });

  factory LearnCard.fromMap(Map<String, dynamic> m) => LearnCard(
        code: (m['code'] ?? '').toString().trim().toLowerCase(),
        title: (m['title'] ?? '').toString(),
        iconAsset: (m['iconAsset'] ?? '').toString(),
        imageUrl: (m['imageUrl'] ?? '').toString(),
        glow: hexColor(m['glow'], 0xFF3B82F6),
        targetType: (m['targetType'] ?? 'course').toString(),
        base: (m['base'] ?? '').toString(),
        lessonBase: (m['lessonBase'] ?? '/labs/lesson-').toString(),
        url: (m['url'] ?? '').toString(),
        published: m['published'] != false,
        badge: (m['badge'] ?? '').toString(),
      );

  Map<String, dynamic> toMap() => {
        'code': code,
        'title': title,
        'iconAsset': iconAsset,
        'imageUrl': imageUrl,
        'glow': glow,
        'targetType': targetType,
        'base': base,
        'lessonBase': lessonBase,
        'url': url,
        'published': published,
        'badge': badge,
      };

  LearnCard copyWith({
    String? code,
    String? title,
    String? iconAsset,
    String? imageUrl,
    int? glow,
    String? targetType,
    String? base,
    String? lessonBase,
    String? url,
    bool? published,
    String? badge,
  }) =>
      LearnCard(
        code: code ?? this.code,
        title: title ?? this.title,
        iconAsset: iconAsset ?? this.iconAsset,
        imageUrl: imageUrl ?? this.imageUrl,
        glow: glow ?? this.glow,
        targetType: targetType ?? this.targetType,
        base: base ?? this.base,
        lessonBase: lessonBase ?? this.lessonBase,
        url: url ?? this.url,
        published: published ?? this.published,
        badge: badge ?? this.badge,
      );
}

int hexColor(dynamic v, int fallback) {
  if (v is int) return v <= 0xFFFFFF ? (0xFF000000 | v) : v;
  final s = (v ?? '').toString().replaceAll('#', '').trim();
  if (s.isEmpty) return fallback;
  final parsed = int.tryParse(s, radix: 16);
  if (parsed == null) return fallback;
  return parsed <= 0xFFFFFF ? (0xFF000000 | parsed) : parsed;
}

/// خريطة مركزية: مفتاح الكورس → أيقونة النيون المعتمدة (محمد، 2026-12-05).
/// أي تغيير في المجموعة بيتعمل هنا وبس — الكروت وصفحات الكورسات بيقروا منها.
const Map<String, String> kCourseIconAssets = {
  'python': 'assets/icons/courses/python.png',
  'ds': 'assets/icons/courses/ds.png',
  'ds-ai': 'assets/icons/courses/ds.png',
  'javascript': 'assets/icons/icon_068_bolt.png',
  'robotics': 'assets/icons/courses/robotics.png',
  'cyber': 'assets/icons/courses/cyber.png',
  'ai': 'assets/icons/courses/ai.png',
  'cs50': 'assets/icons/courses/cs50.png',
  'vibe': 'assets/icons/courses/vibe.png',
  'automations': 'assets/icons/courses/automations.png',
  'freelance': 'assets/icons/courses/freelance.png',
  'claude': 'assets/icons/courses/claude.png',
  'smart-home': 'assets/icons/courses/smart-home.png',
};

/// مفتاح الكورس من عنوان الكارت أو رابط القاعدة (مش من الأيقونة المخزّنة).
String courseIconKey(String title, String base) {
  final t = title.toLowerCase(), b = base.toLowerCase();
  // Data Science & AI لازم تتفحّص قبل ai-course: مسارها ds-ai-course فيه "ai-course" جوّاه.
  if (b.contains('ds-ai') || t.contains('data science')) return 'ds';
  if (b.contains('cs50')) return 'cs50';
  if (b.contains('cyber')) return 'cyber';
  if (b.contains('robotics')) return 'robotics';
  if (b.contains('ai-automations')) return 'automations';
  if (b.contains('vibe')) return 'vibe';
  if (b.contains('ai-course') || t.contains('ذكاء')) return 'ai';
  if (b.contains('python')) return 'python';
  if (t.contains('freelance') || t.contains('فريلانس')) return 'freelance';
  return '';
}

/// أيقونة الكارت الفعلية: خريطة النيون أولًا، وبعدها المخزّنة، وبعدها الافتراضية.
String courseIconAssetFor(LearnCard c) {
  if (c.targetType == 'claude') return kCourseIconAssets['claude']!;
  // الكود هو الأساس؛ لو مش معروف بنرجع للعنوان والرابط زي الأول.
  final byCode = kCourseIconAssets[c.code.trim().toLowerCase()];
  if (byCode != null) return byCode;
  final k = courseIconKey(c.title, c.base);
  final m = kCourseIconAssets[k];
  if (m != null) return m;
  return c.iconAsset;
}

/// الأكواد المعروفة للتطبيق — أي كارت بكود مش موجود هنا بيتخطّى وبيتسجل في الكونسول.
const Set<String> kKnownLearnCardCodes = {
  'python', 'ds-ai', 'javascript', 'robotics', 'cyber', 'ai',
  'cs50', 'vibe', 'automations', 'freelance', 'claude', 'smart-home',
};

/// الكروت الحالية — نفس الترتيب والأيقونات والألوان والروابط اللي في اللايف،
/// ومعاها كارت Data Science & AI بعد بايثون مباشرة (قرار محمد 2026-12-06 12:23:
/// «حلو جدا طبق كمسار مستقل بعد بايثون»).
const defaultLearnCards = <LearnCard>[
  LearnCard(code: 'python', title: 'Python', iconAsset: 'assets/icons/py-180.png', glow: 0xFF3B82F6, base: '/labs/python-course/', lessonBase: '/labs/lesson-python-'),
  // كورس Data Science & AI منشور على مشروع Cloudflare التاني (PROD وصل سقف الملفات)،
  // ودروسه على نفس المشروع على /labs/lesson-ds-<slug>/ (lessons_base في course.json).
  LearnCard(
      code: 'ds-ai',
      title: 'Data Science & AI',
      iconAsset: 'assets/icons/courses/ds.png',
      glow: 0xFF22D3EE,
      base: 'https://smartech-academy-2.pages.dev/labs/ds-ai-course/',
      lessonBase: 'https://smartech-academy-2.pages.dev/labs/lesson-ds-'),
  // JavaScript: نفس نمط Data Science — الكورس على مشروع Cloudflare التاني،
  // وكارته في Firestore (config_public/learn_cards) بنفس الكود والرابط.
  LearnCard(
      code: 'javascript',
      title: 'JavaScript',
      iconAsset: 'assets/icons/icon_068_bolt.png',
      glow: 0xFFF7DF1E,
      targetType: 'url',
      url: 'https://smartech-academy-2.pages.dev/labs/javascript-course/',
      lessonBase: '/labs/lesson-'),
  LearnCard(code: 'robotics', title: 'Robotics', iconAsset: 'assets/icons/icon_060_robot.png', glow: 0xFFA855F7, base: '/labs/robotics-course/', lessonBase: '/labs/lesson-'),
  // كارت «المنزل الذكي» — بعد Robotics مباشرة، بحالة «قريبًا» (مش بيفتح).
  LearnCard(code: 'smart-home', title: 'المنزل الذكي — Smart Home', iconAsset: 'assets/icons/courses/smart-home.png', glow: 0xFF22C55E, targetType: 'soon', badge: 'قريبًا'),
  LearnCard(code: 'cyber', title: 'الأمن السيبراني', iconAsset: 'assets/icons/icon_072_shieldlock.png', glow: 0xFF10B981, base: '/labs/cyber-course/', lessonBase: '/labs/lesson-'),
  LearnCard(code: 'ai', title: 'الذكاء الاصطناعي', iconAsset: 'assets/icons/icon_ai_brain.png', glow: 0xFF3B82F6, base: '/labs/ai-course/', lessonBase: '/labs/lesson-ai-'),
  LearnCard(code: 'cs50', title: 'CS50', iconAsset: 'assets/icons/icon_cs50_grad.png', glow: 0xFF10B981, base: '/labs/cs50-course/', lessonBase: '/labs/lesson-cs50-'),
  LearnCard(
      code: 'vibe',
      title: 'Vibe Coding',
      iconAsset: 'assets/icons/icon_vibe_ai.png',
      glow: 0xFFA855F7,
      base: 'https://smartech-academy-2.pages.dev/labs/vibe-course/',
      lessonBase: 'https://smartech-academy.pages.dev/labs/lesson-python-'),
  LearnCard(code: 'automations', title: 'AI Automations', iconAsset: 'assets/icons/icon_ai_brain.png', glow: 0xFF3B82F6, targetType: 'url', url: 'https://smartech-academy-2.pages.dev/labs/ai-automations-course/'),
  LearnCard(code: 'claude', title: 'تعلّم Claude', iconAsset: 'assets/icons/courses/claude.png', glow: 0xFFD97757, targetType: 'claude'),
  // مسار فريلانس: برتقالي وعليه شارة «مسار» — الشكل اللي محمد وافق عليه 2026-12-03.
  LearnCard(code: 'freelance', title: 'فريلانس', iconAsset: 'assets/icons/courses/freelance.png', glow: 0xFFF59E0B, targetType: 'freelance', badge: 'مسار'),
];

/// كارت Claude ثابت بعد كارت AI Automations — مضمون حتى لو المستند البعيد
/// (config_public/learn_cards) مش فيه الكارت، بطلب المالك.
const LearnCard kClaudeLearnCard = LearnCard(
  code: 'claude',
  title: 'تعلّم Claude',
  iconAsset: 'assets/icons/courses/claude.png',
  glow: 0xFFD97757,
  targetType: 'claude',
);

/// كارت Data Science & AI — مسار مستقل بعد بايثون مباشرة (قرار المالك
/// 2026-12-06 12:23). الكورس ودروسه على مشروع Cloudflare التاني لأن PROD
/// وصل سقف الملفات، وبيتفتح بنفس شاشة الكورس/القسم بتاعة بايثون.
const LearnCard kDsLearnCard = LearnCard(
  code: 'ds-ai',
  title: 'Data Science & AI',
  iconAsset: 'assets/icons/courses/ds.png',
  glow: 0xFF22D3EE,
  base: 'https://smartech-academy-2.pages.dev/labs/ds-ai-course/',
  lessonBase: 'https://smartech-academy-2.pages.dev/labs/lesson-ds-',
);

/// الكروت الفعلية لقسم «تعلّم البرمجة»: المنشورة المعروفة بس، ومعاها كارتَي
/// Claude و Data Science & AI مضمونين. نفس الدالة بتغذّي صفحة القسم وإدارة
/// الأكواد مع بعض، فأي كورس بيتعرض للطالب بيبقى له كود يتولّد من «إدارة الأكواد».
List<LearnCard> effectiveLearnCards(Iterable<LearnCard> all) {
  // الرسم بيمشي على كود الكارت اللي في المستند: كارت من غير كود معروف
  // بيتخطّى وبيتسجل في الكونسول (مش يختفي في صمت).
  final v = <LearnCard>[];
  for (final c in all.where((c) => c.published)) {
    final code = c.code.trim().toLowerCase();
    if (code.isEmpty) {
      debugPrint('LearnCard skipped: no code — "${c.title}"');
      continue;
    }
    if (!kKnownLearnCardCodes.contains(code)) {
      debugPrint('LearnCard skipped: unknown code "$code" — "${c.title}"');
      continue;
    }
    v.add(c);
  }
  final out = <LearnCard>[...(v.isEmpty ? defaultLearnCards : v)];
  // كارت Claude بعد AI Automations — مضمون حتى لو القائمة البعيدة مش فيها الكارت.
  if (!out.any((c) => c.targetType == 'claude')) {
    final ai = out.indexWhere((c) => c.title == 'AI Automations');
    out.insert(ai >= 0 ? ai + 1 : out.length, kClaudeLearnCard);
  }
  // كارت Data Science & AI بعد بايثون مباشرة — مضمون حتى لو القائمة البعيدة
  // (config_public/learn_cards) لسه مش فيها الكارت.
  if (!out.any((c) => c.base.contains('ds-ai-course') || c.title.contains('Data Science'))) {
    final py = out.indexWhere((c) => c.base.contains('python-course') || c.title == 'Python');
    out.insert(py >= 0 ? py + 1 : 0, kDsLearnCard);
  }
  return out;
}

class LearnCardsStore {
  static const String docId = 'learn_cards';

  static const String _cacheKey = 'learn_cards_cache_v1';

  /// النسخة المحفوظة على الجهاز (كل الكروت بما فيها المخفي)، أو null لو مفيش.
  static Future<List<LearnCard>?> loadCached() async {
    try {
      final sp = await KvPrefs.getInstance();
      final j = sp.getString(_cacheKey);
      if (j == null || j.isEmpty) return null;
      final raw = jsonDecode(j);
      if (raw is! List) return null;
      final list = <LearnCard>[
        for (final e in raw)
          if (e is Map) LearnCard.fromMap(Map<String, dynamic>.from(e))
      ];
      return list.isEmpty ? null : list;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCache(List<LearnCard> cards) async {
    try {
      final sp = await KvPrefs.getInstance();
      await sp.setString(
          _cacheKey, jsonEncode(cards.map((c) => c.toMap()).toList()));
    } catch (_) {}
  }

  /// قراءة Firestore (كل الكروت بما فيها المخفي) وتحديث النسخة المحفوظة.
  /// بترجع null لو القراءة فشلت أو المستند مش موجود (يفضل المعروض زي ما هو).
  static Future<List<LearnCard>?> fetchRemote() async {
    if (!CloudBackend.enabled) return null;
    try {
      final d = await CloudBackend.getPublicDoc('config_public', docId);
      final raw = d?['cards'];
      if (raw is! List) return null;
      final list = <LearnCard>[
        for (final e in raw)
          if (e is Map) LearnCard.fromMap(Map<String, dynamic>.from(e))
      ];
      if (list.isEmpty) return null;
      await _writeCache(list);
      return list;
    } catch (_) {
      return null;
    }
  }

  static Future<List<LearnCard>> load({bool includeHidden = false}) async {
    if (!CloudBackend.enabled) return defaultLearnCards;
    try {
      final d = await CloudBackend.getPublicDoc('config_public', docId);
      final raw = d?['cards'];
      final list = <LearnCard>[];
      if (raw is List) {
        for (final e in raw) {
          if (e is Map) list.add(LearnCard.fromMap(Map<String, dynamic>.from(e)));
        }
      }
      if (!includeHidden) list.removeWhere((c) => !c.published);
      return list.isEmpty ? defaultLearnCards : list;
    } catch (_) {
      return defaultLearnCards;
    }
  }

  static Future<String?> save(List<LearnCard> cards) async {
    try {
      await FirebaseFirestore.instance
          .collection('config_public')
          .doc(docId)
          .set({
        'cards': cards.map((c) => c.toMap()).toList(),
        'updatedAt': DateTime.now().toIso8601String(),
      });
      await _writeCache(cards);
      return null;
    } catch (e) {
      return '$e';
    }
  }
}

/// شاشة المدير: إضافة / تعديل / ترتيب بالسحب / إخفاء / حذف، والحفظ في Firestore.
class LearnCardsEditorScreen extends StatefulWidget {
  final List<LearnCard> initial;
  const LearnCardsEditorScreen({super.key, required this.initial});

  @override
  State<LearnCardsEditorScreen> createState() => _LearnCardsEditorScreenState();
}

class _LearnCardsEditorScreenState extends State<LearnCardsEditorScreen> {
  late List<LearnCard> items = List.of(widget.initial);
  bool saving = false;

  Future<void> _save() async {
    setState(() => saving = true);
    final err = await LearnCardsStore.save(items);
    if (!mounted) return;
    setState(() => saving = false);
    if (err != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('مش اتحفظ: $err')));
      return;
    }
    Navigator.of(context).pop(items);
  }

  Future<void> _edit(int i) async {
    final c = await showDialog<LearnCard>(
        context: context,
        builder: (_) => _CardDialog(card: items[i]));
    if (c != null) setState(() => items[i] = c);
  }

  Future<void> _add() async {
    final c = await showDialog<LearnCard>(
        context: context, builder: (_) => const _CardDialog(card: null));
    if (c != null) setState(() => items.add(c));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0A1020),
        appBar: AppBar(
          title: const Text('كروت تعلّم البرمجة'),
          actions: [
            IconButton(
                onPressed: _add,
                tooltip: 'إضافة كارت',
                icon: const Icon(Icons.add_rounded)),
            IconButton(
                onPressed: saving ? null : _save,
                tooltip: 'حفظ',
                icon: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_rounded)),
          ],
        ),
        body: items.isEmpty
            ? const Center(child: Text('مفيش كروت — اضغط + لإضافة كارت'))
            : ReorderableListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                onReorder: (oldI, newI) {
                  setState(() {
                    if (newI > oldI) newI -= 1;
                    items.insert(newI, items.removeAt(oldI));
                  });
                },
                itemBuilder: (context, i) {
                  final c = items[i];
                  return Card(
                    key: ValueKey('$i-${c.title}'),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Color(c.glow),
                        child: c.imageUrl.isEmpty
                            ? Icon(Icons.code_rounded, color: Colors.white)
                            : const Icon(Icons.image_rounded,
                                color: Colors.white),
                      ),
                      title: Text(c.title,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                          c.published
                              ? (c.targetType == 'url' ? c.url : c.base)
                              : 'مخفي',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: c.published ? 'إخفاء' : 'إظهار',
                          onPressed: () => setState(() =>
                              items[i] = c.copyWith(published: !c.published)),
                          icon: Icon(c.published
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded),
                        ),
                        IconButton(
                          tooltip: 'حذف',
                          onPressed: () => setState(() => items.removeAt(i)),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ]),
                      onTap: () => _edit(i),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _CardDialog extends StatefulWidget {
  final LearnCard? card;
  const _CardDialog({this.card});

  @override
  State<_CardDialog> createState() => _CardDialogState();
}

class _CardDialogState extends State<_CardDialog> {
  late final code = TextEditingController(text: widget.card?.code ?? '');
  late final title =
      TextEditingController(text: widget.card?.title ?? '');
  late final iconAsset =
      TextEditingController(text: widget.card?.iconAsset ?? '');
  late final imageUrl =
      TextEditingController(text: widget.card?.imageUrl ?? '');
  late final base = TextEditingController(text: widget.card?.base ?? '');
  late final lessonBase =
      TextEditingController(text: widget.card?.lessonBase ?? '/labs/lesson-');
  late final url = TextEditingController(text: widget.card?.url ?? '');
  late final glow = TextEditingController(
      text: (widget.card?.glow ?? 0xFF3B82F6).toRadixString(16).toUpperCase());
  late final badge = TextEditingController(text: widget.card?.badge ?? '');
  late String targetType = widget.card?.targetType ?? 'course';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.card == null ? 'كارت جديد' : 'تعديل الكارت'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: code,
              decoration: const InputDecoration(
                  labelText: 'كود الكارت (python, javascript, …)')),
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'اسم الكارت')),
          TextField(
              controller: imageUrl,
              decoration: const InputDecoration(
                  labelText: 'رابط صورة الأيقونة (اختياري — يغلب الأصل)')),
          TextField(
              controller: iconAsset,
              decoration: const InputDecoration(
                  labelText: 'أيقونة مدمجة (assets/icons/...)')),
          DropdownButtonFormField<String>(
            initialValue: targetType,
            decoration: const InputDecoration(labelText: 'نوع الوجهة'),
            items: const [
              DropdownMenuItem(value: 'course', child: Text('كورس')),
              DropdownMenuItem(value: 'url', child: Text('رابط خارجي')),
            ],
            onChanged: (v) => setState(() => targetType = v ?? 'course'),
          ),
          if (targetType == 'course') ...[
            TextField(
                controller: base,
                decoration: const InputDecoration(
                    labelText: 'مسار الكورس (base)')),
            TextField(
                controller: lessonBase,
                decoration: const InputDecoration(
                    labelText: 'مسار الدروس (lessonBase)')),
          ] else
            TextField(
                controller: url,
                decoration: const InputDecoration(labelText: 'الرابط')),
          TextField(
              controller: glow,
              decoration:
                  const InputDecoration(labelText: 'لون التوهج (hex)')),
          TextField(
              controller: badge,
              decoration: const InputDecoration(
                  labelText: 'شارة الكارت (اختياري — مثال: مسار)')),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            if (title.text.trim().isEmpty) return;
            Navigator.of(context).pop(LearnCard(
              code: code.text.trim().toLowerCase(),
              title: title.text.trim(),
              iconAsset: iconAsset.text.trim(),
              imageUrl: imageUrl.text.trim(),
              glow: hexColor(glow.text, 0xFF3B82F6),
              targetType: targetType,
              base: base.text.trim(),
              lessonBase: lessonBase.text.trim(),
              url: url.text.trim(),
              published: widget.card?.published ?? true,
              badge: badge.text.trim(),
            ));
          },
          child: const Text('تم'),
        ),
      ],
    );
  }
}
