import 'playback_engine_models.dart';
import 'playback_recovery_models.dart';

/// Likely blame for a playback failure shown to the user.
///
/// Kept intentionally coarse so phone/TV copy can say whether the
/// playlist/stream URL, the network path, or this device is at fault —
/// without naming any content provider.
enum AiroPlaybackErrorCause {
  /// Playlist entry or stream URL (expired, missing, cleartext, 4xx).
  source,

  /// Connectivity / timeout / socket failure reaching the stream.
  network,

  /// Decoder, MediaCodec, or unsupported format on this device.
  device,

  /// No confident mapping from the available signals.
  unknown,
}

/// Plain-language explanation produced by [AiroPlaybackErrorClassifier].
class AiroPlaybackErrorExplanation {
  const AiroPlaybackErrorExplanation({
    required this.cause,
    required this.message,
    required this.rawError,
  });

  final AiroPlaybackErrorCause cause;

  /// Short user-facing copy. Never pitches a provider; cause is shown
  /// separately via [causeLabel].
  final String message;

  /// Original error text for support / "Details", with embedded URLs
  /// redacted to `scheme://host/…` (no userinfo, path, or query).
  final String rawError;

  /// Stable label used in UI chrome ("playlist/source", "network", …).
  String get causeLabel => switch (cause) {
    AiroPlaybackErrorCause.source => 'playlist/source',
    AiroPlaybackErrorCause.network => 'network',
    AiroPlaybackErrorCause.device => 'device',
    AiroPlaybackErrorCause.unknown => 'unknown',
  };
}

/// Pure-Dart mapper from raw player failures to cause + plain message.
///
/// Accepts a raw string and/or an existing [AiroPlaybackError] /
/// [AiroPlaybackDiagnosticCode], plus an optional HTTP status. No Flutter
/// imports — safe for isolates and unit tests.
class AiroPlaybackErrorClassifier {
  const AiroPlaybackErrorClassifier();

  /// Matches http(s) URLs embedded in platform error strings, including
  /// userinfo (`user:pass@`) forms that [Uri.parse] accepts.
  static final RegExp _embeddedUrlPattern = RegExp(
    r'https?://\S+',
    caseSensitive: false,
  );

  AiroPlaybackErrorExplanation classify({
    String? rawError,
    int? httpStatusCode,
    AiroPlaybackError? engineError,
    AiroPlaybackDiagnosticCode? diagnosticCode,
  }) {
    final raw = (rawError ?? engineError?.operation ?? '').trim();
    final status =
        httpStatusCode ??
        engineError?.httpStatusCode ??
        _httpStatusFromRaw(raw);

    if (status != null) {
      final fromStatus = _fromHttpStatus(status, raw);
      if (fromStatus != null) return fromStatus;
    }

    if (engineError != null) {
      final fromEngine = _fromEngineError(engineError, raw);
      if (fromEngine != null) return fromEngine;
    }

    if (diagnosticCode != null) {
      final fromDiagnostic = _fromDiagnosticCode(diagnosticCode, raw);
      if (fromDiagnostic != null) return fromDiagnostic;
    }

    final fromRaw = _fromRawText(raw);
    if (fromRaw != null) return fromRaw;

    return _explanation(
      cause: AiroPlaybackErrorCause.unknown,
      message:
          'Playback failed for an unknown reason. '
          'Open Details if you need the technical error.',
      rawError: raw,
    );
  }

  AiroPlaybackErrorExplanation _explanation({
    required AiroPlaybackErrorCause cause,
    required String message,
    required String rawError,
  }) {
    return AiroPlaybackErrorExplanation(
      cause: cause,
      message: message,
      rawError: redactRawPlaybackError(rawError),
    );
  }

  /// Redacts every embedded http(s) URL to `scheme://host/…` (port kept when
  /// non-default). Drops userinfo, path, and query so Xtream credentials and
  /// token query params never reach Details / support copy.
  static String redactRawPlaybackError(String raw) {
    if (raw.isEmpty) return raw;
    return raw.replaceAllMapped(_embeddedUrlPattern, (match) {
      final uri = Uri.tryParse(match.group(0)!);
      if (uri == null || uri.host.isEmpty) return 'https://redacted/…';
      final port = uri.hasPort ? ':${uri.port}' : '';
      return '${uri.scheme}://${uri.host}$port/…';
    });
  }

  AiroPlaybackErrorExplanation? _fromHttpStatus(int status, String raw) {
    if (status == 403 || status == 404 || status == 410 || status == 401) {
      return _explanation(
        cause: AiroPlaybackErrorCause.source,
        message: status == 404
            ? 'This stream URL was not found — check the playlist entry.'
            : 'This stream URL was rejected or is no longer available.',
        rawError: raw.isEmpty ? 'HTTP $status' : raw,
      );
    }
    if (status == 408 || status == 425 || status == 429) {
      return _explanation(
        cause: AiroPlaybackErrorCause.network,
        message:
            'The stream took too long to respond or is rate-limiting '
            'connections.',
        rawError: raw.isEmpty ? 'HTTP $status' : raw,
      );
    }
    if (status >= 500 && status <= 599) {
      return _explanation(
        cause: AiroPlaybackErrorCause.source,
        message: 'The stream server returned an error — try again later.',
        rawError: raw.isEmpty ? 'HTTP $status' : raw,
      );
    }
    return null;
  }

  AiroPlaybackErrorExplanation? _fromEngineError(
    AiroPlaybackError error,
    String raw,
  ) {
    final resolvedRaw = raw.isEmpty ? error.code.stableId : raw;
    return switch (error.code) {
      AiroPlaybackErrorCode.networkUnavailable => _explanation(
        cause: AiroPlaybackErrorCause.network,
        message: 'Network connection was lost while loading the stream.',
        rawError: resolvedRaw,
      ),
      AiroPlaybackErrorCode.decoderFailed ||
      AiroPlaybackErrorCode.codecUnsupported ||
      AiroPlaybackErrorCode.protectedPlaybackUnsupported => _explanation(
        cause: AiroPlaybackErrorCause.device,
        message: error.code == AiroPlaybackErrorCode.codecUnsupported
            ? 'This stream format is not supported on this device.'
            : 'This device could not start the decoder for this stream.',
        rawError: resolvedRaw,
      ),
      AiroPlaybackErrorCode.invalidSource ||
      AiroPlaybackErrorCode.sourceUnavailable => _explanation(
        cause: AiroPlaybackErrorCause.source,
        message: 'This playlist or stream URL could not be opened.',
        rawError: resolvedRaw,
      ),
      AiroPlaybackErrorCode.backendUnavailable => _explanation(
        cause: AiroPlaybackErrorCause.device,
        message: 'Playback could not start on this device.',
        rawError: resolvedRaw,
      ),
      AiroPlaybackErrorCode.unsupportedOperation ||
      AiroPlaybackErrorCode.operationRejected ||
      AiroPlaybackErrorCode.qualityUnavailable ||
      AiroPlaybackErrorCode.trackUnavailable => null,
    };
  }

  AiroPlaybackErrorExplanation? _fromDiagnosticCode(
    AiroPlaybackDiagnosticCode code,
    String raw,
  ) {
    return switch (code) {
      AiroPlaybackDiagnosticCode.networkUnavailable ||
      AiroPlaybackDiagnosticCode.streamStalled => _explanation(
        cause: AiroPlaybackErrorCause.network,
        message: 'Network connection was lost while loading the stream.',
        rawError: raw,
      ),
      AiroPlaybackDiagnosticCode.providerAuthDenied ||
      AiroPlaybackDiagnosticCode.regionRestricted ||
      AiroPlaybackDiagnosticCode.providerNotFound ||
      AiroPlaybackDiagnosticCode.sourceInvalid ||
      AiroPlaybackDiagnosticCode.providerServerError ||
      AiroPlaybackDiagnosticCode.adInsertionUnsupported => _explanation(
        cause: AiroPlaybackErrorCause.source,
        message: 'This playlist or stream URL could not be played.',
        rawError: raw,
      ),
      AiroPlaybackDiagnosticCode.providerRateLimited => _explanation(
        cause: AiroPlaybackErrorCause.network,
        message: 'The stream is limiting connections right now.',
        rawError: raw,
      ),
      AiroPlaybackDiagnosticCode.codecUnsupported ||
      AiroPlaybackDiagnosticCode.playerInitFailed => _explanation(
        cause: AiroPlaybackErrorCause.device,
        message: code == AiroPlaybackDiagnosticCode.codecUnsupported
            ? 'This stream format is not supported on this device.'
            : 'Playback could not start on this device.',
        rawError: raw,
      ),
      AiroPlaybackDiagnosticCode.streamEndedEarly ||
      AiroPlaybackDiagnosticCode.unknown => null,
    };
  }

  AiroPlaybackErrorExplanation? _fromRawText(String raw) {
    if (raw.isEmpty) return null;
    final lower = raw.toLowerCase();

    if (_isCleartextBlocked(lower)) {
      return _explanation(
        cause: AiroPlaybackErrorCause.source,
        message:
            'This stream uses plain http, which this device blocks — '
            'use an https playlist URL.',
        rawError: raw,
      );
    }

    if (_isDecoderOrFormatFailure(lower)) {
      final unsupported =
          lower.contains('unsupported format') ||
          (lower.contains('codec') && lower.contains('unsupported'));
      return _explanation(
        cause: AiroPlaybackErrorCause.device,
        message: unsupported
            ? 'This stream format is not supported on this device.'
            : 'This device could not start the decoder for this stream.',
        rawError: raw,
      );
    }

    if (_isTimeoutOrSocket(lower)) {
      return _explanation(
        cause: AiroPlaybackErrorCause.network,
        message:
            'Timed out reaching the stream — check your network connection.',
        rawError: raw,
      );
    }

    if (lower.contains('httpdatasource')) {
      return _explanation(
        cause: AiroPlaybackErrorCause.source,
        message:
            'Could not load this stream URL — it may be expired, use http '
            'instead of https, or block this app.',
        rawError: raw,
      );
    }

    return null;
  }

  bool _isCleartextBlocked(String lower) {
    return lower.contains('cleartext') ||
        lower.contains('cleartexthttptrafficnotpermitted') ||
        (lower.contains('http traffic') && lower.contains('not permitted'));
  }

  bool _isDecoderOrFormatFailure(String lower) {
    return lower.contains('mediacodec') ||
        lower.contains('decoder init') ||
        lower.contains('decoder failed') ||
        lower.contains('unsupported format') ||
        (lower.contains('codec') && lower.contains('unsupported'));
  }

  bool _isTimeoutOrSocket(String lower) {
    return lower.contains('timeoutexception') ||
        lower.contains('socketexception') ||
        lower.contains('connection timed out') ||
        lower.contains('timed out') ||
        lower.contains('network is unreachable') ||
        (lower.contains('timeout') && !lower.contains('httpdatasource'));
  }

  int? _httpStatusFromRaw(String raw) {
    if (raw.isEmpty) return null;
    final match =
        RegExp(r'Response code:\s*(\d{3})').firstMatch(raw) ??
        RegExp(r'HTTP[/\s](\d{3})').firstMatch(raw);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }
}
