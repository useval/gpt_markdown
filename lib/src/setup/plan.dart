import 'dart:convert';

import 'files.dart';
import 'record.dart';
import 'sha256.dart';

/// One file setup creates or edits. The digests bind the plan to what was seen.
class Change {
  const Change({
    required this.action,
    required this.path,
    required this.state,
    required this.summary,
    required this.before,
    required this.content,
    this.edits = const [],
  });

  final String action;
  final String path;

  /// `planned`, `unchanged` or `conflict`.
  final String state;
  final String summary;
  final String? before;
  final List<int> content;

  /// The entries set in a file of the app's own.
  final List<Map<String, Object?>> edits;

  String get after => sha256Digest(content);

  Map<String, Object?> toJson() => {
    'action': action,
    'path': path,
    'state': state,
    'summary': summary,
    'before': before,
    'after': after,
  };
}

/// What setup would do to an app. Making one reads files and nothing else.
///
/// The format, and the way `planId` is made, are shared with other tools: the
/// same app gives the same plan in each of them.
class SetupPlan {
  SetupPlan(this.recipe);

  /// What is installed, as data.
  Map<String, Object?> recipe;

  /// What an earlier setup left in this app.
  SetupRecord? record;

  String? app;
  bool supported = true;
  final List<Map<String, Object?>> detected = [];
  final List<Change> changes = [];
  final List<Map<String, Object?>> conflicts = [];
  final List<Map<String, Object?>> hostTasks = [];

  void detect(String name, String value, String source) =>
      detected.add({'name': name, 'value': value, 'source': source});

  void conflict(String code, String path, String message) =>
      conflicts.add({'code': code, 'path': path, 'message': message});

  void hostTask(String code, String title, String detail) =>
      hostTasks.add({'code': code, 'title': title, 'detail': detail});

  /// Plans a file of our own. A different file already there is never
  /// replaced, and one we wrote that the app's team then edited is kept.
  void createFile(AppFolder folder, String path, String summary, String text) {
    final content = utf8.encode(text);
    final linked = _isLinked(folder, path);
    final found = linked ? null : folder.read(path);
    final String state;
    if (linked) {
      state = 'conflict';
    } else if (found == null) {
      state = 'planned';
    } else if (isWritten(found, sha256Digest(content)) ||
        (record?.files.containsKey(path) ?? false)) {
      state = 'unchanged';
    } else {
      state = 'conflict';
      conflict(
        'file_exists',
        path,
        'A different file is already here, and setup does not replace it. '
            'Move it or merge it by hand.',
      );
    }
    changes.add(
      Change(
        action: 'create_file',
        path: path,
        state: state,
        summary: summary,
        before: found == null ? null : sha256Digest(found),
        content: content,
      ),
    );
  }

  /// Plans entries in a file that belongs to the app.
  void addEntries(
    AppFolder folder,
    String path,
    String summary, {
    required List<int> seen,
    required List<int> content,
    required List<Map<String, Object?>> edits,
  }) {
    final before = sha256Digest(seen);
    changes.add(
      Change(
        action: 'add_dependency',
        path: path,
        state: _isLinked(folder, path)
            ? 'conflict'
            : before == sha256Digest(content)
            ? 'unchanged'
            : 'planned',
        summary: summary,
        before: before,
        content: content,
        edits: edits,
      ),
    );
  }

  bool _isLinked(AppFolder folder, String path) {
    final linked = folder.isLinked(path);
    if (linked) {
      conflict(
        'symbolic_link',
        path,
        'This path goes through a symbolic link, and setup writes only inside '
            'the app.',
      );
    }
    return linked;
  }

  late final String outcome = !supported
      ? 'unsupported'
      : conflicts.isNotEmpty
      ? 'conflict'
      : changes.every((change) => change.state == 'unchanged')
      ? 'unchanged'
      : 'ready';

  /// Whether the app is, or can be, set up as planned.
  bool get isSettled => outcome == 'ready' || outcome == 'unchanged';

  String get nextAction => switch (outcome) {
    'ready' =>
      'Review the changes, then run the same command with --expect-plan and '
          "this plan's ID instead of --dry-run.",
    'unchanged' => 'Nothing to apply. Check that the host tasks are done.',
    'conflict' => 'Resolve the conflicts, then preview again.',
    _ =>
      'gpt_markdown needs a Flutter app: a pubspec.yaml that depends on '
          'flutter.',
  };

  /// Identifies the app, the recipe and the changes.
  late final String planId = sha256Digest(
    utf8.encode(
      jsonEncode(
        canonical({
          'schemaVersion': 1,
          'product': 'markdown',
          'operation': 'init',
          'app': app,
          'recipe': recipe,
          'changes': [for (final change in changes) change.toJson()],
          'remoteOperations': const <Object?>[],
          'missing': const <Object?>[],
          'conflicts': conflicts,
        }),
      ),
    ),
  );

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'planId': planId,
    'product': 'markdown',
    'operation': 'init',
    'outcome': outcome,
    'app': app,
    'candidates': const <Object?>[],
    'detected': detected,
    'recipe': recipe,
    'changes': [for (final change in changes) change.toJson()],
    'recordPath': SetupRecord.path,
    'remoteOperations': const <Object?>[],
    'missing': const <Object?>[],
    'conflicts': conflicts,
    'hostTasks': hostTasks,
    'nextAction': nextAction,
  };

  String toText() {
    final text = StringBuffer('markdown setup: $outcome\n');
    if (app != null) text.writeln('App: $app');
    void section(String title, Iterable<String> lines) {
      if (lines.isEmpty) return;
      text.writeln('\n$title');
      for (final line in lines) {
        text.writeln('  $line');
      }
    }

    section('Found', [
      for (final fact in detected)
        '${fact['name']}: ${fact['value']} (${fact['source']})',
    ]);
    section('Changes', [
      for (final change in changes)
        '[${change.state}] ${change.path}: ${change.summary}',
    ]);
    if (outcome == 'ready') {
      section('Also written', [
        '${SetupRecord.path}: the record of this setup',
      ]);
    }
    section('Conflicts', [
      for (final conflict in conflicts)
        '${conflict['path']}: ${conflict['message']}',
    ]);
    section('Left for you', [
      for (final task in hostTasks) '${task['title']}: ${task['detail']}',
    ]);
    text.write('\nNext: $nextAction\nPlan: $planId');
    return text.toString();
  }

  /// Carries out a settled plan. The record is kept up to date on the way, so
  /// an interrupted run can be finished by running it again. Every file is
  /// checked against the plan just before it is touched.
  Map<String, Object?> apply(AppFolder folder) {
    final touched = [
      for (final change in changes)
        if (change.state == 'planned') change,
    ];
    final nothing = outcome == 'unchanged' && !(record?.isUnfinished ?? false);
    if (!nothing) {
      final record = _begin()..save(folder);
      for (final change in touched) {
        _carryOut(change, folder);
        record
          ..written(change.path)
          ..save(folder);
      }
      record
        ..finished()
        ..save(folder);
    }
    return {
      'schemaVersion': 1,
      'planId': planId,
      'product': 'markdown',
      'operation': 'init',
      'app': app,
      'applied': touched.isNotEmpty,
      'changed': [for (final change in touched) change.path],
      'changes': [
        for (final change in touched)
          {'path': change.path, 'action': change.action},
      ],
      'record': SetupRecord.path,
      'hostTasks': hostTasks,
      'nextAction': nothing
          ? 'Nothing was changed. Check that the host tasks are done.'
          : 'Do the host tasks, then check the result in the running app. The '
                'files are in place; nothing more is proven yet.',
    };
  }

  SetupRecord _begin() {
    final files = {...?record?.files};
    final edits = [
      ...?record?.edits.map((edit) => {...edit}..remove('also')),
    ];
    final pending = <String, String>{};
    for (final change in changes) {
      for (final edit in change.edits) {
        final same = edits.where(
          (earlier) => const [
            'path',
            'section',
            'name',
          ].every((key) => earlier[key] == edit[key]),
        );
        if (same.isEmpty) {
          edits.add(edit);
        } else {
          same.first['value'] = edit['value'];
        }
      }
      if (change.edits.isNotEmpty) continue;
      if (change.state == 'planned') {
        pending[change.path] = change.after;
      } else if (change.before != null &&
          record?.pending[change.path] == change.before) {
        // Written just before an earlier run was interrupted.
        files[change.path] = change.after;
      }
    }
    return SetupRecord.begin(
      earlier: record,
      planId: planId,
      recipe: recipe,
      files: files,
      pending: pending,
      edits: edits,
    );
  }

  static void _carryOut(Change change, AppFolder folder) {
    final now = folder.read(change.path);
    final digest = now == null ? null : sha256Digest(now);
    if (digest != change.before || folder.isLinked(change.path)) {
      throw SetupFailure(
        'changed_during_setup',
        '${change.path} changed while setup was running, so it was left '
            'alone. Preview again, then apply the new plan.',
      );
    }
    try {
      folder.write(change.path, change.content);
    } on Exception catch (error) {
      throw SetupFailure(
        'setup_interrupted',
        '${change.path} could not be changed ($error). Nothing of yours was '
            'replaced. Fix that, then preview again and apply to finish.',
      );
    }
  }
}
