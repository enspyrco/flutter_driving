## 0.3.0

- Moves to checked_json ^0.7.6, whose JsonObject appears in every fromJson and toJson here, so this is a breaking release. Fields now encode with their keys sorted, and a whole number such as `2.0` is held as `2`.
- A refused name in a node's roles, actions or states is described by kind (`a node role`) instead of listing every name.

## 0.2.1

- `SnapshotChanges.between(before, after)`: what differs between two snapshots, matched by ref, as nodes gone, new, changed, and moved in groups by how far.
- `SnapshotReply.shown` (the nodes `toText` prints, with their indent), `SnapshotNode.description` (its line without the rect), and `asPrinted` on `LogicalRect` and `LogicalOffset`.
- Rects print whole pixels without a trailing `.0`: `72.00000001` printed as `72.0`, and now prints as `72`.

## 0.2.0

- Moves to checked_json ^0.6.0, whose JsonObject appears in every fromJson and toJson here, so this is a breaking release.
- An unknown name in a node's roles, actions or states is refused by its place (`actions[1]`), and a screenshot area given both `ref` and `rect` is refused at `rect`.

## 0.1.0

- First release.
