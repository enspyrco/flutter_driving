# flutter_driving_mcp_server

An MCP server that drives one Flutter app at a time through
[flutter_driving_extension](../flutter_driving_extension). It keeps a
single VM service connection open, so each tool call costs one round trip.

Until it is on pub.dev, run it from a clone of the repo, where the pub
workspace resolves `flutter_driving_api`. Activating it from git can't
resolve that package, which isn't on pub.dev yet:

```sh
git clone https://github.com/enspyrco/flutter_driving && (cd flutter_driving && flutter pub get)
claude mcp add -s user flutter_driving -- dart run "$PWD/flutter_driving/packages/flutter_driving_mcp_server/bin/flutter_driving_mcp_server.dart"
```

| Tool | Does |
| --- | --- |
| `launch` | macOS: `flutter build macos --debug`, then `open -g`. The app starts behind the app in front, or hidden. Other devices: `flutter run --machine`. |
| `attach` | Connects to a running app by its VM service address. |
| `snapshot` | The semantics tree, one line per node: `s27 button tooltip "Loupe" [tap focus] (760,8 40x40)`. |
| `tap`, `hover`, `drag`, `scroll`, `pinch` | Real pointer gestures at a ref (`s12`, `w3`) or a point, from a mouse, touch, trackpad or stylus. |
| `action` | A semantics action on a node, as a screen reader would perform it. |
| `type` | Text into the focused field, or into a field it taps first. |
| `press` | A key combo: `meta+f`, `ctrl+shift+z`, `escape`. |
| `screenshot` | A PNG of the window, an element or a rect, returned as image content. |
| `wait` | Until idle, until text appears or goes, or until a ref goes. Times out after 5 s by default. |
| `find` | Widgets by text, type or key, with rects and refs. Use it for CustomPaint and other things semantics can't see. |
| `hot_reload`, `hot_restart` | Through the flutter tool: a background `flutter attach --no-dds` on macOS. |
| `evaluate` | A Dart expression in the app's root library. |
| `logs` | The app's stdout and stderr, `dart:developer` logs and the flutter tool's messages. |
| `stop` | Ends an app it launched; an attached app is only disconnected. |

Two macOS findings shape `launch`:

- `open -j` never starts a Flutter app's engine. So a hidden launch starts
  behind the app in front, then hides the app by its pid.
- `flutter attach --debug-url` waits forever when given the `ws://…/ws`
  form of an address. It is always passed the `http://…/` form.
