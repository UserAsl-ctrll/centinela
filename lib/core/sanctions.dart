/// Medios cuya difusión está prohibida en la UE (Reglamento 833/2014,
/// art. 2f, y anexo XV; ampliado a sitios espejo en el paquete 20, del
/// 23-04-2026). La prohibición alcanza a "plataformas, sitios web y apps":
/// Centinela no recoge, guarda, enseña ni enlaza nada de estos dominios.
///
/// Para conocer la posición rusa se usan fuentes no sancionadas
/// (Kremlin, Ministerio de Exteriores, Ministerio de Defensa, TASS,
/// Interfax…). Revisar esta lista con cada paquete de sanciones.
///
/// Comprobado el 23-12-2026: ni el paquete 21 (Reglamento 2026/1848, julio de
/// 2026) ni el 22 (Reglamento 2026/2846, diciembre de 2026) tocan el anexo XV,
/// así que no añaden medios. Visto en los anexos publicados en el Diario
/// Oficial: https://www.boe.es/doue/2026/1848/L00001-00077.pdf y
/// https://www.boe.es/doue/2026/2846/L00001-00073.pdf
library;

abstract final class EuSanctions {
  /// Dominios (y sus subdominios) bloqueados.
  static const domains = <String>{
    // RT y filiales; Ruptly
    'rt.com', 'rttv.ru', 'russian.rt.com', 'actualidad-rt.com', 'esrt.online', 'rtde.tech', 'rtde.live',
    'francais.rt.com', 'rt.rs', 'ruptly.tv', 'rtde.xyz', 'rtde.world', 'rtde.site', 'rtde.team',
    // Sputnik
    'sputniknews.com', 'sputnikglobe.com', 'sputniknews.ru', 'sputnik-news.ru', 'snanews.de',
    // Sputnik por país (la prohibición cubre Sputnik en todas sus lenguas)
    'sputnik.by', 'sputnik.md', 'sputnik.kz', 'sputnikportal.rs', 'sputniknews.lt', 'sputniknewslv.com',
    'sputnik-georgia.com', 'sputnik-abkhazia.ru', 'sputnik.kg', 'sputnik-tj.com', 'sputniknews.uz', 'sputnik.az',
    'sputniknews.cn', 'sputniknews.in',
    // VGTRK: Rossiya RTR/RTR Planeta, Rossiya 1, Rossiya 24, Vesti
    'vesti.ru', 'smotrim.ru', 'russia.tv', 'rtr-planeta.com', 'vgtrk.ru',
    // TV Centre, NTV, REN TV, Pervyi Kanal, Zvezda
    'tvc.ru', 'ntv.ru', 'ren.tv', '1tv.ru', '1tv.com', 'tvzvezda.ru', 'redstar.ru',
    // RIA Novosti, Izvestia, Rossiyskaya Gazeta, Lenta
    'ria.ru', 'iz.ru', 'rg.ru', 'lenta.ru',
    // Oriental Review, Tsargrad, New Eastern Outlook, Katehon, Spas
    'orientalreview.org', 'orientalreview.su', 'tsargrad.tv', 'journal-neo.org', 'journal-neo.su', 'katehon.com',
    'spastv.ru',
    // EADaily, Fondsk, NewsFront, RuBaltic, SouthFront, Strategic Culture Foundation
    'eadaily.com', 'fondsk.ru', 'news-front.info', 'news-front.su', 'rubaltic.ru', 'southfront.org',
    'southfront.press', 'strategic-culture.org', 'strategic-culture.su',
    // Voice of Europe
    'voice-of-europe.eu',
  };

  /// Canales de Telegram de esos mismos medios (la prohibición alcanza a
  /// sus cuentas en plataformas). En minúsculas, sin @.
  static const telegram = <String>{
    'rt_russian', 'rtnews', 'rt_international', 'rt_de', 'rt_france', 'rt_arabic', 'rtenespanol', 'sputniknews',
    'sputnik_ru', 'sputnikint', 'rian_ru', 'ria_novosti', 'izvestia', 'rgrunews', 'lentachold', 'vestiru24',
    'vestiru', 'ntvnews', 'ren_tv', 'zvezdanews', 'tvzvezda', 'tsargradtv', 'news_front_info', 'southfront',
    'strategic_culture', 'eadaily', 'rubaltic', 'katehon', 'voiceofeurope',
  };

  /// La agencia estatal rusa TASS: el móvil la puede leer directamente, pero la
  /// central no la reparte por prudencia, porque no está claro que se pueda.
  static const _unshared = {'tass.com', 'tass.ru'};

  /// ¿Puede la central repartir un titular con este enlace?
  static bool mayShare(String? url) {
    if (isBlockedUrl(url)) return false;
    final host = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    return !_unshared.any((d) => host == d || host.endsWith('.$d'));
  }

  static bool isBlockedTelegram(String channel) {
    final c = channel.toLowerCase().replaceAll('@', '').trim();
    return telegram.contains(c) || domains.any((d) => c == d.split('.').first);
  }

  static bool isBlocked(Uri uri) {
    if ((uri.host == 't.me' || uri.host == 'telegram.me') && uri.pathSegments.isNotEmpty) {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final ch = segs.isNotEmpty && segs.first == 's' && segs.length > 1 ? segs[1] : (segs.isEmpty ? '' : segs.first);
      if (ch.isNotEmpty && isBlockedTelegram(ch)) return true;
    }
    var host = uri.host.toLowerCase();
    if (host.startsWith('www.')) host = host.substring(4);
    for (final d in domains) {
      if (host == d || host.endsWith('.$d')) return true;
    }
    return false;
  }

  static bool isBlockedUrl(String? url) {
    if (url == null) return false;
    final u = Uri.tryParse(url);
    return u != null && isBlocked(u);
  }
}
