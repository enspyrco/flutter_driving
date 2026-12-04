import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// The last [capacity] lines an app wrote, from wherever they came.
class LogBuffer {
  LogBuffer({this.capacity = 2000});

  final int capacity;
  final _lines = ListQueue<String>();

  /// Lines added since the buffer was made, including ones since dropped.
  int added = 0;

  void add(String source, String text) {
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      _lines.add('[$source] $line');
      added++;
      if (_lines.length > capacity) _lines.removeFirst();
    }
  }

  /// The last [count] lines, or those containing [filter].
  List<String> tail(int count, {String? filter}) {
    final matching = filter == null
        ? _lines.toList()
        : [
            for (final line in _lines)
              if (line.contains(filter)) line,
          ];
    return matching.length <= count
        ? matching
        : matching.sublist(matching.length - count);
  }

  void clear() => _lines.clear();

  /// Adds what is appended to [file] from now on, checking every
  /// [interval], until the returned timer is cancelled.
  Timer follow(
    File file,
    String source, {
    Duration interval = const Duration(milliseconds: 250),
  }) {
    var read = 0;
    var partial = '';
    return Timer.periodic(interval, (_) {
      if (!file.existsSync()) return;
      final length = file.lengthSync();
      if (length <= read) return;
      final handle = file.openSync();
      try {
        handle.setPositionSync(read);
        final text =
            partial +
            utf8.decode(handle.readSync(length - read), allowMalformed: true);
        read = length;
        final end = text.lastIndexOf('\n');
        partial = end == -1 ? text : text.substring(end + 1);
        if (end != -1) add(source, text.substring(0, end));
      } finally {
        handle.closeSync();
      }
    });
  }
}
