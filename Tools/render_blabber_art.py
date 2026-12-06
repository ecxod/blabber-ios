#!/usr/bin/env python3
"""Convert the pinned Blabber artwork to this fork's iOS asset catalog sizes."""
import hashlib
import json
from pathlib import Path
import shutil

import cairosvg
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'Artwork/Blabber'
ASSETS = ROOT / 'SiskinIM/Assets.xcassets'


def write_catalog(path, contents):
    path.mkdir(parents=True, exist_ok=True)
    (path / 'Contents.json').write_text(json.dumps(contents, indent=2) + '\n')


def render():
    sources = json.loads((ART / 'sources.json').read_text())
    for name, checksum in sources['sha256'].items():
        if hashlib.sha256((ART / name).read_bytes()).hexdigest() != checksum:
            raise ValueError('Original artwork checksum mismatch: ' + name)
    for name, checksum in sources['adaptations']['sha256'].items():
        if hashlib.sha256((ART / 'refined' / name).read_bytes()).hexdigest() != checksum:
            raise ValueError('Refined artwork checksum mismatch: ' + name)

    logo = Image.open(ART / 'refined/icon.png').convert('RGBA')
    simple = Image.open(ART / 'logo_android_2.png').convert('RGBA')
    orange = logo.getpixel((100, 100))
    for catalog in [ASSETS, ROOT / 'SiskinIM - Share/Assets.xcassets']:
        for variant, source, background in [
            ('BlabberIcon', logo, orange), ('AppIcon-Simple', simple, 'white')
        ]:
            directory = catalog / (variant + '.appiconset')
            contents = json.loads((directory / 'Contents.json').read_text())
            for entry in contents['images']:
                width, height = (float(x) for x in entry['size'].split('x'))
                scale = float(entry['scale'].removesuffix('x'))
                pixels = (round(width * scale), round(height * scale))
                name = entry.setdefault('filename', str(pixels[0]) + '.png')
                image = source.resize(pixels, Image.Resampling.LANCZOS)
                opaque = Image.new('RGBA', pixels, background)
                opaque.alpha_composite(image)
                opaque.convert('RGB').save(directory / name, optimize=True)
            write_catalog(directory, contents)

    logo.resize((1024, 1024), Image.Resampling.LANCZOS).save(
        ASSETS / 'appLogo.imageset/1024.png', optimize=True)
    qr = ASSETS / 'blabberLogo.imageset'
    write_catalog(qr, {'images': [{'idiom': 'universal', 'filename': '1024.png',
                                 'scale': '1x'}], 'info': {'author': 'xcode', 'version': 1}})
    shutil.copyfile(ASSETS / 'appLogo.imageset/1024.png', qr / '1024.png')
    header = ASSETS / 'blabberHeader.imageset'
    write_catalog(header, {'images': [{'idiom': 'universal', 'filename': 'header.png',
                                     'scale': '1x'}], 'info': {'author': 'xcode', 'version': 1}})
    shutil.copyfile(ART / 'refined/header.png', header / 'header.png')

    camera = ASSETS / 'switchCamera.imageset'
    entries = []
    for scale in [1, 2, 3]:
        name = f'camera-{scale}x.png'
        cairosvg.svg2png(url=str(ART / 'flip_camera_android-black-24dp.svg'),
                        write_to=str(camera / name), output_width=30 * scale,
                        output_height=30 * scale)
        entries.append({'idiom': 'universal', 'filename': name, 'scale': f'{scale}x'})
    write_catalog(camera, {'images': entries, 'info': {'author': 'xcode', 'version': 1},
                           'properties': {'template-rendering-intent': 'template'}})


if __name__ == '__main__':
    render()
