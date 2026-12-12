"""Pack only the UV islands used by the AZP1 head and neck."""
from pathlib import Path
import sys
from PIL import Image

source, dest = map(Path, sys.argv[1:])
with Image.open(source) as texture:
    size = texture.width
    if texture.height != size or size % 8:
        raise ValueError('Expected a square MakeHuman texture divisible into eight tiles')
    tile = size // 8
    atlas = Image.new('RGB', (3*tile, size))
    # Island offsets in eighths of the source dimensions, measured from the top left.
    for sx, sy, ex, ey, tx, ty in [(5, 1, 8, 8, 0, 1), (2, 0, 5, 1, 0, 0)]:
        atlas.paste(texture.crop(tuple(n*tile for n in (sx, sy, ex, ey))), (tx*tile, ty*tile))
    atlas.save(dest)
