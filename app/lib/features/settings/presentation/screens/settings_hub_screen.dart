import 'package:core_product_shell/core_product_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:go_router/go_router.dart';
import 'audio_settings_screen.dart';
import 'theme_settings_screen.dart';
import '../tv/tv_privacy_section.dart';
import '../widgets/app_info_tile.dart';
import '../widgets/sibling_app_card.dart';

/// Resolves a section descriptor from the shared
/// [iptvSettingsSections] manifest by [id] — the same manifest
/// `TvSettingsScreen` renders from. Throws if [id] isn't declared, which
/// would mean the manifest and this screen have drifted.
IptvSettingsSectionDescriptor _section(IptvSettingsSectionId id) =>
    iptvSettingsSections.firstWhere((section) => section.id == id);

/// Mobile settings hub (CV item 3): the mobile counterpart to
/// [TvSettingsScreen] — a single scrollable list rather than a rail/detail
/// split, since phone screens don't have room for a persistent side rail.
/// Aggregates appearance and links to the
/// dedicated Audio/Playback/Source screens that previously lived inline in
/// `ProfileScreen`. Section labels below come from the shared
/// `iptvSettingsSections` manifest (SSOT with the TV settings screen); only
/// this list's layout (single scrollable column vs. TV's rail/detail split)
/// stays mobile-specific.
class SettingsHubScreen extends ConsumerWidget {
  const SettingsHubScreen({
    super.key,
    this.onRootBack,
    this.shellId = ShellId.mobile,
  });

  /// Optional fallback used when this screen is the root route of a compact
  /// host app (for example Airo TV on phones) and Android back should return
  /// to the app's primary surface instead of doing nothing.
  final VoidCallback? onRootBack;

  /// The shell hosting this screen — determines which apps the "More Airo
  /// Apps" section promotes (never the current one). Defaults to
  /// [ShellId.mobile]; callers hosting this screen inside a different
  /// binary (for example the TV build's compact-phone layout) must pass
  /// their own shell explicitly.
  final ShellId shellId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPop = Navigator.of(context).canPop();
    final shouldUseRootBack = onRootBack != null && !canPop;

    return PopScope<void>(
      canPop: !shouldUseRootBack,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && shouldUseRootBack) {
          onRootBack?.call();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: shouldUseRootBack
                ? onRootBack
                : () => Navigator.of(context).maybePop(),
          ),
          title: const Text('Settings'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Mind backup/restore belongs to the super-app and Airo Mind
            // shells. Aika Stream (`ShellId.tv`) is a BYO playlist player
            // and must not surface Mind-only settings on compact phones.
            if (shellId == ShellId.mobile) ...[
              ListTile(
                leading: const Icon(Icons.import_export_outlined),
                title: const Text('Airo Mind portability'),
                subtitle: const Text(
                  'Encrypted export and import for local AI setup',
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => context.push('/settings/airo-portability'),
              ),
              const SizedBox(height: 24),
            ],

            // Every tile below comes from the shared iptvSettingsSections
            // manifest (SSOT with TvSettingsScreen) — grouped under one
            // header so IPTV configuration reads as a single section instead
            // of appearing inter-mixed with app-wide settings.
            Text('IPTV', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),

            ListTile(
              leading: Icon(
                _section(IptvSettingsSectionId.theme).iconFor(ShellId.mobile),
              ),
              title: Text(
                _section(IptvSettingsSectionId.theme).labelFor(ShellId.mobile),
              ),
              subtitle: const Text('Choose your visual theme'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const ThemeSettingsScreen(),
                  ),
                );
              },
            ),

            ListTile(
              leading: Icon(
                _section(IptvSettingsSectionId.accessibility).iconFor(shellId),
              ),
              title: Text(
                _section(IptvSettingsSectionId.accessibility).labelFor(shellId),
              ),
              subtitle: const Text('Text size and captions'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => Scaffold(
                      appBar: AppBar(
                        title: Text(
                          _section(
                            IptvSettingsSectionId.accessibility,
                          ).labelFor(shellId),
                        ),
                      ),
                      body: const AccessibilitySettingsSection(forTv: false),
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 24),

            // Compact `ShellId.tv` hub is phone layout + opt-in Privacy;
            // do not iterate the TV-visible manifest set. Audio stays
            // super-app only — Aika Stream has no Smart Audio on TV.
            if (shellId == ShellId.mobile)
              ListTile(
                leading: Icon(
                  _section(IptvSettingsSectionId.audio).iconFor(ShellId.mobile),
                ),
                title: Text(
                  _section(
                    IptvSettingsSectionId.audio,
                  ).labelFor(ShellId.mobile),
                ),
                subtitle: const Text('Configure context-aware audio behavior'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          AudioSettingsScreen(shellId: shellId),
                    ),
                  );
                },
              ),

            ListTile(
              leading: Icon(
                _section(
                  IptvSettingsSectionId.playback,
                ).iconFor(ShellId.mobile),
              ),
              title: Text(
                _section(
                  IptvSettingsSectionId.playback,
                ).labelFor(ShellId.mobile),
              ),
              subtitle: const Text('Configure video aspect ratio'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const PlaybackSettingsScreen(),
                  ),
                );
              },
            ),

            const CountrySettingsTile(),

            ListTile(
              leading: Icon(
                _section(
                  IptvSettingsSectionId.playlistSource,
                ).iconFor(ShellId.mobile),
              ),
              title: Text(
                _section(
                  IptvSettingsSectionId.playlistSource,
                ).labelFor(ShellId.mobile),
              ),
              subtitle: const Text('Add or remove your M3U playlist URL'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => showPlaylistSourceSheet(context, ref),
            ),

            ListTile(
              leading: Icon(
                _section(
                  IptvSettingsSectionId.epgGuideSource,
                ).iconFor(ShellId.mobile),
              ),
              title: Text(
                _section(
                  IptvSettingsSectionId.epgGuideSource,
                ).labelFor(ShellId.mobile),
              ),
              subtitle: const Text('Add or refresh your XMLTV guide URL'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => showXmltvSourceSheet(context),
            ),

            if (shellId == ShellId.tv)
              ListTile(
                leading: Icon(
                  _section(IptvSettingsSectionId.privacy).iconFor(ShellId.tv),
                ),
                title: Text(
                  _section(IptvSettingsSectionId.privacy).labelFor(ShellId.tv),
                ),
                subtitle: const Text(
                  'Delete playlists and history on this device',
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => Scaffold(
                        appBar: AppBar(
                          title: Text(
                            _section(
                              IptvSettingsSectionId.privacy,
                            ).labelFor(ShellId.tv),
                          ),
                        ),
                        body: const TvPrivacySection(
                          showTelemetry: false,
                          deleteFirst: true,
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Hidden entirely while no listing is live: a heading over three
            // inert "Coming soon" cards promotes nothing.
            if (publishedSiblingAppsFor(shellId).isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                'More Airo Apps',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final app in publishedSiblingAppsFor(shellId))
                SiblingAppCard(app: app),
            ],

            const SizedBox(height: 24),

            ListTile(
              leading: Icon(
                _section(IptvSettingsSectionId.changelog).iconFor(shellId),
              ),
              title: Text(
                _section(IptvSettingsSectionId.changelog).labelFor(shellId),
              ),
              subtitle: const Text('Recent updates, fixes, and release notes'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const ChangelogScreen(),
                  ),
                );
              },
            ),

            ref.watch(licenseSettingsSectionBuilderProvider)(),
            const AppInfoTile(),
          ],
        ),
      ),
    );
  }
}
