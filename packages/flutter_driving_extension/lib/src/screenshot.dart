import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

/// A PNG of [area] of the last frame drawn, at [scale] image pixels per
/// logical pixel. Needs a debug build, the only kind whose root layer the
/// framework lets code outside it read.
Future<DrivingReply> screenshot(Rect area, double scale) async {
  final view = WidgetsBinding.instance.renderViews.first;
  final layer = view.debugLayer;
  if (layer is! OffsetLayer) {
    return const Failed(
      'screenshots need a debug build: the root layer is not readable here',
    );
  }
  final windowSize = view.size;
  final bounds = area.intersect(Offset.zero & windowSize);
  if (bounds.isEmpty) return Failed('$area is outside the window');
  // The root layer scales logical pixels to physical ones itself, so the
  // bounds it is cut to are physical, and the ratio undoes its scale.
  final devicePixelRatio = view.flutterView.devicePixelRatio;
  final image = await layer.toImage(
    Rect.fromLTRB(
      bounds.left * devicePixelRatio,
      bounds.top * devicePixelRatio,
      bounds.right * devicePixelRatio,
      bounds.bottom * devicePixelRatio,
    ),
    pixelRatio: scale / devicePixelRatio,
  );
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return const Failed('the frame could not be encoded');
    return ImageReply(
      pngBase64: base64Encode(bytes.buffer.asUint8List()),
      width: image.width,
      height: image.height,
    );
  } finally {
    image.dispose();
  }
}
