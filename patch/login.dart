import 'dart:convert';
import 'dart:ui' show ImageFilter;
import '../services/user_prefs.dart';
import '../widgets/platform_logo.dart';

import 'package:flutter/material.dart';
import '../data/reg_config.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../services/cred_vault.dart';

import '../state.dart';
import '../services/exam_offline_cache.dart';

import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import '../services/login_stage_owner.dart';
import '../widgets/login_wait_note.dart';
import '../services/profile_rest_read.dart';
import '../services/profile_bootstrap_fallback.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show kIsWeb;

import '../services/passkey.dart';

import '../data/cloud_sync.dart';
import '../data/firebase_backend.dart';
import '../services/local_profile_snapshot.dart';
import '../services/parent_link_transport.dart';
import '../services/parent_signup.dart';
import '../services/auth_epoch.dart';
import '../services/login_offers.dart';
import '../theme.dart';
import '../services/remember.dart';
import '../services/single_device.dart';
import 'shell.dart';
import 'pages.dart';
import 'role_select.dart';
import '../widgets/glass.dart';
import '../services/role_guard.dart';
import '../services/net_status.dart';
import '../services/service_failure.dart';
import '../widgets/service_failure_tile.dart';

/// قراءة بديلة معزولة لملف الدخول عبر REST (ويب فقط، خلف علم بناء). تبقى
/// مطفأة افتراضيًا؛ لا تغيّر القواعد ولا المصادقة ولا الكاش ولا أي سياسة.
const bool _profileBootstrapRest =
    kIsWeb && bool.fromEnvironment('PROFILE_BOOTSTRAP_REST');

/// قراءة خادم مباشرة واحدة لمستند المستخدم الحالي فقط عبر REST، محكومة
/// بالجلسة والجيل، وتعيد النوع الصافي ProfileRestResult (لا ServerDocResult:
/// التحويل لعقد مرحلة التحقق الإداري يتم صراحة عبر asServerDocResult).
/// تُستدعى فقط بعد فشل قراءة SDK بسبب انقطاع نقل، ونتيجتها تمر بنفس فحوص
/// الأرشفة والحالة والبوابة والتحقق الإداري القائمة. أي انقطاع يُصنَّف
/// unreachable فيسقط المسار على خطأ SDK الأصلي بلا تغيير سلوك.
Future<ProfileRestResult> _readProfileByRest(
    AuthSession session, int loginGen) async {
  final client = http.Client();
  final reader = ProfileRestReader(
    token: CloudBackend.idToken,
    isCurrent: () =>
        session.valid &&
        appState.loginGeneration == loginGen &&
        CloudBackend.signedIn &&
        CloudBackend.uid == session.uid,
    close: client.close,
    get: (uri, bearer) async {
      final r =
          await client.get(uri, headers: {'Authorization': 'Bearer $bearer'});
      return ProfileRestResponse(r.statusCode, r.body);
    },
  );
  try {
    return await reader.read(session.uid);
  } on ProfileRestReadError catch (e) {
    // تشخيص مغلق بقائمة ثابتة بلا بيانات: rest: + أحد أكواد
    // ProfileRestReadError الستة فقط. الانقطاع يُصنَّف unreachable.
    return ProfileRestResult(
        reachable: false, exists: false, reason: 'rest:${e.code}');
  } on TimeoutException {
    return const ProfileRestResult(
        reachable: false, exists: false, reason: 'rest:timeout');
  } catch (_) {
    return const ProfileRestResult(
        reachable: false, exists: false, reason: 'rest:transport');
  }
}

/// محوّل صريح بين نتيجة REST الصافية وعقد ServerDocResult الذي تستهلكه
/// مرحلة التحقق الإداري القائمة. لا تحويل ضمني: النوعان منفصلان قصدًا.
ServerDocResult asServerDocResult(ProfileRestResult r) => ServerDocResult(
    reachable: r.reachable, exists: r.exists, doc: r.doc, reason: r.reason);

/// تطبيق المستند السحابي الرسمي: الدور والاسم وبيانات الربط تجي من Firestore.
void applyCloudProfile(
  String email,
  Map<String, dynamic> doc, [
  String fallbackName = '',
]) {
  // مقفول: مستند من غير دور = الدور يتقفل (UserRole.none)، مش يفضل زي ما هو
  // ومش يتحول لطالب. الاسم والبيانات الباقية بتتطبق زي ما هي.
  final rawRole = '${doc['role'] ?? ''}'.trim();
  final r = appState.roleFromString(rawRole);
  // مستند المدير فيه name فاضي وfullName متعبّي: نستخدم fullName كاحتياط.
  final docName = '${doc['name'] ?? ''}'.trim().isNotEmpty
      ? '${doc['name']}'.trim()
      : '${doc['fullName'] ?? ''}'.trim();
  var name = docName.isEmpty
      ? (fallbackName.isNotEmpty ? fallbackName : appState.userName)
      : docName;
  // اسم العرض للمدير: بدون اللقب «Fr3on» في الآخر (قاعدة عرض فقط، بيانات الحساب
  // في Firestore ما بتتغيرش).
  if (r == UserRole.admin) {
    final shown = name.replaceFirst(RegExp(r'\s+Fr3on\s*$', caseSensitive: false), '').trim();
    if (shown.isNotEmpty) name = shown;
  }
  final docPhoto = '${doc['photoUrl'] ?? ''}'.trim();
  final prevProfile = appState.accounts[email.toLowerCase()];
  final keepPhoto = docPhoto.isEmpty ? '${prevProfile?['photoUrl'] ?? ''}'.trim() : '';
  appState.applySignedInProfile(email, {
    if (docPhoto.isNotEmpty) 'photoUrl': docPhoto,
    // الاسم الكامل بيتحفظ مع البروفايل عشان استعادة الجلسة من الكاش تلاقيه لو name فاضي.
    if (docName.isNotEmpty) 'fullName': docName,
    if (keepPhoto.isNotEmpty) 'photoUrl': keepPhoto,
    'name': name,
    'email': email,
    'role': rawRole,
    // الحالة بتتخزّن في الكاش عشان الحساب المحظور يترفض محليًا كمان.
    if ('${doc['status'] ?? ''}'.isNotEmpty) 'status': '${doc['status']}',
    if ('${doc['phone'] ?? ''}'.isNotEmpty) 'phone': '${doc['phone']}',
    if ('${doc['parentPhone'] ?? ''}'.isNotEmpty)
      'parentPhone': '${doc['parentPhone']}',
    if ('${doc['studentPhone'] ?? ''}'.isNotEmpty)
      'studentPhone': '${doc['studentPhone']}',
    if ('${doc['grade'] ?? ''}'.isNotEmpty) 'grade': '${doc['grade']}',
    if ('${doc['governorate'] ?? ''}'.isNotEmpty)
      'governorate': '${doc['governorate']}',
    if ('${doc['birthday'] ?? ''}'.isNotEmpty) 'birthday': '${doc['birthday']}',
    if ('${doc['requestedRole'] ?? ''}'.isNotEmpty)
      'requestedRole': '${doc['requestedRole']}',
    if ('${doc['teacherEmail'] ?? ''}'.isNotEmpty)
      'teacherEmail': '${doc['teacherEmail']}',
    if ('${doc['teacherName'] ?? ''}'.isNotEmpty)
      'teacherName': '${doc['teacherName']}',
    for (final k in ['school', 'subject', 'teacherPhone', 'fullName'])
      if ('${doc[k] ?? ''}'.isNotEmpty) k: '${doc[k]}',
  },
    role: r,
    name: name.isEmpty ? fallbackName : name,
    createdAt: doc['createdAt'],
    // غياب مفتاح unlocks = لا فتوحات سيرفرية — يُمرَّر كقائمة فارغة موثوقة.
    unlocks: doc['unlocks'] is List ? doc['unlocks'] as List<dynamic> : const [],
  );
  if (doc['prefs'] is Map) UserPrefs.apply(doc['prefs'] as Map);
  unawaited(SingleDevice.onProfileApplied());
  // لقطة محلية بعد أي دخول/استعادة بدور معروف، عشان الفتح البارد البطيء ميفتحش بمستند فاضي.
  final snapUid = CloudBackend.uid;
  if (rawRole.isNotEmpty && snapUid.isNotEmpty) {
    unawaited(LocalProfileSnapshot.save(snapUid, email, doc));
  }
}

/// كل دور يدخل من بوابته بس: الطالب من بوابة الطالب، المدير من بوابة المدير... إلخ.
/// صاحب طلب دور (مدرّس/مساعد) لسه معلّق بيدخل من بوابة الدور اللي طلبه.
bool roleMatchesDoor(UserRole door, String docRole, String requested) {
  // أي دور ناقص/مجهول على المستند = البوابة مقفولة (راجع role_guard.dart).
  return roleMatchesDoorStrict(appState.roleToString(door), docRole, requested);
}

class LoginScreen extends StatefulWidget {
  final UserRole role;
  final bool startRegister;
  final bool forceBio;
  const LoginScreen({
    super.key,
    required this.role,
    this.startRegister = false,
    this.forceBio = false,
  });
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

/// نصوص حية كانت في الباندل المنشور (236b631e) قبل كارت «الطلب قيد المراجعة».
/// محفوظة حرفيًا كمرجع للفرق بين الإصدارات: الكارت بقى الرسالة الرسمية بقرار
/// محمد، فالنصوص دي مش بتتعرض للمستخدم تاني.
const List<String> kLivePendingMessages = <String>[
  'تم تسجيل طلبك بنجاح - الإدارة هتراجعه وتفعّل حسابك، وبعدها تقدر تدخل من بوابة ',
  'حسابك اتسجّل وبقى تحت مراجعة الإدارة - هتقدر تدخل بعد الموافقة',
  'طلب تسجيلك اتسجّل من قبل ولسه تحت مراجعة الإدارة',
];

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _school = TextEditingController();
  final _subject = TextEditingController();
  final _teacherPhone = TextEditingController();
  final _parentPhone = TextEditingController();
  final _studentPhone = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  late bool _register = widget.startRegister && widget.role != UserRole.admin;
  bool _consent = false;
  bool _hidePass = true;
  bool _rememberMe = true; // default: stay signed in (policy, needs user approval)
  bool _busy = false;
  bool _loginAuthPending = false;
  String? _grade;
  String? _gov;
  DateTime? _birthday;
  final Map<String, TextEditingController> _customCtl = {};
  String get _birthdayValue => _birthday == null
      ? ''
      : '${_birthday!.year.toString().padLeft(4, '0')}-${_birthday!.month.toString().padLeft(2, '0')}-${_birthday!.day.toString().padLeft(2, '0')}';

  final _auth = LocalAuthentication();
  bool _bioSupported = false;
  bool _bioBusy = false;
  /// الدخول نجح لكن تحميل البروفايل/البيانات فشل: رسالة ثابتة على الشاشة
  /// (مش سناك بيختفي) عشان المستخدم ما يفضلش واقف من غير أي كلام.
  Object? _postAuthFail;
  bool _postAuthBusy = false;

  /// إعادة محاولة تحميل الملف الشخصي بعد دخول ناجح، ولو نجحت نكمّل للرئيسية.
  Future<void> _retryPostAuth() async {
    if (_postAuthBusy) return;
    setState(() => _postAuthBusy = true);
    bool ok = false;
    try {
      ok = await RememberedSession.restore(applyCloudProfile, force: true);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _postAuthBusy = false;
      if (ok) _postAuthFail = null;
    });
    if (ok) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ShellScreen()),
        (_) => false,
      );
    }
  }

  Widget _postAuthCard() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ServiceFailureTile(
            error: _postAuthFail,
            deviceOnline: isOnlineNow(),
            padding: const EdgeInsets.all(10),
          ),
          if (_postAuthBusy)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: TextButton.icon(
                onPressed: _retryPostAuth,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('إعادة المحاولة'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (appState.rememberedEmail.isNotEmpty) {
      _email.text = appState.rememberedEmail;
      _rememberMe = true;
    }
    _checkBio();
    _showRestoreGateNotice();
    regConfig.addListener(_regChanged);
    regConfig.load();
  }
  /// الجلسة المحفوظة اترفضت لأن الحساب تحت المراجعة أو مرفوض: نعرض نفس
  /// كارت «الطلب قيد المراجعة» (أو رسالة الرفض) على شاشة الدخول.
  void _showRestoreGateNotice() {
    final st = appState.pendingGateNotice;
    if (st.isEmpty) return;
    appState.pendingGateNotice = '';
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (st == 'pending') {
        await _showPendingReview();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم رفض طلب تسجيل الحساب ده - تواصل مع الإدارة'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });
  }

  void _regChanged() { if (mounted) setState(() {}); }
  @override
  void dispose() { regConfig.removeListener(_regChanged); _studentPhone.dispose(); super.dispose(); }

  Future<void> _checkBio() async {
    try {
      final can = await _auth.canCheckBiometrics;
      final supported = await _auth.isDeviceSupported();
      if (mounted) setState(() => _bioSupported = can || supported);
    } catch (_) {}
  }

  Future<void> _loginWithPasskey({Future<String?> Function()? signIn}) async {
    if (_loginAuthPending || _busy) return;
    if (_bioBusy) return;
    setState(() => _bioBusy = true);
    final loginGen = appState.beginLoginGeneration();
    try {
      final err = await (signIn ?? Passkey.login)().timeout(const Duration(seconds: 90));
      if (!mounted || appState.loginGeneration != loginGen) return;
      if (err != null) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err), behavior: SnackBarBehavior.floating),
          );
        return;
      }
      var doc = await CloudBackend.myUserDoc().timeout(const Duration(seconds: 15));
      if (!mounted || appState.loginGeneration != loginGen) return;
      if (doc == null) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تعذر تحميل بيانات الحساب'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }
      // أهلية الدور الإداري من السيرفر مباشرة (لا امتياز إداري من كاش القراءة).
      // المسار الأرخص: الدور مؤكَّد من الـclaims الموقّعة (توكن متجدد من السيرفر)
      // فيكفي، من غير قراءة مستند users لكل دخول (تقليل قراءات Firestore).
      if (['admin', 'teacher', 'assistant'].contains('${doc['role'] ?? ''}')) {
        // سقف زمني: توكن السيرفر ممكن يعلّق. السقف بيرجع null (مفيش claim)
        // والمسار يكمّل عادي بدل ما الشاشة تقفل على الطالب.
        final claim = await readWithDeadline(CloudBackend.roleClaim);
        // الدور الإداري المؤكَّد من الـclaim بيفتح القفل عن المدير حتى لو Firestore مش متاح.
        appState.adminByClaim = (claim == 'admin' || claim == 'owner');
        if (!mounted || appState.loginGeneration != loginGen) return;
        final claimOk = claim != null && ['admin', 'teacher', 'assistant'].contains(claim);
        final srv = claimOk
            ? null
            : await readWithDeadline(CloudBackend.myUserDocFromServer);
        if (!claimOk && srv == null) {
          // السقف ضرب: مفيش انتظار للأبد. رسالة مفهومة، والجلسة المحفوظة
          // تكمّل والتحقق يعاد تلقائيًا من loginLoad.
          appState.setPrivateMirrorError(
              'السيرفر مش بيرد. تم الدخول بالبيانات المحفوظة وهيتأكد تلقائيًا.');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('السيرفر مش بيرد. حاول تاني بعد شوية.'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
        if (srv != null) {
        if (!mounted || appState.loginGeneration != loginGen) return;
        if (!srv.reachable) {
          // العقد المختار: الصفحة الرئيسية العامة أولًا والجلسة محفوظة — لا
          // حبس في شاشة الدخول؛ التحقق يعاد عبر loginLoad بإيصال صارم ويعرض
          // حالة طرفية بإعادة محاولة مملوكة. لا امتياز يُفتح من الكاش.
          appState.setPrivateMirrorError(
              'تعذر تأكيد صلاحيات الحساب من السيرفر. سيُعاد التحقق تلقائيًا.');
        } else if (!srv.exists) {
          await CloudBackend.signOut();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('الحساب غير متاح على السيرفر. تواصل مع الإدارة.'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        } else {
          doc = srv.doc;
          if (doc == null) return;
        }
        }
      }
      final email = '${doc['email'] ?? ''}'.toLowerCase();
      final accStatus = '${doc['status'] ?? 'active'}';
      if (accStatus == 'pending' || accStatus == 'rejected') {
        await CloudBackend.signOut();
        if (accStatus == 'pending') {
          await _showPendingReview();
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم رفض طلب تسجيل الحساب ده - تواصل مع الإدارة'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      if (!roleMatchesDoor(widget.role, '${doc['role'] ?? ''}', '${doc['requestedRole'] ?? ''}')) {
        await CloudBackend.signOut();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('الحساب ده مش $_roleName. ادخل من بوابة نوع حسابك.'), behavior: SnackBarBehavior.floating),
          );
        }
        return;
      }
      _applyCloudProfile(email, doc);
      if (appState.loginGeneration != loginGen) return;
      // A full collection sync must not hold the authenticated user on login.
      // Keep role/status validation above; load dashboard data in the background.
      final session = AuthEpoch.capture();
      if (session != null) {
        unawaited(CloudSync.loginLoad(
          session: session,
          generation: loginGen,
          scopeSignature: appState.loginScopeSignature(),
        ).then((r) {
          if (appState.loginGeneration != loginGen) return;
          if (r.status == LoginLoadStatus.success ||
              r.status == LoginLoadStatus.cancelled) {
            return;
          }
          appState.setPrivateMirrorError(
              'تعذر إكمال تحميل بعض البيانات (${r.status.name}: ${r.failureKeys.join(",")}${r.failureKeys.contains('directory') && CloudSync.lastDirErr.isNotEmpty ? ' / ${CloudSync.lastDirErr}' : ''}). اضغط إعادة المحاولة.');
        }, onError: (e) {
          if (appState.loginGeneration == loginGen) {
            appState.setPrivateMirrorError(
                'تعذر إكمال تحميل بعض البيانات (error: ${e.runtimeType}). اضغط إعادة المحاولة.');
          }
        }));
      }
      unawaited(RememberedSession.set(_rememberMe).catchError((_) {}));
      if (!mounted || appState.loginGeneration != loginGen) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ShellScreen()),
        (_) => false,
      );
    } on TimeoutException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('الدخول بالبصمة أخد وقت طويل. جرّب تاني أو ادخل بالإيميل وكلمة السر.'),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تعذر الدخول بالبصمة. جرّب تاني أو ادخل بالإيميل وكلمة السر.'),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _bioBusy = false);
    }
  }

  void _bioSnack(String code) {
    if (!mounted) return;
    final c = code.toLowerCase();
    String m;
    if (c.contains('notenrolled')) {
      m = 'مفيش بصمة متسجّلة على الفون. سجّل بصمتك من إعدادات الفون الأول.';
    } else if (c.contains('notavailable') || c.contains('nohardware') || c.contains('passcodenotset')) {
      m = 'البصمة مش متاحة على الجهاز ده (أو قفل الشاشة مش متفعّل).';
    } else if (c.contains('lockedout')) {
      m = 'البصمة اتقفلت مؤقتًا بعد محاولات كتير. جرّب بعد شوية أو ادخل بالإيميل.';
    } else if (c.contains('cancel') || c.contains('usercanceled')) {
      return;
    } else {
      m = 'البصمة ماشتغلتش ($code). جرّب تاني أو ادخل بالبريد';
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
  }

  /// «الطلب قيد المراجعة»: عنوان واضح بعد التسجيل وعند محاولة الدخول قبل موافقة الإدارة.
  Future<void> _showPendingReview() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text(
            'الطلب قيد المراجعة',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.4,
            ),
          ),
          content: const Text(
            'هتقدر تدخل بعد ما الإدارة توافق على طلبك.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, height: 1.7),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('تمام'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loginWithBiometric() async {
    if (_loginAuthPending || _busy) return;
    if (Passkey.supported) return _loginWithPasskey();
    if (_bioBusy) return;
    if (CredVault.available && appState.biometricEnabled) {
      final c = await CredVault.load();
      if (c != null) {
        bool okBio = false;
        try {
          okBio = await _auth.authenticate(
            localizedReason: 'سجل دخولك ببصمتك',
            options: const AuthenticationOptions(stickyAuth: true),
          );
        } on PlatformException catch (e) {
          _bioSnack(e.code);
          return;
        } catch (_) {
          _bioSnack('other');
          return;
        }
        if (!okBio || !mounted) return;
        return _loginWithPasskey(signIn: () async {
          final e = await CloudBackend.signIn(c.email, c.pass);
          if (e == null) return null;
          if (e == 'wrong-password' || e == 'invalid-credential' || e == 'user-not-found' || e == 'invalid-email') {
            await CredVault.clear();
            appState.setBiometric(false);
            return 'كلمة المرور اتغيّرت. ادخل بالبريد وكلمة المرور مرة وفعّل البصمة تاني';
          }
          if (e == 'network-request-failed') return 'مفيش نت. جرّب تاني';
          return 'تعذر الدخول بالبصمة ($e)';
        });
      }
    }
    setState(() => _bioBusy = true);
    final loginGen = appState.beginLoginGeneration();
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'سجل دخولك ببصمتك',
        options: const AuthenticationOptions(stickyAuth: true),
      );
      // دخول حقيقي بالبصمة: الجلسة المحفوظة على الجهاز (Firebase) تتفتح بعد
      // نجاح البصمة، بدل الاعتماد على حسابات محلية في الذاكرة بس.
      if (ok && mounted && CloudBackend.signedIn) {
        var restored = await RememberedSession.restore(applyCloudProfile, force: true);
        // البصمة قفل على الجلسة المحفوظة: لو الاستعادة الكاملة فشلت لأي سبب
        // (نت/كوتا) نفتح من البروفايل المحلي بدل ما نرجّعه لشاشة الدخول بعد
        // ما بصمته نجحت.
        if (!restored) restored = await RememberedSession.fastOpen(applyCloudProfile);
        if (restored && mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const ShellScreen()),
            (_) => false,
          );
          return;
        }
      }
      if (ok && mounted && !appState.accounts.containsKey(appState.biometricEmail)) {
        if (appState.biometricEmail.isNotEmpty && _email.text.isEmpty) {
          _email.text = appState.biometricEmail;
        }
        final why = appState.sessionRestoreDiag;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'البصمة شغالة، بس محتاجة دخول واحد بالبريد وكلمة المرور الأول عشان الجلسة تتجدد'
              '${why.isEmpty ? '' : ' (سبب: $why)'}'),
          behavior: SnackBarBehavior.floating,
        ));
      }
      if (ok &&
          mounted &&
          appState.accounts.containsKey(appState.biometricEmail)) {
        final acc = appState.accounts[appState.biometricEmail];
        appState.currentEmail = appState.biometricEmail;
        appState.studentProfile = Map.from(acc ?? {});
        final r = acc != null
            ? appState.roleFromString(acc['role'] ?? '')
            : widget.role;
        // مقفول: مفيش دخول محلي بدور مجهول أو حساب غير active.
        if (r == UserRole.none || (acc != null && !accountMayEnterLocally(acc))) {
          return;
        }
        appState.login(
          r,
          acc?['name'] ??
              (appState.userName.isEmpty ? _roleName : appState.userName),
        );
        if (appState.loginGeneration != loginGen) return;
        // دخول محلي بالبصمة: يفتح العرض المحلي لغير الإداريين فقط.
        if (!appState.openPrivateMirrorOfflineLocal()) {
          CloudSync.lastSyncError =
              'صلاحيات الإدارة تحتاج اتصالًا بالسيرفر لتأكيدها.';
        } else {
          // فتح محلي من غير نت: نرجّع امتحانات الطالب المحفوظة (بلا مفاتيح إجابات)
          // عشان قائمة الامتحانات تبقى فيها حاجة بدل ما تكون فاضية.
          unawaited(ExamOfflineCache.load(CloudBackend.uid).then((cached) {
            if (cached == null || cached.isEmpty) return;
            appState.displayConfirmedConfig(() {
              appState.applyCloudSnapshot({'scheduled_works': cached});
            });
          }));
        }
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const ShellScreen()),
          (_) => false,
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('البصمة ماشتغلتش - جرب تاني أو ادخل بالبريد'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _bioBusy = false);
    }
  }

  static const _grades = [
    'الأول الابتدائي',
    'الثاني الابتدائي',
    'الثالث الابتدائي',
    'الرابع الابتدائي',
    'الخامس الابتدائي',
    'السادس الابتدائي',
    'الأول الإعدادي',
    'الثاني الإعدادي',
    'الثالث الإعدادي',
    'الأول الثانوي',
    'الثاني الثانوي',
    'الثالث الثانوي',
    'تانية بكالوريا',
  ];

  static const _govs = [
    'القاهرة',
    'الجيزة',
    'الإسكندرية',
    'الدقهلية',
    'البحر الأحمر',
    'البحيرة',
    'الفيوم',
    'الغربية',
    'الإسماعيلية',
    'المنوفية',
    'المنيا',
    'القليوبية',
    'الوادي الجديد',
    'السويس',
    'أسوان',
    'أسيوط',
    'بني سويف',
    'بورسعيد',
    'دمياط',
    'الشرقية',
    'جنوب سيناء',
    'كفر الشيخ',
    'مطروح',
    'الأقصر',
    'قنا',
    'شمال سيناء',
    'سوهاج',
  ];

  void _applyCloudProfile(String email, Map<String, dynamic> doc) {
    SingleDevice.markExplicitLogin();
    applyCloudProfile(email, doc, _roleName);
  }

  String get _roleName {
    switch (widget.role) {
      case UserRole.admin:
        return 'المدير';
      case UserRole.teacher:
        return 'المدرّس';
      case UserRole.assistant:
        return 'مساعد المدرّس';
      case UserRole.student:
        return 'الطالب';
      case UserRole.parent:
        return 'ولي الأمر';
      case UserRole.none:
        return 'الزائر';
    }
  }

  String get _normalizedEmail {
    var e = _email.text.trim().toLowerCase();
    if (e.isNotEmpty && !e.contains('@')) e = e + '@gmail.com';
    return e;
  }

  String? _optPhone(String key, String? v) {
    if (regConfig.mode(key) == 'optional' && (v == null || v.isEmpty)) return null;
    return _phoneValidator(v);
  }
  String? _phoneValidator(String? v) {
    if (v == null || v.isEmpty) return 'اكتب رقم الموبايل';
    if (!RegExp(r'^01[0-9]{9}$').hasMatch(v)) return 'لازم 11 رقم ويبدأ بـ 01';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isStudent = widget.role == UserRole.student;
    final isParent = widget.role == UserRole.parent;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final fieldFill = Colors.white.withValues(alpha: 0.07);
    final fieldBorder = Colors.white.withValues(alpha: 0.22);
    const accent = Color(0xFFC084FC);
    const accentDeep = Color(0xFF8B5CF6);

    InputDecoration deco(String label, {Widget? suffix, String? suffixText}) =>
        InputDecoration(
          hintText: label,
          hintStyle: TextStyle(
            color: wc().withValues(alpha: 0.55),
            fontSize: 14.5,
          ),
          filled: true,
          fillColor: fieldFill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 17,
          ),
          suffixIcon: suffix,
          suffixText: suffixText,
          suffixStyle: TextStyle(color: wc().withValues(alpha: 0.6)),
          errorStyle: const TextStyle(color: Color(0xFFFF8A80)),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: fieldBorder, width: 1.2),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: fieldBorder, width: 1.2),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: accentDeep, width: 1.8),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Colors.redAccent, width: 1.6),
          ),
        );

    InputDecoration decoDrop(String label) {
      final d = deco(label);
      return d.copyWith(hintText: null);
    }

    Widget rememberCheck(bool value, ValueChanged<bool> onChanged) => SizedBox(
      width: 22,
      height: 22,
      child: Checkbox(
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        side: BorderSide(color: wc(0.7), width: 1.6),
        checkColor: Colors.black87,
        fillColor: const WidgetStatePropertyAll(Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: wc(), size: 28),
      ),
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: pal.card,
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 10),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFF4C1D95)], begin: Alignment.topRight, end: Alignment.bottomLeft),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: wc().withValues(alpha: 0.14), width: 1),
                        boxShadow: [BoxShadow(color: const Color(0xFFA855F7).withValues(alpha: 0.35), blurRadius: 18, spreadRadius: -4)],
                      ),
                      child: Row(children: [
                        const PlatformLogo(size: 44),
                        const SizedBox(width: 12),
                        Expanded(child: Text(
                          appState.platformName,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: wc(), fontSize: 15, fontWeight: FontWeight.w800),
                        )),
                      ]),
                    ),
                    _menuItem(
                      context, 6,
                      Icons.info_rounded,
                      'من نحن',
                      const AboutPage(),
                    ),
                    _menuItem(
                      context, 8,
                      Icons.gavel_rounded,
                      'الشروط والأحكام',
                      const TermsPage(),
                    ),
                    _menuItem(
                      context, 9,
                      Icons.privacy_tip_rounded,
                      'سياسة الخصوصية',
                      const PrivacyPage(),
                    ),
                    _menuItem(
                      context, 0,
                      Icons.call_rounded,
                      'تواصل معنا',
                      const ContactPage(),
                    ),
                    _menuItem(
                      context, 5,
                      Icons.switch_account_rounded,
                      'تغيير نوع الحساب',
                      null,
                      onCustomTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(
                            builder: (_) => const RoleSelectScreen(),
                          ),
                          (_) => false,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [pal.card, pal.card],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -140,
              left: -100,
              child: Container(
                width: 340,
                height: 340,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF7C3AED).withValues(alpha: 0.5),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -120,
              right: -90,
              child: Container(
                width: 320,
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFC026D3).withValues(alpha: 0.4),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 180,
              right: -140,
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF4C1D95).withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
          child: LayoutBuilder(
            builder: (context, cc) {
              final sidePad = cc.maxWidth > 560 ? (cc.maxWidth - 460) / 2 : 0.0;
              return Form(
                key: _form,
                child: ListView(
                  padding: EdgeInsets.symmetric(horizontal: 28 + sidePad),
                  children: [
                    const SizedBox(height: 16),
                    Stack(
                      alignment: Alignment.topCenter,
                      clipBehavior: Clip.none,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 74),
                          child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(24, 88, 24, 26),
                          decoration: BoxDecoration(
                            color: wc().withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: wc().withValues(alpha: 0.22),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 40,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                    if (!_register) ...[
                      Text(
                        'تسجيل الدخول',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: wc(),
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 24),
                    ] else ...[
                      Text(
                        'إنشاء حساب',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: wc(),
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (_register) ...[
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _name,
                        decoration: deco(
                          isStudent
                              ? 'الاسم ثلاثي'
                              : isParent
                              ? 'اسم ولي الأمر'
                              : widget.role == UserRole.teacher
                              ? 'الاسم بالكامل (اسمين على الأقل)'
                              : 'الاسم بالكامل',
                        ),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isEmpty) return 'اكتب الاسم';
                          if (isStudent && t.split(RegExp(r'\s+')).length < 3)
                            return 'اكتب الاسم ثلاثي على الأقل (مثال: محمد أحمد علي)';
                          if (widget.role == UserRole.teacher && t.split(RegExp(r'\s+')).length < 2)
                            return 'اكتب اسمين على الأقل (مثال: أحمد علي)';
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_register && isStudent && regConfig.mode('birthday') != 'hidden') ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: OutlinedButton.icon(
                        key: const ValueKey('registration_birthday'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: wc().withValues(alpha: 0.35),
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          textStyle: const TextStyle(fontSize: 15),
                        ),
                        icon: const Icon(Icons.cake_outlined),
                        label: Text(
                          _birthday == null
                              ? 'تاريخ الميلاد'
                              : 'تاريخ الميلاد: $_birthdayValue',
                        ),
                        onPressed: () async {
                          final now = DateTime.now();
                          final date = await showDatePicker(
                            context: context,
                            initialDate:
                                _birthday ??
                                DateTime(now.year - 16, now.month, now.day),
                            firstDate: DateTime(1900),
                            lastDate: DateTime(now.year, now.month, now.day),
                          );
                          if (date != null && mounted)
                            setState(() => _birthday = date);
                        },
                        ),
                      ),
                      if (_birthday != null)
                        TextButton(
                          onPressed: () => setState(() => _birthday = null),
                          child: Text(
                            'مسح تاريخ الميلاد',
                            style: TextStyle(color: wc()),
                          ),
                        ),
                      const SizedBox(height: 14),
                    ],
                    if (_register &&
                        (isParent || widget.role == UserRole.assistant)) ...[
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(11),
                        ],
                        decoration: deco(
                          isParent ? 'رقم موبايلك' : 'رقم موبايلك (واتساب)',
                        ),
                        validator: _phoneValidator,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_register && isParent) ...[
                      TextFormField(
                        key: const ValueKey('parent_registration_student_phone'),
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _studentPhone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
                        decoration: deco('رقم موبايل الطالب'),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isEmpty) return 'رقم الطالب مطلوب لطلب الربط.';
                          if (!RegExp(r'^01[0-9]{9}$').hasMatch(t)) return 'رقم الموبايل لازم 11 رقم يبدأ بـ 01.';
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_register && widget.role == UserRole.assistant) ...[
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _teacherPhone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(11),
                        ],
                        decoration: deco('رقم موبايل المدرّس اللي هتساعده'),
                        validator: _phoneValidator,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_register && widget.role == UserRole.assistant) ...[
                      DropdownButtonFormField<String>(
                        hint: Text(
                          'المحافظة',
                          style: TextStyle(
                            color: wc().withValues(alpha: 0.55),
                            fontSize: 14.5,
                          ),
                        ),
                        style: TextStyle(color: wc(), fontSize: 15),
                        dropdownColor: pal.card,
                        iconEnabledColor: wc(0.7),
                        initialValue: _gov,
                        decoration: decoDrop('المحافظة'),
                        items: _govs
                            .map(
                              (g) => DropdownMenuItem(value: g, child: Text(g)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _gov = v),
                        validator: (v) => v == null ? 'اختار المحافظة' : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      style: TextStyle(color: wc(), fontSize: 15),
                      cursorColor: accent,
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      onChanged: (_) => setState(() {}),
                      decoration: deco(
                        'البريد الإلكتروني',
                        suffixText: _email.text.contains('@')
                            ? null
                            : '@gmail.com',
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty)
                          return 'اكتب البريد الإلكتروني';
                        final full = _normalizedEmail;
                        // QA_ANY_EMAIL يُعرَّف فقط في build اختبار الـemulator؛ إصدارات النشر ما بتعرّفوش.
                        if (!const bool.fromEnvironment('QA_ANY_EMAIL') &&
                            !RegExp(r'^[A-Za-z0-9._%+-]+@gmail\.com$')
                            .hasMatch(full))
                          return 'لازم بريد Gmail صحيح';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      style: TextStyle(color: wc(), fontSize: 15),
                      cursorColor: accent,
                      controller: _pass,
                      obscureText: _hidePass,
                      decoration: deco(
                        'كلمة المرور',
                        suffix: IconButton(
                          icon: Icon(
                            _hidePass
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                            color: wc().withValues(alpha: 0.75),
                          ),
                          onPressed: () =>
                              setState(() => _hidePass = !_hidePass),
                        ),
                      ),
                      validator: (v) => (v == null || v.length < 6)
                          ? '6 حروف على الأقل'
                          : null,
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_register && _pass.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Icon(
                              _pass.text.length >= 10
                                  ? Icons.check_circle_rounded
                                  : Icons.info_rounded,
                              size: 16,
                              color: _pass.text.length >= 10
                                  ? Colors.greenAccent
                                  : Colors.orange,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _pass.text.length >= 10
                                    ? 'كلمة سر قوية'
                                    : 'كلمة سر ضعيفة - خليها 10 حروف أو أكتر',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _pass.text.length >= 10
                                      ? Colors.greenAccent
                                      : Colors.orange,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_register && widget.role == UserRole.teacher) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(11),
                        ],
                        decoration: deco('رقم الموبايل (واتساب)'),
                        validator: _phoneValidator,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _subject,
                        decoration: deco('المادة'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'اكتب المادة' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _school,
                        decoration: deco('المدرسة (اختياري)'),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        hint: Text(
                          'المحافظة',
                          style: TextStyle(
                            color: wc().withValues(alpha: 0.55),
                            fontSize: 14.5,
                          ),
                        ),
                        style: TextStyle(color: wc(), fontSize: 15),
                        dropdownColor: pal.card,
                        iconEnabledColor: wc(0.7),
                        initialValue: _gov,
                        decoration: decoDrop('المحافظة'),
                        items: _govs.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                        onChanged: (v) => setState(() => _gov = v),
                        validator: (v) => v == null ? 'اختار المحافظة' : null,
                      ),
                    ],
                    if (_register && isStudent) ...[
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        hint: Text(
                          'المرحلة',
                          style: TextStyle(
                            color: wc().withValues(alpha: 0.55),
                            fontSize: 14.5,
                          ),
                        ),
                        style: TextStyle(color: wc(), fontSize: 15),
                        dropdownColor: pal.card,
                        iconEnabledColor: wc(0.7),
                        initialValue: _grade,
                        decoration: decoDrop('المرحلة'),
                        items: _grades
                            .map(
                              (g) => DropdownMenuItem(value: g, child: Text(g)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _grade = v),
                        validator: (v) => v == null ? 'اختار المرحلة' : null,
                      ),
                      const SizedBox(height: 14),
                      if (regConfig.mode('phone') != 'hidden') ...[
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
                        decoration: deco(regConfig.mode('phone') == 'optional' ? 'رقم التليفون (اختياري)' : 'رقم التليفون'),
                        validator: (v) => _optPhone('phone', v),
                      ),
                      const SizedBox(height: 14),
                      ],
                      if (regConfig.mode('parentPhone') != 'hidden') ...[
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _parentPhone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
                        decoration: deco(regConfig.mode('parentPhone') == 'optional' ? 'رقم تليفون ولي الأمر (اختياري)' : 'رقم تليفون ولي الأمر'),
                        validator: (v) => _optPhone('parentPhone', v),
                      ),
                      const SizedBox(height: 14),
                      ],
                      if (regConfig.mode('governorate') != 'hidden') ...[
                      DropdownButtonFormField<String>(
                        hint: Text(
                          regConfig.mode('governorate') == 'optional' ? 'المحافظة (اختياري)' : 'المحافظة',
                          style: TextStyle(
                            color: wc().withValues(alpha: 0.55),
                            fontSize: 14.5,
                          ),
                        ),
                        style: TextStyle(color: wc(), fontSize: 15),
                        dropdownColor: pal.card,
                        iconEnabledColor: wc(0.7),
                        initialValue: _gov,
                        decoration: decoDrop(regConfig.mode('governorate') == 'optional' ? 'المحافظة (اختياري)' : 'المحافظة'),
                        items: _govs.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                        onChanged: (v) => setState(() => _gov = v),
                        validator: (v) => (v == null && regConfig.mode('governorate') != 'optional') ? 'اختار المحافظة' : null,
                      ),
                      const SizedBox(height: 14),
                      ],
                      if (regConfig.mode('school') != 'hidden')
                      TextFormField(
                        style: TextStyle(color: wc(), fontSize: 15),
                        cursorColor: accent,
                        controller: _school,
                        decoration: deco(regConfig.mode('school') == 'optional' ? 'اسم المدرسة (اختياري)' : 'اسم المدرسة'),
                        validator: (v) => ((v == null || v.trim().isEmpty) && regConfig.mode('school') != 'optional') ? 'اكتب اسم المدرسة' : null,
                      ),
                      for (final cf in regConfig.custom) ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          style: TextStyle(color: wc(), fontSize: 15),
                          cursorColor: accent,
                          key: ValueKey('custom_${cf['id']}'),
                          controller: _customCtl.putIfAbsent('${cf['id']}', () => TextEditingController()),
                          decoration: deco(cf['required'] == true ? '${cf['label']}' : '${cf['label']} (اختياري)'),
                          validator: (v) => (cf['required'] == true && (v == null || v.trim().isEmpty)) ? 'اكتب ${cf['label']}' : null,
                        ),
                      ],
                    ],
                    if (_register &&
                        (widget.role == UserRole.teacher ||
                            widget.role == UserRole.assistant)) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: wc().withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: wc(0.24)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.verified_user_rounded,
                              color: Colors.amber,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'حسابات المدرّسين والمساعدين بتتفعّل بعد موافقة الإدارة. هتسجّل بحساب أساسي دلوقتي، وأول ما الإدارة توافق على طلبك هتدخل بصلاحياتك كاملة.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: wc(0.7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_register) ...[
                      const SizedBox(height: 14),
                      InkWell(
                        onTap: () => setState(() => _consent = !_consent),
                        child: Row(
                          children: [
                            rememberCheck(
                              _consent,
                              (v) => setState(() => _consent = v),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'أوافق على الشروط والأحكام وسياسة الخصوصية ومعالجة بياناتي',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: wc(0.7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (!_register) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          rememberCheck(
                            _rememberMe,
                            (v) => setState(() => _rememberMe = v),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'تذكرني',
                            style: TextStyle(
                              color: wc(),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () async {
                              if (!CloudBackend.enabled) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'استعادة كلمة المرور محتاجة اتصال بالسيرفر',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final em = _normalizedEmail;
                              if (!RegExp(r'^[A-Za-z0-9._%+-]+@gmail[.]com$')
                                  .hasMatch(em)) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'اكتب بريدك الإلكتروني الأول',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final err = await CloudBackend.sendPasswordReset(
                                em,
                              );
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    err == null
                                        ? 'بعنّا لينك استعادة كلمة المرور على بريدك'
                                        : 'مش قادرين نبعت اللينك حاليًا',
                                  ),
                                ),
                              );
                            },
                            child: Text(
                              'هل نسيت كلمة المرور؟',
                              style: TextStyle(
                                color: wc(0.7),
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        gradient: const LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [Color(0xFFA855F7), Color(0xFF7C3AED)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accentDeep.withValues(alpha: 0.5),
                            blurRadius: 26,
                            spreadRadius: 1,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30),
                            ),
                          ),
                          onPressed: () async {
                            if (_busy || _loginAuthPending) return;
                            if (!(_form.currentState?.validate() ?? false))
                              return;
                            void snack(String m) =>
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(m),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                            if (_register && !_consent) {
                              snack(
                                'لازم توافق على الشروط وسياسة الخصوصية الأول',
                              );
                              return;
                            }
                            if (_register && isStudent && regConfig.mode('birthday') == 'required' && _birthday == null) {
                              snack('اختار تاريخ الميلاد');
                              return;
                            }
                            if (_register && widget.role == UserRole.admin) {
                              snack(
                                'إنشاء حساب مدير جديد بيتم بترقية من مدير موجود فقط',
                              );
                              return;
                            }
                            setState(() => _busy = true);
                            final loginOwner = LoginStageOwner();
                            final wasRegister = _register;
                            try {
                              if (!_register) loginOwner.mark('generation');
                              final email = _normalizedEmail;
                              // جيل دخول جديد يبدأ متزامنًا هنا: يغلق بوابة المرآة
                              // الخاصة فورًا ويلغي أي التزام من محاولة أقدم.
                              final loginGen = appState.beginLoginGeneration();
                              loginOwner.isCurrent = () => mounted && appState.loginGeneration == loginGen;
                              AuthSession? parentSignupSession;
                              final roleStr = appState.roleToString(
                                widget.role,
                              );
                              final isStaffRole =
                                  widget.role == UserRole.teacher ||
                                  widget.role == UserRole.assistant;
                              // التسجيل الذاتي لطالب/مدرّس/مساعد يحتاج موافقة المدير (طلبات الإضافة)؛ ولي الأمر يدخل مباشرة.
                              final needsApproval =
                                  widget.role == UserRole.student ||
                                  isStaffRole;
                              if (_register) {
                                if (appState.accounts.containsKey(email)) {
                                  snack(
                                    'البريد مسجل من هذا الجهاز بالفعل - جرّب تسجيل الدخول',
                                  );
                                  return;
                                }
                                final profile = <String, String>{
                                  'name': _name.text.trim(),
                                  'email': email,
                                  'role': isStaffRole ? 'student' : roleStr,
                                  if (isStaffRole) 'requestedRole': roleStr,
                                  if (isParent && _studentPhone.text.trim().isNotEmpty)
                                    'studentPhone': _studentPhone.text.trim(),
                                  if (_phone.text.trim().isNotEmpty)
                                    'phone': _phone.text.trim(),
                                  if (isStudent &&
                                      _parentPhone.text.trim().isNotEmpty)
                                    'parentPhone': _parentPhone.text.trim(),
                                  if (_school.text.trim().isNotEmpty)
                                    'school': _school.text.trim(),
                                  if (widget.role == UserRole.teacher &&
                                      _subject.text.trim().isNotEmpty)
                                    'subject': _subject.text.trim(),
                                  if (widget.role == UserRole.assistant)
                                    'teacherPhone': _teacherPhone.text.trim(),
                                  'fullName': _name.text.trim(),
                                  if (isStudent && _grade != null)
                                    'grade': _grade!,
                                  if (_gov != null) 'governorate': _gov!,
                                  if (_birthday != null)
                                    'birthday': _birthdayValue,
                                };
                                final extras = <String, String>{
                                  if (isStudent)
                                    for (final cf in regConfig.custom)
                                      if ((_customCtl['${cf['id']}']?.text.trim() ?? '').isNotEmpty)
                                        '${cf['label']}': _customCtl['${cf['id']}']!.text.trim(),
                                };
                                if (extras.isNotEmpty) profile['extras'] = jsonEncode(extras);
                                String? cloudErr = 'السحابة غير مفعّلة';
                                Map<String, dynamic>? doc;
                                var justCreated = false;
                                if (CloudBackend.enabled && isParent) {
                                  try{
                                    final result=await CloudBackend.registerParentRecoverable(_name.text.trim(),email,_pass.text,profile);
                                    parentSignupSession=AuthEpoch.capture();
                                    if(parentSignupSession==null||!parentSignupSession.valid||parentSignupSession.uid!=result.uid||CloudBackend.email!=email)return;
                                    doc=result.profile;justCreated=result.profileCreated;cloudErr=null;
                                  }on ParentSignupFailure catch(e){cloudErr=e.code;}
                                  catch(_){cloudErr='parent-profile-incomplete';}
                                } else if (CloudBackend.enabled) {
                                  cloudErr = await CloudBackend.register(
                                    _name.text.trim(),
                                    email,
                                    _pass.text,
                                    role: isStaffRole ? 'student' : roleStr,
                                    profile: profile,
                                    requestedRole: isStaffRole ? roleStr : null,
                                    pending: needsApproval,
                                  );
                                  if (cloudErr == 'email-already-in-use') {
                                    final reSignErr = await CloudBackend.signIn(
                                      email,
                                      _pass.text,
                                    );
                                    if (appState.loginGeneration != loginGen) return;
                                    if (reSignErr == null) {
                                      final reSession = AuthEpoch.capture();
                                      if (reSession == null || !reSession.valid ||
                                          appState.loginGeneration != loginGen) {
                                        return;
                                      }
                                      doc = await CloudBackend.myUserDoc();
                                      if (appState.loginGeneration != loginGen ||
                                          !reSession.valid) {
                                        return;
                                      }
                                      if (doc == null) {
                                        final healed = await CloudBackend.healUserDoc(
                                          _name.text.trim(), email, isStaffRole ? 'student' : roleStr,
                                          profile: profile,
                                          requestedRole: isStaffRole ? roleStr : null,
                                          pending: needsApproval,
                                        );
                                        if (appState.loginGeneration != loginGen || !reSession.valid) return;
                                        if (healed) {
                                          doc = await CloudBackend.myUserDoc();
                                          if (appState.loginGeneration != loginGen || !reSession.valid) return;
                                          if (doc != null) justCreated = true;
                                        }
                                        if (doc == null) {
                                          CloudBackend.lastError = 'missing-user-doc';
                                        }
                                      }
                                    } else {
                                      CloudBackend.lastError = reSignErr;
                                    }
                                    cloudErr = doc == null
                                        ? CloudBackend.lastError
                                        : null;
                                  } else if (cloudErr == null) {
                                    doc = await CloudBackend.myUserDoc();
                                    justCreated = true;
                                  }
                                }
                                if (CloudBackend.enabled && cloudErr != null) {
                                  CloudSync.lastSyncError = cloudErr;
                                  if (cloudErr == 'pending-approval') {
                                    await _showPendingReview();
                                  } else if (cloudErr == 'registration-rejected') {
                                    snack(
                                      'تم رفض طلب تسجيل الحساب ده - تواصل مع الإدارة',
                                    );
                                  } else if(isParent&&['wrong-password','invalid-credential','invalid-login-credentials','user-not-found'].contains(cloudErr)){
                                    snack('بيانات الدخول لم تتأكد. راجع البريد وكلمة السر، أو استخدم استعادة كلمة السر.');
                                  } else if(isParent&&cloudErr=='account-deleted'){
                                    snack('الحساب مؤرشف أو غير متاح. تواصل مع الإدارة؛ لن ننشئ حسابًا بديلًا بنفس البريد.');
                                  } else if(isParent&&cloudErr=='INVALID_PARENT_PROFILE'){
                                    snack('راجع الاسم والبريد ورقمك ورقم الطالب. كل رقم موبايل لازم 11 رقم يبدأ بـ 01.');
                                  } else if(isParent&&cloudErr=='AUTH_CHANGED'){
                                    snack('جلسة الدخول اتغيرت أثناء التسجيل. ارجع لبوابة حسابك وسجّل الدخول من جديد.');
                                  } else if(isParent&&['too-many-requests','user-disabled'].contains(cloudErr)){
                                    snack(cloudErr=='user-disabled'?'الحساب موقوف. تواصل مع الإدارة.':'محاولات الدخول كثيرة. انتظر قليلًا قبل المحاولة من جديد.');
                                  } else if(isParent&&cloudErr=='parent-profile-incomplete'){
                                    snack('لم يكتمل حفظ بيانات الحساب. أعد نفس التسجيل بنفس البريد وكلمة السر؛ لن ننشئ حسابًا مكررًا أو نغيّر حسابًا موجودًا.');
                                  } else if (cloudErr == 'missing-user-doc') {
                                    snack('الحساب موجود بس ملف بياناته ناقص — بنحاول نكمله');
                                  } else if (cloudErr == 'doc-write-failed') {
                                    snack('مقدرناش نحفظ بيانات الحساب، جرّب التسجيل تاني بعد شوية');
                                  } else if (['wrong-password','invalid-credential','invalid-login-credentials'].contains(cloudErr)) {
                                    snack('البريد ده مسجل قبل كده، جرّب تسجيل الدخول أو استعادة كلمة المرور');
                                  } else {
                                    snack(
                                      'حصلت مشكلة ومقدرناش نكمّل التسجيل. اتأكد من النت وجرّب تاني بعد شوية، ولو اتكررت كلّم الإدارة.',
                                    );
                                  }
                                  return;
                                }
                                // حساب جديد يحتاج موافقة: سجّل الطلب للمدير واخرج بدون دخول.
                                if (justCreated && needsApproval && doc != null) {
                                  final reqData = <String, dynamic>{
                                    'name': _name.text.trim(),
                                    'email': email,
                                    'requestedRole': roleStr,
                                    'createdAt': DateTime.now().toIso8601String(),
                                  };
                                  profile.forEach((k, v) {
                                    if (k != 'role' && k != 'requestedRole' && k != 'extras') {
                                      reqData[k] = v;
                                    }
                                  });
                                  if ((profile['extras'] ?? '').isNotEmpty) {
                                    reqData['extras'] = jsonDecode(profile['extras']!);
                                  }
                                  await CloudBackend.createRegistrationRequest(reqData);
                                  await CloudBackend.signOut();
                                  await _showPendingReview();
                                  return;
                                }
                                if (CloudBackend.enabled && doc != null) {
                                  final stNow = '${doc['status'] ?? 'active'}';
                                  if (stNow == 'pending' || stNow == 'rejected') {
                                    await CloudBackend.signOut();
                                    if (stNow == 'pending') {
                                      await _showPendingReview();
                                    } else {
                                      snack(
                                          'تم رفض طلب تسجيل الحساب ده - تواصل مع الإدارة');
                                    }
                                    return;
                                  }
                                }
                                if (doc != null &&
                                    !roleMatchesDoor(widget.role, '${doc['role'] ?? ''}', '${doc['requestedRole'] ?? ''}')) {
                                  await CloudBackend.signOut();
                                  snack('البريد ده متسجل بنوع حساب تاني. ادخل من بوابته.');
                                  return;
                                }
                                if (doc != null) {
                                  _applyCloudProfile(email, doc);
                                } else if (isStudent) {
                                  appState.registerStudent(
                                    _name.text.trim(),
                                    profile,
                                  );
                                } else {
                                  appState.applySignedInProfile(
                                    email,
                                    profile,
                                    role: isStaffRole
                                        ? UserRole.student
                                        : widget.role,
                                    name: _name.text.trim(),
                                    unlocks: const [],
                                  );
                                }
                                if(isParent&&justCreated&&doc!=null){
                                  try{
                                    final result=await ParentLinkTransport.call('parent/link/request',{},session:parentSignupSession);
                                    if(result['status']!='pending_review')throw StateError('UNCONFIRMED');
                                    if(parentSignupSession?.valid!=true)return;
                                    snack('حسابك اتسجّل، وطلب الربط ينتظر موافقة المدير.');
                                  }catch(_){
                                    if(parentSignupSession?.valid!=true)return;
                                    snack('حسابك اتسجّل، لكن إرسال طلب الربط لم يكتمل. أعد إرساله من صفحة متابعة ابني.');
                                  }
                                }
                                appState.setLocalPassword(email, _pass.text);
                                appState.setBiometricEmail(email);
                                if (isStaffRole)
                                  snack(
                                    'تم إنشاء حسابك. طلب دور $_roleName اتسجّل - الإدارة هتفعّله بعد المراجعة.',
                                  );
                              } else {
                                var ok = false;
                                if (CloudBackend.enabled) {
                                  // مصادقة أولًا، ثم التقاط الجلسة قبل انتظار قراءة
                                  // الملف: لا نتيجة قديمة تُطبَّق على جيل جديد.
                                  _loginAuthPending = true;
                                  final signErr = await loginOwner.wait('auth', () =>
                                    CloudBackend.signIn(email, _pass.text).whenComplete(() {
                                      _loginAuthPending = false;
                                      if (mounted) setState(() {});
                                    }));
                                  if (appState.loginGeneration != loginGen) throw LoginStageFailure(loginOwner.stage, 'owner-expired');
                                  Map<String, dynamic>? doc;
                                  if (signErr == null) {
                                    final session = AuthEpoch.capture();
                                    if (session == null || !session.valid ||
                                        appState.loginGeneration != loginGen) {
                                      throw LoginStageFailure(loginOwner.stage, 'owner-expired');
                                    }
                                    var profileViaRest = false;
                                    try {
                                      doc = await loginOwner.wait('profile-read', CloudBackend.myUserDoc);
                                    } catch (e) {
                                      // الأهلية منوطة بانقطاع النقل فقط:
                                      // لا بديل بعد منع مؤكد أو خطأ مصادقة
                                      // أو نوع أو انتهاء ملكية، ولا بديل
                                      // بلا علم البناء.
                                      final transport = e is LoginStageFailure
                                          ? e.code == 'timeout'
                                          : e is TimeoutException ||
                                              (e is FirebaseException &&
                                                  profileRestTransportCodes
                                                      .contains(e.code));
                                      if (!_profileBootstrapRest ||
                                          !transport ||
                                          !loginOwner.isCurrent() ||
                                          appState.loginGeneration != loginGen ||
                                          !session.valid) {
                                        rethrow;
                                      }
                                      final rest = await loginOwner.wait(
                                          'profile-read',
                                          () => _readProfileByRest(session, loginGen));
                                      final decision = resolveProfileFallback(rest);
                                      if (decision.useOriginalError) rethrow;
                                      if (decision.throwCode != null) {
                                        // منع مؤكد من السيرفر: نفس كود مسار SDK.
                                        throw LoginStageFailure(
                                            'profile-read', decision.throwCode!);
                                      }
                                      if (decision.confirmedMissing) {
                                        doc = null;
                                      } else {
                                        doc = decision.doc;
                                        profileViaRest = true;
                                      }
                                    }
                                    if (appState.loginGeneration != loginGen ||
                                        !session.valid) {
                                      throw LoginStageFailure(loginOwner.stage, 'owner-expired');
                                    }
                                    // بوابة الحساب: نفس تسلسل السياسة القائم
                                    // (غائب بلا خروج، أرشفة، ثم حالة)، معزولًا
                                    // في gateProfileDoc ليُختبر بصفاء.
                                    final gate = gateProfileDoc(doc);
                                    if (gate.lastError != null) {
                                      if (gate.lastError != 'missing-user-doc') {
                                        await CloudBackend.signOut();
                                      }
                                      CloudBackend.lastError = gate.lastError!;
                                    }
                                    doc = gate.doc;
                                    // مستند ناقص بعد إعادة الدخول (من غير دور أو
                                    // اسم) — غالبًا قراءة كاش بعد الخروج — يتقرأ
                                    // من السيرفر مباشرة قبل أي تطبيق، عشان الدور
                                    // ما يهبطش لـstudent والاسم ما يفضاش.
                                    if (doc != null &&
                                        ('${doc['role'] ?? ''}'.trim().isEmpty ||
                                            '${doc['name'] ?? ''}'.trim().isEmpty)) {
                                      try {
                                        final fresh = await CloudBackend.myUserDocFromServer();
                                        if (fresh.reachable &&
                                            fresh.exists &&
                                            fresh.doc != null) {
                                          doc = fresh.doc;
                                          appState.profileApplyDiag = 'refetched-from-server';
                                        } else {
                                          appState.profileApplyDiag = fresh.reachable
                                              ? 'server-doc-missing'
                                              : 'server-unreachable-partial-doc';
                                        }
                                      } catch (_) {
                                        appState.profileApplyDiag = 'refetch-failed';
                                      }
                                      if (appState.loginGeneration != loginGen) return;
                                    }
                                    // أهلية الدور الإداري تُثبت من السيرفر مباشرة:
                                    // الانقطاع يُبقي الجلسة ولا يمنح امتيازًا من الكاش،
                                    // والغياب المؤكد/الحالات تتبع السياسة القائمة نفسها.
                                    if (doc != null &&
                                        ['admin', 'teacher', 'assistant']
                                            .contains('${doc['role'] ?? ''}')) {
                                      // مرحلة التحقق الإداري تبقى مستقلة:
                                      // بعد دخول عبر بديل REST تُعاد قراءة
                                      // المستند الذاتي قراءة خادم جديدة عبر
                                      // REST (لا تُعاد استخدام قراءة الملف)،
                                      // وإلا يبقى مسار SDK كما هو.
                                      final srv = profileViaRest
                                          ? asServerDocResult(await loginOwner.wait('staff-server-read',
                                              () => _readProfileByRest(session, loginGen)))
                                          : await loginOwner.wait('staff-server-read', CloudBackend.myUserDocFromServer);
                                      if (appState.loginGeneration != loginGen ||
                                          !session.valid) {
                                        return;
                                      }
                                      if (!srv.reachable) {
                                        // الصفحة العامة أولًا والجلسة محفوظة:
                                        // لا عودة لشاشة الدخول؛ loginLoad يعيد
                                        // التحقق بإيصال صارم وتظهر حالة طرفية
                                        // بإعادة محاولة مملوكة. لا امتياز من كاش.
                                        appState.setPrivateMirrorError(
                                            'تعذر تأكيد صلاحيات الحساب من السيرفر. سيُعاد التحقق تلقائيًا.');
                                      } else if (!srv.exists) {
                                        await CloudBackend.signOut();
                                        snack(
                                          'الحساب غير متاح على السيرفر. تواصل مع الإدارة.',
                                        );
                                        return;
                                      } else {
                                        doc = srv.doc;
                                      }
                                      // نفس بوابة الحساب على مستند الخادم:
                                      // لا missing-user-doc هنا (كما كان).
                                      final gate2 = gateProfileDoc(doc);
                                      if (gate2.lastError != null &&
                                          gate2.lastError != 'missing-user-doc') {
                                        await CloudBackend.signOut();
                                        CloudBackend.lastError = gate2.lastError!;
                                      }
                                      doc = gate2.doc;
                                    }
                                  } else {
                                    CloudBackend.lastError = signErr;
                                  }
                                  if (doc != null &&
                                      !roleMatchesDoor(
                                        widget.role,
                                        '${doc['role'] ?? ''}',
                                        '${doc['requestedRole'] ?? ''}',
                                      )) {
                                    await CloudBackend.signOut();
                                    snack(
                                      'الحساب ده مش $_roleName. ادخل من بوابة نوع حسابك.',
                                    );
                                    return;
                                  }
                                  if (doc != null) {
                                    loginOwner.mark('profile-apply');
                                    _applyCloudProfile(email, doc);
                                    loginOwner.mark('local-password');
                                    appState.setLocalPassword(
                                      email,
                                      _pass.text,
                                    );
                                    ok = true;
                                  } else {
                                    final err = CloudBackend.lastError;
                                    if (err == 'pending-approval') {
                                      await _showPendingReview();
                                      return;
                                    }
                                    if (err == 'registration-rejected') {
                                      snack(
                                        'تم رفض طلب تسجيل الحساب ده - تواصل مع الإدارة',
                                      );
                                      return;
                                    }
                                    if (err == 'network-request-failed' ||
                                        err == 'unavailable' ||
                                        err == 'internal-error') {
                                      ok = appState.authenticateLocal(
                                        email,
                                        _pass.text,
                                      );
                                      if (!ok) {
                                        snack(
                                          'السيرفر مش متاح دلوقتي والحساب ده مش محفوظ على الجهاز ده',
                                        );
                                        return;
                                      }
                                    } else if (err != null &&
                                        classifyServiceFailure(err,
                                                deviceOnline: isOnlineNow()) !=
                                            ServiceFailureKind.other) {
                                      // مش «البريد أو كلمة المرور غلط»: الشبكة
                                      // أو الكوتة هي اللي فشلت، والجلسة ممكن تكون
                                      // قايمة. رسالة حقيقية ثابتة + إعادة محاولة.
                                      setState(() => _postAuthFail = err);
                                      return;
                                    } else {
                                      snack('البريد أو كلمة المرور غير صحيحين');
                                      return;
                                    }
                                  }
                                } else {
                                  ok = appState.authenticateLocal(
                                    email,
                                    _pass.text,
                                  );
                                  if (!ok) {
                                    snack('البريد أو كلمة المرور غير صحيحين');
                                    return;
                                  }
                                }
                                appState.setBiometricEmail(email);
                                if (CloudBackend.enabled) {
                                  CredVault.remember(email, _pass.text);
                                  if (appState.biometricEnabled) unawaited(CredVault.save(email, _pass.text));
                                }
                              }
                              if (appState.loginGeneration != loginGen) return;
                              if (parentSignupSession != null &&
                                  !parentSignupSession.valid) {
                                return;
                              }
                              if (!_register) loginOwner.mark('remember');
                              appState.setRememberedEmail(
                                  (!_register && _rememberMe) ? email : '');
                              unawaited(
                                RememberedSession.set(_rememberMe)
                                    .catchError((_) {}),
                              );
                              if (!mounted) return;
                              // الانتقال للصفحة الرئيسية أولًا بلا انتظار: تحميل
                              // البيانات الخاصة يعمل في الخلفية بإيصال مرتبط
                              // بالجلسة والجيل والنطاق، ولا يُلتزم ولا يفتح
                              // البوابة إلا بعد نجاح كامل مُعاد التحقق منه.
                              if (!_register) loginOwner.mark('background-load');
                              final session = AuthEpoch.capture();
                              if (CloudBackend.signedIn && session != null) {
                                unawaited(CloudSync.loginLoad(
                                  session: session,
                                  generation: loginGen,
                                  scopeSignature:
                                      appState.loginScopeSignature(),
                                ).then((r) {
                                  if (appState.loginGeneration != loginGen) {
                                    return;
                                  }
                                  if (r.status == LoginLoadStatus.success ||
                                      r.status == LoginLoadStatus.cancelled) {
                                    return;
                                  }
                                  appState.setPrivateMirrorError(
                                      'تعذر إكمال تحميل بعض البيانات (${r.status.name}: ${r.failureKeys.join(",")}${r.failureKeys.contains('directory') && CloudSync.lastDirErr.isNotEmpty ? ' / ${CloudSync.lastDirErr}' : ''}). اضغط إعادة المحاولة.');
                                }, onError: (e) {
                                  if (appState.loginGeneration == loginGen) {
                                    appState.setPrivateMirrorError(
                                        'تعذر إكمال تحميل بعض البيانات (error: ${e.runtimeType}). اضغط إعادة المحاولة.');
                                  }
                                }));
                              } else if (!CloudBackend.signedIn) {
                                // دخول محلي دون اتصال: يفتح العرض المحلي لغير
                                // الإداريين فقط (لا امتياز إداري من كاش محلي).
                                if (!appState.openPrivateMirrorOfflineLocal()) {
                                  CloudSync.lastSyncError =
                                      'صلاحيات الإدارة تحتاج اتصالًا بالسيرفر لتأكيدها.';
                                } else {
                                  // فتح محلي من غير نت: نرجّع امتحانات الطالب المحفوظة (بلا مفاتيح إجابات)
                                  // عشان قائمة الامتحانات تبقى فيها حاجة بدل ما تكون فاضية.
                                  unawaited(ExamOfflineCache.load(CloudBackend.uid).then((cached) {
                                    if (cached == null || cached.isEmpty) return;
                                    appState.displayConfirmedConfig(() {
                                      appState.applyCloudSnapshot({'scheduled_works': cached});
                                    });
                                  }));
                                }
                              }
                              if (!_register) loginOwner.mark('offers');
                              LoginOffers.schedule(
                                biometric: true,
                                passkey: CloudBackend.signedIn,
                                generation: loginGen,
                                session: session,
                              );
                              if (!_register) loginOwner.mark('navigation');
                              Navigator.of(context).pushAndRemoveUntil(
                                MaterialPageRoute(
                                  builder: (_) => const ShellScreen(),
                                ),
                                (_) => false,
                              );
                            } catch (error) {
                              if (wasRegister) rethrow;
                              if (Uri.base.queryParameters['debug'] == '1') {
                                final dbgKind = error is FirebaseException
                                    ? 'firebase'
                                    : error is TypeError
                                        ? 'type'
                                        : error is StateError ? 'state' : 'other';
                                final dbgCode = LoginStageOwner.safeCode(
                                    error is LoginStageFailure
                                        ? error.code
                                        : error is FirebaseException ? error.code : null);
                                debugPrint(
                                    'LOGIN_CATCH mounted=$mounted current=${loginOwner.isCurrent()} signedIn=${CloudBackend.signedIn} stage=${error is LoginStageFailure ? error.stage : loginOwner.stage} code=$dbgCode kind=$dbgKind type=${error.runtimeType}');
                              }
                              if (!mounted || !loginOwner.isCurrent()) return;
                              // دخول Firebase نجح لكن اللي بعده فشل: بنسيب
                              // رسالة ثابتة على الشاشة، مش سناك بس.
                              if (CloudBackend.signedIn) {
                                setState(() => _postAuthFail = error);
                              }
                              final stage = error is LoginStageFailure ? error.stage : loginOwner.stage;
                              final code = LoginStageOwner.safeCode(error is LoginStageFailure
                                  ? error.code : error is FirebaseException ? error.code : null);
                              if (const bool.fromEnvironment('LOGIN_READ_DIAGNOSTIC')) {
                                final kind = error is FirebaseException ? 'firebase'
                                    : error is TypeError ? 'type' : error is StateError ? 'state' : 'other';
                                debugPrint('LOGIN_READ $stage/$code/$kind');
                              }
                              snack(_loginAuthPending
                                  ? 'انتهت مهلة تأكيد الدخول. الطلب السابق لسه بيكمل؛ لم نكرر المحاولة. [$stage/$code]'
                                  : code == 'timeout' || code == 'deadline-exceeded'
                                      ? 'السيرفر مش بيرد. حاول تاني بعد شوية. [$stage/$code]'
                                      : 'تعذر إكمال الدخول. لم يتم تجاوز التحقق من صلاحيات الحساب. [$stage/$code]');
                            } finally {
                              loginOwner.close();
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                          child: Text(
                            _loginAuthPending && !_busy ? 'طلب الدخول السابق قيد الانتظار' : _register ? 'إنشاء الحساب' : 'تسجيل الدخول',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),

                    LoginWaitNote(busy: _busy || _bioBusy),

                    if (_postAuthFail != null) _postAuthCard(),

                    if (!_register &&
                        (appState.biometricEnabled ||
                            _bioSupported ||
                            Passkey.supported ||
                            widget.forceBio)) ...[
                      const SizedBox(height: 22),
                      Center(
                        child: Column(
                          children: [
                            InkWell(
                              onTap: _bioBusy ? null : _loginWithBiometric,
                              borderRadius: BorderRadius.circular(40),
                              child: Container(
                                width: 62,
                                height: 62,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: wc().withValues(alpha: 0.10),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.6),
                                    width: 2,
                                  ),
                                ),
                                child: _bioBusy
                                    ? Padding(
                                        padding: EdgeInsets.all(18),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: wc(),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.fingerprint_rounded,
                                        size: 32,
                                        color: accent,
                                      ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'الدخول بالبصمة',
                              style: TextStyle(
                                fontSize: 12,
                                color: wc(0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                            ],
                          ),
                        ),
                      ),
                          ),
                        ),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: wc().withValues(alpha: 0.65),
                                width: 3,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accentDeep.withValues(alpha: 0.55),
                                  blurRadius: 34,
                                  spreadRadius: 3,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: const PlatformLogo(size: 130),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (widget.role != UserRole.admin) Center(
                      child: GestureDetector(
                        onTap: () => setState(() => _register = !_register),
                        child: RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: _register
                                    ? 'عندك حساب؟ '
                                    : 'لست عضوًا بعد؟ ',
                                style: TextStyle(
                                  color: wc(0.7),
                                  fontSize: 14,
                                ),
                              ),
                              TextSpan(
                                text: _register ? 'تسجيل الدخول' : 'إنشاء حساب',
                                style: const TextStyle(
                                  color: accent,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  decoration: TextDecoration.underline,
                                  decorationColor: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
              );
            },
          ),
        ),
        ],
        ),
      ),
    );
  }

  Widget _menuItem(
    BuildContext context,
    int i,
    IconData icon,
    String title,
    Widget? page, {
    VoidCallback? onCustomTap,
  }) {
    final (n1, n2) = kMenuPalette[i % kMenuPalette.length];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: pal.card.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFA855F7).withValues(alpha: 0.16), width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onCustomTap ?? () {
          Navigator.pop(context);
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => page!));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            kMenuTile(n1, n2, icon, size: 36, iconSize: 19),
            const SizedBox(width: 12),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: wc().withValues(alpha: 0.92), fontWeight: FontWeight.w700, fontSize: 13.5))),
          ]),
        ),
      ),
    );
  }
}

List<String> get kGradeOptions => _LoginScreenState._grades;
List<String> get kGovOptions => _LoginScreenState._govs;
