import 'dart:async';

import 'package:platform_channels/platform_channels.dart';
import 'package:platform_player/platform_player.dart';

/// Maps a raw playback exception/message from [VideoPlayerController] or the
/// streaming service (CV-001) to a stable, user-safe [AiroPlaybackDiagnostic].
///
/// `video_player` and its platform channels surface failures as opaque
/// exceptions/strings rather than typed HTTP status codes, so this applies
/// best-effort pattern matching before falling back to
/// [AiroPlaybackDiagnosticCode.unknown]. The raw message is never included
/// in [AiroPlaybackDiagnostic.technicalDetail] since it may embed the stream
/// URL (and therefore credentials).
AiroPlaybackDiagnostic mapStreamingErrorToDiagnostic(
  Object error, {
  bool isVpnActive = false,
}) {
  const mapper = AiroPlaybackDiagnosticMapper();

  if (error is TimeoutException) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: isVpnActive
            ? AiroPlaybackDiagnosticCode.vpnConnectionBlocked
            : AiroPlaybackDiagnosticCode.networkUnavailable,
        isVpnActive: isVpnActive,
      ),
    );
  }

  final raw = error.toString();
  if (AiroPlaylistUrlPolicy.isAdInsertionApiUrlString(raw) ||
      raw.toLowerCase().contains('ad_insertion_unsupported')) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: AiroPlaybackDiagnosticCode.adInsertionUnsupported,
        isVpnActive: isVpnActive,
      ),
    );
  }

  final message = raw.toLowerCase();

  if (_containsCodecSignal(message)) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: AiroPlaybackDiagnosticCode.codecUnsupported,
        isVpnActive: isVpnActive,
      ),
    );
  }

  if (_containsVpnSignal(message)) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: AiroPlaybackDiagnosticCode.vpnConnectionBlocked,
        isVpnActive: true,
      ),
    );
  }

  if (_containsTlsFailureSignal(message)) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: isVpnActive
            ? AiroPlaybackDiagnosticCode.vpnConnectionBlocked
            : AiroPlaybackDiagnosticCode.tlsHandshakeFailed,
        isVpnActive: isVpnActive,
      ),
    );
  }

  if (_containsDnsFailureSignal(message)) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        overrideCode: isVpnActive
            ? AiroPlaybackDiagnosticCode.vpnConnectionBlocked
            : AiroPlaybackDiagnosticCode.dnsResolutionFailed,
        isVpnActive: isVpnActive,
      ),
    );
  }

  final status = _firstHttpStatus(message);
  if (status != null) {
    return mapper.map(
      AiroPlaybackFailureEvent(
        httpStatusCode: status,
        isVpnActive: isVpnActive,
      ),
    );
  }

  return mapper.map(
    AiroPlaybackFailureEvent(
      overrideCode: isVpnActive
          ? AiroPlaybackDiagnosticCode.vpnConnectionBlocked
          : AiroPlaybackDiagnosticCode.unknown,
      isVpnActive: isVpnActive,
    ),
  );
}

bool _containsCodecSignal(String message) {
  return message.contains('codec') || message.contains('unsupported format');
}

bool _containsVpnSignal(String message) {
  return message.contains('vpn') ||
      message.contains('proxy') ||
      message.contains('tunnel error') ||
      message.contains('blocked by network');
}

bool _containsTlsFailureSignal(String message) {
  return message.contains('handshake') ||
      message.contains('certificate_verify_failed') ||
      message.contains('sslhandshakeexception') ||
      message.contains('tlsexception') ||
      message.contains('certpathvalidatorexception');
}

bool _containsDnsFailureSignal(String message) {
  return message.contains('failed host lookup') ||
      message.contains('socketexception') ||
      message.contains('eai_noname') ||
      message.contains('nodename nor servname') ||
      message.contains('no address associated with hostname');
}

final _httpStatusPattern = RegExp(r'\b([1-5][0-9]{2})\b');

int? _firstHttpStatus(String message) {
  for (final match in _httpStatusPattern.allMatches(message)) {
    final value = int.tryParse(match.group(1)!);
    if (value != null && value >= 400 && value < 600) return value;
  }
  return null;
}
