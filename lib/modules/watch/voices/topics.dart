import 'dart:math';

import '../../../core/watch.dart';
import '../../../core/watch_ai.dart';
import '../../../core/watch_voices.dart';
import 'entities.dart';

/// Agrupa titulares de distintos bloques en temas comunes: por países y
/// organizaciones que comparten y por palabras con contenido y, si el modelo
/// de búsqueda los ha leído ([links]), también por significado, que junta
/// lo que dice lo mismo en otro idioma o con otras palabras.
abstract final class VoiceTopics {
  static const window = Duration(hours: 48);
  static const maxTopics = 12;
  static const maxOmits = 4;

  /// Parecido por significado (coseno) a partir del cual un titular entra
  /// en un tema aunque no comparta palabras.
  static const semJoin = 0.62;

  /// Clave de un titular para los parecidos por significado.
  static String keyOf(VoiceItem i) => i.url ?? '${i.sourceId}:${i.title}';

  static List<VoiceTopic> build(List<VoiceItem> items, DateTime now, {SemanticLinks? links}) {
    final recent = items.where((i) => now.difference(i.at) <= window && !i.at.isAfter(now.add(const Duration(hours: 1))))
        .toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final clusters = <_Cluster>[];
    for (final i in recent) {
      final text = '${i.title} ${i.summary}';
      final ents = VoiceEntities.of(i.title).isEmpty ? VoiceEntities.of(text) : VoiceEntities.of(i.title);
      final toks = VoiceEntities.tokens(i.title);
      final key = keyOf(i);
      final read = links != null && links.has(key);
      if (ents.isEmpty && toks.length < 3 && !read) continue;
      _Cluster? best;
      var bestScore = 0.0;
      for (final c in clusters) {
        var s = c.similarity(ents, toks);
        if (links != null && read) {
          final m = links.mean(key, c.keys);
          if (m >= semJoin) s = max(s, 1.5 + m);
        }
        if (s > bestScore) {
          bestScore = s;
          best = c;
        }
      }
      if (best != null && bestScore > 0) {
        best.add(i, ents, toks, key);
      } else {
        clusters.add(_Cluster()..add(i, ents, toks, key));
      }
    }
    // Segunda pasada: une grupos que hablan de lo mismo y nacieron por
    // separado (depende del orden de llegada).
    var merged = true;
    while (merged) {
      merged = false;
      for (var a = 0; a < clusters.length && !merged; a++) {
        for (var b = a + 1; b < clusters.length && !merged; b++) {
          if (clusters[a].close(clusters[b], links)) {
            clusters[a].absorb(clusters.removeAt(b));
            merged = true;
          }
        }
      }
    }
    final topics = [
      for (final c in clusters)
        if (c.blocs.length >= 2) c.topic(now),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return topics.take(maxTopics).toList();
  }
}

class _Cluster {
  final items = <(VoiceItem, Set<String>, Set<String>)>[];
  final keys = <String>[];
  final entityCount = <String, int>{};
  final tokenCount = <String, int>{};

  Set<Bloc> get blocs => {for (final (i, _, _) in items) i.bloc};

  /// 0 si no encaja. Encaja con entidades y palabras en común, o con muchas
  /// palabras en común.
  double similarity(Set<String> ents, Set<String> toks) {
    final sharedE = ents.where(entityCount.containsKey).length;
    final topicToks = tokenCount.keys.toSet();
    final union = topicToks.union(toks).length;
    final j = union == 0 ? 0.0 : topicToks.intersection(toks).length / union;
    final sharedT = topicToks.intersection(toks).length;
    if (sharedE >= 2 && sharedT >= 2) return 2 + j;
    if (sharedE >= 1 && (sharedT >= 2 || j >= 0.15)) return 1 + j;
    if (sharedT >= 3 && j >= 0.3) return j;
    return 0;
  }

  /// Dos grupos del mismo tema: alguna entidad y ≥3 palabras en común, o
  /// muy parecidos por significado.
  bool close(_Cluster o, SemanticLinks? links) {
    final e = entityCount.keys.where(o.entityCount.containsKey).length;
    final t = tokenCount.keys.where(o.tokenCount.containsKey).length;
    if (e >= 1 && t >= 3) return true;
    if (links == null) return false;
    var n = 0;
    var sum = 0.0;
    for (final a in keys) {
      if (!links.has(a)) continue;
      for (final b in o.keys) {
        if (!links.has(b)) continue;
        n++;
        sum += links.sim(a, b);
      }
    }
    return n > 0 && sum / n >= VoiceTopics.semJoin;
  }

  void absorb(_Cluster o) {
    for (var j = 0; j < o.items.length; j++) {
      final (i, e, t) = o.items[j];
      add(i, e, t, o.keys[j]);
    }
  }

  void add(VoiceItem i, Set<String> ents, Set<String> toks, String key) {
    items.add((i, ents, toks));
    keys.add(key);
    for (final e in ents) {
      entityCount[e] = (entityCount[e] ?? 0) + 1;
    }
    for (final t in toks) {
      tokenCount[t] = (tokenCount[t] ?? 0) + 1;
    }
  }

  int _centrality((VoiceItem, Set<String>, Set<String>) x) {
    final (_, e, t) = x;
    return e.where((k) => (entityCount[k] ?? 0) > 1).length * 2 + t.where((k) => (tokenCount[k] ?? 0) > 1).length;
  }

  VoiceTopic topic(DateTime now) {
    // Qué bloques nombran cada entidad.
    final blocsOf = <String, Set<Bloc>>{};
    for (final (i, e, _) in items) {
      for (final k in e) {
        (blocsOf[k] ??= {}).add(i.bloc);
      }
    }
    final entities = blocsOf.keys.toList()
      ..sort((a, b) {
        final d = blocsOf[b]!.length - blocsOf[a]!.length;
        return d != 0 ? d : (entityCount[b] ?? 0) - (entityCount[a] ?? 0);
      });
    final slots = <VoiceSlot>[];
    for (final bloc in Bloc.values) {
      final mine = items.where((x) => x.$1.bloc == bloc).toList()
        ..sort((a, b) {
          final d = _centrality(b) - _centrality(a);
          return d != 0 ? d : b.$1.at.compareTo(a.$1.at);
        });
      if (mine.isEmpty) continue;
      final said = {for (final (_, e, _) in mine) ...e};
      final omits = [
        for (final k in entities)
          if (!said.contains(k) && blocsOf[k]!.where((b) => b != bloc).length >= 2) voiceEntityName(k),
      ].take(VoiceTopics.maxOmits).toList();
      slots.add(VoiceSlot(bloc: bloc, items: [for (final x in mine.take(VoiceTopic.perBloc)) x.$1], omits: omits));
    }
    final rep = (items.toList()..sort((a, b) => _centrality(b) - _centrality(a))).first.$1;
    final times = [for (final (i, _, _) in items) i.at]..sort();
    final topTokens = (tokenCount.entries.toList()..sort((a, b) => b.value - a.value)).take(2).map((e) => e.key);
    final label = entities.isNotEmpty
        ? entities.take(3).map(voiceEntityName).join(' · ')
        : topTokens.map((t) => t[0].toUpperCase() + t.substring(1)).join(' · ');
    final hours = now.difference(times.last).inMinutes / 60;
    return VoiceTopic(
      id: stableId('vt', [...entities.take(3), ...topTokens].join('|')),
      label: label,
      headline: rep.title,
      slots: slots,
      firstAt: times.first,
      lastAt: times.last,
      entities: entities,
      score: blocs.length * 3 + log(items.length + 1) + max(0, 2 - hours / 12),
    );
  }
}
