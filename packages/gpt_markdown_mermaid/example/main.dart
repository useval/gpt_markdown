import 'package:flutter/widgets.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown_mermaid/gpt_markdown_mermaid.dart';

const reply = '''
The request goes through the cache first:

```mermaid
flowchart TD
  A[Request] --> B{In cache?}
  B -->|yes| C[Return it]
  B -->|no| D[Fetch and store]
  D --> C
```
''';

void main() => runApp(
  const Directionality(
    textDirection: TextDirection.ltr,
    child: GptMarkdown(reply, blockComponents: [mermaidBlock]),
  ),
);
