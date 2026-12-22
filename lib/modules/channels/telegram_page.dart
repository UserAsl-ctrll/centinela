import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Un mensaje tal como sale en la vista pública del canal (t.me/s/canal).
class RawPost {
  const RawPost({required this.id, required this.text, required this.at, this.photo, this.video = false, this.views});
  final String id;
  final String text;
  final DateTime at;
  final String? photo;
  final bool video;
  final String? views;

  /// El número del mensaje en el canal («canal/1234» → 1234).
  int get number => int.tryParse(id.split('/').last) ?? 0;
}

/// La vista pública de un canal: su título, suscriptores y últimos mensajes
/// (unos 20; con `?after=N`, solo los posteriores a N). No hace falta cuenta
/// de Telegram ni clave: es la misma página que ve cualquiera en el navegador.
class TelegramPage {
  const TelegramPage({this.title, this.subscribers, this.posts = const []});
  final String? title;
  final String? subscribers;
  final List<RawPost> posts;

  static final _bgUrl = RegExp(r"background-image:url\('([^']+)'\)");

  static TelegramPage parse(String body) {
    final doc = html_parser.parse(body);
    final title = doc.querySelector('meta[property="og:title"]')?.attributes['content'];
    String? subscribers;
    for (final c in doc.querySelectorAll('.tgme_channel_info_counter')) {
      if (c.querySelector('.counter_type')?.text.trim() == 'subscribers') {
        subscribers = c.querySelector('.counter_value')?.text.trim();
      }
    }
    final posts = <RawPost>[];
    for (final m in doc.querySelectorAll('.tgme_widget_message[data-post]')) {
      final textEl = m.querySelector('.js-message_text') ?? m.querySelector('.tgme_widget_message_text');
      if (textEl == null) continue;
      for (final br in textEl.querySelectorAll('br')) {
        br.replaceWith(dom.Text('\n'));
      }
      final text = textEl.text.trim();
      final at = DateTime.tryParse(m.querySelector('.tgme_widget_message_date time')?.attributes['datetime'] ?? '');
      if (text.isEmpty || at == null) continue;
      String? photo;
      var video = false;
      final ph = m.querySelector('.tgme_widget_message_photo_wrap');
      final vt = m.querySelector('.tgme_widget_message_video_thumb');
      if (ph != null) {
        photo = _bgUrl.firstMatch(ph.attributes['style'] ?? '')?.group(1);
      } else if (vt != null) {
        photo = _bgUrl.firstMatch(vt.attributes['style'] ?? '')?.group(1);
        video = true;
      }
      posts.add(
        RawPost(
          id: m.attributes['data-post']!,
          text: text,
          at: at.toUtc(),
          photo: photo != null && photo.startsWith('https://') ? photo : null,
          video: video,
          views: m.querySelector('.tgme_widget_message_views')?.text.trim(),
        ),
      );
    }
    return TelegramPage(title: title, subscribers: subscribers, posts: posts);
  }
}
