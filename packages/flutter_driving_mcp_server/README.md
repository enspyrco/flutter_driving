# flutter_driving_mcp_server

An MCP server that drives one Flutter app at a time through
[flutter_driving_extension](https://pub.dev/packages/flutter_driving_extension).
It keeps a single VM service connection open, so each tool call costs one
round trip.

```sh
dart pub global activate flutter_driving_mcp_server
claude mcp add -s user flutter_driving -- flutter_driving_mcp_server
```

| Tool | Does |
| --- | --- |
| `launch` | macOS: `flutter build macos --debug`, then `open -g`. The app starts behind the app in front, or hidden. Other devices: `flutter run --machine`. |
| `attach` | Connects to a running app by its VM service address. |
| `snapshot` | The semantics tree, one line per node: `s27 button tooltip "Loupe" [tap focus] (760,8 40x40)`. Taken once animations finish (up to 1 s), since a node fading in has no semantics yet. |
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

## What changed, instead of another snapshot

Once the model has taken a snapshot, `tap`, `hover`, `drag`, `scroll`,
`pinch`, `action`, `type` and `press` answer with what changed in the
semantics tree since the last tree it saw, so it needn't snapshot again to
see what its action did:

```
tapped at (780,28)
changed since your last snapshot:
~ s4 scrollable "Loupe taps: 1" [focus] (0,0 800x600)
```

`- s7 "Go"` is a node gone, `+ s23 button "Go" [tap] (368,93 64x48)` one
new, `~` one whose text, role, actions, states or size changed, and
`moved (0,-112): s11-s14` nodes that only moved. Nodes are matched by ref,
which a node keeps until the framework rebuilds it; a rebuilt one shows as
gone and new. When the changes would be longer than the whole tree, the
answer is the whole tree instead.

The report is read once animations finish, so the answer to the last action
already shows the end state. It covers the semantics tree only: a change
that is only painted, such as an icon drawn on a canvas toggling, has no
node. For a tap on something with no text and nothing inside it, or on a
widget `find` named, the server compares the element's pixels from just
before and after, and says in text whether they differ:

```
tapped at (26,26)
the semantics tree has not changed since your last snapshot, but what is drawn in s7's box is different from just before this action
```

Any other action whose only effect is painted answers that the tree has not
changed and says a screenshot shows such a change.

`flutter_driving_mcp_server --no-report-changes` answers with the action's
result alone.

## Two macOS findings shape `launch`

- `open -j` never starts a Flutter app's engine. So a hidden launch starts
  behind the app in front, then hides the app by its pid.
- `flutter attach --debug-url` waits forever when given the `ws://…/ws`
  form of an address. It is always passed the `http://…/` form.
