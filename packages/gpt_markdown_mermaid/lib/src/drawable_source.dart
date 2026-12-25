/// The diagram types that are drawn: the ones a model's answers use.
///
/// The list is short on purpose. Every type has its own layout code, and some
/// of it does unbounded work on tiny input: a Gantt chart steps through every
/// day of a date range, and a packet diagram through every row of bits. Add a
/// type only with a limit that bounds its work.
final _drawn = RegExp(
  r'^(?:graph|flowchart|sequenceDiagram|classDiagram(?:-v2)?'
  r'|stateDiagram(?:-v2)?|erDiagram|pie|mindmap|timeline|gitGraph)\b',
);

// Layout runs on the UI thread, and the web has no other. Within these limits
// it took under 150 ms on a desktop processor in release mode; a debug build is
// several times slower, and so is a phone.
const _maxLength = 10000;
const _maxLines = 100;
// Counted once for each time a link names it.
const _maxNodes = 300;
const _maxLinks = 100;
// Mind maps are laid out by a simulation, whose cost grows much faster.
const _maxMindmapLines = 40;

final _frontMatter = RegExp(r'^\s*---[ \t]*\n[\s\S]*?\n---[ \t]*(?:\n|$)');
final _directive = RegExp(r'%%\{[\s\S]*?\}%%');
final _link = RegExp('[-=~.]{2,}');

/// [body] ready to lay out, or null when it should be shown as code.
///
/// Front matter and `%%{init}%%` directives are dropped: they set themes and
/// spacing, which are the app's to choose, and could undo the limits here.
String? drawableSource(String body) {
  if (body.length > _maxLength) return null;
  var source = body.replaceAll('\r\n', '\n').replaceFirst(_frontMatter, '');
  // Removing one directive can leave another behind, joined from the text on
  // either side of it. Nothing written in good faith needs a second pass.
  for (var pass = 0; pass < 3; pass++) {
    source = source.replaceAll(_directive, '');
  }
  if (_directive.hasMatch(source)) return null;
  final lines = [
    for (final line in source.split('\n'))
      if (line.trim() case final text
          when text.isNotEmpty && !text.startsWith('%%'))
        line,
  ];
  if (lines.isEmpty || !_drawn.hasMatch(lines.first.trimLeft())) return null;
  final type = lines.first.trimLeft();
  if (type.startsWith('mindmap') && lines.length > _maxMindmapLines) {
    return null;
  }

  var statements = 0, nodes = 0, links = 0;
  for (final line in lines) {
    for (final statement in line.split(';')) {
      statements++;
      // `a & b --> c & d` is four links, so count what each side expands to.
      // Punctuation inside a label can only make the count too high.
      var before = 0;
      for (final side in statement.split(_link)) {
        final here = '&'.allMatches(side).length + 1;
        nodes += here;
        links += before * here;
        before = here;
      }
    }
  }
  if (statements > _maxLines || nodes > _maxNodes || links > _maxLinks) {
    return null;
  }
  return lines.join('\n');
}
