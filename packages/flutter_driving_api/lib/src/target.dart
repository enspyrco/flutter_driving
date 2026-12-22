import 'package:checked_json/checked_json.dart';

/// Where a gesture lands: an element a snapshot or a find named, or a point.
sealed class Target {
  const Target();

  /// `{"ref": "s12"}` or `{"x": 10, "y": 20}`.
  factory Target.fromJson(JsonObject json) => json.strictly(
    (r) =>
        r.parsedOrNull(
          'ref',
          ElementRef.parse,
          const WantedPhrase('a ref like s12'),
        ) ??
        LogicalPoint(r.number('x').toDouble(), r.number('y').toDouble()),
  );

  JsonObject toJson();
}

/// An element named in a reply, so a later request can point at it.
///
/// `s12` is semantics node 12 from a snapshot; `w3` is the fourth widget the
/// last find returned.
sealed class ElementRef extends Target {
  const ElementRef();

  /// The ref [text] names, or null when it names none.
  static ElementRef? parse(String text) {
    final match = RegExp(r'^([sw])(\d{1,9})$').firstMatch(text);
    if (match == null) return null;
    final number = int.parse(match.group(2)!);
    return switch (match.group(1)) {
      's' => SemanticsRef._(number),
      _ => WidgetRef._(number),
    };
  }

  /// The ref as text: `s12`, `w3`.
  String get text;

  @override
  JsonObject toJson() => JsonObject.of({'ref': text});

  @override
  String toString() => text;
}

/// A semantics node, by the id the framework gave it.
final class SemanticsRef extends ElementRef {
  const SemanticsRef._(this.id);

  /// The ref for the semantics node with [id], which is never negative.
  factory SemanticsRef.id(int id) {
    if (id < 0) throw ArgumentError.value(id, 'id', 'is negative');
    return SemanticsRef._(id);
  }

  static SemanticsRef? parse(String text) => switch (ElementRef.parse(text)) {
    final SemanticsRef ref => ref,
    WidgetRef() || null => null,
  };

  final int id;

  @override
  String get text => 's$id';

  @override
  bool operator ==(Object other) => other is SemanticsRef && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A widget from the last find, by its place in that find's results.
final class WidgetRef extends ElementRef {
  const WidgetRef._(this.index);

  /// The ref for result [index] of the last find, which is never negative.
  factory WidgetRef.index(int index) {
    if (index < 0) throw ArgumentError.value(index, 'index', 'is negative');
    return WidgetRef._(index);
  }

  static WidgetRef? parse(String text) => switch (ElementRef.parse(text)) {
    final WidgetRef ref => ref,
    SemanticsRef() || null => null,
  };

  final int index;

  @override
  String get text => 'w$index';

  @override
  bool operator ==(Object other) => other is WidgetRef && other.index == index;

  @override
  int get hashCode => index.hashCode;
}

/// A point in the window, in logical pixels from its top left.
final class LogicalPoint extends Target {
  const LogicalPoint(this.x, this.y);

  final double x;
  final double y;

  @override
  JsonObject toJson() => JsonObject.of({'x': x, 'y': y});

  @override
  bool operator ==(Object other) =>
      other is LogicalPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => '($x,$y)';
}
