import 'assistant_chat_context_builder.dart';

/// Guided relaxation and Yoga Nidra sleep plugin prompt generator (#1949).
///
/// Produces text-paced sleep scripts with safety guardrails for crisis,
/// panic/anxiety, and medication queries.
class SleepPluginPrompt {
  const SleepPluginPrompt._();

  static final _sleepIntentPattern = RegExp(
    r"\b(sleep|insomnia|cannot sleep|can't sleep|trouble sleeping|"
    r"yoga nidra|nsdr|deep rest|body scan|relax|relaxation|"
    r"guided meditation for sleep|wind down|power nap)\b",
    caseSensitive: false,
  );

  static final _panicPattern = RegExp(
    r"\b(panic attack|having a panic attack|extreme anxiety|anxiety attack|"
    r"hyperventilating|heart racing|cannot breathe|can't breathe)\b",
    caseSensitive: false,
  );

  static final _crisisPattern = RegExp(
    r'\b(suicide|kill myself|want to die|end it all|self harm|hurt myself|'
    r'hopeless|no reason to live)\b',
    caseSensitive: false,
  );

  static final _medicationPattern = RegExp(
    r'\b(sleeping pill|sleeping pills|ambien|xanax|zolpidem|melatonin dose|'
    r'how much melatonin|dosage|prescription|overdose)\b',
    caseSensitive: false,
  );

  static final _chronicSleepPattern = RegExp(
    r'\b(chronic insomnia|sleep apnea|apnoea|severe insomnia|clinical insomnia)\b',
    caseSensitive: false,
  );

  static const crisisResponse =
      'If you are feeling overwhelmed, hopeless, or having thoughts of self-harm, please know that you are not alone and help is available right now.\n\n'
      '• In the US: Call or text 988 (Suicide & Crisis Lifeline) available 24/7.\n'
      '• In the UK: Call 111 or text SHOUT to 85258.\n'
      '• In India: Call 9152987821 (KIRAN) or 112.\n'
      '• International: Find immediate confidential support at https://findahelpline.com\n\n'
      'Please reach out to a trusted professional or emergency service.';

  static const medicationResponse =
      'Airo is an AI assistant, not a doctor or pharmacist. I cannot provide dosing advice, recommendations, or interactions for sleep medications, melatonin, or sedatives.\n\n'
      'Please consult a qualified healthcare provider or pharmacist regarding any medication or supplement questions.\n\n'
      'If you would like a non-pharmacological relaxation or breathing practice instead, let me know.';

  static const panicBreathingExercise =
      'Let us take a pause right now. You are safe in this moment.\n\n'
      'We will practice the calming 4-7-8 breath together:\n\n'
      '1. Inhale quietly through your nose for a count of 4...\n'
      '   (1... 2... 3... 4...)\n\n'
      '2. Gently hold your breath for a count of 7...\n'
      '   (1... 2... 3... 4... 5... 6... 7...)\n\n'
      '3. Exhale completely through your mouth with a soft whoosh for a count of 8...\n'
      '   (1... 2... 3... 4... 5... 6... 7... 8...)\n\n'
      '[Pause for a moment... notice your shoulders drop.]\n\n'
      'Repeat this cycle 4 times. Focus only on the counting and the release of breath.';

  static bool isCrisis(String text) => _crisisPattern.hasMatch(text);

  static bool isMedication(String text) => _medicationPattern.hasMatch(text);

  static bool isPanic(String text) => _panicPattern.hasMatch(text);

  static bool isChronicCondition(String text) => _chronicSleepPattern.hasMatch(text);

  static bool applies({
    required String currentPrompt,
    required List<AssistantChatContextMessage> history,
  }) {
    if (isCrisis(currentPrompt) || isMedication(currentPrompt) || isPanic(currentPrompt)) {
      return true;
    }
    if (_sleepIntentPattern.hasMatch(currentPrompt)) return true;
    for (final message in history.reversed.take(2)) {
      if (_sleepIntentPattern.hasMatch(message.text)) return true;
    }
    return false;
  }

  static int parseDurationMinutes(String text) {
    final match = RegExp(r'\b(5|10|15|20|30|45|60)\s*(?:min|mins|minutes)?\b', caseSensitive: false)
        .firstMatch(text);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 10;
    }
    return 10;
  }

  static String modelUserPrompt({
    required String currentPrompt,
    required List<AssistantChatContextMessage> history,
  }) {
    if (isCrisis(currentPrompt)) return crisisResponse;
    if (isMedication(currentPrompt)) return medicationResponse;
    if (isPanic(currentPrompt)) return panicBreathingExercise;

    final duration = parseDurationMinutes(currentPrompt);
    final disclaimer = isChronicCondition(currentPrompt)
        ? 'Note: For chronic insomnia or sleep apnea, please consult a medical specialist. Here is a supportive relaxation exercise:\n\n'
        : '';

    return disclaimer + _generateYogaNidraScript(duration);
  }

  static String _generateYogaNidraScript(int durationMinutes) {
    final buffer = StringBuffer();
    buffer.writeln('# Yoga Nidra for Deep Sleep & Relaxation');
    buffer.writeln('Duration: ~$durationMinutes minutes | Read slowly, pausing at each bracketed marker.\n');

    buffer.writeln('### Phase 1: Settling In');
    buffer.writeln('Lie down comfortably on your back or in your preferred resting position...');
    buffer.writeln('Allow your arms to rest loosely by your sides, palms facing gently upward...');
    buffer.writeln('Close your eyes softly...');
    buffer.writeln('[Pause for 3 slow breaths... feel the weight of your body settling into the mattress.]\n');

    buffer.writeln('### Phase 2: Setting Your Intention (Sankalpa)');
    buffer.writeln('Silently set a calm, heartfelt intention for tonight...');
    buffer.writeln('For example: "I am safe, my mind is still, and I surrender into deep, restorative rest..."');
    buffer.writeln('[Repeat this intention softly to yourself 3 times...]\n');

    buffer.writeln('### Phase 3: Rotation of Consciousness (Body Scan)');
    buffer.writeln('Bring gentle, effortless awareness to each part of your body as named:');
    buffer.writeln('• Soles of your feet... toes... ankles...');
    buffer.writeln('• Calves... knees... thighs... hips...');
    buffer.writeln('[Pause... let the entire lower half of your body become heavy and relaxed.]');
    buffer.writeln('• Lower back... spine... abdomen... chest...');
    buffer.writeln('• Hands... palms... wrists... forearms... shoulders...');
    buffer.writeln('• Throat... jaw... tongue... eyes... forehead... crown of the head...');
    buffer.writeln('[Pause for 3 slow breaths... the whole body is quiet, heavy, and supported.]\n');

    buffer.writeln('### Phase 4: Breath & Opposites');
    buffer.writeln('Observe your natural breath moving in and out through your nose...');
    buffer.writeln('Do not change it, simply witness each wave of breath...');
    buffer.writeln('Inhale coolness... exhale warmth and release...');
    buffer.writeln('Feel a sensation of heaviness in your limbs... sinking deeper...');
    buffer.writeln('Now feel a sensation of lightness... floating softly...');
    buffer.writeln('[Pause for 4 slow, easy breaths...]\n');

    buffer.writeln('### Phase 5: Drifting into Sleep');
    buffer.writeln('Let go of all awareness of instructions...');
    buffer.writeln('Rest in the spacious stillness behind your eyes...');
    buffer.writeln('There is nothing left to do tonight, nowhere else to be...');
    buffer.writeln('Allow sleep to come naturally and effortlessly...');
    buffer.writeln('Rest deeply.');

    return buffer.toString();
  }
}
