import 'package:flutter/services.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';
import 'package:flutter_driving_extension/src/keyboard.dart';
import 'package:flutter_driving_extension/src/pointer_injector.dart';
import 'package:flutter_driving_extension/src/semantics_snapshot.dart';
import 'package:flutter_driving_extension/src/widget_finder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;
  int longPresses = 0;
  int shortcuts = 0;
  double dragged = 0;
  final controller = TextEditingController(text: 'abc');

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            setState(() => shortcuts++),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              IconButton(
                tooltip: 'Loupe',
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => taps++),
              ),
              GestureDetector(
                onLongPress: () => setState(() => longPresses++),
                onHorizontalDragUpdate: (d) =>
                    setState(() => dragged += d.delta.dx),
                child: Container(
                  key: const ValueKey('pad'),
                  width: 300,
                  height: 100,
                  color: Colors.blue,
                ),
              ),
              Text('taps $taps'),
              SizedBox(width: 300, child: TextField(controller: controller)),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  late PointerInjector pointer;
  var clock = Duration.zero;

  Future<void> pumpFor(WidgetTester tester, Duration d) async {
    clock += d;
    await tester.pump(d);
  }

  _CounterState state(WidgetTester tester) =>
      tester.state<_CounterState>(find.byType(_Counter));

  setUp(() => clock = Duration.zero);

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(const _Counter());
    pointer = PointerInjector(
      now: () => clock,
      delay: (d) => pumpFor(tester, d),
    );
  }

  testWidgets('a snapshot names an icon button by its tooltip', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    final text = SemanticsReader().snapshot().toText();
    expect(text, contains('button tooltip "Loupe" [tap'));
    expect(text, contains('"taps 0"'));
    expect(text, contains('textField'));
    handle.dispose();
  });

  testWidgets('a tap at a semantics ref presses the button', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    final reader = SemanticsReader();
    final loupe = reader.snapshot().nodes.firstWhere(
      (n) => n.tooltip == 'Loupe',
    );
    final found = reader.lookUp(loupe.ref)!;
    for (final device in [PointerDevice.mouse, PointerDevice.touch]) {
      await pointer.perform(const Tap(), found.rect.center, device, null);
    }
    await tester.pump();
    expect(state(tester).taps, 2);
    expect(reader.showsText('taps 2'), isTrue);
    handle.dispose();
  });

  testWidgets('a long press holds long enough to count', (tester) async {
    await start(tester);
    final pad = tester.getCenter(find.byKey(const ValueKey('pad')));
    await pointer.perform(const LongPress(), pad, PointerDevice.touch, null);
    expect(state(tester).longPresses, 1);
  });

  testWidgets('a drag moves by its offset with mouse and touch', (
    tester,
  ) async {
    await start(tester);
    final pad = tester.getCenter(find.byKey(const ValueKey('pad')));
    for (final device in [PointerDevice.mouse, PointerDevice.touch]) {
      await pointer.perform(
        const DragBy(LogicalOffset(-100, 0)),
        pad,
        device,
        null,
      );
    }
    // Each drag gives up its first slop's worth to recognising the drag.
    expect(state(tester).dragged, lessThan(-120));
  });

  testWidgets('find by key and text gives rects and refs', (tester) async {
    await start(tester);
    final finder = WidgetFinder();
    final byKey = finder.find(const ByKey('pad'));
    expect(byKey.widgets.single.type, 'Container');
    expect(byKey.widgets.single.rect!.width, 300);
    final byText = finder.find(const ByText('taps'));
    expect(byText.widgets, hasLength(1), reason: byText.toText());
    expect(finder.lookUp(WidgetRef.index(0)), isNotNull);
    expect(finder.lookUp(WidgetRef.index(1)), isNull);
  });

  testWidgets('a key combo reaches Shortcuts through the engine door', (
    tester,
  ) async {
    await start(tester);
    final keyboard = Keyboard(
      now: () => clock,
      delay: (d) => pumpFor(tester, d),
    );
    await keyboard.press(KeyCombo.parse('meta+k')!);
    await tester.pump();
    expect(state(tester).shortcuts, 1);
    expect(HardwareKeyboard.instance.logicalKeysPressed, isEmpty);
  });

  testWidgets('a row built outside the viewport does not count as shown', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            itemCount: 100,
            itemExtent: 50,
            itemBuilder: (_, i) => Text('Row $i'),
          ),
        ),
      ),
    );
    // 600 px of viewport shows rows 0-11; the scroll cache builds more.
    expect(find.text('Row 13', skipOffstage: false), findsOneWidget);
    final finder = WidgetFinder();
    final reader = SemanticsReader();
    expect(finder.showsText('Row 5'), isTrue);
    expect(reader.showsText('Row 5'), isTrue);
    expect(finder.showsText('Row 13'), isFalse);
    expect(reader.showsText('Row 13'), isFalse);
    final found = finder.find(const ByText('Row 13', exact: true));
    expect(found.widgets.single.rect, isNull, reason: found.toText());
    handle.dispose();
  });

  testWidgets('typing goes into the focused field', (tester) async {
    await start(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final typer = TextTyper();
    final field = typer.focusedField()!;
    typer.type(field, 'xyz', replace: true, submit: false);
    expect(state(tester).controller.text, 'xyz');
    typer.type(field, '!', replace: false, submit: false);
    expect(state(tester).controller.text, 'xyz!');
  });
}
