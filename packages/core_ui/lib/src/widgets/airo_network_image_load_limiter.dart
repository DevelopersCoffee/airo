import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Caps how many [AiroNetworkImage] fetches run at once.
///
/// A TV channel grid can ask for dozens of logos in one frame. Unbounded,
/// those requests and their decodes compete with playlist work and input
/// handling on low-RAM TVs (#2158). Excess loads wait in FIFO order.
///
/// [maxConcurrent] is null by default, which leaves image loading unthrottled;
/// constrained profiles opt in through `AiroImageCacheBudget.configureAndroidTv`.
class AiroNetworkImageLoadLimiter {
  AiroNetworkImageLoadLimiter({int? maxConcurrent})
    : _maxConcurrent = _validated(maxConcurrent);

  /// Shared limiter used by [AiroNetworkImage].
  static final AiroNetworkImageLoadLimiter instance =
      AiroNetworkImageLoadLimiter();

  int? _maxConcurrent;
  int _active = 0;
  final Queue<_PendingLoad> _queue = Queue<_PendingLoad>();

  /// Concurrent load cap, or null for no cap.
  int? get maxConcurrent => _maxConcurrent;

  set maxConcurrent(int? value) {
    _maxConcurrent = _validated(value);
    _drain();
  }

  /// Loads currently holding a slot.
  int get activeCount => _active;

  /// Loads waiting for a slot.
  int get queuedCount => _queue.where((load) => !load.cancelled).length;

  static int? _validated(int? value) {
    if (value != null && value < 1) {
      throw ArgumentError.value(value, 'maxConcurrent', 'must be at least 1');
    }
    return value;
  }

  /// Wait for a slot. The returned ticket must be released exactly once,
  /// either through [AiroImageLoadTicket.release] once the load settles, or
  /// [AiroImageLoadTicket.cancel] if it is no longer wanted.
  AiroImageLoadTicket acquire() {
    final load = _PendingLoad(this);
    final cap = _maxConcurrent;
    if (cap == null || _active < cap) {
      _active++;
      load.grant();
    } else {
      _queue.add(load);
    }
    return load;
  }

  void _releaseSlot() {
    _active--;
    _drain();
  }

  void _drain() {
    while (_queue.isNotEmpty) {
      final cap = _maxConcurrent;
      if (cap != null && _active >= cap) return;
      final next = _queue.removeFirst();
      if (next.cancelled) continue;
      _active++;
      next.grant();
    }
  }
}

/// A claim on one [AiroNetworkImageLoadLimiter] slot.
abstract interface class AiroImageLoadTicket {
  /// Completes when the slot is granted. Never completes if cancelled first.
  Future<void> get granted;

  /// Give the slot back after the load has produced an image or failed.
  void release();

  /// Withdraw a load that has not been granted yet, or release one that has.
  void cancel();
}

class _PendingLoad implements AiroImageLoadTicket {
  _PendingLoad(this._limiter);

  final AiroNetworkImageLoadLimiter _limiter;
  final Completer<void> _granted = Completer<void>();
  bool cancelled = false;
  bool _released = false;

  @override
  Future<void> get granted => _granted.future;

  void grant() => _granted.complete();

  @override
  void release() {
    if (_released || !_granted.isCompleted) return;
    _released = true;
    _limiter._releaseSlot();
  }

  @override
  void cancel() {
    if (_granted.isCompleted) {
      release();
      return;
    }
    cancelled = true;
  }
}

/// [NetworkImage] that waits for a [AiroNetworkImageLoadLimiter] slot before
/// fetching, and gives it back once the first frame decodes or the load fails.
///
/// The fetch itself is [NetworkImage]'s, so caching, headers and web support
/// are unchanged. The image cache keys on this provider, so it never holds a
/// slot for an image it already has.
@immutable
class AiroThrottledNetworkImage
    extends ImageProvider<AiroThrottledNetworkImage> {
  const AiroThrottledNetworkImage(
    this.url, {
    required this.limiter,
    this.scale = 1.0,
  });

  final String url;
  final AiroNetworkImageLoadLimiter limiter;
  final double scale;

  @override
  Future<AiroThrottledNetworkImage> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture<AiroThrottledNetworkImage>(this);

  @override
  ImageStreamCompleter loadImage(
    AiroThrottledNetworkImage key,
    ImageDecoderCallback decode,
  ) {
    final ticket = limiter.acquire();
    final completer = _DeferredImageStreamCompleter(ticket);
    ticket.granted.then((_) {
      if (completer.disposed) {
        ticket.release();
        return;
      }
      final inner = NetworkImage(key.url, scale: key.scale);
      completer.attach(inner.loadImage(inner, decode));
    });
    return completer;
  }

  @override
  bool operator ==(Object other) =>
      other is AiroThrottledNetworkImage &&
      other.url == url &&
      other.scale == scale &&
      identical(other.limiter, limiter);

  @override
  int get hashCode => Object.hash(url, scale, limiter);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'AiroThrottledNetworkImage')}("$url")';
}

class _DeferredImageStreamCompleter extends ImageStreamCompleter {
  _DeferredImageStreamCompleter(this._ticket) {
    addOnLastListenerRemovedCallback(_onLastListenerRemoved);
  }

  final AiroImageLoadTicket _ticket;
  ImageStreamCompleter? _inner;
  ImageStreamListener? _innerListener;
  bool disposed = false;

  void attach(ImageStreamCompleter inner) {
    _inner = inner;
    final listener = ImageStreamListener(
      (image, synchronousCall) {
        _ticket.release();
        setImage(image);
      },
      onChunk: reportImageChunkEvent,
      onError: (error, stackTrace) {
        _ticket.release();
        reportError(exception: error, stack: stackTrace);
      },
    );
    _innerListener = listener;
    inner.addListener(listener);
  }

  void _onLastListenerRemoved() {
    disposed = true;
    _ticket.cancel();
    final inner = _inner;
    final listener = _innerListener;
    if (inner != null && listener != null) {
      inner.removeListener(listener);
    }
    _inner = null;
    _innerListener = null;
  }
}
