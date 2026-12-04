# flutter_driving

Lets a model (or any program) drive a running Flutter app: read its
semantics tree, tap, drag, scroll, pinch, type, press keys, take
screenshots, wait, find widgets, evaluate expressions and hot reload. All
of it goes through the Dart VM service, so the app never has to be in front.
On macOS it runs while covered or hidden, and nothing takes focus from what
you're doing.

| Package | What it is |
| --- | --- |
| [`flutter_driving_extension`](packages/flutter_driving_extension) | The in-app half. One call in a driven entry point registers the `ext.flutter_driving.*` VM service methods. |
| [`flutter_driving_mcp_server`](packages/flutter_driving_mcp_server) | An MCP server that launches or attaches to the app and turns each tool call into a request. |
| [`flutter_driving_api`](packages/flutter_driving_api) | The requests and replies the two exchange, as Dart types. |

## Quick start

1. Add the extension to the app and make a driven entry point. Until the
   packages are on pub.dev, take both from git. The extension depends on
   `flutter_driving_api` by version, and pub looks for that version on
   pub.dev, so it needs an override pointing it at git too:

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

   ```dart
   // test_driver/driven_app.dart
   import 'package:flutter_driving_extension/flutter_driving_extension.dart';
   import 'package:my_app/main.dart' as app;

   void main() {
     enableFlutterDriving();
     app.main();
   }
   ```

2. Install the MCP server for every Claude Code session. Until it is on
   pub.dev, run it from a clone, where the workspace resolves its sibling
   packages. `dart pub global activate --source git` can't, for the same
   reason as above:

   ```sh
   git clone https://github.com/enspyrco/flutter_driving && (cd flutter_driving && flutter pub get)
   claude mcp add -s user flutter_driving -- dart run "$PWD/flutter_driving/packages/flutter_driving_mcp_server/bin/flutter_driving_mcp_server.dart"
   ```

3. Ask the model to `launch` with `target: test_driver/driven_app.dart`, then
   `snapshot`.

Wait for what you'll act on, right before acting on it. `idle` only means
no frame is pending, and layout keeps moving after an app looks loaded:
an image that decodes late takes its height and pushes everything below
it down. A row that was on screen a moment after the header appeared can
be off screen a few seconds later, and both answers were true when given.

## Why not flutter_driver

- Its finders are tied to Flutter's own widget classes, so a `Tooltip` from
  another package matches nothing. Here a snapshot reads the semantics
  tree, which every widget library feeds.
- Its drags are always touch, which desktop text selection claims. Here
  each gesture names its device: mouse, touch, trackpad (a real pan-zoom)
  or stylus.
- Its waits wait for frames, and a macOS window that's covered gets none,
  so they hang. Here the extension draws the frames macOS stops asking for.

## How it stays out of the way on macOS

- `flutter run` always brings a macOS app to the front, so `launch` builds
  with `flutter build macos --debug` and starts the app with `open -g`,
  behind the app in front.
- `open -j` would launch it hidden, but a Flutter app's engine never starts
  that way. So `hidden: true` starts it behind, then hides it, as cmd+H
  would.
- macOS stops sending frame ticks to a window no one can see. A synthetic
  tap would change state that is never built or drawn. When a frame has
  waited 50 ms for a tick, the extension draws it itself, with the clock
  moved on by the real time passed.
- Hot reload and `evaluate` need the flutter tool's compiler, so the first
  of either starts `flutter attach --no-dds` in the background. Attaching
  doesn't bring the app forward.

## Developing

```sh
flutter pub get                  # one workspace for all four packages
dart analyze --fatal-infos       # in each package
(cd packages/flutter_driving_api && dart test)
(cd packages/flutter_driving_extension && flutter test)
# Builds and drives the example app, hidden, over the real MCP stdio:
(cd packages/flutter_driving_mcp_server && FLUTTER_DRIVING_E2E=1 dart test -t macos-app)
```
