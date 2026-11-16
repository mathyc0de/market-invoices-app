import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// A file opened in or shared to the app from another app (WhatsApp, file
/// manager...). Either [content] or [error] is set.
class IncomingListFile {
  const IncomingListFile({this.content, this.error});

  final String? content;

  /// User-facing (pt-BR) reason why the file could not be read.
  final String? error;

  static IncomingListFile? _fromPlatform(Object? arguments) {
    if (arguments is! Map) return null;
    final content = arguments['content'];
    final error = arguments['error'];
    if (content is String) return IncomingListFile(content: content);
    if (error is String) return IncomingListFile(error: error);
    return null;
  }
}

/// Bridge to `MainActivity`, which reads files received through Android
/// `ACTION_VIEW` / `ACTION_SEND` intents.
class IncomingListChannel {
  IncomingListChannel._();

  static const MethodChannel _channel =
      MethodChannel('market_invoices/incoming_list');

  /// File that launched the app, if any. It is handed out only once.
  static Future<IncomingListFile?> takeInitialFile() async {
    try {
      return IncomingListFile._fromPlatform(
        await _channel.invokeMethod<Object?>('takeInitialFile'),
      );
    } on MissingPluginException {
      return null; // Not running on Android.
    } on PlatformException catch (e) {
      debugPrint('Erro ao ler arquivo recebido: $e');
      return null;
    }
  }

  /// Calls [onFile] for files received while the app is already running.
  /// Passing `null` removes the handler.
  static void setHandler(void Function(IncomingListFile file)? onFile) {
    if (onFile == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onFileReceived') return;
      final file = IncomingListFile._fromPlatform(call.arguments);
      if (file != null) onFile(file);
    });
  }
}
