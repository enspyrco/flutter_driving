import 'dart:io';

import 'package:dart_mcp/stdio.dart';
import 'package:flutter_driving_mcp_server/flutter_driving_mcp_server.dart';

const _usage = '''
Serves the flutter_driving tools over stdin and stdout.

  --no-report-changes  Answer actions without what changed on screen.''';

/// Serves the flutter_driving tools over stdin and stdout.
void main(List<String> arguments) {
  var reportChanges = true;
  for (final argument in arguments) {
    // wire-ok: a command-line flag, as the person starting the server types it
    switch (argument) {
      case '--no-report-changes':
        reportChanges = false;
      default:
        stderr.writeln('unknown argument: $argument\n\n$_usage');
        exit(64);
    }
  }
  FlutterDrivingServer(
    stdioChannel(input: stdin, output: stdout),
    reportChanges: reportChanges,
  );
}
