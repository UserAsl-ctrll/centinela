import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/translate.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// «Idiomas y traducción»: qué se traduce, con qué y qué idiomas hay en el
/// móvil. Desde aquí se descargan o se quitan.
class LanguagesScreen extends StatefulWidget {
  const LanguagesScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, required EventBus bus, required DateTime Function() now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LanguagesScreen(board: board, bus: bus, now: now)));

  @override
  State<LanguagesScreen> createState() => _LanguagesScreenState();
}

class _LanguagesScreenState extends State<LanguagesScreen> {
  @override
  void initState() {
    super.initState();
    _send(const _Cmd(refresh: true));
  }

  void _send(_Cmd c) => widget.bus.publish(
    TranslationCommand(
      source: 'ui',
      at: widget.now(),
      enabled: c.enabled,
      wifiOnly: c.wifiOnly,
      auto: c.auto,
      download: c.download,
      remove: c.remove,
      clear: c.clear,
      refresh: c.refresh,
      target: c.target,
    ),
  );

  /// Los idiomas a los que se puede traducir: los más cercanos primero.
  static List<String> _targets(TranslationState s) => {
    s.prefs.target,
    for (final l in const ['es', 'en', 'fr', 'nl', 'de', 'it', 'pt', 'ca'])
      if (s.supported.contains(l)) l,
    ...(s.supported.toList()..sort((a, b) => Langs.name(a).compareTo(Langs.name(b)))),
  }.toList();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Idiomas y traducción'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final s = widget.board.latest<TranslationState>();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.translate_rounded, color: Tone.blue.fg),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Traducción en el móvil', style: Txt.title)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Lo que llega en ruso, chino, persa, polaco y demás se traduce al idioma que elijas (español si no '
                    'eliges otro) dentro del móvil, sin '
                    'conexión, con Google ML Kit: los mismos modelos que Google Translate usa sin red. Pasa por el '
                    'inglés y Google la considera una traducción «casual»: sirve para entender, no para citar. Por '
                    'eso el original está siempre a un toque («ver original»).',
                    style: Txt.bodySoft.copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Siglas y nombres que la máquina suele romper (ВСУ, СВО, БПЛА, NATO…) se protegen con un glosario; '
                    'si las cifras del original no salen iguales, la traducción se marca como dudosa. El serbio se '
                    'translitera y se traduce como croata. Lo que el móvil no sabe traducir lo intenta la IA local, si '
                    'la tienes, y se marca.',
                    style: Txt.bodySoft.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Ui.gap),
            if (s == null)
              const SurfaceCard(child: Text('Esperando al centro de inteligencia…'))
            else if (!s.available && !s.fallback)
              SurfaceCard(child: Text(s.reason ?? 'Este dispositivo no puede traducir.', style: Txt.body))
            else ...[
              SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      value: s.prefs.enabled,
                      onChanged: (v) => _send(_Cmd(enabled: v)),
                      title: const Text('Traducir'),
                      subtitle: const Text('Centro de inteligencia, canales y Mundo: todo lo que llega en otro idioma.'),
                    ),
                    ListTile(
                      title: const Text('Traducir a'),
                      subtitle: const Text('Al cambiarlo se baja el idioma nuevo y se vuelve a traducir.'),
                      trailing: DropdownButton<String>(
                        value: s.prefs.target,
                        underline: const SizedBox.shrink(),
                        onChanged: (v) {
                          if (v != null && v != s.prefs.target) _send(_Cmd(target: v));
                        },
                        items: [
                          for (final l in _targets(s)) DropdownMenuItem(value: l, child: Text(_cap(Langs.name(l)))),
                        ],
                      ),
                    ),
                    SwitchListTile(
                      value: s.prefs.wifiOnly,
                      onChanged: (v) => _send(_Cmd(wifiOnly: v)),
                      title: const Text('Descargar idiomas solo con Wi-Fi'),
                      subtitle: Text(
                        s.prefs.wifiOnly && s.downloading.isNotEmpty
                            ? 'Esperando al Wi-Fi: ${s.downloading.map(Langs.name).join(', ')}. Desactívalo para bajarlos ya con datos (unos 30 MB cada uno).'
                            : 'Cada idioma ocupa unos 30 MB.',
                      ),
                    ),
                    SwitchListTile(
                      value: s.prefs.auto,
                      onChanged: (v) => _send(_Cmd(auto: v)),
                      title: const Text('Descargar solos los idiomas de tus fuentes'),
                      subtitle: const Text('El tuyo, el inglés (puente) y los que usan el centro, tus canales y el Mundo.'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Ui.gap),
              _Summary(state: s, onClear: () => _confirmClear(context)),
              const SizedBox(height: Ui.gap),
              Text('Idiomas de tus fuentes (7 días)', style: Txt.title),
              const SizedBox(height: 6),
              ..._needed(s).map((e) => _LangRow(lang: e.key, count: e.value, state: s, send: _send)),
              const SizedBox(height: Ui.gap),
              Text('Otros idiomas en el móvil', style: Txt.title),
              const SizedBox(height: 6),
              ...() {
                final others = (s.downloaded.difference({...s.needed.keys, ..._siblings(s.needed.keys)}).toList()..sort());
                if (others.isEmpty) return [Text('Ninguno.', style: Txt.bodySoft)];
                return [for (final l in others) _LangRow(lang: l, state: s, send: _send)];
              }(),
              const SizedBox(height: Ui.gap),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Añadir otro idioma', style: Txt.title),
                children: [
                  for (final l in (s.supported.difference(s.downloaded).toList()..sort((a, b) => Langs.name(a).compareTo(Langs.name(b)))))
                    _LangRow(lang: l, state: s, send: _send),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );

  static Iterable<String> _siblings(Iterable<String> langs) => [
    for (final l in langs)
      if (Langs.viaCroatian.contains(l)) 'hr',
  ];

  List<MapEntry<String, int>> _needed(TranslationState s) {
    final l = s.needed.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final to = s.prefs.target;
    return [MapEntry(to, 0), if (to != 'en') MapEntry('en', s.needed['en'] ?? 0), ...l.where((e) => e.key != 'en' && e.key != to)];
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Borrar las traducciones guardadas?'),
        content: const Text('Se volverán a traducir poco a poco. Los idiomas descargados se quedan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok ?? false) _send(const _Cmd(clear: true));
  }
}

class _Cmd {
  const _Cmd({
    this.enabled,
    this.wifiOnly,
    this.auto,
    this.download,
    this.remove,
    this.clear = false,
    this.refresh = false,
    this.target,
  });
  final String? target;
  final bool? enabled;
  final bool? wifiOnly;
  final bool? auto;
  final String? download;
  final String? remove;
  final bool clear;
  final bool refresh;
}

class _Summary extends StatelessWidget {
  const _Summary({required this.state, required this.onClear});
  final TranslationState state;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${s.saved} textos traducidos guardados', style: Txt.body),
          if (s.doubtful > 0) Text('${s.doubtful} marcados como dudosos (las cifras no cuadraban)', style: Txt.bodySoft.copyWith(fontSize: 12)),
          if (s.pending > 0) Text('${s.pending} esperando turno', style: Txt.bodySoft.copyWith(fontSize: 12)),
          Text(
            s.fallback ? 'IA local disponible para idiomas que el móvil no tiene.' : 'Sin IA local: lo que el móvil no sabe traducir se queda en el original.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          if (s.saved > 0)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onClear, child: const Text('Borrar traducciones guardadas')),
            ),
        ],
      ),
    );
  }
}

class _LangRow extends StatelessWidget {
  const _LangRow({required this.lang, required this.state, required this.send, this.count});
  final String lang;
  final int? count;
  final TranslationState state;
  final void Function(_Cmd c) send;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final sibling = Langs.viaCroatian.contains(lang);
    final model = sibling ? 'hr' : lang;
    final onDevice = s.supported.contains(model);
    final have = s.downloaded.contains(model);
    final busy = s.downloading.contains(model);
    final err = s.failed[model];
    final name = Langs.name(lang);
    final status = switch (true) {
      _ when lang == 'es' => have ? 'Destino de todo · en el móvil' : 'Destino de todo · falta descargarlo',
      _ when !onDevice => s.fallback ? 'El móvil no lo tiene: lo intenta la IA local' : 'El móvil no lo tiene: se queda en el original',
      _ when busy => s.prefs.wifiOnly ? 'Descargando (espera al Wi-Fi)…' : 'Descargando…',
      _ when have => sibling ? 'En el móvil (vía croata)' : 'En el móvil',
      _ when err != null => 'No se descargó: $err',
      _ => 'Sin descargar',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${name[0].toUpperCase()}${name.substring(1)}${count != null && count! > 0 ? ' · $count noticias' : ''}', style: Txt.body),
                  Text(status, style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
            if (onDevice && !busy && !have)
              TextButton(onPressed: () => send(_Cmd(download: model)), child: const Text('Descargar'))
            else if (onDevice && have && lang != 'es' && lang != 'en' && !sibling)
              TextButton(onPressed: () => send(_Cmd(remove: model)), child: const Text('Quitar'))
            else if (busy)
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
      ),
    );
  }
}
