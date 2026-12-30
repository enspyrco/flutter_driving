@Tags(['macos-app'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/client.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:test/test.dart';

/// Drives the example app through the MCP server over stdio, the way Claude
/// Code does, with the app started hidden: every frame it draws is one the
/// frame pump drew. Builds a macOS app, so it runs only when asked:
/// `FLUTTER_DRIVING_E2E=1 dart test -t macos-app`.
void main() {
  final enabled =
      Platform.isMacOS && Platform.environment['FLUTTER_DRIVING_E2E'] == '1';
  late ServerConnection server;
  late Process process;

  final example = Directory('../flutter_driving_extension/example').absolute;

  /// The example app's bundle id, read from the file that sets it.
  String exampleBundleId() =>
      RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = (\S+)')
          .firstMatch(
            File('${example.path}/macos/Runner/Configs/AppInfo.xcconfig')
                .readAsStringSync(),
          )!
          .group(1)!;

  /// Bundle id of the app in front. Checked against the example app, not
  /// against what was in front before, so another app coming forward during
  /// the build doesn't fail the test.
  Future<String> frontmostBundleId() async {
    final result = await Process.run('osascript', [
      '-e',
      'tell application "System Events" to get bundle identifier of first '
          'application process whose frontmost is true',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return '${result.stdout}'.trim();
  }

  /// Whether a process with [bundleId] is running, so a wrong id can't make
  /// the focus check pass by naming an app that never ran.
  Future<bool> isRunning(String bundleId) async {
    final result = await Process.run('osascript', [
      '-e',
      'tell application "System Events" to exists (first application '
          'process whose bundle identifier is "$bundleId")',
    ]);
    return '${result.stdout}'.trim() == 'true';
  }

  Future<CallToolResult> call(
    String tool, [
    Map<String, Object?> arguments = const {},
  ]) => server.callTool(CallToolRequest(name: tool, arguments: arguments));

  String textOf(CallToolResult result) => [
    for (final c in result.content)
      if (c.isText) (c as TextContent).text,
  ].join('\n');

  Future<String> ok(
    String tool, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final result = await call(tool, arguments);
    final text = textOf(result);
    expect(result.isError ?? false, isFalse, reason: '$tool: $text');
    return text;
  }

  String pngOf(CallToolResult result) {
    expect(result.isError ?? false, isFalse, reason: textOf(result));
    final image = result.content.where((c) => c.isImage).single;
    return (image as ImageContent).data;
  }

  String refOf(String snapshot, Pattern line) {
    final match = RegExp(r'(s\d+) .*')
        .allMatches(snapshot)
        .firstWhere(
          (m) => m.group(0)!.contains(line),
          orElse: () => fail('no line with $line in:\n$snapshot'),
        );
    return match.group(1)!;
  }

  setUpAll(() async {
    if (!enabled) return;
    process = await Process.start('dart', [
      'run',
      'bin/flutter_driving_mcp_server.dart',
    ]);
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    final client = MCPClient(Implementation(name: 'e2e', version: '0.0.0'));
    server = client.connectServer(
      stdioChannel(input: process.stdout, output: process.stdin),
    );
    await server.initialize(
      InitializeRequest(
        protocolVersion: ProtocolVersion.latestSupported,
        capabilities: client.capabilities,
        clientInfo: client.implementation,
      ),
    );
    server.notifyInitialized();
  });

  tearDownAll(() async {
    if (!enabled) return;
    await call('stop');
    await server.shutdown();
    process.kill();
  });

  test('drives a hidden app without taking focus', () async {
    final bundleId = exampleBundleId();
    final launched = await ok('launch', {
      'project': example.path,
      'hidden': true,
    });
    expect(launched, contains('VM service'));
    expect(await isRunning(bundleId), isTrue, reason: 'no $bundleId running');
    expect(
      await frontmostBundleId(),
      isNot(bundleId),
      reason: 'launch took focus',
    );

    // Before any snapshot a tap answers at once, so this screenshot and
    // snapshot are taken while the menu fades in, and must wait for it.
    expect(await ok('find', {'key': 'more'}), startsWith('w0 '));
    expect(await ok('tap', {'ref': 'w0'}), isNot(contains('\n')));
    final duringFade = pngOf(await call('screenshot'));
    await ok('wait', {'for': 'idle'});
    expect(
      duringFade == pngOf(await call('screenshot')),
      isTrue,
      reason: 'the screenshot was taken before the menu finished opening',
    );
    expect(await ok('snapshot'), contains('menuItem "Delete" [tap'));
    expect(await ok('press', {'keys': 'escape'}), isNot(contains('menuItem')));

    var snapshot = await ok('snapshot');
    final loupe = refOf(snapshot, 'button tooltip "Loupe"');

    final tapped = await ok('tap', {'ref': loupe});
    expect(tapped, contains('changed since your last snapshot:\n'));
    expect(tapped, contains('~ '));
    expect(tapped, contains('Loupe taps: 1'));
    expect(
      tapped,
      isNot(matches(RegExp('\\b$loupe\\b'))),
      reason: 'the button did not change',
    );

    // A menu animates open and shut; its answers must wait for that.
    final opened = await ok('tap', {'ref': refOf(snapshot, 'tooltip "More"')});
    expect(opened, contains('menuItem "Delete" [tap'));
    final chose = await ok('tap', {'ref': refOf(opened, 'menuItem "Delete"')});
    expect(chose, contains('Chosen: Delete'));
    expect(chose, isNot(contains('menuItem')));
    expect('$opened$chose', isNot(contains('still animating')));

    // An action that changes no node says so of the tree, not the screen.
    final unbound = await ok('press', {'keys': 'meta+j'});
    expect(
      unbound,
      contains('the semantics tree has not changed since your last snapshot'),
    );
    expect(unbound, contains('screenshot'));

    // A tap whose only effect is painted says so in text, by found widget,
    // by ref, by point and by semantics action.
    const repainted = 'box is different from just before this action';
    const notRepainted = 'box is the same as before';
    Future<String> rectOf(String key) async =>
        RegExp(r'\(\d+,\d+ 32x32\)')
            .firstMatch(await ok('find', {'key': key}))!
            .group(0)!;
    final dotRect = await rectOf('dot');
    expect(await ok('tap', {'ref': 'w0'}), contains("w0's $repainted"));
    final dot = refOf(snapshot, dotRect);
    expect(await ok('tap', {'ref': dot}), contains("$dot's $repainted"));
    final [left, top, ...] = [
      for (final m in RegExp(r'\d+').allMatches(dotRect))
        int.parse(m.group(0)!),
    ];
    expect(
      await ok('tap', {'x': left + 16, 'y': top + 16}),
      contains("$dot's $repainted"),
    );
    expect(
      await ok('action', {'ref': dot, 'action': 'tap'}),
      contains("$dot's $repainted"),
    );

    // A button that does nothing but highlight under the mouse did not
    // change, though the mouse arrives with the tap.
    final dead = refOf(snapshot, await rectOf('dead'));
    expect(await ok('tap', {'ref': dead}), contains("$dead's $notRepainted"));

    await ok('press', {'keys': 'meta+k'});
    await ok('wait', {'for': 'text', 'text': 'Shortcuts: 1'});

    snapshot = await ok('snapshot');
    await ok('type', {
      'ref': refOf(snapshot, 'textField'),
      'text': 'Ada',
      'submit': true,
    });
    await ok('wait', {'for': 'text', 'text': 'Submitted: Ada'});

    final pad = await ok('find', {'key': 'pad'});
    expect(pad, startsWith('w0 GestureDetector'));
    await ok('drag', {'ref': 'w0', 'dx': -200, 'device': 'touch'});
    snapshot = await ok('snapshot');
    expect(snapshot, contains(r'Dragged: -200\n'));
    await ok('drag', {'ref': 'w0', 'dx': 150, 'device': 'trackpad'});
    snapshot = await ok('snapshot');
    expect(snapshot, contains(r'Dragged: -50\n'));

    await ok('find', {'key': 'zoom'});
    await ok('pinch', {'ref': 'w0', 'scale': 2, 'device': 'trackpad'});
    await ok('wait', {'for': 'text', 'text': 'Zoom: 2.00'});

    await ok('find', {'key': 'list'});
    await ok('scroll', {'ref': 'w0', 'dy': 2000});
    await ok('wait', {'for': 'text', 'text': 'Row 45'});
    await ok('scroll', {'ref': 'w0', 'dy': -2000, 'device': 'trackpad'});
    await ok('wait', {'for': 'text', 'text': 'Row 0'});

    expect(await ok('find', {'text': 'Painted'}), 'nothing found');
    expect(await ok('find', {'type': 'CustomPaint'}), contains('CustomPaint'));

    final shot = await call('screenshot');
    expect(shot.isError ?? false, isFalse, reason: textOf(shot));
    expect(shot.content.where((c) => c.isImage), hasLength(1));
    final whole = RegExp(r'(\d+) x (\d+) px').firstMatch(textOf(shot))!;
    final shotOfLoupe = await call('screenshot', {'ref': loupe, 'scale': 2});
    final part = RegExp(r'(\d+) x (\d+) px').firstMatch(textOf(shotOfLoupe))!;
    expect(int.parse(part.group(1)!), lessThan(int.parse(whole.group(1)!)));

    expect(await ok('evaluate', {'expression': '1 + 2'}), '3');
    expect(await ok('hot_reload'), startsWith('hot reloaded'));
    await ok('wait', {'for': 'text', 'text': 'Loupe taps: 1'});
    expect(await ok('hot_restart'), startsWith('hot restarted'));
    await ok('wait', {'for': 'text', 'text': 'Loupe taps: 0'});
    await ok('tap', {'ref': refOf(await ok('snapshot'), 'tooltip "Loupe"')});
    await ok('wait', {'for': 'text', 'text': 'Loupe taps: 1'});
    expect(await ok('logs'), contains('flutter_driving-vm-service'));
    expect(
      await frontmostBundleId(),
      isNot(bundleId),
      reason: 'driving took focus',
    );
  }, skip: enabled ? false : 'builds a macOS app: set FLUTTER_DRIVING_E2E=1');
}
