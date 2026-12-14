import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:resonance/core/widgets/cyber.dart';
import 'package:resonance/features/player/art_gestures.dart';

void main() {
  testWidgets('closeScreen leaves the screen even while a toast is up', (tester) async {
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => Get.to(() => Scaffold(
                  body: Builder(
                    builder: (inner) => TextButton(
                        onPressed: () => closeScreen(inner),
                        child: const Text('close')),
                  ),
                )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    Get.snackbar('QUEUED', 'song', duration: const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('close'));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('open'), findsOneWidget);
    expect(find.text('close'), findsNothing);
  });

  test('swipe down needs a real drag, not a tiny flick', () {
    expect(shouldCloseOnSwipe(distance: 20, velocity: 900), isFalse);
    expect(shouldCloseOnSwipe(distance: 70, velocity: 600), isTrue);
    expect(shouldCloseOnSwipe(distance: 140, velocity: 50), isTrue);
    expect(shouldCloseOnSwipe(distance: -100, velocity: -900), isFalse);
  });
}
