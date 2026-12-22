import 'package:checked_json/checked_json.dart';

import 'geometry.dart';
import 'node_vocabulary.dart';
import 'requests.dart';
import 'target.dart';

enum _ReplyKind { done, snapshot, image, waited, found, failed }

/// What the in-app extension answers a request with.
sealed class DrivingReply {
  const DrivingReply();

  factory DrivingReply.fromJson(JsonObject json) => json.strictly(
    (r) => switch (r.oneOf('kind', _ReplyKind.values, (k) => k.name)) {
      _ReplyKind.done => Done(r.stringOrNull('detail')),
      _ReplyKind.snapshot => SnapshotReply(
        r.decodedList('nodes', SnapshotNode.fromJson),
      ),
      _ReplyKind.image => ImageReply(
        pngBase64: r.string('pngBase64'),
        width: r.integer('width'),
        height: r.integer('height'),
      ),
      _ReplyKind.waited => Waited(Duration(milliseconds: r.integer('tookMs'))),
      _ReplyKind.found => Found(r.decodedList('widgets', FoundWidget.fromJson)),
      _ReplyKind.failed => Failed(r.string('message')),
    },
  );

  _ReplyKind get _kind;

  JsonObject toJson() => JsonObject.merge([
    JsonObject.of({'kind': _kind.name}),
    _fields(),
  ]);

  JsonObject _fields();
}

/// The request was carried out; [detail] says anything worth knowing.
final class Done extends DrivingReply {
  const Done([this.detail]);

  final String? detail;

  @override
  _ReplyKind get _kind => _ReplyKind.done;

  @override
  JsonObject _fields() => JsonObject.of({'detail': ?detail});
}

/// The semantics tree, depth first.
final class SnapshotReply extends DrivingReply {
  const SnapshotReply(this.nodes);

  final List<SnapshotNode> nodes;

  @override
  _ReplyKind get _kind => _ReplyKind.snapshot;

  @override
  JsonObject _fields() => JsonObject.of({
    'nodes': [for (final n in nodes) n.toJson()],
  });

  /// One line per node, indented by depth:
  /// `s12 button "Loupe" [tap] (1140,22 32x32)`. Nodes with nothing to say
  /// (no role, text or action) are left out and their children lifted.
  String toText() =>
      [for (final (:node, :indent) in shown) '${'  ' * indent}${node.line}']
          .join('\n');

  /// The nodes [toText] prints, each with how far it is indented once
  /// empty ancestors are lifted out.
  List<({SnapshotNode node, int indent})> get shown {
    final found = <({SnapshotNode node, int indent})>[];
    var skippedDepths = <int>[];
    for (final node in nodes) {
      skippedDepths = [
        for (final d in skippedDepths)
          if (d < node.depth) d,
      ];
      if (node.isEmpty) {
        skippedDepths.add(node.depth);
        continue;
      }
      found.add((node: node, indent: node.depth - skippedDepths.length));
    }
    return found;
  }
}

/// One semantics node.
final class SnapshotNode {
  const SnapshotNode({
    required this.ref,
    required this.depth,
    required this.rect,
    this.roles = const [],
    this.label = '',
    this.value = '',
    this.hint = '',
    this.tooltip = '',
    this.actions = const [],
    this.states = const [],
  });

  final SemanticsRef ref;

  /// How many ancestors the node has.
  final int depth;

  /// Where the node is on screen.
  final LogicalRect rect;

  final List<NodeRole> roles;
  final String label;
  final String value;
  final String hint;
  final String tooltip;

  /// The actions it accepts that an [ActionRequest] can perform.
  final List<DrivingAction> actions;

  final List<NodeState> states;

  bool get isEmpty =>
      roles.isEmpty &&
      label.isEmpty &&
      value.isEmpty &&
      hint.isEmpty &&
      tooltip.isEmpty &&
      actions.isEmpty &&
      states.isEmpty;

  /// `s12 button "Loupe" = "3" [tap] {focused} (1140,22 32x32)`.
  String get line => '$description $rect';

  /// The line without the rect: `s12 button "Loupe" = "3" [tap] {focused}`.
  String get description => [
    ref.text,
    for (final role in roles) role.name,
    if (label.isNotEmpty) _quoted(label),
    if (tooltip.isNotEmpty && tooltip != label) 'tooltip ${_quoted(tooltip)}',
    if (value.isNotEmpty) '= ${_quoted(value)}',
    if (hint.isNotEmpty) 'hint ${_quoted(hint)}',
    if (actions.isNotEmpty) '[${actions.map((a) => a.name).join(' ')}]',
    if (states.isNotEmpty) '{${states.map((s) => s.name).join(' ')}}',
  ].join(' ');

  factory SnapshotNode.fromJson(JsonObject json) => json.strictly(
    (r) => SnapshotNode(
      ref: r.parsed(
        'ref',
        SemanticsRef.parse,
        const WantedPhrase('a semantics ref like s12'),
      ),
      depth: r.integer('depth'),
      rect: r.decoded('rect', LogicalRect.fromJson),
      roles: _names(
        r.valueOrNull('roles'),
        NodeRole.values,
        const WantedPhrase('a node role'),
      ),
      label: r.stringOrNull('label') ?? '',
      value: r.stringOrNull('value') ?? '',
      hint: r.stringOrNull('hint') ?? '',
      tooltip: r.stringOrNull('tooltip') ?? '',
      actions: _names(
        r.valueOrNull('actions'),
        DrivingAction.values,
        const WantedPhrase('a semantics action'),
      ),
      states: _names(
        r.valueOrNull('states'),
        NodeState.values,
        const WantedPhrase('a node state'),
      ),
    ),
  );

  JsonObject toJson() => JsonObject.of({
    'ref': ref.text,
    'depth': depth,
    'rect': rect.toJson(),
    if (roles.isNotEmpty) 'roles': [for (final v in roles) v.name],
    if (label.isNotEmpty) 'label': label,
    if (value.isNotEmpty) 'value': value,
    if (hint.isNotEmpty) 'hint': hint,
    if (tooltip.isNotEmpty) 'tooltip': tooltip,
    if (actions.isNotEmpty) 'actions': [for (final v in actions) v.name],
    if (states.isNotEmpty) 'states': [for (final v in states) v.name],
  });
}

List<T> _names<T extends Enum>(
  JsonValue? list,
  List<T> values,
  WantedPhrase wanted,
) => List.unmodifiable([
  for (final name in list?.asList() ?? const <JsonValue>[])
    name.asParsed((n) => byName(values, n), wanted),
]);

String _quoted(String text) {
  final oneLine = text.replaceAll('\n', r'\n');
  final short = oneLine.length > 120
      ? '${oneLine.substring(0, 117)}...'
      : oneLine;
  return '"${short.replaceAll('"', r'\"')}"';
}

/// A PNG, [width] by [height] pixels.
final class ImageReply extends DrivingReply {
  const ImageReply({
    required this.pngBase64,
    required this.width,
    required this.height,
  });

  final String pngBase64;
  final int width;
  final int height;

  @override
  _ReplyKind get _kind => _ReplyKind.image;

  @override
  JsonObject _fields() =>
      JsonObject.of({'pngBase64': pngBase64, 'width': width, 'height': height});
}

/// The condition held after [took].
final class Waited extends DrivingReply {
  const Waited(this.took);

  final Duration took;

  @override
  _ReplyKind get _kind => _ReplyKind.waited;

  @override
  JsonObject _fields() => JsonObject.of({'tookMs': took.inMilliseconds});
}

/// The widgets a find matched, each with a ref later requests can use.
final class Found extends DrivingReply {
  const Found(this.widgets);

  final List<FoundWidget> widgets;

  @override
  _ReplyKind get _kind => _ReplyKind.found;

  @override
  JsonObject _fields() => JsonObject.of({
    'widgets': [for (final w in widgets) w.toJson()],
  });

  /// One line per widget: `w0 Text "Chapter 1" (12,40 200x18)`.
  String toText() => widgets.isEmpty
      ? 'nothing found'
      : [for (final w in widgets) w.line].join('\n');
}

/// A widget a find matched.
final class FoundWidget {
  const FoundWidget({
    required this.ref,
    required this.type,
    required this.rect,
    this.text,
    this.key,
  });

  final WidgetRef ref;

  /// The widget's runtime type's name.
  final String type;

  /// Its render object's bounds, or null when it has none on screen.
  final LogicalRect? rect;

  /// The text it shows, for a text widget.
  final String? text;

  /// Its key's value, when it has one.
  final String? key;

  String get line => [
    ref.text,
    type,
    if (key case final String k) 'key=$k',
    if (text case final String t) _quoted(t),
    rect?.toString() ?? '(off screen)',
  ].join(' ');

  factory FoundWidget.fromJson(JsonObject json) => json.strictly(
    (r) => FoundWidget(
      ref: r.parsed(
        'ref',
        WidgetRef.parse,
        const WantedPhrase('a widget ref like w3'),
      ),
      type: r.string('type'),
      rect: r.decodedOrNull('rect', LogicalRect.fromJson),
      text: r.stringOrNull('text'),
      key: r.stringOrNull('key'),
    ),
  );

  JsonObject toJson() => JsonObject.of({
    'ref': ref.text,
    'type': type,
    'rect': ?rect?.toJson(),
    'text': ?text,
    'key': ?key,
  });
}

/// The request could not be carried out, for the reason [message] gives.
final class Failed extends DrivingReply {
  const Failed(this.message);

  final String message;

  @override
  _ReplyKind get _kind => _ReplyKind.failed;

  @override
  JsonObject _fields() => JsonObject.of({'message': message});
}
