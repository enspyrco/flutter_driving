# flutter_driving_extension

The in-app half of [flutter_driving](https://github.com/enspyrco/flutter_driving).
Until it is on pub.dev, depend on it from git. Add an override for
`flutter_driving_api`, which it names by version and pub would otherwise
look for on pub.dev:

```yaml
dev_dependencies:
  flutter_driving_extension:
    git:
      url: https://github.com/enspyrco/flutter_driving
      path: packages/flutter_driving_extension

dependency_overrides:
  flutter_driving_api:
    git:
      url: https://github.com/enspyrco/flutter_driving
      path: packages/flutter_driving_api
```

Call `enableFlutterDriving()` at the top of a driven entry point, before
`runApp`:

```dart
import 'package:flutter_driving_extension/flutter_driving_extension.dart';
import 'package:my_app/main.dart' as app;

void main() {
  enableFlutterDriving();
  app.main();
}
```

It registers one VM service method per request kind
(`ext.flutter_driving.snapshot`, `.pointer`, `.action`, `.type`, `.press`,
`.screenshot`, `.wait`, `.find`). Each takes one JSON request in its
`request` parameter and answers with one JSON reply; the types are in
`flutter_driving_api`. Requests run one at a time.

- **snapshot** reads the semantics tree, which it switches on. Each node
  comes with its window rect in logical pixels. Hidden nodes, such as rows a
  list keeps built outside its viewport, are left out.
- **pointer** sends events through `GestureBinding.handlePointerEvent`.
  Timestamps come from a real clock, and moves arrive at about 60 Hz in real
  time, so velocity tracking, flings, double taps and long presses behave
  as they do for a person. A mouse is added and hovers before it presses;
  a trackpad sends pan-zoom events; a wheel sends scroll events.
- **press** sends synthesized `KeyData` through
  `PlatformDispatcher.onKeyData`, the engine's own door. It reaches
  `HardwareKeyboard`, `Shortcuts` and `Focus.onKeyEvent`.
- **type** edits the focused `EditableText` as the keyboard would.
- **screenshot** renders the root layer from the last frame. It needs a
  debug build.

`enableFlutterDriving` also prints the line
`flutter_driving-vm-service: <address>`, so a launcher that started the
app without `flutter run` can find it. It also starts a `FramePump`, which
draws the frames macOS stops asking for while the window is covered or
hidden.

[`example/`](example) is an app with one of each thing worth driving. The
MCP server's end-to-end test drives it.
