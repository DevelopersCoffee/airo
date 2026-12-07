import 'package:core_ui/core_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Logo loads on constrained TVs are capped so a channel grid cannot start
/// dozens of fetches and decodes at once (#2158).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AiroNetworkImageLoadLimiter', () {
    test('grants up to the cap and queues the rest in order', () async {
      final limiter = AiroNetworkImageLoadLimiter(maxConcurrent: 2);
      final granted = <int>[];
      final tickets = [
        for (var i = 0; i < 4; i++)
          limiter.acquire()..granted.then((_) => granted.add(i)),
      ];
      await pumpEventQueue();

      expect(granted, [0, 1]);
      expect(limiter.activeCount, 2);
      expect(limiter.queuedCount, 2);

      tickets[0].release();
      await pumpEventQueue();
      expect(granted, [0, 1, 2]);

      tickets[1].release();
      await pumpEventQueue();
      expect(granted, [0, 1, 2, 3]);
      expect(limiter.queuedCount, 0);
    });

    test('a cancelled queued load never takes a slot', () async {
      final limiter = AiroNetworkImageLoadLimiter(maxConcurrent: 1);
      final first = limiter.acquire();
      var secondGranted = false;
      final second = limiter.acquire()
        ..granted.then((_) => secondGranted = true);
      var thirdGranted = false;
      limiter.acquire().granted.then((_) => thirdGranted = true);

      second.cancel();
      first.release();
      await pumpEventQueue();

      expect(secondGranted, isFalse);
      expect(thirdGranted, isTrue);
      expect(limiter.activeCount, 1);
    });

    test('releasing twice frees only one slot', () async {
      final limiter = AiroNetworkImageLoadLimiter(maxConcurrent: 1);
      final first = limiter.acquire();
      limiter.acquire();
      limiter.acquire();
      await pumpEventQueue();

      first
        ..release()
        ..release()
        ..cancel();
      await pumpEventQueue();

      expect(limiter.activeCount, 1);
      expect(limiter.queuedCount, 1);
    });

    test('no cap grants everything', () async {
      final limiter = AiroNetworkImageLoadLimiter();
      for (var i = 0; i < 50; i++) {
        limiter.acquire();
      }
      expect(limiter.activeCount, 50);
      expect(limiter.queuedCount, 0);
    });

    test('raising the cap drains the queue', () async {
      final limiter = AiroNetworkImageLoadLimiter(maxConcurrent: 1);
      for (var i = 0; i < 3; i++) {
        limiter.acquire();
      }
      expect(limiter.queuedCount, 2);

      limiter.maxConcurrent = null;
      expect(limiter.activeCount, 3);
      expect(limiter.queuedCount, 0);
    });

    test('rejects a cap below one', () {
      expect(
        () => AiroNetworkImageLoadLimiter(maxConcurrent: 0),
        throwsArgumentError,
      );
    });
  });

  group('AiroNetworkImage with a load cap', () {
    tearDown(() => AiroNetworkImageLoadLimiter.instance.maxConcurrent = null);

    testWidgets('uncapped keeps the plain NetworkImage path', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: AiroNetworkImage(
            url: 'https://example.com/a.png',
            width: 20,
            height: 20,
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as ResizeImage).imageProvider, isA<NetworkImage>());
    });

    testWidgets('Android TV budget routes logos through the limiter', (
      tester,
    ) async {
      AiroImageCacheBudget.configureAndroidTv();
      addTearDown(() {
        PaintingBinding.instance.imageCache
          ..maximumSize = 1000
          ..maximumSizeBytes = 100 << 20;
      });
      expect(
        AiroNetworkImageLoadLimiter.instance.maxConcurrent,
        AiroImageCacheBudget.androidTvMaxConcurrentLoads,
      );

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: AiroNetworkImage(
            url: 'https://example.com/a.png',
            width: 20,
            height: 20,
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      final provider =
          (image.image as ResizeImage).imageProvider
              as AiroThrottledNetworkImage;
      expect(provider.url, 'https://example.com/a.png');
      expect(provider.limiter, same(AiroNetworkImageLoadLimiter.instance));
    });

    testWidgets('a failed load gives its slot back and reaches errorBuilder', (
      tester,
    ) async {
      final limiter = AiroNetworkImageLoadLimiter.instance..maxConcurrent = 1;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (final name in ['a', 'b', 'c'])
                AiroNetworkImage(
                  url: 'https://example.com/$name.png',
                  width: 20,
                  height: 20,
                  errorBuilder: (_, _, _) =>
                      Text('failed $name', key: ValueKey('failed-$name')),
                ),
            ],
          ),
        ),
      );

      // flutter_test answers every HTTP request with 400, so each load fails
      // in turn and must hand its slot to the next one.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }

      expect(find.byKey(const ValueKey('failed-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('failed-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('failed-c')), findsOneWidget);
      expect(limiter.activeCount, 0);
      expect(limiter.queuedCount, 0);
    });
  });
}
