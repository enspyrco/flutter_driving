# flutter_driving_api

The requests and replies a [flutter_driving](https://github.com/enspyrco/flutter_driving)
client and the in-app extension exchange over the Dart VM service. It is
pure Dart.

- `DrivingRequest` is a sealed class: `SnapshotRequest`, `PointerRequest`
  (a `Gesture` at a `Target` from a `PointerDevice`), `ActionRequest`,
  `TypeRequest`, `PressRequest` (a `KeyCombo`), `ScreenshotRequest`,
  `WaitRequest` and `FindRequest`. Each is sent as one JSON object to the
  extension method its `method` names.
- `DrivingReply` is a sealed class: `Done`, `SnapshotReply`, `ImageReply`,
  `Waited`, `Found` and `Failed`.
- A `Target` is an `ElementRef` or a `LogicalPoint`. An `ElementRef` is a
  `SemanticsRef` (`s12`) or a `WidgetRef` (`w3`), each read with `parse`.

Every `fromJson` reads strictly with `checked_json`, so a field no decoder
reads is refused rather than ignored.
