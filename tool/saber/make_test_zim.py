#!/usr/bin/env python3
"""Genera test/fixtures/saber_test.zim: un ZIM pequeño para los tests del lector (core/zim.dart),
y test/fixtures/plantas_fotos_mini.zim: el libro de fotos de plantas en pequeño (dos fotos, y dos de
partes de la oronja).

Lleva artículos con tildes, una redirección, una imagen, una hoja de estilo, metadatos y un artículo
largo para que haya un cluster grande (se descomprime en un isolate). Requiere: pip install libzim
"""
import base64
import io
import json
import os
import sys

from libzim.writer import Creator, Item, StringProvider, Hint

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')


class Page(Item):
    def __init__(self, path, title, mime, content, front=True):
        super().__init__()
        self.p, self.t, self.m, self.c, self.front = path, title, mime, content, front

    def get_path(self): return self.p
    def get_title(self): return self.t
    def get_mimetype(self): return self.m
    def get_contentprovider(self): return StringProvider(self.c)
    def get_hints(self): return {Hint.FRONT_ARTICLE: self.front}


# PDF mínimo válido (una página en blanco) para probar que el lector lo reconoce.
PDF = (b'%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n'
       b'2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n'
       b'3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\n'
       b'trailer<</Root 1 0 R>>\n%%EOF\n')


def html(title, body):
    return (f'<!DOCTYPE html><html><head><meta charset="utf-8"><title>{title}</title>'
            f'<link rel="stylesheet" href="estilo.css"></head><body><h1>{title}</h1>{body}</body></html>')


def build(dst, title):
    if os.path.exists(dst):
        os.remove(dst)
    long = ''.join(f'<p>Párrafo {i}: hierve el agua al menos un minuto antes de beberla.</p>' for i in range(3000))
    with Creator(dst).config_indexing(False, 'spa') as c:
        c.set_mainpath('Inicio')
        c.add_metadata('Title', title)
        c.add_metadata('Description', 'Un ZIM pequeño para probar el lector')
        c.add_metadata('Language', 'spa')
        c.add_metadata('Creator', 'Centinela')
        c.add_metadata('Publisher', 'Centinela')
        c.add_metadata('Date', '2026-12-17')
        c.add_metadata('Illustration_48x48@1', PNG)
        c.add_item(Page('Inicio', 'Inicio', 'text/html', html('Inicio',
            '<p><a href="Agua_potable">Agua potable</a> · <a href="Quemaduras">Quemaduras</a> · <a href="docs/manual.pdf">Manual</a></p>'
            '<img src="img/punto.png">')))
        c.add_item(Page('Agua_potable', 'Agua potable', 'text/html', html('Agua potable', long)))
        c.add_item(Page('Quemaduras', 'Quemaduras', 'text/html', html('Quemaduras',
            '<p>Enfría la quemadura con agua corriente durante 20 minutos.</p>')))
        c.add_item(Page('Úlcera', 'Úlcera', 'text/html', html('Úlcera', '<p>Herida que no cierra.</p>')))
        c.add_item(Page('estilo.css', 'estilo.css', 'text/css', 'body{font-family:sans-serif}', False))
        c.add_item(Page('img/punto.png', 'punto', 'image/png', PNG, False))
        c.add_item(Page('docs/manual.pdf', 'Manual', 'application/pdf', PDF, False))
        c.add_redirection('Quemadura', 'Quemadura', 'Quemaduras', {Hint.FRONT_ARTICLE: True})
    print(dst, os.path.getsize(dst), 'bytes')


def photo(color):
    from PIL import Image  # solo para las fotos de prueba
    b = io.BytesIO()
    Image.new('RGB', (40, 30), color).save(b, 'WEBP', quality=60)
    return b.getvalue()


def build_photos(dst):
    """Como el de tool/saber/build_fotos.py, con dos fotos de color liso."""
    if os.path.exists(dst):
        os.remove(dst)
    credits = {
        'sambucus_nigra': {'archivo': 'Sambucus nigra 004.jpg', 'autor': 'Ana Prueba', 'licencia': 'CC BY-SA 4.0',
                           'url': 'https://commons.wikimedia.org/wiki/File:Sambucus_nigra_004.jpg'},
        'amanita_phalloides': {'archivo': 'Amanita phalloides 1.jpg', 'autor': 'Luis Prueba', 'licencia': 'CC BY 3.0',
                               'url': 'https://commons.wikimedia.org/wiki/File:Amanita_phalloides_1.jpg',
                               'extra': [
                                   {'parte': 'volva', 'ruta': 'fotos/amanita_phalloides-1.webp', 'autor': 'Eva Prueba',
                                    'licencia': 'CC0', 'archivo': 'Amanita phalloides volva.jpg',
                                    'url': 'https://commons.wikimedia.org/wiki/File:Amanita_phalloides_volva.jpg'},
                                   {'parte': 'láminas', 'ruta': 'fotos/amanita_phalloides-2.webp', 'autor': 'Eva Prueba',
                                    'licencia': 'CC0', 'archivo': 'Amanita phalloides laminas.jpg',
                                    'url': 'https://commons.wikimedia.org/wiki/File:Amanita_phalloides_laminas.jpg'},
                               ]},
    }
    with Creator(dst).config_indexing(False, 'spa') as c:
        c.set_mainpath('index.html')
        c.add_metadata('Title', 'Fotos de plantas y setas')
        c.add_metadata('Language', 'spa')
        c.add_metadata('Illustration_48x48@1', PNG)
        c.add_item(Page('index.html', 'Fotos de plantas y setas', 'text/html', html('Fotos', '<p>Dos fotos.</p>')))
        c.add_item(Page('fotos.json', 'Créditos', 'application/json', json.dumps(credits, ensure_ascii=False), False))
        c.add_item(Page('fotos/sambucus_nigra.webp', 'Sambucus nigra', 'image/webp', photo((30, 30, 30)), False))
        c.add_item(Page('fotos/amanita_phalloides.webp', 'Amanita phalloides', 'image/webp', photo((120, 140, 60)), False))
        c.add_item(Page('fotos/amanita_phalloides-1.webp', 'volva', 'image/webp', photo((230, 230, 220)), False))
        c.add_item(Page('fotos/amanita_phalloides-2.webp', 'láminas', 'image/webp', photo((250, 250, 250)), False))
    print(dst, os.path.getsize(dst), 'bytes')


def main():
    fixtures = os.path.join(ROOT, 'test', 'fixtures')
    build_photos(os.path.join(fixtures, 'plantas_fotos_mini.zim'))
    if '--fotos' in sys.argv:
        return
    build(os.path.join(fixtures, 'saber_test.zim'), 'Biblioteca de prueba')
    # Para las capturas: un libro instalado con el título del manual de verdad.
    build(os.path.join(fixtures, 'manual_mini.zim'), 'Manual de supervivencia')


if __name__ == '__main__':
    main()
