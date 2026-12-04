import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:checked_json/checked_json.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

import 'frame_pump.dart';
import 'keyboard.dart';
import 'pointer_injector.dart';
import 'screenshot.dart' as shot;
import 'semantics_snapshot.dart';
import 'widget_finder.dart';

/// The line the app prints its VM service address on, so a launcher that
/// started it without `flutter run` can find it.
const vmServiceMarker = 'flutter_driving-vm-service:';

bool _enabled = false;

/// Lets a flutter_driving client drive this app over the Dart VM service:
/// registers one `ext.flutter_driving.<kind>` method per [RequestKind].
///
/// Call it at the top of a driven entry point, before `runApp`:
///
/// ```dart
/// void main() {
///   enableFlutterDriving();
///   app.main();
/// }
/// ```
///
/// [drawFramesWhenHidden] draws frames macOS stops asking for while the
/// window is covered or hidden (see [FramePump]). [announceVmService] prints
/// the VM service address after [vmServiceMarker].
void enableFlutterDriving({
  bool drawFramesWhenHidden = true,
  bool announceVmService = true,
}) {
  if (_enabled) return;
  _enabled = true;
  WidgetsFlutterBinding.ensureInitialized();
  final driver = _Driver();
  for (final kind in RequestKind.values) {
    registerExtension(
      '$extensionMethodPrefix${kind.name}',
      (_, parameters) => driver.handle(kind, parameters),
    );
  }
  if (drawFramesWhenHidden) FramePump().start();
  if (announceVmService) unawaited(_announceVmService());
}

Future<void> _announceVmService() async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if ((await Service.getInfo()).serverWebSocketUri case final Uri uri) {
      debugPrintSynchronously('$vmServiceMarker $uri');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

class _Driver {
  final _semantics = SemanticsReader();
  final _finder = WidgetFinder();
  final _pointer = PointerInjector();
  final _keyboard = Keyboard();
  final _typer = TextTyper();

  /// Requests run one at a time: a gesture spread over real time must not
  /// interleave with another.
  Future<void> _queue = Future.value();

  Future<ServiceExtensionResponse> handle(
    RequestKind kind,
    Map<String, String> parameters,
  ) {
    final reply = Completer<DrivingReply>();
    _queue = _queue.then((_) async {
      reply.complete(await _run(kind, parameters));
    });
    return reply.future.then(
      (r) => ServiceExtensionResponse.result(jsonEncode(r.toJson())),
    );
  }

  Future<DrivingReply> _run(
    RequestKind kind,
    Map<String, String> parameters,
  ) async {
    final DrivingRequest request;
    try {
      request = DrivingRequest.fromJson(
        JsonObject.decode(parameters[requestParameter] ?? '{}'),
      );
    } on FormatException catch (e) {
      return Failed('bad request: ${e.message}');
    }
    if (request.kind != kind) {
      return Failed(
        'a ${request.kind.name} request was sent to the ${kind.name} method',
      );
    }
    try {
      return await _carryOut(request);
    } on Object catch (e, stack) {
      return Failed('$e\n${_firstFrames(stack)}');
    }
  }

  Future<DrivingReply> _carryOut(DrivingRequest request) async {
    switch (request) {
      case SnapshotRequest():
        await _semantics.ensureOn();
        await _settle();
        return _semantics.snapshot();
      case PointerRequest(
        :final gesture,
        :final target,
        :final device,
        :final button,
      ):
        final at = await _pointOf(target);
        if (at == null) return _unlocatable(target);
        final detail = await _pointer.perform(
          gesture,
          at,
          device ?? PointerInjector.defaultDevice(),
          button,
        );
        await _settle();
        return Done(detail);
      case ActionRequest(:final ref, :final action):
        await _semantics.ensureOn();
        final found = _semantics.lookUp(ref);
        if (found == null) return _gone(ref);
        final semanticsAction = semanticsActionFor(action);
        if (!found.node.getSemanticsData().hasAction(semanticsAction)) {
          return Failed('$ref has no ${action.name} action');
        }
        _semantics.perform(ref, semanticsAction);
        await _settle();
        return Done('${action.name} on $ref');
      case TypeRequest(:final text, :final into, :final replace, :final submit):
        if (into != null) {
          final at = await _pointOf(into);
          if (at == null) return _unlocatable(into);
          await _pointer.perform(
            const Tap(),
            at,
            PointerInjector.defaultDevice(),
            null,
          );
          await _settle();
        }
        final field = await _poll(
          _typer.focusedField,
          const Duration(seconds: 1),
        );
        if (field == null) {
          return const Failed(
            'no text field has focus; pass `into` to tap one first',
          );
        }
        final detail = _typer.type(
          field,
          text,
          replace: replace,
          submit: submit,
        );
        await _settle();
        return Done(detail);
      case PressRequest(:final combo):
        await _keyboard.press(combo);
        await _settle();
        return Done('pressed $combo');
      case ScreenshotRequest(:final area, :final scale):
        await _settle();
        final view = WidgetsBinding.instance.renderViews.first;
        final Rect rect;
        switch (area) {
          case WholeWindow():
            rect = Offset.zero & view.size;
          case AreaOfRect(rect: final r):
            rect = Rect.fromLTWH(r.left, r.top, r.width, r.height);
          case AreaOfElement(:final ref):
            final found = await _rectOf(ref);
            if (found == null) return _gone(ref);
            rect = found;
        }
        return shot.screenshot(rect, scale);
      case WaitRequest(:final until, :final timeout):
        return _wait(until, timeout);
      case FindRequest(:final by):
        return _finder.find(by);
    }
  }

  /// Where [target] is now, or null when it names an element that has gone.
  Future<Offset?> _pointOf(Target target) async => switch (target) {
    LogicalPoint(:final x, :final y) => Offset(x, y),
    final ElementRef ref => (await _rectOf(ref))?.center,
  };

  static Failed _unlocatable(Target target) => switch (target) {
    final ElementRef ref => _gone(ref),
    LogicalPoint() => Failed('$target could not be located'),
  };

  Future<Rect?> _rectOf(ElementRef ref) async {
    switch (ref) {
      case final SemanticsRef ref:
        await _semantics.ensureOn();
        return _semantics.lookUp(ref)?.rect;
      case final WidgetRef ref:
        return switch (_finder.lookUp(ref)) {
          final Element element => windowRect(element),
          null => null,
        };
    }
  }

  Future<DrivingReply> _wait(WaitCondition until, Duration timeout) async {
    final clock = Stopwatch()..start();
    if (until is TextAppears || until is TextGone || until is RefGone) {
      await _semantics.ensureOn();
    }
    Future<bool> holds() async => switch (until) {
      Idle() => _isIdle,
      TextAppears(:final text) => _shows(text),
      TextGone(:final text) => !_shows(text),
      RefGone(:final ref) => await _rectOf(ref) == null,
    };
    while (!await holds()) {
      if (clock.elapsed >= timeout) {
        return Failed(
          'still waiting after ${timeout.inMilliseconds} ms for '
          '${until.toJson()}',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return Waited(clock.elapsed);
  }

  bool _shows(String text) =>
      _semantics.showsText(text) || _finder.showsText(text);

  static bool get _isIdle {
    final scheduler = SchedulerBinding.instance;
    return !scheduler.hasScheduledFrame &&
        scheduler.schedulerPhase == SchedulerPhase.idle &&
        scheduler.transientCallbackCount == 0;
  }

  /// Lets the frame a change scheduled be built and drawn, so the next
  /// request sees the app as a person would.
  static Future<void> _settle() async {
    final binding = WidgetsBinding.instance;
    if (!binding.hasScheduledFrame &&
        binding.schedulerPhase == SchedulerPhase.idle) {
      return;
    }
    await binding.endOfFrame.timeout(
      const Duration(seconds: 1),
      onTimeout: () {},
    );
  }

  static Future<T?> _poll<T extends Object>(
    T? Function() read,
    Duration timeout,
  ) async {
    final clock = Stopwatch()..start();
    while (true) {
      if (read() case final T value) return value;
      if (clock.elapsed >= timeout) return null;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  static Failed _gone(ElementRef ref) => Failed(switch (ref) {
    SemanticsRef() => '$ref is not in the semantics tree now; take a snapshot',
    WidgetRef() => '$ref is not on screen now; run find again',
  });

  static String _firstFrames(StackTrace stack) =>
      stack.toString().split('\n').take(6).join('\n');
}
