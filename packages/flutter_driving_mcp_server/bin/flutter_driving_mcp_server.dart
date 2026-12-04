import 'dart:io';

import 'package:dart_mcp/stdio.dart';
import 'package:flutter_driving_mcp_server/flutter_driving_mcp_server.dart';

/// Serves the flutter_driving tools over stdin and stdout.
void main() {
  FlutterDrivingServer(stdioChannel(input: stdin, output: stdout));
}
