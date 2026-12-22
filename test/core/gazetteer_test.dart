import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/gazetteer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // El diccionario real que va en la app (98 000 nombres).
  final gaz = Gazetteer.parse(utf8.decode(gzip.decode(File('assets/intel/places.txt.gz').readAsBytesSync())));

  List<String> names(String text) => [for (final h in gaz.find(text)) h.name];

  test('encuentra ciudades en ucraniano, ruso, inglés y árabe', () {
    final zap = gaz.find('🏍 Запоріжжя: реактивний БпЛА в напрямку міста').single;
    expect(zap.point.lat, closeTo(47.8, 0.2));
    expect(zap.point.lon, closeTo(35.2, 0.2));
    expect(names('Explosions reported in Kharkiv tonight'), ['Kharkiv']);
    expect(names('Удар по Белгороду и Курску'), containsAll(['Белгород', 'Курск']));
    expect(names('Two injured east of Deir Al-Balah'), ['Deir Al-Balah']);
  });

  test('reconoce el nombre declinado y lo devuelve en su forma de diccionario', () {
    final h = gaz.find('Рашисти атакували міст у Кременчуці').single;
    expect(h.name, 'Кременчук');
    expect(h.point.lat, closeTo(49.07, 0.1));
  });

  test('no confunde personas, ríos ni palabras corrientes con lugares', () {
    expect(names('The American ambassador to Lebanon, Michel Issa, said'), isNot(contains('Issa')));
    expect(names('атакували міст через Дніпро'), isEmpty);
    expect(names('Что вы почувствуете, если на Рождество вам подарят камень?'), isEmpty);
    expect(names('Russia and Ukraine talks; NATO summit'), isEmpty);
  });

  test('marca la región y se limita a unos pocos lugares por mensaje', () {
    expect(gaz.find('Обстановка в Харківській області: Харків під атакою').map((h) => h.name), contains('Харків'));
    final many = gaz.find('Kyiv Kharkiv Odesa Lviv Dnipro Kherson Sumy Poltava Mykolaiv Chernihiv');
    expect(many.length, lessThanOrEqualTo(Gazetteer.maxPerText));
  });

  test('normalize pliega acentos, mayúsculas y apóstrofes igual que el generador', () {
    expect(Gazetteer.normalize("Kam'yans'ke"), Gazetteer.normalize('Kamyanske'));
    expect(Gazetteer.normalize('Sévérodonetsk'), 'severodonetsk');
  });
}
