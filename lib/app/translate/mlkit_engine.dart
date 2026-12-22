import 'dart:io';

import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../core/translate.dart';

/// El traductor del móvil: Google ML Kit, sin conexión, con los mismos
/// modelos que Google Translate usa sin red (unos 30 MB por idioma). Pasa
/// por el inglés y Google lo llama traducción «casual»: por eso la app
/// enseña siempre el original a un toque.
class MlKitEngine implements TranslationEngine {
  MlKitEngine();

  /// Solo en Android e iOS (64 bits). En lo demás, null.
  static MlKitEngine? maybe() => Platform.isAndroid || Platform.isIOS ? MlKitEngine() : null;

  /// Topes de las llamadas al sistema: si ML Kit no contesta, la vuelta
  /// sigue sin traducir en vez de quedarse colgada.
  static const quick = Duration(seconds: 8);
  static const slow = Duration(seconds: 30);

  final _models = OnDeviceTranslatorModelManager();
  final _translators = <String, OnDeviceTranslator>{};
  LanguageIdentifier? _id;

  @override
  Set<String> get supported => {for (final l in TranslateLanguage.values) l.bcpCode};

  @override
  Future<String?> identify(String text) async {
    // Umbral alto: con titulares cortos, mejor «no sé» que un idioma falso.
    final id = _id ??= LanguageIdentifier(confidenceThreshold: 0.7);
    final code = await id.identifyLanguage(text).timeout(quick);
    return code == id.undeterminedLanguageCode ? null : code;
  }

  @override
  Future<bool> hasModel(String lang) => _models.isModelDownloaded(lang).timeout(quick);

  @override
  Future<bool> download(String lang, {bool wifiOnly = true}) => _models.downloadModel(lang, isWifiRequired: wifiOnly);

  @override
  Future<bool> remove(String lang) async {
    final t = _translators.keys.where((k) => k.startsWith('$lang>') || k.endsWith('>$lang')).toList();
    for (final k in t) {
      await _translators.remove(k)?.close();
    }
    return _models.deleteModel(lang);
  }

  @override
  Future<String> translate(String text, {required String from, required String to}) {
    final f = BCP47Code.fromRawValue(from);
    final t = BCP47Code.fromRawValue(to);
    if (f == null || t == null) throw UnsupportedError('El traductor del móvil no tiene $from → $to.');
    final tr = _translators.putIfAbsent('$from>$to', () => OnDeviceTranslator(sourceLanguage: f, targetLanguage: t));
    return tr.translateText(text).timeout(slow);
  }

  @override
  Future<void> close() async {
    for (final t in _translators.values) {
      await t.close();
    }
    _translators.clear();
    await _id?.close();
    _id = null;
  }
}
