import 'package:flutter/services.dart';
import 'package:flutter_driving_extension/flutter_driving_extension.dart';
import 'package:material_ui/material_ui.dart';

/// An app with one of each thing worth driving: a tooltip-only icon button,
/// a menu that animates open and shut, a text field, a horizontal drag pad, a
/// long list, a key shortcut, text and a toggle a CustomPaint draws, which
/// semantics can't see, and a button that only highlights under the mouse.
void main() {
  enableFlutterDriving();
  runApp(const ExampleApp());
}

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  var _loupeTaps = 0;
  var _shortcuts = 0;
  var _dragged = 0.0;
  var _zoom = 1.0;
  var _submitted = '';
  var _chosen = 'nothing';
  var _dotFilled = false;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            setState(() => _shortcuts++),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Driving example'),
            actions: [
              IconButton(
                tooltip: 'Loupe',
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _loupeTaps++),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('more'),
                tooltip: 'More',
                onSelected: (v) => setState(() => _chosen = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'Copy', child: Text('Copy')),
                  PopupMenuItem(value: 'Delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 360,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Text('Loupe taps: $_loupeTaps'),
                      Text('Shortcuts: $_shortcuts'),
                      Text('Dragged: ${_dragged.round()}'),
                      Text('Zoom: ${_zoom.toStringAsFixed(2)}'),
                      Text('Submitted: $_submitted'),
                      Text('Chosen: $_chosen'),
                      TextField(
                        decoration: const InputDecoration(labelText: 'Name'),
                        onSubmitted: (v) => setState(() => _submitted = v),
                      ),
                      GestureDetector(
                        key: const ValueKey('pad'),
                        onHorizontalDragUpdate: (d) =>
                            setState(() => _dragged += d.delta.dx),
                        child: Container(
                          height: 60,
                          color: Colors.blue.shade100,
                          alignment: Alignment.center,
                          child: const Text('Drag pad'),
                        ),
                      ),
                      GestureDetector(
                        key: const ValueKey('zoom'),
                        onScaleUpdate: (d) => setState(() => _zoom = d.scale),
                        child: Container(
                          height: 60,
                          color: Colors.green.shade100,
                          alignment: Alignment.center,
                          child: const Text('Zoom pad'),
                        ),
                      ),
                      const SizedBox(
                        key: ValueKey('painted'),
                        width: 200,
                        height: 40,
                        child: CustomPaint(painter: _PaintedText()),
                      ),
                      GestureDetector(
                        key: const ValueKey('dot'),
                        onTap: () => setState(() => _dotFilled = !_dotFilled),
                        child: SizedBox.square(
                          dimension: 32,
                          child: CustomPaint(painter: _Dot(filled: _dotFilled)),
                        ),
                      ),
                      InkWell(
                        key: const ValueKey('dead'),
                        hoverColor: Colors.orange,
                        onTap: () {},
                        child: const SizedBox.square(dimension: 32),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  key: const ValueKey('list'),
                  itemCount: 200,
                  itemBuilder: (context, i) =>
                      ListTile(title: Text('Row $i'), onTap: () {}),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Text drawn straight onto a canvas, with no semantics node.
class _PaintedText extends CustomPainter {
  const _PaintedText();

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: const TextSpan(
        text: 'Painted words',
        style: TextStyle(color: Colors.deepPurple, fontSize: 20),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset.zero);
    painter.dispose();
  }

  @override
  bool shouldRepaint(_PaintedText oldDelegate) => false;
}

/// A circle drawn filled or as an outline: a toggle whose state is only
/// painted.
class _Dot extends CustomPainter {
  const _Dot({required this.filled});

  final bool filled;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(
    size.center(Offset.zero),
    size.shortestSide / 2 - 2,
    Paint()
      ..color = Colors.amber
      ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 2,
  );

  @override
  bool shouldRepaint(_Dot oldDelegate) => oldDelegate.filled != filled;
}
