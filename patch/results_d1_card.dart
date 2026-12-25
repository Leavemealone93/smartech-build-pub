// SmarTech — student results card backed by D1 (item 5).
//
// Reads the student's exam/homework results from D1 and lists them. When D1 is
// unavailable the card says so and keeps whatever it showed before; it never
// writes to Firestore.
//
// Off unless the build sets --dart-define=D1_STUDENT_DATA=true.
// Drop it into any screen that already knows the signed-in student:
//
//   const ResultsD1Card()

import 'package:flutter/material.dart';

import '../data/d1_client.dart';
import '../data/d1_student_data.dart';
import 'glass.dart';

class ResultsD1Card extends StatefulWidget {
  const ResultsD1Card({super.key, this.limit = 10});

  final int limit;

  @override
  State<ResultsD1Card> createState() => _ResultsD1CardState();
}

class _ResultsD1CardState extends State<ResultsD1Card> {
  List<D1ResultRow>? _rows;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<D1ResultRow> rows = await D1StudentData.loadResults();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } on D1Unavailable {
      if (!mounted) return;
      setState(() {
        _error = 'النتايج مش متاحة دلوقتي — البيانات المعروضة ممكن تكون قديمة';
        _loading = false;
      });
    } on D1Rejected catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل النتايج (${e.message})';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!D1StudentData.enabled) return const SizedBox.shrink();
    final List<D1ResultRow> rows = _rows ?? const <D1ResultRow>[];
    final List<D1ResultRow> shown =
        rows.length > widget.limit ? rows.sublist(0, widget.limit) : rows;
    return Container(
      decoration: glassCardDeco(neon1: const Color(0xFFA855F7), neon2: const Color(0xFF22D3EE)),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('نتايجي',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: wc())),
                ),
                IconButton(
                  onPressed: _loading ? null : _load,
                  icon: Icon(Icons.refresh_rounded, color: wc(0.8), size: 20),
                  tooltip: 'تحديث',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            if (_loading) const Padding(padding: EdgeInsets.only(top: 4), child: LinearProgressIndicator()),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!, style: const TextStyle(fontSize: 13, color: Color(0xFFF87171))),
              ),
            if (!_loading && shown.isEmpty && _error == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('مفيش نتايج لسه', style: TextStyle(fontSize: 13.5, color: wc(0.75))),
              ),
            for (final D1ResultRow r in shown)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(r.name ?? r.workId ?? r.resultId, style: TextStyle(fontSize: 13.5, color: wc())),
                subtitle: Text(<String>[
                  if (r.kind != null) r.kind!,
                  if (r.submittedAt != null) r.submittedAt!.split('T').first,
                  if (r.gradingStatus != null) r.gradingStatus!,
                ].join(' · '), style: TextStyle(fontSize: 11.5, color: wc(0.7))),
                trailing: Text(
                  r.grade == null
                      ? '-'
                      : '${r.grade!.toStringAsFixed(r.grade! % 1 == 0 ? 0 : 1)}'
                          '${r.scoreTotal == null ? '' : ' / ${r.scoreTotal!.toStringAsFixed(r.scoreTotal! % 1 == 0 ? 0 : 1)}'}',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: wc()),
                ),
              ),
          ],
        ),
    );
  }
}
