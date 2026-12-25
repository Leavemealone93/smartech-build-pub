import 'package:flutter/material.dart';
import 'whatsapp_contact.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/offline_gate.dart';
import 'teachers.dart';
import 'courses.dart';
import 'books.dart';
import 'novels.dart';

Widget _scaffold(BuildContext context, String title, Widget body, {List<Widget>? actions, bool embedded = false}) {
  if (embedded) return glassTheme(body);
  return glassPageScaffold(title: title, body: body, actions: actions);
}

// ─── المدرسون ───
class TeachersPage extends StatelessWidget {
  final bool embedded;
  const TeachersPage({super.key, this.embedded = false});
  @override
  Widget build(BuildContext context) => TeachersDirectory(embedded: embedded);
}

// ─── الكورسات ───
class CoursesPage extends StatelessWidget {
  final bool embedded;
  const CoursesPage({super.key, this.embedded = false});
  @override
  Widget build(BuildContext context) => OfflineGate(
      section: 'الدروس والكورسات',
      // القسم بيتفتح أوفلاين لو المستخدم فتحه قبل كده (التعطيل الكامل كان بيمنع القوائم المحفوظة).
      hasSavedCopy: () => appState.courses.isNotEmpty || appState.coursesSeen,
      child: CoursesDirectory(embedded: embedded),
    );
}

// ─── متجر الكتب ───
class BookStorePage extends StatelessWidget {
  const BookStorePage({super.key});
  @override
  Widget build(BuildContext context) => OfflineGate(
      section: 'الكتب',
      hasSavedCopy: () => appState.books.isNotEmpty,
      child: const BooksDirectory());
}

// ─── روايات ───
class NovelsPage extends StatelessWidget {
  const NovelsPage({super.key});
  @override
  Widget build(BuildContext context) => const NovelsDirectory();
}

// ─── من نحن ───
class AboutPage extends StatelessWidget {
  final bool embedded;
  const AboutPage({super.key, this.embedded = false});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: appState, builder: (context, _) {
      final t = appState.pageText('about');
      return _scaffold(context, 'من نحن', embedded: embedded, t.isEmpty ? const EmptyState(
        icon: Icons.info_rounded,
        title: 'صفحة من نحن',
        message: 'هنا نبذة عن المنصة والمدرسين والرؤية.\nالمحتوى هيتضاف من لوحة تحكم المدير',
      ) : ListView(padding: const EdgeInsets.all(20), children: [
        SelectableText(t, style: const TextStyle(fontSize: 15, height: 1.9)),
      ]));
    });
  }
}

// ─── تواصل معنا ───
class ContactPage extends StatelessWidget {
  final bool embedded;
  const ContactPage({super.key, this.embedded = false});
  @override
  Widget build(BuildContext context) {
    return _scaffold(
      context,
      'تواصل معنا',
      embedded: embedded,
      ListView(padding: const EdgeInsets.all(16), children: [
        Card(child:ListTile(leading:glassIconOr(Icons.chat_rounded,color:Color(0xFF25D366)),title:const Text('تواصل مع الإدارة عبر واتساب'),subtitle:const Text('01201744311 - تفتح المحادثة وتراجع الرسالة قبل إرسالها'),onTap:()=>openPlatformWhatsApp(context))),
        const Padding(padding:EdgeInsets.all(16),child:Text('الدعم والاستفسارات متاحة عبر رقم واتساب الإدارة. أي قنوات أخرى لم تُضف بعد. لا توجد رسالة مرسلة قبل مراجعتك داخل واتساب.')),
      ]),
    );
  }
}

// ─── الأسئلة الشائعة ───
class FaqPage extends StatelessWidget {
  const FaqPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: appState, builder: (context, _) => _scaffold(context, 'الأسئلة الشائعة ومركز المساعدة', ListView(padding: const EdgeInsets.all(20), children: [
      OutlinedButton.icon(onPressed: () => openPlatformWhatsApp(context), icon: glassIconOr(Icons.chat_rounded), label: const Text('مركز المساعدة عبر واتساب')),
      for (final f in appState.faqs) Card(margin: const EdgeInsets.only(top: 8), child: ExpansionTile(
        title: Text(f['q'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
        children: [Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14), child: Text((f['a'] ?? '').isEmpty ? 'الإجابة هتتضاف من لوحة تحكم المدير' : f['a']!))])),
    ])));
  }
}

// ─── سياسة الخصوصية ───
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: appState, builder: (context, _) {
      final t = appState.pageText('privacy');
      return _scaffold(context, 'سياسة الخصوصية', t.isEmpty ? const EmptyState(
        icon: Icons.article_rounded,
        title: 'سياسة الخصوصية',
        message: 'المحتوى هيتضاف من لوحة تحكم المدير',
      ) : ListView(padding: const EdgeInsets.all(20), children: [Text(t, style: const TextStyle(fontSize: 15, height: 1.8))]));
    });
  }
}

// ─── الشروط والأحكام ───
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: appState, builder: (context, _) {
      final t = appState.pageText('terms');
      return _scaffold(context, 'الشروط والأحكام', t.isEmpty ? const EmptyState(
        icon: Icons.article_rounded,
        title: 'الشروط والأحكام',
        message: 'المحتوى هيتضاف من لوحة تحكم المدير',
      ) : ListView(padding: const EdgeInsets.all(20), children: [Text(t, style: const TextStyle(fontSize: 15, height: 1.8))]));
    });
  }
}
