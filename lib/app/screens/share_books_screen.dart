import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../library/library.dart';
import '../library/share.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Pasar libros a otro móvil por la wifi local, sin internet: uno comparte y
/// dicta su dirección y su código; el otro los escribe y elige qué bajar.
class ShareBooksScreen extends StatefulWidget {
  const ShareBooksScreen({super.key, required this.library, this.startShare = BookShare.start});
  final BookLibrary library;

  /// Inyectable en tests.
  final Future<BookShare> Function(BookLibrary library) startShare;

  @override
  State<ShareBooksScreen> createState() => _ShareBooksScreenState();
}

class _ShareBooksScreenState extends State<ShareBooksScreen> {
  BookShare? _share;
  List<String> _addresses = const [];
  String? _shareError;
  Timer? _tick;

  final _address = TextEditingController();
  final _code = TextEditingController();
  Future<List<PeerBook>>? _peer;

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_share?.close());
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _startSharing() async {
    try {
      final s = await widget.startShare(widget.library);
      final a = await s.addresses();
      if (!mounted) {
        await s.close();
        return;
      }
      setState(() {
        _share = s;
        _addresses = a;
        _shareError = null;
      });
      // Para ver cuántas descargas se han pedido.
      _tick = Timer.periodic(const Duration(seconds: 2), (_) => mounted ? setState(() {}) : null);
    } on Object catch (e) {
      setState(() => _shareError = 'No se pudo compartir: $e');
    }
  }

  Future<void> _stopSharing() async {
    _tick?.cancel();
    await _share?.close();
    setState(() => _share = null);
  }

  void _look() {
    final base = BookShare.peerBase(_address.text);
    final code = _code.text.trim();
    if (base == null) {
      setState(() => _peer = Future<List<PeerBook>>.error(const FormatException('Escribe la dirección que te dicta, p. ej. 192.168.43.1:8790.')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _peer = BookShare.list(base, code));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Pasar libros a otro móvil'), backgroundColor: Ui.bg),
      body: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(
              'Sin internet: los dos móviles en la misma wifi, o uno con el punto de acceso activado y el otro '
              'conectado a él. Se comprueba que cada libro llegue entero.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: Ui.gap),
            _sharePanel(),
            const SizedBox(height: Ui.gap),
            _receivePanel(),
          ],
        ),
      ),
    );
  }

  Widget _sharePanel() {
    final s = _share;
    final n = widget.library.books.length;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.upload_rounded, label: 'Dar mis libros', tone: Tone.green),
            trailing: '$n ${n == 1 ? 'libro' : 'libros'}',
          ),
          const SizedBox(height: 12),
          if (s == null) ...[
            Text(
              n == 0 ? 'Aún no tienes libros que dar.' : 'El otro móvil verá tus libros y elegirá cuáles copiar.',
              style: Txt.body,
            ),
            if (_shareError case final e?) ...[const SizedBox(height: 8), Text(e, style: Txt.bodySoft)],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: n == 0 ? null : _startSharing,
              icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
              label: const Text('Compartir'),
            ),
          ] else ...[
            Text('Díctale esto al otro móvil:', style: Txt.body),
            const SizedBox(height: 10),
            if (_addresses.isEmpty)
              Text(
                'No estás conectado a ninguna wifi. Activa el punto de acceso o conéctate a la misma wifi que el otro.',
                style: Txt.bodySoft,
              )
            else
              for (final a in _addresses)
                SelectableText('Dirección: $a', style: Txt.label.copyWith(fontSize: 18)),
            const SizedBox(height: 6),
            SelectableText('Código: ${s.code}', style: Txt.label.copyWith(fontSize: 18, letterSpacing: 2)),
            const SizedBox(height: 10),
            Text(
              s.served == 0 ? 'Esperando…' : 'Copias pedidas: ${s.served}. Deja esta pantalla abierta hasta que terminen.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _stopSharing, child: const Text('Dejar de compartir')),
          ],
        ],
      ),
    );
  }

  Widget _receivePanel() {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.download_rounded, label: 'Recibir libros', tone: Tone.blue)),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Dirección (p. ej. 192.168.43.1:8790)'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Código', counterText: ''),
            onSubmitted: (_) => _look(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _look,
            icon: const Icon(Icons.search_rounded, size: 18),
            label: const Text('Ver sus libros'),
          ),
          if (_peer != null)
            FutureBuilder<List<PeerBook>>(
              future: _peer,
              builder: (context, snap) {
                if (snap.hasError) {
                  final e = snap.error;
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      e is FormatException ? e.message : 'No se encuentra ese móvil. ¿Estáis en la misma wifi?',
                      style: Txt.bodySoft,
                    ),
                  );
                }
                final list = snap.data;
                if (list == null) {
                  return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Ese móvil no tiene libros.', style: Txt.bodySoft),
                  );
                }
                return Column(children: [for (final b in list) _PeerTile(library: widget.library, book: b)]);
              },
            ),
        ],
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({required this.library, required this.book});
  final BookLibrary library;
  final PeerBook book;

  @override
  Widget build(BuildContext context) {
    final have = library.installed(book.id);
    final d = library.download(book.id);
    final Widget trailing;
    if (d != null && d.running) {
      trailing = SizedBox(
        width: 90,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            LinearProgressIndicator(value: d.checking ? null : d.progress),
            const SizedBox(height: 4),
            Text(d.checking ? 'Comprobando…' : 'Copiando…', style: Txt.bodySoft.copyWith(fontSize: 11)),
          ],
        ),
      );
    } else if (have != null && have.bytes == book.bytes) {
      trailing = Text('Ya lo tienes', style: Txt.bodySoft);
    } else {
      trailing = TextButton(
        onPressed: () => unawaited(library.fetch(book.asCatalog)),
        child: Text(d?.error != null ? 'Reintentar' : 'Copiar'),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(book.title, style: Txt.label),
                Text(
                  d?.error ?? fmtSize(book.bytes),
                  style: Txt.bodySoft.copyWith(fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}
