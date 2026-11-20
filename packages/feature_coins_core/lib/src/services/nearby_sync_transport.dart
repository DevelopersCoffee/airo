import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/nearby_sync_models.dart';
import 'nearby_sync_crypto.dart';

/// Active Nearby Sync server session bound to an ephemeral local port.
class NearbySyncServerSession {
  NearbySyncServerSession({
    required this.uri,
    required HttpServer server,
    required Timer expiryTimer,
  }) : _server = server,
       _expiryTimer = expiryTimer;

  final Uri uri;
  final HttpServer _server;
  final Timer _expiryTimer;
  bool _isClosed = false;

  bool get isClosed => _isClosed;

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _expiryTimer.cancel();
    await _server.close(force: true);
  }
}

/// Ephemeral LAN server for peer-to-peer ledger sync (ADR 0028).
class NearbySyncServer {
  NearbySyncServer({NearbySyncCrypto? crypto})
    : _crypto = crypto ?? const NearbySyncCrypto();

  final NearbySyncCrypto _crypto;

  /// Starts an ephemeral HTTP-over-LAN server serving the encrypted ledger.
  Future<NearbySyncServerSession> start({
    required NearbySyncPayload payload,
    required String pairingPin,
    Duration ttl = const Duration(minutes: 2),
    String? advertisedHost,
  }) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final host = advertisedHost ?? await _resolveLocalLanAddress();

    late final NearbySyncServerSession session;
    final expiryTimer = Timer(ttl, () async {
      await session.close();
    });

    session = NearbySyncServerSession(
      uri: Uri(
        scheme: 'http',
        host: host,
        port: server.port,
        path: '/airo-nearby-sync',
      ),
      server: server,
      expiryTimer: expiryTimer,
    );

    server.listen((HttpRequest request) async {
      if (request.method != 'GET' || request.uri.path != '/airo-nearby-sync') {
        request.response
          ..statusCode = HttpStatus.notFound
          ..close();
        return;
      }

      final pinHeader = request.headers.value('airo-nearby-pin');
      if (pinHeader == null || pinHeader.trim() != pairingPin.trim()) {
        request.response
          ..statusCode = HttpStatus.unauthorized
          ..write('Unauthorized: pairing PIN mismatch')
          ..close();
        return;
      }

      try {
        final serialized = payload.serialize();
        final envelope = _crypto.encrypt(
          plaintext: serialized,
          pairingPin: pairingPin,
        );

        final envelopeJson = envelope.serialize();
        final bytes = utf8.encode(envelopeJson);

        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..headers.contentLength = bytes.length
          ..add(bytes);

        await request.response.close();

        // Ephemeral lifecycle: teardown immediately after serving
        await session.close();
      } catch (e) {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..close();
        await session.close();
      }
    });

    return session;
  }

  Future<String> _resolveLocalLanAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }
}

/// Client for connecting to a peer's Nearby Sync endpoint.
class NearbySyncClient {
  NearbySyncClient({NearbySyncCrypto? crypto, HttpClient? httpClient})
    : _crypto = crypto ?? const NearbySyncCrypto(),
      _httpClient = httpClient;

  final NearbySyncCrypto _crypto;
  final HttpClient? _httpClient;

  /// Fetches, verifies, and decrypts a peer's ledger payload.
  Future<NearbySyncPayload> fetch({
    required Uri uri,
    required String pairingPin,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    // Zero-egress check: enforce private network restriction
    if (!_isPrivateNetworkAddress(uri.host)) {
      throw const NearbySyncSecurityException(
        'Egress violation: Nearby Sync is restricted to private LAN addresses.',
      );
    }

    final client = _httpClient ?? HttpClient()
      ..connectionTimeout = timeout;

    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('airo-nearby-pin', pairingPin.trim());

      final response = await request.close().timeout(timeout);

      if (response.statusCode == HttpStatus.unauthorized) {
        throw const NearbySyncSecurityException(
          'Pairing PIN rejected by peer device.',
        );
      }

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Nearby sync returned HTTP ${response.statusCode}');
      }

      // Stream into staging buffer
      final buffer = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        buffer.addAll(chunk);
      }

      // Discard buffer on parse or decryption failure
      final envelopeString = utf8.decode(buffer);
      final envelopeJson = jsonDecode(envelopeString) as Map<String, dynamic>;
      final envelope = EncryptedNearbyEnvelope.fromJson(envelopeJson);

      final decryptedJson = _crypto.decrypt(
        envelope: envelope,
        pairingPin: pairingPin,
      );

      final payloadMap = jsonDecode(decryptedJson) as Map<String, dynamic>;
      final payload = NearbySyncPayload.fromJson(payloadMap);

      if (!payload.isValidChecksum) {
        throw const FormatException(
          'Corrupted ledger payload: checksum verification failed.',
        );
      }

      return payload;
    } finally {
      if (_httpClient == null) {
        client.close(force: true);
      }
    }
  }

  /// Validates RFC 1918 / Loopback addresses.
  static bool _isPrivateNetworkAddress(String host) {
    if (host == 'localhost' || host == '127.0.0.1') return true;
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return false;
    if (ip.isLoopback) return true;

    final raw = ip.rawAddress;
    if (raw.length == 4) {
      // 10.0.0.0/8
      if (raw[0] == 10) return true;
      // 172.16.0.0/12
      if (raw[0] == 172 && (raw[1] >= 16 && raw[1] <= 31)) return true;
      // 192.168.0.0/16
      if (raw[0] == 192 && raw[1] == 168) return true;
    }
    return false;
  }
}
