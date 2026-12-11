import 'dart:io';

import 'package:flutter_driving_mcp_server/src/version.dart';
import 'package:test/test.dart';

void main() {
  test('the version the server reports is the one in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: (\S+)$',
      multiLine: true,
    ).firstMatch(pubspec)?.group(1);
    expect(packageVersion, version);
  });
}
