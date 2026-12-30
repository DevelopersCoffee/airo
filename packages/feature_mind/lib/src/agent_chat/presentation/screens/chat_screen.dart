import 'dart:async';

import 'package:flutter/material.dart' hide Intent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:core_ai/core_ai.dart';
import 'package:core_data/core_data.dart';
import 'package:core_ui/core_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:platform_calendar/platform_calendar.dart';
import '../../../host/assistant_host_adapter.dart';
import '../../../assistant/assistant_surface_policy.dart';
import '../../../routing/assistant_route_names.dart';
import '../../../agent_chat/data/connectors/calendar_connector.dart';
import '../../../agent_chat/data/connectors/chat_entity_graph_connector.dart';
import '../../../agent_chat/data/connectors/date_time_connector.dart';
import '../../../agent_chat/data/connectors/life_track_status_connector_factory.dart';
import '../../../agent_chat/data/connectors/notification_connector.dart';
import '../../../agent_chat/data/connectors/route_connector.dart';
import '../../../agent_chat/data/built_in_skills/wellbeing.dart';
import '../../../agent_chat/data/services/assistant_chat_context_builder.dart';
import '../../../agent_chat/data/services/assistant_grounded_reply.dart';
import '../../../addons/built_in_addon_registry.dart';
import '../../../addons/generative_addon_coordinator.dart';
import '../../../agent_chat/data/repositories/chat_entity_graph_session.dart';
import '../../../agent_chat/data/repositories/chat_workspace_store.dart';
import '../../../agent_chat/data/repositories/chat_workspace_store_factory.dart';
import '../../../agent_chat/data/repositories/pinned_persona_store.dart';
import '../../../agent_chat/data/repositories/remote_agent_skill_store.dart';
import '../../../agent_chat/data/services/chat_history_store.dart';
import '../../../agent_chat/data/services/chat_turn_trace_store.dart';
import '../../../agent_chat/domain/services/chat_turn_inspector.dart';
import '../../../widgets/mind_desktop_chrome.dart';
import '../../../widgets/mind_palette.dart';
import '../../../widgets/mind_presence_pip.dart';
import '../../../agent_chat/data/services/assistant_runtime_service.dart';
import '../../../agent_chat/data/services/preferences_reliability_checkpoint_store.dart';
import '../../../agent_chat/data/services/gguf_instruct_prompt.dart';
import '../../../agent_chat/data/services/selected_runtime_agent_skill_model_client.dart';
import '../../../agent_chat/application/assistant_model_preferences.dart';
import '../../../agent_chat/application/chat_model_config_preferences.dart';
import '../../../agent_chat/domain/models/agent_plugin_catalog.dart';
import '../../../agent_chat/domain/models/agent_skill.dart';
import '../../../agent_chat/domain/models/assistant_runtime_ids.dart';
import '../../../agent_chat/domain/models/chat_entity_graph.dart';
import '../../../agent_chat/domain/models/chat_transcript_turn.dart';
import '../../../agent_chat/domain/models/chat_response_metadata.dart';
import '../../../agent_chat/domain/models/grounded_citation.dart';
import '../../../agent_chat/domain/services/agent_connector.dart';
import '../../../agent_chat/domain/services/agent_connector_registry.dart';
import '../../../agent_chat/domain/models/research_event.dart';
import '../../../agent_chat/domain/models/research_request.dart';
import '../../../agent_chat/domain/services/agent_skill_orchestrator.dart';
import '../../../agent_chat/domain/services/agent_skill_registry.dart';
import '../../../agent_chat/domain/services/deep_research_engine.dart';
import '../../../agent_chat/domain/services/research/research_checkpoint.dart';
import '../../../agent_chat/domain/services/research/research_checkpoint_log.dart';
import '../../../agent_chat/domain/services/research/research_control.dart';
import '../../../agent_chat/domain/services/research/research_library_log.dart';
import '../../../agent_chat/domain/services/remote_agent_skill_installer.dart';
import '../../../agent_chat/domain/services/agent_tool_interceptor.dart';
import '../../../agent_chat/domain/services/intent_parser.dart';
import '../../../agent_chat/domain/services/persona_session.dart';
import '../../../agent_chat/domain/services/tool_registry.dart';
import '../../../agent_chat/presentation/widgets/chat_entity_graph_panel.dart';
import '../../../agent_chat/presentation/widgets/chat_message_body.dart';
import '../../../agent_chat/presentation/widgets/deep_research_progress_panel.dart';
import '../../../agent_chat/presentation/widgets/mind_directory_chats_pane.dart';
import '../../../surfaces/memory_surface.dart';
import '../../../agent_chat/presentation/widgets/fallback_notification.dart';
import '../../../agent_chat/presentation/widgets/grounded_answer_block.dart';
import '../../../agent_chat/presentation/widgets/manage_skills_sheet.dart';
import '../../../agent_chat/presentation/widgets/mind_safety_banner.dart';
import '../../../agent_chat/presentation/widgets/chat_model_config_dialog.dart';
import '../../../agent_chat/presentation/widgets/pick_assistant_sheet.dart';
import '../../../agent_chat/presentation/widgets/skill_action_trace_card.dart';
import '../../../agent_chat/presentation/widgets/stick_to_bottom_scroll_controller.dart';
import '../../../reasoning/chat_reasoning_request.dart';
import '../../../reasoning/reasoning_models.dart';
import '../../../reasoning/reasoning_progress_panel.dart';
import '../../../reasoning/google_mobile_action_tools.dart';
import '../../../reasoning/reasoning_tool_loop.dart';
import '../../../services/device_actions_service.dart';
import '../../../bridges/mind_generation_bridge.dart';
import '../../../runtime/fixture/fixture_mind_runtime.dart';
import '../../../runtime/models/capability_models.dart';
import '../../../runtime/ports/operation_log_port.dart';
import '../../application/assistant_runtime_readiness.dart';
import '../../../services/local_runtime_preloader_service.dart';
import '../../../services/model_preload_preferences.dart';
import '../../../services/voice_search_service.dart';
import '../../../intelligence/ai_profile.dart';
import '../../../intelligence/intelligence_providers.dart';
import '../../../intelligence/intelligence_typography.dart';
import '../../../intelligence/profile_customize_sheet.dart';
import '../../../widgets/mind_op_row.dart';
import 'chat_automatic_gate.dart';
import 'model_library_screen.dart';

/// A single bubble in [ChatScreen]'s transcript — the UI-rendering shape
/// (text/isUser/traces/metadata/citations/groundingState/safetyClass), not
/// the persistence shape in `domain/models/chat_models.dart`'s `ChatMessage`
/// (id/conversationId/role/content/toolCalls). The two used to share the name
/// `ChatMessage`, forced apart only by a `hide ChatMessage` in the package
/// barrel. Renamed here (#1673) rather than merged: the fields don't map
/// 1:1, and `chat_models.dart`'s `ChatMessage`/`ChatConversation` have no
/// other caller today, so folding this screen's live, well-tested model into
/// that one would have been a blind, lossy swap.
class AgentChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final List<AgentActionTrace> traces;
  final ChatResponseMetadata? metadata;

  /// Ops this answer was replayed from. See [groundingState].
  final List<GroundedCitation> citations;

  /// Whether [text] is backed by a real logged op. Defaults to
  /// [GroundingState.notApplicable] — most messages (the welcome text, a
  /// navigation confirmation, an error) carry no factual claim to ground.
  final GroundingState groundingState;

  /// The safety banner this answer's capability requires, if any.
  final CapabilitySafetyClass? safetyClass;

  final bool pendingCalendarPermission;

  /// Local inspector run for this assistant bubble, if one was recorded.
  final ChatTurnTrace? turnTrace;

  /// Stage labels from a reasoning pass. Never raw model thoughts.
  final List<ReasoningProgressStep> reasoningSteps;
  final String? reasoningSummary;
  final MindReasoningLevel? reasoningLevel;
  final bool reasoningInProgress;
  final List<ChatHistoryToolCall> reasoningToolCalls;
  final List<String> clarificationCandidates;

  AgentChatMessage({
    required this.text,
    required this.isUser,
    DateTime? timestamp,
    this.traces = const [],
    this.metadata,
    this.citations = const [],
    this.groundingState = GroundingState.notApplicable,
    this.safetyClass,
    this.pendingCalendarPermission = false,
    this.turnTrace,
    this.reasoningSteps = const [],
    this.reasoningSummary,
    this.reasoningLevel,
    this.reasoningInProgress = false,
    this.reasoningToolCalls = const [],
    this.clarificationCandidates = const [],
  }) : timestamp = timestamp ?? DateTime.now();

  ChatHistoryEntry toHistoryEntry() => ChatHistoryEntry(
    text: text,
    isUser: isUser,
    timestamp: timestamp,
    runId: turnTrace?.runId,
    reasoningSummary: isUser ? null : reasoningSummary,
    reasoningLevel: isUser ? null : reasoningLevelStableId(reasoningLevel),
    toolCalls: isUser ? const [] : reasoningToolCalls,
  );

  static AgentChatMessage fromHistoryEntry(
    ChatHistoryEntry entry, {
    ChatTurnTrace? turnTrace,
  }) => AgentChatMessage(
    text: entry.text,
    isUser: entry.isUser,
    timestamp: entry.timestamp,
    turnTrace: turnTrace,
    reasoningSummary: entry.reasoningSummary,
    reasoningLevel: reasoningLevelFromStableId(entry.reasoningLevel),
    reasoningToolCalls: entry.toolCalls,
  );

  AgentChatMessage copyWith({
    String? text,
    List<AgentActionTrace>? traces,
    ChatResponseMetadata? metadata,
    ChatTurnTrace? turnTrace,
    List<ReasoningProgressStep>? reasoningSteps,
    String? reasoningSummary,
    MindReasoningLevel? reasoningLevel,
    bool? reasoningInProgress,
    List<ChatHistoryToolCall>? reasoningToolCalls,
    List<String>? clarificationCandidates,
  }) {
    return AgentChatMessage(
      text: text ?? this.text,
      isUser: isUser,
      timestamp: timestamp,
      traces: traces ?? this.traces,
      metadata: metadata ?? this.metadata,
      citations: citations,
      groundingState: groundingState,
      safetyClass: safetyClass,
      pendingCalendarPermission: pendingCalendarPermission,
      turnTrace: turnTrace ?? this.turnTrace,
      reasoningSteps: reasoningSteps ?? this.reasoningSteps,
      reasoningSummary: reasoningSummary ?? this.reasoningSummary,
      reasoningLevel: reasoningLevel ?? this.reasoningLevel,
      reasoningInProgress: reasoningInProgress ?? this.reasoningInProgress,
      reasoningToolCalls: reasoningToolCalls ?? this.reasoningToolCalls,
      clarificationCandidates:
          clarificationCandidates ?? this.clarificationCandidates,
    );
  }
}

String formatChatTranscript(Iterable<AgentChatMessage> messages) {
  final buffer = StringBuffer('Airo chat transcript');
  for (final message in messages) {
    final text = message.text.trimRight();
    if (text.isEmpty) continue;
    final speaker = message.isUser ? 'User' : 'Airo';
    buffer
      ..writeln()
      ..writeln()
      ..writeln('$speaker:')
      ..write(text);
  }
  return buffer.toString();
}

/// Where the messages on screen are saved.
///
/// Each switch to another chat makes a new one, so a save that is still
/// running keeps writing to the chat it started from.
class _ChatSession {
  _ChatSession({this.id, this.folderId, this.graphKey, this.temporary = false});

  /// Null until the first message is saved, so unused chats leave nothing.
  String? id;

  /// Folder a new chat goes to once it is saved.
  final String? folderId;

  /// Where this chat's in-memory entity graph lives.
  final String? graphKey;

  /// Never written to the chat list, history or turn traces.
  final bool temporary;

  bool deleted = false;

  /// True once the person has sent something here.
  bool used = false;
  List<ChatTranscriptTurn>? savedTurns;
}

/// Agent chat screen
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    this.assistantRuntimeService,
    this.localRuntimePreloader,
    this.skillOrchestrator,
    this.enableAiInitialization = true,
    this.initialMessages,
    this.initialDraft,
    this.initialPinnedPersonaId,
    this.operationLogPort,
    this.calendarService,
    this.pluginCatalog,
    this.pluginInstaller,
    this.workspace,
    this.deepResearchEngine,
    this.generationBridge,
    this.useOnDeviceReasoning,
    this.reasoningDeviceTier,
    this.deviceSignalsProbe,
    this.showBackButton = false,
  });

  /// Whether the chat's own bar starts with a way back to the screen under it.
  final bool showBackButton;

  final AssistantRuntimeService? assistantRuntimeService;
  final LocalRuntimePreloaderService? localRuntimePreloader;
  final AgentSkillOrchestrator? skillOrchestrator;
  final bool enableAiInitialization;
  final List<AgentChatMessage>? initialMessages;
  final String? initialDraft;
  final String? initialPinnedPersonaId;

  /// Grounds skill answers in the log. Defaults to `FixtureMindRuntime().log`
  /// so the surface always has a real, if fixture-backed, log to cite —
  /// swap in `RustMindRuntime().log` once M19 lands the real runtime.
  final OperationLogPort? operationLogPort;
  final CalendarService? calendarService;
  final AgentPluginCatalog? pluginCatalog;
  final RemoteAgentSkillInstaller? pluginInstaller;
  final ChatWorkspaceStore? workspace;
  final DeepResearchEngine? deepResearchEngine;
  final MindGenerationBridge? generationBridge;

  /// Test seam. Production uses [shouldUseOnDeviceReasoning].
  final bool Function()? useOnDeviceReasoning;
  final LlmDeviceTier? reasoningDeviceTier;
  final LlmDeviceSignalsProbe? deviceSignalsProbe;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late TextEditingController _messageController;
  final StickToBottomScrollController _messageScrollController =
      StickToBottomScrollController();

  /// Ticks when the reply being written changes, so only its bubble redraws.
  final ValueNotifier<int> _replyRevision = ValueNotifier<int>(0);

  /// Ticks when the chat list changes, for the list opened over the chat.
  final ValueNotifier<int> _chatListRevision = ValueNotifier<int>(0);
  final List<AgentChatMessage> _messages = [];
  final ChatHistoryStore _chatHistoryStore = ChatHistoryStore();
  late ChatWorkspaceStore _workspace;
  _ChatSession _session = _ChatSession();
  final Map<String, String> _graphKeyByChat = {};
  Future<void> _persistTail = Future<void>.value();

  /// False while the saved chats are still being opened.
  bool _workspaceReady = true;

  /// True from sending until a reply, or its placeholder, is in the list.
  bool _awaitingReply = false;
  String? get _conversationId => _session.id;
  List<MindChatRecord> _chats = const [];
  List<MindChatFolder> _folders = const [];
  static const _desktopBreakpoint = 1024.0;
  static const _activeChatPref = 'airo_mind.active_chat_id';
  final ChatTurnTraceStore _chatTurnTraceStore = ChatTurnTraceStore();
  Timer? _historyPersistTimer;
  bool _historyRestored = false;
  ChatTurnTraceBuilder? _activeTurnBuilder;
  bool _turnFinalized = false;
  int _runSeq = 0;
  final ToolRegistry _toolRegistry = ToolRegistry();
  AgentSkillRegistry _skillRegistry = AgentSkillRegistry();
  late final AgentConnectorRegistry _connectorRegistry;
  final GeminiNanoService _geminiNano = GeminiNanoService();
  final LiteRtLmService _liteRtLm = LiteRtLmService();
  late final AssistantRuntimeService _assistantRuntime;
  late final LocalRuntimePreloaderService _localRuntimePreloader;
  late final MindGenerationBridge _generationBridge;
  LlmDeviceTier _reasoningTier = LlmDeviceTier.large;
  LlmDeviceSignals? _reasoningSignals;
  late AgentSkillOrchestrator _skillOrchestrator;
  late final DeepResearchEngine _deepResearchEngine;
  late final OperationLogPort _operationLogPort;
  final AssistantChatContextBuilder _chatContextBuilder =
      const AssistantChatContextBuilder(maxMessageChars: 1200);
  Map<String, dynamic>? _pendingCalendarEvent;
  Map<String, dynamic>? _pendingLifeTrackWrite;
  ChatEntityGraph _entityGraph = ChatEntityGraph.empty;
  String? _pinnedPersonaId;
  final PinnedPersonaStore _pinnedPersonaStore = PinnedPersonaStore();
  String? _pendingCalendarPermissionPrompt;
  bool _isDeviceSupported = false;
  bool _isGenerating = false;
  bool _isCapturingVoice = false;
  bool _deepResearchEnabled = false;
  PrivacyProfile _researchPrivacy = PrivacyProfile.balanced;
  ResearchSession? _researchSession;
  int _researchEpoch = 0;
  ResearchControl? _researchControl;
  ResearchCheckpoint? _resumableCheckpoint;

  bool get _canChangeResearchPrivacy =>
      !_isGenerating && !(_resumableCheckpoint?.isTerminal == false);

  String get _selectedResearchPrivacyDescription =>
      _resumableCheckpoint?.policy == SearchPolicy.localOnly
      ? 'Restored local-only job: no remote sources.'
      : _privacyDescription(_researchPrivacy);

  String _privacySemanticsDescription(PrivacyProfile profile) {
    if (profile == _researchPrivacy &&
        _resumableCheckpoint?.policy == SearchPolicy.localOnly) {
      return _selectedResearchPrivacyDescription;
    }
    return _privacyDescription(profile);
  }

  final FocusNode _selectedModelBarFocusNode = FocusNode();
  final FocusNode _skillsButtonFocusNode = FocusNode();
  final FocusNode _messageInputFocusNode = FocusNode();
  final FocusNode _sendButtonFocusNode = FocusNode(canRequestFocus: false);

  @override
  void initState() {
    super.initState();
    _pinnedPersonaId = widget.initialPinnedPersonaId;
    _messageController = TextEditingController(text: widget.initialDraft ?? '');
    _connectorRegistry = _buildConnectorRegistry();
    _operationLogPort = widget.operationLogPort ?? FixtureMindRuntime().log;
    _moveComposerCursorToEnd();
    _assistantRuntime =
        widget.assistantRuntimeService ??
        AssistantRuntimeService(
          geminiNano: _geminiNano,
          liteRtLm: _liteRtLm,
          loadAssistantModelLibrary: () =>
              ref.read(assistantModelLibraryProvider.future),
        );
    _generationBridge = widget.generationBridge ?? RustMindGenerationBridge();
    _localRuntimePreloader =
        widget.localRuntimePreloader ??
        LocalRuntimePreloaderService(
          preloadPreferences: SharedPreferencesModelPreloadPreferences(),
          geminiNano: _geminiNano,
          liteRtLm: _liteRtLm,
          loadAssistantModelLibrary: () =>
              ref.read(assistantModelLibraryProvider.future),
          selectedModelId: () => ref.read(selectedAssistantModelIdProvider),
          isGenerationActive: () => _isGenerating,
        );
    _deepResearchEngine =
        widget.deepResearchEngine ??
        LocalDeepResearchEngine(operationLogPort: _operationLogPort);
    _skillOrchestrator =
        widget.skillOrchestrator ?? _buildSkillOrchestrator(_skillRegistry);
    if (widget.skillOrchestrator == null) {
      _loadPersistedSkillRegistry();
    }
    // Add welcome message
    _messages.addAll(
      widget.initialMessages ??
          [
            AgentChatMessage(
              text:
                  'Hi! I can chat, use enabled skills, check your schedule, split bills, draft diet plans, plan routines, and open Airo tools from here.',
              isUser: false,
            ),
          ],
    );
    if (widget.enableAiInitialization) {
      _initializeAI();
      if (widget.initialMessages == null) {
        unawaited(_restoreChatHistory());
      }
    }
    unawaited(_attachReliabilityCheckpoints());
    unawaited(_restorePausedResearch());
    unawaited(initializeLifeTrackStatusConnector());
    unawaited(_loadEntityGraph());
    _workspace = widget.workspace ?? MemoryChatWorkspaceStore();
    if (widget.enableAiInitialization && widget.workspace == null) {
      _workspaceReady = false;
      unawaited(_openDiskWorkspace());
    }
    MindChatMenuActions.attach(
      this,
      newChat: () => unawaited(_startNewChat()),
      exportChat: () => unawaited(_copyTranscript()),
      clearChat: () => unawaited(_confirmClearConversation()),
    );
  }

  Future<void> _attachReliabilityCheckpoints() async {
    try {
      final prefs = await PreferencesStore.create();
      if (!mounted) return;
      _assistantRuntime.attachCheckpointStore(
        PreferencesReliabilityCheckpointStore(prefs),
      );
    } on Object {
      // Prefs I/O must not fail chat (ADR-0024).
    }
  }

  AgentConnectorRegistry _buildConnectorRegistry() {
    final calendar = widget.calendarService ?? createCalendarService();
    final connectors = <AgentConnector>[
      DateTimeConnector(),
      NativeCalendarPermissionConnector(calendar: calendar),
      NativeCalendarConnector(calendar: calendar),
      NativeCreateCalendarEventConnector(),
      ScheduleNotificationConnector(),
      RouteConnector(),
      GuideBreathingConnector(),
      LogReflectionConnector(),
    ];
    final lifeTrackStatusConnector = createLifeTrackStatusConnector();
    if (lifeTrackStatusConnector != null) {
      connectors.add(lifeTrackStatusConnector);
    }
    final lifeTrackRecordConnector = createLifeTrackRecordConnector();
    if (lifeTrackRecordConnector != null) {
      connectors.add(lifeTrackRecordConnector);
    }
    connectors.add(
      ChatEntityGraphConnector(
        graphCoordinator: ref.read(graphWorkflowCoordinatorProvider),
      ),
    );
    return AgentConnectorRegistry(connectors: connectors);
  }

  AgentSkillOrchestrator _buildSkillOrchestrator(AgentSkillRegistry registry) {
    return AgentSkillOrchestrator(
      skillRegistry: registry,
      connectorRegistry: _connectorRegistry,
      modelClient: SelectedRuntimeAgentSkillModelClient(
        runtimeService: _assistantRuntime,
        selectedModelId: () => ref.read(selectedAssistantModelIdProvider),
      ),
      useFallbackModelClient: true,
      preferDeterministicSkills: true,
      operationLogPort: _operationLogPort,
    );
  }

  Future<void> _loadPersistedSkillRegistry() async {
    final registry = await AgentSkillRegistry.loadPersisted();
    if (!mounted) return;
    final storedPin = widget.initialPinnedPersonaId != null
        ? widget.initialPinnedPersonaId
        : await _pinnedPersonaStore.load();
    final pinned = storedPin == null ? null : registry.getById(storedPin);
    final resolved =
        pinned != null &&
            pinned.isPersona &&
            (widget.initialPinnedPersonaId != null || pinned.isEnabled)
        ? storedPin
        : null;
    if (widget.initialPinnedPersonaId == null &&
        storedPin != null &&
        resolved == null) {
      await _pinnedPersonaStore.save(null);
    }
    if (!mounted) return;
    setState(() {
      _skillRegistry = registry;
      _skillOrchestrator = _buildSkillOrchestrator(registry);
      if (widget.initialPinnedPersonaId == null) {
        _pinnedPersonaId = resolved;
      }
    });
  }

  Future<void> _initializeAI() async {
    try {
      // Gemini Nano is an Android/AICore capability. Avoid probing the native
      // channel on desktop and web hosts (including Flutter widget tests),
      // where there is no platform implementation to answer the request.
      // Besides avoiding needless work, this prevents an orphaned timeout
      // timer when a test/widget is torn down before an unsupported channel
      // call completes.
      if (!ref.read(assistantHostAdapterProvider).isAndroidHost) {
        if (mounted) {
          setState(() {
            _isDeviceSupported = false;
          });
        }
        unawaited(_preloadLocalRuntimes());
        return;
      }

      // Check device support
      final isSupported = await _geminiNano.isSupported();

      if (mounted) {
        setState(() {
          _isDeviceSupported = isSupported;
        });
      }

      unawaited(_preloadLocalRuntimes());

      // Show bottom banner popup
      if (mounted) {
        _showBottomBanner();
      }
    } catch (e) {
      debugPrint('Error initializing AI: $e');
    }
  }

  Future<void> _preloadLocalRuntimes() async {
    final report = await _localRuntimePreloader.preloadSelectedModels();
    debugPrint(
      'Local preload completed: '
      '${report.entries.map((entry) => '${entry.runtimeId}:${entry.reason}').join(', ')}',
    );
  }

  void _showBottomBanner() {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              _isDeviceSupported ? Icons.phone_android : Icons.cloud,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _isDeviceSupported
                        ? 'Optimized for Your Device'
                        : 'Choose AI Runtime',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    _isDeviceSupported
                        ? 'On-device AI ready - fast and private'
                        : 'On-device AI is not available here',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
        backgroundColor: _isDeviceSupported
            ? Colors.green.shade700
            : Colors.orange.shade700,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  void dispose() {
    _researchControl?.cancel();
    MindChatMenuActions.detach(this);
    _selectedModelBarFocusNode.dispose();
    _skillsButtonFocusNode.dispose();
    _messageInputFocusNode.dispose();
    _sendButtonFocusNode.dispose();
    _messageScrollController.dispose();
    _replyRevision.dispose();
    _chatListRevision.dispose();
    _localRuntimePreloader.abortPreload();
    unawaited(closeLifeTrackStatusConnector());
    _messageController.dispose();
    if (_isGenerating && !_turnFinalized && _activeTurnBuilder != null) {
      final trace = _finalizeTurn(
        (builder) => builder.abort(reason: ChatTurnStopReason.processKilled),
      );
      if (trace != null && _messages.isNotEmpty && !_messages.last.isUser) {
        _messages[_messages.length - 1] = _messages.last.copyWith(
          turnTrace: trace,
        );
      }
    }
    final hasUnsavedChanges = _historyPersistTimer?.isActive ?? false;
    _historyPersistTimer?.cancel();
    if (hasUnsavedChanges) unawaited(_persistWorkspace());
    if (_historyRestored && !_session.temporary) {
      unawaited(
        _chatHistoryStore.save(
          _messages.map((message) => message.toHistoryEntry()),
        ),
      );
    }
    super.dispose();
  }

  Future<void> _restoreChatHistory() async {
    final history = await _chatHistoryStore.load();
    if (!mounted) return;
    final restored = <AgentChatMessage>[];
    for (final entry in history) {
      ChatTurnTrace? trace;
      final runId = entry.runId;
      if (runId != null && kMindChatTurnInspector) {
        try {
          trace = await _chatTurnTraceStore.byRunId(runId);
        } catch (error) {
          debugPrint('ChatTurnTraceStore load failed: $error');
        }
      }
      restored.add(AgentChatMessage.fromHistoryEntry(entry, turnTrace: trace));
    }
    if (!mounted) return;
    setState(() {
      _historyRestored = true;
      if (restored.isNotEmpty && !_session.used && !_session.temporary) {
        _messages
          ..clear()
          ..addAll(restored);
      }
    });
  }

  void _scheduleHistoryPersist({
    Duration delay = const Duration(milliseconds: 250),
  }) {
    if (!_historyRestored || _session.temporary) return;
    _historyPersistTimer?.cancel();
    _historyPersistTimer = Timer(delay, () {
      if (_session.temporary) return;
      unawaited(
        _chatHistoryStore.save(
          _messages.map((message) => message.toHistoryEntry()),
        ),
      );
      unawaited(_persistWorkspace());
    });
  }

  Future<void> _openDiskWorkspace() async {
    try {
      final store = await openChatWorkspaceStore();
      if (!mounted) return;
      _workspace = store;
      await _restoreFromWorkspace();
    } finally {
      _workspaceReady = true;
    }
    // Messages sent while the saved chats were opening.
    if (mounted && _session.used) _scheduleHistoryPersist();
  }

  Future<void> _restoreFromWorkspace() async {
    final chats = await _workspace.listChats();
    final folders = await _workspace.listFolders();
    if (!mounted) return;
    // Never replace a chat the person already started.
    if (chats.isEmpty || _session.used || _session.temporary) {
      _applyChatList(chats, folders);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_activeChatPref);
    if (id == null || !chats.any((chat) => chat.id == id)) {
      id = chats.first.id;
    }
    final turns = await _workspace.loadTranscript(id);
    if (!mounted) return;
    if (_session.used || _session.temporary) {
      _applyChatList(chats, folders);
      return;
    }
    _session = _sessionForChat(id);
    chatEntityGraphSession.bindConversation(_session.graphKey);
    final graph = await chatEntityGraphSession.ensureLoaded();
    if (!mounted) return;
    _applyChatList(chats, folders);
    _messageScrollController.following.value = true;
    setState(() {
      _entityGraph = graph;
      _historyRestored = true;
      if (turns.isNotEmpty && !_session.used) {
        _messages
          ..clear()
          ..addAll(turns.map(_messageFromTurn));
      }
    });
  }

  _ChatSession _sessionForChat(String id) =>
      _ChatSession(id: id, graphKey: _graphKeyByChat[id] ?? id);

  /// Redraws the list without scheduling another save of the messages.
  void _applyChatList(
    List<MindChatRecord> chats,
    List<MindChatFolder> folders,
  ) {
    _chats = chats;
    _folders = folders;
    if (!mounted) return;
    super.setState(() {});
    _chatListRevision.value++;
  }

  Future<void> _refreshChatList() async {
    final chats = await _workspace.listChats();
    final folders = await _workspace.listFolders();
    _applyChatList(chats, folders);
  }

  String? get _activeFolderId =>
      _session.id == null ? _session.folderId : _folderIdFor(_session.id);

  String? _folderIdFor(String? chatId, [List<MindChatRecord>? chats]) {
    if (chatId == null) return null;
    for (final chat in chats ?? _chats) {
      if (chat.id == chatId) return chat.folderId;
    }
    return null;
  }

  Future<void> _loadEphemeralGraphForActiveConversation() async {
    chatEntityGraphSession.bindConversation(_session.graphKey);
    final graph = await chatEntityGraphSession.ensureLoaded();
    if (mounted) setState(() => _entityGraph = graph);
  }

  Future<void> _persistWorkspace() {
    final session = _session;
    if (session.temporary || !_workspaceReady) return Future<void>.value();
    final turns = _messages
        .where((message) => message.text.trim().isNotEmpty)
        .map(_turnFromMessage)
        .toList(growable: false);
    if (session.id == null && turns.every((turn) => !turn.isUser)) {
      return Future<void>.value();
    }
    // One save at a time, so two quick saves cannot create two chats.
    final save = _persistTail.then((_) => _saveTurns(session, turns));
    _persistTail = save.then<void>((_) {}, onError: (_, _) {});
    return save;
  }

  Future<void> _saveTurns(
    _ChatSession session,
    List<ChatTranscriptTurn> turns,
  ) async {
    if (session.deleted || _sameTurns(session.savedTurns, turns)) return;
    var id = session.id;
    if (id == null) {
      id = await _workspace.createChat(folderId: session.folderId);
      session.id = id;
      final graphKey = session.graphKey;
      if (graphKey != null) _graphKeyByChat[id] = graphKey;
    }
    await _workspace.replaceTranscript(id, turns);
    session.savedTurns = turns;
    // Ephemeral add-on graphs are not persisted to workspace storage (§8).
    if (identical(session, _session)) await _rememberActiveChat(id);
    await _refreshChatList();
  }

  static bool _sameTurns(
    List<ChatTranscriptTurn>? saved,
    List<ChatTranscriptTurn> turns,
  ) {
    if (saved == null || saved.length != turns.length) return false;
    for (var i = 0; i < turns.length; i++) {
      if (saved[i].text != turns[i].text ||
          saved[i].role != turns[i].role ||
          saved[i].runId != turns[i].runId) {
        return false;
      }
    }
    return true;
  }

  Future<void> _rememberActiveChat(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeChatPref, id);
    } on Object {
      // Tests without a mock still persist the transcript in-memory.
    }
  }

  /// A reply is written into the chat on screen, so leaving waits for it.
  /// Deep Research is the exception: it stops when the chat changes.
  bool _canLeaveChat() {
    if (_researchControl != null || (!_isGenerating && !_awaitingReply)) {
      return true;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Wait for this reply to finish first.')),
    );
    return false;
  }

  Future<void> _switchSession(
    _ChatSession session, [
    List<AgentChatMessage> messages = const [],
  ]) async {
    final previous = _session;
    if (previous.temporary && previous.graphKey != null) {
      chatEntityGraphSession.clearConversation(previous.graphKey!);
    }
    _session = session;
    _pendingCalendarEvent = null;
    _pendingLifeTrackWrite = null;
    _pendingCalendarPermissionPrompt = null;
    _resetResearchUi();
    _messageScrollController.following.value = true;
    setState(() {
      _messages
        ..clear()
        ..addAll(messages);
    });
    _chatListRevision.value++;
    await _loadEphemeralGraphForActiveConversation();
  }

  Future<void> _startNewChat({String? folderId, bool temporary = false}) async {
    if (!_canLeaveChat()) return;
    // Leaving a temporary chat has nothing to save.
    unawaited(_persistWorkspace());
    await _switchSession(
      _ChatSession(
        folderId: temporary ? null : folderId ?? _activeFolderId,
        graphKey: newChatId(),
        temporary: temporary,
      ),
    );
  }

  Future<void> _createFolder(String name) async {
    await _workspace.createFolder(name);
    await _refreshChatList();
  }

  Future<void> _setFolderPlugins(
    String folderId,
    List<String> pluginIds,
  ) async {
    MindChatFolder? current;
    for (final folder in _folders) {
      if (folder.id == folderId) current = folder;
    }
    if (current == null) return;
    await _workspace.updateFolder(current.copyWith(pluginIds: pluginIds));
    await _refreshChatList();
  }

  Future<void> _openChat(String id) async {
    if (id == _conversationId || !_canLeaveChat()) return;
    await _persistWorkspace();
    final turns = await _workspace.loadTranscript(id);
    if (!mounted || !_canLeaveChat()) return;
    unawaited(_rememberActiveChat(id));
    await _switchSession(
      _sessionForChat(id),
      turns.map(_messageFromTurn).toList(growable: false),
    );
  }

  Future<void> _moveChat(String chatId, String? folderId) async {
    await _persistWorkspace();
    await _workspace.moveChatToFolder(chatId, folderId);
    await _refreshChatList();
    if (chatId == _conversationId) {
      await _loadEphemeralGraphForActiveConversation();
    }
  }

  Future<void> _renameChat(String chatId, String title) async {
    await _workspace.renameChat(chatId, title);
    await _refreshChatList();
  }

  Future<void> _pinChat(String chatId, bool pinned) async {
    await _workspace.setChatPinned(chatId, pinned: pinned);
    await _refreshChatList();
  }

  Future<void> _renameFolder(String folderId, String name) async {
    for (final folder in _folders) {
      if (folder.id != folderId) continue;
      await _workspace.updateFolder(folder.copyWith(name: name));
      await _refreshChatList();
      return;
    }
  }

  Future<void> _deleteFolder(String folderId) async {
    await _workspace.deleteFolder(folderId);
    await _refreshChatList();
  }

  Future<void> _removeChat(String id) async {
    final wasActive = id == _conversationId;
    if (wasActive && !_canLeaveChat()) return;
    final folderId = _folderIdFor(id);
    chatEntityGraphSession.clearConversation(_graphKeyByChat.remove(id) ?? id);
    if (wasActive) {
      _session.deleted = true;
      await _switchSession(
        _ChatSession(folderId: folderId, graphKey: newChatId()),
      );
    } else if (_session.temporary) {
      // The restore copy still holds the last saved chat, which may be this
      // one, and nothing overwrites it during a temporary chat.
      await _chatHistoryStore.clear();
    }
    // A save that already started must finish before the files go.
    await _persistTail;
    await _workspace.deleteChat(id);
    await _refreshChatList();
  }

  void _openChatList() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(_persistWorkspace());
    unawaited(
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close chats',
        transitionDuration: const Duration(milliseconds: 220),
        transitionBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
          child: child,
        ),
        pageBuilder: (dialogContext, _, _) => Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: (MediaQuery.sizeOf(dialogContext).width * 0.88).clamp(
              0,
              360,
            ),
            child: Material(
              child: SafeArea(
                child: ValueListenableBuilder<int>(
                  valueListenable: _chatListRevision,
                  builder: (_, _, _) => _buildChatsPane(
                    close: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The chat list. [close] is set when it is open over the chat, and runs
  /// before anything that shows a different chat.
  Widget _buildChatsPane({VoidCallback? close}) {
    void leave(VoidCallback action) {
      close?.call();
      action();
    }

    return MindDirectoryChatsPane(
      compact: close != null,
      directory: _entityGraph,
      chats: _chats,
      folders: _folders,
      activeChatId: _conversationId,
      activeFolderId: _activeFolderId,
      onOpenChat: (id) => leave(() => unawaited(_openChat(id))),
      onNewChat: () => leave(() => unawaited(_startNewChat())),
      onTemporaryChat: () =>
          leave(() => unawaited(_startNewChat(temporary: true))),
      onSearch: (query) => _workspace.searchChats(query),
      onOpenMemory: () => leave(_openMemoryGraph),
      onCreateFolder: (name) => unawaited(_createFolder(name)),
      onRenameFolder: (id, name) => unawaited(_renameFolder(id, name)),
      onDeleteFolder: (id) => unawaited(_deleteFolder(id)),
      onMoveChat: (chatId, folderId) => unawaited(_moveChat(chatId, folderId)),
      onRenameChat: (id, title) => unawaited(_renameChat(id, title)),
      onPinChat: (id, pinned) => unawaited(_pinChat(id, pinned)),
      onRemoveChat: (id) => unawaited(_removeChat(id)),
      onNewChatInFolder: (folderId) =>
          leave(() => unawaited(_startNewChat(folderId: folderId))),
      onSetFolderPlugins: (folderId, pluginIds) =>
          unawaited(_setFolderPlugins(folderId, pluginIds)),
      onBrowseAddOns: () => leave(_openAddOns),
      pluginOptions: _folderPluginOptions,
    );
  }

  Widget _buildTemporaryChatBar() {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('agent_chat_temporary_bar'),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Row(
        children: [
          Icon(
            Icons.timer_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Temporary chat. It is not saved to your chats.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          TextButton(
            key: const Key('agent_chat_temporary_exit'),
            onPressed: () => unawaited(_startNewChat()),
            child: const Text('End'),
          ),
        ],
      ),
    );
  }

  void _openMemoryGraph() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => MemorySurface(
          runtime: FixtureMindRuntime(),
          contextId: 'kneesurgery2026',
          directory: _entityGraph,
          chats: _chats,
          folders: _folders,
          activeChatId: _conversationId,
          onBack: () => Navigator.of(context).pop(),
          onOpenChat: (id) {
            Navigator.of(context).pop();
            unawaited(_openChat(id));
          },
          onNewChat: () {
            Navigator.of(context).pop();
            unawaited(_startNewChat());
          },
          onCreateFolder: (name) => unawaited(_createFolder(name)),
          onMoveChat: (chatId, folderId) =>
              unawaited(_moveChat(chatId, folderId)),
          onRemoveChat: (id) => unawaited(_removeChat(id)),
          onNewChatInFolder: (folderId) =>
              unawaited(_startNewChat(folderId: folderId)),
          onSetFolderPlugins: (folderId, pluginIds) =>
              unawaited(_setFolderPlugins(folderId, pluginIds)),
          onBrowseAddOns: _openAddOns,
          pluginOptions: _folderPluginOptions,
        ),
      ),
    );
  }

  ChatTranscriptTurn _turnFromMessage(AgentChatMessage message) =>
      ChatTranscriptTurn(
        role: message.isUser ? 'user' : 'assistant',
        text: message.text,
        createdAt: message.timestamp,
        runId: message.turnTrace?.runId,
      );

  AgentChatMessage _messageFromTurn(ChatTranscriptTurn turn) =>
      AgentChatMessage(
        text: turn.text,
        isUser: turn.isUser,
        timestamp: turn.createdAt,
      );

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _scheduleHistoryPersist();
  }

  void _moveComposerCursorToEnd() {
    _messageController.selection = TextSelection.collapsed(
      offset: _messageController.text.length,
    );
  }

  void _restoreComposerFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _messageInputFocusNode.requestFocus();
      _moveComposerCursorToEnd();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Map<String, String>>(intelligenceOverridesProvider, (
      previous,
      next,
    ) {
      final catalog = ref.read(intelligenceCatalogProvider);
      final readiness = const AiProfileResolver().resolve(
        AiProfile.generalChat,
        catalog,
        overrides: next,
      );
      final model = readiness.slots.first.selection.model;
      if (model == null || !model.isDownloaded) return;
      final id = assistantModelIdForOfflineModel(model.id);
      if (ref.read(selectedAssistantModelIdProvider) == id) return;
      unawaited(ref.read(selectedAssistantModelIdProvider.notifier).select(id));
    });

    final selectedAssistantModelId = ref.watch(
      selectedAssistantModelIdProvider,
    );

    if (selectedAssistantModelId == null) {
      final library = ref.watch(assistantModelLibraryProvider);
      return library.when(
        loading: () => const AiroResponsiveScaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => AiroResponsiveScaffold(
          appBar: AppBar(title: const Text('AI Chat')),
          errorMessage: error.toString(),
          onRetry: () => ref.invalidate(assistantModelLibraryProvider),
          body: const SizedBox.shrink(),
        ),
        data: (state) => ChatAutomaticGate(
          library: state,
          onModelSelected: _selectAssistantModel,
          onOpenModelManager: _openModelManager,
        ),
      );
    }

    // A persisted selection must not make an unavailable local runtime look
    // active. This can happen after an app update, model removal, or when a
    // device exposes the LiteRT channel without a configured model path. Let
    // the model picker explain the required setup instead of showing a stale
    // "model on device" chat surface.
    final library = ref.watch(assistantModelLibraryProvider);
    final selectedCandidate = library.maybeWhen(
      data: (state) => state.candidateById(selectedAssistantModelId),
      orElse: () => null,
    );
    if (library.hasValue &&
        (selectedCandidate == null ||
            (selectedCandidate.local && !selectedCandidate.available))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref.read(selectedAssistantModelIdProvider);
        if (current == selectedAssistantModelId) {
          unawaited(
            ref.read(selectedAssistantModelIdProvider.notifier).select(null),
          );
        }
      });
      return const AiroResponsiveScaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // No AppBar: the model bar below is the chat's one header.
    final colorScheme = Theme.of(context).colorScheme;
    final readiness = ref.watch(assistantRuntimeReadinessProvider);
    final canSend = readiness.canSend && !_isGenerating && !_awaitingReply;
    final session = _personaSession;
    return AiroResponsiveScaffold(
      backgroundColor: Colors.transparent,
      // Chat owns its chrome; extra scaffold padding on a Retina window
      // was clipping the linked-memory strip by a couple of pixels.
      padding: EdgeInsets.zero,
      useResponsiveCenter: false,
      body: SafeArea(
        left: false,
        right: false,
        bottom: false,
        child: ref
            .read(assistantHostAdapterProvider)
            .wrapWithDictionarySelection(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= _desktopBreakpoint;
                  final transcript = Column(
                    children: [
                      _buildSelectedModelBar(
                        selectedAssistantModelId,
                        showChatsButton: !wide,
                      ),
                      if (_session.temporary) _buildTemporaryChatBar(),
                      if (session.isPinned) _buildPinnedAssistantBar(session),
                      if (!wide) ChatEntityGraphPanel(graph: _entityGraph),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildMessageList(),
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: _buildJumpToLatest(),
                            ),
                          ],
                        ),
                      ),
                      if (_researchSession != null)
                        DeepResearchProgressPanel(
                          session: _researchSession!,
                          onPause: _researchSession!.isPaused
                              ? null
                              : _researchControl?.pause,
                          onResume: _researchSession!.isPaused
                              ? (_researchControl?.resume ??
                                    _resumePersistedResearch)
                              : null,
                          onCancel: _researchControl?.cancel,
                        ),
                      Container(
                        padding: AiroSpacing.paddingMd,
                        decoration: BoxDecoration(
                          color: colorScheme.surface.withValues(alpha: 0.34),
                          border: Border(
                            top: BorderSide(color: colorScheme.outlineVariant),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_deepResearchEnabled) ...[
                              Semantics(
                                container: true,
                                label: 'Research privacy profile',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Research privacy',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelMedium,
                                    ),
                                    const SizedBox(height: AiroSpacing.xs),
                                    Wrap(
                                      spacing: AiroSpacing.sm,
                                      runSpacing: AiroSpacing.xs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        for (final profile
                                            in PrivacyProfile.values)
                                          MergeSemantics(
                                            child: Semantics(
                                              hint:
                                                  _privacySemanticsDescription(
                                                    profile,
                                                  ),
                                              child: ChoiceChip(
                                                key: Key(
                                                  'agent_chat_research_privacy_'
                                                  '${profile.name}',
                                                ),
                                                label: Text(
                                                  _privacyLabel(profile),
                                                ),
                                                selected:
                                                    _researchPrivacy == profile,
                                                onSelected:
                                                    _canChangeResearchPrivacy
                                                    ? (_) {
                                                        setState(() {
                                                          _researchPrivacy =
                                                              profile;
                                                        });
                                                      }
                                                    : null,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: AiroSpacing.xs),
                                    Text(
                                      _selectedResearchPrivacyDescription,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AiroSpacing.sm),
                            ],
                            _buildComposerControls(canSend),
                          ],
                        ),
                      ),
                    ],
                  );
                  if (!wide) return transcript;
                  return Row(
                    children: [
                      SizedBox(width: 260, child: _buildChatsPane()),
                      const VerticalDivider(width: 1),
                      Expanded(child: transcript),
                    ],
                  );
                },
              ),
            ),
      ),
    );
  }

  Widget _buildMessageList() {
    final waiting =
        _awaitingReply && _messages.isNotEmpty && _messages.last.isUser;
    final trailing = waiting || _shouldShowPromptSuggestions;
    return NotificationListener<ScrollNotification>(
      onNotification: _messageScrollController.handleNotification,
      child: ListView.builder(
        key: const Key('agent_chat_message_list'),
        controller: _messageScrollController,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        itemCount: _messages.length + (trailing ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _messages.length) {
            return waiting ? _buildWaitingBubble() : _buildSamplePrompts();
          }
          if (!_isGenerating || index != _messages.length - 1) {
            return _buildMessage(_messages[index], index);
          }
          return ValueListenableBuilder<int>(
            valueListenable: _replyRevision,
            builder: (_, _, _) => index < _messages.length
                ? _buildMessage(_messages[index], index)
                : const SizedBox.shrink(),
          );
        },
      ),
    );
  }

  /// Shown while Airo works out how to answer, before the reply starts.
  Widget _buildWaitingBubble() => Align(
    alignment: Alignment.centerLeft,
    child: _bubble(isUser: false, child: const ChatThinkingIndicator()),
  );

  Widget _bubble({required bool isUser, required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isUser
            ? colorScheme.primary.withValues(alpha: 0.16)
            : colorScheme.surface.withValues(alpha: 0.72),
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }

  Widget _buildJumpToLatest() => ValueListenableBuilder<bool>(
    valueListenable: _messageScrollController.following,
    builder: (_, following, _) => following || _shouldShowPromptSuggestions
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IconButton.filledTonal(
              key: const Key('agent_chat_jump_to_latest'),
              tooltip: 'Jump to latest',
              onPressed: _scrollMessagesToLatest,
              icon: const Icon(Icons.arrow_downward, size: 20),
            ),
          ),
  );

  MindChatFolder? get _activeFolder {
    final id = _activeFolderId;
    if (id == null) return null;
    for (final folder in _folders) {
      if (folder.id == id) return folder;
    }
    return null;
  }

  String? get _effectivePersonaId {
    final folder = _activeFolder;
    if (folder != null) {
      for (final pluginId in folder.pluginIds) {
        final skill = _skillRegistry.getById(pluginId);
        if (skill != null && skill.isPersona) return pluginId;
      }
    }
    return _pinnedPersonaId;
  }

  List<MindFolderPluginOption> get _folderPluginOptions => [
    for (final skill in _skillRegistry.getAllSkills())
      if (skill.isPersona || skill.isGenerativePlugin)
        MindFolderPluginOption(
          id: skill.id,
          name: skill.name,
          description: skill.description,
        ),
  ];

  PersonaSession get _personaSession => PersonaSession(
    pinned: _effectivePersonaId == null
        ? null
        : _skillRegistry.getById(_effectivePersonaId!),
  );

  Widget _buildPinnedAssistantBar(PersonaSession session) {
    final persona = session.pinned!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            key: const Key('agent_chat_pinned_assistant_label'),
            'Assistant: ${persona.name}',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          MindSafetyBanner(safetyClass: session.safetyClass),
        ],
      ),
    );
  }

  bool get _shouldShowPromptSuggestions {
    return !_messages.any((message) => message.isUser);
  }

  Future<void> _captureVoice() async {
    final service = ref.read(voiceSearchServiceProvider);
    if (_isCapturingVoice) {
      await service.stopListening();
      if (mounted) setState(() => _isCapturingVoice = false);
      return;
    }

    setState(() => _isCapturingVoice = true);
    VoiceSearchResult result;
    try {
      result = await service.startListening();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isCapturingVoice = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Voice input failed. $error')));
      return;
    }
    if (!mounted) return;
    setState(() => _isCapturingVoice = false);
    if (result.isSuccess && result.text != null) {
      _messageController
        ..text = result.text!
        ..selection = TextSelection.collapsed(offset: result.text!.length);
      _messageInputFocusNode.requestFocus();
      return;
    }
    if (result.errorMessage != null && result.errorMessage!.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.errorMessage!)));
    }
  }

  Widget _buildSelectedModelBar(
    String selectedModelId, {
    required bool showChatsButton,
  }) {
    final library = ref.watch(assistantModelLibraryProvider);
    final readiness = ref.watch(assistantRuntimeReadinessProvider);

    return library.maybeWhen(
      data: (state) {
        final candidate = state.candidateById(selectedModelId);
        final label = candidate?.name ?? 'Selected model';
        final runtime = candidate?.runtime ?? selectedModelId;
        final percent = (readiness.progress * 100).clamp(0, 100).round();
        final stats = _assistantRuntime.lastGenerationStats;
        final tok = stats != null && stats.tokensPerSecond > 0
            ? ' · ${stats.tokensPerSecond.toStringAsFixed(0)} TOK/S'
            : '';
        final isLocal = candidate?.local != false;
        final statusLine = readiness.canSend
            ? '${isLocal ? 'NO NETWORK' : runtime}$tok'
            : '${readiness.label} · $percent%';

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: const BoxDecoration(
            color: MindPalette.surface,
            border: Border(bottom: BorderSide(color: MindPalette.grid)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final identity = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('AUTOMATIC', style: IntelligenceTypography.status()),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: MindPalette.ink,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        statusLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: MindPalette.local,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  );
                  final actions = Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      IconButton(
                        key: const Key('agent_chat_assistants_button'),
                        tooltip: _personaSession.pinned?.name ?? 'Assistants',
                        onPressed: _showPickAssistant,
                        icon: Icon(
                          _personaSession.isPinned
                              ? Icons.badge
                              : Icons.badge_outlined,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        focusNode: _selectedModelBarFocusNode,
                        tooltip: 'Customize',
                        onPressed: _openChatCustomize,
                        icon: const Icon(Icons.tune, size: 20),
                      ),
                      IconButton(
                        key: const Key('agent_chat_model_config_button'),
                        tooltip: 'Model config',
                        onPressed: _openModelConfig,
                        icon: const Icon(Icons.settings_outlined, size: 20),
                      ),
                      IconButton(
                        key: const Key('agent_chat_copy_transcript_button'),
                        tooltip: 'Copy transcript',
                        onPressed: _messages.isEmpty ? null : _copyTranscript,
                        icon: const Icon(Icons.ios_share_outlined, size: 20),
                      ),
                      IconButton(
                        key: const Key('agent_chat_clear_conversation_button'),
                        tooltip: 'Clear chat',
                        onPressed: _messages.isEmpty || _isGenerating
                            ? null
                            : _confirmClearConversation,
                        icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                      ),
                    ],
                  );
                  if (constraints.maxWidth < 600) {
                    return _buildCompactModelBar(
                      label: label,
                      statusLine: statusLine,
                      isLocal: isLocal,
                    );
                  }
                  final identityRow = Row(
                    children: [
                      if (widget.showBackButton) const BackButton(),
                      if (showChatsButton) _buildChatsButton(),
                      MindPresencePip(isLocal: isLocal),
                      const SizedBox(width: AiroSpacing.sm),
                      Expanded(child: identity),
                    ],
                  );
                  return Row(
                    children: [
                      Expanded(child: identityRow),
                      actions,
                    ],
                  );
                },
              ),
              if (!readiness.canSend && readiness.progress > 0) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: readiness.progress.clamp(0.0, 1.0),
                ),
              ],
              if (!readiness.canSend &&
                  readiness.phase ==
                      AssistantRuntimeReadinessPhase.blocked) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _openChatCustomize,
                      child: const Text('Customize'),
                    ),
                    FilledButton(
                      onPressed: () {
                        unawaited(
                          ref
                              .read(assistantRuntimeReadinessProvider.notifier)
                              .refresh(),
                        );
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
      orElse: () => widget.showBackButton
          ? const Align(alignment: Alignment.centerLeft, child: BackButton())
          : const SizedBox.shrink(),
    );
  }

  /// One-row version of the bar for phones, so the chat gets the height.
  ///
  /// The chat list and a new chat are one tap away, and tapping the model name
  /// changes the model. The rest is in a labelled menu.
  Widget _buildCompactModelBar({
    required String label,
    required String statusLine,
    required bool isLocal,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final hasMessages = _messages.isNotEmpty;
    return Row(
      children: [
        if (widget.showBackButton) const BackButton(),
        _buildChatsButton(),
        Expanded(
          child: Tooltip(
            message: 'Customize',
            child: InkWell(
              focusNode: _selectedModelBarFocusNode,
              onTap: _openChatCustomize,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelLarge?.copyWith(
                              color: MindPalette.ink,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.expand_more,
                          size: 18,
                          color: MindPalette.ink,
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        MindPresencePip(isLocal: isLocal),
                        Text(
                          statusLine,
                          style: textTheme.labelSmall?.copyWith(
                            color: MindPalette.local,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('agent_chat_new_chat_button'),
          tooltip: 'New chat',
          onPressed: () => unawaited(_startNewChat()),
          icon: const Icon(Icons.edit_square, size: 20),
        ),
        PopupMenuButton<VoidCallback>(
          key: const Key('agent_chat_more_button'),
          tooltip: 'More chat options',
          icon: const Icon(Icons.more_vert, size: 20),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
              key: const Key('agent_chat_temporary_button'),
              value: () => unawaited(_startNewChat(temporary: true)),
              child: const Text('Temporary chat'),
            ),
            PopupMenuItem(
              key: const Key('agent_chat_assistants_button'),
              value: _showPickAssistant,
              child: Text(_personaSession.pinned?.name ?? 'Assistants'),
            ),
            PopupMenuItem(
              key: const Key('agent_chat_model_config_button'),
              value: _openModelConfig,
              child: const Text('Model config'),
            ),
            PopupMenuItem(
              key: const Key('agent_chat_copy_transcript_button'),
              enabled: hasMessages,
              value: _copyTranscript,
              child: const Text('Copy transcript'),
            ),
            PopupMenuItem(
              key: const Key('agent_chat_clear_conversation_button'),
              enabled: hasMessages && !_isGenerating,
              value: _confirmClearConversation,
              child: const Text('Clear chat'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildChatsButton() => IconButton(
    key: const Key('agent_chat_chats_button'),
    tooltip: 'Chats',
    onPressed: _openChatList,
    icon: const Icon(Icons.menu, size: 20),
  );

  Widget _buildSamplePrompts() {
    final session = _personaSession;
    final personaPrompts = session.starterPrompts;
    if (personaPrompts.isNotEmpty) {
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              'Try a prompt',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final prompt in personaPrompts)
                ActionChip(
                  key: Key('persona_starter_${prompt.hashCode}'),
                  label: Text(prompt),
                  onPressed: () {
                    _messageController.text = prompt;
                    _sendMessage();
                  },
                ),
            ],
          ),
        ],
      );
    }
    final policy = ref.watch(assistantSurfacePolicyProvider);
    final prompts = _toolRegistry.getSkillCards(policy: policy);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            'Try a prompt',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: prompts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final prompt = prompts[index];
              final color = _colorForSkill(prompt.key);

              return ActionChip(
                avatar: Icon(_iconForSkill(prompt.iconKey), size: 18),
                label: Text(prompt.title),
                side: BorderSide(color: color.withValues(alpha: 0.35)),
                backgroundColor: color.withValues(alpha: 0.08),
                onPressed: () {
                  if (prompt.key == 'add_ons') {
                    _openAddOns();
                    return;
                  }
                  _messageController.text = _promptForSkill(prompt);
                  _restoreComposerFocus();
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Future<bool> _handleParsedIntent(Intent intent) async {
    if (intent.type == IntentType.unknown) {
      return false;
    }

    if (intent.type == IntentType.boredom) {
      _handleBoredom();
      return true;
    }

    if (intent.type == IntentType.createDietPlan) {
      return false;
    }

    final toolResult = await _toolRegistry.executeIntent(intent);
    if (toolResult.isError) {
      return false;
    }

    setState(() {
      _messages.add(AgentChatMessage(text: toolResult.message, isUser: false));
    });
    _scrollMessagesToLatest();

    if (toolResult.shouldNavigate && mounted) {
      context.go(toolResult.route!, extra: toolResult.parameters);
    }
    return true;
  }

  /// True for the empty reply bubble that stands in until the first words.
  bool _isAwaitingReply(AgentChatMessage message, int index) =>
      _isGenerating &&
      !message.isUser &&
      index == _messages.length - 1 &&
      message.text.trim().isEmpty;

  Widget _buildMessage(AgentChatMessage message, int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final maxWidth =
        MediaQuery.of(context).size.width *
        // Never depends on details that arrive with the end of a reply, or the
        // finished text would re-wrap.
        (message.isUser ? 0.75 : 0.86);
    final canCopy = message.text.trim().isNotEmpty;

    return Align(
      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: message.isUser
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (!message.isUser)
              MindSafetyBanner(safetyClass: message.safetyClass),
            if (message.traces.isNotEmpty)
              SkillActionTraceCard(traces: message.traces),
            if (!message.isUser)
              ReasoningProgressPanel(
                steps: message.reasoningSteps,
                inProgress: message.reasoningInProgress,
                summary: message.reasoningSummary,
              ),
            _bubble(
              isUser: message.isUser,
              child: _isAwaitingReply(message, index)
                  ? const ChatThinkingIndicator()
                  : ChatMessageBody(
                      // Models often end on blank lines, which would show as
                      // an empty strip at the bottom of the bubble.
                      text: message.text.trimRight(),
                      color: colorScheme.onSurface,
                      onCopyCode: _copyMessageText,
                      streaming:
                          _isGenerating &&
                          !message.isUser &&
                          index == _messages.length - 1,
                    ),
            ),
            if (canCopy)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('agent_chat_message_actions_$index'),
                    tooltip: 'Copy message',
                    onPressed: () => _copyMessageText(message.text),
                    icon: const Icon(Icons.copy_all, size: 18),
                    visualDensity: VisualDensity.compact,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  if (!message.isUser)
                    IconButton(
                      tooltip: 'Read message aloud',
                      onPressed: () => _readMessageAloud(message.text),
                      icon: const Icon(Icons.volume_up_outlined, size: 18),
                      visualDensity: VisualDensity.compact,
                      color: colorScheme.onSurfaceVariant,
                    ),
                ],
              ),
            if (!message.isUser && message.clarificationCandidates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final id in message.clarificationCandidates)
                      ActionChip(
                        key: Key('reasoning_clarify_$id'),
                        label: Text(labelForClarificationCapability(id)),
                        onPressed: _isGenerating
                            ? null
                            : () {
                                _messageController.text =
                                    followUpForClarificationCapability(id);
                                _sendMessage();
                              },
                      ),
                  ],
                ),
              ),
            if (!message.isUser &&
                !(_isGenerating && index == _messages.length - 1) &&
                (message.metadata != null || message.turnTrace != null))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('agent_chat_metadata_button'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _showMetadataSheet(message),
                    icon: const Icon(Icons.query_stats, size: 16),
                    label: Text(
                      chatTurnInspectorSummary(
                        turnTrace: message.turnTrace,
                        metadata: message.metadata,
                      ),
                    ),
                  ),
                ),
              ),
            if (!message.isUser && message.pendingCalendarPermission)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton(
                  key: const Key('allow_calendar_access'),
                  onPressed: _allowCalendarAccess,
                  child: const Text('Allow Calendar Access'),
                ),
              ),
            if (!message.isUser)
              GroundedAnswerBlock(
                state: message.groundingState,
                citations: message.citations,
                onCitationTap: _showCitationSheet,
              ),
          ],
        ),
      ),
    );
  }

  /// Resolves a `GROUNDED IN` chip against the real log — rule R02, a
  /// context tag is never decorative. Shows the op the answer was replayed
  /// from rather than trusting the citation's own copy of that data.
  Future<void> _showCitationSheet(GroundedCitation citation) async {
    final op = await _operationLogPort.bySequence(citation.opSequence);
    if (!mounted) return;
    if (op == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Op ${citation.opSequence} no longer resolves.'),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: MindOpRow(op: op),
        ),
      ),
    );
  }

  Future<void> _copyMessageText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Message copied')));
  }

  Future<void> _copyTranscript() async {
    final transcript = formatChatTranscript(_messages);
    await Clipboard.setData(ClipboardData(text: transcript));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Transcript copied')));
  }

  Future<void> _readMessageAloud(String text) async {
    final started = await ref
        .read(assistantHostAdapterProvider)
        .speakAloud(text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          started
              ? 'Reading message aloud'
              : 'Read aloud is unavailable on this device.',
        ),
      ),
    );
  }

  Future<void> _confirmClearConversation() => _clearConversation(confirm: true);

  Future<void> _clearConversation({required bool confirm}) async {
    if (confirm) {
      final shouldClear = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clear conversation?'),
          content: const Text(
            'This removes the visible chat from this device. It will not delete downloaded models or settings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Clear chat'),
            ),
          ],
        ),
      );
      if (shouldClear != true || !mounted) return;
    }
    _resetResearchUi();
    setState(() {
      _messages.clear();
    });
    await _chatHistoryStore.clear();
    try {
      await _chatTurnTraceStore.clear();
    } catch (error) {
      debugPrint('ChatTurnTraceStore clear failed: $error');
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Conversation cleared')));
  }

  Future<void> _sendMessage() async {
    final message = _messageController.text.trim();
    if (message.isEmpty || _awaitingReply || _isGenerating) {
      return;
    }

    if (!ref.read(assistantRuntimeReadinessProvider).canSend) {
      return;
    }

    final safety = SafetyGuardrails.withDefaults(
      profile: ref.read(assistantHostAdapterProvider).safetyProfile,
    );
    final safetyResult = safety.checkInput(message);
    if (safetyResult.isErr) {
      setState(() {
        _messages.add(
          AgentChatMessage(
            text:
                safetyResult.getErrorOrNull()?.toString() ??
                'This request was blocked by the selected safety profile.',
            isUser: false,
          ),
        );
      });
      return;
    }

    _messageController.clear();
    _restoreComposerFocus();

    // Add user message
    _session.used = true;
    setState(() {
      _messages.add(AgentChatMessage(text: message, isUser: true));
      _awaitingReply = true;
    });
    _scrollMessagesToLatest();
    try {
      await _answer(message);
    } finally {
      if (mounted) {
        setState(() => _awaitingReply = false);
      } else {
        _awaitingReply = false;
      }
    }
  }

  Future<void> _answer(String message) async {
    await _ingestChatEntities(message);

    if (_deepResearchEnabled) {
      await _runDeepResearch(message);
      return;
    }

    final pendingLifeTrackWrite = _pendingLifeTrackWrite;
    if (pendingLifeTrackWrite != null && _isCalendarConfirmation(message)) {
      _pendingLifeTrackWrite = null;
      await _savePendingLifeTrack(pendingLifeTrackWrite);
      return;
    }
    if (pendingLifeTrackWrite != null && _isCalendarRejection(message)) {
      _pendingLifeTrackWrite = null;
      setState(() {
        _messages.add(
          AgentChatMessage(
            text: 'Okay, I will not store that journey on this device.',
            isUser: false,
          ),
        );
      });
      return;
    }

    final pendingCalendarEvent = _pendingCalendarEvent;
    if (pendingCalendarEvent != null && _isCalendarConfirmation(message)) {
      _pendingCalendarEvent = null;
      await _createPendingCalendarEvent(pendingCalendarEvent);
      return;
    }
    if (pendingCalendarEvent != null && _isCalendarRejection(message)) {
      _pendingCalendarEvent = null;
      setState(() {
        _messages.add(
          AgentChatMessage(
            text:
                'Okay, I will keep it as an Airo notification and will not add it to Calendar.',
            isUser: false,
          ),
        );
      });
      return;
    }

    if (_pendingCalendarPermissionPrompt != null &&
        _isCalendarPermissionAllow(message)) {
      await _allowCalendarAccess();
      return;
    }

    if (await _offerJourneyFromGraph(message)) {
      return;
    }

    if (await _tryIngestFinanceMessage(message)) {
      return;
    }

    final grounded = AssistantGroundedReply.tryHandle(
      prompt: message,
      selectedModelName: _selectedModelDisplayName(),
      selectedModelId: ref.read(selectedAssistantModelIdProvider),
    );
    if (grounded != null) {
      setState(() {
        _messages.add(AgentChatMessage(text: grounded, isUser: false));
      });
      _scrollMessagesToLatest();
      return;
    }

    final intercepted = await AgentToolInterceptor(
      connectors: _connectorRegistry,
    ).handle(message);
    if (intercepted != null) {
      setState(() {
        _messages.add(
          AgentChatMessage(text: intercepted.message, isUser: false),
        );
      });
      _scrollMessagesToLatest();
      return;
    }

    final intent = IntentParser.parse(message);
    if (await _handleParsedIntent(intent)) {
      return;
    }

    final history = _chatHistoryMessages();
    final addonPlan = _generativePlan(message, history);
    final selectedModelIdForGate = ref.read(selectedAssistantModelIdProvider);
    final systemPrompt = _buildChatSystemPrompt(message);
    final promptGate = ChatTurnReliability.plan(
      userText: message,
      systemPrompt: systemPrompt,
      historyEmpty: _messages.where((m) => m.isUser).length <= 1,
      estimatedTokens: TokenCounter.estimate('$systemPrompt\n$message'),
      modelContextLimit: _selectedContextLimit(),
      definition:
          addonPlan?.reliabilityDefinition() ??
          (selectedModelIdForGate != null &&
                  _shouldUseReasoning(selectedModelIdForGate)
              ? AiroPromptRegistry.reasoningEngine
              : _personaSession.isPinned
              ? AiroPromptRegistry.skillPersona
              : AiroPromptRegistry.chatAssistant),
      prefixCache:
          selectedModelIdForGate != null &&
              assistantRuntimeSupportsPrefixCache(selectedModelIdForGate)
          ? PrefixCacheCapability.supported
          : PrefixCacheCapability.unsupported,
      cacheablePrefixTokens: TokenCounter.estimate(systemPrompt),
    );
    if (promptGate.blocksInference) {
      setState(() {
        _messages.add(
          AgentChatMessage(text: promptGate.gate.userMessage, isUser: false),
        );
      });
      _scrollMessagesToLatest();
      return;
    }
    if (addonPlan == null) {
      final skillStopwatch = Stopwatch()..start();
      final skillResult = await _skillOrchestrator.run(
        message,
        pinnedPersonaId: _effectivePersonaId,
      );
      skillStopwatch.stop();
      if (skillResult.handled) {
        _pendingCalendarEvent = skillResult.pendingCalendarEvent;
        _pendingLifeTrackWrite = skillResult.pendingLifeTrackWrite;
        if (skillResult.pendingCalendarPermission) {
          _pendingCalendarPermissionPrompt = message;
        }
        final metadata = _buildSkillMetadata(
          traces: skillResult.traces,
          totalDuration: skillStopwatch.elapsed,
        );
        setState(() {
          _messages.add(
            AgentChatMessage(
              text: skillResult.message,
              isUser: false,
              traces: skillResult.traces,
              metadata: metadata,
              citations: skillResult.citations,
              groundingState: skillResult.groundingState,
              safetyClass: skillResult.safetyClass,
              pendingCalendarPermission: skillResult.pendingCalendarPermission,
            ),
          );
        });
        _scrollMessagesToLatest();
        if (skillResult.shouldNavigate && mounted) {
          context.go(skillResult.route!, extra: skillResult.parameters);
        }
        return;
      }
    }

    final selectedModelId = ref.read(selectedAssistantModelIdProvider);
    if (selectedModelId == null) {
      setState(() {
        _messages.add(
          AgentChatMessage(
            text: 'Choose a project category before starting chat.',
            isUser: false,
          ),
        );
      });
      return;
    }

    // For all other queries, use the selected AI runtime to generate response.
    setState(() {
      _messages.add(
        AgentChatMessage(text: '', isUser: false), // Placeholder for streaming
      );
      _isGenerating = true;
    });
    _scrollMessagesToLatest();

    try {
      final metadata = await _generateSelectedModelResponse(
        selectedModelId,
        message,
      );
      if (metadata != null) {
        final trace = _finalizeTurn((builder) => builder.finish());
        _attachMetadataToLastAssistantMessage(metadata, turnTrace: trace);
      } else {
        final trace = _finalizeTurn(
          (builder) => builder.abort(reason: ChatTurnStopReason.emptyOutput),
        );
        if (trace != null) {
          _attachTurnTraceToLastAssistantMessage(trace);
        }
      }
    } catch (e) {
      final trace = _finalizeTurn(
        (builder) => builder.fail(
          errorCode: 'generate_exception',
          summary: e.toString(),
        ),
      );
      setState(() {
        _messages[_messages.length - 1] = AgentChatMessage(
          text: 'Sorry, I encountered an error: ${e.toString()}',
          isUser: false,
          turnTrace: trace,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGenerating = false;
        });
      } else {
        _isGenerating = false;
        if (!_turnFinalized && _activeTurnBuilder != null) {
          _finalizeTurn(
            (builder) =>
                builder.abort(reason: ChatTurnStopReason.processKilled),
          );
        }
      }
    }
  }

  void _resetResearchUi() {
    _researchControl?.cancel();
    _researchControl = null;
    final leftover = _resumableCheckpoint;
    if (leftover != null && !leftover.isTerminal) {
      unawaited(
        appendResearchCheckpointOp(
          log: _operationLogPort,
          checkpoint: leftover.copyWith(state: ResearchPhase.cancelled),
        ),
      );
    }
    _resumableCheckpoint = null;
    _researchEpoch++;
    _researchSession = null;
    _deepResearchEnabled = false;
  }

  Future<void> _restorePausedResearch() async {
    final checkpoint = await latestResumableResearchCheckpoint(
      _operationLogPort,
    );
    if (!mounted || checkpoint == null) {
      return;
    }
    final privacy = checkpoint.privacy;
    setState(() {
      _resumableCheckpoint = checkpoint;
      _deepResearchEnabled = true;
      _researchPrivacy = privacy;
      _researchSession = ResearchSession(
        request: ResearchRequest(
          question: checkpoint.question,
          mode: checkpoint.mode,
          policy: checkpoint.policy,
          privacy: privacy,
        ),
        events: [
          const ResearchEvent(
            kind: ResearchEventKind.planningStarted,
            label: 'Understanding question',
          ),
          const ResearchEvent(
            kind: ResearchEventKind.planCreated,
            label: 'Creating research plan',
          ),
          if (checkpoint.state == ResearchPhase.paused)
            const ResearchEvent(
              kind: ResearchEventKind.researchPaused,
              label: 'Research paused',
            ),
        ],
      );
    });
    if (checkpoint.state != ResearchPhase.paused) {
      unawaited(_runDeepResearch(checkpoint.question, resumeFrom: checkpoint));
    }
  }

  void _resumePersistedResearch() {
    final checkpoint = _resumableCheckpoint;
    if (checkpoint == null) {
      return;
    }
    unawaited(_runDeepResearch(checkpoint.question, resumeFrom: checkpoint));
  }

  Widget _buildComposerControls(bool canSend) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton.icon(
              key: const Key('agent_chat_skills_button'),
              focusNode: _skillsButtonFocusNode,
              onPressed: _showManageSkills,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('Skills'),
            ),
            IconButton(
              key: const Key('agent_chat_deep_research_button'),
              tooltip: _deepResearchEnabled
                  ? 'Deep Research on'
                  : 'Deep Research',
              isSelected: _deepResearchEnabled,
              selectedIcon: const Icon(
                Icons.travel_explore,
                color: MindPalette.local,
              ),
              // Research keeps its own progress on the device, which a
              // temporary chat must not do.
              onPressed: _isGenerating || _session.temporary
                  ? null
                  : () {
                      setState(() {
                        _deepResearchEnabled = !_deepResearchEnabled;
                      });
                    },
              icon: const Icon(Icons.travel_explore_outlined),
            ),
            Semantics(
              button: true,
              label: _isCapturingVoice ? 'Stop voice input' : 'Speak message',
              child: IconButton(
                key: const Key('agent_chat_voice_button'),
                tooltip: _isCapturingVoice
                    ? 'Stop voice input'
                    : 'Speak message',
                onPressed: _captureVoice,
                icon: Icon(_isCapturingVoice ? Icons.stop : Icons.mic_none),
              ),
            ),
          ],
        );
        final input = Expanded(
          child: TextField(
            key: const Key('agent_chat_input'),
            focusNode: _messageInputFocusNode,
            controller: _messageController,
            autofocus: true,
            decoration: InputDecoration(
              hintText: _deepResearchEnabled
                  ? 'Ask a research question...'
                  : 'Type a message...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(0),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AiroSpacing.md,
                vertical: 12,
              ),
            ),
            // A long draft scrolls inside the box, so the line being typed and
            // the send button stay above the keyboard.
            minLines: 1,
            maxLines: MediaQuery.sizeOf(context).height < 500 ? 3 : 6,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) {
              _sendMessage();
              _restoreComposerFocus();
            },
          ),
        );
        final sendColors = Theme.of(context).colorScheme;
        final send = IconButton.filled(
          // The app theme tints icon buttons grey, which fades on the fill.
          style: IconButton.styleFrom(
            foregroundColor: sendColors.onPrimary,
            backgroundColor: sendColors.primary,
          ),
          key: const Key('agent_chat_send_button'),
          focusNode: _sendButtonFocusNode,
          onPressed: canSend ? _sendMessage : null,
          icon: const Icon(Icons.send),
        );

        if (constraints.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              actions,
              const SizedBox(height: AiroSpacing.sm),
              Row(
                children: [
                  input,
                  const SizedBox(width: AiroSpacing.sm),
                  send,
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            actions,
            const SizedBox(width: AiroSpacing.sm),
            input,
            const SizedBox(width: AiroSpacing.sm),
            send,
          ],
        );
      },
    );
  }

  String _privacyLabel(PrivacyProfile profile) => switch (profile) {
    PrivacyProfile.private => 'Private',
    PrivacyProfile.balanced => 'Balanced',
    PrivacyProfile.cloud => 'Cloud',
  };

  String _privacyDescription(PrivacyProfile profile) => switch (profile) {
    PrivacyProfile.private =>
      'Private routing currently uses Wikipedia only. '
          'Self-hosted SearXNG support is not configured yet.',
    PrivacyProfile.balanced =>
      'Wikipedia, arXiv, and Semantic Scholar with local orchestration.',
    PrivacyProfile.cloud =>
      'Remote sources: Wikipedia, arXiv, and Semantic Scholar.',
  };

  Future<void> _runDeepResearch(
    String question, {
    ResearchCheckpoint? resumeFrom,
  }) async {
    final privacy = resumeFrom?.privacy ?? _researchPrivacy;
    final request = ResearchRequest(
      question: question,
      mode: resumeFrom?.mode ?? ResearchMode.deep,
      policy: resumeFrom?.policy ?? privacy.searchPolicy,
      privacy: privacy,
    );
    final known =
        (await latestLibraryEntryFor(
          _operationLogPort,
          question,
        ))?.sourceUrls ??
        const <String>[];
    if (!mounted) {
      return;
    }
    final epoch = ++_researchEpoch;
    final control = ResearchControl();
    setState(() {
      _researchPrivacy = privacy;
      _researchControl = control;
      _researchSession = ResearchSession(request: request);
      _isGenerating = true;
    });
    try {
      await for (final event in _deepResearchEngine.run(
        request,
        control: control,
        resumeFrom: resumeFrom,
        knownSourceUrls: known,
        onLibrary: (entry) {
          unawaited(
            appendResearchLibraryOp(log: _operationLogPort, entry: entry),
          );
        },
        onCheckpoint: (checkpoint) {
          _resumableCheckpoint = checkpoint;
          unawaited(
            appendResearchCheckpointOp(
              log: _operationLogPort,
              checkpoint: checkpoint,
            ),
          );
        },
      )) {
        if (!mounted || epoch != _researchEpoch) {
          return;
        }
        setState(() {
          _researchSession = _researchSession!.append(event);
        });
      }
      if (!mounted || epoch != _researchEpoch) {
        return;
      }
      final report = _researchSession?.report ?? '';
      if (report.isEmpty) {
        return;
      }
      setState(() {
        _messages.add(AgentChatMessage(text: report, isUser: false));
      });
      _scrollMessagesToLatest();
    } catch (error) {
      if (!mounted || epoch != _researchEpoch) {
        return;
      }
      setState(() {
        _messages.add(
          AgentChatMessage(text: 'Deep Research failed: $error', isUser: false),
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGenerating = false;
        });
      } else {
        _isGenerating = false;
      }
    }
  }

  Future<void> _loadEntityGraph() async {
    final graph = await chatEntityGraphSession.ensureLoaded();
    if (!mounted) return;
    setState(() => _entityGraph = graph);
  }

  Future<void> _ingestChatEntities(String message) async {
    final graph = await chatEntityGraphSession.ingest(message);
    if (!mounted) return;
    setState(() => _entityGraph = graph);
  }

  Future<bool> _offerJourneyFromGraph(String message) async {
    if (_isCalendarConfirmation(message) || _isCalendarRejection(message)) {
      return false;
    }
    final lower = message.toLowerCase();
    if (lower.contains('pending') || lower.contains('what is missing')) {
      return false;
    }
    final journey = ref
        .read(graphWorkflowCoordinatorProvider)
        .firstUnofferedJourney(_entityGraph);
    if (journey == null) return false;

    _entityGraph = await chatEntityGraphSession.markAttribute(
      journey.subjectNodeId,
      'journey_offered',
      'true',
    );
    _pendingLifeTrackWrite = journey.toPendingWrite();
    if (!mounted) return true;
    setState(() {
      _entityGraph = chatEntityGraphSession.graph;
      _messages.add(
        AgentChatMessage(
          text:
              'I linked this as a local journey:\n'
              '${journey.facts.entries.where((e) => !e.key.startsWith('_')).map((e) => '- ${e.key}: ${e.value}').join('\n')}\n\n'
              'Reply yes to open "${journey.title}" as a LifeTrack checklist. '
              'I will not file anything.',
          isUser: false,
        ),
      );
    });
    _scrollMessagesToLatest();
    return true;
  }

  Future<void> _savePendingLifeTrack(Map<String, dynamic> payload) async {
    final result = await _connectorRegistry.execute(
      'record_lifetrack_facts',
      payload,
    );
    setState(() {
      _messages.add(
        AgentChatMessage(
          text:
              result.message ??
              (result.isError
                  ? 'I could not save that journey locally.'
                  : 'Saved this journey on this device.'),
          isUser: false,
          traces: [
            AgentActionTrace(
              title: 'Execute action',
              detail: 'record_lifetrack_facts',
              parameters: payload,
              success: !result.isError,
            ),
          ],
        ),
      );
    });
  }

  Future<void> _createPendingCalendarEvent(
    Map<String, dynamic> calendarEvent,
  ) async {
    final result = await _connectorRegistry.execute(
      'create_calendar_event',
      calendarEvent,
    );
    final title = calendarEvent['title'] as String? ?? 'reminder';
    setState(() {
      _messages.add(
        AgentChatMessage(
          text: result.isError
              ? result.message ??
                    'I could not add "$title" to Calendar on this device yet.'
              : 'I added "$title" to your calendar.',
          isUser: false,
          traces: [
            AgentActionTrace(
              title: 'Execute action',
              detail: 'create_calendar_event',
              parameters: calendarEvent,
              success: !result.isError,
            ),
          ],
        ),
      );
    });
  }

  bool _isCalendarConfirmation(String message) {
    final lower = message.toLowerCase().trim();
    return lower == 'yes' ||
        lower == 'yeah' ||
        lower == 'yep' ||
        lower == 'sure' ||
        lower.contains('add it') ||
        lower.contains('add to calendar') ||
        lower.contains('calendar too');
  }

  bool _isCalendarRejection(String message) {
    final lower = message.toLowerCase().trim();
    return lower == 'no' ||
        lower == 'nope' ||
        lower.contains('do not') ||
        lower.contains("don't") ||
        lower.contains('skip') ||
        lower.contains('not now');
  }

  bool _isCalendarPermissionAllow(String message) {
    final lower = message.toLowerCase().trim();
    return lower == 'allow' ||
        lower.contains('allow calendar') ||
        lower.contains('grant access');
  }

  Future<void> _allowCalendarAccess() async {
    final prompt = _pendingCalendarPermissionPrompt;
    _pendingCalendarPermissionPrompt = null;
    final result = await _connectorRegistry.execute(
      'calendar_permission_status',
      const {'request': true},
    );
    if (!mounted) return;
    if (result.isError || result.data['granted'] != true) {
      setState(() {
        _messages.add(
          AgentChatMessage(
            text:
                'Calendar access is disabled. Enable it in system settings to let Airo read your calendar.',
            isUser: false,
          ),
        );
      });
      return;
    }
    if (prompt == null) {
      setState(() {
        _messages.add(
          AgentChatMessage(
            text: 'Calendar access is enabled. Ask me about your schedule.',
            isUser: false,
          ),
        );
      });
      return;
    }
    final skillStopwatch = Stopwatch()..start();
    final skillResult = await _skillOrchestrator.run(prompt);
    skillStopwatch.stop();
    if (!mounted) return;
    setState(() {
      _messages.add(
        AgentChatMessage(
          text: skillResult.message,
          isUser: false,
          traces: skillResult.traces,
          metadata: _buildSkillMetadata(
            traces: skillResult.traces,
            totalDuration: skillStopwatch.elapsed,
          ),
          citations: skillResult.citations,
          groundingState: skillResult.groundingState,
          safetyClass: skillResult.safetyClass,
        ),
      );
    });
  }

  /// Offers the message to the host's finance ingestion before treating it as
  /// a normal assistant prompt. Returns true when the host consumed it.
  Future<bool> _tryIngestFinanceMessage(String message) async {
    final AssistantFinanceIngestion? outcome;
    try {
      outcome = await ref
          .read(assistantHostAdapterProvider)
          .ingestFinanceMessage(message);
    } catch (e) {
      debugPrint('Finance message ingestion failed: $e');
      return false;
    }
    if (outcome == null) return false;
    if (!mounted) return true;

    setState(() {
      _messages.add(
        AgentChatMessage(text: outcome!.responseText, isUser: false),
      );
    });

    final undoLabel = outcome.undoLabel;
    final onUndo = outcome.onUndo;
    if (undoLabel != null && onUndo != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(undoLabel),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              final confirmation = await onUndo();
              if (confirmation == null || !mounted) return;
              setState(() {
                _messages.add(
                  AgentChatMessage(text: confirmation, isUser: false),
                );
              });
            },
          ),
        ),
      );
    }
    return true;
  }

  Future<ChatResponseMetadata?> _generateSelectedModelResponse(
    String selectedModelId,
    String message, {
    Set<String> attemptedRuntimeIds = const {},
    bool addonRetry = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    int? timeToFirstTokenMs;
    String latestChunk = '';
    final attempted = {...attemptedRuntimeIds, selectedModelId};
    final history = _chatHistoryMessages();
    final coordinator = ref.read(generativeAddonCoordinatorProvider);
    final addonPlan = _generativePlan(message, history);
    var modelPrompt = addonPlan?.prompt.userPrompt ?? message;
    if (addonRetry && addonPlan != null) {
      modelPrompt = coordinator.retryModelPrompt(addonPlan, modelPrompt);
    }
    final generationConstraint = addonPlan?.constraint;
    if (!addonRetry) {
      _beginGenerateTurn(
        selectedModelId: selectedModelId,
        userPrompt: message,
        addonPlan: addonPlan,
        constraint: generationConstraint,
        history: history,
      );
    }
    var recordedFirstToken = false;
    var contextBuilder = _chatContextBuilder;
    var compact = _useCompactLocalChat();
    var systemPrompt = _buildChatSystemPrompt(
      message,
      builder: contextBuilder,
      compact: compact,
    );
    final contextLimit = _selectedContextLimit();
    final estimated = TokenCounter.estimate('$systemPrompt\n$modelPrompt');
    final turn = ChatTurnReliability.plan(
      userText: message,
      systemPrompt: systemPrompt,
      historyEmpty: false,
      estimatedTokens: estimated,
      modelContextLimit: contextLimit,
      definition:
          addonPlan?.reliabilityDefinition() ??
          (_shouldUseReasoning(selectedModelId)
              ? AiroPromptRegistry.reasoningEngine
              : _personaSession.isPinned
              ? AiroPromptRegistry.skillPersona
              : AiroPromptRegistry.chatAssistant),
      prefixCache: assistantRuntimeSupportsPrefixCache(selectedModelId)
          ? PrefixCacheCapability.supported
          : PrefixCacheCapability.unsupported,
      cacheablePrefixTokens: TokenCounter.estimate(systemPrompt),
    );
    if (turn.rebuildContext) {
      contextBuilder = contextBuilder.rebuildForBudget();
      compact = true;
      systemPrompt = _buildChatSystemPrompt(
        message,
        builder: contextBuilder,
        compact: compact,
      );
    }
    if (turn.blocksInference) {
      _replaceStreamingMessage(turn.gate.userMessage);
      return null;
    }
    try {
      if (_shouldUseReasoning(selectedModelId)) {
        return _generateReasonedResponse(
          selectedModelId: selectedModelId,
          message: message,
          modelPrompt: modelPrompt,
          addonPlan: addonPlan,
          addonRetry: addonRetry,
          attemptedRuntimeIds: attemptedRuntimeIds,
          stopwatch: stopwatch,
        );
      }
      final modelConfig = ref.read(chatModelConfigProvider);
      final liteRtPackage = _selectedLiteRtPackage(selectedModelId);
      final googleActions = liteRtPackage?.id == kGoogleMobileActionsModelId;
      final liteRtTools = liteRtToolSpecsForPackage(
        liteRtPackage,
        _connectorRegistry,
      );
      await for (final chunk in _assistantRuntime.generateTextStream(
        selectedModelId: selectedModelId,
        prompt: modelPrompt,
        systemPrompt: systemPrompt,
        maxOutputTokens: addonPlan?.maxOutputTokens ?? modelConfig.maxTokens,
        temperature: modelConfig.temperature,
        topP: modelConfig.topP,
        topK: modelConfig.topK,
        preferGpu: modelConfig.preferGpu,
        constraint: generationConstraint,
        liteRtTools: liteRtTools,
        executeLiteRtTool: liteRtTools.isEmpty
            ? null
            : googleActions
            ? (name, arguments) => executeGoogleMobileAction(
                actions: DeviceActionsService(),
                registry: _connectorRegistry,
                name: name,
                arguments: arguments,
              )
            : (name, arguments) => executeLiteRtLookupTool(
                registry: _connectorRegistry,
                name: name,
                arguments: arguments,
              ),
      )) {
        timeToFirstTokenMs ??= stopwatch.elapsedMilliseconds;
        latestChunk = stripReplyLabel(chunk);
        _activeTurnBuilder?.markFirstToken().markStreaming().stats(
          timeToFirstTokenMs: timeToFirstTokenMs,
        );
        final snapshot = recordedFirstToken
            ? null
            : _activeTurnBuilder?.build();
        _replaceStreamingMessage(
          // Wait for the rest of what may be a label.
          'Airo:'.startsWith(latestChunk.trim()) ? '' : latestChunk,
          turnTrace: snapshot,
        );
        if (snapshot != null) {
          recordedFirstToken = true;
          unawaited(_persistTurnTrace(snapshot));
        }
      }
      stopwatch.stop();
      if (latestChunk.trim().isEmpty) {
        _replaceStreamingMessage(
          ChatOutputVerifier.userMessageFor(OutputVerification.incomplete)!,
        );
        return null;
      }
      _replaceStreamingMessage(latestChunk);
      if (addonPlan != null) {
        final review = coordinator.reviewOutput(
          plan: addonPlan,
          output: latestChunk,
          alreadyRetried: addonRetry,
        );
        latestChunk = review.output;
        if (latestChunk != _messages.last.text) {
          _replaceStreamingMessage(latestChunk);
        }
        if (review.shouldRetry) {
          return _generateSelectedModelResponse(
            selectedModelId,
            message,
            attemptedRuntimeIds: attemptedRuntimeIds,
            addonRetry: true,
          );
        }
      }
      final outputResult = SafetyGuardrails.withDefaults(
        profile: ref.read(assistantHostAdapterProvider).safetyProfile,
      ).checkOutput(latestChunk);
      if (outputResult.isErr) {
        _replaceStreamingMessage(
          outputResult.getErrorOrNull()?.toString() ??
              'The response was blocked by the selected safety profile.',
        );
        return null;
      }
      final denied = ToolAuthorityGuard.denyUngroundedClaim(
        message: latestChunk,
        executedTools: const [],
      );
      if (!_completeVerifiedTurn(
        goal: message,
        output: latestChunk,
        executedTools: const [],
        denied: denied,
      )) {
        return null;
      }
      return _buildRuntimeMetadata(
        selectedModelId: selectedModelId,
        prompt: message,
        response: latestChunk,
        systemPrompt: systemPrompt,
        totalDuration: stopwatch.elapsed,
        timeToFirstTokenMs: timeToFirstTokenMs,
      );
    } on AssistantRuntimeUnavailableException catch (e) {
      stopwatch.stop();
      final autoFallback = ref
          .read(assistantHostAdapterProvider)
          .autoFallbackEnabled;
      if (autoFallback) {
        final fallback = await _assistantRuntime.resolveFallback(
          failedRuntimeId: e.runtimeId ?? selectedModelId,
          excludedRuntimeIds: attempted,
          reason: e.message,
        );
        if (fallback != null) {
          await ref
              .read(selectedAssistantModelIdProvider.notifier)
              .select(fallback.fallbackRuntimeId);
          if (mounted) {
            showAssistantFallbackNotification(context, fallback);
          }
          return _generateSelectedModelResponse(
            fallback.fallbackRuntimeId,
            message,
            attemptedRuntimeIds: attempted,
          );
        }
      }
      _replaceStreamingMessage(e.message);
      _finalizeTurn(
        (builder) =>
            builder.fail(errorCode: 'runtime_unavailable', summary: e.message),
      );
      return null;
    }
  }

  Future<({LlmDeviceTier tier, LlmDeviceSignals? signals})>
  _resolveReasoningDevice() async {
    if (widget.reasoningDeviceTier != null && _reasoningSignals != null) {
      return (tier: widget.reasoningDeviceTier!, signals: _reasoningSignals);
    }
    if (_reasoningSignals != null && widget.reasoningDeviceTier == null) {
      return (tier: _reasoningTier, signals: _reasoningSignals);
    }
    try {
      final probe =
          widget.deviceSignalsProbe ??
          RealLlmDeviceSignalsProbe(availableStorageMb: () async => 4096);
      final signals = await probe.probe();
      _reasoningSignals = signals;
      _reasoningTier = const LlmDeviceTierPolicy().evaluate(signals).tier;
    } on Object {
      // Keep the last known tier. Hosts that cannot probe stay at large.
    }
    return (
      tier: widget.reasoningDeviceTier ?? _reasoningTier,
      signals: _reasoningSignals,
    );
  }

  OfflineModelInfo? _selectedLiteRtPackage(String selectedModelId) {
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    final package = library?.candidateById(selectedModelId)?.package;
    if (package == null) return null;
    if (!AssistantModelLibraryState.isLiteRtPackage(package)) return null;
    return package;
  }

  bool _shouldUseReasoning(String selectedModelId) {
    if (widget.useOnDeviceReasoning != null) {
      return widget.useOnDeviceReasoning!();
    }
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    AssistantModelCandidate? candidate;
    if (library != null) {
      for (final item in library.candidates) {
        if (item.id == selectedModelId) {
          candidate = item;
          break;
        }
      }
    }
    final package = candidate?.package;
    return shouldUseOnDeviceReasoning(
      engineReady: _generationBridge.isEngineReady,
      selectedModelId: selectedModelId,
      isLiteRt:
          selectedModelId == litertGemmaAssistantModelId ||
          (package != null &&
              AssistantModelLibraryState.isLiteRtPackage(package)),
    );
  }

  Future<ChatResponseMetadata?> _generateReasonedResponse({
    required String selectedModelId,
    required String message,
    required String modelPrompt,
    required GenerativeAddonRunPlan? addonPlan,
    required bool addonRetry,
    required Set<String> attemptedRuntimeIds,
    required Stopwatch stopwatch,
  }) async {
    final history = _chatHistoryMessages();
    final coordinator = ref.read(generativeAddonCoordinatorProvider);
    final intent = IntentParser.parse(message);
    final documents = addonPlan == null
        ? const <MindReasoningContextItem>[]
        : [
            for (final doc in addonPlan.reasoningDocuments())
              MindReasoningContextItem(source: doc.source, text: doc.text),
          ];
    final device = await _resolveReasoningDevice();
    final request = buildMindReasoningRequest(
      userQuery: modelPrompt,
      intent: intent,
      history: history,
      tier: device.tier,
      signals: device.signals,
      documents: documents,
      toolNames: reasoningLookupToolNames(_connectorRegistry),
    );
    final fold = ReasoningStreamFold();
    int? timeToFirstTokenMs;
    await for (final event in runReasoningToolLoop(
      request: request,
      reason: _generationBridge.reason,
      executeTool: (name, argumentsJson) => executeReasoningTool(
        registry: _connectorRegistry,
        name: name,
        argumentsJson: argumentsJson,
      ),
    )) {
      fold.add(event);
      timeToFirstTokenMs ??= stopwatch.elapsedMilliseconds;
      _applyReasoningFold(fold);
    }
    stopwatch.stop();
    var latest = stripReplyLabel(fold.answer);
    if (fold.cancelled && latest.trim().isEmpty) {
      _applyReasoningFold(fold);
      return null;
    }
    if (fold.error != null && latest.trim().isEmpty) {
      _assistantRuntime.lastReliabilityDiagnostic =
          FailureClassifier.recordChatCompletion(
            executionId: selectedModelId,
            text: '',
            engineOk: false,
          );
      _applyReasoningFold(fold);
      return null;
    }
    if (latest.trim().isEmpty) {
      _assistantRuntime.lastReliabilityDiagnostic =
          FailureClassifier.recordChatCompletion(
            executionId: selectedModelId,
            text: '',
            engineOk: true,
          );
      _replaceStreamingMessage(
        ChatOutputVerifier.userMessageFor(OutputVerification.incomplete)!,
      );
      return null;
    }
    _assistantRuntime.lastReliabilityDiagnostic =
        FailureClassifier.recordChatCompletion(
          executionId: selectedModelId,
          text: latest,
          engineOk: true,
        );
    if (addonPlan != null) {
      final review = coordinator.reviewOutput(
        plan: addonPlan,
        output: latest,
        alreadyRetried: addonRetry,
      );
      latest = review.output;
      fold.answer = latest;
      _applyReasoningFold(fold);
      if (review.shouldRetry) {
        return _generateSelectedModelResponse(
          selectedModelId,
          message,
          attemptedRuntimeIds: attemptedRuntimeIds,
          addonRetry: true,
        );
      }
    }
    final outputResult = SafetyGuardrails.withDefaults(
      profile: ref.read(assistantHostAdapterProvider).safetyProfile,
    ).checkOutput(latest);
    if (outputResult.isErr) {
      _replaceStreamingMessage(
        outputResult.getErrorOrNull()?.toString() ??
            'The response was blocked by the selected safety profile.',
      );
      return null;
    }
    final executedTools = [for (final call in fold.toolCalls) call.name];
    final denied = ToolAuthorityGuard.denyUngroundedClaim(
      message: latest,
      executedTools: executedTools,
    );
    if (!_completeVerifiedTurn(
      goal: message,
      output: latest,
      executedTools: executedTools,
      denied: denied,
    )) {
      return null;
    }
    return _buildRuntimeMetadata(
      selectedModelId: selectedModelId,
      prompt: message,
      response: latest,
      systemPrompt: AiroPromptRegistry.reasoningEngine.qualifiedId,
      totalDuration: stopwatch.elapsed,
      timeToFirstTokenMs: timeToFirstTokenMs,
    );
  }

  void _applyReasoningFold(ReasoningStreamFold fold) {
    if (!mounted || _messages.isEmpty) return;
    final complete = fold.level != null || fold.error != null || fold.cancelled;
    final text = fold.error != null && fold.answer.trim().isEmpty
        ? fold.error!
        : fold.cancelled && fold.answer.trim().isEmpty
        ? 'Stopped.'
        : stripReplyLabel(fold.answer);
    final current = _messages.last;
    _showReplyUpdate(
      AgentChatMessage(
        text: text,
        isUser: false,
        timestamp: current.timestamp,
        traces: current.traces,
        metadata: current.metadata,
        citations: current.citations,
        groundingState: current.groundingState,
        safetyClass: current.safetyClass,
        reasoningSteps: List<ReasoningProgressStep>.from(fold.steps),
        reasoningSummary: fold.reasoningSummary,
        reasoningLevel: fold.level,
        reasoningInProgress: !complete,
        reasoningToolCalls: [
          for (final call in fold.toolCalls)
            ChatHistoryToolCall(
              name: call.name,
              argumentsJson: call.argumentsJson,
            ),
        ],
        clarificationCandidates: List<String>.from(
          fold.clarificationCandidates,
        ),
        turnTrace: current.turnTrace,
      ),
    );
  }

  bool _completeVerifiedTurn({
    required String goal,
    required String output,
    required Iterable<String> executedTools,
    String? denied,
  }) {
    final verification = ChatOutputVerifier.verify(
      output: output,
      executedTools: executedTools,
    );
    final turn = ChatTurnGoal(goal: goal).start().verify(verification);
    if (!turn.succeeded) {
      _replaceStreamingMessage(
        denied ?? ChatOutputVerifier.userMessageFor(verification)!,
      );
      return false;
    }
    return true;
  }

  void _replaceStreamingMessage(String text, {ChatTurnTrace? turnTrace}) {
    if (!mounted || _messages.isEmpty) return;
    _showReplyUpdate(_messages.last.copyWith(text: text, turnTrace: turnTrace));
  }

  /// Runs for every streamed token, so it must not rebuild the whole screen.
  void _showReplyUpdate(AgentChatMessage message) {
    _messages[_messages.length - 1] = message;
    if (!_isGenerating) {
      setState(() {});
      return;
    }
    _replyRevision.value++;
    // Keep a long reply recoverable without saving it on every token.
    if (!(_historyPersistTimer?.isActive ?? false)) {
      _scheduleHistoryPersist(delay: const Duration(seconds: 3));
    }
  }

  void _scrollMessagesToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_messageScrollController.hasClients) return;
      final following = _messageScrollController.following..value = true;
      await _messageScrollController.animateTo(
        _messageScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
      // The end moves while a reply grows, and a touch can stop the scroll.
      if (!mounted || !following.value) return;
      _messageScrollController.jumpTo(
        _messageScrollController.position.maxScrollExtent,
      );
    });
  }

  int _selectedContextLimit() {
    final selectedId = ref.read(selectedAssistantModelIdProvider);
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    return library?.candidateById(selectedId)?.package?.contextLength ?? 0;
  }

  bool _useCompactLocalChat() {
    final selectedId = ref.read(selectedAssistantModelIdProvider);
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    final package = library?.candidateById(selectedId)?.package;
    return isCompactLocalPackage(package);
  }

  String? _selectedModelDisplayName() {
    final selectedId = ref.read(selectedAssistantModelIdProvider);
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    return library?.candidateById(selectedId)?.name;
  }

  Future<ChatResponseMetadata> _buildRuntimeMetadata({
    required String selectedModelId,
    required String prompt,
    required String response,
    String? systemPrompt,
    required Duration totalDuration,
    required int? timeToFirstTokenMs,
  }) async {
    AssistantModelCandidate? candidate;
    try {
      final state = await ref.read(assistantModelLibraryProvider.future);
      candidate = state.candidateById(selectedModelId);
    } catch (_) {
      candidate = null;
    }

    final title = candidate?.name ?? selectedModelId;
    final runtime = candidate?.runtime ?? selectedModelId;
    final isLocal =
        candidate?.local ?? selectedModelId != geminiCloudAssistantModelId;

    final stats = _assistantRuntime.lastGenerationStats;
    final promptForEstimate = [
      if (systemPrompt != null && systemPrompt.trim().isNotEmpty) systemPrompt,
      prompt,
    ].join('\n\n');
    final promptTokens = stats != null && stats.prefillTokens > 0
        ? stats.prefillTokens
        : null;
    final completionTokens = stats != null && stats.generatedTokens > 0
        ? stats.generatedTokens
        : null;
    final estimatedCompletion =
        completionTokens ?? TokenCounter.estimate(response);
    final generationMs = timeToFirstTokenMs == null
        ? totalDuration.inMilliseconds
        : (totalDuration.inMilliseconds - timeToFirstTokenMs).clamp(
            1,
            totalDuration.inMilliseconds,
          );
    final tokensPerSecond = stats != null && stats.tokensPerSecond > 0
        ? stats.tokensPerSecond
        : generationMs > 0 && estimatedCompletion > 0
        ? estimatedCompletion / (generationMs / 1000)
        : null;

    return buildRuntimeChatResponseMetadata(
      title: title,
      runtime: runtime,
      executionMode: isLocal ? 'Local' : 'Cloud',
      recordedAt: DateTime.now(),
      totalDurationMs: totalDuration.inMilliseconds,
      modelId: selectedModelId,
      timeToFirstTokenMs: timeToFirstTokenMs,
      prompt: promptForEstimate,
      response: response,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      tokensPerSecond: tokensPerSecond,
      systemPromptPreview: _previewForMetadata(systemPrompt),
      promptPreview: _previewForMetadata(prompt),
      responsePreview: _previewForMetadata(response),
    );
  }

  List<AssistantChatContextMessage> _chatHistoryMessages() {
    return _messages
        .where((message) => message.text.trim().isNotEmpty)
        .where((message) => !isAssistantOperationalStatus(message.text))
        .map(
          (message) => AssistantChatContextMessage(
            text: message.text,
            isUser: message.isUser,
          ),
        )
        .toList(growable: false);
  }

  GenerativeAddonRunPlan? _generativePlan(
    String currentPrompt,
    List<AssistantChatContextMessage> history,
  ) {
    return ref
        .read(generativeAddonCoordinatorProvider)
        .planFor(currentPrompt: currentPrompt, history: history);
  }

  String _buildChatSystemPrompt(
    String currentPrompt, {
    AssistantChatContextBuilder? builder,
    bool? compact,
  }) {
    final contextBuilder = builder ?? _chatContextBuilder;
    final useCompact = compact ?? _useCompactLocalChat();
    final history = _chatHistoryMessages();
    final addonPlan = _generativePlan(currentPrompt, history);
    final session = _personaSession;
    final assembled = session.isPinned
        ? contextBuilder.buildSystemPrompt(
            currentUserPrompt:
                addonPlan != null &&
                    session.pinnedId == addonPlan.identity.id.value
                ? addonPlan.prompt.userPrompt
                : currentPrompt,
            compact: useCompact,
            pluginPlaybooks: session.playbooks(),
            pinnedPersonaIdentity: session.identityPreamble(),
            history:
                addonPlan != null &&
                    session.pinnedId == addonPlan.identity.id.value
                ? addonPlan.contextHistory(history)
                : history,
          )
        : contextBuilder.buildSystemPrompt(
            currentUserPrompt: addonPlan?.prompt.userPrompt ?? currentPrompt,
            compact: useCompact,
            pluginPlaybooks: _enabledGenerativePluginPlaybooks(
              currentPrompt: currentPrompt,
              history: history,
              activeAddonId: addonPlan?.identity.id.value,
            ),
            history: addonPlan != null
                ? addonPlan.contextHistory(history)
                : ref
                      .read(generativeAddonCoordinatorProvider)
                      .collapseThreadHistory(history),
          );
    return ref.read(chatModelConfigProvider).mergeSystemPrompt(assembled);
  }

  List<String> _enabledGenerativePluginPlaybooks({
    required String currentPrompt,
    required List<AssistantChatContextMessage> history,
    String? activeAddonId,
  }) {
    final addonRegistry = ref.read(addonRegistryProvider);
    final seen = <String>{};
    final playbooks = <String>[];
    final folder = _activeFolder;
    if (folder != null) {
      for (final pluginId in folder.pluginIds) {
        final skill = _skillRegistry.getById(pluginId);
        if (skill == null) continue;
        final line = '${skill.name}: ${skill.instructions}';
        if (seen.add(line)) playbooks.add(line);
      }
    }
    for (final skill in _skillRegistry.getEnabledSkills()) {
      if (!skill.isGenerativePlugin) continue;
      final hasAddonAdapter =
          addonRegistry.generativeAdapterFor(skill.id) != null;
      if (skill.isPersona) {
        if (!hasAddonAdapter || activeAddonId != skill.id) continue;
      } else if (hasAddonAdapter && activeAddonId != skill.id) {
        continue;
      }
      final line = '${skill.name}: ${skill.instructions}';
      if (seen.add(line)) playbooks.add(line);
    }
    return playbooks;
  }

  String _previewForMetadata(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return '';
    }
    final normalized = trimmed.replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.length <= 240) {
      return normalized;
    }
    return '${normalized.substring(0, 240)}...';
  }

  ChatResponseMetadata _buildSkillMetadata({
    required List<AgentActionTrace> traces,
    required Duration totalDuration,
  }) {
    return buildSkillChatResponseMetadata(
      traces: traces,
      totalDurationMs: totalDuration.inMilliseconds,
      recordedAt: DateTime.now(),
    );
  }

  void _attachMetadataToLastAssistantMessage(
    ChatResponseMetadata metadata, {
    ChatTurnTrace? turnTrace,
  }) {
    if (!mounted || _messages.isEmpty) return;
    setState(() {
      _messages[_messages.length - 1] = _messages.last.copyWith(
        metadata: metadata,
        turnTrace: turnTrace,
      );
    });
  }

  void _attachTurnTraceToLastAssistantMessage(ChatTurnTrace trace) {
    if (!mounted || _messages.isEmpty) return;
    setState(() {
      _messages[_messages.length - 1] = _messages.last.copyWith(
        turnTrace: trace,
      );
    });
  }

  void _showMetadataSheet(AgentChatMessage message) {
    final metadata = message.metadata;
    final turnTrace = message.turnTrace;
    if (metadata == null && turnTrace == null) return;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final rows = <(String, String)>[
          if (turnTrace != null) ...[
            ('Lifecycle', chatTurnLifecycleWireName(turnTrace.lifecycle)),
            ('Stop reason', chatTurnStopReasonWireName(turnTrace.stopReason)),
            ('Run ID', turnTrace.runId),
            if (turnTrace.parentRunId != null)
              ('Parent run ID', turnTrace.parentRunId!),
            ('Runtime', turnTrace.runtimeId),
            ('Routing', turnTrace.routing.name),
            ('Plugin', turnTrace.pluginId ?? 'none'),
            ('Skill', turnTrace.skillId ?? 'none (plugin generate)'),
            (
              'GBNF attached',
              turnTrace.constraint.gbnfAttached ? 'true' : 'false',
            ),
            if (turnTrace.inertia.isNotEmpty)
              (
                'Inertia',
                turnTrace.inertia
                    .map(
                      (delta) =>
                          '${delta.kindId} ${delta.previousValue}→${delta.currentValue}',
                    )
                    .join(', '),
              ),
          ],
          if (metadata != null) ...[
            ('Model', metadata.title),
            ('Runtime', metadata.runtime),
            ('Execution', metadata.executionMode),
            (
              'Total duration',
              formatChatTurnDuration(metadata.totalDurationMs),
            ),
            ('Timestamp', _formatTimestamp(metadata.recordedAt)),
            if (metadata.timeToFirstTokenMs != null)
              (
                'Time to first token',
                formatChatTurnDuration(metadata.timeToFirstTokenMs!),
              ),
            if (metadata.promptTokens != null)
              ('Prompt tokens', '${metadata.promptTokens}'),
            if (metadata.completionTokens != null)
              ('Completion tokens', '${metadata.completionTokens}'),
            if (metadata.totalTokens != null)
              ('Total tokens', '${metadata.totalTokens}'),
            if (metadata.tokensPerSecond != null)
              (
                'Tokens per second',
                metadata.tokensPerSecond!.toStringAsFixed(1),
              ),
            if (metadata.toolCount != null)
              ('Tool calls', '${metadata.toolCount}'),
            if (turnTrace == null && metadata.finishReason != null)
              ('Finish reason', metadata.finishReason!),
            if (metadata.systemPromptPreview != null &&
                metadata.systemPromptPreview!.isNotEmpty)
              ('System context', metadata.systemPromptPreview!),
            if (metadata.promptPreview != null &&
                metadata.promptPreview!.isNotEmpty)
              ('Prompt preview', metadata.promptPreview!),
            if (metadata.responsePreview != null &&
                metadata.responsePreview!.isNotEmpty)
              ('Response preview', metadata.responsePreview!),
          ],
        ];

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    turnTrace != null ? 'Turn inspector' : 'Response details',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  for (final row in rows) ...[
                    _MetadataRow(label: row.$1, value: row.$2),
                    const SizedBox(height: 8),
                  ],
                  if (turnTrace != null &&
                      turnTrace.trajectory.nodes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Timeline',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final node in turnTrace.trajectory.nodes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MetadataRow(
                          label: node.label,
                          value: node.summary ?? node.kind.name,
                        ),
                      ),
                  ],
                  if (message.traces.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Action timings',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final trace in message.traces)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MetadataRow(
                          label: trace.detail,
                          value: trace.durationMs == null
                              ? (trace.success ? 'Completed' : 'Failed')
                              : formatChatTurnDuration(trace.durationMs!),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _newRunId() =>
      'run-${DateTime.now().toUtc().microsecondsSinceEpoch}-${_runSeq++}';

  void _beginGenerateTurn({
    required String selectedModelId,
    required String userPrompt,
    required GenerativeAddonRunPlan? addonPlan,
    required GenerationConstraint? constraint,
    required List<AssistantChatContextMessage> history,
  }) {
    if (!kMindChatTurnInspector) return;
    final userTurns = history
        .where((message) => message.isUser)
        .map((message) => message.text)
        .toList(growable: false);
    final priorUser = userTurns.length <= 1
        ? const <String>[]
        : userTurns.sublist(0, userTurns.length - 1);
    _turnFinalized = false;
    _activeTurnBuilder = startChatGenerateTurn(
      runId: _newRunId(),
      parentRunId: parentRunIdFromMessages(
        _messages.map(
          (message) => AgentChatTurnRef(
            isUser: message.isUser,
            runId: message.turnTrace?.runId,
            lifecycle: message.turnTrace?.lifecycle,
          ),
        ),
      ),
      runtimeId: selectedModelId,
      routing: selectedModelId == geminiCloudAssistantModelId
          ? ChatTurnRouting.cloud
          : ChatTurnRouting.local,
      userPrompt: userPrompt,
      pluginId: addonPlan?.identity.id.value,
      gbnfAttached: _gbnfAttached(selectedModelId, constraint),
      prefixHash: constraint?.forcedPrefix == null
          ? null
          : constraint!.forcedPrefix.hashCode.toRadixString(16),
      inertia: chatTurnInertiaDeltas(
        currentPrompt: userPrompt,
        priorUserPrompts: priorUser,
      ),
    );
  }

  bool _gbnfAttached(String selectedModelId, GenerationConstraint? constraint) {
    if (constraint?.gbnf == null) return false;
    if (selectedModelId == geminiNanoAssistantModelId ||
        selectedModelId == geminiCloudAssistantModelId) {
      return false;
    }
    final library = ref.read(assistantModelLibraryProvider).asData?.value;
    final package = library?.candidateById(selectedModelId)?.package;
    if (package != null &&
        AssistantModelLibraryState.isLiteRtPackage(package)) {
      return false;
    }
    return true;
  }

  ChatTurnTrace? _finalizeTurn(
    ChatTurnTraceBuilder Function(ChatTurnTraceBuilder builder) update,
  ) {
    final builder = _activeTurnBuilder;
    if (builder == null || _turnFinalized) {
      return builder?.build();
    }
    _turnFinalized = true;
    final trace = update(builder).build();
    unawaited(_persistTurnTrace(trace));
    return trace;
  }

  Future<void> _persistTurnTrace(ChatTurnTrace? trace) async {
    if (trace == null || !kMindChatTurnInspector || _session.temporary) return;
    try {
      await _chatTurnTraceStore.upsert(trace);
    } catch (error) {
      debugPrint('ChatTurnTraceStore write failed: $error');
    }
  }

  void _openChatCustomize() {
    final catalog = ref.read(intelligenceCatalogProvider);
    final readiness = const AiProfileResolver().resolve(
      AiProfile.generalChat,
      catalog,
      constraints: IntelligenceConstraints(
        memory: ref.read(intelligenceMemoryProvider),
      ),
      overrides: ref.read(intelligenceOverridesProvider),
    );
    showProfileCustomizeSheet(
      context: context,
      readiness: readiness,
      catalog: catalog,
    );
  }

  Future<void> _openModelConfig() async {
    final next = await showChatModelConfigDialog(
      context: context,
      initial: ref.read(chatModelConfigProvider),
    );
    if (next == null || !mounted) return;
    await ref.read(chatModelConfigProvider.notifier).save(next);
  }

  Future<void> _selectAssistantModel(AssistantModelCandidate candidate) async {
    await ref
        .read(selectedAssistantModelIdProvider.notifier)
        .select(candidate.id);

    if (!mounted) return;
    // Warmup status lives in the model bar. Putting it in the transcript made
    // 0.5B GGUF models continue "You selected Qwen…" instead of answering.
  }

  void _openModelManager() {
    ref.read(assistantHostAdapterProvider).openModelManager(context);
  }

  IconData _iconForSkill(String iconKey) {
    return switch (iconKey) {
      'chat' => Icons.chat_bubble_outline,
      'send' => Icons.send_outlined,
      'calendar' => Icons.calendar_month_outlined,
      'notifications' => Icons.notifications_active_outlined,
      'receipt' => Icons.receipt_long,
      'restaurant' => Icons.restaurant,
      'task' => Icons.task_alt,
      'image' => Icons.image_outlined,
      'mic' => Icons.mic_none,
      'bolt' => Icons.bolt_outlined,
      'model' => Icons.model_training,
      'sports_esports' => Icons.sports_esports,
      'extension' => Icons.extension_outlined,
      _ => Icons.auto_awesome,
    };
  }

  Color _colorForSkill(String key) {
    return switch (key) {
      'ai_chat' => Colors.blue,
      'agent_skills' => Colors.deepPurple,
      'calendar_today' => Colors.cyan.shade700,
      'smart_reminders' => Colors.purple.shade700,
      'split_bill' => Colors.teal,
      'diet_plan' => Colors.green,
      'routine_planner' => Colors.orange,
      'ask_image' => Colors.red,
      'mobile_actions' => Colors.indigo,
      'model_management' => Colors.blueGrey,
      'add_ons' => Colors.teal,
      'arena_games' => Colors.pink,
      _ => Colors.blue,
    };
  }

  String _promptForSkill(AgentSkillCard skill) {
    return switch (skill.key) {
      'ai_chat' => 'Help me think through a task',
      'agent_skills' => 'What can you do in Airo?',
      'calendar_today' => 'Check my schedule for today',
      'smart_reminders' =>
        'Remind me to take Minoxidil every 12 hours starting at 8am',
      'split_bill' => 'Split this ₹2400 bill with Asha, Ben and Chen',
      'diet_plan' => 'Make me a 7 day diet plan',
      'routine_planner' => 'Create a morning study routine for tomorrow',
      'ask_image' => 'Ask image about this receipt',
      'mobile_actions' => 'Open mobile actions',
      'model_management' => 'Manage offline models',
      'arena_games' => 'I am bored, start chess',
      _ => skill.description,
    };
  }

  void _openAddOns() {
    context.push(AssistantRouteNames.agentSkills);
  }

  void _showPickAssistant() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return PickAssistantSheet(
          registry: _skillRegistry,
          pinnedPersonaId: _pinnedPersonaId,
          onPinnedChanged: _pinPersona,
          catalog: widget.pluginCatalog,
          onInstall: _installCatalogPlugin,
        );
      },
    );
  }

  Future<void> _installCatalogPlugin(AgentPluginCatalogEntry entry) async {
    final preferences = await SharedPreferences.getInstance();
    final installer =
        widget.pluginInstaller ??
        RemoteAgentSkillInstaller(store: RemoteAgentSkillStore(preferences));
    final skill = await installer.installFromCatalog(entry);
    if (!mounted) return;
    if (!_skillRegistry.addSkill(skill)) {
      final enabled = _skillRegistry.getById(skill.id)?.isEnabled ?? true;
      _skillRegistry.replaceSkill(skill.copyWith(enabled: enabled));
    } else {
      _skillRegistry.setSkillEnabled(skill.id, true);
    }
    _pinPersona(skill.id);
  }

  void _pinPersona(String? personaId) {
    final persona = personaId == null
        ? null
        : _skillRegistry.getById(personaId);
    unawaited(_pinnedPersonaStore.save(personaId));
    setState(() {
      _pinnedPersonaId = personaId;
      if (persona != null) {
        _messages.add(
          AgentChatMessage(
            text: 'Switched to ${persona.name}. ${persona.description}',
            isUser: false,
            safetyClass: persona.safetyClass == CapabilitySafetyClass.general
                ? null
                : persona.safetyClass,
          ),
        );
      } else {
        _messages.add(
          AgentChatMessage(text: 'Back to normal chat.', isUser: false),
        );
      }
    });
  }

  void _showManageSkills() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return ManageSkillsSheet(
          registry: _skillRegistry,
          onChanged: () {
            if (mounted) setState(() {});
          },
        );
      },
    );
  }

  void _handleBoredom() {
    // Add agent response asking if user wants to play games
    setState(() {
      _messages.add(
        AgentChatMessage(
          text: 'Want to play some games? I can open Chess for you!',
          isUser: false,
        ),
      );
    });

    // Show action buttons
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Play Games?'),
        content: const Text('Would you like to play Chess?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              // Open chess game
              context.go('/games', extra: {'game': 'chess'});
            },
            child: const Text('Yes, Play Chess!'),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  void _showQuickLookup(BuildContext context) {
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.menu_book),
            SizedBox(width: 12),
            Text('Quick Lookup'),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Enter a word',
            hintText: 'e.g., serendipity',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
          ),
          onSubmitted: (word) {
            if (word.trim().isNotEmpty) {
              Navigator.of(context).pop();
              ref
                  .read(assistantHostAdapterProvider)
                  .showWordDefinition(context, word.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () {
              final word = controller.text.trim();
              if (word.isNotEmpty) {
                Navigator.of(context).pop();
                ref
                    .read(assistantHostAdapterProvider)
                    .showWordDefinition(context, word);
              }
            },
            icon: const Icon(Icons.search),
            label: const Text('Look Up'),
          ),
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

String _formatTimestamp(DateTime value) {
  final local = value.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}:${twoDigits(local.second)}';
}
