import 'package:flutter_driving_api/flutter_driving_api.dart';

/// The element whose pixels are worth comparing before and after [request],
/// or null when the semantics tree can be trusted to show what it did.
///
/// Comparing costs a picture before the action, so it is only for a tap or
/// long press on something that may have no way to show a change in the tree:
/// a node of [seen] with no text and nothing inside it, such as an icon drawn
/// on a canvas, or a widget a find named, which may have no node at all.
ElementRef? elementToWatch(DrivingRequest request, SnapshotReply seen) =>
    switch (request) {
      PointerRequest(
        gesture: Tap() || DoubleTap() || LongPress(),
        :final target,
      ) =>
        switch (target) {
          final WidgetRef ref => ref,
          final SemanticsRef ref => _wordless(seen, (n) => n.ref == ref),
          final LogicalPoint point => _wordless(
            seen,
            (n) => _contains(n.rect, point),
          ),
        },
      ActionRequest(
        :final ref,
        action: DrivingAction.tap || DrivingAction.longPress,
      ) =>
        _wordless(seen, (n) => n.ref == ref),
      PointerRequest() ||
      ActionRequest() ||
      SnapshotRequest() ||
      TypeRequest() ||
      PressRequest() ||
      ScreenshotRequest() ||
      WaitRequest() ||
      FindRequest() => null,
    };

/// The smallest shown node [matches] picks, if it has no text and no shown
/// node inside it.
SemanticsRef? _wordless(
  SnapshotReply seen,
  bool Function(SnapshotNode node) matches,
) {
  final shown = seen.shown;
  int? smallest;
  for (final (i, (:node, indent: _)) in shown.indexed) {
    if (!matches(node)) continue;
    if (smallest == null || _area(node) <= _area(shown[smallest].node)) {
      smallest = i;
    }
  }
  if (smallest == null) return null;
  final (:node, :indent) = shown[smallest];
  final hasChildren =
      smallest + 1 < shown.length && shown[smallest + 1].indent > indent;
  final hasText =
      node.label.isNotEmpty ||
      node.value.isNotEmpty ||
      node.hint.isNotEmpty ||
      node.tooltip.isNotEmpty;
  return hasChildren || hasText ? null : node.ref;
}

double _area(SnapshotNode node) => node.rect.width * node.rect.height;

bool _contains(LogicalRect rect, LogicalPoint point) =>
    point.x >= rect.left &&
    point.x < rect.left + rect.width &&
    point.y >= rect.top &&
    point.y < rect.top + rect.height;
