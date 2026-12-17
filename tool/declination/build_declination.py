"""Genera la tabla de declinación magnética que usa la brújula.

Declinación = ángulo entre el norte magnético (lo que mide el móvil) y el
norte geográfico (el de los mapas y el GPS). En España ~1°, en Canadá >15°.

Modelo: World Magnetic Model 2025 (NOAA/BGS, dominio público), válido
2025–2030, calculado para mediados de 2027.5 con `pygeomag`.
Rejilla de 5° (37 × 72 = 2664 valores en décimas de grado, ~5 KB).
Error de la interpolación frente al modelo: se imprime al final.

Uso:
  pip install pygeomag
  python tool/declination/build_declination.py
"""
import math
import os
import random

import pygeomag
from pygeomag import GeoMag

EPOCH = 2027.5
STEP = 5
LATS = list(range(-90, 91, STEP))  # 37
LONS = list(range(-180, 180, STEP))  # 72

cof = os.path.join(os.path.dirname(pygeomag.__file__), "wmm", "WMM_2025.COF")
gm = GeoMag(coefficients_file=cof)


def decl(lat, lon):
    lat = max(-89.99, min(89.99, lat))
    return gm.calculate(glat=lat, glon=lon, alt=0, time=EPOCH, allow_date_outside_lifespan=True).d


grid = [[round(decl(lat, lon) * 10) for lon in LONS] for lat in LATS]


def wrap(d):
    return (d + 180) % 360 - 180


def interp(lat, lon):
    """Misma interpolación que la app (lib/modules/compass/declination.dart)."""
    fy = (lat + 90) / STEP
    fx = (lon + 180) / STEP
    y0 = min(int(fy), len(LATS) - 2)
    x0 = int(fx) % len(LONS)
    x1 = (x0 + 1) % len(LONS)
    ty, tx = fy - y0, fx - int(fx)
    a = grid[y0][x0] / 10
    v = lambda y, x: a + wrap(grid[y][x] / 10 - a)
    top = v(y0, x0) * (1 - tx) + v(y0, x1) * tx
    bot = v(y0 + 1, x0) * (1 - tx) + v(y0 + 1, x1) * tx
    return wrap(top * (1 - ty) + bot * ty)


random.seed(1)
errs = []
for _ in range(3000):
    lat, lon = random.uniform(-60, 70), random.uniform(-180, 180)
    errs.append(abs(wrap(interp(lat, lon) - decl(lat, lon))))
errs.sort()
print(f"error |lat|<70: mediana {errs[len(errs)//2]:.2f}°, p95 {errs[int(len(errs)*.95)]:.2f}°, max {errs[-1]:.2f}°")

out = os.path.join(os.path.dirname(__file__), "..", "..", "lib", "modules", "compass", "declination_grid.dart")
flat = [v for row in grid for v in row]
lines = []
for i in range(0, len(flat), 24):
    lines.append("  " + ", ".join(str(v) for v in flat[i : i + 24]) + ",")
with open(out, "w") as f:
    f.write(
        "// GENERADO por tool/declination/build_declination.py. No editar a mano.\n"
        f"// World Magnetic Model 2025 (dominio público) en {EPOCH}, rejilla de {STEP}°.\n\n"
        f"const declinationEpoch = {EPOCH};\n"
        f"const declinationStep = {STEP};\n"
        f"const declinationRows = {len(LATS)}; // de -90 a 90\n"
        f"const declinationCols = {len(LONS)}; // de -180 a 175\n\n"
        "/// Declinación en décimas de grado (positiva = norte magnético al este).\n"
        "const declinationTenths = <int>[\n" + "\n".join(lines) + "\n];\n"
    )
print("escrito", os.path.normpath(out), len(flat), "valores")
