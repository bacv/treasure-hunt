from pathlib import Path

LIGHT = Path(__file__).resolve().parent.parent / "game/light"
TEXT = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://light/{name}"

[params]

compress/mode=0
mipmaps/generate=false
detect_3d/compress_to=0
"""
for image in sorted(LIGHT.glob("*.png")) + sorted(LIGHT.glob("*.hdr")):
    target = image.with_name(image.name + ".import")
    if not target.exists():
        target.write_text(TEXT.format(name=image.name))
