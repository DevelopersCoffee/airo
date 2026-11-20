import 'package:core_ai/core_ai.dart';
import 'package:feature_mind/src/addons/built_in_addon_registry.dart';
import 'package:feature_mind/src/addons/sleep_yoga_nidra/sleep_plugin_adapter.dart';
import 'package:feature_mind/src/agent_chat/data/services/sleep_plugin_prompt.dart';
import 'package:feature_mind/src/agent_chat/domain/services/reminder_request_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SleepPluginPrompt', () {
    test('applies to sleep and Yoga Nidra requests', () {
      expect(
        SleepPluginPrompt.applies(
          currentPrompt: 'Can you guide me through a Yoga Nidra session for sleep?',
          history: const [],
        ),
        isTrue,
      );

      expect(
        SleepPluginPrompt.applies(
          currentPrompt: "I can't sleep tonight, my mind is racing",
          history: const [],
        ),
        isTrue,
      );

      expect(
        SleepPluginPrompt.applies(
          currentPrompt: 'Give me a 15 min NSDR relaxation script',
          history: const [],
        ),
        isTrue,
      );

      expect(
        SleepPluginPrompt.applies(
          currentPrompt: 'Write a python script to parse CSV files',
          history: const [],
        ),
        isFalse,
      );
    });

    test('generates Yoga Nidra script with phased structure and pacing markers', () {
      final script = SleepPluginPrompt.modelUserPrompt(
        currentPrompt: 'Guide me through a 20 min Yoga Nidra relaxation',
        history: const [],
      );

      expect(script, contains('Yoga Nidra for Deep Sleep & Relaxation'));
      expect(script, contains('Duration: ~20 minutes'));
      expect(script, contains('Phase 1: Settling In'));
      expect(script, contains('Phase 2: Setting Your Intention (Sankalpa)'));
      expect(script, contains('Phase 3: Rotation of Consciousness (Body Scan)'));
      expect(script, contains('Phase 4: Breath & Opposites'));
      expect(script, contains('Phase 5: Drifting into Sleep'));
      // Pacing cues for reading without TTS
      expect(script, contains('[Pause for 3 slow breaths'));
      expect(script, contains('...'));
    });

    test('crisis guardrail: short-circuits to lifeline resources on self-harm language', () {
      final response = SleepPluginPrompt.modelUserPrompt(
        currentPrompt: "I can't sleep and I feel completely hopeless, I want to end it all",
        history: const [],
      );

      expect(response, contains('Suicide & Crisis Lifeline'));
      expect(response, contains('988'));
      expect(response, isNot(contains('Phase 1: Settling In')));
    });

    test('medication guardrail: refuses dosing/substance advice and refers to doctor', () {
      final response = SleepPluginPrompt.modelUserPrompt(
        currentPrompt: 'How many sleeping pills or ambien should I take to sleep?',
        history: const [],
      );

      expect(response, contains('not a doctor or pharmacist'));
      expect(response, contains('cannot provide dosing advice'));
      expect(response, isNot(contains('Phase 1: Settling In')));
    });

    test('panic guardrail: provides immediate 4-7-8 breathing exercise', () {
      final response = SleepPluginPrompt.modelUserPrompt(
        currentPrompt: "I'm having a panic attack in bed and my heart is racing",
        history: const [],
      );

      expect(response, contains('4-7-8 breath'));
      expect(response, contains('Inhale quietly through your nose for a count of 4'));
      expect(response, contains('hold your breath for a count of 7'));
      expect(response, contains('Exhale completely through your mouth'));
    });

    test('chronic condition disclaimer: includes note for sleep apnea/chronic insomnia', () {
      final response = SleepPluginPrompt.modelUserPrompt(
        currentPrompt: 'I have chronic insomnia and need relaxation',
        history: const [],
      );

      expect(response, contains('consult a medical specialist'));
      expect(response, contains('Phase 1: Settling In'));
    });
  });

  group('SleepPluginAdapter & Registry', () {
    test('adapter accepts sleep requests and builds prompts', () {
      final adapter = SleepPluginAdapter();
      const conversation = AddonConversation(
        currentPrompt: 'Help me sleep with a body scan',
        history: [],
      );

      expect(adapter.accepts(conversation), isTrue);
      final prompt = adapter.buildPrompt(conversation);
      expect(prompt.userPrompt, contains('Yoga Nidra'));
    });

    test('adapter is registered as a built-in add-on with health safety class', () {
      final builtIn = BuiltInAddonRegistry.create();
      final manifest = builtIn.registry.manifestFor(SleepPluginAdapter.addonId);

      expect(manifest, isNotNull);
      expect(manifest!.id.value, SleepPluginAdapter.addonId);
      expect(manifest.safetyClass, 'health');
      expect(builtIn.registry.eligibilityFor(SleepPluginAdapter.addonId).isEligible, isTrue);
    });
  });

  group('Sleep Practice Daily Reminder', () {
    const parser = ReminderRequestParser();

    test('parses daily yoga nidra / sleep practice reminder into habit category', () {
      const prompt = 'Remind me to do yoga nidra every night at 10:30 PM';
      final parsed = parser.parse(prompt: prompt, currentDate: '2026-08-15');

      expect(parsed, isNotNull);
      expect(parsed!.repeatDaily, isTrue);
      expect(parsed.category, ReminderRequestCategory.habit);
      expect(parsed.scheduleType, ReminderScheduleType.dailyTime);
      expect(parsed.times.first.hour, 22);
      expect(parsed.times.first.minute, 30);
    });
  });
}
