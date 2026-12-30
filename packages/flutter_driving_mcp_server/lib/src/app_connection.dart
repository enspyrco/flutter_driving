import 'dart:async';
import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

import 'log_buffer.dart';

/// One open VM service connection to a driven app, kept for the whole
/// session so each request costs a round trip, not a reconnect.
class AppConnection {
  AppConnection._(this.uri, this._service, this.logs);

  /// Connects to the VM service at [uri] and follows the app's output into
  /// [logs].
  static Future<AppConnection> connect(
    Uri uri,
    LogBuffer logs, {
    Future<VmService> Function(String) connectTo = vmServiceConnectUri,
  }) async {
    final service = await connectTo(_webSocketUri(uri).toString());
    final connection = AppConnection._(uri, service, logs);
    await connection._listen();
    return connection;
  }

  final Uri uri;
  final VmService _service;
  final LogBuffer logs;
  String? _isolateId;
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// Accepts `http://host:port/token=/`, `ws://…/ws` or either without the
  /// trailing slash, as tools print them.
  static Uri _webSocketUri(Uri uri) {
    const webSocketSchemes = {'http': 'ws', 'https': 'wss'};
    final scheme = webSocketSchemes[uri.scheme] ?? uri.scheme;
    var path = uri.path;
    if (!path.endsWith('/ws')) {
      path = path.endsWith('/') ? '${path}ws' : '$path/ws';
    }
    return uri.replace(scheme: scheme, path: path);
  }

  /// The address as `http://host:port/token=/`, the only form `flutter
  /// attach --debug-url` connects to: given the `ws://…/ws` form it waits
  /// forever.
  Uri get httpUri {
    final ws = _webSocketUri(uri);
    const httpSchemes = {'ws': 'http', 'wss': 'https'};
    return ws.replace(
      scheme: httpSchemes[ws.scheme] ?? ws.scheme,
      path: ws.path.substring(0, ws.path.length - 'ws'.length),
    );
  }

  Future<void> _listen() async {
    void decode(String source, Event event) {
      if (event.bytes case final String bytes) {
        logs.add(
          source,
          utf8.decode(base64Decode(bytes), allowMalformed: true),
        );
      }
    }

    _subscriptions
      ..add(_service.onStdoutEvent.listen((e) => decode('stdout', e)))
      ..add(_service.onStderrEvent.listen((e) => decode('stderr', e)))
      ..add(
        _service.onLoggingEvent.listen((e) {
          final record = e.logRecord;
          final message = record?.message?.valueAsString;
          if (message != null) {
            logs.add(
              'log ${record?.loggerName?.valueAsString ?? ''}'.trim(),
              message,
            );
          }
        }),
      )
      ..add(
        _service.onIsolateEvent.listen((e) {
          if (e.kind == EventKind.kIsolateExit && e.isolate?.id == _isolateId) {
            _isolateId = null;
          }
        }),
      );
    for (final stream in [
      EventStreams.kStdout,
      EventStreams.kStderr,
      EventStreams.kLogging,
      EventStreams.kIsolate,
    ]) {
      try {
        await _service.streamListen(stream);
      } on RPCError {
        // Already listened to by this client.
      }
    }
  }

  /// The isolate that registered the flutter_driving extension, waiting up
  /// to [timeout] for it to appear, as it does just after a hot restart.
  Future<String> _drivenIsolate({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_isolateId case final String id) return id;
    final probe = const SnapshotRequest().method;
    final clock = Stopwatch()..start();
    while (true) {
      final vm = await _service.getVM();
      for (final ref in vm.isolates ?? const <IsolateRef>[]) {
        final id = ref.id;
        if (id == null) continue;
        final isolate = await _service.getIsolate(id);
        if (isolate.extensionRPCs?.contains(probe) ?? false) {
          return _isolateId = id;
        }
      }
      if (clock.elapsed > timeout) {
        throw StateError(
          'no isolate registered $probe within ${timeout.inSeconds} s: '
          'is the app running an entry point that calls '
          'enableFlutterDriving()?',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Sends [request] to the app and returns its reply.
  Future<DrivingReply> send(DrivingRequest request) async {
    final isolateId = await _drivenIsolate();
    final Response response;
    try {
      response = await _service.callServiceExtension(
        request.method,
        isolateId: isolateId,
        args: {requestParameter: jsonEncode(request.toJson())},
      );
    } on RPCError catch (e) {
      // The isolate may have been replaced by a hot restart.
      _isolateId = null;
      return Failed('the VM service refused ${request.method}: ${e.message}');
    }
    final json = JsonObject.parse(response.json);
    if (json == null) return const Failed('the app replied with no object');
    // The VM service adds the response's type beside the extension's fields.
    return DrivingReply.fromJson(json.without({'type'}));
  }

  /// Evaluates [expression] in the root library of the driven isolate.
  Future<String> evaluate(String expression) async {
    final isolateId = await _drivenIsolate();
    final isolate = await _service.getIsolate(isolateId);
    final library = isolate.rootLib?.id;
    if (library == null) return 'the isolate has no root library';
    final result = await _service.evaluate(isolateId, library, expression);
    return switch (result) {
      InstanceRef(:final valueAsString?, :final valueAsStringIsTruncated) =>
        valueAsStringIsTruncated ?? false ? '$valueAsString…' : valueAsString,
      InstanceRef(:final classRef) => 'an instance of ${classRef?.name}',
      ErrorRef(:final message) => 'error: $message',
      _ => '$result',
    };
  }

  /// The app's process id, as the VM reports it.
  Future<int?> pid() async => (await _service.getVM()).pid;

  /// Whether the app runs on a desktop, where a tap is a mouse click unless
  /// the request says otherwise.
  Future<bool> isOnDesktop() async => const {
    'macos',
    'windows',
    'linux',
  }.contains((await _service.getVM()).operatingSystem);

  Future<void> close() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _service.dispose();
  }
}
