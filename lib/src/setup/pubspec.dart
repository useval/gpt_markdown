/// Reads and edits a pubspec.yaml as text, so comments and layout keep their
/// bytes. Only plain block mappings are understood; anything else is left for
/// a person.
class Pubspec {
  Pubspec._(this._text, this._lines);

  final String _text;
  final List<_Line> _lines;

  /// Null when the file uses YAML this does not understand.
  static Pubspec? parse(String text) {
    final lines = <_Line>[];
    int? literal;
    var next = 0;
    for (final raw in _split(text)) {
      final start = next;
      next += raw.length;
      final line = raw.trimRight();
      final content = line.trimLeft();
      final indent = line.length - content.length;
      if (content.isEmpty || content.startsWith('#')) continue;
      if (literal != null && indent > literal) continue;
      literal = null;
      if (content == '---' && lines.isEmpty) continue;
      if (line.substring(0, indent).contains('\t') ||
          content == '---' ||
          content == '...') {
        return null;
      }
      if (content.startsWith('- ') || content == '-') continue;
      final colon = content.indexOf(': ');
      final String key;
      var value = '';
      if (colon >= 0) {
        key = content.substring(0, colon);
        value = _bare(content.substring(colon + 2));
      } else if (content.endsWith(':')) {
        key = content.substring(0, content.length - 1);
      } else {
        continue;
      }
      if (value.startsWith('|') || value.startsWith('>')) literal = indent;
      lines.add(_Line(start, indent, _unquoted(key), value));
    }
    return Pubspec._(text, lines);
  }

  /// A value under a top-level section; empty for a nested one.
  String? get(String section, String name) => _entry(section, name)?.value;

  /// The text with a new entry in [section]. Null when the section is missing,
  /// empty, written inline, or has the entry already.
  String? add(String section, String name, String value) {
    final (head, entries) = _section(section);
    if (head == null || head.value.isNotEmpty || entries.isEmpty) return null;
    if (entries.any((line) => line.key == name)) return null;
    final newline = _text.contains('\r\n') ? '\r\n' : '\n';
    final entry = '${' ' * entries.first.indent}$name: $value';
    final sorted = [
      for (final line in entries)
        if (line.key != 'flutter') line,
    ];
    var inOrder = true;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i - 1].key.compareTo(sorted[i].key) > 0) inOrder = false;
    }
    final after = inOrder
        ? sorted.where((line) => line.key.compareTo(name) > 0).firstOrNull
        : null;
    final String edited;
    if (after != null) {
      edited = _text.replaceRange(after.start, after.start, '$entry$newline');
    } else {
      final end = _endOf(entries.last);
      edited = _text.replaceRange(
        end,
        end,
        _text.substring(0, end).endsWith('\n')
            ? '$entry$newline'
            : '$newline$entry',
      );
    }
    // Read the result back: nothing but the new entry may have changed.
    final whole = parse(edited);
    final sound =
        whole != null &&
        whole.get(section, name) == value &&
        whole._lines.length == _lines.length + 1 &&
        entries.every((line) => whole.get(section, line.key) == line.value);
    return sound ? edited : null;
  }

  _Line? _entry(String section, String name) =>
      _section(section).$2.where((line) => line.key == name).firstOrNull;

  /// A top-level section's own line, and the entries directly under it.
  (_Line?, List<_Line>) _section(String section) {
    final at = _lines.indexWhere(
      (line) => line.indent == 0 && line.key == section,
    );
    if (at < 0) return (null, const []);
    final inside = _lines.skip(at + 1).takeWhile((line) => line.indent > 0);
    final entries = [
      for (final line in inside)
        if (line.indent == inside.first.indent) line,
    ];
    return (_lines[at], entries);
  }

  /// Where the entry ends, with everything nested in it.
  int _endOf(_Line entry) {
    var end = entry.start;
    var at = entry.start;
    for (final raw in _split(_text.substring(entry.start))) {
      final content = raw.trim();
      final indent = raw.length - raw.trimLeft().length;
      final nothing = content.isEmpty || content.startsWith('#');
      if (at > entry.start && !nothing && indent <= entry.indent) break;
      at += raw.length;
      if (!nothing) end = at;
    }
    return end;
  }
}

class _Line {
  _Line(this.start, this.indent, this.key, this.value);

  final int start;
  final int indent;
  final String key;
  final String value;
}

/// The lines of [text], each with its line break.
Iterable<String> _split(String text) sync* {
  var start = 0;
  while (start < text.length) {
    final end = text.indexOf('\n', start);
    final next = end < 0 ? text.length : end + 1;
    yield text.substring(start, next);
    start = next;
  }
}

String _unquoted(String text) {
  final trimmed = text.trim();
  for (final quote in const ['"', "'"]) {
    if (trimmed.length > 1 &&
        trimmed.startsWith(quote) &&
        trimmed.endsWith(quote)) {
      return trimmed.substring(1, trimmed.length - 1);
    }
  }
  return trimmed;
}

/// The value without a trailing comment.
String _bare(String value) {
  final trimmed = value.trim();
  final int end;
  if (trimmed.startsWith('"') || trimmed.startsWith("'")) {
    final quote = trimmed.indexOf(trimmed[0], 1);
    end = quote < 0 ? -1 : quote + 1;
  } else if (trimmed.startsWith('#')) {
    end = 0;
  } else {
    end = trimmed.indexOf(' #');
  }
  return _unquoted(end < 0 ? trimmed : trimmed.substring(0, end));
}

/// A released version. Pre-release and build parts are not compared.
extension type const Version._((int, int, int) _parts) {
  const Version(int major, int minor, int patch)
    : _parts = (major, minor, patch);

  static Version? parse(String text) {
    final match = RegExp(
      r'^(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:[-+].*)?$',
    ).firstMatch(text.trim());
    if (match == null) return null;
    return Version(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  Version get minorStart => Version(_parts.$1, _parts.$2, 0);

  Version get next => Version(_parts.$1, _parts.$2, _parts.$3 + 1);

  /// The first version a caret constraint on this one leaves out.
  Version get breaking => switch (_parts) {
    (0, 0, final patch) => Version(0, 0, patch + 1),
    (0, final minor, _) => Version(0, minor + 1, 0),
    (final major, _, _) => Version(major + 1, 0, 0),
  };

  bool operator <(Version other) {
    final (a, b, c) = _parts;
    final (x, y, z) = other._parts;
    if (a != x) return a < x;
    if (b != y) return b < y;
    return c < z;
  }
}

/// The lowest version a constraint allows, and the first above it that it does
/// not. Either is null when the constraint does not say.
(Version?, Version?) bounds(String constraint) {
  final text = constraint.trim();
  if (text.startsWith('^')) {
    final lowest = Version.parse(text.substring(1));
    if (lowest != null) return (lowest, lowest.breaking);
  }
  final exact = Version.parse(text);
  if (exact != null) return (exact, exact.next);
  Version? lowest;
  Version? above;
  final parts = text.replaceAllMapped(RegExp('([=<>]) '), (match) => match[1]!);
  for (final part in parts.split(RegExp(r'\s+'))) {
    if (part.startsWith('>=')) {
      lowest = Version.parse(part.substring(2));
    } else if (part.startsWith('<=')) {
      above = Version.parse(part.substring(2))?.next;
    } else if (part.startsWith('>')) {
      lowest = Version.parse(part.substring(1))?.next;
    } else if (part.startsWith('<')) {
      above = Version.parse(part.substring(1));
    }
  }
  return (lowest, above);
}
