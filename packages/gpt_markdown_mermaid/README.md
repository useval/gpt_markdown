# gpt_markdown_mermaid

Draws [Mermaid](https://mermaid.js.org) diagrams in
[gpt_markdown](https://pub.dev/packages/gpt_markdown) replies: flowcharts,
sequence, class, state, ER, Gantt, pie, mind map and more. Drawing is native,
through [mermaid_flutter](https://pub.dev/packages/mermaid_flutter), with no
WebView.

```dart
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown_mermaid/gpt_markdown_mermaid.dart';

GptMarkdown(reply, blockComponents: const [mermaidBlock])
```

Any ` ```mermaid ` fence in the reply is now a diagram.

- **Streaming.** The source is shown as a code block until the closing fence
  arrives, then the diagram replaces it.
- **Errors.** A source that cannot be drawn stays a code block, through your
  own `codeBuilder` if you set one. So does one longer than 10,000 characters,
  because layout runs on the UI thread.
- **Size.** A diagram wider than the reply shrinks to fit. On a phone, ask your
  model for top-to-bottom flowcharts: a long left-to-right one gets too small to
  read.
- **Dark mode.** Light text in the reply selects Mermaid's dark theme. A
  `theme` in the diagram's source wins.
- **Accessibility.** Screen readers reach each node by its label. Selecting a
  diagram copies its Markdown.

## Why a separate package

Mermaid adds about 870 KB of compressed code to a web app, and 226 KB of fonts,
so gpt_markdown does not depend on it. `mermaid_flutter` is also still before
1.0; this package keeps its changes away from gpt_markdown.

## Licences

This package is BSD 3-Clause, like gpt_markdown. What it pulls in:

| Package | Licence |
|---|---|
| `mermaid_flutter`, `mermaid_core`, `katex_dart` | MIT |
| `path_parsing` | MIT |
| Recursive font, bundled by `mermaid_flutter` | SIL Open Font License 1.1 |
| `elk`, the layout engine | MIT, except files translated from the Eclipse Layout Kernel, which are EPL-2.0 or GPL-3.0-or-later |

EPL-2.0 asks an app that ships that code to say where its source can be found.
The source is the [`elk` package](https://pub.dev/packages/elk). Its licence
text is part of the page Flutter's `showLicensePage` builds. Check this against
your own licence policy.
