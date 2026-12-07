import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';
import 'package:test/test.dart';

DrivingRequest _throughWire(DrivingRequest request) =>
    DrivingRequest.fromJson(JsonObject.decode(jsonEncode(request.toJson())));

DrivingReply _replyThroughWire(DrivingReply reply) =>
    DrivingReply.fromJson(JsonObject.decode(jsonEncode(reply.toJson())));

void main() {
  group('refs', () {
    test('parse the two kinds and refuse anything else', () {
      expect(ElementRef.parse('s12'), SemanticsRef.id(12));
      expect(ElementRef.parse('w0'), WidgetRef.index(0));
      for (final bad in ['', 's', '12', 'x3', 's-1', 's1.5', ' s1', 'S1']) {
        expect(ElementRef.parse(bad), isNull, reason: bad);
      }
      expect(SemanticsRef.parse('w3'), isNull);
      expect(WidgetRef.parse('s3'), isNull);
    });
  });

  group('key combos', () {
    test('parse modifiers, aliases and named keys', () {
      final combo = KeyCombo.parse('cmd+Shift+F')!;
      expect(combo.modifiers, {ComboModifier.meta, ComboModifier.shift});
      expect(combo.key, CharacterKey.parse('f'));
      expect(combo.toString(), 'meta+shift+f');
      expect(KeyCombo.parse('esc')!.key, const NamedKey(SpecialKey.escape));
      expect(
        KeyCombo.parse('ctrl+arrowLeft')!.key,
        const NamedKey(SpecialKey.arrowLeft),
      );
      expect(KeyCombo.parse('meta++')!.key, CharacterKey.parse('+'));
    });

    test('refuse unknown modifiers, repeats and empty keys', () {
      for (final bad in ['', 'meta+', 'hyper+f', 'meta+meta+f', 'ab']) {
        expect(KeyCombo.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('requests survive the wire', () {
    final requests = <DrivingRequest>[
      const SnapshotRequest(),
      PointerRequest(gesture: const Tap(), target: SemanticsRef.id(4)),
      const PointerRequest(
        gesture: DragBy(LogicalOffset(-300, 0), duration: Duration(seconds: 1)),
        target: LogicalPoint(400, 300),
        device: PointerDevice.trackpad,
        button: MouseButton.secondary,
      ),
      const PointerRequest(
        gesture: Pinch(2.5),
        target: LogicalPoint(1, 2),
        device: PointerDevice.touch,
      ),
      ActionRequest(SemanticsRef.id(9), DrivingAction.scrollDown),
      TypeRequest('hello', into: WidgetRef.index(2), replace: true),
      PressRequest(KeyCombo.parse('meta+f')!),
      ScreenshotRequest(area: AreaOfElement(SemanticsRef.id(3)), scale: 2),
      const ScreenshotRequest(area: AreaOfRect(LogicalRect(0, 0, 10, 20))),
      const WaitRequest(TextAppears('Saved'), timeout: Duration(seconds: 2)),
      WaitRequest(RefGone(WidgetRef.index(1))),
      const FindRequest(ByText('Chapter', exact: true)),
      const FindRequest(ByType('CustomPaint')),
    ];
    for (final request in requests) {
      test('${request.kind.name} ${request.toJson()}', () {
        final back = _throughWire(request);
        expect(back.toJson(), request.toJson());
        expect(back.method, 'ext.flutter_driving.${request.kind.name}');
      });
    }
  });

  test('a request with a field no decoder reads is refused', () {
    expect(
      () => DrivingRequest.fromJson(
        JsonObject.decode('{"kind":"snapshot","verbose":true}'),
      ),
      throwsA(isA<JsonFieldException>()),
    );
    expect(
      () => DrivingRequest.fromJson(
        JsonObject.decode(
          '{"kind":"pointer","gesture":{"kind":"tap"},'
          '"target":{"ref":"s1","x":3}}',
        ),
      ),
      throwsA(isA<JsonFieldException>()),
    );
  });

  test('an unknown name in a node list is refused by its place', () {
    expect(
      () => SnapshotNode.fromJson(
        JsonObject.decode(
          '{"ref":"s1","depth":0,'
          '"rect":{"left":0,"top":0,"width":1,"height":1},'
          '"actions":["tap","fly"]}',
        ),
      ),
      throwsA(
        isA<JsonFieldException>().having(
          (e) => '${e.path}',
          'path',
          'actions[1]',
        ),
      ),
    );
  });

  test('a screenshot area with both ref and rect is refused at rect', () {
    expect(
      () => ScreenshotArea.fromJson(
        JsonObject.decode(
          '{"ref":"s1","rect":{"left":0,"top":0,"width":1,"height":1}}',
        ),
      ),
      throwsA(
        isA<JsonFieldException>().having((e) => '${e.path}', 'path', 'rect'),
      ),
    );
  });

  group('replies survive the wire', () {
    final node = SnapshotNode(
      ref: SemanticsRef.id(12),
      depth: 1,
      rect: const LogicalRect(1140, 22, 32, 32),
      roles: const [NodeRole.button],
      label: 'Loupe',
      actions: const [DrivingAction.tap],
      states: const [NodeState.focused],
    );
    final replies = <DrivingReply>[
      const Done(),
      const Done('tapped'),
      SnapshotReply([node]),
      const ImageReply(pngBase64: 'AAAA', width: 3, height: 4),
      const Waited(Duration(milliseconds: 120)),
      Found([
        FoundWidget(
          ref: WidgetRef.index(0),
          type: 'Text',
          rect: const LogicalRect(1, 2, 3, 4),
          text: 'hi',
        ),
      ]),
      const Failed('no such ref'),
    ];
    for (final reply in replies) {
      test('${reply.toJson()}', () {
        expect(_replyThroughWire(reply).toJson(), reply.toJson());
      });
    }
  });

  test('a snapshot prints one line per node and lifts empty ones', () {
    final text = SnapshotReply([
      SnapshotNode(
        ref: SemanticsRef.id(0),
        depth: 0,
        rect: const LogicalRect(0, 0, 800, 600),
      ),
      SnapshotNode(
        ref: SemanticsRef.id(12),
        depth: 1,
        rect: const LogicalRect(1140, 22, 32, 32),
        roles: const [NodeRole.button],
        tooltip: 'Loupe',
        actions: const [DrivingAction.tap],
      ),
      SnapshotNode(
        ref: SemanticsRef.id(13),
        depth: 2,
        rect: const LogicalRect(0, 0, 10.5, 10),
        label: 'say "hi"',
        states: const [NodeState.checked],
      ),
    ]).toText();
    expect(
      text,
      's12 button tooltip "Loupe" [tap] (1140,22 32x32)\n'
      '  s13 "say \\"hi\\"" {checked} (0,0 10.5x10)',
    );
  });
}
