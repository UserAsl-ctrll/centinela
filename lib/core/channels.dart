import 'events.dart';

/// De qué lado habla un canal, según se presenta él mismo. No es un juicio de
/// fiabilidad: sirve para leer cada mensaje sabiendo quién lo cuenta.
enum ChannelSide {
  ukraine('Ucrania'),
  russia('Rusia'),
  proRussia('Prorruso'),
  russianIndependent('Ruso independiente'),
  israel('Israel'),
  palestine('Palestina'),
  lebanon('Líbano'),
  multipolar('«Multipolar»'),
  aggregator('Agregador'),
  mine('Añadido por ti'),

  /// Un grupo o canal de tu propia cuenta de Telegram (también privados).
  account('Tu Telegram');

  const ChannelSide(this.label);
  final String label;
}

/// Zona que cubre sobre todo un canal (para filtrar).
enum ChannelArea {
  ukraine('Ucrania y Rusia'),
  middleEast('Oriente Medio'),
  world('Mundo');

  const ChannelArea(this.label);
  final String label;
}

/// Un canal público de Telegram que sigue el centro.
class ChannelInfo {
  const ChannelInfo({
    required this.id,
    required this.title,
    required this.side,
    required this.area,
    this.note = '',
    this.subscribers,
    this.ok,
    this.error,
    this.checkedAt,
    this.lastPostAt,
    this.posts = 0,
    this.official = false,
  });

  /// El nombre del canal en t.me (sin @).
  final String id;
  final String title;
  final ChannelSide side;
  final ChannelArea area;

  /// Una línea: qué es, con sus palabras.
  final String note;
  final bool official;

  /// Lo que se sabe tras leerlo (null: aún no).
  final String? subscribers;
  final bool? ok;
  final String? error;
  final DateTime? checkedAt;
  final DateTime? lastPostAt;
  final int posts;

  String get url => 'https://t.me/$id';

  ChannelInfo copyWith({
    String? title,
    String? subscribers,
    bool? ok,
    String? error,
    DateTime? checkedAt,
    DateTime? lastPostAt,
    int? posts,
  }) => ChannelInfo(
    id: id,
    title: title ?? this.title,
    side: side,
    area: area,
    note: note,
    official: official,
    subscribers: subscribers ?? this.subscribers,
    ok: ok ?? this.ok,
    error: ok == true ? null : error ?? this.error,
    checkedAt: checkedAt ?? this.checkedAt,
    lastPostAt: lastPostAt ?? this.lastPostAt,
    posts: posts ?? this.posts,
  );
}

/// Cómo se sabe dónde pasó.
enum PlaceHow {
  /// Coordenadas escritas en el mensaje.
  coords,

  /// Nombre de un lugar («ataque en Pokrovsk»).
  name,

  /// Nombre de una región («Donetsk Oblast»): el punto es su capital.
  region,
}

/// Un mensaje de un canal.
class ChannelPost {
  const ChannelPost({
    required this.id,
    required this.channel,
    required this.text,
    required this.at,
    this.photo,
    this.video = false,
    this.views,
    this.point,
    this.place,
    this.how,
    this.textEs,
    this.link,
  });

  /// «canal/1234», como en t.me; los de tu cuenta, «tg:CHAT/MENSAJE».
  final String id;
  final String channel;
  final String text;
  final DateTime at;

  /// Imagen (o miniatura del vídeo) en el CDN de Telegram.
  final String? photo;
  final bool video;
  final String? views;

  final GeoPoint? point;

  /// El lugar tal como venía escrito («Pokrovsk», «48.51, 35.04»).
  final String? place;
  final PlaceHow? how;

  /// Traducción en el móvil al idioma elegido (null: ya está en ese idioma o
  /// falta el modelo). Se llama «Es» porque al principio era solo español.
  final String? textEs;

  /// Enlace al mensaje en Telegram, si lo tiene (un grupo privado básico no).
  final String? link;

  bool get private => id.startsWith('tg:');
  String? get url => link ?? (private ? null : 'https://t.me/$id');
  String get shown => textEs ?? text;

  ChannelPost withSpanish(String? es) => ChannelPost(
    id: id,
    channel: channel,
    text: text,
    at: at,
    photo: photo,
    video: video,
    views: views,
    point: point,
    place: place,
    how: how,
    textEs: es,
    link: link,
  );

  /// El mismo mensaje situado en el mapa.
  ChannelPost placed({GeoPoint? point, String? place, PlaceHow? how}) => ChannelPost(
    id: id,
    channel: channel,
    text: text,
    at: at,
    photo: photo,
    video: video,
    views: views,
    point: point,
    place: place,
    how: how,
    textEs: textEs,
    link: link,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'c': channel,
    't': text,
    'at': at.millisecondsSinceEpoch,
    if (photo != null) 'ph': photo,
    if (video) 'v': 1,
    if (views != null) 'vw': views,
    if (point != null) 'lat': point!.lat,
    if (point != null) 'lon': point!.lon,
    if (place != null) 'pl': place,
    if (how != null) 'how': how!.index,
    if (textEs != null) 'es': textEs,
    if (link != null) 'l': link,
  };

  static ChannelPost fromJson(Map<String, dynamic> j) => ChannelPost(
    id: j['id'] as String,
    channel: j['c'] as String,
    text: j['t'] as String,
    at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
    photo: j['ph'] as String?,
    video: j['v'] == 1,
    views: j['vw'] as String?,
    point: j['lat'] == null ? null : GeoPoint((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
    place: j['pl'] as String?,
    how: j['how'] == null ? null : PlaceHow.values[j['how'] as int],
    textEs: j['es'] as String?,
    link: j['l'] as String?,
  );
}

/// Un sitio del que se habla más que de costumbre.
class Hotspot {
  const Hotspot({
    required this.place,
    required this.point,
    required this.recent,
    required this.usual,
    required this.channels,
  });
  final String place;
  final GeoPoint point;

  /// Menciones en las últimas [ChannelFeed.window].
  final int recent;

  /// Lo normal en un periodo igual (media de los dos días anteriores).
  final double usual;

  /// Canales distintos que lo nombran: uno solo puede ser ruido; varios, de
  /// lados distintos, es que algo pasa.
  final int channels;

  /// Cuántas veces lo normal (con un mínimo, para no dividir por casi cero).
  double get ratio => recent / (usual < 0.5 ? 0.5 : usual);
}

/// Lo que publica el módulo de canales: mensajes, canales y focos.
class ChannelFeed extends AppEvent {
  const ChannelFeed({
    required super.source,
    required super.at,
    required this.posts,
    required this.channels,
    required this.hotspots,
    this.loading = false,
  });

  static const window = Duration(hours: 6);

  /// Del más nuevo al más viejo.
  final List<ChannelPost> posts;
  final List<ChannelInfo> channels;
  final List<Hotspot> hotspots;

  /// Hay una lectura en marcha.
  final bool loading;

  @override
  bool get keepHistory => false;

  ChannelInfo? channel(String id) {
    for (final c in channels) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Los sitios de los que más se habla en [window], frente a lo normal en los
  /// dos días anteriores. Cuentan un mensaje por canal y sitio por hora (un canal
  /// que repite lo mismo no hace un foco).
  static final _latin = RegExp(r"^[A-Za-z][A-Za-z\s\-']*$");

  /// «KREMENCHUK» → «Kremenchuk».
  static String _title(String s) => s == s.toUpperCase()
      ? s.toLowerCase().replaceAllMapped(RegExp(r'(^|[\s\-])([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}')
      : s;

  /// El nombre del foco, en letras latinas si algún canal lo escribe así.
  static List<Hotspot> hotspotsOf(List<ChannelPost> posts, DateTime now, {int minRecent = 3}) {
    final recent = <String, Set<String>>{};
    final channels = <String, Set<String>>{};
    final before = <String, Set<String>>{};
    final where = <String, (String, GeoPoint)>{};
    final latin = <String, String>{};
    for (final p in posts) {
      final pt = p.point;
      if (pt == null || p.place == null) continue;
      final key = '${pt.lat.toStringAsFixed(2)},${pt.lon.toStringAsFixed(2)}';
      final age = now.difference(p.at);
      final slot = '${p.channel}@${p.at.millisecondsSinceEpoch ~/ 3600000}';
      if (age < window && !age.isNegative) {
        (recent[key] ??= {}).add(slot);
        (channels[key] ??= {}).add(p.channel);
        where.putIfAbsent(key, () => (p.place!, pt));
        if (p.how != PlaceHow.coords && _latin.hasMatch(p.place!)) latin.putIfAbsent(key, () => _title(p.place!));
      } else if (age < window * 9) {
        (before[key] ??= {}).add(slot);
      }
    }
    final out = [
      for (final e in recent.entries)
        if (e.value.length >= minRecent)
          Hotspot(
            place: latin[e.key] ?? where[e.key]!.$1,
            point: where[e.key]!.$2,
            recent: e.value.length,
            usual: (before[e.key]?.length ?? 0) / 8,
            channels: channels[e.key]!.length,
          ),
    ];
    out.sort((a, b) => (b.recent * b.ratio * b.channels).compareTo(a.recent * a.ratio * a.channels));
    return out;
  }
}

/// La pantalla pide añadir o quitar un canal.
class ChannelsEdit extends AppEvent {
  const ChannelsEdit({required super.source, required super.at, this.add, this.remove});
  final String? add;
  final String? remove;
}

/// Leer ya todos los canales.
class ChannelsRefresh extends AppEvent {
  const ChannelsRefresh({required super.source, required super.at});
}

/// Mensajes que llegan por tu cuenta de Telegram (grupos y canales, también
/// privados): el centro los sitúa, los traduce y los guarda con los demás.
class ChannelPostsIn extends AppEvent {
  const ChannelPostsIn({
    required super.source,
    required super.at,
    this.posts = const [],
    this.channels = const [],
    this.drop = const [],
  });
  final List<ChannelPost> posts;

  /// Los grupos que sigues por tu cuenta (para su nombre y su estado).
  final List<ChannelInfo> channels;

  /// Grupos que has dejado de seguir: se borran sus mensajes.
  final List<String> drop;
}

/// En qué paso está tu cuenta de Telegram.
enum TgStep {
  /// TDLib no está en esta versión de la app.
  unavailable,

  /// Falta la clave de aplicación (api_id y api_hash de my.telegram.org).
  needsApi,

  /// Arrancando o esperando a Telegram.
  busy,
  needsPhone,
  needsCode,
  needsPassword,

  /// Dentro: se leen los grupos que elijas.
  ready,

  /// Telegram pide algo que se hace en su app (registro, correo…).
  blocked,
}

/// Un grupo o canal de tu cuenta.
class TgChat {
  const TgChat({required this.id, required this.title, required this.kind, this.following = false, this.lastAt});
  final int id;
  final String title;

  /// «Grupo», «Supergrupo» o «Canal».
  final String kind;
  final bool following;
  final DateTime? lastAt;

  String get channelId => 'tg:$id';
}

/// Estado de tu cuenta de Telegram, para la pantalla.
class TgState extends AppEvent {
  const TgState({
    required super.source,
    required super.at,
    required this.step,
    this.error,
    this.hint,
    this.me,
    this.chats = const [],
  });
  final TgStep step;

  /// El último error de Telegram, en palabras («Código incorrecto»).
  final String? error;

  /// Pista del paso: a dónde llegó el código, la pista de la contraseña.
  final String? hint;

  /// Tu nombre, una vez dentro.
  final String? me;
  final List<TgChat> chats;

  @override
  bool get keepHistory => false;
}

enum TgDo { setApi, phone, code, password, follow, unfollow, logout, forgetApi }

/// Lo que pide la pantalla a la cuenta de Telegram.
class TgAction extends AppEvent {
  const TgAction({required super.source, required super.at, required this.what, this.value, this.value2});
  final TgDo what;
  final String? value;
  final String? value2;
}
