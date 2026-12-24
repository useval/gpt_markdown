import 'dart:convert';
import 'dart:io';

import 'files.dart';
import 'plan.dart';
import 'pubspec.dart';
import 'record.dart';
import 'widgets.dart';

const _package = 'gpt_markdown';

/// The release an app is set up with, and what that release needs. Shared with
/// other tools as it is, so change every copy together.
const setupRecipe = <String, Object?>{
  'formatVersion': 1,
  'product': 'markdown',
  'recipeVersion': '1.4.2-1',
  'package': {'name': _package, 'version': '1.4.2'},
  'requires': {'flutter': '3.44.0', 'dart': '3.12.0'},
};

/// Where gpt_markdown takes its theme from, and the versions it accepts.
const _material = 'material_ui';
const _materialConstraint = '^1.2.0';

const _pubspec = 'pubspec.yaml';
const _widget = 'lib/markdown_answer.dart';

/// Plans gpt_markdown for the app in [folder]. It reads files and nothing else.
SetupPlan planSetup(AppFolder folder, {Map<String, String>? environment}) {
  final plan = SetupPlan(setupRecipe);
  final bytes = folder.read(_pubspec) ?? const [];
  final text = _decoded(bytes);
  final pubspec = Pubspec.parse(text);
  if (!_isApp(folder, text, pubspec)) {
    return plan..supported = false;
  }
  plan.app = '.';
  if (pubspec == null) {
    return plan..conflict(
      'unreadable_manifest',
      _pubspec,
      'This file is written in a way that cannot be read safely',
    );
  }
  final record = plan.record = SetupRecord.load(folder);
  if (record != null) {
    if (record.awaitsAnother) {
      throw const SetupFailure(
        'unfinished',
        'An earlier command stopped half way. Finish it with the tool that '
            'started it first. Nothing was changed.',
      );
    }
    // An app stays on the recipe it was set up with.
    plan.recipe = record.recipe;
  }
  final version =
      (plan.recipe['package'] as Map<String, Object?>)['version'] as String;

  final fvm = _pinnedFlutter(folder);
  final written =
      record != null &&
      (record.files.containsKey(_widget) ||
          record.pending.containsKey(_widget));
  final look = _look(plan, folder, written);
  final adds = !look.shown || (written && folder.isFile(_widget));
  // A setup that is there already keeps its shape, even if the app has changed.
  final bridge = written
      ? record.edits.any((edit) => edit['name'] == _material)
      : look.bridge;
  final existing = pubspec.get('dependencies', _package);
  _checkVersions(plan, pubspec, fvm, adding: adds || existing == null);
  if (adds && existing != null && _allowsOlder(existing, version)) {
    plan.conflict(
      'package_version',
      _pubspec,
      'The app allows an older $_package and does not show Markdown yet. '
          'Raise it to ^$version, then preview again.',
    );
  }
  _addDependencies(plan, folder, bytes, text, pubspec, {
    _package: '^$version',
    if (bridge) _material: _materialConstraint,
  });
  if (adds) {
    plan.createFile(
      folder,
      _widget,
      "A widget that shows an answer in the app's own theme",
      bridge ? materialWidget : plainWidget,
    );
  }

  final flutter = fvm == null ? 'flutter' : 'fvm flutter';
  final source = _isDownloaded(version, environment ?? Platform.environment)
      ? '$_package $version is already downloaded; add --offline if '
            'everything else is too.'
      : 'This downloads $_package from pub.dev, unless a copy is already '
            'there.';
  plan.hostTask(
    'install_dependencies',
    'Install the dependency',
    'Run `$flutter pub get`. $source',
  );
  if (!look.shown) {
    plan.hostTask(
      'use_widget',
      'Show answers with it',
      'Use MarkdownAnswer(text) where the app shows an AI answer today, '
          'inside a scrollable view.',
    );
  }
  return plan;
}

String _decoded(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return '';
  }
}

/// A Flutter package with something to run, so not a library or a plugin.
bool _isApp(AppFolder folder, String text, Pubspec? pubspec) {
  // One that cannot be read safely still counts, so that the plan can say so.
  final flutter = pubspec == null
      ? text.contains('sdk: flutter')
      : pubspec.get('dependencies', 'flutter') != null &&
            pubspec.get('flutter', 'plugin') == null;
  return flutter &&
      (folder.isFile('lib/main.dart') ||
          const [
            'android',
            'ios',
            'web',
            'macos',
            'windows',
            'linux',
          ].any(folder.isFolder));
}

/// Plans the entries that are not there yet. What the app's team wrote is kept.
void _addDependencies(
  SetupPlan plan,
  AppFolder folder,
  List<int> bytes,
  String text,
  Pubspec pubspec,
  Map<String, String> wanted,
) {
  final found = pubspec.get('dependencies', _package);
  if (found != null) {
    plan.detect(
      _package,
      found.isEmpty ? 'a path or git source' : found,
      _pubspec,
    );
  }
  var edited = text;
  final edits = <Map<String, Object?>>[];
  for (final MapEntry(key: name, value: constraint) in wanted.entries) {
    if (pubspec.get('dependencies', name) != null) {
      final ours =
          plan.record?.edits.any((edit) => edit['name'] == name) ?? false;
      if (!ours) continue;
    } else {
      final added = Pubspec.parse(
        edited,
      )?.add('dependencies', name, constraint);
      if (added == null) {
        plan.conflict(
          'unsupported_manifest',
          _pubspec,
          'The dependencies are written in a way that cannot be edited safely',
        );
        return;
      }
      edited = added;
    }
    edits.add({
      'path': _pubspec,
      'section': 'dependencies',
      'name': name,
      'value': constraint,
      'previous': null,
    });
  }
  if (edits.isEmpty) return;
  final summary = edits
      .map((edit) => '${edit['name']} ${edit['value']}')
      .join(' and ');
  final reason = wanted.containsKey(_material)
      ? ', where gpt_markdown reads its theme'
      : '';
  plan.addEntries(
    folder,
    _pubspec,
    'Depend on $summary$reason',
    seen: bytes,
    content: edited == text ? bytes : utf8.encode(edited),
    edits: edits,
  );
}

/// The Flutter version an `.fvmrc` in the app's folder pins.
String? _pinnedFlutter(AppFolder folder) {
  final bytes = folder.read('.fvmrc');
  if (bytes == null) return null;
  try {
    final data = jsonDecode(utf8.decode(bytes));
    final version = data is Map<String, Object?> ? data['flutter'] : null;
    return version is String ? version : null;
  } on FormatException {
    return null;
  }
}

/// Whether an app's own constraint allows versions from before [version]'s
/// minor release.
bool _allowsOlder(String constraint, String version) {
  final (lowest, _) = bounds(constraint);
  final minor = Version.parse(version)?.minorStart;
  return lowest != null && minor != null && lowest < minor;
}

/// Records the versions the app's files name. When something will be added,
/// also compares them with what the package needs.
void _checkVersions(
  SetupPlan plan,
  Pubspec pubspec,
  String? pinned, {
  required bool adding,
}) {
  final requires = plan.recipe['requires'] as Map<String, Object?>? ?? const {};
  final needs = {
    for (final key in const ['dart', 'flutter'])
      key: adding ? requires[key] as String? : null,
  };
  final unsure = <String>[];
  var recent = false;
  for (final (name, key, needed) in [
    ('Dart', 'sdk', needs['dart']),
    ('Flutter', 'flutter', needs['flutter']),
  ]) {
    final allowed = pubspec.get('environment', key) ?? '';
    if (allowed.isNotEmpty) plan.detect(name, allowed, _pubspec);
    final wanted = needed == null ? null : Version.parse(needed);
    if (wanted == null) continue;
    final (lowest, above) = bounds(allowed);
    if (above != null && !(wanted < above)) {
      plan.conflict(
        'sdk_version',
        _pubspec,
        'This package needs $name $needed or later, and the app allows only '
            '$allowed',
      );
    } else if (lowest == null || lowest < wanted) {
      unsure.add('$name $needed');
    } else {
      // Dart comes with Flutter, so one recent enough settles both.
      recent = true;
    }
  }
  if (pinned != null) {
    plan.detect('Flutter in use', pinned, '.fvmrc');
    final found = Version.parse(pinned);
    final needed = needs['flutter'];
    if (found != null && needed != null) {
      final wanted = Version.parse(needed);
      if (wanted != null && found < wanted) {
        plan.conflict(
          'sdk_version',
          '.fvmrc',
          'This package needs Flutter $needed or later, and the project uses '
              '$pinned',
        );
      }
      return;
    }
  }
  if (!recent && unsure.isNotEmpty) {
    plan.hostTask(
      'check_sdk',
      'Check the installed SDK',
      'The package needs ${unsure.join(' and ')} or later. The app allows '
          'older ones, so check with `flutter --version`.',
    );
  }
}

/// Records where the app sets a theme and shows Markdown. [written] is whether
/// the widget there is setup's own.
///
/// `shown` says that the app uses this package already. `bridge` says that its
/// theme is from package:flutter/material.dart, which gpt_markdown does not
/// read.
({bool shown, bool bridge}) _look(
  SetupPlan plan,
  AppFolder folder,
  bool written,
) {
  const classic = 'package:flutter/material.dart';
  String? theme, ownTheme, shown, classicFile;
  var classicTheme = false, newer = false, newerTheme = false;
  for (final MapEntry(key: file, value: text)
      in folder.dartFiles('lib').entries) {
    if (written && file == _widget) continue;
    final themed = const [
      'ThemeData(',
      'ThemeData.',
      'MaterialApp',
    ].any(text.contains);
    if (text.contains('package:material_ui/')) {
      newer = true;
      newerTheme |= themed;
    }
    if (text.contains(classic)) {
      classicTheme |= themed;
      classicFile ??= file;
    }
    if (text.contains('GptMarkdownThemeData(')) ownTheme ??= file;
    if (text.contains('GptMarkdown(')) shown ??= file;
    if (themed) theme ??= file;
  }
  final bridge = classicTheme || newerTheme
      ? classicTheme && !newerTheme
      : classicFile != null && !newer;
  if (theme != null) plan.detect('theme', "the app's own", theme);
  if (classicFile != null) {
    plan.detect('Material library', classic, classicFile);
  }
  if (ownTheme != null) {
    plan.detect('Markdown theme', 'set already; left as it is', ownTheme);
  }
  if (shown != null) {
    plan.detect('Markdown', 'shown already; no example is added', shown);
  }
  if ((classicFile != null && newer) || (bridge && shown != null)) {
    plan.hostTask(
      'check_markdown_colors',
      'Check the colours, above all in dark mode',
      'gpt_markdown 1.4 and later read the theme from the material_ui '
          'package, and this app also uses package:flutter/material.dart. '
          'Under a theme from there, headings, code and links use default '
          'colours unless the theme is passed on.',
    );
  }
  return (shown: shown != null, bridge: bridge && shown == null);
}

/// Whether the package is in this computer's pub cache.
bool _isDownloaded(String version, Map<String, String> environment) {
  final home = environment['HOME'];
  final local = environment['LOCALAPPDATA'];
  final cache =
      environment['PUB_CACHE'] ??
      (home != null
          ? '$home/.pub-cache'
          : local != null
          ? '$local/Pub/Cache'
          : null);
  return cache != null &&
      Directory('$cache/hosted/pub.dev/$_package-$version').existsSync();
}
