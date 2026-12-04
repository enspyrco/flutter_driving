/// An MCP server that launches, attaches to and drives a Flutter app through
/// the flutter_driving extension.
library;

export 'src/app_connection.dart' show AppConnection;
export 'src/log_buffer.dart' show LogBuffer;
export 'src/macos_launcher.dart' show LaunchFailure, MacosLauncher;
export 'src/server.dart' show FlutterDrivingServer;
