# gpt_markdown_mermaid

Draws [Mermaid](https://mermaid.js.org) diagrams in
[gpt_markdown](https://pub.dev/packages/gpt_markdown) replies. Drawing is
native, through [mermaid_flutter](https://pub.dev/packages/mermaid_flutter),
with no WebView.

```dart
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown_mermaid/gpt_markdown_mermaid.dart';

GptMarkdown(reply, blockComponents: const [mermaidBlock])
```

A ` ```mermaid ` fence in the reply is now a diagram, for the types a model's
answers use: flowchart, sequence, class, state, ER, pie, mind map, timeline and
git graph.

- **Streaming.** The source is shown as a code block until the closing fence
  arrives, then the diagram replaces it.
- **Errors.** A source that cannot be drawn stays a code block, through your
  own `codeBuilder` if you set one.
- **Limits.** Layout runs on the UI thread, so a diagram that could stall the
  app stays a code block too: more than 100 lines, 100 links or 10,000
  characters, or a mind map over 40 lines. `a & b --> c & d` counts as four
  links. So does one whose dashed lines are cut into a very large number of
  dashes, such as by a tiny `stroke-dasharray`. Other Mermaid types, Gantt charts among them, are always shown as code.
- **Size.** A diagram wider than the reply shrinks to fit. On a phone, ask your
  model for top-to-bottom flowcharts: a long left-to-right one gets too small to
  read.
- **Look.** The diagram has no background of its own, and light text in the
  reply selects Mermaid's dark theme. Themes and settings in the source (front
  matter, `%%{init}%%`) are ignored.
- **Accessibility.** A screen reader hears the text in the diagram. Selecting a
  diagram copies its Markdown.

## Why a separate package

Mermaid adds about 870 KB of compressed code to a web app, and 226 KB of fonts,
so gpt_markdown does not depend on it. `mermaid_flutter` is also still before
1.0; this package keeps its changes away from gpt_markdown.

## Licences

This package is BSD 3-Clause, like gpt_markdown. What it adds to an app is not
all under one licence, and not all MIT:

| What | Licence |
|---|---|
| `mermaid_flutter`, `mermaid_core`, `katex_dart`, `path_parsing` | MIT |
| Layout code from `dart_dagre`, inside `mermaid_core` | Apache-2.0 |
| `elk`, a layout engine | MIT, except files translated from the Eclipse Layout Kernel: some are EPL-2.0 or GPL-3.0-or-later, and some are EPL-2.0 only |
| `meta` | BSD 3-Clause |
| Recursive font, in `mermaid_flutter` | SIL Open Font License 1.1 |
| KaTeX fonts, in `mermaid_core` | SIL Open Font License 1.1 |

`mermaid_core` always includes `elk`, also when a diagram uses another layout.
See `elk`'s [licence](https://pub.dev/packages/elk/license) and the headers of
its [source files](https://github.com/orestesgaolin/mermaid). EPL-2.0 has terms
for apps that ship the code, such as saying where its source can be found, so
check them against your own licence policy.
