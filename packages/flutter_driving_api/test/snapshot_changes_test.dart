import 'package:flutter_driving_api/flutter_driving_api.dart';
import 'package:test/test.dart';

SnapshotNode _node(
  int id,
  String label,
  double top, {
  int depth = 1,
  double height = 56,
  List<NodeRole> roles = const [],
  List<DrivingAction> actions = const [],
  List<NodeState> states = const [],
}) => SnapshotNode(
  ref: SemanticsRef.id(id),
  depth: depth,
  rect: LogicalRect(0, top, 800, height),
  roles: roles,
  label: label,
  actions: actions,
  states: states,
);

SnapshotNode _root() => SnapshotNode(
  ref: SemanticsRef.id(0),
  depth: 0,
  rect: const LogicalRect(0, 0, 800, 600),
);

String _diff(List<SnapshotNode> before, List<SnapshotNode> after) =>
    SnapshotChanges.between(
      SnapshotReply([_root(), ...before]),
      SnapshotReply([_root(), ...after]),
    ).toText();

void main() {
  final box = _node(
    4,
    'Remember me',
    0,
    roles: [NodeRole.checkbox],
    actions: [DrivingAction.tap],
  );

  test('nothing changed is empty', () {
    final changes = SnapshotChanges.between(
      SnapshotReply([_root(), box]),
      SnapshotReply([_root(), box]),
    );
    expect(changes.isEmpty, isTrue);
    expect(changes.toText(), '');
  });

  test('a ticked checkbox is one changed line', () {
    final ticked = _node(
      4,
      'Remember me',
      0,
      roles: [NodeRole.checkbox],
      actions: [DrivingAction.tap],
      states: [NodeState.checked],
    );
    expect(
      _diff([box, _node(6, 'count 0', 56)], [ticked, _node(6, 'count 0', 56)]),
      '~ s4 checkbox "Remember me" [tap] {checked} (0,0 800x56)',
    );
  });

  test('a node that grows pushes the rest down as one moved line', () {
    expect(
      _diff(
        [box, _node(6, 'count', 56), _node(9, 'a', 112), _node(10, 'b', 168)],
        [
          _node(
            4,
            'Remember me',
            0,
            height: 72,
            roles: [NodeRole.checkbox],
            actions: [DrivingAction.tap],
          ),
          _node(6, 'count', 72),
          _node(9, 'a', 128),
          _node(10, 'b', 184),
        ],
      ),
      '~ s4 checkbox "Remember me" [tap] (0,0 800x72)\n'
      'moved (0,16): s6 s9-s10',
    );
  });

  test('a rebuilt node shows as removed and added', () {
    expect(
      _diff([_node(7, 'Go', 76)], [_node(23, 'Go', 76)]),
      '- s7 "Go"\n'
      '+ s23 "Go" (0,76 800x56)',
    );
  });

  test('a scroll is rows gone, rows come, and the rest moved', () {
    final rows = [for (var i = 0; i < 6; i++) _node(9 + i, 'row $i', 56.0 * i)];
    final scrolled = [
      for (var i = 2; i < 8; i++) _node(9 + i, 'row $i', 56.0 * (i - 2)),
    ];
    expect(
      _diff(rows, scrolled),
      '- s9 "row 0"\n'
      '- s10 "row 1"\n'
      '+ s15 "row 6" (0,224 800x56)\n'
      '+ s16 "row 7" (0,280 800x56)\n'
      'moved (0,-112): s11-s14',
    );
  });

  test('added nodes keep their nesting, outdented to the first', () {
    expect(
      _diff([], [
        _node(40, 'Discard changes?', 200, depth: 3),
        _node(41, 'Discard', 260, depth: 4, roles: [NodeRole.button]),
      ]),
      '+ s40 "Discard changes?" (0,200 800x56)\n'
      '+   s41 button "Discard" (0,260 800x56)',
    );
  });

  test('a rect that prints the same is not a change', () {
    expect(
      _diff([_node(6, 'a', 72)], [_node(6, 'a', 72.00000001, height: 55.99)]),
      '',
    );
    expect(
      _diff(
        [_node(6, 'a', 72), _node(7, 'b', 100)],
        [_node(6, 'a', 88.00000001), _node(7, 'b', 115.9999999)],
      ),
      'moved (0,16): s6-s7',
    );
    expect(
      _diff(
        [_node(6, 'a', 10), _node(7, 'b', 20.04), _node(8, 'c', 30)],
        [_node(6, 'a', 26), _node(7, 'b', 36), _node(8, 'c', 46.04)],
      ),
      'moved (0,16): s6-s8',
      reason: 'offsets a hair either side of whole still group',
    );
  });

  test('a rect prints whole pixels without .0', () {
    expect(
      '${const LogicalRect(360, 72.00000001, 440, 47.99999)}',
      '(360,72 440x48)',
    );
    expect('${const LogicalRect(0.25, -0.04, 1.05, 2)}', '(0.3,0 1.1x2)');
  });

  test('empty nodes, which a snapshot does not print, are not changes', () {
    final empty = SnapshotNode(
      ref: SemanticsRef.id(3),
      depth: 1,
      rect: const LogicalRect(0, 0, 10, 10),
    );
    final emptyMoved = SnapshotNode(
      ref: SemanticsRef.id(3),
      depth: 1,
      rect: const LogicalRect(0, 50, 10, 10),
    );
    expect(_diff([empty], [emptyMoved]), '');
  });
}
