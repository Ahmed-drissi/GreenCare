import 'chat_storage_io.dart'
    if (dart.library.js_interop) 'chat_storage_web.dart';

/// Persistence contract for serialized AI chat history, namespaced per account.
abstract class ChatStorage {
  Future<String?> readRaw({String namespace = 'default'});
  Future<void> writeRaw(String data, {String namespace = 'default'});
}

/// Ephemeral storage used in isolated unit/widget tests.
class InMemoryChatStorage implements ChatStorage {
  final Map<String, String> _byNamespace = {};

  @override
  Future<String?> readRaw({String namespace = 'default'}) async =>
      _byNamespace[namespace];

  @override
  Future<void> writeRaw(String data, {String namespace = 'default'}) async {
    _byNamespace[namespace] = data;
  }
}

ChatStorage createChatStorage() => createPlatformChatStorage();
