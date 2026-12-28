import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/zim.dart';
import '../library/library.dart';
import '../library/zim_server.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Lector de un libro ZIM: sus páginas en un navegador integrado servidas desde el propio
/// móvil (127.0.0.1), búsqueda por título y los PDF en un visor aparte.
class BookScreen extends StatefulWidget {
  const BookScreen({super.key, required this.library, required this.book, this.path});
  final BookLibrary library;
  final InstalledBook book;

  /// Artículo con el que se abre (ruta del índice de títulos); null = portada.
  final String? path;

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  ZimServer? _server;
  WebViewController? _web;
  String? _page;
  String? _error;
  var _loading = true;

  String get _id => widget.book.id;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final server = await widget.library.server();
      final start = widget.path;
      final zim = start == null ? null : await server.book(_id);
      final home = start == null || zim == null ? server.page(_id) : server.page(_id, ZimServer.articlePath(zim, start));
      final web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: _onNavigate,
            onPageStarted: (_) => mounted ? setState(() => _loading = true) : null,
            onPageFinished: (_) async {
              final t = await _web?.getTitle();
              if (mounted) {
                setState(() {
                  _loading = false;
                  _page = t;
                });
              }
            },
          ),
        );
      setState(() {
        _server = server;
        _web = web;
      });
      // Libros que son solo un PDF: directamente al visor.
      final main = await server.entryFor(home);
      if (main != null && main.entry.mime == 'application/pdf') {
        await _openPdf(main.zim, main.entry);
      }
      await web.loadRequest(home);
    } on Object catch (e) {
      if (mounted) setState(() => _error = 'No se pudo abrir el libro: $e');
    }
  }

  /// Los PDF no se ven en el navegador de Android: se abren en el visor. Los enlaces a
  /// internet, fuera (con conexión).
  Future<NavigationDecision> _onNavigate(NavigationRequest req) async {
    final uri = Uri.tryParse(req.url);
    final server = _server;
    if (uri == null || server == null) return NavigationDecision.prevent;
    if (uri.host == '127.0.0.1' && uri.port == server.port) {
      final hit = await server.entryFor(uri);
      if (hit != null && hit.entry.mime == 'application/pdf') {
        await _openPdf(hit.zim, hit.entry);
        return NavigationDecision.prevent;
      }
      return NavigationDecision.navigate;
    }
    if (uri.scheme == 'about' || uri.scheme == 'data') return NavigationDecision.navigate;
    if (req.isMainFrame && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enlace a internet'),
          content: Text('${uri.host}\n\nEstá fuera del libro: necesita conexión.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Abrir fuera')),
          ],
        ),
      );
      if (ok ?? false) await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return NavigationDecision.prevent;
  }

  Future<void> _openPdf(ZimArchive zim, ZimEntry e) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PdfScreen(title: e.title.isEmpty ? e.path.split('/').last : e.title, bytes: zim.content(e)),
      ),
    );
  }

  Future<void> _back() async {
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _search() async {
    final server = _server;
    if (server == null) return;
    final path = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Ui.bg,
      builder: (_) => _SearchSheet(index: widget.library.index(widget.book)),
    );
    final zim = await server.book(_id);
    if (path == null || zim == null) return;
    await _web?.loadRequest(server.page(_id, ZimServer.articlePath(zim, path)));
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _back(),
      child: Scaffold(
        backgroundColor: Ui.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    RoundOutlineButton(icon: Icons.arrow_back_rounded, tooltip: 'Atrás', onPressed: _back),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.book.title, style: Txt.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          if (_page case final p? when p.isNotEmpty && p != widget.book.title)
                            Text(p, style: Txt.bodySoft, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Portada',
                      onPressed: web == null || _server == null ? null : () => web.loadRequest(_server!.page(_id)),
                      icon: const Icon(Icons.home_outlined),
                    ),
                    IconButton(
                      tooltip: 'Buscar en el libro',
                      onPressed: web == null ? null : _search,
                      icon: const Icon(Icons.search_rounded),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              if (_loading && _error == null) LinearProgressIndicator(minHeight: 2, color: Ui.accent),
              Expanded(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, style: Txt.bodySoft),
                      )
                    : web == null
                    ? const SizedBox.shrink()
                    : WebViewWidget(controller: web),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Buscar por título (sin tildes, en cualquier parte del título). Devuelve la ruta elegida.
class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.index});
  final Future<ZimTitleIndex> index;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _query,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                style: Txt.body,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Título: "quemadura", "fractura"…',
                  filled: true,
                  fillColor: Ui.card,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<ZimTitleIndex>(
                future: widget.index,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(child: Text('No se pudo leer el índice.', style: Txt.bodySoft));
                  }
                  final index = snap.data;
                  if (index == null) {
                    return Center(child: Text('Preparando el índice del libro…', style: Txt.bodySoft));
                  }
                  final found = index.search(_query.text);
                  if (_query.text.trim().isEmpty) {
                    return Center(child: Text('${index.length} títulos en el libro.', style: Txt.bodySoft));
                  }
                  if (found.isEmpty) {
                    return Center(child: Text('Nada con "${_query.text}".', style: Txt.bodySoft));
                  }
                  return ListView.builder(
                    itemCount: found.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(found[i].title, style: Txt.body),
                      onTap: () => Navigator.pop(context, found[i].path),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Visor de PDF (los manuales de muchos libros de Kiwix son PDF), con zoom.
class PdfScreen extends StatefulWidget {
  const PdfScreen({super.key, required this.title, required Future<Uint8List> this.bytes}) : file = null, page = 1;

  /// Un PDF ya descargado, abierto por [page].
  const PdfScreen.file({super.key, required this.title, required String this.file, this.page = 1}) : bytes = null;
  final String title;
  final Future<Uint8List>? bytes;
  final String? file;
  final int page;

  @override
  State<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends State<PdfScreen> {
  late final _pdf = PdfControllerPinch(
    document: switch (widget.file) {
      final f? => PdfDocument.openFile(f),
      null => PdfDocument.openData(widget.bytes!),
    },
    initialPage: widget.page,
  );
  late var _page = widget.page;
  int? _pages;

  @override
  void dispose() {
    _pdf.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
              child: Row(
                children: [
                  RoundOutlineButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Volver',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(widget.title, style: Txt.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  if (_pages != null) Text('$_page / $_pages', style: Txt.bodySoft),
                ],
              ),
            ),
            Expanded(
              child: PdfViewPinch(
                controller: _pdf,
                onDocumentLoaded: (doc) => setState(() => _pages = doc.pagesCount),
                onPageChanged: (p) => setState(() => _page = p),
                onDocumentError: (_) => setState(() => _pages = null),
                backgroundDecoration: BoxDecoration(color: Ui.bg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
