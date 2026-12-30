import 'package:flutter_driving_api/flutter_driving_api.dart';

import 'app_connection.dart';
import 'element_to_watch.dart';

/// How long a snapshot or screenshot waits for running animations, such as a
/// menu fading in, before reading the screen.
const animationLimit = Duration(seconds: 1);

/// The reply to [request] once animations have finished, since a node fading
/// in has no semantics and is drawn half-transparent; [still] is false when
/// they were still running at [animationLimit].
Future<({DrivingReply reply, bool still})> settled(
  AppConnection connection,
  DrivingRequest request,
) async {
  final waited = await connection.send(
    const WaitRequest(Idle(), timeout: animationLimit),
  );
  return (reply: await connection.send(request), still: waited is Waited);
}

/// An element about to be tapped, as it was drawn just before.
class WatchedElement {
  WatchedElement._(this._connection, this._ref, this._before);

  /// The element [request] is about to tap, when the tree in [seen] may not
  /// show what the tap does; null when there is none, or when it would not
  /// hold still to be compared.
  ///
  /// A mouse is moved onto the element first, as the tap itself would, so its
  /// hover highlight is in the picture before as well as the one after.
  static Future<WatchedElement?> beforeSending(
    DrivingRequest request,
    AppConnection connection,
    SnapshotReply seen,
  ) async {
    final ref = elementToWatch(request, seen);
    if (ref == null) return null;
    if (request case PointerRequest(:final target, :final device)) {
      final pointer =
          device ??
          (await connection.isOnDesktop()
              ? PointerDevice.mouse
              : PointerDevice.touch);
      if (pointer == PointerDevice.mouse || pointer == PointerDevice.stylus) {
        await connection.send(
          PointerRequest(
            gesture: const Hover(),
            target: target,
            device: pointer,
          ),
        );
      }
    }
    final before = await _picture(connection, ref);
    return before == null ? null : WatchedElement._(connection, ref, before);
  }

  final AppConnection _connection;
  final ElementRef _ref;
  final ImageReply _before;

  /// Whether the element is drawn differently now, as the end of a sentence
  /// saying the tree has not changed; null when it won't hold still.
  Future<String?> report() async {
    final after = await _picture(_connection, _ref);
    if (after == null) return null;
    return after.pngBase64 == _before.pngBase64
        ? ", and what is drawn in $_ref's box is the same as before; a "
              'change painted elsewhere shows in a screenshot'
        : ", but what is drawn in $_ref's box is different from just before "
              'this action';
  }

  static Future<ImageReply?> _picture(
    AppConnection connection,
    ElementRef ref,
  ) async {
    final (:reply, :still) = await settled(
      connection,
      ScreenshotRequest(area: AreaOfElement(ref)),
    );
    return reply is ImageReply && still ? reply : null;
  }
}
