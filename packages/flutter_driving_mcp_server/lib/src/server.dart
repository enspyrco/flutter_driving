import 'dart:async';
import 'dart:io';

import 'package:checked_json/checked_json.dart';
import 'package:dart_mcp/server.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

import 'app_connection.dart';
import 'flutter_daemon.dart';
import 'log_buffer.dart';
import 'macos_launcher.dart';
import 'painted_change.dart';
import 'version.dart';

/// The app being driven, and how it came to be running.
class _Session {
  _Session({
    required this.connection,
    this.daemon,
    this.project,
    this.target,
    this.device,
    this.launchedOnMacos = false,
    this.outputFollower,
  });

  final AppConnection connection;

  /// Copies a macOS launch's output file into the logs.
  final Timer? outputFollower;

  /// The `flutter run` that started the app, or the `flutter attach` started
  /// for hot reload.
  FlutterDaemon? daemon;

  final Directory? project;
  final String? target;
  final String? device;

  /// Started here with `open`, so stopping it means ending its process.
  final bool launchedOnMacos;

  /// The tree as the model last saw it, which an action's changes are
  /// measured from. Null until it takes a snapshot.
  SnapshotReply? seen;
}

/// An MCP server that drives one Flutter app at a time through the
/// flutter_driving extension.
base class FlutterDrivingServer extends MCPServer with ToolsSupport {
  FlutterDrivingServer(
    super.channel, {
    MacosLauncher? macosLauncher,
    this._start = startProcess,
    this.reportChanges = true,
  }) : _macosLauncher = macosLauncher ?? MacosLauncher(),
       super.fromStreamChannel(
         implementation: Implementation(
           name: 'flutter_driving',
           version: packageVersion,
         ),
         instructions: _instructions,
       ) {
    _registerTools();
  }

  final MacosLauncher _macosLauncher;
  final StartProcess _start;

  /// Whether a tool that can change the screen answers with what changed
  /// since the model's last snapshot.
  final bool reportChanges;

  final _logs = LogBuffer();
  _Session? _session;

  static const _instructions =
      'Drive a running Flutter app: launch or attach, then snapshot to see '
      'its semantics tree with refs (s12), and tap, drag, scroll, type, press '
      'keys, screenshot, wait and find. Refs come from the latest snapshot '
      '(sN) or find (wN). The app must call enableFlutterDriving() from '
      'package:flutter_driving_extension in its entry point. On macOS, '
      'launch builds the app and starts it behind the frontmost app, so it '
      'never takes focus; frames keep being drawn while it is covered. '
      'Layout can keep moving after the app looks loaded, as images decode '
      'and take their size, so wait for the thing you will act on right '
      'before acting on it, not for something else earlier.';

  /// Said in the snapshot tool's description, not the server instructions,
  /// since a client may drop instructions but always shows a tool's
  /// description, and that is where the model decides whether to snapshot.
  static const _changesNote =
      'After your first snapshot, tap, hover, drag, scroll, pinch, action, '
      'type and press answer with what changed in the semantics tree since '
      'the last tree you saw: `- ref` gone, `+ line` new, `~ line` changed, '
      '`moved (dx,dy): refs` for nodes that only moved. Read that instead of '
      'taking another snapshot; refs not mentioned are as they were. It is '
      'read once animations finish, so the answer to your last action '
      'already shows the end state, and no final snapshot is needed to '
      'confirm it unless it says the app was still animating. A change that '
      'is only painted, such as an icon drawn on a canvas, has no node in '
      'the tree; when you tap something with no text, the answer says '
      'whether what is drawn there changed, and any other painted change '
      'shows only in a screenshot.';

  void _registerTools() {
    registerTool(_launchTool, _guard(_launch));
    registerTool(_attachTool, _guard(_attach));
    registerTool(_snapshotTool, _guard((_) => _snapshot()));
    registerTool(_tapTool, _guard(_tap));
    registerTool(_hoverTool, _guard(_hover));
    registerTool(_dragTool, _guard(_drag));
    registerTool(_scrollTool, _guard(_scroll));
    registerTool(_pinchTool, _guard(_pinch));
    registerTool(_actionTool, _guard(_action));
    registerTool(_typeTool, _guard(_type));
    registerTool(_pressTool, _guard(_press));
    registerTool(_screenshotTool, _guard(_screenshot));
    registerTool(_waitTool, _guard(_wait));
    registerTool(_findTool, _guard(_find));
    registerTool(_hotReloadTool, _guard((_) => _restart(full: false)));
    registerTool(_hotRestartTool, _guard((_) => _restart(full: true)));
    registerTool(_logsTool, _guard(_logsResult));
    registerTool(_evaluateTool, _guard(_evaluate));
    registerTool(_stopTool, _guard(_stop));
  }

  /// Runs a tool with its arguments checked, turning a bad argument or a
  /// failure into an error result the model can read and correct.
  FutureOr<CallToolResult> Function(CallToolRequest) _guard(
    Future<CallToolResult> Function(JsonObject arguments) tool,
  ) => (request) async {
    final arguments =
        JsonObject.parse(<String, Object?>{...?request.arguments}) ??
        JsonObject.empty;
    try {
      return await tool(arguments);
    } on JsonFieldException catch (e) {
      return _error('bad argument: ${e.message}');
    } on LaunchFailure catch (e) {
      return _error(e.message);
    } on Object catch (e) {
      return _error('$e');
    }
  };

  static CallToolResult _text(String text) =>
      CallToolResult(content: [TextContent(text: text)]);

  static CallToolResult _error(String text) =>
      CallToolResult(content: [TextContent(text: text)], isError: true);

  AppConnection get _connection =>
      _session?.connection ??
      (throw StateError('no app yet: call launch or attach first'));

  Future<CallToolResult> _drive(DrivingRequest request) async =>
      _resultOf(await _connection.send(request));

  Future<CallToolResult> _snapshot() async {
    final (:reply, :caveat) = await _settledSnapshot(_connection);
    if (reply is! SnapshotReply) return _resultOf(reply);
    _session?.seen = reply;
    return _text('${reply.toText()}$caveat');
  }

  /// The reply to [request] once animations have finished, with a [caveat]
  /// line when they were still running at [animationLimit].
  static Future<({DrivingReply reply, String caveat})> _settled(
    AppConnection connection,
    DrivingRequest request,
  ) async {
    final (:reply, :still) = await settled(connection, request);
    return (
      reply: reply,
      caveat: still
          ? ''
          : '\n(still animating after ${animationLimit.inMilliseconds} ms, '
                'so this may change further)',
    );
  }

  static Future<({DrivingReply reply, String caveat})> _settledSnapshot(
    AppConnection connection,
  ) => _settled(connection, const SnapshotRequest());

  /// Ends the answer to an action that left the tree unchanged, when nothing
  /// is known about what was drawn.
  static const _paintedNote =
      '; a change that is only painted has no node in it, so if you expected '
      'one, a screenshot shows it';

  /// Carries out a request that can change the screen. Once the model has
  /// seen a snapshot, the answer adds what changed since then, or the whole
  /// tree when that is shorter, measured once animations have finished.
  Future<CallToolResult> _act(DrivingRequest request) async {
    final session = _session;
    final before = session?.seen;
    final watched = reportChanges && session != null && before != null
        ? await WatchedElement.beforeSending(
            request,
            session.connection,
            before,
          )
        : null;
    final reply = await _connection.send(request);
    if (!reportChanges || reply is! Done || session == null || before == null) {
      return _resultOf(reply);
    }
    final (reply: after, :caveat) = await _settledSnapshot(session.connection);
    if (after is! SnapshotReply) return _resultOf(reply);
    session.seen = after;
    final changes = SnapshotChanges.between(before, after).toText();
    final whole = after.toText();
    final report = changes.isEmpty
        ? 'the semantics tree has not changed since your last snapshot'
              '${await watched?.report() ?? _paintedNote}'
        : changes.length < whole.length
        ? 'changed since your last snapshot:\n$changes'
        : 'the screen now:\n$whole';
    return _text('${reply.detail ?? 'done'}\n$report$caveat');
  }

  static CallToolResult _resultOf(DrivingReply reply) => switch (reply) {
    Done(:final detail) => _text(detail ?? 'done'),
    SnapshotReply() => _text(reply.toText()),
    ImageReply(:final pngBase64, :final width, :final height) => CallToolResult(
      content: [
        ImageContent(data: pngBase64, mimeType: 'image/png'),
        TextContent(text: '$width x $height px'),
      ],
    ),
    Waited(:final took) => _text('held after ${took.inMilliseconds} ms'),
    Found() => _text(reply.toText()),
    Failed(:final message) => _error(message),
  };

  // Launching and attaching.

  static final _launchTool = Tool(
    name: 'launch',
    description:
        'Build and start a Flutter app for driving. On macOS (the default '
        'device) it builds with `flutter build macos --debug` and starts the '
        'app behind the frontmost app (or hidden), so focus never moves. On '
        'other devices it uses `flutter run --machine`. The entry point '
        '(target) must call enableFlutterDriving() before runApp. Replaces '
        'any app already being driven.',
    inputSchema: Schema.object(
      properties: {
        'project': Schema.string(
          description: 'The Flutter project directory. Default: the cwd.',
        ),
        'target': Schema.string(
          description:
              'The entry point, relative to the project. Default: '
              'lib/main.dart.',
        ),
        'device': Schema.string(
          description: 'A flutter device id. Default: macos.',
        ),
        'hidden': Schema.bool(
          description: 'macOS: start hidden rather than behind. Default false.',
        ),
        'build': Schema.bool(description: 'macOS: build first. Default true.'),
        'env': Schema.object(
          description: 'macOS: environment variables for the app.',
          additionalProperties: Schema.string(),
        ),
        'args': Schema.list(
          items: Schema.string(),
          description:
              'Extra flutter build (macOS) or flutter run arguments, such as '
              '--dart-define=X=y.',
        ),
      },
    ),
  );

  Future<CallToolResult> _launch(JsonObject a) async {
    final project = Directory(
      a.stringOrNull('project') ?? Directory.current.path,
    ).absolute;
    final target = a.stringOrNull('target') ?? 'lib/main.dart';
    final device = a.stringOrNull('device') ?? 'macos';
    final extra = a.stringsOrNull('args') ?? const <String>[];
    await _endSession(stopApp: true);
    _logs.clear();
    // wire-ok: a flutter device id, as the caller and the flutter tool spell it
    if (device == 'macos') {
      final env = a.objectOrNull('env');
      final launched = await _macosLauncher.launch(
        projectDirectory: project,
        target: target,
        build: a.booleanOrNull('build') ?? true,
        environment: {
          if (env != null)
            for (final (:key, :value, where: _) in env.decodedFields(
              (v) => v.asString(),
            ))
              key: value,
        },
        buildArguments: extra,
      );
      final connection = await AppConnection.connect(launched.uri, _logs);
      _session = _Session(
        connection: connection,
        project: project,
        target: target,
        device: device,
        launchedOnMacos: true,
        outputFollower: _logs.follow(launched.output, 'app'),
      );
      final hidden = a.booleanOrNull('hidden') ?? false;
      if (hidden) {
        if (await connection.pid() case final int pid) {
          await _macosLauncher.hide(pid);
        }
      }
      return _text(
        '${hidden ? 'hidden: ' : ''}'
        'running ${launched.bundle}\nVM service: ${launched.uri}\n'
        'output also goes to ${launched.output.path}',
      );
    }
    final daemon = await FlutterDaemon.start(
      ['run', '--machine', '-d', device, '-t', target, ...extra],
      workingDirectory: project.path,
      logs: _logs,
      start: _start,
    );
    final Uri uri;
    try {
      uri = await daemon.debugUri.timeout(const Duration(minutes: 10));
    } on Object {
      await daemon.stop();
      rethrow;
    }
    final connection = await AppConnection.connect(uri, _logs);
    _session = _Session(
      connection: connection,
      daemon: daemon,
      project: project,
      target: target,
      device: device,
    );
    return _text('running on $device\nVM service: $uri');
  }

  static final _attachTool = Tool(
    name: 'attach',
    description:
        'Connect to an app already running with the flutter_driving '
        'extension, by its VM service address (ws:// or http://). Give '
        'project and target too to enable hot_reload.',
    inputSchema: Schema.object(
      properties: {
        'uri': Schema.string(description: 'The VM service address.'),
        'project': Schema.string(description: 'The Flutter project directory.'),
        'target': Schema.string(description: 'The entry point it runs.'),
        'device': Schema.string(description: 'Its flutter device id.'),
      },
      required: ['uri'],
    ),
  );

  Future<CallToolResult> _attach(JsonObject a) async {
    final uri = a.parsed(
      'uri',
      Uri.tryParse,
      const WantedPhrase('a VM service address'),
    );
    await _endSession(stopApp: false);
    final connection = await AppConnection.connect(uri, _logs);
    _session = _Session(
      connection: connection,
      project: switch (a.stringOrNull('project')) {
        final String p => Directory(p).absolute,
        null => null,
      },
      target: a.stringOrNull('target'),
      device: a.stringOrNull('device'),
    );
    final probe = await connection.send(
      const WaitRequest(Idle(), timeout: Duration(seconds: 2)),
    );
    return switch (probe) {
      Failed(:final message) => _error('connected, but: $message'),
      Done() ||
      SnapshotReply() ||
      ImageReply() ||
      Waited() ||
      Found() => _text('attached to $uri'),
    };
  }

  static const _snapshotDescription =
      "The app's semantics tree, one node per line with a ref, role, "
      'label, value, actions in [brackets], states in {braces} and its '
      'rect (x,y wxh) in logical pixels: `s12 button "Save" [tap] '
      '(10,20 80x32)`. Pass a ref to tap, action, type or screenshot. '
      'Text drawn by a CustomPaint has no node; use find for it.';

  late final _snapshotTool = Tool(
    name: 'snapshot',
    description: reportChanges
        ? '$_snapshotDescription $_changesNote'
        : _snapshotDescription,
    inputSchema: Schema.object(),
  );

  // Pointer tools.

  static final _targetProperties = <String, Schema>{
    'ref': Schema.string(
      description: 'An element ref from snapshot (s12) or find (w3).',
    ),
    'x': Schema.num(description: 'Logical x, from the window left.'),
    'y': Schema.num(description: 'Logical y, from the window top.'),
  };

  static final _deviceProperty = <String, Schema>{
    'device': Schema.string(
      description:
          'mouse, touch, trackpad or stylus. Default: mouse on desktop, '
          'touch on mobile.',
    ),
  };

  static Target _targetFrom(JsonObject a) =>
      a.parsedOrNull(
        'ref',
        ElementRef.parse,
        const WantedPhrase('a ref like s12 or w3'),
      ) ??
      LogicalPoint(a.number('x').toDouble(), a.number('y').toDouble());

  static PointerDevice? _deviceFrom(JsonObject a) => a.parsedOrNull(
    'device',
    (n) => byName(PointerDevice.values, n),
    const WantedPhrase('mouse, touch, trackpad or stylus'),
  );

  static Duration? _durationFrom(JsonObject a) =>
      switch (a.integerOrNull('duration_ms')) {
        final int ms => Duration(milliseconds: ms),
        null => null,
      };

  static final _tapTool = Tool(
    name: 'tap',
    description:
        'Tap (click) an element or point with real pointer events. Set '
        'double for a double tap, or long for a long press.',
    inputSchema: Schema.object(
      properties: {
        ..._targetProperties,
        ..._deviceProperty,
        'button': Schema.string(
          description: 'primary, secondary or middle. Default primary.',
        ),
        'double': Schema.bool(description: 'A double tap.'),
        'long': Schema.bool(description: 'A long press.'),
        'duration_ms': Schema.int(description: 'How long a long press holds.'),
      },
    ),
  );

  Future<CallToolResult> _tap(JsonObject a) => _act(
    PointerRequest(
      gesture: (a.booleanOrNull('long') ?? false)
          ? LongPress(duration: _durationFrom(a))
          : (a.booleanOrNull('double') ?? false)
          ? const DoubleTap()
          : const Tap(),
      target: _targetFrom(a),
      device: _deviceFrom(a),
      button: a.parsedOrNull(
        'button',
        (n) => byName(MouseButton.values, n),
        const WantedPhrase('primary, secondary or middle'),
      ),
    ),
  );

  static final _hoverTool = Tool(
    name: 'hover',
    description: 'Move the mouse onto an element or point without pressing.',
    inputSchema: Schema.object(properties: _targetProperties),
  );

  Future<CallToolResult> _hover(JsonObject a) => _act(
    PointerRequest(
      gesture: const Hover(),
      target: _targetFrom(a),
      device: PointerDevice.mouse,
    ),
  );

  static final _dragTool = Tool(
    name: 'drag',
    description:
        'Press on an element or point, move by (dx, dy) logical pixels over '
        'duration_ms (default 300), release. A fast drag flings. With '
        'device trackpad it is a two-finger pan, which desktop text '
        'selection does not claim.',
    inputSchema: Schema.object(
      properties: {
        ..._targetProperties,
        ..._deviceProperty,
        'dx': Schema.num(description: 'Logical pixels right.'),
        'dy': Schema.num(description: 'Logical pixels down.'),
        'duration_ms': Schema.int(),
      },
    ),
  );

  Future<CallToolResult> _drag(JsonObject a) => _act(
    PointerRequest(
      gesture: DragBy(_offsetFrom(a), duration: _durationFrom(a)),
      target: _targetFrom(a),
      device: _deviceFrom(a),
    ),
  );

  static LogicalOffset _offsetFrom(JsonObject a) => LogicalOffset(
    (a.numberOrNull('dx') ?? 0).toDouble(),
    (a.numberOrNull('dy') ?? 0).toDouble(),
  );

  static final _scrollTool = Tool(
    name: 'scroll',
    description:
        'Scroll the content under an element or point by (dx, dy): positive '
        'dy reveals what is further down. A mouse sends wheel ticks, a '
        'trackpad a two-finger pan, touch a drag the other way that stops '
        'without flinging.',
    inputSchema: Schema.object(
      properties: {
        ..._targetProperties,
        ..._deviceProperty,
        'dx': Schema.num(),
        'dy': Schema.num(),
        'duration_ms': Schema.int(),
      },
    ),
  );

  Future<CallToolResult> _scroll(JsonObject a) => _act(
    PointerRequest(
      gesture: ScrollBy(_offsetFrom(a), duration: _durationFrom(a)),
      target: _targetFrom(a),
      device: _deviceFrom(a),
    ),
  );

  static final _pinchTool = Tool(
    name: 'pinch',
    description:
        'Zoom around an element or point by scale (above 1 zooms in). '
        'Trackpad (default) sends a pan-zoom; touch moves two fingers.',
    inputSchema: Schema.object(
      properties: {
        ..._targetProperties,
        ..._deviceProperty,
        'scale': Schema.num(),
        'duration_ms': Schema.int(),
      },
      required: ['scale'],
    ),
  );

  Future<CallToolResult> _pinch(JsonObject a) => _act(
    PointerRequest(
      gesture: Pinch(a.number('scale').toDouble(), duration: _durationFrom(a)),
      target: _targetFrom(a),
      device: _deviceFrom(a) ?? PointerDevice.trackpad,
    ),
  );

  static final _actionTool = Tool(
    name: 'action',
    description:
        'Perform a semantics action on a snapshot node, as a screen reader '
        'would: no pointer, so it works however the node is drawn. The '
        "snapshot lists each node's actions in [brackets].",
    inputSchema: Schema.object(
      properties: {
        'ref': Schema.string(description: 'A snapshot ref, like s12.'),
        'action': Schema.string(
          description: DrivingAction.values.map((v) => v.name).join(', '),
        ),
      },
      required: ['ref', 'action'],
    ),
  );

  Future<CallToolResult> _action(JsonObject a) => _act(
    ActionRequest(
      a.parsed(
        'ref',
        SemanticsRef.parse,
        const WantedPhrase('a snapshot ref like s12'),
      ),
      a.parsed(
        'action',
        (n) => byName(DrivingAction.values, n),
        const WantedPhrase('an action the snapshot lists on that node'),
      ),
    ),
  );

  static final _typeTool = Tool(
    name: 'type',
    description:
        'Type text into the focused text field, or tap a field first by '
        'ref or point. replace swaps out all its text; submit then sends '
        "the field's action, as Enter would.",
    inputSchema: Schema.object(
      properties: {
        'text': Schema.string(),
        ..._targetProperties,
        'replace': Schema.bool(),
        'submit': Schema.bool(),
      },
      required: ['text'],
    ),
  );

  Future<CallToolResult> _type(JsonObject a) => _act(
    TypeRequest(
      a.string('text'),
      into: a.has('ref') || a.has('x') ? _targetFrom(a) : null,
      replace: a.booleanOrNull('replace') ?? false,
      submit: a.booleanOrNull('submit') ?? false,
    ),
  );

  static final _pressTool = Tool(
    name: 'press',
    description:
        'Press a key combo as a hardware keyboard would, reaching Shortcuts '
        'and focus handlers: "meta+f", "ctrl+shift+z", "escape", "enter", '
        '"arrowDown". Modifiers: meta (cmd), control (ctrl), alt (option), '
        'shift.',
    inputSchema: Schema.object(
      properties: {'keys': Schema.string()},
      required: ['keys'],
    ),
  );

  Future<CallToolResult> _press(JsonObject a) => _act(
    PressRequest(
      a.parsed(
        'keys',
        KeyCombo.parse,
        const WantedPhrase('a key combo like meta+f'),
      ),
    ),
  );

  static final _screenshotTool = Tool(
    name: 'screenshot',
    description:
        'A PNG of the window, an element (ref) or a rect (x, y, width, '
        'height), once running animations finish (up to 1 s). scale is '
        'image pixels per logical pixel (default 1; 2 for retina detail). It '
        'shows only what was drawn: check state with snapshot, not a picture.',
    inputSchema: Schema.object(
      properties: {
        'ref': Schema.string(),
        'x': Schema.num(),
        'y': Schema.num(),
        'width': Schema.num(),
        'height': Schema.num(),
        'scale': Schema.num(),
      },
    ),
  );

  Future<CallToolResult> _screenshot(JsonObject a) async {
    final ref = a.parsedOrNull(
      'ref',
      ElementRef.parse,
      const WantedPhrase('a ref like s12'),
    );
    final ScreenshotArea area = ref != null
        ? AreaOfElement(ref)
        : a.has('width')
        ? AreaOfRect(
            LogicalRect(
              (a.numberOrNull('x') ?? 0).toDouble(),
              (a.numberOrNull('y') ?? 0).toDouble(),
              a.number('width').toDouble(),
              a.number('height').toDouble(),
            ),
          )
        : const WholeWindow();
    final (:reply, :caveat) = await _settled(
      _connection,
      ScreenshotRequest(
        area: area,
        scale: (a.numberOrNull('scale') ?? 1).toDouble(),
      ),
    );
    final result = _resultOf(reply);
    if (caveat.isEmpty || reply is! ImageReply) return result;
    return CallToolResult(
      content: [
        ...result.content,
        TextContent(text: caveat.trim()),
      ],
    );
  }

  static final _waitTool = Tool(
    name: 'wait',
    description:
        'Wait until a condition holds, failing after timeout_ms (default '
        '5000). for: idle, text, textGone or refGone (needs ref). idle means '
        'no frame or animation is pending, not that the app is ready: an '
        'app reading files or the network schedules no frames, so idle holds '
        'while it loads. After launch, wait for text the loaded app shows. '
        'text and textGone count only what is on screen, as snapshot does: '
        'a row a list keeps built outside its viewport does not show.',
    inputSchema: Schema.object(
      properties: {
        'for': Schema.string(),
        'text': Schema.string(),
        'ref': Schema.string(),
        'timeout_ms': Schema.int(),
      },
      required: ['for'],
    ),
  );

  Future<CallToolResult> _wait(JsonObject a) {
    final WaitCondition condition = switch (a.parsed(
      'for',
      (n) => byName(_WaitFor.values, n),
      const WantedPhrase('idle, text, textGone or refGone'),
    )) {
      _WaitFor.idle => const Idle(),
      _WaitFor.text => TextAppears(a.string('text')),
      _WaitFor.textGone => TextGone(a.string('text')),
      _WaitFor.refGone => RefGone(
        a.parsed('ref', ElementRef.parse, const WantedPhrase('a ref like s12')),
      ),
    };
    return _drive(
      WaitRequest(
        condition,
        timeout: Duration(milliseconds: a.integerOrNull('timeout_ms') ?? 5000),
      ),
    );
  }

  static final _findTool = Tool(
    name: 'find',
    description:
        'Find widgets by text, type or key, with their rects and refs (wN) '
        'for tap, drag and screenshot. Reaches what snapshot cannot, such '
        'as a CustomPaint. Give one of text, type, key.',
    inputSchema: Schema.object(
      properties: {
        'text': Schema.string(description: 'Text a text widget contains.'),
        'exact': Schema.bool(description: 'Text must match exactly.'),
        'type': Schema.string(description: 'A widget class name.'),
        'key': Schema.string(description: "A key's value: ValueKey('x') is x."),
      },
    ),
  );

  Future<CallToolResult> _find(JsonObject a) {
    final FindBy by;
    if (a.stringOrNull('text') case final String text) {
      by = ByText(text, exact: a.booleanOrNull('exact') ?? false);
    } else if (a.stringOrNull('type') case final String type) {
      by = ByType(type);
    } else if (a.stringOrNull('key') case final String key) {
      by = ByKey(key);
    } else {
      throw JsonFieldException.at(
        a.path,
        const WantedPhrase('an object with one of text, type or key'),
      );
    }
    return _drive(FindRequest(by));
  }

  // The app's lifecycle.

  static final _hotReloadTool = Tool(
    name: 'hot_reload',
    description:
        'Hot reload the app after editing its source. The first one on a '
        'macOS launch starts a background flutter attach, which takes a '
        'while.',
    inputSchema: Schema.object(),
  );

  static final _hotRestartTool = Tool(
    name: 'hot_restart',
    description: 'Hot restart the app: its state resets and main runs again.',
    inputSchema: Schema.object(),
  );

  Future<CallToolResult> _restart({required bool full}) async {
    final session =
        _session ?? (throw StateError('no app yet: call launch or attach'));
    final daemon = session.daemon ?? await _attachDaemon(session);
    final outcome = await daemon.restart(full: full);
    return outcome.startsWith('failed')
        ? _error('${full ? 'hot restart' : 'hot reload'} $outcome')
        : _text('${full ? 'hot restarted' : 'hot reloaded'}: $outcome');
  }

  /// A `flutter attach` to [session]'s app, kept for later reloads. Without
  /// DDS, which refuses to start while this server is connected.
  Future<FlutterDaemon> _attachDaemon(_Session session) async {
    final project =
        session.project ??
        (throw StateError(
          'hot reload needs the project: attach again with project and target',
        ));
    final daemon = await FlutterDaemon.start(
      [
        'attach',
        '--machine',
        '--no-dds',
        '--debug-url',
        session.connection.httpUri.toString(),
        '-d',
        session.device ?? 'macos',
        if (session.target case final String target) ...['-t', target],
      ],
      workingDirectory: project.path,
      logs: _logs,
      start: _start,
    );
    try {
      await daemon.started.timeout(const Duration(minutes: 3));
    } on Object {
      await daemon.stop(stopApp: false);
      rethrow;
    }
    session.daemon = daemon;
    return daemon;
  }

  static final _logsTool = Tool(
    name: 'logs',
    description:
        "The app's recent output: stdout, stderr, dart:developer log and the "
        "flutter tool's messages.",
    inputSchema: Schema.object(
      properties: {
        'lines': Schema.int(description: 'How many, newest last. Default 100.'),
        'filter': Schema.string(description: 'Only lines containing this.'),
      },
    ),
  );

  Future<CallToolResult> _logsResult(JsonObject a) async {
    final lines = _logs.tail(
      a.integerOrNull('lines') ?? 100,
      filter: a.stringOrNull('filter'),
    );
    return _text(lines.isEmpty ? 'no output yet' : lines.join('\n'));
  }

  static final _evaluateTool = Tool(
    name: 'evaluate',
    description:
        "Evaluate a Dart expression in the app's root library (its entry "
        'point) and return the result as a string.',
    inputSchema: Schema.object(
      properties: {'expression': Schema.string()},
      required: ['expression'],
    ),
  );

  /// The VM can't compile an expression itself: a connected flutter tool
  /// offers it the compiler. So the first evaluate on an app with no tool
  /// attached starts the same background attach hot reload uses.
  Future<CallToolResult> _evaluate(JsonObject a) async {
    final session =
        _session ?? (throw StateError('no app yet: call launch or attach'));
    if (session.daemon == null && session.project != null) {
      await _attachDaemon(session);
    }
    return _text(await session.connection.evaluate(a.string('expression')));
  }

  static final _stopTool = Tool(
    name: 'stop',
    description:
        'Stop driving. Ends an app that launch started; an attached app is '
        'left running unless kill is true.',
    inputSchema: Schema.object(properties: {'kill': Schema.bool()}),
  );

  Future<CallToolResult> _stop(JsonObject a) async {
    if (_session == null) return _text('no app is being driven');
    final what = await _endSession(stopApp: a.booleanOrNull('kill'));
    return _text(what);
  }

  /// Disconnects from the current app. Ends it when [stopApp] says so, or
  /// when null and this server started it.
  Future<String> _endSession({required bool? stopApp}) async {
    final session = _session;
    if (session == null) return 'nothing to stop';
    _session = null;
    session.outputFollower?.cancel();
    final started = session.launchedOnMacos || session.daemon != null;
    final end = stopApp ?? started;
    int? pid;
    if (end) {
      try {
        pid = await session.connection.pid().timeout(
          const Duration(seconds: 2),
        );
      } on Object {
        pid = null;
      }
    }
    final daemon = session.daemon;
    await daemon?.stop(stopApp: end && !session.launchedOnMacos);
    await session.connection.close();
    if (end && pid != null && (session.launchedOnMacos || daemon == null)) {
      Process.killPid(pid);
    }
    return end ? 'stopped the app' : 'disconnected; the app is still running';
  }

  @override
  Future<void> shutdown() async {
    await _endSession(stopApp: null);
    await super.shutdown();
  }
}

enum _WaitFor { idle, text, textGone, refGone }
