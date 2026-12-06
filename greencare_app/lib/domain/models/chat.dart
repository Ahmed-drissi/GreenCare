enum ChatAuthor { user, assistant }

enum ActionState { pending, executed, cancelled }

enum AssistantPhase { context, thinking, toolCall, responding, done }

class AssistantStep {
  const AssistantStep({
    required this.phase,
    required this.label,
    this.detail,
    this.completed = false,
  });

  final AssistantPhase phase;
  final String label;
  final String? detail;
  final bool completed;

  AssistantStep copyWith({
    AssistantPhase? phase,
    String? label,
    String? detail,
    bool? completed,
  }) =>
      AssistantStep(
        phase: phase ?? this.phase,
        label: label ?? this.label,
        detail: detail ?? this.detail,
        completed: completed ?? this.completed,
      );
}

class AssistantActivity {
  const AssistantActivity({
    required this.phase,
    required this.currentLabel,
    this.steps = const [],
    this.thoughtBuffer = '',
    this.isStreaming = true,
  });

  final AssistantPhase phase;
  final String currentLabel;
  final List<AssistantStep> steps;
  final String thoughtBuffer;
  final bool isStreaming;

  AssistantActivity copyWith({
    AssistantPhase? phase,
    String? currentLabel,
    List<AssistantStep>? steps,
    String? thoughtBuffer,
    bool? isStreaming,
  }) =>
      AssistantActivity(
        phase: phase ?? this.phase,
        currentLabel: currentLabel ?? this.currentLabel,
        steps: steps ?? this.steps,
        thoughtBuffer: thoughtBuffer ?? this.thoughtBuffer,
        isStreaming: isStreaming ?? this.isStreaming,
      );
}

/// Concrete action the assistant proposes inside the chat (US #30).
class ProposedWatering {
  const ProposedWatering({
    required this.zoneId,
    required this.zoneCode,
    required this.seconds,
    this.state = ActionState.pending,
  });

  final String zoneId;
  final String zoneCode;
  final int seconds;
  final ActionState state;

  ProposedWatering withState(ActionState next) => ProposedWatering(
        zoneId: zoneId,
        zoneCode: zoneCode,
        seconds: seconds,
        state: next,
      );

  Map<String, dynamic> toJson() => {
        'zoneId': zoneId,
        'zoneCode': zoneCode,
        'seconds': seconds,
        'state': state.name,
      };

  factory ProposedWatering.fromJson(Map<String, dynamic> json) {
    final rawState = json['state']?.toString() ?? 'pending';
    final state = ActionState.values.firstWhere(
      (s) => s.name == rawState,
      orElse: () => ActionState.pending,
    );
    return ProposedWatering(
      zoneId: json['zoneId']?.toString() ?? 'zone_1',
      zoneCode: json['zoneCode']?.toString() ?? 'A',
      seconds: (json['seconds'] as num?)?.toInt() ?? 30,
      state: state,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.author,
    required this.text,
    required this.sentAt,
    this.action,
    this.viaVoice = false,
    this.activity,
    this.isStreaming = false,
  });

  final String id;
  final ChatAuthor author;
  final String text;
  final DateTime sentAt;
  final ProposedWatering? action;
  final bool viaVoice;
  final AssistantActivity? activity;
  final bool isStreaming;

  ChatMessage copyWith({
    String? text,
    ProposedWatering? action,
    AssistantActivity? activity,
    bool? isStreaming,
  }) =>
      ChatMessage(
        id: id,
        author: author,
        text: text ?? this.text,
        sentAt: sentAt,
        action: action ?? this.action,
        viaVoice: viaVoice,
        activity: activity ?? this.activity,
        isStreaming: isStreaming ?? this.isStreaming,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': author.name,
        'text': text,
        'sentAt': sentAt.millisecondsSinceEpoch,
        if (action != null) 'action': action!.toJson(),
        'viaVoice': viaVoice,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final rawAuthor = json['author']?.toString() ?? 'assistant';
    final author =
        rawAuthor == 'user' ? ChatAuthor.user : ChatAuthor.assistant;
    final rawAction = json['action'];
    final sentMs = (json['sentAt'] as num?)?.toInt();
    return ChatMessage(
      id: json['id']?.toString() ?? 'msg-0',
      author: author,
      text: json['text']?.toString() ?? '',
      sentAt: sentMs != null
          ? DateTime.fromMillisecondsSinceEpoch(sentMs)
          : DateTime.now(),
      action: rawAction is Map<String, dynamic>
          ? ProposedWatering.fromJson(rawAction)
          : null,
      viaVoice: json['viaVoice'] == true,
    );
  }
}

class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    required this.startedAt,
    required this.messages,
    this.suggestions = const [],
  });

  final String id;
  final String title;
  final DateTime startedAt;
  final List<ChatMessage> messages;
  final List<String> suggestions;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'startedAt': startedAt.millisecondsSinceEpoch,
        'messages': messages.map((m) => m.toJson()).toList(),
        if (suggestions.isNotEmpty) 'suggestions': suggestions,
      };

  factory Conversation.fromJson(Map<String, dynamic> json) {
    final startedMs = (json['startedAt'] as num?)?.toInt();
    final rawMessages = json['messages'] as List<dynamic>? ?? const [];
    final rawSuggestions = json['suggestions'] as List<dynamic>? ?? const [];
    return Conversation(
      id: json['id']?.toString() ?? 'conv-0',
      title: json['title']?.toString() ?? '',
      startedAt: startedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(startedMs)
          : DateTime.now(),
      messages: rawMessages
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList(),
      suggestions: rawSuggestions
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList(),
    );
  }
}
