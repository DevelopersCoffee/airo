import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: AiroTheme.byId(AppThemeId.airoTv).darkTheme,
    home: Scaffold(
      body: Center(child: SizedBox(width: 160, height: 96, child: child)),
    ),
  );

  testWidgets('uses scaleDown fit and shows initials on error', (tester) async {
    await tester.pumpWidget(
      wrap(
        const AiroChannelArtwork(
          logoUrl: 'https://example.invalid/missing.png',
          name: 'BBC One',
          initials: 'BO',
        ),
      ),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.fit, BoxFit.scaleDown);
    expect(image.filterQuality, FilterQuality.medium);

    // Force the error path.
    final errorBuilder = image.errorBuilder;
    expect(errorBuilder, isNotNull);
    final errorWidget = errorBuilder!(
      tester.element(find.byType(Image)),
      Exception('fail'),
      StackTrace.current,
    );
    await tester.pumpWidget(wrap(errorWidget));
    expect(find.text('BO'), findsOneWidget);
  });

  testWidgets('shows initials while there is no logo URL', (tester) async {
    await tester.pumpWidget(
      wrap(const AiroChannelArtwork(name: 'CNN', initials: 'CN')),
    );
    expect(find.text('CN'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}
