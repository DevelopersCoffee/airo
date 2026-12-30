import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_haptics/platform_haptics.dart';
import 'package:platform_haptics/testing.dart';

void main() {
  testWidgets('choosing a strength plays one sample and nothing else', (
    tester,
  ) async {
    final fake = FakeAiroHapticPlatform();
    AiroHapticsPlatform.instance = fake;

    await tester.pumpWidget(
      const ProviderScope(
        child: AppHapticsScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: HapticStrengthSetting()),
            ),
          ),
        ),
      ),
    );
    fake.clearInvocations();
    await tester.tap(find.text('Strong'));
    await tester.pumpAndSettle();

    expect(fake.invocations.where((i) => i.feedbackType != null), hasLength(1));
    expect(fake.invocations.last.feedbackType, AiroHapticFeedbackType.confirm);
  });
}
