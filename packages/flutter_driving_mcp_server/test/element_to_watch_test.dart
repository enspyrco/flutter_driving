import 'package:flutter_driving_api/flutter_driving_api.dart';
import 'package:flutter_driving_mcp_server/src/element_to_watch.dart';
import 'package:test/test.dart';

void main() {
  SnapshotNode node(
    int id,
    int depth,
    LogicalRect rect, {
    String label = '',
    String tooltip = '',
  }) => SnapshotNode(
    ref: SemanticsRef.id(id),
    depth: depth,
    rect: rect,
    label: label,
    tooltip: tooltip,
    actions: const [DrivingAction.tap],
  );

  // s1 holds everything; s2 is a drawn star, s3 a labelled button, s4 a
  // tooltip-only one, and s5 a wordless region around the labelled s6.
  final seen = SnapshotReply([
    node(1, 0, const LogicalRect(0, 0, 800, 600)),
    node(2, 1, const LogicalRect(10, 10, 32, 32)),
    node(3, 1, const LogicalRect(60, 10, 32, 32), label: 'Save'),
    node(4, 1, const LogicalRect(110, 10, 32, 32), tooltip: 'Search'),
    node(5, 1, const LogicalRect(10, 100, 200, 100)),
    node(6, 2, const LogicalRect(20, 110, 50, 20), label: 'Row'),
  ]);

  PointerRequest pointer(Target target, [Gesture gesture = const Tap()]) =>
      PointerRequest(gesture: gesture, target: target);
  final star = SemanticsRef.id(2);

  test('watches a tapped node with no text and nothing inside it', () {
    expect(elementToWatch(pointer(star), seen), star);
    expect(elementToWatch(pointer(star, const DoubleTap()), seen), star);
    expect(elementToWatch(pointer(star, const LongPress()), seen), star);
    expect(elementToWatch(ActionRequest(star, DrivingAction.tap), seen), star);
  });

  test('watches the wordless node under a tapped point', () {
    expect(elementToWatch(pointer(const LogicalPoint(26, 26)), seen), star);
    expect(elementToWatch(pointer(const LogicalPoint(76, 26)), seen), isNull);
    expect(elementToWatch(pointer(const LogicalPoint(500, 500)), seen), isNull);
    expect(elementToWatch(pointer(const LogicalPoint(900, 900)), seen), isNull);
  });

  test('does not watch a node with text, or one with nodes inside it', () {
    for (final id in [1, 3, 4, 5, 6]) {
      expect(
        elementToWatch(pointer(SemanticsRef.id(id)), seen),
        isNull,
        reason: 's$id',
      );
    }
  });

  test('does not watch a node the last snapshot did not show', () {
    expect(elementToWatch(pointer(SemanticsRef.id(99)), seen), isNull);
  });

  test('watches any widget a find named, since it may have no node', () {
    final widget = WidgetRef.index(0);
    expect(elementToWatch(pointer(widget), seen), widget);
  });

  test('does not watch for gestures that are not taps', () {
    expect(elementToWatch(pointer(star, const Hover()), seen), isNull);
    expect(
      elementToWatch(pointer(star, const DragBy(LogicalOffset(10, 0))), seen),
      isNull,
    );
    expect(
      elementToWatch(ActionRequest(star, DrivingAction.focus), seen),
      isNull,
    );
  });
}
