import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../imint/cloud_vision.dart';
import '../map/tile_cache.dart';
import '../sat/sat_service.dart';
import '../screens/world_home.dart' show openSource;
import '../ui/tokens.dart';
import 'user_keys.dart';

/// «Fuentes y claves»: cuentas gratuitas y opcionales del usuario. Todo
/// funciona sin ellas; con ellas, se ve más (imágenes recientes, radar…).
/// Se guardan cifradas en el móvil y solo se envían a su propio servicio.
class KeysScreen extends StatefulWidget {
  const KeysScreen({super.key, this.keys, this.service});
  final UserKeys? keys;
  final SatService? service;

  static Future<void> open(BuildContext context, {UserKeys? keys, SatService? service}) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => KeysScreen(keys: keys, service: service)));

  @override
  State<KeysScreen> createState() => _KeysScreenState();
}

class _KeysScreenState extends State<KeysScreen> {
  late final UserKeys _keys = widget.keys ?? UserKeys();
  late final SatService _svc = widget.service ?? SatService(keys: _keys);
  final _ctl = {for (final s in UserKeySpecs.all) s.id: TextEditingController()};
  final _saved = <String>{};
  String? _check;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final have = <String>{};
    for (final s in UserKeySpecs.all) {
      final v = await _keys.get(s.id);
      if (v != null && v.isNotEmpty) have.add(s.id);
    }
    if (!mounted) return;
    setState(() {
      _saved
        ..clear()
        ..addAll(have);
    });
  }

  Future<void> _save(KeySpec s) async {
    final v = _ctl[s.id]!.text.trim();
    if (v.isEmpty) return;
    await _keys.set(s.id, v);
    TileCache.shared.resetHealth(s.id);
    _ctl[s.id]!.clear();
    if (mounted) {
      setState(() => _saved.add(s.id));
      FocusScope.of(context).unfocus();
    }
  }

  Future<void> _delete(KeySpec s) async {
    await _keys.set(s.id, null);
    TileCache.shared.resetHealth(s.id);
    if (mounted) setState(() => _saved.remove(s.id));
  }

  Future<void> _checkCdse() async {
    setState(() {
      _checking = true;
      _check = null;
    });
    final issue = await _svc.checkCopernicus();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _check = issue?.message ?? 'Copernicus acepta la cuenta: ya puedes usar sus mosaicos y su radar corregido del relieve.';
    });
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = <String, List<KeySpec>>{};
    for (final s in UserKeySpecs.all) {
      (services[s.service] ??= []).add(s);
    }
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Fuentes y claves'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Todas son opcionales y, salvo SkyFi, gratuitas: Centinela funciona sin ellas. Se guardan cifradas en este '
            'móvil y solo se envían a su propio servicio. No las escribas nunca en un chat.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          for (final MapEntry(key: service, value: specs) in services.entries) ...[
            if (specs.first.id == UserKeySpecs.gemini) ...[
              const SizedBox(height: 28),
              Text('SEGUNDA OPINIÓN CON IA (VIGÍA POR SATÉLITE)', style: Txt.label),
              const SizedBox(height: 4),
              Text(
                'Opcional: la IA del móvil ya explica cada cambio sin conexión. Con una de estas claves puedes pedir, con '
                'un botón, que otra IA mire el mismo antes y después. Solo se manda eso (imágenes públicas Sentinel, los '
                'datos públicos del sitio y lo medido), nunca nada tuyo. La clave se guarda cifrada en este móvil y solo va '
                'a su servicio. Se usa la primera que haya: Gemini, OpenAI o Anthropic. Modelos por defecto: '
                '${[for (final p in CloudVisionProvider.values) '${p.label} ${p.defaultModel}'].join(', ')}.',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ],
            if (specs.first.id == UserKeySpecs.skyfi) ...[
              const SizedBox(height: 28),
              Text('ALTA RESOLUCIÓN DE PAGO (OPCIONAL)', style: Txt.label),
              const SizedBox(height: 4),
              Text(
                'No hace falta: la alta resolución gratuita (Wayback y datos abiertos) funciona sin nada. SkyFi es un '
                'mercado de imágenes de pago; con su clave, Centinela enseña su catálogo, pero nunca compra sin que lo '
                'confirmes con el precio a la vista ni por encima del tope mensual (0 USD por defecto).',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: Text(service.toUpperCase(), style: Txt.caption)),
                TextButton(onPressed: () => openSource(specs.first.url), child: const Text('Crear cuenta')),
              ],
            ),
            Text(specs.first.help, style: Txt.bodySoft.copyWith(fontSize: 12)),
            for (final s in specs) ...[
              const SizedBox(height: 8),
              if (_saved.contains(s.id))
                Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 16, color: Tone.green.fg),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${s.label}: guardada', style: Txt.body.copyWith(fontSize: 13))),
                    TextButton(onPressed: () => _delete(s), child: const Text('Borrar')),
                  ],
                )
              else
                TextField(
                  key: Key('key-${s.id}'),
                  controller: _ctl[s.id],
                  obscureText: s.secret,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: Txt.body,
                  decoration: InputDecoration(
                    labelText: s.label,
                    filled: true,
                    fillColor: Ui.card,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    suffixIcon: IconButton(
                      tooltip: 'Guardar',
                      icon: const Icon(Icons.check_rounded),
                      onPressed: () => _save(s),
                    ),
                  ),
                  onSubmitted: (_) => _save(s),
                ),
            ],
            if (specs.first.id == UserKeySpecs.cdseId) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _checking ? null : _checkCdse,
                    child: Text(_checking ? 'Comprobando…' : 'Comprobar'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FutureBuilder<PuMeter>(
                      future: _svc.meter(),
                      builder: (context, snap) => Text(
                        snap.data == null
                            ? ''
                            : '${snap.data!.usedIn(DateTime.now()).toStringAsFixed(1)} de ${Cdse.monthlyUnits.round()} '
                                  'unidades usadas este mes',
                        style: Txt.caption.copyWith(fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
              if (_check case final c?) ...[
                const SizedBox(height: 6),
                Text(c, style: Txt.body.copyWith(fontSize: 12)),
              ],
            ],
          ],
        ],
      ),
    );
  }
}
