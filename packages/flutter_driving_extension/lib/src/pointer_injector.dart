import 'dart:developer';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

/// The time on the engine's monotonic clock, as pointer events carry it.
Duration monotonicNow() => Duration(microseconds: Timeline.now);

/// Waits out [duration] in real time.
Future<void> realDelay(Duration duration) => Future<void>.delayed(duration);

/// Sends gestures into the app as if the hardware had: timestamps from a
/// real clock and moves spread over real time at about 60 Hz, so velocity
/// tracking, flings, double-tap and long-press timers behave as they would
/// for a person.
class PointerInjector {
  PointerInjector({
    void Function(PointerEvent event)? dispatch,
    this._now = monotonicNow,
    this._delay = realDelay,
  }) : _dispatch = dispatch ?? GestureBinding.instance.handlePointerEvent;

  final void Function(PointerEvent event) _dispatch;
  final Duration Function() _now;
  final Future<void> Function(Duration) _delay;

  static const _frame = Duration(milliseconds: 16);

  // Far above the engine's own pointer and device numbers, so injected
  // events never continue a real pointer's stream.
  var _nextPointer = 1 << 24;
  static const _deviceBase = 1 << 24;

  /// Where each device's pointer last was, for devices that have been added.
  final _lastPosition = <PointerDevice, Offset>{};

  int get _viewId =>
      WidgetsBinding.instance.renderViews.first.flutterView.viewId;

  int _device(PointerDevice device) => _deviceBase + device.index;

  static ui.PointerDeviceKind _kind(PointerDevice device) => switch (device) {
    PointerDevice.mouse => ui.PointerDeviceKind.mouse,
    PointerDevice.touch => ui.PointerDeviceKind.touch,
    PointerDevice.trackpad => ui.PointerDeviceKind.trackpad,
    PointerDevice.stylus => ui.PointerDeviceKind.stylus,
  };

  static int _buttons(PointerDevice device, MouseButton? button) =>
      switch ((device, button)) {
        (PointerDevice.mouse, MouseButton.secondary) => kSecondaryMouseButton,
        (PointerDevice.mouse, MouseButton.middle) => kMiddleMouseButton,
        (PointerDevice.stylus, MouseButton.secondary) => kSecondaryStylusButton,
        _ => kPrimaryButton,
      };

  /// The device a request without one uses: mouse on desktop, touch on
  /// mobile.
  static PointerDevice defaultDevice() => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => PointerDevice.mouse,
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => PointerDevice.touch,
  };

  /// Performs [gesture] at [at] as [device] would.
  Future<String> perform(
    Gesture gesture,
    Offset at,
    PointerDevice device,
    MouseButton? button,
  ) async {
    switch (gesture) {
      case Tap():
        await _press(
          at,
          device,
          button,
          hold: const Duration(milliseconds: 50),
        );
        return 'tapped at ${_point(at)}';
      case DoubleTap():
        await _press(
          at,
          device,
          button,
          hold: const Duration(milliseconds: 40),
        );
        await _delay(const Duration(milliseconds: 80));
        await _press(
          at,
          device,
          button,
          hold: const Duration(milliseconds: 40),
        );
        return 'double-tapped at ${_point(at)}';
      case LongPress(:final duration):
        await _press(
          at,
          device,
          button,
          hold: duration ?? const Duration(milliseconds: 700),
        );
        return 'long-pressed at ${_point(at)}';
      case Hover():
        await _hoverTo(at, device);
        return 'hovering at ${_point(at)}';
      case DragBy(:final by, :final duration):
        final offset = Offset(by.dx, by.dy);
        final time = duration ?? const Duration(milliseconds: 300);
        if (device == PointerDevice.trackpad) {
          await _panZoom(at, pan: offset, scale: 1, duration: time);
          return 'two-finger panned ${_point(offset)} at ${_point(at)}';
        }
        await _drag(at, offset, device, button, time, settle: false);
        return 'dragged from ${_point(at)} to ${_point(at + offset)}';
      case ScrollBy(:final by, :final duration):
        final offset = Offset(by.dx, by.dy);
        final time = duration ?? const Duration(milliseconds: 300);
        switch (device) {
          case PointerDevice.mouse:
            await _wheel(at, offset, time);
          case PointerDevice.trackpad:
            // Fingers move against the direction the content scrolls.
            await _panZoom(at, pan: -offset, scale: 1, duration: time);
          case PointerDevice.touch || PointerDevice.stylus:
            await _drag(at, -offset, device, button, time, settle: true);
        }
        return 'scrolled ${_point(offset)} at ${_point(at)} by ${device.name}';
      case Pinch(:final scale, :final duration):
        final time = duration ?? const Duration(milliseconds: 400);
        switch (device) {
          case PointerDevice.trackpad || PointerDevice.mouse:
            await _panZoom(at, pan: Offset.zero, scale: scale, duration: time);
          case PointerDevice.touch || PointerDevice.stylus:
            await _twoFingerPinch(at, scale, device, time);
        }
        return 'pinched by $scale at ${_point(at)}';
    }
  }

  /// Adds [device] the first time it is used, as the embedder does before a
  /// mouse or trackpad's first event.
  void _addIfNew(PointerDevice device, Offset at) {
    if (_lastPosition.containsKey(device)) return;
    _dispatch(
      PointerAddedEvent(
        viewId: _viewId,
        timeStamp: _now(),
        kind: _kind(device),
        device: _device(device),
        position: at,
      ),
    );
    _lastPosition[device] = at;
  }

  /// Moves a hovering mouse or stylus from where it was to [to].
  Future<void> _hoverTo(Offset to, PointerDevice device) async {
    _addIfNew(device, to);
    final from = _lastPosition[device]!;
    final steps = from == to ? 1 : 6;
    for (var step = 1; step <= steps; step++) {
      final position = Offset.lerp(from, to, step / steps)!;
      _dispatch(
        PointerHoverEvent(
          viewId: _viewId,
          timeStamp: _now(),
          kind: _kind(device),
          device: _device(device),
          position: position,
          delta: position - _lastPosition[device]!,
        ),
      );
      _lastPosition[device] = position;
      if (step < steps) await _delay(_frame);
    }
  }

  Future<void> _press(
    Offset at,
    PointerDevice device,
    MouseButton? button, {
    required Duration hold,
  }) async {
    final pointer = await _down(at, device, button);
    await _delay(hold);
    _up(pointer, at, device);
  }

  /// Puts a pointer down at [at] and returns its number. Mice and styluses
  /// hover there first, since a real one has to get there.
  Future<int> _down(
    Offset at,
    PointerDevice device,
    MouseButton? button,
  ) async {
    if (device == PointerDevice.mouse || device == PointerDevice.stylus) {
      await _hoverTo(at, device);
    } else {
      _addIfNew(device, at);
    }
    final pointer = _nextPointer++;
    _dispatch(
      PointerDownEvent(
        viewId: _viewId,
        timeStamp: _now(),
        pointer: pointer,
        kind: _kind(device),
        device: _device(device),
        position: at,
        buttons: _buttons(device, button),
      ),
    );
    _lastPosition[device] = at;
    return pointer;
  }

  void _move(
    int pointer,
    Offset to,
    Offset from,
    PointerDevice device,
    MouseButton? button, {
    int deviceOffset = 0,
  }) => _dispatch(
    PointerMoveEvent(
      viewId: _viewId,
      timeStamp: _now(),
      pointer: pointer,
      kind: _kind(device),
      device: _device(device) + deviceOffset,
      position: to,
      delta: to - from,
      buttons: _buttons(device, button),
    ),
  );

  void _up(
    int pointer,
    Offset at,
    PointerDevice device, {
    int deviceOffset = 0,
  }) {
    _dispatch(
      PointerUpEvent(
        viewId: _viewId,
        timeStamp: _now(),
        pointer: pointer,
        kind: _kind(device),
        device: _device(device) + deviceOffset,
        position: at,
      ),
    );
    if (deviceOffset == 0) _lastPosition[device] = at;
  }

  /// Presses at [from], moves by [by] over [duration], releases. With
  /// [settle], the pointer rests before release so nothing flings and the
  /// content stops where the pointer did.
  Future<void> _drag(
    Offset from,
    Offset by,
    PointerDevice device,
    MouseButton? button,
    Duration duration, {
    required bool settle,
  }) async {
    final pointer = await _down(from, device, button);
    final steps = _steps(duration);
    var last = from;
    for (var step = 1; step <= steps; step++) {
      await _delay(_frame);
      // Even steps, so the pointer is still moving at release and a quick
      // drag flings as a swipe would.
      final next = from + by * (step / steps);
      _move(pointer, next, last, device, button);
      last = next;
    }
    if (settle) {
      // A move after a pause longer than the velocity tracker's 40 ms
      // "stopped" threshold leaves no velocity to fling with.
      await _delay(const Duration(milliseconds: 60));
      _move(pointer, last, last, device, button);
    }
    await _delay(_frame);
    _up(pointer, last, device);
  }

  /// Mouse wheel ticks adding up to [by], spread over [duration].
  Future<void> _wheel(Offset at, Offset by, Duration duration) async {
    await _hoverTo(at, PointerDevice.mouse);
    final steps = math.max(
      1,
      math.min(_steps(duration), (by.distance / 20).ceil()),
    );
    for (var step = 0; step < steps; step++) {
      _dispatch(
        PointerScrollEvent(
          viewId: _viewId,
          timeStamp: _now(),
          kind: ui.PointerDeviceKind.mouse,
          device: _device(PointerDevice.mouse),
          position: at,
          scrollDelta: by / steps.toDouble(),
        ),
      );
      if (step < steps - 1) await _delay(_frame);
    }
  }

  /// A trackpad gesture: two fingers that pan by [pan] and spread by [scale]
  /// together over [duration], as macOS reports them.
  Future<void> _panZoom(
    Offset at, {
    required Offset pan,
    required double scale,
    required Duration duration,
  }) async {
    const device = PointerDevice.trackpad;
    _addIfNew(device, at);
    final pointer = _nextPointer++;
    _dispatch(
      PointerPanZoomStartEvent(
        viewId: _viewId,
        timeStamp: _now(),
        device: _device(device),
        pointer: pointer,
        position: at,
      ),
    );
    final steps = _steps(duration);
    var lastPan = Offset.zero;
    for (var step = 1; step <= steps; step++) {
      await _delay(_frame);
      final t = _easeInOut(step / steps);
      final nextPan = pan * t;
      _dispatch(
        PointerPanZoomUpdateEvent(
          viewId: _viewId,
          timeStamp: _now(),
          device: _device(device),
          pointer: pointer,
          position: at,
          pan: nextPan,
          panDelta: nextPan - lastPan,
          scale: 1 + (scale - 1) * t,
        ),
      );
      lastPan = nextPan;
    }
    await _delay(_frame);
    _dispatch(
      PointerPanZoomEndEvent(
        viewId: _viewId,
        timeStamp: _now(),
        device: _device(device),
        pointer: pointer,
        position: at,
      ),
    );
  }

  /// Two fingers either side of [at], moved apart or together by [scale].
  Future<void> _twoFingerPinch(
    Offset at,
    double scale,
    PointerDevice device,
    Duration duration,
  ) async {
    const spread = Offset(60, 0);
    final first = await _down(at - spread, device, null);
    final second = _nextPointer++;
    _dispatch(
      PointerDownEvent(
        viewId: _viewId,
        timeStamp: _now(),
        pointer: second,
        kind: _kind(device),
        device: _device(device) + 100,
        position: at + spread,
        buttons: kPrimaryButton,
      ),
    );
    final steps = _steps(duration);
    var lastSpread = spread;
    for (var step = 1; step <= steps; step++) {
      await _delay(_frame);
      final nextSpread = spread * (1 + (scale - 1) * _easeInOut(step / steps));
      _move(first, at - nextSpread, at - lastSpread, device, null);
      _move(
        second,
        at + nextSpread,
        at + lastSpread,
        device,
        null,
        deviceOffset: 100,
      );
      lastSpread = nextSpread;
    }
    await _delay(_frame);
    _up(second, at + lastSpread, device, deviceOffset: 100);
    _up(first, at - lastSpread, device);
  }

  static int _steps(Duration duration) =>
      math.max(1, (duration.inMicroseconds / _frame.inMicroseconds).round());

  static double _easeInOut(double t) => Curves.easeInOut.transform(t);

  static String _point(Offset offset) =>
      '(${offset.dx.toStringAsFixed(0)},${offset.dy.toStringAsFixed(0)})';
}
