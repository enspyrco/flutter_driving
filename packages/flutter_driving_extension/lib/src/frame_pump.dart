import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Draws frames macOS won't ask for.
///
/// macOS stops sending frame ticks to a window that is covered, hidden or on
/// another Space, so a frame scheduled by a synthetic tap would never be
/// built or drawn: screenshots go stale and waits hang. When a frame has been
/// waiting [patience] for a tick that hasn't come, this draws it, with the
/// clock advanced by the real time passed so animations still run and
/// finish. A visible app's ticks arrive well within [patience], so it keeps
/// its real vsync.
class FramePump {
  FramePump({
    SchedulerBinding? scheduler,
    this.patience = const Duration(milliseconds: 50),
    this._periodic = Timer.periodic,
  }) : _scheduler = scheduler ?? SchedulerBinding.instance;

  final SchedulerBinding _scheduler;
  final Duration patience;
  final Timer Function(Duration, void Function(Timer)) _periodic;

  Timer? _timer;

  /// Frames this pump has drawn itself.
  int framesDrawn = 0;

  void start() {
    if (_timer != null) return;
    var lastStamp = _scheduler.currentSystemFrameTimeStamp;
    final sinceLastFrame = Stopwatch()..start();
    // Runs from the first check that finds a frame scheduled and none in
    // progress, so it measures how long that frame has waited.
    final waiting = Stopwatch();
    _timer = _periodic(const Duration(milliseconds: 16), (_) {
      final stamp = _scheduler.currentSystemFrameTimeStamp;
      if (stamp != lastStamp) {
        lastStamp = stamp;
        sinceLastFrame.reset();
      }
      if (!_scheduler.hasScheduledFrame ||
          _scheduler.schedulerPhase != SchedulerPhase.idle) {
        waiting
          ..stop()
          ..reset();
        return;
      }
      waiting.start();
      if (waiting.elapsed < patience) return;
      waiting
        ..stop()
        ..reset();
      lastStamp = stamp + sinceLastFrame.elapsed;
      sinceLastFrame.reset();
      framesDrawn++;
      _scheduler
        ..handleBeginFrame(lastStamp)
        ..handleDrawFrame();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
