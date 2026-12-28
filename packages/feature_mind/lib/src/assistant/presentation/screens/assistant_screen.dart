import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../assistant_surface_policy.dart';
import '../../../routing/assistant_route_names.dart';
import '../../../widgets/airo_action_card.dart';
import '../../../widgets/mind_cover_tile.dart';

/// Mind home: chat first, then everything else grouped by what it is for.
///
/// Things people do are covers. Model and device settings stay plain rows, so
/// they do not compete with them.
class AssistantScreen extends ConsumerWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final policy = ref.watch(assistantSurfacePolicyProvider);

    MindCoverTile tile(
      String title,
      String subtitle,
      IconData icon,
      String route,
    ) => MindCoverTile(
      title: title,
      subtitle: subtitle,
      icon: icon,
      onTap: () => context.push(route),
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleLarge),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              LayoutBuilder(
                builder: (context, constraints) => MindCoverTile(
                  title: 'AI Chat',
                  subtitle:
                      'Ask anything. With an on-device model, your messages '
                      'stay on this device.',
                  icon: Icons.chat_bubble_outline,
                  coverAspectRatio: constraints.maxWidth < 600 ? 2.2 : 4,
                  onTap: () => context.push(AssistantRouteNames.chat),
                ),
              ),
              heading('Capture and create'),
              MindCoverGrid(
                tiles: [
                  if (policy.showQuestImage)
                    tile(
                      'Ask Image',
                      'Choose a picture and ask about it.',
                      Icons.image_outlined,
                      AssistantRouteNames.askImage,
                    ),
                  tile(
                    'Meeting Scribe',
                    'Record a meeting, get decisions and actions.',
                    Icons.record_voice_over_outlined,
                    '/scribe',
                  ),
                  tile(
                    'Audio Scribe',
                    'Turn speech into text and translate it.',
                    Icons.mic_none,
                    AssistantRouteNames.audioScribe,
                  ),
                  tile(
                    'Prompt Lab',
                    'Try prompts with finer controls.',
                    Icons.tune,
                    AssistantRouteNames.promptLab,
                  ),
                ],
              ),
              heading('Plan and do'),
              MindCoverGrid(
                tiles: [
                  tile(
                    'Calendar',
                    "See today's events in one place.",
                    Icons.calendar_month_outlined,
                    AssistantRouteNames.calendar,
                  ),
                  tile(
                    'Agent Skills',
                    'Give chat tools, maps and summaries.',
                    Icons.extension_outlined,
                    AssistantRouteNames.agentSkills,
                  ),
                  if (policy.showMobileActions)
                    tile(
                      'Mobile Actions & Tiny Garden',
                      'Control the phone in words, or grow a garden.',
                      Icons.local_florist_outlined,
                      AssistantRouteNames.mobileActions,
                    ),
                  tile(
                    'Reflection & Breathing',
                    'A daily thought and a breathing reset.',
                    Icons.self_improvement_outlined,
                    AssistantRouteNames.wellbeing,
                  ),
                ],
              ),
              heading('Models and device'),
              AiroActionCard(
                title: 'Intelligence',
                subtitle: 'Choose, install and manage models.',
                icon: Icons.auto_awesome_outlined,
                onTap: () => context.push(AssistantRouteNames.models),
              ),
              const SizedBox(height: 10),
              AiroActionCard(
                title: 'Model Advisor',
                subtitle: 'Find the model that suits this device.',
                icon: Icons.recommend_outlined,
                onTap: () => context.push(AssistantRouteNames.modelAdvisor),
              ),
              const SizedBox(height: 10),
              AiroActionCard(
                title: 'Device Capability Report',
                subtitle: 'Memory, on-device AI support and model fit.',
                icon: Icons.memory_outlined,
                onTap: () =>
                    context.push(AssistantRouteNames.deviceCapabilities),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
