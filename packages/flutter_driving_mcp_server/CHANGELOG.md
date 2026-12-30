## 0.2.5

- A tap or long press on something with no text and nothing inside it (an icon drawn on a canvas), or on a widget `find` named, that leaves the semantics tree unchanged now says whether what is drawn in its box changed. The answer is text, so a client that can't show images gets it too. The mouse is moved onto the element before the first picture, so a hover highlight doesn't count as a change. Other actions take no extra picture and answer as before.

## 0.2.4

- What change reports mean, and that the report after the last action already shows the end state so no final snapshot is needed, is said in the `snapshot` tool's description instead of the server instructions. A client may drop the instructions but always shows a tool's description. With `--no-report-changes` the description leaves it out.

## 0.2.3

- An action that changes no node answers that the semantics tree has not changed, instead of that nothing on screen changed, which was false when the change was only painted (an icon drawn on a canvas). It says a screenshot shows such a change, if one was expected.
- The instructions say the change report after the last action already shows the end state, so no final snapshot is needed to confirm it unless the app was still animating, and that painted-only changes show only in a screenshot.

## 0.2.2

- Moves to checked_json ^0.7.6 and flutter_driving_api ^0.3.0.
- An unknown `action` is refused as not an action the snapshot lists on that node, instead of listing every action; the tool's schema still lists them.

## 0.2.1

- `screenshot` waits up to a second for running animations to finish too, as `snapshot` does, so one taken just after opening a menu no longer catches it half faded in.

## 0.2.0

- Once the model has taken a snapshot, tap, hover, drag, scroll, pinch, action, type and press answer with what changed on screen since the last tree it saw, or the whole tree when that is shorter. `--no-report-changes` turns it off.
- `snapshot`, and the snapshot behind each change report, waits up to a second for running animations to finish first. A menu fading in has no semantics until it is drawn, so a snapshot one frame after opening it showed only the menu's dismiss barrier.
- The version the server reports to clients is its own again; it said 0.1.0 in 0.1.1.

## 0.1.1

- Moves to checked_json ^0.6.0 and flutter_driving_api ^0.2.0.
- `find` given none of text, type or key now says so of its arguments, instead of blaming `text`.
- The README installs from pub.dev.

## 0.1.0

- First release.
