import 'chat_storage_io.dart'
    if (dart.library.js_interop) 'chat_storage_web.dart';

/// Persistence contract for serialized AI chat history.
abstract class ChatStorage {
  Future<String?> readRaw();
  Future<void> writeRaw(String data);
}

/// Ephemeral storage used in isolated unit/widget tests.
class InMemoryChatStorage implements ChatStorage {
  String? _data;

  @override
  Future<String?> readRaw() async => _data;

  @override
  Future<void> writeRaw(String data) async {
    _data = data;
  }
}

ChatStorage createChatStorage() => createPlatformChatStorage();
