import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';

/// Every text in [scene], in paint order.
List<String> sceneText(core.RenderScene scene) {
  final out = <String>[];
  void walk(List<core.SceneNode> nodes) {
    for (final node in nodes) {
      switch (node) {
        case core.SceneGroup(:final children):
          walk(children);
        case core.SceneText(:final text) when text.trim().isNotEmpty:
          out.add(text.replaceAll('\n', ' ').trim());
        default:
      }
    }
  }

  walk(scene.nodes);
  return out;
}

/// The most dashes a diagram is drawn with, by the estimate below, which counts
/// a line about twice. Dotted links use 2-pixel dashes, so a hundred of them
/// come to about 110,000. That took a quarter of a second to paint in a release
/// web build, once.
const _maxDashes = 120000;

/// Whether painting [scene] is a bounded amount of work.
///
/// Every dash is cut out of its line one by one while painting. A tiny
/// `stroke-dasharray`, or ordinary dashes on a line stretched by a huge font,
/// makes that endless, and painting cannot be interrupted or caught.
bool isPaintable(core.RenderScene scene) {
  if (!scene.size.width.isFinite || !scene.size.height.isFinite) return false;
  var dashes = 0.0;
  void walk(List<core.SceneNode> nodes) {
    for (final node in nodes) {
      switch (node) {
        case core.SceneGroup(:final children):
          walk(children);
        case core.SceneShape(:final geometry, stroke: final stroke?):
          final pattern = [
            for (final dash in stroke.dash ?? const <double>[])
              if (dash > 0) dash,
          ];
          if (pattern.isEmpty) continue;
          final bounds = core.geometryBounds(geometry);
          final length = 2 * (bounds.width + bounds.height);
          final period = pattern.reduce((a, b) => a + b);
          dashes += length / period * pattern.length;
        default:
      }
    }
  }

  walk(scene.nodes);
  // Written so that NaN is refused too.
  return dashes <= _maxDashes;
}

/// Paints [scene] at its own size, or smaller to fit the width it is given.
///
/// A render object rather than a `LayoutBuilder` in a `FittedBox`, because a
/// chat bubble often sizes itself with `IntrinsicWidth`, which a
/// `LayoutBuilder` does not support.
class DiagramView extends LeafRenderObjectWidget {
  const DiagramView({super.key, required this.scene});

  final core.RenderScene scene;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderDiagram(scene);

  @override
  void updateRenderObject(BuildContext context, RenderDiagram renderObject) =>
      renderObject.scene = scene;
}

class RenderDiagram extends RenderBox {
  RenderDiagram(this._scene);

  core.RenderScene get scene => _scene;
  core.RenderScene _scene;
  set scene(core.RenderScene value) {
    if (identical(value, _scene)) return;
    _scene = value;
    markNeedsLayout();
  }

  Size get _natural => Size(_scene.size.width, _scene.size.height);

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => _natural.width;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _natural.height * math.min(1, width / _natural.width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrainSizeAndAttemptToPreserveAspectRatio(_natural);

  @override
  void performLayout() => size = computeDryLayout(constraints);

  /// Painting a large diagram is slow, so it is not repeated when only the text
  /// around it changes.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final scale = math.min(
      1.0,
      math.min(size.width / _natural.width, size.height / _natural.height),
    );
    if (scale <= 0) return;
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..scale(scale);
    ScenePainter(_scene).paint(canvas, _natural);
    canvas.restore();
  }
}
