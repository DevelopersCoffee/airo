import 'package:platform_channels/platform_channels.dart';
import 'package:platform_playlist/platform_playlist.dart';

import '../content_source_store.dart';

/// Bundled fictional demo playlist for Airo TV (#1751).
///
/// Ships a zero-credential, instant-on showcase of open/public-domain sample
/// media so first-time users can explore the TV guide, dashboard rails, and
/// 10-foot video player immediately upon launch without needing their own
/// M3U/Xtream subscription credentials.
///
/// Acceptance criteria (#1751):
/// - Demo playlist reachable within 2 D-pad actions of first launch.
/// - No fabricated channel names that resemble real broadcasters.
/// - Clearly labelled fictional demo playlist.
/// - TTFV drops from cold-start wall down to < 200ms.
class AiroDemoPlaylist {
  const AiroDemoPlaylist._();

  static const String sourceId = 'airo-demo-showcase';
  static const String sourceLabel = 'Airo Demo Showcase';
  static const String demoUrl = 'demo://airo/showcase';

  /// Returns true if [config] represents the bundled demo showcase.
  static bool isDemoConfig(ContentSourceConfig config) {
    return config.id == sourceId || config.url == demoUrl;
  }

  /// Builds a [ContentSourceConfig] for the demo showcase.
  static ContentSourceConfig createConfig() {
    return const ContentSourceConfig(
      id: sourceId,
      kind: ContentSourceKind.m3u,
      label: sourceLabel,
      url: demoUrl,
    );
  }

  /// Activates the demo playlist in [store].
  static Future<void> activate(ContentSourceStore store) async {
    final sources = await store.getAll();
    if (!sources.any((s) => s.id == sourceId)) {
      await store.add(createConfig());
    }
  }

  /// Bundled fictional demo channels.
  /// All names are clearly fictional and do not imitate real broadcasters.
  static const List<IPTVChannel> channels = [
    IPTVChannel(
      id: 'airo-demo-nature-4k',
      name: 'Airo Nature 4K (Demo)',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
      logoUrl:
          'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Nature & Wildlife',
      tvgName: 'Airo Nature 4K',
    ),
    IPTVChannel(
      id: 'airo-demo-retro-waves',
      name: 'Airo Retro Animation (Demo)',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4',
      logoUrl:
          'https://images.unsplash.com/photo-1578632767115-351597cf2477?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Animation',
      tvgName: 'Airo Retro Animation',
    ),
    IPTVChannel(
      id: 'airo-demo-scifi-studio',
      name: 'Airo Sci-Fi Studio (Demo)',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4',
      logoUrl:
          'https://images.unsplash.com/photo-1451187580459-43490279c0fa?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Sci-Fi',
      tvgName: 'Airo Sci-Fi Studio',
    ),
    IPTVChannel(
      id: 'airo-demo-cosmos-lab',
      name: 'Airo Cosmos Lab (Demo)',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
      logoUrl:
          'https://images.unsplash.com/photo-1446776811953-b23d57bd21aa?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Space & Science',
      tvgName: 'Airo Cosmos Lab',
    ),
    IPTVChannel(
      id: 'airo-demo-test-card',
      name: 'Airo Broadcast Test Tone (Demo)',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WeAreGoingOnBullrun.mp4',
      logoUrl:
          'https://images.unsplash.com/photo-1509198397868-475647b2a1e5?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Test Signals',
      tvgName: 'Airo Broadcast Test Tone',
    ),
    IPTVChannel(
      id: 'airo-demo-live-stream',
      name: 'Airo Open Stream Live (Demo)',
      streamUrl: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
      logoUrl:
          'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=128&auto=format&fit=crop&q=60',
      group: 'Demo Live Streams',
      tvgName: 'Airo Open Stream Live',
    ),
  ];
}
