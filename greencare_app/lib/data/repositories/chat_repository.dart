import 'dart:async';
import 'dart:convert';

import '../../domain/models/chat.dart';
import '../../domain/models/greenhouse.dart';
import '../services/backend_api_client.dart';
import '../services/chat_storage.dart';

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

class ChatSuggestionsLoadingEvent extends ChatStreamEvent {
  const ChatSuggestionsLoadingEvent();
}

class ChatDoneEvent extends ChatStreamEvent {
  const ChatDoneEvent({
    this.conversationId,
    this.reply,
    this.action,
    this.suggestions = const [],
  });
  final String? conversationId;
  final String? reply;
  final ProposedWatering? action;
  final List<String> suggestions;
}

/// Agronomist LLM repository (US #29/#30/#32). Calls FastAPI `/assistant/chat`
/// when [apiClient] is authenticated, persists conversations locally via
/// [ChatStorage], and syncs saved conversations from `/assistant/conversations`.
class ChatRepository {
  ChatRepository({
    this.latency = const Duration(milliseconds: 1400),
    BackendApiClient? apiClient,
    ChatStorage? storage,
  })  : _api = apiClient,
        _storage = storage ?? createChatStorage();

  static const int _maxPersistedConversations = 50;

  final Duration latency;
  final BackendApiClient? _api;
  final ChatStorage _storage;
  String? _backendConversationId;
  String _accountKey = 'default';
  int _seq = 0;
  bool _localLoaded = false;
  final List<Conversation> _history = [];
  final List<String> _recentStarterSuggestions = [];

  List<Conversation> get history => List.unmodifiable(_history);

  String nextId() => 'msg-${_seq++}';

  void setActiveBackendConversationId(String? id) {
    _backendConversationId = id;
  }

  void setAccount(String accountKey) {
    final nextKey = accountKey.trim().isEmpty ? 'default' : accountKey.trim();
    if (_accountKey == nextKey) return;
    _accountKey = nextKey;
    _history.clear();
    _recentStarterSuggestions.clear();
    _localLoaded = false;
    _backendConversationId = null;
  }

  Future<void> loadHistory() async {
    if (!_localLoaded) {
      _localLoaded = true;
      final raw = await _storage.readRaw(namespace: _accountKey);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final loaded = decoded
                .whereType<Map<String, dynamic>>()
                .map(Conversation.fromJson)
                .where((c) => c.messages.isNotEmpty)
                .toList();
            _mergeConversations(loaded);
          }
        } catch (_) {
          // Ignore corrupted local cache and rebuild from fresh chats.
        }
      }
    }

    final api = _api;
    if (api != null && api.hasToken) {
      try {
        final items = await api.fetchConversations();
        final remote = items
            .map(_conversationFromBackend)
            .whereType<Conversation>()
            .toList();
        final remoteIds = remote.map((c) => c.id).toSet();
        final beforeCount = _history.length;
        // Prune backend-synced conversations that were deleted elsewhere
        // while keeping offline-only ('conv-...') drafts intact.
        _history.removeWhere(
          (c) => !c.id.startsWith('conv-') && !remoteIds.contains(c.id),
        );
        final removedStale = _history.length != beforeCount;
        if (remote.isNotEmpty) {
          _mergeConversations(remote);
        }
        if (remote.isNotEmpty || removedStale) {
          await _persistHistory();
        }
      } catch (_) {
        // Keep locally persisted history when offline or unreachable.
      }
    }
  }

  Conversation? _conversationFromBackend(Map<String, dynamic> raw) {
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final rawMsgs = raw['messages'] as List<dynamic>? ?? const [];
    final msgs = <ChatMessage>[];
    String? firstUserTitle;
    for (var i = 0; i < rawMsgs.length; i++) {
      final item = rawMsgs[i];
      if (item is! Map<String, dynamic>) continue;
      final sender = item['sender']?.toString().toUpperCase() ?? '';
      final text = item['text']?.toString() ?? '';
      if (text.isEmpty) continue;
      final author =
          sender == 'USER' ? ChatAuthor.user : ChatAuthor.assistant;
      if (author == ChatAuthor.user && firstUserTitle == null) {
        firstUserTitle = text;
      }
      final tsSec = (item['timestamp'] as num?)?.toInt();
      final sentAt = tsSec != null
          ? DateTime.fromMillisecondsSinceEpoch(
              tsSec < 100000000000 ? tsSec * 1000 : tsSec,
            )
          : DateTime.now();
      ProposedWatering? action;
      final suggested = item['action_suggested'];
      if (suggested is Map<String, dynamic> &&
          suggested['type']?.toString() == 'IRRIGATION_TRIGGERED') {
        final zId = suggested['zone_id']?.toString() ?? 'zone_1';
        final code = switch (zId) {
          'zone_1' => 'A',
          'zone_2' => 'B',
          'zone_3' => 'C',
          'zone_4' => 'D',
          _ => zId,
        };
        action = ProposedWatering(
          zoneId: zId,
          zoneCode: code,
          seconds: (suggested['duration_seconds'] as num?)?.toInt() ?? 30,
          state: ActionState.executed,
        );
      }
      msgs.add(
        ChatMessage(
          id: '$id-$i',
          author: author,
          text: text,
          sentAt: sentAt,
          action: action,
        ),
      );
    }
    if (msgs.isEmpty) return null;
    final convTs = (raw['timestamp'] as num?)?.toInt();
    final startedAt = convTs != null
        ? DateTime.fromMillisecondsSinceEpoch(
            convTs < 100000000000 ? convTs * 1000 : convTs,
          )
        : msgs.first.sentAt;
    final rawSuggestions = raw['suggestions'] as List<dynamic>? ?? const [];
    final suggestions = rawSuggestions
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return Conversation(
      id: id,
      title: firstUserTitle ?? msgs.first.text,
      startedAt: startedAt,
      messages: msgs,
      suggestions: suggestions,
    );
  }

  void _mergeConversations(List<Conversation> incoming) {
    final byId = <String, Conversation>{
      for (final c in _history) c.id: c,
    };
    for (final next in incoming) {
      final existing = byId[next.id];
      if (existing == null ||
          next.messages.length > existing.messages.length ||
          (next.messages.length == existing.messages.length &&
              (next.startedAt.isAfter(existing.startedAt) ||
                  (next.suggestions.isNotEmpty &&
                      existing.suggestions.isEmpty)))) {
        byId[next.id] = next;
      }
    }
    final sorted = byId.values.toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    _history
      ..clear()
      ..addAll(sorted.take(_maxPersistedConversations));
  }

  Future<void> _persistHistory() async {
    final encoded = jsonEncode(_history.map((c) => c.toJson()).toList());
    await _storage.writeRaw(encoded, namespace: _accountKey);
  }

  void archive(Conversation conversation) {
    if (conversation.messages.length < 2) return;
    _history.removeWhere((c) => c.id == conversation.id);
    _history.insert(0, conversation);
    if (_history.length > _maxPersistedConversations) {
      _history.removeRange(_maxPersistedConversations, _history.length);
    }
    unawaited(_persistHistory());
  }

  /// Deletes a saved conversation from the backend (when synced) and local
  /// account storage. Propagates errors for backend-synced chats so callers
  /// do not mask failed remote deletions.
  Future<void> deleteConversation(String id) async {
    final api = _api;
    if (api != null && api.hasToken && !id.startsWith('conv-')) {
      await api.deleteConversation(id);
    }
    final before = _history.length;
    _history.removeWhere((c) => c.id == id);
    if (_backendConversationId == id) {
      _backendConversationId = null;
    }
    if (_history.length != before) {
      await _persistHistory();
    }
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
    final dryStatus = dry.isDry ? (fr ? 'Sec' : 'Dry') : (fr ? 'Humide' : 'Wet');

    if (q.contains('arros') || q.contains('water') || q.contains('irrig')) {
      final seconds = dry.isDry ? 45 : 25;
      return ChatMessage(
        id: nextId(),
        author: ChatAuthor.assistant,
        sentAt: DateTime.now(),
        text: fr
            ? "Oui, la zone ${dry.code} signale un sol $dryStatus. Les autres zones sont suivies en temps réel et la météo n'annonce pas de pluie. Je propose un arrosage court au pied."
            : 'Yes, zone ${dry.code} currently reports soil status "$dryStatus". Other zones are tracked live and no rain is forecast. I suggest a short root-level watering.',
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
          ? 'Résumé en direct : $t °C, $h % d\'humidité, gaz ${gh.safety.gasStatus}. La zone ${dry.code} indique un sol $dryStatus. Voulez-vous que je planifie un arrosage ?'
          : 'Live summary: $t °C, $h% humidity, gas ${gh.safety.gasStatus}. Zone ${dry.code} soil status is $dryStatus. Shall I schedule a watering?',
    );
  }

  Stream<ChatStreamEvent> askStream(
    String question,
    Greenhouse gh,
    String lang, {
    List<String> previousSuggestions = const [],
  }) async* {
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
          previousSuggestions: previousSuggestions,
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
            case 'suggestions_loading':
              yield const ChatSuggestionsLoadingEvent();
            case 'done':
              yieldedMeaningful = true;
              _backendConversationId = evt['conversation_id']?.toString();
              final action = _parseSuggestedAction(
                evt['action_suggested'],
                gh,
                dry,
              );
              final rawSuggestions = evt['suggestions'];
              final suggestions = rawSuggestions is List
                  ? rawSuggestions
                      .map((e) => e.toString().trim())
                      .where((s) => s.isNotEmpty)
                      .toList()
                  : const <String>[];
              yield ChatDoneEvent(
                conversationId: _backendConversationId,
                reply: evt['reply']?.toString(),
                action: action,
                suggestions: suggestions,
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
    final offlineSuggestions = _buildOfflineSuggestions(
      gh, dry, lang, [...previousSuggestions, question],
    );
    yield ChatDoneEvent(
      reply: offlineMsg.text,
      action: offlineMsg.action,
      suggestions: offlineSuggestions,
    );
  }

  List<String> _buildOfflineSuggestions(
    Greenhouse gh,
    Zone dry,
    String lang,
    List<String> previousSuggestions,
  ) {
    final fr = lang == 'fr';
    final temp = gh.microclimate.airTemperature;
    String key(String text) => text.toLowerCase().replaceAll(
      RegExp(r'\s*\([\d.,]+\s*(?:%|°c)\)|[?!.]'),
      '',
    ).trim();
    final seen = previousSuggestions.map(key).toSet();
    return [
      if (dry.isDry)
        (fr
            ? 'Arroser la zone ${dry.code} (Sol Sec) ?'
            : 'Water zone ${dry.code} (Soil Dry)?')
      else
        (fr ? 'État de la zone ${dry.code} ?' : 'Status of zone ${dry.code}?'),
      if (temp >= 28.0)
        (fr
            ? 'Activer l\'aération (${temp.toStringAsFixed(1)}°C) ?'
            : 'Turn on vents (${temp.toStringAsFixed(1)}°C)?')
      else
        (fr ? 'Comparer les zones' : 'Compare all zones'),
      fr
          ? 'État gaz (${gh.safety.gasStatus}) ?'
          : 'Check gas status (${gh.safety.gasStatus})?',
      fr ? 'Quels capteurs faut-il surveiller ?' : 'Which sensors should I watch?',
      fr ? 'Y a-t-il des alertes actives ?' : 'Are there active alerts?',
      fr ? 'Comment réduire les pertes en eau ?' : 'How can I reduce water loss?',
    ].where((item) => seen.add(key(item))).take(3).toList();
  }

  Future<List<String>> fetchSuggestions({
    Greenhouse? gh,
    required String lang,
    String? conversationId,
    List<ChatMessage> messages = const [],
    List<String> previousSuggestions = const [],
  }) async {
    final account = _accountKey;
    final previous = [
      if (conversationId == null) ..._recentStarterSuggestions,
      ...previousSuggestions,
    ].reversed.take(30).toList().reversed.toList();

    List<String> rememberStarterSuggestions(List<String> suggestions) {
      if (conversationId == null && account == _accountKey) {
        _recentStarterSuggestions
          ..removeWhere(suggestions.contains)
          ..addAll(suggestions);
        if (_recentStarterSuggestions.length > 30) {
          _recentStarterSuggestions.removeRange(
            0, _recentStarterSuggestions.length - 30,
          );
        }
      }
      return suggestions;
    }

    final api = _api;
    if (api != null && api.hasToken) {
      try {
        final serialized = messages
            .where((m) => m.text.trim().isNotEmpty)
            .map(
              (m) => {
                'role': m.author == ChatAuthor.user ? 'user' : 'assistant',
                'text': m.text,
              },
            )
            .toList();
        final remote = await api.fetchSuggestions(
          conversationId: conversationId,
          language: lang,
          messages: serialized,
          previousSuggestions: previous,
        );
        return rememberStarterSuggestions(remote);
      } catch (_) {
        // Fall back to telemetry-grounded suggestions when offline.
      }
    }

    if (gh == null || gh.zones.isEmpty) return const [];
    final driest = [...gh.zones]
      ..sort((a, b) => a.soilMoisture.compareTo(b.soilMoisture));
    return rememberStarterSuggestions(
      _buildOfflineSuggestions(gh, driest.first, lang, previous),
    );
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
