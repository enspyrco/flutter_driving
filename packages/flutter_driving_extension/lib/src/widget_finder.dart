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
        // A Text builds a RichText with the same text in the same place.
        final repeat = matches.any(
          (m) => m.text == text && m.rect == rect && rect != null,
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

  /// Whether any text widget on screen contains [text].
  bool showsText(String text) =>
      _allElements().any((e) => _textOf(e.widget)?.contains(text) ?? false);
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

/// Where [element]'s render box is in the window, in logical pixels, or null
/// when it has none laid out.
Rect? windowRect(Element element) {
  final renderObject = element.renderObject;
  if (renderObject is! RenderBox ||
      !renderObject.attached ||
      !renderObject.hasSize) {
    return null;
  }
  return renderObject.localToGlobal(Offset.zero) & renderObject.size;
}
