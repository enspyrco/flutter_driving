import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

import 'semantics_snapshot.dart';

/// Finds widgets in the element tree and remembers the last results, which
/// [WidgetRef]s index.
class WidgetFinder {
  List<Element> _lastFound = const [];

  Found find(FindBy by) {
    final matches = <({Element element, String? text, Rect? rect})>[];
    for (final element in _allElements()) {
      if (_matches(element.widget, by) case (true, final String? text)) {
        final rect = windowRect(element);
        // A Text builds a RichText that draws its text: one render object.
        final repeat = matches.any(
          (m) =>
              m.text == text && m.element.renderObject == element.renderObject,
        );
        if (!repeat) matches.add((element: element, text: text, rect: rect));
      }
    }
    _lastFound = [for (final m in matches) m.element];
    return Found([
      for (final (index, m) in matches.indexed)
        FoundWidget(
          ref: WidgetRef.index(index),
          type: m.element.widget.runtimeType.toString(),
          rect: switch (m.rect) {
            final Rect r => logicalRect(r),
            null => null,
          },
          text: m.text,
          key: _keyText(m.element.widget.key),
        ),
    ]);
  }

  /// The element [ref] names, or null when the last find had no such result
  /// or it has since left the tree.
  Element? lookUp(WidgetRef ref) {
    if (ref.index >= _lastFound.length) return null;
    final element = _lastFound[ref.index];
    return element.mounted ? element : null;
  }

  /// Whether any text widget showing in the window contains [text].
  bool showsText(String text) => _allElements().any(
    (e) =>
        (_textOf(e.widget)?.contains(text) ?? false) && windowRect(e) != null,
  );
}

Iterable<Element> _allElements() sync* {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  final stack = <Element>[root];
  while (stack.isNotEmpty) {
    final element = stack.removeLast();
    yield element;
    final children = <Element>[];
    element.visitChildElements(children.add);
    stack.addAll(children.reversed);
  }
}

(bool, String?) _matches(Widget widget, FindBy by) => switch (by) {
  ByText(:final text, :final exact) => switch (_textOf(widget)) {
    final String shown => (exact ? shown == text : shown.contains(text), shown),
    null => (false, null),
  },
  ByType(:final type) => (
    widget.runtimeType.toString() == type,
    _textOf(widget),
  ),
  ByKey(:final key) => (_keyText(widget.key) == key, _textOf(widget)),
};

String? _textOf(Widget widget) => switch (widget) {
  Text(:final data?) => data,
  Text(:final textSpan?) => textSpan.toPlainText(),
  RichText(:final text) => text.toPlainText(),
  EditableText(:final controller) => controller.text,
  _ => null,
};

String? _keyText(Key? key) => switch (key) {
  null => null,
  ValueKey<Object?>(:final value) => '$value',
  ObjectKey(:final value) => '$value',
  GlobalObjectKey(:final value) => '$value',
  final Key other => '$other',
};

/// The part of [element]'s render box that shows in the window, in logical
/// pixels. Null when it has none laid out, or none showing: clipped away by
/// an ancestor (a row a list keeps built outside its viewport) or not
/// painted at all (inside an `Offstage`).
Rect? windowRect(Element element) {
  final renderObject = element.renderObject;
  if (renderObject is! RenderBox ||
      !renderObject.attached ||
      !renderObject.hasSize) {
    return null;
  }
  var shown = renderObject.localToGlobal(Offset.zero) & renderObject.size;
  RenderObject child = renderObject;
  for (var parent = child.parent; parent != null; parent = parent.parent) {
    if (!parent.paintsChild(child)) return null;
    if (parent.describeApproximatePaintClip(child) case final Rect clip) {
      shown = shown.intersect(
        MatrixUtils.transformRect(parent.getTransformTo(null), clip),
      );
    }
    if (shown.width <= 0 || shown.height <= 0) return null;
    child = parent;
  }
  return shown;
}
