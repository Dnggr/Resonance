import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/widgets/cyber.dart';

void main() {
  testWidgets('tapping a CyberKey runs its action and buzzes', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    var tapped = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: CyberKey(icon: Icons.play_arrow, onTap: () => tapped++),
        ),
      ),
    ));
    await tester.tap(find.byType(CyberKey));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tapped, 1);
    expect(calls.where((c) => c.method == 'HapticFeedback.vibrate'), isNotEmpty);
  });
}
