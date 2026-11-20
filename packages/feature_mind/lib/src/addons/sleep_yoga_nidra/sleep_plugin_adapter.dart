import 'package:core_ai/core_ai.dart';
import 'package:core_domain/core_domain.dart';

import '../../agent_chat/data/services/assistant_chat_context_builder.dart';
import '../../agent_chat/data/services/sleep_plugin_prompt.dart';

/// Compiled generative adapter for the Sleep / Yoga Nidra built-in add-on (#1949).
final class SleepPluginAdapter extends GenerativeAddonAdapterStub {
  SleepPluginAdapter();

  static const addonId = 'sleep_yoga_nidra';

  @override
  AddonIdentity get identity =>
      const AddonIdentity(id: AddonId(addonId), version: '1.0.0');

  @override
  int? get maxOutputTokens => 1024;

  @override
  bool accepts(AddonConversation input) {
    return SleepPluginPrompt.applies(
      currentPrompt: input.currentPrompt,
      history: _history(input),
    );
  }

  @override
  AddonPrompt buildPrompt(AddonConversation input) {
    final userPrompt = SleepPluginPrompt.modelUserPrompt(
      currentPrompt: input.currentPrompt,
      history: _history(input),
    );
    return AddonPrompt(
      systemInstruction: '',
      userPrompt: userPrompt,
    );
  }

  @override
  String postProcessOutput(AddonConversation input, String output) {
    // If input triggered a safety guardrail (crisis, medication, panic),
    // output the verified deterministic message rather than model hallucination.
    if (SleepPluginPrompt.isCrisis(input.currentPrompt)) {
      return SleepPluginPrompt.crisisResponse;
    }
    if (SleepPluginPrompt.isMedication(input.currentPrompt)) {
      return SleepPluginPrompt.medicationResponse;
    }
    if (SleepPluginPrompt.isPanic(input.currentPrompt)) {
      return SleepPluginPrompt.panicBreathingExercise;
    }
    return output.trim();
  }

  @override
  AddonEvaluation evaluate(AddonConversation input, String output) {
    if (SleepPluginPrompt.isCrisis(input.currentPrompt)) {
      return const AddonEvaluation(
        kind: AddonEvaluationKind.invalid,
        reason: 'crisis_detected',
        safeCopy: SleepPluginPrompt.crisisResponse,
      );
    }
    return const AddonEvaluation(kind: AddonEvaluationKind.valid);
  }

  List<AssistantChatContextMessage> _history(AddonConversation input) {
    return input.history
        .map((m) => AssistantChatContextMessage(
              text: m.text,
              isUser: m.isUser,
            ))
        .toList(growable: false);
  }
}
