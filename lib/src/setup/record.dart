import 'dart:convert';

import 'files.dart';

/// What setup wrote into an app, kept there so that it alone can be changed or
/// taken back. Other tools read and write the same format.
class SetupRecord {
  SetupRecord._(this._data);

  static const path = '.useval/setup/markdown.json';

  final Map<String, Object?> _data;

  /// What an earlier setup left, or null.
  static SetupRecord? load(AppFolder app) {
    if (app.isLinked(path)) {
      throw const SetupFailure(
        'symbolic_link',
        '$path goes through a symbolic link, so it is not read or written',
      );
    }
    final bytes = app.read(path);
    if (bytes == null) return null;
    try {
      final data = jsonDecode(decodeText(bytes)) as Map<String, Object?>;
      if (_isSound(data)) return SetupRecord._(data);
    } on FormatException {
      // Reported below.
    } on TypeError {
      // Reported below.
    }
    throw const SetupFailure(
      'unreadable_record',
      '$path is damaged or from a newer version. Restore it from version '
          'control, or upgrade gpt_markdown.',
    );
  }

  /// Records are committed, so they are checked like any other input. Reading
  /// a value as the wrong type throws a [TypeError].
  static bool _isSound(Map<String, Object?> data) {
    const known = {
      'formatVersion', 'product', 'progress', 'operation', 'upgradeId', //
      'planId', 'recipe', 'files', 'pending', 'edits', 'connection',
    };
    final record = SetupRecord._(data);
    final package = record.recipe['package'] as Map<String, Object?>;
    package['version'] as String;
    final requires = record.recipe['requires'] as Map<String, Object?>?;
    (requires?['dart'] as String?, requires?['flutter'] as String?);
    data['planId'] as String;
    final paths = [
      ...record.files.keys,
      ...record.pending.keys,
      for (final edit in record.edits) edit['path'] as String,
    ];
    for (final edit in record.edits) {
      (edit['section'] as String, edit['name'] as String);
      (edit['value'] as String, edit['previous'] as String?);
    }
    final digests = [...record.files.values, ...record.pending.values];
    return digests.every((digest) => digest.startsWith('sha256:')) &&
        data['formatVersion'] == 1 &&
        data['product'] == 'markdown' &&
        data.keys.every(known.contains) &&
        const {'applying', 'installed'}.contains(data['progress']) &&
        package['name'] == 'gpt_markdown' &&
        paths.every(_staysInside);
  }

  static bool _staysInside(String path) =>
      !path.contains(r'\') &&
      !path.contains(':') &&
      path
          .split('/')
          .every((part) => part.isNotEmpty && part != '.' && part != '..');

  Map<String, Object?> get recipe => _data['recipe'] as Map<String, Object?>;

  String get planId => _data['planId'] as String;

  bool get isUnfinished => _data['progress'] == 'applying';

  /// Whether another command than `init` stopped half way.
  bool get awaitsAnother =>
      isUnfinished && (_data['operation'] ?? 'init') != 'init';

  /// Files setup created, with the digest of what it wrote.
  Map<String, String> get files =>
      (_data['files'] as Map<String, Object?>).cast<String, String>();

  /// Files it was about to create when it was interrupted.
  Map<String, String> get pending =>
      (_data['pending'] as Map<String, Object?>? ?? const {})
          .cast<String, String>();

  /// Entries setup set in the app's own files.
  List<Map<String, Object?>> get edits =>
      (_data['edits'] as List<Object?>).cast<Map<String, Object?>>();

  /// The record while a plan is being carried out.
  static SetupRecord begin({
    required SetupRecord? earlier,
    required String planId,
    required Map<String, Object?> recipe,
    required Map<String, String> files,
    required Map<String, String> pending,
    required List<Map<String, Object?>> edits,
  }) => SetupRecord._({
    ...?earlier?._data,
    'formatVersion': 1,
    'product': 'markdown',
    'progress': 'applying',
    'operation': 'init',
    'planId': planId,
    'recipe': recipe,
    'files': files,
    'pending': pending,
    'edits': edits,
  });

  /// Notes that a pending file is in place.
  void written(String path) {
    final digest = pending[path];
    if (digest == null) return;
    _data['files'] = {...files, path: digest};
    _data['pending'] = {...pending}..remove(path);
  }

  void finished() => _data['progress'] = 'installed';

  void save(AppFolder app) {
    final data = {..._data};
    if (pending.isEmpty) data.remove('pending');
    const encoder = JsonEncoder.withIndent('  ');
    app.write(path, utf8.encode('${encoder.convert(canonical(data))}\n'));
  }
}
