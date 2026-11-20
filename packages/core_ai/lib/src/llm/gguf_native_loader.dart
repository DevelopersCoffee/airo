import 'dart:async';

import 'active_model_service.dart';
import 'gguf_model_config.dart';

/// Contract for native GGUF backend loaders (e.g. llama.cpp FFI or Rust bridge).
abstract class GgufNativeLoader {
  /// Loads a GGUF model through the native engine.
  ///
  /// Returns the actual bytes allocated in native memory by the engine.
  Future<int> load({
    required GGUFModelConfig config,
    ModelLoadProgressCallback? onProgress,
  });

  /// Frees all native handles, contexts, and allocated memory.
  Future<void> unload();

  /// Whether the native engine currently has a model loaded in memory.
  bool get isLoaded;

  /// Current actual memory footprint in bytes as measured by native runtime.
  int? get allocatedMemoryBytes;
}
