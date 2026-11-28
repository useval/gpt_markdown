import 'package:material_ui/material_ui.dart';

/// Wraps [child] in a transparent [Material] when [context] has none above
/// it, so every Material widget the document builds (checkboxes, radios,
/// buttons, ink effects) finds the ancestor it needs.
///
/// When a [Material] is already above, [child] is returned unchanged and ink
/// keeps painting on the app's own surface. The added [Material] paints
/// nothing and keeps the surrounding [DefaultTextStyle], so the document
/// looks the same with or without it.
Widget withMaterialAncestor(BuildContext context, Widget child) {
  if (Material.maybeOf(context) != null) {
    return child;
  }
  return Material(
    type: MaterialType.transparency,
    textStyle: DefaultTextStyle.of(context).style,
    child: child,
  );
}
