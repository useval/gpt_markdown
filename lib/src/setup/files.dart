import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'sha256.dart';

/// Why setup stopped, for a person and for a tool.
class SetupFailure implements Exception {
  const SetupFailure(this.code, this.message);

  final String code;
  final String message;

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    'retryable': false,
  };

  @override
  String toString() => message;
}

/// The app's folder. Paths are relative to it, with forward slashes.
class AppFolder {
  const AppFolder(this.root);

  final String root;

  String _at(String path) => path.isEmpty ? root : '$root/$path';

  bool isFile(String path) => FileSystemEntity.isFileSync(_at(path));

  bool isFolder(String path) => FileSystemEntity.isDirectorySync(_at(path));

  /// The file's bytes, or null when there is no file.
  List<int>? read(String path) {
    final file = File(_at(path));
    try {
      return file.readAsBytesSync();
    } on PathNotFoundException {
      return null;
    } on FileSystemException catch (error) {
      throw SetupFailure(
        'unreadable_file',
        '$path could not be read: ${error.osError?.message ?? error.message}',
      );
    }
  }

  /// Whether the path goes through a link. Setup never writes through one.
  bool isLinked(String path) {
    var current = root;
    for (final part in path.split('/')) {
      current = '$current/$part';
      if (FileSystemEntity.isLinkSync(current)) return true;
    }
    return false;
  }

  /// Writes the whole file or nothing.
  void write(String path, List<int> bytes) {
    final file = File(_at(path));
    file.parent.createSync(recursive: true);
    final temporary = File('${file.path}.$pid.tmp');
    try {
      // A copy keeps the permissions of the file that is replaced.
      if (file.existsSync()) file.copySync(temporary.path);
      temporary
        ..writeAsBytesSync(bytes, flush: true)
        ..renameSync(file.path);
    } on FileSystemException {
      if (temporary.existsSync()) temporary.deleteSync();
      rethrow;
    }
  }

  /// The Dart files under [folder] with their text, by path. Hidden and linked
  /// folders, build output and other packages inside are not entered.
  Map<String, String> dartFiles(String folder) {
    final found = SplayTreeMap<String, String>();
    final pending = [folder];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(_at(current)).listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      for (final entry in entries) {
        final name = entry.uri.pathSegments.lastWhere((part) => part != '');
        final path = '$current/$name';
        if (entry is Directory) {
          final skipped =
              name.startsWith('.') ||
              name == 'node_modules' ||
              (current == folder && _generated.contains(name)) ||
              const ['package.json', 'pubspec.yaml', '.useval/setup'].any(
                (own) => FileSystemEntity.typeSync(_at('$path/$own')) != _none,
              );
          if (!skipped) pending.add(path);
        } else if (entry is File && name.endsWith('.dart')) {
          try {
            if (entry.lengthSync() > _maxBytes) continue;
            found[path] = utf8.decode(
              entry.readAsBytesSync(),
              allowMalformed: true,
            );
          } on FileSystemException {
            continue;
          }
        }
      }
    }
    return found;
  }
}

const _none = FileSystemEntityType.notFound;
const _maxBytes = 16 * 1024 * 1024;
const _generated = {
  'dist',
  'build',
  'out',
  'target',
  'vendor',
  'coverage', //
};

/// The text of a file, with the byte order mark that [utf8] would drop. Throws
/// a [FormatException] when it is not UTF-8.
String decodeText(List<int> bytes) {
  final marked =
      bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf;
  return '${marked ? '\uFEFF' : ''}${utf8.decode(bytes)}';
}

/// Whether [bytes] are what setup wrote. Git may have changed the line endings.
bool isWritten(List<int> bytes, String digest) {
  if (sha256Digest(bytes) == digest) return true;
  try {
    final text = decodeText(bytes).replaceAll('\r\n', '\n');
    return sha256Digest(utf8.encode(text)) == digest;
  } on FormatException {
    return false;
  }
}

/// [value] with the keys of every object in order, so that equal values are
/// written the same.
Object? canonical(Object? value) => switch (value) {
  final Map<Object?, Object?> map => {
    for (final key in map.keys.cast<String>().toList()..sort())
      key: canonical(map[key]),
  },
  final List<Object?> list => [for (final item in list) canonical(item)],
  _ => value,
};
