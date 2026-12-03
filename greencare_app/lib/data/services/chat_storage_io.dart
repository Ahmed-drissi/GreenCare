import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_storage.dart';

class _IoChatStorage implements ChatStorage {
  static const String _fileName = 'greencare_chat_history.json';

  Future<File?> _resolveFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_fileName');
    } on MissingPluginException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<String?> readRaw() async {
    try {
      final file = await _resolveFile();
      if (file == null || !await file.exists()) return null;
      return await file.readAsString();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> writeRaw(String data) async {
    try {
      final file = await _resolveFile();
      if (file == null) return;
      await file.writeAsString(data, flush: true);
    } on FileSystemException {
      // Ignore write failures on restricted filesystems.
    }
  }
}

ChatStorage createPlatformChatStorage() => _IoChatStorage();
