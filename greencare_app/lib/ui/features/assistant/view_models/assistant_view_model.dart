import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/chat_repository.dart';
import '../../../../data/repositories/greenhouse_repository.dart';
import '../../../../domain/models/chat.dart';

/// State & commands for the AI Agronomist Assistant (US #29-#32).
class AssistantViewModel extends ChangeNotifier {
  AssistantViewModel({
    required ChatRepository chatRepository,
    required GreenhouseRepository greenhouseRepository,
  })  : _chat = chatRepository,
        _greenhouse = greenhouseRepository;

  final ChatRepository _chat;
  final GreenhouseRepository _greenhouse;

  String _conversationId = 'conv-active';
  DateTime _startedAt = DateTime.now();
  final List<ChatMessage> _messages = [];
  List<ChatMessage> get messages => List.unmodifiable(_messages);

  List<Conversation> get history => _chat.history;

  bool _isThinking = false;
  bool get isThinking => _isThinking;

  bool _isListening = false;
  bool get isListening => _isListening;

  String? _playingMessageId;
  String? get playingMessageId => _playingMessageId;

  bool _seeded = false;
  bool _disposed = false;
  String? _seededLang;
  Timer? _listenTimer;
  Timer? _speakTimer;
  StreamSubscription<ChatStreamEvent>? _streamSub;

  void ensureSeeded(String lang, String userName) {
    if (_seeded && _seededLang == lang) return;
    _chat.seedHistory(lang);
    if (!_seeded) {
      _resetToWelcome(lang, userName);
    }
    _seeded = true;
    _seededLang = lang;
  }

  void _resetToWelcome(String lang, String userName) {
    final ghName = _greenhouse.greenhouse?.name ?? 'Serre Chott Mariem';
    final fr = lang == 'fr';
    _conversationId = 'conv-${DateTime.now().millisecondsSinceEpoch}';
    _startedAt = DateTime.now();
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

    void finishStream({String? fallbackText, ProposedWatering? action}) {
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
      _isThinking = false;
      _archiveCurrent(trimmed);
      _notify();
      if (!completer.isCompleted) completer.complete();
    }

    _streamSub = _chat.askStream(trimmed, gh, lang).listen(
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

          case ChatDoneEvent(:final reply, :final action):
            finishStream(fallbackText: reply, action: action);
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
      ),
    );
  }

  /// Simulates speech-to-text capture (US #31) and immediately submits it.
  void toggleListening(String lang) {
    if (_isListening) {
      _listenTimer?.cancel();
      _isListening = false;
      _notify();
      return;
    }
    if (_isThinking) return;
    _isListening = true;
    _notify();
    _listenTimer = Timer(const Duration(milliseconds: 1400), () {
      if (_disposed || !_isListening) return;
      _isListening = false;
      _notify();
      sendQuestion(_chat.transcribe(lang), lang, viaVoice: true);
    });
  }

  /// Simulates text-to-speech playback for an assistant reply (US #31).
  void toggleSpeak(String messageId) {
    _speakTimer?.cancel();
    if (_playingMessageId == messageId) {
      _playingMessageId = null;
      _notify();
      return;
    }
    _playingMessageId = messageId;
    _notify();
    _speakTimer = Timer(const Duration(seconds: 4), () {
      if (_disposed) return;
      _playingMessageId = null;
      _notify();
    });
  }

  /// Executes the inline proposed watering action (US #30).
  bool confirmWateringAction(String messageId) {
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
    return true;
  }

  void cancelWateringAction(String messageId) {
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
  }

  void startNewConversation(String lang, String userName) {
    _listenTimer?.cancel();
    _speakTimer?.cancel();
    _streamSub?.cancel();
    _isThinking = false;
    _isListening = false;
    _playingMessageId = null;
    if (_messages.any((m) => m.author == ChatAuthor.user)) {
      _archiveCurrent(_messages.first.text);
    }
    _resetToWelcome(lang, userName);
    _notify();
  }

  void openConversation(Conversation conv) {
    _listenTimer?.cancel();
    _speakTimer?.cancel();
    _streamSub?.cancel();
    _isThinking = false;
    _isListening = false;
    _playingMessageId = null;
    _conversationId = conv.id;
    _startedAt = conv.startedAt;
    _messages
      ..clear()
      ..addAll(conv.messages);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _listenTimer?.cancel();
    _speakTimer?.cancel();
    _streamSub?.cancel();
    super.dispose();
  }
}
