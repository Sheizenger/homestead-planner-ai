#!/usr/bin/env python3
"""Cuts ambientCG downloads (CC0) down to what the 3D view needs.

    python3 viewer/prepare_textures.py <directory of extracted downloads>

Not part of a build: the results are committed. Kept so that a texture can be
replaced without rediscovering how the others were made.

Two kinds come out. A *natural* surface keeps its own colour. A *paintable* one
has its colour divided out, leaving only light and shade around white, so that
one siding texture can be a red barn, a grey workshop and a cream house.
"""
import io, sys, zipfile
from pathlib import Path
import numpy as np
from PIL import Image

OUT = Path(__file__).parent / "textures"
# name: (asset, pixels, paintable contrast or None)
SURFACES = {
    "grass": ("Grass004", 1024, None),
    "gravel": ("Gravel023", 512, 0.9),
    "soil": ("Ground103", 512, None),
    "cobble": ("PavingStones070", 512, None),
    "asphalt": ("Asphalt031", 512, 0.8),
    "patio": ("PavingStones128", 512, 0.6),
    "plaster": ("PaintedPlaster017", 256, 1.0),
    "siding": ("WoodSiding008", 512, 0.8),
    "roof": ("RoofingTiles013A", 512, 0.9),
    "metal": ("CorrugatedSteel005", 512, 0.6),
    "planks": ("Planks012", 512, 0.8),
    "timber": ("WoodSiding011", 512, 0.8),
    "stone": ("Bricks075A", 512, None),
    "brick": ("Bricks059", 512, None),
    "concrete": ("Concrete034", 256, 1.0),
    "tile": ("Tiles107", 256, 1.0),
    "rock": ("Rock030", 256, 0.9),
}

def read(archive, suffix):
    with zipfile.ZipFile(archive) as z:
        name = next(n for n in z.namelist() if n.endswith(suffix))
        return Image.open(io.BytesIO(z.read(name))).convert("RGB")

def paintable(image, contrast):
    a = np.asarray(image, float) / 255
    grey = a @ [0.3, 0.59, 0.11]
    grey = 1 + (grey / grey.mean() - 1) * contrast
    grey = np.clip(grey * 0.86, 0, 1)
    return Image.fromarray((grey[..., None].repeat(3, 2) * 255).astype("uint8"))

def main():
    source = Path(sys.argv[1])
    OUT.mkdir(exist_ok=True)
    for name, (asset, size, contrast) in SURFACES.items():
        archive = source / asset / "a.zip"
        colour = read(archive, "_Color.jpg").resize((size, size), Image.LANCZOS)
        if contrast is not None:
            colour = paintable(colour, contrast)
        normal = read(archive, "_NormalGL.jpg").resize((min(size, 512),) * 2, Image.LANCZOS)
        colour.save(OUT / f"{name}.jpg", quality=80, optimize=True)
        normal.save(OUT / f"{name}_n.jpg", quality=78, optimize=True)
    total = sum(p.stat().st_size for p in OUT.glob("*.jpg"))
    print(f"{len(SURFACES)} surfaces, {total / 1e6:.2f} MB")

if __name__ == "__main__":
    main()
