import 'dart:async';
import 'dart:io';

/// Runs a process to completion, as [Process.run] does.
typedef RunProcess = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

Future<ProcessResult> runProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) => Process.run(executable, arguments, workingDirectory: workingDirectory);

/// Builds a macOS app and starts it without taking focus.
///
/// `flutter run` always brings a macOS app to the front: once attached it
/// runs `open` on the bundle, with no flag to stop it. So this builds with
/// `flutter build macos` and starts the bundle behind the frontmost app with
/// `open -g`, sending the app's output to a file, and reads the VM service
/// address the app prints there (see the extension's `vmServiceMarker`).
///
/// `open -j`, which launches hidden, never starts a Flutter app's engine,
/// so [hide] hides it once it is running instead.
class MacosLauncher {
  MacosLauncher({this._run = runProcess, this._delay = _realDelay});

  final RunProcess _run;
  final Future<void> Function(Duration) _delay;

  static Future<void> _realDelay(Duration d) => Future<void>.delayed(d);

  /// The marker line the extension prints its address after.
  static final _marker = RegExp(r'flutter_driving-vm-service: (\S+)');

  /// Builds [target] in [projectDirectory] (unless [build] is false) and
  /// starts it. Returns its VM service address and the file its output goes
  /// to.
  Future<({Uri uri, File output, String bundle})> launch({
    required Directory projectDirectory,
    required String target,
    bool build = true,
    Map<String, String> environment = const {},
    List<String> buildArguments = const [],
  }) async {
    if (build) {
      final result = await _run('flutter', [
        'build',
        'macos',
        '--debug',
        '-t',
        target,
        ...buildArguments,
      ], workingDirectory: projectDirectory.path);
      if (result.exitCode != 0) {
        throw LaunchFailure(
          'flutter build macos failed:\n'
          '${_lastLines('${result.stdout}\n${result.stderr}', 40)}',
        );
      }
    }
    final bundle = _bundleIn(projectDirectory);
    final toolDirectory = Directory(
      '${projectDirectory.path}/.dart_tool/flutter_driving',
    )..createSync(recursive: true);
    final output = File('${toolDirectory.path}/app_output.log')
      ..writeAsStringSync('');
    final open = await _run('open', [
      '-n',
      '-g',
      '--stdout',
      output.path,
      '--stderr',
      output.path,
      for (final MapEntry(:key, :value) in environment.entries) ...[
        '--env',
        '$key=$value',
      ],
      bundle.path,
    ]);
    if (open.exitCode != 0) {
      throw LaunchFailure('open failed: ${open.stderr}');
    }
    for (var attempt = 0; attempt < 600; attempt++) {
      final text = output.existsSync() ? output.readAsStringSync() : '';
      if (_marker.firstMatch(text) case final match?) {
        return (
          uri: Uri.parse(match.group(1)!),
          output: output,
          bundle: bundle.path,
        );
      }
      await _delay(const Duration(milliseconds: 100));
    }
    throw LaunchFailure(
      'the app did not print its VM service address within 60 s. Does its '
      'entry point call enableFlutterDriving()? Its output so far, from '
      '${output.path}:\n${_lastLines(output.readAsStringSync(), 30)}',
    );
  }

  /// Hides the app with process id [pid], as cmd+H would, without bringing
  /// anything forward.
  Future<void> hide(int pid) async {
    final result = await _run('osascript', [
      '-e',
      'tell application "System Events" to set visible of '
          '(first process whose unix id is $pid) to false',
    ]);
    if (result.exitCode != 0) {
      throw LaunchFailure('could not hide the app: ${result.stderr}');
    }
  }

  Directory _bundleIn(Directory project) {
    final products = Directory(
      '${project.path}/build/macos/Build/Products/Debug',
    );
    final apps = products.existsSync()
        ? [
            for (final entity in products.listSync())
              if (entity is Directory && entity.path.endsWith('.app')) entity,
          ]
        : const <Directory>[];
    if (apps.length != 1) {
      throw LaunchFailure(
        'expected one .app in ${products.path}, found ${apps.length}',
      );
    }
    return apps.single;
  }

  static String _lastLines(String text, int count) {
    final lines = text.trimRight().split('\n');
    return lines
        .skip(lines.length > count ? lines.length - count : 0)
        .join('\n');
  }
}

/// A launch that did not get as far as a running app.
class LaunchFailure implements Exception {
  LaunchFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
