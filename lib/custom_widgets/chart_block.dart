import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../gpt_markdown.dart';
import 'selectable_adapter.dart';

/// Draws ` ```chart ` fences as bar, line and pie charts.
///
/// ```dart
/// GptMarkdown(reply, blockComponents: const [chartBlock]);
/// ```
///
/// The body is one JSON object:
///
/// ```json
/// {
///   "type": "bar",
///   "title": "Sales by quarter",
///   "labels": ["Q1", "Q2", "Q3"],
///   "series": [
///     {"name": "2025", "values": [12, 18, 9]},
///     {"name": "2026", "values": [15, 21, 14]}
///   ]
/// }
/// ```
///
/// `type` is `bar`, `line` or `pie`. A chart with one series can give
/// `"values"` in place of `"series"`. A chart that is still streaming, or
/// that cannot be read, is shown as a code block.
///
/// `null` in `values` is a gap in a bar or line chart; a pie refuses it. Keys
/// not named here are ignored, and `series` wins over `values`. A pie with more
/// than eight slices is drawn as bars.
const MarkdownBlockComponent chartBlock = MarkdownBlockComponent(
  syntax: FencedBlockSyntax(type: 'chart', opening: '```chart', closing: '```'),
  builder: _buildChart,
);

Widget _buildChart(
  BuildContext context,
  MdCustomBlock node,
  GptMarkdownConfig config,
) {
  final chart = node.closed ? _Chart.tryParse(node.body) : null;
  if (chart == null) {
    return codeBlockWidget(
      context,
      config,
      name: node.type,
      code: node.body,
      closed: node.closed,
    );
  }
  return _ChartView(chart: chart, source: node.body, config: config);
}

enum _ChartType { bar, line, pie }

class _Series {
  const _Series(this.name, this.values);
  final String name;

  /// Null where the chart has a gap.
  final List<double?> values;
}

/// A chart that has passed every check, so drawing it cannot fail.
class _Chart {
  const _Chart(this.type, this.title, this.labels, this.series);

  /// Well above the largest chart the limits below allow.
  static const _maxSource = 40000;
  static const _maxLabels = 200;
  static const _maxSeries = 8;

  final _ChartType type;
  final String title;
  final List<String> labels;
  final List<_Series> series;

  /// The chart in [source], or null when it is not one that can be drawn.
  static _Chart? tryParse(String source) {
    if (source.length > _maxSource) return null;
    final Object? json;
    try {
      json = jsonDecode(source);
    } catch (_) {
      // Not only FormatException: very deep nesting overflows the stack, which
      // each platform reports with an error of its own.
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    var type = _ChartType.values.asNameMap()[json['type']];
    final title = json['title'];
    final rawLabels = json['labels'];
    if (type == null || rawLabels is! List || rawLabels.isEmpty) return null;
    if (rawLabels.length > _maxLabels) return null;
    if (title != null && title is! String) return null;
    final labels = <String>[];
    for (final label in rawLabels) {
      if (label is! String && label is! num) return null;
      labels.add(_clean('$label'));
    }

    final rawSeries =
        json['series'] ??
        [
          {'values': json['values']},
        ];
    if (rawSeries is! List || rawSeries.isEmpty) return null;
    if (rawSeries.length > _maxSeries) return null;
    final series = <_Series>[];
    for (final item in rawSeries) {
      if (item is! Map<String, Object?>) return null;
      final name = item['name'];
      final values = item['values'];
      if (name != null && name is! String) return null;
      if (values is! List || values.length != labels.length) return null;
      final numbers = <double?>[];
      for (final value in values) {
        if (value == null) {
          numbers.add(null);
          continue;
        }
        // Past this, sums and axis steps stop being finite or exact.
        if (value is! num || !(value.abs() < 1e15)) return null;
        numbers.add(value.toDouble());
      }
      series.add(_Series(name is String ? _clean(name) : '', numbers));
    }

    if (series.every((s) => s.values.every((v) => v == null))) return null;

    if (type == _ChartType.pie) {
      final values = series.first.values;
      if (series.length != 1) return null;
      if (values.any((v) => v == null || v < 0)) return null;
      if (values.every((v) => v == 0)) return null;
      // More slices than there are distinct colours read better as bars.
      if (values.length > _maxSeries) type = _ChartType.bar;
    }
    return _Chart(type, title is String ? _clean(title) : '', labels, series);
  }

  /// What a screen reader says: the title, then the values.
  String get description {
    const spoken = 40;
    final out = StringBuffer('${type.name} chart');
    if (title.isNotEmpty) out.write(', $title');
    var left = spoken;
    for (final s in series) {
      if (left <= 0) break;
      out.write('. ');
      if (s.name.isNotEmpty) out.write('${s.name}: ');
      final count = math.min(left, labels.length);
      out.write(
        [
          for (var i = 0; i < count; i++)
            if (s.values[i] case final value?) '${labels[i]} ${_plain(value)}',
        ].join(', '),
      );
      left -= count;
    }
    return out.toString();
  }
}

/// Eight colours in a fixed order chosen so that neighbours stay apart for
/// colour-blind readers too, stepped separately for light and dark surfaces.
const _lightColors = [
  Color(0xFF257DE0),
  Color(0xFFF47230),
  Color(0xFF00B894),
  Color(0xFFF2A600),
  Color(0xFFEE7FAC),
  Color(0xFF008A17),
  Color(0xFF6A4CE2),
  Color(0xFFEC4647),
];
const _darkColors = [
  Color(0xFF338CED),
  Color(0xFFE76624),
  Color(0xFF00A888),
  Color(0xFFD28E05),
  Color(0xFFE24D8B),
  Color(0xFF0AAC23),
  Color(0xFF9887EF),
  Color(0xFFEB6263),
];

class _ChartView extends StatelessWidget {
  const _ChartView({
    required this.chart,
    required this.source,
    required this.config,
  });

  /// A chart fills a phone's width and stops growing here on a wide screen.
  static const _maxWidth = 560.0;

  final _Chart chart;
  final String source;
  final GptMarkdownConfig config;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = config.style ?? DefaultTextStyle.of(context).style;
    final ink = base.color ?? scheme.onSurface;
    final fontSize = (base.fontSize ?? 14) * 0.85;
    final small = base.copyWith(
      fontSize: fontSize,
      fontWeight: FontWeight.normal,
      height: 1.2,
      color: ink.withValues(alpha: ink.a * 0.75),
    );
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale(fontSize) * 1.2;
    final pie = chart.type == _ChartType.pie;
    final palette = scheme.brightness == Brightness.dark
        ? _darkColors
        : _lightColors;
    final colors = !pie && chart.series.length == 1
        ? [scheme.primary]
        : palette;
    final legend = pie ? _slices() : [for (final s in chart.series) s.name];

    return SelectableAdapter(
      selectedText: '```chart\n$source\n```',
      child: Semantics(
        container: true,
        image: true,
        label: chart.description,
        excludeSemantics: true,
        child: Directionality(
          textDirection: config.textDirection,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (chart.title.isNotEmpty)
                    Text(
                      chart.title,
                      style: base.copyWith(fontWeight: FontWeight.w600),
                    ),
                  CustomPaint(
                    size: Size(_maxWidth, pie ? 184 : 180 + 4 * line),
                    painter: _ChartPainter(
                      chart: chart,
                      colors: colors,
                      gridColor: ink.withValues(alpha: ink.a * 0.15),
                      labelStyle: small,
                      scaler: scaler,
                      direction: config.textDirection,
                    ),
                  ),
                  if (legend.length > 1 && legend.any((s) => s.isNotEmpty) ||
                      pie)
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < legend.length; i++)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              SizedBox.square(
                                dimension: 9,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colors[i],
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                              Flexible(child: Text(legend[i], style: small)),
                            ],
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A pie's legend carries its numbers, so no slice needs a label inside.
  List<String> _slices() {
    final values = chart.series.first.values.nonNulls.toList();
    final total = values.fold(0.0, (sum, v) => sum + v);
    return [
      for (var i = 0; i < values.length; i++)
        '${chart.labels[i]}  ${_plain(values[i])} '
            '(${_plain((values[i] / total * 1000).round() / 10)}%)',
    ];
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.chart,
    required this.colors,
    required this.gridColor,
    required this.labelStyle,
    required this.scaler,
    required this.direction,
  });

  final _Chart chart;
  final List<Color> colors;
  final Color gridColor;
  final TextStyle labelStyle;
  final TextScaler scaler;
  final TextDirection direction;

  TextPainter _text(String text, {double maxWidth = double.infinity}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: direction,
      textAlign: TextAlign.center,
      textScaler: scaler,
    )..layout();
    if (painter.width <= maxWidth) return painter;
    // A word wider than the space is cut short, not split over two lines.
    painter
      ..maxLines = painter.minIntrinsicWidth > maxWidth ? 1 : 2
      ..ellipsis = '\u2026'
      ..layout(maxWidth: maxWidth);
    return painter;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (chart.type == _ChartType.pie) {
      _paintPie(canvas, size);
    } else {
      _paintAxes(canvas, size);
    }
  }

  void _paintPie(Canvas canvas, Size size) {
    final values = chart.series.first.values.nonNulls.toList();
    final total = values.fold(0.0, (sum, v) => sum + v);
    final radius = size.shortestSide / 2;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    // The gap between slices, as an angle at the rim.
    final gap = 2 / radius;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * 2 * math.pi;
      final paint = Paint()..color = colors[i];
      if (values[i] == total) {
        canvas.drawOval(rect, paint);
      } else if (sweep > 0) {
        final inset = sweep > gap * 2 ? gap : 0.0;
        canvas.drawArc(rect, start + inset / 2, sweep - inset, true, paint);
      }
      start += sweep;
    }
  }

  void _paintAxes(Canvas canvas, Size size) {
    final bars = chart.type == _ChartType.bar;
    final axis = _Axis.around([
      for (final s in chart.series) ...s.values.nonNulls,
      // A bar's length is its value, so bars always start from zero.
      if (bars) 0,
    ]);
    final ticks = [for (final tick in axis.ticks) _text(axis.format(tick))];
    final line = ticks.first.height;
    final left = ticks.fold(0.0, (w, t) => math.max(w, t.width)) + 8;
    // Room for a value above the highest bar and two lines of labels below.
    final plot = Rect.fromLTRB(
      math.min(left, size.width / 2),
      line * 1.2,
      size.width,
      size.height - line * 2 - 6,
    );
    double y(double value) =>
        plot.bottom - (value - axis.min) / (axis.max - axis.min) * plot.height;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < ticks.length; i++) {
      final at = y(axis.ticks[i]);
      canvas.drawLine(Offset(plot.left, at), Offset(plot.right, at), grid);
      ticks[i].paint(
        canvas,
        Offset(plot.left - 8 - ticks[i].width, at - ticks[i].height / 2),
      );
    }

    final band = plot.width / chart.labels.length;
    if (bars) {
      _paintBars(canvas, plot, band, y);
    } else {
      _paintLines(canvas, plot, band, y);
    }
    _paintLabels(canvas, size, plot, band, wrap: bars && band >= line * 2.5);
    for (final tick in ticks) {
      tick.dispose();
    }
  }

  void _paintBars(
    Canvas canvas,
    Rect plot,
    double band,
    double Function(double) y,
  ) {
    final count = chart.series.length;
    final slot = math.min(26.0, band * 0.75 / count);
    final width = slot > 4 ? slot - 2 : slot;
    final zero = y(0);
    final values = <TextPainter?>[
      if (count == 1)
        for (final value in chart.series.first.values)
          value == null ? null : _text(_short(value)),
    ];
    final showValues = values.nonNulls.every((t) => t.width <= band - 4);
    for (var s = 0; s < count; s++) {
      final paint = Paint()..color = colors[s];
      for (var i = 0; i < chart.labels.length; i++) {
        final value = chart.series[s].values[i];
        if (value == null) continue;
        final center =
            plot.left + band * (i + 0.5) + slot * (s - (count - 1) / 2);
        final top = math.min(y(value), zero);
        final bottom = math.max(y(value), zero);
        final radius = Radius.circular(math.min(4, (bottom - top) / 2));
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            center - width / 2,
            top,
            center + width / 2,
            bottom,
            topLeft: value >= 0 ? radius : Radius.zero,
            topRight: value >= 0 ? radius : Radius.zero,
            bottomLeft: value < 0 ? radius : Radius.zero,
            bottomRight: value < 0 ? radius : Radius.zero,
          ),
          paint,
        );
        // A value below zero is left to the axis: its label would sit on the
        // category names.
        final label = count == 1 && showValues && value >= 0 ? values[i] : null;
        label?.paint(
          canvas,
          Offset(center - label.width / 2, top - label.height),
        );
      }
    }
    for (final value in values.nonNulls) {
      value.dispose();
    }
  }

  void _paintLines(
    Canvas canvas,
    Rect plot,
    double band,
    double Function(double) y,
  ) {
    for (var s = 0; s < chart.series.length; s++) {
      final values = chart.series[s].values;
      final color = Paint()..color = colors[s];
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) continue;
        final point = Offset(plot.left + band * (i + 0.5), y(value));
        final starts = i == 0 || values[i - 1] == null;
        final ends = i == values.length - 1 || values[i + 1] == null;
        starts
            ? path.moveTo(point.dx, point.dy)
            : path.lineTo(point.dx, point.dy);
        // Crowded points go without dots, except one between two gaps, which
        // has no line to show it.
        if (band >= 16 || (starts && ends)) {
          canvas.drawCircle(point, 3.5, color);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[s]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  /// The names under the plot. With [wrap] every one is shown, over two lines
  /// if needed; otherwise only as many as fit side by side.
  void _paintLabels(
    Canvas canvas,
    Size size,
    Rect plot,
    double band, {
    required bool wrap,
  }) {
    var every = 1;
    var maxWidth = band - 4;
    if (!wrap) {
      var widest = 0.0;
      for (final label in chart.labels) {
        final painter = _text(label);
        widest = math.max(widest, painter.width);
        painter.dispose();
      }
      widest = math.min(widest, 96);
      every = math.max(1, ((widest + 8) / band).ceil());
      maxWidth = math.max(widest, band - 8);
    }
    for (var i = 0; i < chart.labels.length; i += every) {
      final painter = _text(chart.labels[i], maxWidth: maxWidth);
      final center = plot.left + band * (i + 0.5);
      final last = math.max(0.0, size.width - painter.width);
      painter.paint(
        canvas,
        Offset((center - painter.width / 2).clamp(0.0, last), plot.bottom + 6),
      );
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      !identical(old.chart, chart) ||
      old.colors.first != colors.first ||
      old.colors.length != colors.length ||
      old.gridColor != gridColor ||
      old.labelStyle != labelStyle ||
      old.scaler != scaler ||
      old.direction != direction;
}

/// A value axis with round steps that covers every value.
class _Axis {
  const _Axis._(this.min, this.max, this.step);

  factory _Axis.around(List<double> values) {
    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    final size = math.max(high.abs(), low.abs());
    if (high - low <= math.max(size * 1e-9, _tiny)) {
      // One flat value: give it room on both sides.
      final room = size <= _tiny ? 1.0 : size / 2;
      if (low.abs() > _tiny) low -= room;
      high += room;
    }
    final rough = (high - low) / 4;
    final power = math
        .pow(10, (math.log(rough) / math.ln10).floor())
        .toDouble();
    final step =
        power *
        const [
          1.0,
          2.0,
          5.0,
          10.0,
        ].firstWhere((m) => m * power >= rough * 0.999, orElse: () => 10);
    return _Axis._(
      (low / step + 1e-9).floor() * step,
      (high / step - 1e-9).ceil() * step,
      step,
    );
  }

  /// Differences below this are drawn as none: no axis label could show them,
  /// and a step this small can round to zero.
  static const _tiny = 1e-9;

  final double min;
  final double max;
  final double step;

  List<double> get ticks => [
    for (var i = 0; i <= ((max - min) / step).round(); i++) min + i * step,
  ];

  /// Every tick in one unit, with just the decimals the step needs.
  String format(double tick) {
    final (unit, suffix) = _unit(math.max(min.abs(), max.abs()));
    final decimals = -(math.log(step / unit) / math.ln10 + 1e-9).floor();
    final text = (tick / unit).toStringAsFixed(decimals.clamp(0, 12));
    return double.parse(text) == 0 ? '0' : '$text$suffix';
  }
}

(double, String) _unit(double size) => switch (size) {
  >= 1e12 => (1e12, 'T'),
  >= 1e9 => (1e9, 'B'),
  >= 1e6 => (1e6, 'M'),
  >= 1e4 => (1e3, 'K'),
  _ => (1, ''),
};

/// [text] with broken emoji halves replaced, which Flutter refuses to draw.
String _clean(String text) => String.fromCharCodes([
  for (final rune in text.runes)
    rune >= 0xD800 && rune <= 0xDFFF ? 0xFFFD : rune,
]);

/// [value] as it was written: no trailing `.0`.
String _plain(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

/// [value] short enough to sit on a bar.
String _short(double value) {
  final (unit, suffix) = _unit(value.abs());
  if (unit == 1) return _plain(value);
  return '${_plain((value / unit * 10).round() / 10)}$suffix';
}
