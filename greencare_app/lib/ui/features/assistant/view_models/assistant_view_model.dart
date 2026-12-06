import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/greenhouse_repository.dart';
import '../../../../data/services/voice_service.dart';
import '../../../../domain/models/chat.dart';

/// State & commands for the AI Agronomist Assistant (US #29-#32).
class AssistantViewModel extends ChangeNotifier {
  AssistantViewModel({
    required ChatRepository chatRepository,
    required GreenhouseRepository greenhouseRepository,
    VoiceService? voiceService,
  })  : _chat = chatRepository,
        _greenhouse = greenhouseRepository,
        _voice = voiceService ?? DeviceVoiceService();

  final ChatRepository _chat;
  final GreenhouseRepository _greenhouse;
  final VoiceService _voice;

  String _conversationId = 'conv-active';
  String get conversationId => _conversationId;
  DateTime _startedAt = DateTime.now();
  final List<ChatMessage> _messages = [];
  List<ChatMessage> get messages => List.unmodifiable(_messages);

  List<Conversation> get history => _chat.history;

  String? _deletingConversationId;
  String? get deletingConversationId => _deletingConversationId;

  String? _historyError;
  String? get historyError => _historyError;

  List<String> _suggestions = const [];
  List<String> get suggestions => List.unmodifiable(_suggestions);

  bool _isLoadingSuggestions = false;
  int _suggestionsRequest = 0;
  bool get isLoadingSuggestions => _isLoadingSuggestions;

  bool _isThinking = false;
  bool get isThinking => _isThinking;

  bool _isListening = false;
  bool get isListening => _isListening;

  String _liveTranscript = '';
  String get liveTranscript => _liveTranscript;

  String? _voiceError;
  String? get voiceError => _voiceError;

  String? _playingMessageId;
  String? get playingMessageId => _playingMessageId;

  bool _seeded = false;
  bool _disposed = false;
  bool _submittedCurrentSpeech = false;
  String? _seededLang;
  String? _activeAccountKey;
  String? get activeAccountKey => _activeAccountKey;
  StreamSubscription<ChatStreamEvent>? _streamSub;

  void clearVoiceError() {
    if (_voiceError == null) return;
    _voiceError = null;
    _notify();
  }

  void clearHistoryError() {
    if (_historyError == null) return;
    _historyError = null;
    _notify();
  }

  void _stopActiveInteractions() {
    _streamSub?.cancel();
    unawaited(_voice.stopListening());
    unawaited(_voice.stopSpeaking());
    _isThinking = false;
    _isLoadingSuggestions = false;
    _isListening = false;
    _liveTranscript = '';
    _voiceError = null;
    _playingMessageId = null;
  }

  void ensureSeeded(
    String lang,
    String userName, {
    String accountKey = 'default',
  }) {
    final normalizedKey = accountKey.trim().isEmpty ? 'default' : accountKey.trim();
    if (_activeAccountKey != normalizedKey) {
      _suggestionsRequest++;
      _stopActiveInteractions();
      _chat.setAccount(normalizedKey);
      _activeAccountKey = normalizedKey;
      _seeded = false;
      _seededLang = null;
      _deletingConversationId = null;
      _historyError = null;
      _suggestions = const [];
      _messages.clear();
    }
    if (_seeded && _seededLang == lang) return;
    unawaited(Future<void>.microtask(refreshHistory));
    if (!_seeded) {
      _resetToWelcome(lang, userName);
    }
    _seeded = true;
    _seededLang = lang;
  }

  void clearForSignOut() {
    _suggestionsRequest++;
    _stopActiveInteractions();
    _chat.setAccount('signed_out');
    _activeAccountKey = null;
    _seeded = false;
    _seededLang = null;
    _deletingConversationId = null;
    _historyError = null;
    _suggestions = const [];
    _messages.clear();
    _notify();
  }

  Future<void> refreshHistory() async {
    await _chat.loadHistory();
    _notify();
  }

  void _resetToWelcome(String lang, String userName) {
    final ghName = _greenhouse.greenhouse?.name ?? 'Serre Chott Mariem';
    final fr = lang == 'fr';
    _conversationId = 'conv-${DateTime.now().millisecondsSinceEpoch}';
    _startedAt = DateTime.now();
    _suggestions = const [];
    _messages
      ..clear()
      ..add(
        ChatMessage(
          id: _chat.nextId(),
          author: ChatAuthor.assistant,
          sentAt: DateTime.now(),
          text: fr
              ? 'Bonjour $userName. Je surveille $ghName en temps réel. Posez-moi vos questions sur vos cultures.'
              : "Hello $userName. I'm watching $ghName in real time. Ask me anything about your crops.",
        ),
      );
    unawaited(Future<void>.microtask(() => _loadDynamicSuggestions(lang)));
  }

  Future<void> _loadDynamicSuggestions(
    String lang, {
    String? conversationId,
    List<ChatMessage> messages = const [],
  }) async {
    final targetConvId = _conversationId;
    final requestId = ++_suggestionsRequest;
    _isLoadingSuggestions = true;
    _notify();
    try {
      final loaded = await _chat.fetchSuggestions(
        gh: _greenhouse.greenhouse,
        lang: lang,
        conversationId: conversationId,
        messages: messages,
        previousSuggestions: _suggestions,
      );
      if (_disposed || _conversationId != targetConvId ||
          requestId != _suggestionsRequest) return;
      _isLoadingSuggestions = false;
      _suggestions = loaded;
      if (_messages.any((m) => m.author == ChatAuthor.user)) {
        _archiveCurrent(_messages.first.text);
      }
      _notify();
    } catch (_) {
      if (!_disposed && _conversationId == targetConvId &&
          requestId == _suggestionsRequest) {
        _isLoadingSuggestions = false;
        _notify();
      }
    }
  }

  Future<void> sendQuestion(
    String text,
    String lang, {
    bool viaVoice = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isThinking) return;

    final fr = lang == 'fr';
    final userMsg = ChatMessage(
      id: _chat.nextId(),
      author: ChatAuthor.user,
      text: trimmed,
      sentAt: DateTime.now(),
      viaVoice: viaVoice,
    );
    _messages.add(userMsg);

    final gh = _greenhouse.greenhouse;
    if (gh == null) {
      _isThinking = false;
      _notify();
      return;
    }

    final previousSuggestions = _suggestions;
    _suggestionsRequest++;
    _suggestions = const [];
    _isLoadingSuggestions = false;

    final initialLabel = fr
        ? 'Lecture des capteurs de la serre...'
        : 'Reading greenhouse telemetry...';
    final assistantId = _chat.nextId();
    _messages.add(
      ChatMessage(
        id: assistantId,
        author: ChatAuthor.assistant,
        text: '',
        sentAt: DateTime.now(),
        isStreaming: true,
        activity: AssistantActivity(
          phase: AssistantPhase.context,
          currentLabel: initialLabel,
          steps: [
            AssistantStep(
              phase: AssistantPhase.context,
              label: initialLabel,
            ),
          ],
        ),
      ),
    );
    _isThinking = true;
    _notify();

    await _streamSub?.cancel();
    final completer = Completer<void>();

    void finishStream({
      String? fallbackText,
      ProposedWatering? action,
      List<String>? suggestions,
    }) {
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx != -1) {
        final current = _messages[idx];
        final act = current.activity;
        final doneSteps = (act?.steps ?? [])
            .map((s) => s.completed ? s : s.copyWith(completed: true))
            .toList();
        final toolCount =
            doneSteps.where((s) => s.phase == AssistantPhase.toolCall).length;
        final doneLabel = toolCount > 0
            ? (fr
                ? 'Terminé · $toolCount ${toolCount == 1 ? 'outil' : 'outils'}'
                : 'Done · $toolCount ${toolCount == 1 ? 'tool' : 'tools'}')
            : (fr ? 'Réflexion terminée' : 'Finished thinking');
        final finalText = current.text.isNotEmpty
            ? current.text
            : (fallbackText ?? current.text);
        _messages[idx] = current.copyWith(
          text: finalText,
          action: action ?? current.action,
          isStreaming: false,
          activity: act?.copyWith(
            phase: AssistantPhase.done,
            currentLabel: doneLabel,
            steps: doneSteps,
            isStreaming: false,
          ),
        );
      }
      _suggestions = suggestions == null ? const [] : List.of(suggestions);
      _isLoadingSuggestions = false;
      _isThinking = false;
      _archiveCurrent(trimmed);
      _notify();
      if (!completer.isCompleted) completer.complete();
    }

    _streamSub = _chat.askStream(
      trimmed, gh, lang, previousSuggestions: previousSuggestions,
    ).listen(
      (event) {
        if (_disposed) return;
        final idx = _messages.indexWhere((m) => m.id == assistantId);
        if (idx == -1) return;
        final current = _messages[idx];
        final act = current.activity ??
            AssistantActivity(
              phase: AssistantPhase.thinking,
              currentLabel: initialLabel,
            );

        switch (event) {
          case ChatStatusEvent(:final phase, :final label, :final detail):
            final updatedSteps = act.steps
                .map((s) => s.phase != phase && !s.completed
                    ? s.copyWith(completed: true)
                    : s)
                .toList();
            final alreadyExists = updatedSteps.any(
              (s) => s.phase == phase && s.label == label && !s.completed,
            );
            if (!alreadyExists && label.isNotEmpty) {
              updatedSteps.add(
                AssistantStep(phase: phase, label: label, detail: detail),
              );
            }
            _messages[idx] = current.copyWith(
              activity: act.copyWith(
                phase: phase,
                currentLabel: label.isNotEmpty ? label : act.currentLabel,
                steps: updatedSteps,
              ),
            );
            _notify();

          case ChatThoughtEvent(:final delta):
            final nextPhase = act.phase == AssistantPhase.responding
                ? act.phase
                : AssistantPhase.thinking;
            final nextLabel = act.phase == AssistantPhase.context
                ? (fr ? 'Réflexion en cours...' : 'Thinking...')
                : act.currentLabel;
            _messages[idx] = current.copyWith(
              activity: act.copyWith(
                phase: nextPhase,
                currentLabel: nextLabel,
                thoughtBuffer: act.thoughtBuffer + delta,
              ),
            );
            _notify();

          case ChatToolEvent(:final name, :final status, :final detail):
            final toolLabel = fr
                ? 'Outil : $name'
                : 'Tool: $name';
            final updatedSteps = List<AssistantStep>.from(act.steps);
            if (status == 'calling') {
              updatedSteps.add(
                AssistantStep(
                  phase: AssistantPhase.toolCall,
                  label: toolLabel,
                  detail: detail,
                ),
              );
              _messages[idx] = current.copyWith(
                activity: act.copyWith(
                  phase: AssistantPhase.toolCall,
                  currentLabel:
                      fr ? 'Exécution de $name...' : 'Calling $name...',
                  steps: updatedSteps,
                ),
              );
            } else {
              final stepIdx = updatedSteps.lastIndexWhere(
                (s) => s.phase == AssistantPhase.toolCall && !s.completed,
              );
              if (stepIdx != -1) {
                updatedSteps[stepIdx] = updatedSteps[stepIdx].copyWith(
                  completed: true,
                  detail: detail ?? updatedSteps[stepIdx].detail,
                );
              } else {
                updatedSteps.add(
                  AssistantStep(
                    phase: AssistantPhase.toolCall,
                    label: toolLabel,
                    detail: detail,
                    completed: true,
                  ),
                );
              }
              _messages[idx] = current.copyWith(
                activity: act.copyWith(
                  phase: AssistantPhase.toolCall,
                  currentLabel:
                      fr ? 'Outil terminé : $name' : 'Completed $name',
                  steps: updatedSteps,
                ),
              );
            }
            _notify();

          case ChatTokenEvent(:final delta):
            final updatedSteps = act.steps
                .map((s) => s.phase != AssistantPhase.responding && !s.completed
                    ? s.copyWith(completed: true)
                    : s)
                .toList();
            final respLabel =
                fr ? 'Rédaction de la réponse...' : 'Writing response...';
            if (!updatedSteps
                .any((s) => s.phase == AssistantPhase.responding)) {
              updatedSteps.add(
                AssistantStep(
                  phase: AssistantPhase.responding,
                  label: respLabel,
                ),
              );
            }
            _messages[idx] = current.copyWith(
              text: current.text + delta,
              activity: act.copyWith(
                phase: AssistantPhase.responding,
                currentLabel: respLabel,
                steps: updatedSteps,
              ),
            );
            _notify();

          case ChatSuggestionsLoadingEvent():
            _isLoadingSuggestions = true;
            _notify();

          case ChatDoneEvent(
              :final conversationId,
              :final reply,
              :final action,
              :final suggestions,
            ):
            if (conversationId != null && conversationId.isNotEmpty) {
              _conversationId = conversationId;
            }
            finishStream(
              fallbackText: reply,
              action: action,
              suggestions: suggestions,
            );
        }
      },
      onError: (_) {
        if (!_disposed) finishStream();
      },
      onDone: () {
        if (!_disposed && !completer.isCompleted) {
          finishStream();
        }
      },
      cancelOnError: true,
    );

    await completer.future;
  }

  void _archiveCurrent(String fallbackTitle) {
    final firstUser = _messages.where((m) => m.author == ChatAuthor.user);
    final title = firstUser.isNotEmpty ? firstUser.first.text : fallbackTitle;
    _chat.archive(
      Conversation(
        id: _conversationId,
        title: title,
        startedAt: _startedAt,
        messages: List.of(_messages),
        suggestions: List.of(_suggestions),
      ),
    );
  }

  /// Captures live Speech-to-Text (US #31) and submits on completion.
  Future<void> toggleListening(String lang) async {
    if (_isListening) {
      await _voice.stopListening();
      if (_disposed) return;
      _isListening = false;
      final pending = _liveTranscript.trim();
      _liveTranscript = '';
      _notify();
      if (pending.isNotEmpty && !_submittedCurrentSpeech) {
        _submittedCurrentSpeech = true;
        await sendQuestion(pending, lang, viaVoice: true);
      }
      return;
    }
    if (_isThinking) return;

    if (_playingMessageId != null) {
      await _voice.stopSpeaking();
      _playingMessageId = null;
    }

    _liveTranscript = '';
    _voiceError = null;
    _submittedCurrentSpeech = false;
    _isListening = true;
    _notify();

    final started = await _voice.startListening(
      lang: lang,
      onResult: (recognized, isFinal) {
        if (_disposed || !_isListening) return;
        _liveTranscript = recognized;
        _notify();
        final cleaned = recognized.trim();
        if (isFinal && cleaned.isNotEmpty && !_submittedCurrentSpeech) {
          _submittedCurrentSpeech = true;
          _isListening = false;
          _liveTranscript = '';
          _notify();
          unawaited(_voice.stopListening());
          unawaited(sendQuestion(cleaned, lang, viaVoice: true));
        }
      },
      onDone: () {
        if (_disposed || !_isListening) return;
        _isListening = false;
        final cleaned = _liveTranscript.trim();
        _liveTranscript = '';
        _notify();
        if (cleaned.isNotEmpty && !_submittedCurrentSpeech) {
          _submittedCurrentSpeech = true;
          unawaited(sendQuestion(cleaned, lang, viaVoice: true));
        }
      },
      onError: (errMsg) {
        if (_disposed) return;
        _isListening = false;
        _liveTranscript = '';
        _voiceError = errMsg;
        _notify();
      },
    );

    if (!started && !_disposed && _isListening) {
      _isListening = false;
      _notify();
    }
  }

  /// Speaks or stops Text-to-Speech playback for an assistant reply (US #31).
  Future<void> toggleSpeak(String messageId, String lang) async {
    if (_playingMessageId == messageId) {
      await _voice.stopSpeaking();
      if (_disposed) return;
      _playingMessageId = null;
      _notify();
      return;
    }

    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final msgText = _messages[idx].text.trim();
    if (msgText.isEmpty) return;

    _playingMessageId = messageId;
    _notify();
    await _voice.speak(
      msgText,
      lang: lang,
      onComplete: () {
        if (!_disposed && _playingMessageId == messageId) {
          _playingMessageId = null;
          _notify();
        }
      },
    );
  }

  /// Executes the inline proposed watering action (US #30).
  bool confirmWateringAction(String messageId, {String lang = 'fr'}) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return false;
    final msg = _messages[index];
    final action = msg.action;
    if (action == null || action.state != ActionState.pending) return false;

    final started = _greenhouse.startWatering(action.zoneId, action.seconds);
    if (!started) return false;

    _messages[index] = msg.copyWith(
      action: action.withState(ActionState.executed),
    );
    _archiveCurrent(_messages.first.text);
    _notify();
    unawaited(
      _loadDynamicSuggestions(
        lang,
        conversationId: _conversationId,
        messages: _messages,
      ),
    );
    return true;
  }

  void cancelWateringAction(String messageId, {String lang = 'fr'}) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;
    final msg = _messages[index];
    final action = msg.action;
    if (action == null || action.state != ActionState.pending) return;

    _messages[index] = msg.copyWith(
      action: action.withState(ActionState.cancelled),
    );
    _archiveCurrent(_messages.first.text);
    _notify();
    unawaited(
      _loadDynamicSuggestions(
        lang,
        conversationId: _conversationId,
        messages: _messages,
      ),
    );
  }

  void startNewConversation(String lang, String userName) {
    _stopActiveInteractions();
    _chat.setActiveBackendConversationId(null);
    if (_messages.any((m) => m.author == ChatAuthor.user)) {
      _archiveCurrent(_messages.first.text);
    }
    _resetToWelcome(lang, userName);
    _notify();
  }

  void openConversation(Conversation conv, {String lang = 'fr'}) {
    _stopActiveInteractions();
    _chat.setActiveBackendConversationId(conv.id);
    _suggestions = List.of(conv.suggestions);
    _conversationId = conv.id;
    _startedAt = conv.startedAt;
    _messages
      ..clear()
      ..addAll(conv.messages);
    _notify();
    unawaited(
      _loadDynamicSuggestions(
        lang,
        conversationId: conv.id,
        messages: conv.messages,
      ),
    );
  }

  /// Permanently deletes a saved conversation. If it is currently active,
  /// resets the chat to a fresh welcome screen without re-archiving it.
  Future<bool> deleteConversation(
    String id, {
    required String lang,
    required String userName,
    String? errorMessage,
  }) async {
    if (_deletingConversationId == id) return false;
    final deletingActive = _conversationId == id;
    _deletingConversationId = id;
    _historyError = null;
    _notify();

    try {
      await _chat.deleteConversation(id);
    } catch (_) {
      if (_disposed) return false;
      _deletingConversationId = null;
      _historyError = errorMessage ??
          (lang == 'fr'
              ? 'Impossible de supprimer la conversation.'
              : "Couldn't delete conversation.");
      _notify();
      return false;
    }

    if (_disposed) return false;
    _deletingConversationId = null;
    if (deletingActive || _conversationId == id) {
      _suggestionsRequest++;
      _stopActiveInteractions();
      _chat.setActiveBackendConversationId(null);
      _resetToWelcome(lang, userName);
    }
    _notify();
    return true;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _streamSub?.cancel();
    unawaited(_voice.dispose());
    super.dispose();
  }
}
