import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Lee en voz alta con la voz del móvil (sin conexión si está instalada).
class Speaker {
  Speaker._();
  static final instance = Speaker._();

  final speaking = ValueNotifier<bool>(false);
  FlutterTts? _tts;
  var _turn = 0;

  /// Lee [parts] una detrás de otra. Devuelve false si el móvil no tiene voz.
  Future<bool> say(List<String> parts, {String lang = 'es-ES'}) async {
    final turn = ++_turn;
    speaking.value = true;
    try {
      final t = _tts ??= FlutterTts();
      await t.awaitSpeakCompletion(true);
      await t.setLanguage(lang);
      await t.setSpeechRate(0.5);
      for (final p in parts) {
        if (turn != _turn) return true;
        await t.speak(p);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (turn == _turn) speaking.value = false;
    }
  }

  Future<void> stop() async {
    _turn++;
    speaking.value = false;
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
