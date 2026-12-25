import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import 'code_runner.dart';

/// نسخة الويب: الـcontext بيتبعت من شاشة المحرر زي نسخة الموبايل، وهنا مش
/// محتاجينه — الويب بيشغّل الكود في Worker/iframe مش في WebView، فمفيش Overlay.
Future<CodeRunResult> runCode(
  String language,
  String code, {
  BuildContext? context,
}) async {
  if (language == 'Python') return _runPython(code);
  if (language == 'Dart') {
    return const CodeRunResult(
      supported: true,
      ok: false,
      output: 'تشغيل Dart مش متاح دلوقتي: خدمة الترجمة اللي كنا بنستخدمها (DartPad) اتقفلت. '
          'اختار JavaScript أو Python أو C++ — دول شغالين.',
    );
  }
  if (language == 'C++') return _runCpp(code);
  if (language != 'JS') {
    return CodeRunResult(
      supported: false,
      ok: false,
      output:
          'التشغيل المحلي متاح لجافاسكريبت وبايثون وDart وC++ فقط حاليًا؛ $language يحتاج محركًا خارجيًا لم يُربط بعد.',
    );
  }
  return _runJs(code);
}

// ─── جافاسكريبت: Web Worker معزول في المتصفح — بلا خادم وبلا تكلفة ───
Future<CodeRunResult> _runJs(String code) async {
  const workerSrc = r'''
self.onmessage = (e) => {
  const lines = [];
  const push = (kind, args) => lines.push(kind + args.map(a => { try { return typeof a === 'object' ? JSON.stringify(a) : String(a); } catch (_) { return String(a); } }).join(' '));
  console.log = (...a) => push('', a);
  console.error = (...a) => push('خطأ: ', a);
  console.warn = (...a) => push('تنبيه: ', a);
  try {
    const result = new Function(e.data)();
    if (result !== undefined) lines.push('الناتج: ' + (typeof result === 'object' ? JSON.stringify(result) : String(result)));
    self.postMessage({ ok: true, out: lines.join('\n') });
  } catch (err) {
    self.postMessage({ ok: false, out: lines.join('\n'), error: String(err) });
  }
};
''';
  web.Worker? worker;
  String? url;
  try {
    final blob = web.Blob(
      [workerSrc.toJS].toJS,
      web.BlobPropertyBag(type: 'text/javascript'),
    );
    url = web.URL.createObjectURL(blob);
    worker = web.Worker(url.toJS);
    final done = Completer<CodeRunResult>();
    Timer? timer;
    worker.onmessage = (web.MessageEvent e) {
      final data = (e.data as JSObject).dartify() as Map;
      final ok = data['ok'] == true;
      var out = (data['out'] as String?) ?? '';
      if (!ok)
        out =
            (out.isEmpty ? '' : '$out\n') +
            'خطأ أثناء التشغيل: ${data['error']}';
      if (out.isEmpty) out = '(اتنفذ من غير أي إخراج)';
      if (!done.isCompleted)
        done.complete(CodeRunResult(supported: true, ok: ok, output: out));
    }.toJS;
    worker.onerror = (web.Event e) {
      if (!done.isCompleted)
        done.complete(
          const CodeRunResult(
            supported: true,
            ok: false,
            output: 'فشل تشغيل الكود داخل الـ Worker.',
          ),
        );
    }.toJS;
    worker.postMessage(code.toJS);
    timer = Timer(const Duration(seconds: 5), () {
      if (!done.isCompleted)
        done.complete(
          const CodeRunResult(
            supported: true,
            ok: false,
            output: 'انتهت مهلة التشغيل (5 ثواني) — تم إيقاف الكود.',
          ),
        );
    });
    final result = await done.future;
    timer.cancel();
    return result;
  } catch (e) {
    return CodeRunResult(
      supported: true,
      ok: false,
      output: 'تعذر بدء التشغيل المحلي: $e',
    );
  } finally {
    worker?.terminate();
    if (url != null) web.URL.revokeObjectURL(url);
  }
}

// ─── بايثون: مترجم CPython حقيقي (Pyodide/WASM) داخل Web Worker في المتصفح — بلا خادم وبلا تكلفة ───
web.Worker? _pyWorker;
String? _pyWorkerUrl;
Completer<CodeRunResult>? _pyRun;
Timer? _pyBootTimer;
Timer? _pyRunTimer;

const _pyVersion = '314.0.6';
const _pyBases = <String>[
  'https://cdn.jsdelivr.net/pyodide/v$_pyVersion/full',
  'https://unpkg.com/pyodide@0.26.4/full',
];
String _pyBase = _pyBases.first;
String? _pyLoader;
// مهلتين منفصلتين: تحميل المحرك (pyodide.js + wasm + stdlib) غير تشغيل كود المستخدم.
// العدّاد القديم كان بيبدأ قبل التحميل، فنت بطيء كان بياكل المهلة قبل ما الكود يبدأ.
const _pyBootTimeout = Duration(seconds: 120);
const _pyRunTimeout = Duration(seconds: 60);

const _pyRunnerSrc = r"""
let pyodideP = null;
self.onmessage = async (e) => {
  const code = e.data;
  const lines = [];
  try {
    if (!pyodideP) {
      pyodideP = globalThis.loadPyodide({ indexURL: '__PY_BASE__/' });
    }
    const pyodide = await pyodideP;
    // المحرك جهز: بلّغ الأب عشان عدّاد التشغيل يبدأ من هنا مش من أول التحميل.
    if (!self.__smReady) { self.__smReady = true; self.postMessage({ ready: true }); }
    pyodide.setStdout({ batched: (s) => lines.push(s) });
    pyodide.setStderr({ batched: (s) => lines.push('stderr: ' + s) });
    await pyodide.loadPackagesFromImports(code);
    await pyodide.runPythonAsync(code);
    self.postMessage({ ok: true, out: lines.join('\n') });
  } catch (err) {
    self.postMessage({ ok: false, out: lines.join('\n'), error: String(err) });
  }
};
""";

Future<CodeRunResult> _runPython(String code) async {
  try {
    _pyLoader ??= await _loadPyodideLoader();
    if (_pyLoader == null || _pyLoader!.length < 1000) {
      return const CodeRunResult(
        supported: true,
        ok: false,
        output: 'محرك بايثون مش راضي يتحمّل من الشبكة — اتأكد من النت وحاول تاني.',
      );
    }
    if (_pyWorker == null) {
      final src = '$_pyLoader\n${_pyRunnerSrc.replaceAll('__PY_BASE__', _pyBase)}';
      final blob = web.Blob(
        [src.toJS].toJS,
        web.BlobPropertyBag(type: 'text/javascript'),
      );
      _pyWorkerUrl = web.URL.createObjectURL(blob);
      _pyWorker = web.Worker(
        _pyWorkerUrl!.toJS,
        web.WorkerOptions(type: 'module'),
      );
      _pyWorker!.onmessage = (web.MessageEvent e) {
        final data = (e.data as JSObject).dartify() as Map;
        if (data['ready'] == true) {
          // المحرك جهز: نلغي عدّاد التحميل ونبدأ عدّاد التشغيل.
          _pyBootTimer?.cancel();
          _pyBootTimer = null;
          _pyRunTimer?.cancel();
          _pyRunTimer = Timer(_pyRunTimeout, () {
            final p = _pyRun;
            if (p != null && !p.isCompleted) {
              p.complete(
                const CodeRunResult(
                  supported: true,
                  ok: false,
                  output: 'انتهت مهلة التشغيل (60 ثانية) — تم إيقاف مترجم بايثون وإعادة تجهيزه.',
                ),
              );
              _resetPythonWorker();
            }
          });
          return;
        }
        final ok = data['ok'] == true;
        var out = (data['out'] as String?) ?? '';
        if (!ok)
          out =
              (out.isEmpty ? '' : '$out\n') +
              'خطأ أثناء التشغيل: ${data['error']}';
        if (out.isEmpty) out = '(اتنفذ من غير أي إخراج)';
        final pending = _pyRun;
        if (pending != null && !pending.isCompleted)
          pending.complete(CodeRunResult(supported: true, ok: ok, output: out));
      }.toJS;
      _pyWorker!.onerror = (web.Event e) {
        final pending = _pyRun;
        if (pending != null && !pending.isCompleted)
          pending.complete(
            const CodeRunResult(
              supported: true,
              ok: false,
              output: 'فشل تشغيل مترجم بايثون داخل الـ Worker.',
            ),
          );
        // فشل واحد ما يقفلش بايثون للجلسة كلها: نقتل الـWorker عشان المحاولة الجاية تبدأ نضيفة.
        _resetPythonWorker();
      }.toJS;
    }
    final run = Completer<CodeRunResult>();
    _pyRun = run;
    _pyBootTimer?.cancel();
    _pyBootTimer = Timer(_pyBootTimeout, () {
      if (!run.isCompleted) {
        run.complete(
          const CodeRunResult(
            supported: true,
            ok: false,
            output: 'محرك بايثون مش راضي يتحمّل — اتأكد من النت وحاول تاني.',
          ),
        );
        _resetPythonWorker();
      }
    });
    _pyWorker!.postMessage(code.toJS);
    final result = await run.future;
    _pyBootTimer?.cancel();
    _pyBootTimer = null;
    _pyRunTimer?.cancel();
    _pyRunTimer = null;
    return result;
  } catch (_) {
    _resetPythonWorker();
    return const CodeRunResult(
      supported: true,
      ok: false,
      output: 'محرك بايثون مش راضي يتحمّل من الشبكة — اتأكد من النت وحاول تاني.',
    );
  }
}

/// بيجرّب مصادر الـCDN بالترتيب لحد ما واحد يرجع pyodide.js سليم.
Future<String?> _loadPyodideLoader() async {
  for (final base in _pyBases) {
    try {
      final r = await http
          .get(Uri.parse('$base/pyodide.js'))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 200 && r.body.length > 1000) {
        _pyBase = base;
        return r.body;
      }
    } catch (_) {}
  }
  return null;
}

void _resetPythonWorker() {
  _pyWorker?.terminate();
  _pyWorker = null;
  if (_pyWorkerUrl != null) {
    web.URL.revokeObjectURL(_pyWorkerUrl!);
    _pyWorkerUrl = null;
  }
  // نمسح الـloader عشان المحاولة الجاية تنزّل الملف تاني من أول مصدر شغال.
  _pyLoader = null;
  _pyBootTimer?.cancel();
  _pyBootTimer = null;
  _pyRunTimer?.cancel();
  _pyRunTimer = null;
}

// ─── Dart: ترجمة على خدمة dart-services العامة المجانية (نفس محرك DartPad) ───
// ─── ثم تنفيذ معزول داخل iframe بـ sandbox في صفحة code_runner/dart_runner.html ───
// compileNewDDC هو المسار الحي: dart-services رحّل الـ artifacts لصيغة DDC الجديدة
// (dartDevEmbedder) وcompileDDC القديم بقى ناتجه غير قابل للتشغيل عليها.
const _dartCompileUrl = 'https://stable.api.dartpad.dev/api/v3/compileNewDDC';

web.HTMLIFrameElement? _dartFrame;
Completer<void>? _dartReady;
Completer<void>? _dartDone;
List<String> _dartOut = [];
List<String> _dartErr = [];
bool _dartListenerAttached = false;
bool _dartRunning = false;

void _attachDartListener() {
  if (_dartListenerAttached) return;
  _dartListenerAttached = true;
  web.window.addEventListener(
    'message',
    (web.MessageEvent e) {
      final data = (e.data as JSObject?)?.dartify();
      if (data is! Map || data['sender'] != 'dartRunner') return;
      final type = '${data['type'] ?? ''}';
      final message = '${data['message'] ?? ''}';
      switch (type) {
        case 'ready':
          if (_dartReady != null && !_dartReady!.isCompleted)
            _dartReady!.complete();
        case 'running':
          _dartRunning = true;
        case 'stdout':
          _dartOut.add(message);
        case 'jserr':
        case 'stderr':
          _dartErr.add(message);
        case 'done':
          if (_dartDone != null && !_dartDone!.isCompleted)
            _dartDone!.complete();
      }
    }.toJS,
  );
}

Future<void> _resetDartFrame() {
  _dartReady = Completer<void>();
  _dartFrame?.remove();
  final frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
  // أصل معزول تمامًا: مفيش وصول لحالة التطبيق أو بياناته.
  frame.setAttribute('sandbox', 'allow-scripts');
  frame.style
    ..width = '0'
    ..height = '0'
    ..border = '0'
    ..position = 'absolute'
    ..visibility = 'hidden';
  frame.src = 'code_runner/dart_runner.html';
  web.document.body?.appendChild(frame);
  _dartFrame = frame;
  return _dartReady!.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () {},
  );
}

Future<CodeRunResult> _runDart(String code) async {
  // ١) ترجمة الكود لجافاسكريبت على خدمة dart-services العامة (بلا مفتاح وبلا حساب).
  http.Response resp;
  try {
    resp = await http
        .post(
          Uri.parse(_dartCompileUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'source': code}),
        )
        .timeout(const Duration(seconds: 45));
  } catch (_) {
    return const CodeRunResult(
      supported: true,
      ok: false,
      output: 'تعذر الوصول لخدمة ترجمة Dart — اتأكد من النت وحاول تاني.',
    );
  }
  if (resp.statusCode != 200) {
    final msg = dartCompileErrorMessage(resp.body);
    return CodeRunResult(
      supported: true,
      ok: false,
      output:
          'خطأ في الترجمة (compile):\n${msg.isEmpty ? 'راجع الكود وحاول تاني.' : msg}',
    );
  }
  final compiled = (jsonDecode(resp.body) as Map)['result'];
  if (compiled is! String || compiled.isEmpty) {
    return const CodeRunResult(
      supported: true,
      ok: false,
      output: 'رجّع خادم الترجمة نتيجة فارغة — حاول تاني.',
    );
  }
  // ٢) تنفيذ الناتج داخل iframe معزول (sandbox) بعيد عن حالة التطبيق.
  try {
    _attachDartListener();
    await _resetDartFrame();
    if (_dartFrame == null) {
      return const CodeRunResult(
        supported: true,
        ok: false,
        output: 'تعذر تجهيز بيئة تشغيل Dart داخل المتصفح.',
      );
    }
    _dartOut = [];
    _dartErr = [];
    _dartRunning = false;
    _dartDone = Completer<void>();
    _dartFrame!.contentWindowCrossOrigin?.postMessage(
      {'command': 'execute', 'js': compiled}.jsify(),
      '*'.toJS,
    );
    // مهلتين: تحميل مكتبة الـ SDK (~17MB أول مرة) ليها مهلة أطول، وبعد ما يبدأ
    // التنفيذ فعليًا (رسالة running) مهلة التشغيل 25 ثانية ضد الحلقات اللانهائية.
    var waitedMs = 0;
    while (!(_dartDone?.isCompleted ?? true)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      waitedMs += 200;
      final limitMs = _dartRunning ? 25000 : 90000;
      if (waitedMs >= limitMs) {
        _dartErr.add(
          _dartRunning ? 'انتهت مهلة التشغيل (25 ثانية) — تم إيقاف الكود.' : 'انتهت مهلة تحميل بيئة Dart (90 ثانية) — اتأكد من النت وحاول تاني.',
        );
        break;
      }
    }
    // مهلة قصيرة تسمح بطباعات متأخرة (Futures/Timer) بعد نهاية main.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final out = _dartOut.join('\n').trim();
    final err = _dartErr.where((e) => e.trim().isNotEmpty).join('\n').trim();
    if (out.isEmpty && err.isEmpty)
      return const CodeRunResult(
        supported: true,
        ok: true,
        output: '(اتنفذ من غير أي إخراج)',
      );
    final text = [
      if (out.isNotEmpty) out,
      if (err.isNotEmpty) 'خطأ أثناء التشغيل:\n$err',
    ].join('\n');
    return CodeRunResult(supported: true, ok: err.isEmpty, output: text);
  } catch (e) {
    return CodeRunResult(
      supported: true,
      ok: false,
      output: 'تعذر تنفيذ كود Dart: $e',
    );
  }
}

// ─── C++: مترجم clang متحوّل لـWASM جوّه Web Worker — بلا خادم ويشتغل أوفلاين بعد أول مرة ───
//
// المكوّن: @live-codes/clang-wasm — Clang 22 متحوّل لـWebAssembly، بيجمع ويربط ويشغّل C/C++ جوّه المتصفح.
// الأصول (~29 ميجا مضغوطة) بتتنزّل من jsdelivr وبتتخزّن في كاش الـService Worker،
// فبعد أول مرة التشغيل بيشتغل من غير نت.
const _cppBase = 'https://cdn.jsdelivr.net/npm/@live-codes/clang-wasm@0.3.0/';

web.Worker? _cppWorker;
String? _cppWorkerUrl;
Completer<CodeRunResult>? _cppRun;
Timer? _cppTimer;

const _cppRunnerSrc = r'''
let compilerP = null;
self.onmessage = async (e) => {
  const code = e.data.code;
  const base = e.data.base;
  try {
    if (!self.clangWasm) importScripts(base + 'dist/clang-wasm.global.js');
    if (!compilerP) {
      compilerP = self.clangWasm.createCompiler('cpp', { baseUrl: base + 'assets/', std: 'gnu++17' });
    }
    const compiler = await compilerP;
    const r = await compiler.run(code);
    self.postMessage({
      ok: true,
      out: r.output || '',
      code: (r.exitCode === undefined ? 0 : r.exitCode),
      errors: (r.errors || []).map(String).slice(0, 5),
    });
  } catch (err) {
    compilerP = null;
    self.postMessage({ ok: false, out: '', error: String((err && err.message) || err) });
  }
};
''';

Future<CodeRunResult> _runCpp(String code) async {
  // أول مرة بتنزّل المترجم (حوالي 29 ميجا)، والمرات اللي بعدها من الكاش.
  if (_cppWorker == null) {
    try {
      final blob = web.Blob(
        [_cppRunnerSrc.toJS].toJS,
        web.BlobPropertyBag(type: 'text/javascript'),
      );
      _cppWorkerUrl = web.URL.createObjectURL(blob);
      final w = web.Worker(_cppWorkerUrl!.toJS);
      w.onmessage = (web.MessageEvent e) {
        final data = (e.data as JSObject).dartify() as Map;
        final ok = data['ok'] == true;
        final out = (data['out'] as String?) ?? '';
        final err = (data['error'] as String?) ?? '';
        final errs = (data['errors'] as List?)?.map((x) => '$x').toList() ?? const <String>[];
        final exit = (data['code'] as num?)?.toInt() ?? 0;
        final done = _cppRun;
        _cppRun = null;
        _cppTimer?.cancel();
        if (done == null || done.isCompleted) return;
        if (!ok) {
          done.complete(CodeRunResult(
            supported: true,
            ok: false,
            output: 'تعذر تشغيل C++ محليًا: $err',
          ));
          return;
        }
        final text = <String>[
          if (out.trim().isNotEmpty) out.trim(),
          if (errs.isNotEmpty) 'أخطاء الترجمة:
${errs.join('
')}',
          if (exit != 0) 'كود الخروج: $exit',
        ].join('
');
        done.complete(CodeRunResult(
          supported: true,
          ok: text.isNotEmpty,
          output: text.isEmpty ? 'البرنامج خلص من غير مخرجات.' : text,
        ));
      };
      w.onerror = (web.Event e) {
        final done = _cppRun;
        _cppRun = null;
        _cppTimer?.cancel();
        if (done != null && !done.isCompleted) {
          done.complete(const CodeRunResult(
            supported: true,
            ok: false,
            output: 'تعذر تحميل مترجم C++ — اتأكد من النت في أول مرة بس، وبعدها هيشتغل أوفلاين.',
          ));
        }
      };
      _cppWorker = w;
    } catch (e) {
      return CodeRunResult(
        supported: true,
        ok: false,
        output: 'تعذر بدء مترجم C++ المحلي: $e',
      );
    }
  }
  final done = Completer<CodeRunResult>();
  _cppRun = done;
  _cppTimer?.cancel();
  // المهلة تشمل أول تنزيل للمترجم (حوالي 48 ثانية مقاسة) بالإضافة للترجمة والتشغيل.
  _cppTimer = Timer(const Duration(seconds: 240), () {
    final d = _cppRun;
    _cppRun = null;
    if (d != null && !d.isCompleted) {
      d.complete(const CodeRunResult(
        supported: true,
        ok: false,
        output: 'الترجمة أخدت وقت طويل — أول مرة بتنزّل المترجم كاملًا، جرّب تاني.',
      ));
    }
  });
  try {
    _cppWorker!.postMessage(<String, Object?>{'code': code, 'base': _cppBase}.jsify());
  } catch (e) {
    _cppRun = null;
    _cppTimer?.cancel();
    return CodeRunResult(
      supported: true,
      ok: false,
      output: 'تعذر إرسال الكود للمترجم: $e',
    );
  }
  return done.future;
}
