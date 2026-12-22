import 'package:checked_json/checked_json.dart';

import 'geometry.dart';
import 'key_combo.dart';
import 'node_vocabulary.dart';
import 'target.dart';

/// What a client asks the in-app extension to do. Each request travels as one
/// JSON object in the `request` parameter of the extension method its
/// [kind] names.
sealed class DrivingRequest {
  const DrivingRequest();

  RequestKind get kind;

  /// The request [json] holds, read strictly: an unknown field is refused.
  factory DrivingRequest.fromJson(JsonObject json) => json.strictly(
    (r) => switch (r.oneOf('kind', RequestKind.values, (k) => k.name)) {
      RequestKind.snapshot => const SnapshotRequest(),
      RequestKind.pointer => PointerRequest(
        gesture: r.decoded('gesture', Gesture.fromJson),
        target: r.decoded('target', Target.fromJson),
        device: r.parsedOrNull(
          'device',
          _device,
          const WantedPhrase('a pointer device'),
        ),
        button: r.parsedOrNull(
          'button',
          _button,
          const WantedPhrase('a mouse button'),
        ),
      ),
      RequestKind.action => ActionRequest(
        r.parsed(
          'ref',
          SemanticsRef.parse,
          const WantedPhrase('a semantics ref like s12'),
        ),
        r.oneOf('action', DrivingAction.values, (a) => a.name),
      ),
      RequestKind.type => TypeRequest(
        r.string('text'),
        into: r.decodedOrNull('into', Target.fromJson),
        replace: r.booleanOrNull('replace') ?? false,
        submit: r.booleanOrNull('submit') ?? false,
      ),
      RequestKind.press => PressRequest(
        r.parsed(
          'combo',
          KeyCombo.parse,
          const WantedPhrase('a key combo like meta+f'),
        ),
      ),
      RequestKind.screenshot => ScreenshotRequest(
        area:
            r.decodedOrNull('area', ScreenshotArea.fromJson) ??
            const WholeWindow(),
        scale: r.numberOrNull('scale')?.toDouble() ?? 1,
      ),
      RequestKind.wait => WaitRequest(
        r.decoded('until', WaitCondition.fromJson),
        timeout: Duration(milliseconds: r.integer('timeoutMs')),
      ),
      RequestKind.find => FindRequest(r.decoded('by', FindBy.fromJson)),
    },
  );

  /// The extension method this request is sent to.
  String get method => '$extensionMethodPrefix${kind.name}';

  JsonObject toJson() => JsonObject.merge([
    JsonObject.of({'kind': kind.name}),
    _fields(),
  ]);

  JsonObject _fields();
}

/// Every extension method's name starts with this.
const extensionMethodPrefix = 'ext.flutter_driving.';

/// The parameter each extension method reads its request from.
const requestParameter = 'request';

/// The kinds of request, one extension method each.
enum RequestKind {
  snapshot,
  pointer,
  action,
  type,
  press,
  screenshot,
  wait,
  find,
}

/// The semantics tree as the app's accessibility services see it.
final class SnapshotRequest extends DrivingRequest {
  const SnapshotRequest();

  @override
  RequestKind get kind => RequestKind.snapshot;

  @override
  JsonObject _fields() => JsonObject.empty;
}

/// Pointer hardware an injected gesture claims to come from. Widgets treat
/// them differently: desktop text selection claims touch drags, and only a
/// trackpad sends pan-zoom events.
enum PointerDevice { mouse, touch, trackpad, stylus }

/// A mouse button.
enum MouseButton { primary, secondary, middle }

PointerDevice? _device(String name) => byName(PointerDevice.values, name);

MouseButton? _button(String name) => byName(MouseButton.values, name);

/// A synthetic gesture at a [target], as [device] would send it. Without a
/// [device] the app picks: mouse on desktop, touch on mobile.
final class PointerRequest extends DrivingRequest {
  const PointerRequest({
    required this.gesture,
    required this.target,
    this.device,
    this.button,
  });

  final Gesture gesture;
  final Target target;
  final PointerDevice? device;
  final MouseButton? button;

  @override
  RequestKind get kind => RequestKind.pointer;

  @override
  JsonObject _fields() => JsonObject.of({
    'gesture': gesture.toJson(),
    'target': target.toJson(),
    'device': ?device?.name,
    'button': ?button?.name,
  });
}

enum _GestureKind { tap, doubleTap, longPress, drag, hover, scroll, pinch }

/// What a pointer does at its target.
sealed class Gesture {
  const Gesture();

  factory Gesture.fromJson(JsonObject json) => json.strictly(
    (r) => switch (r.oneOf('kind', _GestureKind.values, (k) => k.name)) {
      _GestureKind.tap => const Tap(),
      _GestureKind.doubleTap => const DoubleTap(),
      _GestureKind.longPress => LongPress(duration: _duration(r)),
      _GestureKind.drag => DragBy(
        r.decoded('by', LogicalOffset.fromJson),
        duration: _duration(r),
      ),
      _GestureKind.hover => const Hover(),
      _GestureKind.scroll => ScrollBy(
        r.decoded('by', LogicalOffset.fromJson),
        duration: _duration(r),
      ),
      _GestureKind.pinch => Pinch(
        r.number('scale').toDouble(),
        duration: _duration(r),
      ),
    },
  );

  _GestureKind get _kind;

  JsonObject toJson() => JsonObject.merge([
    JsonObject.of({'kind': _kind.name}),
    _fields(),
  ]);

  JsonObject _fields() => JsonObject.empty;
}

Duration? _duration(RecordingJsonReader r) =>
    switch (r.integerOrNull('durationMs')) {
      final int ms => Duration(milliseconds: ms),
      null => null,
    };

JsonObject _durationField(Duration? duration) =>
    JsonObject.of({'durationMs': ?duration?.inMilliseconds});

final class Tap extends Gesture {
  const Tap();

  @override
  _GestureKind get _kind => _GestureKind.tap;
}

final class DoubleTap extends Gesture {
  const DoubleTap();

  @override
  _GestureKind get _kind => _GestureKind.doubleTap;
}

/// Press and hold, for [duration] or long enough to count as a long press.
final class LongPress extends Gesture {
  const LongPress({this.duration});

  final Duration? duration;

  @override
  _GestureKind get _kind => _GestureKind.longPress;

  @override
  JsonObject _fields() => _durationField(duration);
}

/// Press at the target, move [by], release. With a trackpad it is a
/// two-finger pan instead, with nothing pressed.
final class DragBy extends Gesture {
  const DragBy(this.by, {this.duration});

  final LogicalOffset by;
  final Duration? duration;

  @override
  _GestureKind get _kind => _GestureKind.drag;

  @override
  JsonObject _fields() => JsonObject.merge([
    JsonObject.of({'by': by.toJson()}),
    _durationField(duration),
  ]);
}

/// Move a mouse onto the target without pressing.
final class Hover extends Gesture {
  const Hover();

  @override
  _GestureKind get _kind => _GestureKind.hover;
}

/// Scroll the content under the target [by] a distance: positive dy shows
/// what is further down. A mouse sends wheel events, a trackpad a pan, and
/// touch drags the other way.
final class ScrollBy extends Gesture {
  const ScrollBy(this.by, {this.duration});

  final LogicalOffset by;
  final Duration? duration;

  @override
  _GestureKind get _kind => _GestureKind.scroll;

  @override
  JsonObject _fields() => JsonObject.merge([
    JsonObject.of({'by': by.toJson()}),
    _durationField(duration),
  ]);
}

/// Zoom by [scale] around the target: above 1 zooms in. A trackpad sends a
/// pan-zoom; touch moves two fingers apart or together.
final class Pinch extends Gesture {
  const Pinch(this.scale, {this.duration});

  final double scale;
  final Duration? duration;

  @override
  _GestureKind get _kind => _GestureKind.pinch;

  @override
  JsonObject _fields() => JsonObject.merge([
    JsonObject.of({'scale': scale}),
    _durationField(duration),
  ]);
}

/// The semantics actions a client may perform on a node.
enum DrivingAction {
  tap,
  longPress,
  scrollUp,
  scrollDown,
  scrollLeft,
  scrollRight,
  increase,
  decrease,
  showOnScreen,
  focus,
  dismiss,
  copy,
  cut,
  paste,
  expand,
  collapse,
}

/// A semantics [action] performed on node [ref], as a screen reader would.
final class ActionRequest extends DrivingRequest {
  const ActionRequest(this.ref, this.action);

  final SemanticsRef ref;
  final DrivingAction action;

  @override
  RequestKind get kind => RequestKind.action;

  @override
  JsonObject _fields() =>
      JsonObject.of({'ref': ref.text, 'action': action.name});
}

/// [text] typed into the focused text field, or into [into] after tapping it
/// to focus. [replace] selects everything first; [submit] then sends the
/// field's action, as Enter on a keyboard would.
final class TypeRequest extends DrivingRequest {
  const TypeRequest(
    this.text, {
    this.into,
    this.replace = false,
    this.submit = false,
  });

  final String text;
  final Target? into;
  final bool replace;
  final bool submit;

  @override
  RequestKind get kind => RequestKind.type;

  @override
  JsonObject _fields() => JsonObject.of({
    'text': text,
    'into': ?into?.toJson(),
    if (replace) 'replace': true,
    if (submit) 'submit': true,
  });
}

/// A key [combo] pressed and released, as a hardware keyboard sends it.
final class PressRequest extends DrivingRequest {
  const PressRequest(this.combo);

  final KeyCombo combo;

  @override
  RequestKind get kind => RequestKind.press;

  @override
  JsonObject _fields() => JsonObject.of({'combo': combo.toString()});
}

/// A PNG of [area], at [scale] image pixels per logical pixel.
final class ScreenshotRequest extends DrivingRequest {
  const ScreenshotRequest({this.area = const WholeWindow(), this.scale = 1});

  final ScreenshotArea area;
  final double scale;

  @override
  RequestKind get kind => RequestKind.screenshot;

  @override
  JsonObject _fields() => JsonObject.of({
    if (area is! WholeWindow) 'area': area.toJson(),
    if (scale != 1) 'scale': scale,
  });
}

/// The part of the window a screenshot shows.
sealed class ScreenshotArea {
  const ScreenshotArea();

  factory ScreenshotArea.fromJson(JsonObject json) => json.strictly(
    (r) => switch ((r.stringOrNull('ref'), r.objectOrNull('rect'))) {
      (final String _, final JsonObject _) => throw JsonFieldException.at(
        r.path.named('rect'),
        const WantedPhrase('absent when `ref` is given'),
      ),
      (final String _, null) => AreaOfElement(
        r.parsed('ref', ElementRef.parse, const WantedPhrase('a ref like s12')),
      ),
      (null, final JsonObject _) => AreaOfRect(
        r.decoded('rect', LogicalRect.fromJson),
      ),
      (null, null) => const WholeWindow(),
    },
  );

  JsonObject toJson();
}

final class WholeWindow extends ScreenshotArea {
  const WholeWindow();

  @override
  JsonObject toJson() => JsonObject.empty;
}

final class AreaOfElement extends ScreenshotArea {
  const AreaOfElement(this.ref);

  final ElementRef ref;

  @override
  JsonObject toJson() => JsonObject.of({'ref': ref.text});
}

final class AreaOfRect extends ScreenshotArea {
  const AreaOfRect(this.rect);

  final LogicalRect rect;

  @override
  JsonObject toJson() => JsonObject.of({'rect': rect.toJson()});
}

/// Wait [until] a condition holds, failing after [timeout].
final class WaitRequest extends DrivingRequest {
  const WaitRequest(this.until, {this.timeout = const Duration(seconds: 5)});

  final WaitCondition until;
  final Duration timeout;

  @override
  RequestKind get kind => RequestKind.wait;

  @override
  JsonObject _fields() => JsonObject.of({
    'until': until.toJson(),
    'timeoutMs': timeout.inMilliseconds,
  });
}

enum _WaitKind { idle, textAppears, textGone, refGone }

/// What a [WaitRequest] waits for.
sealed class WaitCondition {
  const WaitCondition();

  factory WaitCondition.fromJson(JsonObject json) => json.strictly(
    (r) => switch (r.oneOf('kind', _WaitKind.values, (k) => k.name)) {
      _WaitKind.idle => const Idle(),
      _WaitKind.textAppears => TextAppears(r.string('text')),
      _WaitKind.textGone => TextGone(r.string('text')),
      _WaitKind.refGone => RefGone(
        r.parsed('ref', ElementRef.parse, const WantedPhrase('a ref like s12')),
      ),
    },
  );

  _WaitKind get _kind;

  JsonObject toJson() => JsonObject.merge([
    JsonObject.of({'kind': _kind.name}),
    _fields(),
  ]);

  JsonObject _fields() => JsonObject.empty;
}

/// No frame scheduled or in progress, and no transient callbacks waiting:
/// animations have finished. Not "the app is ready": work that schedules no
/// frame, such as reading a file, can still be under way.
final class Idle extends WaitCondition {
  const Idle();

  @override
  _WaitKind get _kind => _WaitKind.idle;
}

/// [text] shows on screen, in a semantics node a snapshot would list or in a
/// text widget not clipped out of view.
final class TextAppears extends WaitCondition {
  const TextAppears(this.text);

  final String text;

  @override
  _WaitKind get _kind => _WaitKind.textAppears;

  @override
  JsonObject _fields() => JsonObject.of({'text': text});
}

/// [text] shows nowhere on screen, in the sense of [TextAppears].
final class TextGone extends WaitCondition {
  const TextGone(this.text);

  final String text;

  @override
  _WaitKind get _kind => _WaitKind.textGone;

  @override
  JsonObject _fields() => JsonObject.of({'text': text});
}

/// The element [ref] names is no longer on screen.
final class RefGone extends WaitCondition {
  const RefGone(this.ref);

  final ElementRef ref;

  @override
  _WaitKind get _kind => _WaitKind.refGone;

  @override
  JsonObject _fields() => JsonObject.of({'ref': ref.text});
}

/// Widgets found [by] a property, with their rects. Reaches what semantics
/// can't: text a CustomPaint draws has no node, but its widget has a rect.
final class FindRequest extends DrivingRequest {
  const FindRequest(this.by);

  final FindBy by;

  @override
  RequestKind get kind => RequestKind.find;

  @override
  JsonObject _fields() => JsonObject.of({'by': by.toJson()});
}

enum _FindKind { text, type, key }

/// The property a [FindRequest] matches widgets on.
sealed class FindBy {
  const FindBy();

  factory FindBy.fromJson(JsonObject json) => json.strictly(
    (r) => switch (r.oneOf('kind', _FindKind.values, (k) => k.name)) {
      _FindKind.text => ByText(
        r.string('text'),
        exact: r.booleanOrNull('exact') ?? false,
      ),
      _FindKind.type => ByType(r.string('type')),
      _FindKind.key => ByKey(r.string('key')),
    },
  );

  _FindKind get _kind;

  JsonObject toJson() => JsonObject.merge([
    JsonObject.of({'kind': _kind.name}),
    _fields(),
  ]);

  JsonObject _fields();
}

/// Text, RichText and EditableText widgets whose text contains [text], or
/// equals it when [exact].
final class ByText extends FindBy {
  const ByText(this.text, {this.exact = false});

  final String text;
  final bool exact;

  @override
  _FindKind get _kind => _FindKind.text;

  @override
  JsonObject _fields() =>
      JsonObject.of({'text': text, if (exact) 'exact': true});
}

/// Widgets whose runtime type's name is [type], such as `CustomPaint` or
/// `MyCanvas`, so it finds a class whichever package declares it.
final class ByType extends FindBy {
  const ByType(this.type);

  final String type;

  @override
  _FindKind get _kind => _FindKind.type;

  @override
  JsonObject _fields() => JsonObject.of({'type': type});
}

/// Widgets whose key's value prints as [key]: a `ValueKey('save')` matches
/// `save`.
final class ByKey extends FindBy {
  const ByKey(this.key);

  final String key;

  @override
  _FindKind get _kind => _FindKind.key;

  @override
  JsonObject _fields() => JsonObject.of({'key': key});
}
