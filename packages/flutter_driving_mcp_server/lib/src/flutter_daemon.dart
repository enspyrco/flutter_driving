import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart';

import 'log_buffer.dart';

/// Starts a process, as [Process.start] does.
typedef StartProcess = Future<Process> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

Future<Process> startProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) => Process.start(executable, arguments, workingDirectory: workingDirectory);

/// A `flutter run` or `flutter attach` process speaking the tool's
/// `--machine` protocol: one JSON array per line, events and replies out,
/// commands in.
class FlutterDaemon {
  FlutterDaemon._(this._process, this._logs) {
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine);
    _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _logs.add('flutter', line));
    unawaited(
      _process.exitCode.then((code) {
        _exited = true;
        final error = StateError('the flutter tool exited with code $code');
        if (!_debugUri.isCompleted) _debugUri.completeError(error);
        if (!_started.isCompleted) _started.completeError(error);
        for (final reply in _pending.values) {
          reply.completeError(error);
        }
        _pending.clear();
      }),
    );
  }

  /// Runs `flutter` with [arguments] (which must include `--machine`) in
  /// [workingDirectory].
  static Future<FlutterDaemon> start(
    List<String> arguments, {
    required String workingDirectory,
    required LogBuffer logs,
    StartProcess start = startProcess,
  }) async => FlutterDaemon._(
    await start('flutter', arguments, workingDirectory: workingDirectory),
    logs,
  );

  final Process _process;
  final LogBuffer _logs;
  final _debugUri = Completer<Uri>();
  final _pending = <int, Completer<JsonObject>>{};
  var _nextId = 1;
  String? _appId;
  var _exited = false;

  /// The VM service address, once the tool reports it.
  Future<Uri> get debugUri => _debugUri.future;

  final _started = Completer<void>();

  /// Completes once the tool reports the app started, when its compiler is
  /// ready for reloads and expressions.
  Future<void> get started => _started.future;

  void _onLine(String line) {
    final message = switch (_decodeMessage(line)) {
      final JsonObject m => m,
      null => null,
    };
    if (message == null) {
      _logs.add('flutter', line);
      return;
    }
    if (message.integerOrNull('id') case final int id) {
      _pending.remove(id)?.complete(message);
      return;
    }
    final params = message.objectOrNull('params') ?? JsonObject.empty;
    switch (_DaemonEvent.parse(message.stringOrNull('event'))) {
      case _DaemonEvent.appStart:
        _appId = params.stringOrNull('appId');
      case _DaemonEvent.appDebugPort:
        final uri = Uri.tryParse(params.stringOrNull('wsUri') ?? '');
        if (uri != null && !_debugUri.isCompleted) _debugUri.complete(uri);
      case _DaemonEvent.appStarted:
        if (!_started.isCompleted) _started.complete();
      case _DaemonEvent.appLog:
        _logs.add('app', params.stringOrNull('log') ?? '');
      case _DaemonEvent.daemonLogMessage || _DaemonEvent.appProgress:
        if (params.stringOrNull('message') case final String text) {
          _logs.add('flutter', text);
        }
      case null:
        break;
    }
  }

  static JsonObject? _decodeMessage(String line) {
    if (!line.startsWith('[{')) return null;
    try {
      return switch (decodeJsonRefusingDuplicateKeysAndUnsafeIntegers(line)) {
        [final Object? only] => JsonObject.parse(only),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Future<JsonObject> _command(String method, Map<String, Object?> params) {
    if (_exited) {
      return Future.error(StateError('the flutter tool is no longer running'));
    }
    final id = _nextId++;
    final reply = Completer<JsonObject>();
    _pending[id] = reply;
    _process.stdin.writeln(
      jsonEncode([
        {'id': id, 'method': method, 'params': params},
      ]),
    );
    return reply.future;
  }

  /// A hot reload, or a hot restart when [full]. Returns what the tool said.
  Future<String> restart({required bool full}) async {
    final appId = _appId;
    if (appId == null) return 'the flutter tool has not started the app yet';
    final reply = await _command('app.restart', {
      'appId': appId,
      'fullRestart': full,
      'pause': false,
      'reason': 'flutter_driving',
    }).timeout(const Duration(minutes: 2));
    if (reply.objectOrNull('error') != null || reply.raw('error') != null) {
      return 'failed: ${reply.raw('error')}';
    }
    final result = reply.objectOrNull('result');
    final code = result?.integerOrNull('code') ?? 0;
    final message = result?.stringOrNull('message') ?? '';
    return code == 0
        ? (message.isEmpty ? 'done' : message)
        : 'failed ($code): $message';
  }

  /// Asks the tool to stop the app, then ends the tool.
  Future<void> stop({bool stopApp = true}) async {
    if (_exited) return;
    if (_appId case final String appId) {
      try {
        await _command(stopApp ? 'app.stop' : 'app.detach', {
          'appId': appId,
        }).timeout(const Duration(seconds: 5));
      } on Object {
        // The kill below ends the tool either way.
      }
    }
    _process.kill();
  }
}

/// The daemon events this client acts on.
enum _DaemonEvent {
  appStart('app.start'),
  appDebugPort('app.debugPort'),
  appStarted('app.started'),
  appLog('app.log'),
  appProgress('app.progress'),
  daemonLogMessage('daemon.logMessage');

  const _DaemonEvent(this.wireName);

  final String wireName;

  static _DaemonEvent? parse(String? name) =>
      values.where((e) => e.wireName == name).firstOrNull;
}
