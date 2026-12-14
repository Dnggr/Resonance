import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/widgets/cyber.dart';

void main() {
  Future<List<String>> swipe(WidgetTester tester, Offset by) async {
    final log = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          SwipeActions(
            id: 'row',
            onRight: () => log.add('right'),
            onLeft: () => log.add('left'),
            child: const SizedBox(height: 64, child: Text('song')),
          ),
        ]),
      ),
    ));
    await tester.drag(find.text('song'), by);
    await tester.pumpAndSettle();
    return log;
  }

  testWidgets('swiping right runs the right action and keeps the row', (tester) async {
    expect(await swipe(tester, const Offset(500, 0)), ['right']);
    expect(find.text('song'), findsOneWidget);
  });

  testWidgets('swiping left runs the left action and keeps the row', (tester) async {
    expect(await swipe(tester, const Offset(-500, 0)), ['left']);
    expect(find.text('song'), findsOneWidget);
  });

  testWidgets('a short nudge does nothing', (tester) async {
    expect(await swipe(tester, const Offset(40, 0)), isEmpty);
  });

  testWidgets('scrolling vertically does nothing', (tester) async {
    expect(await swipe(tester, const Offset(0, -300)), isEmpty);
  });
}
