import 'package:checked_json/checked_json.dart';

/// A distance moved, in logical pixels: positive [dx] is right, positive [dy]
/// is down.
final class LogicalOffset {
  const LogicalOffset(this.dx, this.dy);

  final double dx;
  final double dy;

  static const zero = LogicalOffset(0, 0);

  factory LogicalOffset.fromJson(JsonObject json) => json.strictly(
    (r) => LogicalOffset(r.number('dx').toDouble(), r.number('dy').toDouble()),
  );

  JsonObject toJson() => JsonObject.of({'dx': dx, 'dy': dy});

  @override
  bool operator ==(Object other) =>
      other is LogicalOffset && other.dx == dx && other.dy == dy;

  @override
  int get hashCode => Object.hash(dx, dy);

  /// This offset to the tenth of a pixel its [toString] shows, so two that
  /// print the same compare equal.
  LogicalOffset get asPrinted => LogicalOffset(_toTenths(dx), _toTenths(dy));

  @override
  String toString() => '(${_short(dx)},${_short(dy)})';
}

/// A rectangle on screen in logical pixels, measured from the window's top
/// left.
final class LogicalRect {
  const LogicalRect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get centerX => left + width / 2;
  double get centerY => top + height / 2;

  factory LogicalRect.fromJson(JsonObject json) => json.strictly(
    (r) => LogicalRect(
      r.number('left').toDouble(),
      r.number('top').toDouble(),
      r.number('width').toDouble(),
      r.number('height').toDouble(),
    ),
  );

  JsonObject toJson() => JsonObject.of({
    'left': left,
    'top': top,
    'width': width,
    'height': height,
  });

  @override
  bool operator ==(Object other) =>
      other is LogicalRect &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  /// This rect to the tenth of a pixel its [toString] shows, so two that
  /// print the same compare equal.
  LogicalRect get asPrinted => LogicalRect(
    _toTenths(left),
    _toTenths(top),
    _toTenths(width),
    _toTenths(height),
  );

  /// `(x,y wxh)`, rounded to whole pixels, as a snapshot line shows it.
  @override
  String toString() =>
      '(${_short(left)},${_short(top)} ${_short(width)}x${_short(height)})';
}

/// [v] to a tenth of a pixel, without a trailing `.0`.
String _short(double v) {
  final tenths = _toTenths(v);
  return tenths == tenths.roundToDouble()
      ? tenths.round().toString()
      : tenths.toStringAsFixed(1);
}

double _toTenths(double v) => (v * 10).round() / 10;
