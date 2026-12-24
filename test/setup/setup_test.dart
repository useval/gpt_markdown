@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/src/setup/files.dart';
import 'package:gpt_markdown/src/setup/plan.dart';
import 'package:gpt_markdown/src/setup/record.dart';
import 'package:gpt_markdown/src/setup/setup.dart';
import 'package:gpt_markdown/src/setup/sha256.dart';

const _pubspec = '''
name: chat
environment:
  sdk: ^3.12.0
  flutter: '>=3.44.0'

dependencies:
  flutter:
    sdk: flutter
  gpt_markdown: ^1.4.2 # answers

dev_dependencies:
  flutter_test:
    sdk: flutter
''';
const _classic = '''
import 'package:flutter/material.dart';
final theme = ThemeData.dark();
''';
const _widget = 'lib/markdown_answer.dart';

/// An app in a folder of its own, removed after the test.
class _App {
  _App(Map<String, String> files) {
    addTearDown(() => _root.deleteSync(recursive: true));
    files.forEach(write);
  }

  final _root = Directory.systemTemp.createTempSync('gpt_markdown_setup');

  String get path => _root.path;

  AppFolder get folder => AppFolder(path);

  File file(String path) => File('${_root.path}/$path');

  void write(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String path) => file(path).readAsStringSync();

  SetupPlan plan() => planSetup(folder, environment: const {});

  Map<String, Object?> apply() => plan().apply(folder);

  void editRecord(void Function(Map<String, Object?> record) edit) {
    final data = jsonDecode(read(SetupRecord.path)) as Map<String, Object?>;
    edit(data);
    write(SetupRecord.path, jsonEncode(data));
  }
}

Matcher _fails(String code) => throwsA(
  isA<SetupFailure>().having((failure) => failure.code, 'code', code),
);

void main() {
  // The plans in plans.json are shared with other tools that write the same
  // format. A difference here means that an app set up with one of them would
  // look changed to the other.
  group('plans are the shared ones:', () {
    final text = File('test/setup/plans.json').readAsStringSync();
    final cases = jsonDecode(text) as Map<String, Object?>;
    for (final MapEntry(key: name, value: data) in cases.entries) {
      test(name.replaceAll('_', ' '), () {
        data as Map<String, Object?>;
        final files = data['files']! as Map<String, Object?>;
        final app = _App(files.cast<String, String>());
        final plan = app.plan();
        expect(plan.toJson(), data['plan']);
        expect(plan.toText(), contains(plan.planId));
        expect(app.file('.useval').existsSync(), isFalse);
      });
    }
  });

  test('digests are SHA-256', () {
    const expected = {
      0: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      55: '9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318',
      56: 'b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a',
      64: 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
      1000: '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
    };
    expected.forEach((length, digest) {
      expect(sha256Digest(List.filled(length, 0x61)), 'sha256:$digest');
    });
  });

  test('applying writes what was planned and keeps the rest', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': _classic});
    final plan = app.plan();
    expect(app.read('pubspec.yaml'), _pubspec);
    final result = plan.apply(app.folder);
    expect(result['changed'], ['pubspec.yaml', _widget]);
    expect(
      app.read('pubspec.yaml'),
      _pubspec.replaceFirst(
        '# answers\n',
        '# answers\n  material_ui: ^1.2.0\n',
      ),
    );
    expect(app.read(_widget), contains('_markdownTheme(app.Theme.of'));
    expect(app.read('lib/main.dart'), _classic);

    final record = SetupRecord.load(app.folder)!;
    expect(record.planId, plan.planId);
    expect(record.isUnfinished, isFalse);
    expect(record.files.keys, [_widget]);
    expect(app.plan().outcome, 'unchanged');
    expect(app.apply()['applied'], isFalse);
    final left = Directory(app.path).listSync(recursive: true);
    expect(left.where((entry) => entry.path.endsWith('.tmp')), isEmpty);
  });

  test('a widget the team edited or moved is left alone', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': ''})..apply();
    app.write(_widget, 'class Mine {}');
    expect(app.plan().outcome, 'unchanged');
    app.file(_widget).deleteSync();
    app.write('lib/a/answer.dart', 'final a = GptMarkdown(text);');
    expect(app.plan().outcome, 'unchanged');
  });

  test('a file that changes after the plan is not written over', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': _classic});
    final plan = app.plan();
    app.write('pubspec.yaml', '$_pubspec# mine\n');
    expect(() => plan.apply(app.folder), _fails('changed_during_setup'));
    expect(app.read('pubspec.yaml'), '$_pubspec# mine\n');
    expect(app.file(_widget).existsSync(), isFalse);

    expect(app.apply()['applied'], isTrue);
    expect(app.read('pubspec.yaml'), endsWith('# mine\n'));
  });

  test('an interrupted setup is finished by running it again', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': _classic});
    app.apply();
    app.editRecord((record) {
      record['progress'] = 'applying';
      record['pending'] = record['files'];
      record['files'] = <String, Object?>{};
    });
    app.apply();
    final record = SetupRecord.load(app.folder)!;
    expect(record.isUnfinished, isFalse);
    expect(record.files.keys, [_widget]);
    expect(record.pending, isEmpty);
  });

  test('a record that cannot be trusted stops setup', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': ''})..apply();
    final good = app.read(SetupRecord.path);
    for (final edit in <void Function(Map<String, Object?>)>[
      (record) => record['formatVersion'] = 2,
      (record) => record['later'] = true,
      (record) => record['files'] = {'../outside': 'sha256:0'},
      (record) => record['files'] = {_widget: 1},
      (record) => record.remove('edits'),
      (record) => (record['recipe']! as Map)['requires'] = 'x',
    ]) {
      app
        ..write(SetupRecord.path, good)
        ..editRecord(edit);
      expect(app.plan, _fails('unreadable_record'));
    }
    app.write(SetupRecord.path, '{');
    expect(app.plan, _fails('unreadable_record'));
    app
      ..write(SetupRecord.path, good)
      ..editRecord((record) {
        record['progress'] = 'applying';
        record['operation'] = 'upgrade';
      });
    expect(app.plan, _fails('unfinished'));
  });

  test('nothing is written through a link', () {
    final elsewhere = _App({'a': ''});
    final app = _App({'pubspec.yaml': _pubspec, 'web/index.html': ''});
    Link('${app.path}/lib').createSync(elsewhere.path);
    final plan = app.plan();
    expect(plan.outcome, 'conflict');
    expect(plan.conflicts.single['code'], 'symbolic_link');
  }, skip: Platform.isWindows ? 'links need a permission there' : false);

  test('a replaced file keeps its permissions', () {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': _classic});
    Process.runSync('chmod', ['600', app.file('pubspec.yaml').path]);
    app.apply();
    expect(app.file('pubspec.yaml').statSync().modeString(), 'rw-------');
  }, skip: Platform.isWindows ? 'no such permissions there' : false);

  test('the built-in release is not newer than this one', () {
    final package = setupRecipe['package']! as Map<String, Object?>;
    final text = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version: (\S+)$', multiLine: true);
    List<int> parts(String version) => [
      for (final part in version.split(RegExp('[-+]')).first.split('.'))
        int.parse(part),
    ];
    final [major, minor, patch] = parts(package['version']! as String);
    final [ownMajor, ownMinor, ownPatch] = parts(version.firstMatch(text)![1]!);
    expect(major, ownMajor, reason: 'raise the recipe for a new major release');
    expect(
      minor < ownMinor || (minor == ownMinor && patch <= ownPatch),
      isTrue,
    );
  });

  test('the command previews, refuses and applies', () async {
    final app = _App({'pubspec.yaml': _pubspec, 'lib/main.dart': _classic});
    final script = File('bin/gpt_markdown.dart').absolute.path;
    Future<(int, String)> run(List<String> arguments) async {
      final result = await Process.run(
        'dart',
        [script, ...arguments],
        workingDirectory: app.path,
        runInShell: Platform.isWindows,
      );
      return (result.exitCode, result.stdout as String);
    }

    final (code, preview) = await run(['init', '--dry-run', '--json']);
    final plan = jsonDecode(preview) as Map<String, Object?>;
    expect((code, plan['outcome']), (0, 'ready'));
    expect(app.read('pubspec.yaml'), _pubspec);

    final refused = await Future.wait([
      run(['init', '--json']),
      run(['init', '--json', '--expect-plan', 'sha256:0']),
      run(['init', '--json', '--expect-plan']),
      run(['init', '--json', '--dry-run', '--expect-plan=x']),
    ]);
    final codes = [
      for (final (code, text) in refused)
        (code, ((jsonDecode(text) as Map)['error'] as Map)['code']),
    ];
    expect(codes, [
      (1, 'review_required'),
      (1, 'stale_plan'),
      (2, 'invalid_arguments'),
      (2, 'invalid_arguments'),
    ]);
    expect(app.file(_widget).existsSync(), isFalse);

    final id = plan['planId']! as String;
    final (applied, text) = await run(['init', '--expect-plan', id]);
    expect(applied, 0);
    expect(text, contains('created $_widget'));
  });
}
