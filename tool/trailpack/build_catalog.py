#!/usr/bin/env python3
"""Genera el sitio de mapas de zona para Cloudflare (Worker con archivos estáticos).

    python3 tool/trailpack/build_catalog.py carpeta_con_cwp/ salida/

Copia cada .cwp a salida/packs/ y escribe salida/catalogo.json, que la app
lee en «Mapas de zona → Mapas disponibles». Solo usa la biblioteca estándar.
Para publicar, ver el apartado «Catálogo en Cloudflare» del README.
"""
import json
import shutil
import sys
from pathlib import Path


def read_meta(data: bytes) -> dict:
    """Cabecera CWP1: 'CWP1' + varint con la longitud + JSON."""
    if data[:4] != b"CWP1":
        raise ValueError("no es un paquete CWP1")
    n, shift, i = 0, 0, 4
    while True:
        b = data[i]
        i += 1
        n |= (b & 0x7F) << shift
        shift += 7
        if b < 0x80:
            break
    return json.loads(data[i:i + n].decode("utf-8"))


def main(src: Path, out: Path) -> None:
    (out / "packs").mkdir(parents=True, exist_ok=True)
    packs = []
    for f in sorted(src.glob("*.cwp")):
        data = f.read_bytes()
        meta = read_meta(data)
        shutil.copyfile(f, out / "packs" / f.name)
        packs.append({
            "id": f.stem,
            "name": meta["name"],
            "bbox": meta["bbox"],
            "date": meta.get("date", ""),
            "source": meta.get("source", ""),
            "bytes": len(data),
            "url": f"packs/{f.name}",
        })
        print(f"  {meta['name']}: {len(data) / 1024:.0f} KB")
    catalog = {
        "version": 1,
        "attribution": "© OpenStreetMap contributors (ODbL) y Overture Maps Foundation (CDLA-Permissive-2.0)",
        "packs": packs,
    }
    (out / "catalogo.json").write_text(json.dumps(catalog, ensure_ascii=False, indent=1), encoding="utf-8")
    # Los paquetes no cambian de nombre al actualizarse: caché corta para el catálogo.
    (out / "_headers").write_text(
        "/catalogo.json\n  Cache-Control: public, max-age=300\n"
        "/packs/*\n  Cache-Control: public, max-age=86400\n"
        "/saber/*\n  Cache-Control: public, max-age=86400\n",
        encoding="utf-8",
    )
    # Portada para quien abra la web en el navegador.
    shutil.copyfile(Path(__file__).with_name("site") / "index.html", out / "index.html")
    print(f"{len(packs)} paquetes → {out}/catalogo.json")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(Path(sys.argv[1]), Path(sys.argv[2]))
