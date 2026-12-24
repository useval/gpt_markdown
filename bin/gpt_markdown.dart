import 'dart:convert';
import 'dart:io';

import 'package:gpt_markdown/src/setup/files.dart';
import 'package:gpt_markdown/src/setup/plan.dart';
import 'package:gpt_markdown/src/setup/setup.dart';

const _usage = '''
Add gpt_markdown to the Flutter app in this folder.

Usage: dart run gpt_markdown init [options]

  --dry-run              Show the plan and write nothing.
  --expect-plan PLAN_ID  Apply exactly the plan with this ID. It is refused if
                         anything changed since the preview.
  --json                 Print one JSON object instead of text.
  --help                 Show this.

It uses no network and no account. Without an option it shows the plan and asks
before it writes.

Exit codes: 0 done, or a plan that can be applied; 1 it failed; 2 a wrong
argument, or a plan that cannot be applied yet.''';

void main(List<String> arguments) {
  final json = arguments.contains('--json');
  try {
    exitCode = _run(arguments, json: json);
  } on SetupFailure catch (failure) {
    if (json) {
      _printJson({'error': failure.toJson()});
    } else {
      stderr.writeln('error: $failure');
    }
    exitCode = failure.code == 'invalid_arguments' ? 2 : 1;
  } on FileSystemException catch (error) {
    final failure = SetupFailure('setup_failed', '$error');
    if (json) {
      _printJson({'error': failure.toJson()});
    } else {
      stderr.writeln('error: $failure');
    }
    exitCode = 1;
  }
}

int _run(List<String> arguments, {required bool json}) {
  if (arguments.isEmpty ||
      arguments.contains('--help') ||
      arguments.contains('-h')) {
    stdout.writeln(_usage);
    return arguments.isEmpty ? 2 : 0;
  }
  if (arguments.first != 'init') throw _invalid('init comes first');
  var dryRun = false;
  String? expected;
  for (var i = 1; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--json':
        break;
      case '--dry-run':
        dryRun = true;
      case '--expect-plan' when i + 1 < arguments.length:
        expected = arguments[++i];
      case final other when other.startsWith('--expect-plan='):
        expected = other.substring('--expect-plan='.length);
      case final other:
        throw _invalid('unexpected or incomplete: $other');
    }
  }
  if (dryRun && expected != null) {
    throw _invalid('--dry-run and --expect-plan do not go together');
  }

  final folder = AppFolder(Directory.current.path);
  final plan = planSetup(folder);
  if (dryRun || !plan.isSettled) {
    json ? _printJson(plan.toJson()) : stdout.writeln(plan.toText());
    return plan.isSettled ? 0 : 2;
  }
  _checkAgreed(plan, expected, person: !json && _isPerson);
  final result = plan.apply(folder);
  json ? _printJson(result) : stdout.writeln(_describe(result));
  return 0;
}

SetupFailure _invalid(String problem) => SetupFailure(
  'invalid_arguments',
  '$problem. See `dart run gpt_markdown --help`.',
);

/// `stderr.hasTerminal` is false in a terminal that does not report its size.
bool get _isPerson =>
    stdioType(stdin) == StdioType.terminal &&
    stdioType(stderr) == StdioType.terminal;

/// Refuses a plan nobody reviewed, or one that is no longer the reviewed one.
void _checkAgreed(SetupPlan plan, String? expected, {required bool person}) {
  if (plan.outcome == 'unchanged' &&
      (expected == null || expected == plan.record?.planId)) {
    return;
  }
  if (expected != null) {
    if (expected == plan.planId) return;
    throw const SetupFailure(
      'stale_plan',
      'Something changed since that preview, so nothing was written. Preview '
          'again and review the new plan.',
    );
  }
  if (!person) {
    throw const SetupFailure(
      'review_required',
      'Preview with --dry-run, then apply that plan with --expect-plan '
          'PLAN_ID. Nothing was changed.',
    );
  }
  stderr.write('${plan.toText()}\n\nApply this plan? [y/N] ');
  final answer = stdin.readLineSync()?.trim();
  if (!const {'y', 'Y', 'yes'}.contains(answer)) {
    throw const SetupFailure('declined', 'Nothing was changed');
  }
}

String _describe(Map<String, Object?> result) {
  final applied = result['applied'] == true;
  final changes = result['changes']! as List<Map<String, String>>;
  final tasks = result['hostTasks']! as List<Map<String, Object?>>;
  return [
    'markdown ${applied ? 'was set up' : 'is up to date'} in this app',
    for (final change in changes)
      '  ${change['action'] == 'create_file' ? 'created' : 'changed'} '
          '${change['path']}',
    if (tasks.isNotEmpty) '\nLeft for you',
    for (final task in tasks) '  ${task['title']}: ${task['detail']}',
    '\nNext: ${result['nextAction']}',
  ].join('\n');
}

void _printJson(Object? value) => stdout.writeln(jsonEncode(canonical(value)));
