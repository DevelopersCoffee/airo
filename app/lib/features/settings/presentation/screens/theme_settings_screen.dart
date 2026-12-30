import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart' show HapticStrengthSetting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_theme_provider.dart';

/// Theme and vibration choices for phones and tablets.
class ThemeSettingsScreen extends ConsumerWidget {
  const ThemeSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final headings = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Theme', style: headings),
          const SizedBox(height: 12),
          AiroThemePicker(
            selected: ref.watch(appThemeProvider),
            onSelected: ref.read(appThemeProvider.notifier).setTheme,
          ),
          const SizedBox(height: 24),
          Text('Vibration on tap', style: headings),
          const HapticStrengthSetting(),
        ],
      ),
    );
  }
}
