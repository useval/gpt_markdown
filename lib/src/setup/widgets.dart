/// The widget setup adds to an app whose theme gpt_markdown can read.
const plainWidget = r'''
import 'package:flutter/widgets.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// An AI answer written in Markdown, shown in the app's own theme.
class MarkdownAnswer extends StatelessWidget {
  const MarkdownAnswer(this.text, {super.key, this.isStreaming = false});

  /// All of the answer received so far.
  final String text;

  /// Whether more of it is still coming.
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    return GptMarkdown(text, isStreaming: isStreaming);
  }
}
''';

/// The same for an app whose theme is from package:flutter/material.dart.
const materialWidget = r'''
import 'package:flutter/material.dart' as app;
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

/// An AI answer written in Markdown, shown in the app's own theme.
class MarkdownAnswer extends StatelessWidget {
  const MarkdownAnswer(this.text, {super.key, this.isStreaming = false});

  /// All of the answer received so far.
  final String text;

  /// Whether more of it is still coming.
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _markdownTheme(app.Theme.of(context)),
      child: GptMarkdown(text, isStreaming: isStreaming),
    );
  }
}

/// gpt_markdown reads its colours and text styles from material_ui, and this app's theme is from
/// package:flutter/material.dart. Once the app uses material_ui, this and the Theme above can go.
ThemeData _markdownTheme(app.ThemeData theme) {
  final colors = theme.colorScheme;
  final text = theme.textTheme;
  return ThemeData(
    platform: theme.platform,
    colorScheme: ColorScheme(
      brightness: colors.brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      secondary: colors.secondary,
      onSecondary: colors.onSecondary,
      tertiaryContainer: colors.tertiaryContainer,
      onTertiaryContainer: colors.onTertiaryContainer,
      error: colors.error,
      onError: colors.onError,
      surface: colors.surface,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceVariant,
      surfaceContainer: colors.surfaceContainer,
      surfaceContainerHighest: colors.surfaceContainerHighest,
      inverseSurface: colors.inverseSurface,
      onInverseSurface: colors.onInverseSurface,
      outline: colors.outline,
      outlineVariant: colors.outlineVariant,
    ),
    textTheme: TextTheme(
      headlineLarge: text.headlineLarge,
      headlineMedium: text.headlineMedium,
      headlineSmall: text.headlineSmall,
      titleLarge: text.titleLarge,
      titleMedium: text.titleMedium,
      titleSmall: text.titleSmall,
      bodyMedium: text.bodyMedium,
    ),
  );
}
''';
