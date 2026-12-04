import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

/// The semantics tree of the app's first view, kept switched on once asked
/// for, read with each node's rect in window coordinates.
class SemanticsReader {
  SemanticsHandle? _handle;

  RenderView get _view => WidgetsBinding.instance.renderViews.first;

  /// Turns semantics on, and waits for a frame to build the tree when it was
  /// off.
  Future<void> ensureOn() async {
    if (_handle != null) return;
    _handle = SemanticsBinding.instance.ensureSemantics();
    final binding = WidgetsBinding.instance;
    binding.scheduleFrame();
    await binding.endOfFrame;
  }

  SemanticsOwner? get _owner => _view.owner?.semanticsOwner;

  /// Every node to report, depth first in traversal order, with its depth and
  /// rect in logical window pixels.
  List<({SemanticsNode node, int depth, Rect rect})> walk() {
    final root = _owner?.rootSemanticsNode;
    if (root == null) return const [];
    final devicePixelRatio = _view.flutterView.devicePixelRatio;
    final found = <({SemanticsNode node, int depth, Rect rect})>[];
    void visit(SemanticsNode node, Matrix4 parentTransform, int depth) {
      final transform = node.transform == null
          ? parentTransform
          : parentTransform.multiplied(node.transform!);
      final physical = MatrixUtils.transformRect(transform, node.rect);
      found.add((
        node: node,
        depth: depth,
        rect: Rect.fromLTRB(
          physical.left / devicePixelRatio,
          physical.top / devicePixelRatio,
          physical.right / devicePixelRatio,
          physical.bottom / devicePixelRatio,
        ),
      ));
      if (node.mergeAllDescendantsIntoThisNode) return;
      for (final child in node.debugListChildrenInOrder(
        DebugSemanticsDumpOrder.traversalOrder,
      )) {
        visit(child, transform, depth + 1);
      }
    }

    visit(root, Matrix4.identity(), 0);
    return found;
  }

  /// The node with [ref]'s id and its window rect, or null when it is gone.
  ({SemanticsNode node, Rect rect})? lookUp(SemanticsRef ref) {
    for (final entry in walk()) {
      if (entry.node.id == ref.id) return (node: entry.node, rect: entry.rect);
    }
    return null;
  }

  /// Performs [action] on [ref]'s node, as an accessibility service would.
  void perform(SemanticsRef ref, ui.SemanticsAction action) =>
      _owner?.performAction(ref.id, action);

  /// The tree without hidden nodes: a scroll view's cache keeps rows built
  /// outside its viewport, and listing them would show far more than the
  /// screen does.
  SnapshotReply snapshot() => SnapshotReply([
    for (final (:node, :depth, :rect) in walk())
      if (!node.getSemanticsData().flagsCollection.isHidden)
        _describe(node, depth, rect),
  ]);

  /// Whether any node a snapshot would list has a label, value, hint or
  /// tooltip containing [text].
  bool showsText(String text) => walk().any((entry) {
    final data = entry.node.getSemanticsData();
    if (data.flagsCollection.isHidden) return false;
    return data.label.contains(text) ||
        data.value.contains(text) ||
        data.hint.contains(text) ||
        data.tooltip.contains(text);
  });

  void dispose() {
    _handle?.dispose();
    _handle = null;
  }
}

SnapshotNode _describe(SemanticsNode node, int depth, Rect rect) {
  final data = node.getSemanticsData();
  final flags = data.flagsCollection;
  return SnapshotNode(
    ref: SemanticsRef.id(node.id),
    depth: depth,
    rect: logicalRect(rect),
    roles: [
      if (flags.isButton) NodeRole.button,
      if (flags.isLink) NodeRole.link,
      if (flags.isTextField) NodeRole.textField,
      if (flags.isHeader) NodeRole.header,
      if (flags.isImage) NodeRole.image,
      if (flags.isSlider) NodeRole.slider,
      if (flags.isChecked != ui.CheckedState.none)
        flags.isInMutuallyExclusiveGroup ? NodeRole.radio : NodeRole.checkbox,
      if (flags.isToggled != ui.Tristate.none) NodeRole.toggle,
      if (data.role == ui.SemanticsRole.tab) NodeRole.tab,
      if (data.role == ui.SemanticsRole.menuItem) NodeRole.menuItem,
      if (flags.isLiveRegion) NodeRole.liveRegion,
      if (data.hasAction(ui.SemanticsAction.scrollUp) ||
          data.hasAction(ui.SemanticsAction.scrollDown) ||
          data.hasAction(ui.SemanticsAction.scrollLeft) ||
          data.hasAction(ui.SemanticsAction.scrollRight))
        NodeRole.scrollable,
    ],
    label: data.label,
    value: data.value,
    hint: data.hint,
    tooltip: data.tooltip,
    actions: [
      for (final action in DrivingAction.values)
        if (data.hasAction(semanticsActionFor(action))) action,
    ],
    states: [
      if (flags.isChecked == ui.CheckedState.isTrue) NodeState.checked,
      if (flags.isChecked == ui.CheckedState.mixed) NodeState.mixed,
      if (flags.isToggled == ui.Tristate.isTrue) NodeState.on,
      if (flags.isSelected == ui.Tristate.isTrue) NodeState.selected,
      if (flags.isFocused == ui.Tristate.isTrue) NodeState.focused,
      if (flags.isEnabled == ui.Tristate.isFalse) NodeState.disabled,
      if (flags.isExpanded == ui.Tristate.isTrue) NodeState.expanded,
      if (flags.isExpanded == ui.Tristate.isFalse) NodeState.collapsed,
      if (flags.isObscured) NodeState.obscured,
      if (flags.isReadOnly) NodeState.readOnly,
      if (flags.isMultiline) NodeState.multiline,
      if (flags.isHidden) NodeState.hidden,
    ],
  );
}

/// The framework's action for a client's.
ui.SemanticsAction semanticsActionFor(DrivingAction action) => switch (action) {
  DrivingAction.tap => ui.SemanticsAction.tap,
  DrivingAction.longPress => ui.SemanticsAction.longPress,
  DrivingAction.scrollUp => ui.SemanticsAction.scrollUp,
  DrivingAction.scrollDown => ui.SemanticsAction.scrollDown,
  DrivingAction.scrollLeft => ui.SemanticsAction.scrollLeft,
  DrivingAction.scrollRight => ui.SemanticsAction.scrollRight,
  DrivingAction.increase => ui.SemanticsAction.increase,
  DrivingAction.decrease => ui.SemanticsAction.decrease,
  DrivingAction.showOnScreen => ui.SemanticsAction.showOnScreen,
  DrivingAction.focus => ui.SemanticsAction.focus,
  DrivingAction.dismiss => ui.SemanticsAction.dismiss,
  DrivingAction.copy => ui.SemanticsAction.copy,
  DrivingAction.cut => ui.SemanticsAction.cut,
  DrivingAction.paste => ui.SemanticsAction.paste,
  DrivingAction.expand => ui.SemanticsAction.expand,
  DrivingAction.collapse => ui.SemanticsAction.collapse,
};

LogicalRect logicalRect(Rect rect) =>
    LogicalRect(rect.left, rect.top, rect.width, rect.height);
