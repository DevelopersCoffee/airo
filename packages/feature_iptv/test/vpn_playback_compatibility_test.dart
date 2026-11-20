import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_media/platform_media.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  group('VPN compatibility and error mapping (#1621)', () {
    testWidgets('isVpnActiveProvider reflects ConnectivityResult.vpn accurately', (
      tester,
    ) async {
      late bool isVpn;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectivityStreamProvider.overrideWith(
              (ref) => Stream.value([ConnectivityResult.vpn]),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              isVpn = ref.watch(isVpnActiveProvider);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(isVpn, isTrue);
    });

    testWidgets('isVpnActiveProvider returns false when only WiFi/cellular is active', (
      tester,
    ) async {
      late bool isVpn;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectivityStreamProvider.overrideWith(
              (ref) => Stream.value([ConnectivityResult.wifi]),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              isVpn = ref.watch(isVpnActiveProvider);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(isVpn, isFalse);
    });

    test('surfaces vpnConnectionBlocked when provider returns 403 behind VPN', () {
      final diagnostic = mapStreamingErrorToDiagnostic(
        'PlatformException(VideoError, 403 Forbidden)',
        isVpnActive: true,
      );

      expect(diagnostic.code, AiroPlaybackDiagnosticCode.vpnConnectionBlocked);
      expect(diagnostic.userMessage, contains('VPN'));
      expect(diagnostic.retryEligible, isTrue);
    });

    test('surfaces vpnConnectionBlocked on DNS failure behind VPN', () {
      final diagnostic = mapStreamingErrorToDiagnostic(
        'SocketException: Failed host lookup: example.stream.org',
        isVpnActive: true,
      );

      expect(diagnostic.code, AiroPlaybackDiagnosticCode.vpnConnectionBlocked);
      expect(diagnostic.userMessage, contains('VPN'));
    });

    test('surfaces vpnConnectionBlocked on TLS handshake failure behind VPN', () {
      final diagnostic = mapStreamingErrorToDiagnostic(
        'HandshakeException: TLS handshake failed',
        isVpnActive: true,
      );

      expect(diagnostic.code, AiroPlaybackDiagnosticCode.vpnConnectionBlocked);
      expect(diagnostic.userMessage, contains('VPN'));
    });

    test('surfaces vpnConnectionBlocked on timeout behind VPN', () {
      final diagnostic = mapStreamingErrorToDiagnostic(
        TimeoutException('Connection timed out'),
        isVpnActive: true,
      );

      expect(diagnostic.code, AiroPlaybackDiagnosticCode.vpnConnectionBlocked);
      expect(diagnostic.userMessage, contains('VPN'));
    });
  });
}
