import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../services/app_build.dart' show kSiteOrigin;
import '../widgets/glass.dart';
import '../widgets/common.dart';
import 'labs_screen_native.dart' if (dart.library.js_interop) 'labs_screen.dart' show WebLabEntry, WebLabScreen;
import 'labs_hub_screen.dart' show LabsHubScreen;

/// كتالوج المعامل كشاشة تطبيق أصلية (widgets فلاتر) بدل صفحة `/labs/all-html`
/// جوه webview. الـwebview بقى للمعمل الواحد بس.
///
/// البيانات من ملف على السيرفر (`/data/public/labs.json`) عشان تتحدّث من غير
/// APK، ومعاه نسخة محمّلة جوه التطبيق (`assets/science_labs/catalog.json`) لو
/// النت مقفول أو الملف لسه ما اتنشرش. الشكل: `{version,total,sections[],labs[]}`
/// وكل معمل `{id,title,section,icon}`. `id` هو المسار: `/labs/<id>/`.
class LabsCatalogScreen extends StatefulWidget {
  /// "labs" = المعامل (٩٤٧) · "science" = مختبرات علمية (٧٠٩).
  final String set;
  const LabsCatalogScreen({super.key, this.set = 'labs'});
  @override
  State<LabsCatalogScreen> createState() => _LabsCatalogScreenState();
}

class _Lab {
  final String id, title, section, icon;
  const _Lab(this.id, this.title, this.section, this.icon);
}

class _LabsCatalogScreenState extends State<LabsCatalogScreen> {
  static const String _assetPath = 'assets/science_labs/catalog.json';
  static const String _remotePath = '/data/public/labs.json';
  /// نسخة الملف اللي اتقرت آخر مرة — بتدخل في الرابط عشان أي كاش في السكة
  /// يخدم النسخة الجديدة بدل القديمة (باقي الملفات بتعمل كده بـ?b=).
  static String _stamp = '0';
  static int _lastSeenVersion = 0;
  static const Duration _timeout = Duration(seconds: 8);

  List<_Lab> _labs = const [];
  List<String> _sections = const [];
  bool _loading = true;
  bool _fromCache = false;
  /// العدد المعلن في الملف نفسه (sets[set].total) — لو مش موجود نعدّ الكروت.
  int? _declaredTotal;
  /// فشل تحميل الكتالوج (السيرفر والنسخة المحمّلة) — مش نفس «مفيش نتايج».
  bool _failed = false;
  String _query = '';
  String _section = '';
  final _search = TextEditingController();
  final _chips = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _chips.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _fetch(String url) async {
    try {
      final r = await http.get(Uri.parse(url),
              headers: const {'accept': 'application/json', 'cache-control': 'no-cache'})
          .timeout(_timeout);
      if (r.statusCode != 200) return null;
      if (!(r.headers['content-type'] ?? '').toLowerCase().contains('json')) return null;
      final j = jsonDecode(r.body);
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    // السيرفر الأول (ملف محدَّث من غير APK)، وبعده النسخة المحمّلة.
    var doc = await _fetch('$kSiteOrigin$_remotePath?b=$_stamp');
    var cached = doc == null;
    if (doc == null) {
      try {
        final raw = await rootBundle.loadString(_assetPath);
        final j = jsonDecode(raw);
        if (j is Map) doc = Map<String, dynamic>.from(j);
      } catch (_) {}
    }
    if (!mounted) return;
    if (doc == null) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }
    // تحقق النسخة: ملف بنسخة أقدم من اللي شفناها = مرفوض (نكمّل بالمحمّل جوه التطبيق).
    final ver = doc['version'];
    final v = ver is int ? ver : int.tryParse('${ver ?? ''}');
    if (v != null && v < _lastSeenVersion) {
      setState(() { _loading = false; _failed = true; });
      return;
    }
    if (v != null) {
      _lastSeenVersion = v;
      _stamp = '$v';
    }
    final rawLabs = (doc['labs'] as List?) ?? const [];
    // set: "labs" (المعامل · ٩٤٧) أو "science" (مختبرات علمية · ٧٠٩).
    // ملف قديم مفيهوش set = بنعرض كل حاجة زي الأول.
    final hasSets = doc['sets'] is Map;
    final setDef = hasSets ? (doc['sets'] as Map)[widget.set] : null;
    final declaredTotalRaw = setDef is Map ? setDef['total'] : null;
    _declaredTotal = declaredTotalRaw is int
        ? declaredTotalRaw
        : int.tryParse('${declaredTotalRaw ?? ''}');
    final labs = <_Lab>[
      for (final x in rawLabs)
        if (x is Map)
          if (!hasSets || '${x['set'] ?? ''}' == widget.set || (widget.set == 'science' && x['alsoScience'] == true))
            _Lab('${x['id'] ?? ''}', '${x['title'] ?? ''}', '${x['section'] ?? ''}', '${x['icon'] ?? ''}'),
    ]..removeWhere((l) => l.id.isEmpty || l.title.isEmpty);
    final declared = [
      for (final s in ((setDef is Map ? setDef['sections'] : doc['sections']) as List?) ?? const [])
        if (s is Map) '${s['title'] ?? ''}'
    ].where((s) => s.isNotEmpty).toList();
    final present = <String>{for (final l in labs) l.section};
    final sections = <String>[
      for (final s in declared) if (present.contains(s)) s,
      for (final s in present) if (!declared.contains(s) && s.isNotEmpty) s,
    ];
    setState(() {
      _labs = labs;
      _sections = sections;
      _fromCache = cached;
      _loading = false;
      _failed = false;
    });
  }

  void _retry() {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _load();
  }

  List<_Lab> get _filtered {
    final q = _query.trim();
    return [
      for (final l in _labs)
        if ((_section.isEmpty || l.section == _section) && (q.isEmpty || l.title.contains(q) || l.id.contains(q))) l,
    ];
  }

  void _open(_Lab l) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WebLabScreen(lab: WebLabEntry(l.id, l.title, l.section, '/labs/${Uri.encodeComponent(l.id)}/', Icons.science_rounded), bare: true),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.set == 'science' ? 'مختبرات علمية' : 'المعامل', style: const TextStyle(fontSize: 17))),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'ابحث باسم المعمل…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                if (widget.set != 'science')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const LabsHubScreen())),
                        icon: const Icon(Icons.science_rounded, size: 18),
                        label: const Text('المعامل التفاعلية — معامل الكورسات',
                            style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ),
                if (!_loading && !_failed)
                SizedBox(
                  height: 50,
                  child: ScrollConfiguration(
                    // الماوس مش بيسحب القوايم أفقيًا في flutter web افتراضيًا، فصف
                    // الأقسام كان بيبان مقصوص ومش بيتحرك على المتصفح/الديسكتوب.
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    child: Scrollbar(
                      controller: _chips,
                      thumbVisibility: true,
                      thickness: 3,
                      radius: const Radius.circular(3),
                      // Row جوه SingleChildScrollView بدل ListView: كل الشرائح
                      // بتتبني، فآخر شريحة بتوصل لحد الحافة بالكامل.
                      child: SingleChildScrollView(
                        controller: _chips,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        child: Row(children: [
                          _chip('الكل', _labs.length, _section.isEmpty, () => setState(() => _section = '')),
                          for (final s in _sections)
                            _chip(s, _labs.where((l) => l.section == s).length, _section == s, () => setState(() => _section = s)),
                          // مساحة زيادة في آخر الصف عشان آخر شريحة تبان كاملة
                          // مش مقصوصة على حافة الشاشة.
                          const SizedBox(width: 96),
                        ]),
                      ),
                    ),
                  ),
                ),
                if (!_loading && !_failed)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(children: [
                    // العدد من الملف نفسه لو معلن، وإلا عدّ الكروت المعروضة.
                    Text('${_declaredTotal ?? items.length} معمل', style: const TextStyle(fontSize: 12)),
                    if (_fromCache) ...[
                      const SizedBox(width: 10),
                      const Text('نسخة محفوظة على الجهاز', style: TextStyle(fontSize: 11, color: Color(0xFFFBBF24))),
                    ],
                  ]),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _failed
                          ? _loadFailed()
                          : items.isEmpty
                          ? const Center(child: Text('مفيش نتايج'))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                              itemCount: items.length,
                              itemBuilder: (_, i) => _tile(items[i]),
                            ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// حالة الفشل: رسالة واضحة وزرار إعادة محاولة — بدل ما الشاشة تبان
  /// فاضية بأصفار كأن مفيش معامل.
  Widget _loadFailed() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 34),
            const SizedBox(height: 10),
            const Text('مش قادر أجيب قائمة المعامل', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text('اتأكد من الاتصال وجرّب تاني', style: TextStyle(fontSize: 12, color: Color(0xFF8B85B8))),
            const SizedBox(height: 14),
            FilledButton.tonal(onPressed: _retry, child: const Text('إعادة المحاولة')),
          ]),
        ),
      );

  Widget _chip(String label, int count, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: ChoiceChip(
          selected: on,
          onSelected: (_) => tap(),
          label: Text('$label $count', style: const TextStyle(fontSize: 12)),
        ),
      );

  Widget _tile(_Lab l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TouchCard(
          onTap: () => _open(l),
          child: Container(
            decoration: glassCardDeco(neon1: const Color(0xFFA855F7), neon2: const Color(0xFF22D3EE)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              _icon(l.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(l.section, style: const TextStyle(fontSize: 11.5, color: Color(0xFF8B85B8))),
                ]),
              ),
              const Icon(Icons.arrow_back_ios_new_rounded, size: 14),
            ]),
          ),
        ),
      );

  /// صورة المعمل بتتحمّل بس لما تظهر على الشاشة (lazy)، ولو فشلت بنرسم أيقونة.
  /// أيقونة الكارت: نفس أيقونة الزجاج ثلاثية الأبعاد بتاعة الصفحة (٢٥٦×٢٥٦).
  /// بتتحمّل من **جوه التطبيق** أولًا (`assets/icons/<name>.png`) عشان تشتغل أوفلاين،
  /// وبعدين من السيرفر لو الأسماء اتغيرت، وأخيرًا أيقونة عامة.
  Widget _icon(String url) {
    final name = url.isEmpty ? '' : url.split('/').last;
    const fallback = Icon(Icons.science_rounded, size: 20);
    if (name.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 38,
        height: 38,
        child: Image.asset(
          'assets/icons/$name',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => url.isEmpty
              ? fallback
              : Image.network(url, fit: BoxFit.cover, cacheWidth: 76, errorBuilder: (_, _, _) => fallback),
        ),
      ),
    );
  }
}
