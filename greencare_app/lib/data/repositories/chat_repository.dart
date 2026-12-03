import 'dart:async';

import '../../domain/models/chat.dart';
import '../../domain/models/greenhouse.dart';
import '../services/backend_api_client.dart';

sealed class ChatStreamEvent {
  const ChatStreamEvent();
}

class ChatStatusEvent extends ChatStreamEvent {
  const ChatStatusEvent(this.phase, this.label, {this.detail});
  final AssistantPhase phase;
  final String label;
  final String? detail;
}

class ChatThoughtEvent extends ChatStreamEvent {
  const ChatThoughtEvent(this.delta);
  final String delta;
}

class ChatToolEvent extends ChatStreamEvent {
  const ChatToolEvent(this.name, this.status, {this.detail});
  final String name;
  final String status;
  final String? detail;
}

class ChatTokenEvent extends ChatStreamEvent {
  const ChatTokenEvent(this.delta);
  final String delta;
}

class ChatDoneEvent extends ChatStreamEvent {
  const ChatDoneEvent({this.reply, this.action});
  final String? reply;
  final ProposedWatering? action;
}

/// Agronomist LLM repository (US #29/#30/#32). Calls FastAPI `/assistant/chat`
/// when [apiClient] is authenticated, or falls back to local contextual replies
/// in offline/test mode.
class ChatRepository {
  ChatRepository({
    this.latency = const Duration(milliseconds: 1400),
    BackendApiClient? apiClient,
  }) : _api = apiClient;

  final Duration latency;
  final BackendApiClient? _api;
  String? _backendConversationId;
  int _seq = 0;
  final List<Conversation> _history = [];

  List<Conversation> get history => List.unmodifiable(_history);

  String nextId() => 'msg-${_seq++}';

  void seedHistory(String lang) {
    if (_history.isNotEmpty) return;
    final now = DateTime.now();
    final fr = lang == 'fr';
    _history.addAll([
      Conversation(
        id: 'conv-1',
        title: fr ? 'Feuilles jaunes sur les tomates' : 'Yellow leaves on tomatoes',
        startedAt: now.subtract(const Duration(days: 1, hours: 2)),
        messages: [
          ChatMessage(
            id: nextId(),
            author: ChatAuthor.user,
            text: fr
                ? 'Les feuilles basses des tomates jaunissent, que faire ?'
                : 'Lower tomato leaves are turning yellow, what should I do?',
            sentAt: now.subtract(const Duration(days: 1, hours: 2)),
          ),
          ChatMessage(
            id: nextId(),
            author: ChatAuthor.assistant,
            text: fr
                ? "Avec 58 % d'humidité du sol, ce n'est pas un manque d'eau. Un jaunissement par le bas en stade adulte indique souvent une carence en azote : apportez un engrais équilibré dilué."
                : 'With 58% soil moisture this is not a water issue. Bottom-up yellowing at the adult stage usually points to nitrogen deficiency: feed a diluted balanced fertiliser.',
            sentAt: now.subtract(const Duration(days: 1, hours: 2)),
          ),
        ],
      ),
      Conversation(
        id: 'conv-2',
        title: fr ? 'Photopériode du basilic' : 'Basil photoperiod',
        startedAt: now.subtract(const Duration(days: 3)),
        messages: [
          ChatMessage(
            id: nextId(),
            author: ChatAuthor.user,
            text: fr
                ? 'Combien de lumière pour les jeunes basilics ?'
                : 'How much light do young basil plants need?',
            sentAt: now.subtract(const Duration(days: 3)),
          ),
          ChatMessage(
            id: nextId(),
            author: ChatAuthor.assistant,
            text: fr
                ? 'Au stade enfant, visez 16 h par jour. Les LED d\'appoint complètent automatiquement la lumière naturelle.'
                : 'At the seedling stage aim for 16 h a day. The grow lights top up natural light automatically.',
            sentAt: now.subtract(const Duration(days: 3)),
          ),
        ],
      ),
    ]);
  }

  void archive(Conversation conversation) {
    if (conversation.messages.length < 2) return;
    _history.removeWhere((c) => c.id == conversation.id);
    _history.insert(0, conversation);
  }

  ProposedWatering? _parseSuggestedAction(
    dynamic suggested,
    Greenhouse gh,
    Zone fallbackZone,
  ) {
    if (suggested is! Map<String, dynamic>) return null;
    final type = suggested['type']?.toString() ?? '';
    if (type != 'IRRIGATION_TRIGGERED') return null;
    final zId = suggested['zone_id']?.toString() ?? fallbackZone.id;
    final z = gh.zoneById(zId) ?? fallbackZone;
    final secs = (suggested['duration_seconds'] as num?)?.toInt() ?? 30;
    return ProposedWatering(
      zoneId: z.id,
      zoneCode: z.code,
      seconds: secs,
      state: ActionState.executed,
    );
  }

  AssistantPhase _parsePhase(String? raw) {
    return switch (raw) {
      'context' => AssistantPhase.context,
      'thinking' => AssistantPhase.thinking,
      'tool_call' => AssistantPhase.toolCall,
      'responding' => AssistantPhase.responding,
      'done' => AssistantPhase.done,
      _ => AssistantPhase.thinking,
    };
  }

  ChatMessage _buildOfflineReply(
    String question,
    Greenhouse gh,
    Zone dry,
    String lang,
  ) {
    final fr = lang == 'fr';
    final q = question.toLowerCase();
    final t = gh.microclimate.airTemperature.toStringAsFixed(1);
    final h = gh.microclimate.airHumidity.round();
    final m = dry.soilMoisture.round();

    if (q.contains('arros') || q.contains('water') || q.contains('irrig')) {
      final seconds = dry.soilMoisture < 35 ? 45 : 25;
      return ChatMessage(
        id: nextId(),
        author: ChatAuthor.assistant,
        sentAt: DateTime.now(),
        text: fr
            ? "Oui, mais seulement la zone ${dry.code}. Son humidité est à $m %, sous le seuil de 35 %. Les autres zones sont dans la plage optimale et la météo n'annonce pas de pluie. Je propose un arrosage court au pied."
            : 'Yes, but only zone ${dry.code}. Its moisture is at $m%, below the 35% threshold. The other zones are within the optimal range and no rain is forecast. I suggest a short root-level watering.',
        action: ProposedWatering(
          zoneId: dry.id,
          zoneCode: dry.code,
          seconds: seconds,
        ),
      );
    }
    if (q.contains('sec') ||
        q.contains('assèch') ||
        q.contains('dry') ||
        q.contains('zone b')) {
      return ChatMessage(
        id: nextId(),
        author: ChatAuthor.assistant,
        sentAt: DateTime.now(),
        text: fr
            ? 'La zone ${dry.code} perd environ 2 points par heure. Les jeunes plants en stade enfant reçoivent 16 h de LED, ce qui augmente leur transpiration. Pensez à un arrosage plus fréquent mais plus court.'
            : 'Zone ${dry.code} is losing about 2 points per hour. Seedlings receive 16 h of LED light, which increases transpiration. Water more often but for shorter periods.',
        action: ProposedWatering(
          zoneId: dry.id,
          zoneCode: dry.code,
          seconds: 30,
        ),
      );
    }
    if (q.contains('chaud') ||
        q.contains('hot') ||
        q.contains('temp') ||
        q.contains('tomat')) {
      return ChatMessage(
        id: nextId(),
        author: ChatAuthor.assistant,
        sentAt: DateTime.now(),
        text: fr
            ? "Il fait $t °C pour $h % d'humidité. Les tomates tolèrent bien jusqu'à 29 °C ; au-delà de 30 °C l'aération s'ouvre automatiquement. Aucune action nécessaire pour l'instant."
            : "It's $t °C with $h% humidity. Tomatoes are comfortable up to 29 °C; above 30 °C the vents open automatically. No action needed right now.",
      );
    }
    return ChatMessage(
      id: nextId(),
      author: ChatAuthor.assistant,
      sentAt: DateTime.now(),
      text: fr
          ? 'Résumé en direct : $t °C, $h % d\'humidité, réservoir à ${gh.tank.percent} %. La zone ${dry.code} est la plus sèche ($m %). Voulez-vous que je planifie un arrosage ?'
          : 'Live summary: $t °C, $h% humidity, reservoir at ${gh.tank.percent}%. Zone ${dry.code} is the driest ($m%). Shall I schedule a watering?',
    );
  }

  Stream<ChatStreamEvent> askStream(
    String question,
    Greenhouse gh,
    String lang,
  ) async* {
    final driest = [...gh.zones]
      ..sort((a, b) => a.soilMoisture.compareTo(b.soilMoisture));
    final dry = driest.first;
    final fr = lang == 'fr';

    final api = _api;
    if (api != null && api.hasToken) {
      var yieldedMeaningful = false;
      try {
        await for (final evt in api.streamChat(
          message: question,
          zoneId: dry.id,
          conversationId: _backendConversationId,
        )) {
          final type = evt['type']?.toString() ?? '';
          switch (type) {
            case 'status':
              yield ChatStatusEvent(
                _parsePhase(evt['phase']?.toString()),
                evt['label']?.toString() ?? '',
                detail: evt['detail']?.toString(),
              );
            case 'thought':
              final delta = evt['delta']?.toString() ?? '';
              if (delta.isNotEmpty) yield ChatThoughtEvent(delta);
            case 'tool':
              yieldedMeaningful = true;
              yield ChatToolEvent(
                evt['name']?.toString() ?? 'tool',
                evt['status']?.toString() ?? 'calling',
                detail: evt['detail']?.toString(),
              );
            case 'token':
              final delta = evt['delta']?.toString() ?? '';
              if (delta.isNotEmpty) {
                yieldedMeaningful = true;
                yield ChatTokenEvent(delta);
              }
            case 'done':
              yieldedMeaningful = true;
              _backendConversationId = evt['conversation_id']?.toString();
              final action = _parseSuggestedAction(
                evt['action_suggested'],
                gh,
                dry,
              );
              yield ChatDoneEvent(
                reply: evt['reply']?.toString(),
                action: action,
              );
          }
        }
        if (yieldedMeaningful) return;
      } catch (_) {
        if (yieldedMeaningful) {
          yield const ChatDoneEvent();
          return;
        }
      }
    }

    yield ChatStatusEvent(
      AssistantPhase.context,
      fr ? 'Lecture des capteurs de la serre...' : 'Reading greenhouse telemetry...',
    );
    yield ChatStatusEvent(
      AssistantPhase.thinking,
      fr ? 'Analyse agronomique...' : 'Analyzing telemetry...',
    );
    await Future<void>.delayed(latency);

    final offlineMsg = _buildOfflineReply(question, gh, dry, lang);
    yield ChatStatusEvent(
      AssistantPhase.responding,
      fr ? 'Rédaction de la réponse...' : 'Writing response...',
    );
    final throttleWords = latency > const Duration(milliseconds: 50);
    for (final match in RegExp(r'\S+\s*|\n+').allMatches(offlineMsg.text)) {
      final chunk = match.group(0);
      if (chunk != null && chunk.isNotEmpty) {
        yield ChatTokenEvent(chunk);
        if (throttleWords) {
          await Future<void>.delayed(const Duration(milliseconds: 18));
        }
      }
    }
    yield ChatDoneEvent(reply: offlineMsg.text, action: offlineMsg.action);
  }

  Future<ChatMessage> ask(
    String question,
    Greenhouse gh,
    String lang,
  ) async {
    final driest = [...gh.zones]
      ..sort((a, b) => a.soilMoisture.compareTo(b.soilMoisture));
    final dry = driest.first;

    final api = _api;
    if (api != null && api.hasToken) {
      try {
        final resp = await api.sendChat(
          message: question,
          zoneId: dry.id,
          conversationId: _backendConversationId,
        );
        _backendConversationId = resp['conversation_id']?.toString();
        final replyText = (resp['reply'] ?? '').toString();
        final action = _parseSuggestedAction(resp['action_suggested'], gh, dry);
        return ChatMessage(
          id: nextId(),
          author: ChatAuthor.assistant,
          sentAt: DateTime.now(),
          text: replyText,
          action: action,
        );
      } catch (_) {
        // Fallback to local grounded reply if backend request fails temporarily.
      }
    }

    await Future<void>.delayed(latency);
    return _buildOfflineReply(question, gh, dry, lang);
  }

  /// Mock speech-to-text transcript.
  String transcribe(String lang) => lang == 'fr'
      ? 'Faut-il arroser la zone B aujourd\'hui ?'
      : 'Should I water zone B today?';
}
