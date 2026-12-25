import 'package:flutter/material.dart';
import '../data/labs/lab_hub.dart';
import 'lab_tiles.dart';
import 'https_story.dart';
import 'lesson_videos.dart';
import 'labs_screen_native.dart' if (dart.library.js_interop) 'labs_screen.dart' show WebLabScreen, WebLabEntry;
import 'freelance_tracks_screen.dart';
import '../data/claude_course.dart' show ClaudeCourseStore;
import 'claude_labs_screen.dart' show ClaudeLabsScreen;
import 'ds_labs_screen.dart' show DsLabsScreen;

/// Labs hub (Baassma structure, Team 2 mocks): numbered category cards in a 2-column grid.
/// Only categories with built content appear. Cards open a Flutter simulator or the web lab page /labs/<id>/.
class LabsHubScreen extends StatelessWidget {
  const LabsHubScreen({super.key});
  @override Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => StoryLaunch.maybeOpen(context)); // ?story=https (recording/preview)
    final cats = buildHub();
    final cs = Theme.of(context).colorScheme;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('المعامل', style: TextStyle(fontSize: 17))),
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: ListView(padding: const EdgeInsets.all(16), children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: 'معامل هندسية ', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          TextSpan(text: 'وتطبيقية متكاملة', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: cs.primary)),
        ])),
        const SizedBox(height: 14),
        _FreelanceEntryCard(onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FreelanceTracksScreen()))),
        const SizedBox(height: 12),
        _FreelanceEntryCard(
          title: 'معامل Claude',
          subtitle: 'معامل كورس تعلّم Claude: تجارب تفاعلية مربوطة بدروس الكورس',
          icon: Icons.science_rounded,
          onTap: () => ClaudeCourseStore.load().then((course) {
            if (!context.mounted) return;
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ClaudeLabsScreen(course: course)));
          }),
        ),
        const SizedBox(height: 12),
        _FreelanceEntryCard(
          title: 'معامل Data Science',
          subtitle: '112 معمل كورس علم البيانات والذكاء الاصطناعي: تجارب عملية مربوطة بدروس الكورس',
          icon: Icons.insights_rounded,
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DsLabsScreen())),
        ),
        const SizedBox(height: 12),
        _FreelanceEntryCard(
          title: 'معامل Smart Home',
          subtitle: '١٢ مستوى · ١٣٠ درس — من الكهرباء الأساسية للتحكم الكامل',
          icon: Icons.home_rounded,
          soon: true,
          onTap: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('معامل Smart Home: قريبًا'),
            duration: Duration(seconds: 3),
          )),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (c, box) => GridView.count(crossAxisCount: box.maxWidth > 640 ? 3 : 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.9, children: [
          for (var i = 0; i < cats.length; i++) LabSquareTile(no: i + 1, icon: cats[i].icon, iconAsset: 'cat-${cats[i].key}', title: '${cats[i].title} ${cats[i].titleAccent}'.trim(), subtitle: '${cats[i].cards.length} محاكي',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LabCategoryScreen(cat: cats[i])))),
        ])),
      ])))),
    ));
  }
}

void _openCard(BuildContext context, HubCard c) {
  if (c.open != null) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: c.open!));
  } else {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WebLabScreen(lab: WebLabEntry(c.id, c.title, '', '/labs/${c.id}/', Icons.science_rounded), bare: true)));
  }
}

/// Category page: titled section with count, then the lab tiles (2-column square grid, picture inside, text under).
class LabCategoryScreen extends StatelessWidget {
  final HubCategory cat;
  const LabCategoryScreen({super.key, required this.cat});
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('المعامل', style: TextStyle(fontSize: 17))),
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${cat.title} ', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            TextSpan(text: cat.titleAccent, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: cs.primary)),
          ])),
          const SizedBox(width: 8), Text('${cat.cards.length}', style: TextStyle(color: cs.secondary, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 14),
        ..._sections(context),
      ])))),
    ));
  }

  /// Cards grouped by lesson: the lesson video on top, that lesson's labs under it. Cards with no lesson video stay in one plain grid.
  List<Widget> _sections(BuildContext context) {
    LabTileData tile(HubCard c) => LabTileData(title: c.title, subtitle: c.tags.join(' · '), icon: cat.icon, iconAsset: c.id, onTap: () => _openCard(context, c));
    final order = <String>[]; final byLesson = <String, List<HubCard>>{}; final rest = <HubCard>[];
    for (final c in cat.cards) {
      final l = lessonOfCardId(c.id);
      if (l != null && lessonHasStory(l)) {
        if (!byLesson.containsKey(l)) { order.add(l); byLesson[l] = <HubCard>[]; }
        byLesson[l]!.add(c);
      } else { rest.add(c); }
    }
    return [
      for (final l in order) ...[
        LessonVideoCard(lesson: l), const SizedBox(height: 10),
        LabTileGrid(tiles: [for (final c in byLesson[l]!) tile(c)]), const SizedBox(height: 18),
      ],
      if (rest.isNotEmpty) LabTileGrid(tiles: [for (final c in rest) tile(c)]),
    ];
  }
}


/// مدخل «مسار فريلانس» جوه صفحة المعامل: ١٧ مسار، والتسويق الرقمي وMedia Buying متاحين دلوقتي.
class _FreelanceEntryCard extends StatelessWidget {
  final VoidCallback onTap;
  final String title;
  final String subtitle;
  final IconData icon;
  /// حالة «قريبًا»: نفس الكارت بس بدل سهم الدخول بيظهر شيب «قريبًا».
  final bool soon;
  const _FreelanceEntryCard({
    required this.onTap,
    this.title = 'مسار فريلانس',
    this.subtitle = '١٧ مسار — التسويق الرقمي وMedia Buying وتصميم الجرافيك متاحين دلوقتي، والباقي قريبًا',
    this.icon = Icons.rocket_launch_rounded,
    this.soon = false,
  });
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.primary.withValues(alpha: 0.45)),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [cs.primary.withValues(alpha: 0.16), cs.secondary.withValues(alpha: 0.08)],
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [cs.primary, cs.secondary])),
              child: Icon(icon, color: Colors.white, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: cs.onSurface)),
              const SizedBox(height: 3),
              Text(subtitle,
                  style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.7)), maxLines: 2, overflow: TextOverflow.ellipsis),
            ])),
            soon
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cs.primary.withValues(alpha: 0.5)),
                    ),
                    child: Text('قريبًا',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.primary)),
                  )
                : Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: cs.onSurface.withValues(alpha: 0.5)),
          ]),
        ),
      ),
    );
  }
}
