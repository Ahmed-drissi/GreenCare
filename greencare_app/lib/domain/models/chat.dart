enum ChatAuthor { user, assistant }

enum ActionState { pending, executed, cancelled }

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
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.author,
    required this.text,
    required this.sentAt,
    this.action,
    this.viaVoice = false,
  });

  final String id;
  final ChatAuthor author;
  final String text;
  final DateTime sentAt;
  final ProposedWatering? action;
  final bool viaVoice;

  ChatMessage copyWith({ProposedWatering? action}) => ChatMessage(
        id: id,
        author: author,
        text: text,
        sentAt: sentAt,
        action: action ?? this.action,
        viaVoice: viaVoice,
      );
}

class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    required this.startedAt,
    required this.messages,
  });

  final String id;
  final String title;
  final DateTime startedAt;
  final List<ChatMessage> messages;
}
