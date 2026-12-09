import 'geometry.dart';
import 'replies.dart';
import 'target.dart';

/// What differs between two snapshots, matching nodes by ref.
///
/// A node keeps its ref for as long as the framework keeps its semantics
/// node, so a ref in both snapshots is the same thing on screen. A rebuilt
/// subtree comes back with new refs and shows as removed and added.
final class SnapshotChanges {
  const SnapshotChanges._({
    required this.removed,
    required this.added,
    required this.changed,
    required this.moved,
  });

  /// The changes from [before] to [after], over the nodes each one's
  /// [SnapshotReply.toText] prints.
  factory SnapshotChanges.between(SnapshotReply before, SnapshotReply after) {
    final old = {for (final (:node, indent: _) in before.shown) node.ref: node};
    final shownAfter = after.shown;
    final refsAfter = {for (final (:node, indent: _) in shownAfter) node.ref};
    final added = <({SnapshotNode node, int indent})>[];
    final changed = <SnapshotNode>[];
    final moved = <LogicalOffset, List<SemanticsRef>>{};
    for (final entry in shownAfter) {
      final node = entry.node;
      final was = old[node.ref];
      if (was == null) {
        added.add(entry);
        continue;
      }
      final (from, to) = (was.rect.asPrinted, node.rect.asPrinted);
      if (was.description != node.description ||
          from.width != to.width ||
          from.height != to.height) {
        changed.add(node);
      } else if (from != to) {
        final by = LogicalOffset(to.left - from.left, to.top - from.top);
        (moved[by.asPrinted] ??= []).add(node.ref);
      }
    }
    final outdent = added.isEmpty
        ? 0
        : added.map((e) => e.indent).reduce((a, b) => a < b ? a : b);
    return SnapshotChanges._(
      removed: [
        for (final (:node, indent: _) in before.shown)
          if (!refsAfter.contains(node.ref)) node,
      ],
      added: [
        for (final (:node, :indent) in added)
          (node: node, indent: indent - outdent),
      ],
      changed: changed,
      moved: [for (final MapEntry(:key, :value) in moved.entries) (key, value)],
    );
  }

  /// Nodes gone since before, in before's order.
  final List<SnapshotNode> removed;

  /// Nodes new since before, in tree order, indented within what was added.
  final List<({SnapshotNode node, int indent})> added;

  /// Nodes whose text, role, actions, states or size changed, as they are
  /// now.
  final List<SnapshotNode> changed;

  /// Nodes that only moved, grouped by how far.
  final List<(LogicalOffset by, List<SemanticsRef> refs)> moved;

  bool get isEmpty =>
      removed.isEmpty && added.isEmpty && changed.isEmpty && moved.isEmpty;

  /// One line per change: `- s7 button "Go"` gone, `+ s23 button "Go" [tap]
  /// (368,93 64x48)` new, `~ s4 checkbox "Remember me" {checked} (0,0
  /// 800x56)` changed, and `moved (0,-200): s12-s17 s22` for nodes that only
  /// moved. Empty when nothing changed.
  String toText() => [
    for (final node in removed) '- ${node.description}',
    for (final (:node, :indent) in added) '+ ${'  ' * indent}${node.line}',
    for (final node in changed) '~ ${node.line}',
    for (final (by, refs) in moved) 'moved $by: ${_runs(refs)}',
  ].join('\n');
}

/// [refs] by id, with each run of consecutive ids written as one range:
/// `s9-s16 s22`.
String _runs(List<SemanticsRef> refs) {
  final ids = [for (final r in refs) r.id]..sort();
  final runs = <String>[];
  var i = 0;
  while (i < ids.length) {
    var j = i;
    while (j + 1 < ids.length && ids[j + 1] == ids[j] + 1) {
      j++;
    }
    runs.add(j == i ? 's${ids[i]}' : 's${ids[i]}-s${ids[j]}');
    i = j + 1;
  }
  return runs.join(' ');
}
