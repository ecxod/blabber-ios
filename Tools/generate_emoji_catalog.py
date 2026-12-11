"""Rebuild the bundled offline picker from checksum-pinned Unicode/CLDR data.

Usage: python3 Tools/generate_emoji_catalog.py [--cache DIRECTORY]
The optional cache can supply the three original input files without a network.
Unicode data and annotations use Unicode-LICENSE.txt beside the generated catalog.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import urllib.request

REVISION = '7d2b9cb11cec08f4d333ad73209deb3df0711c3b'
BASE = f'https://raw.githubusercontent.com/unicode-org/cldr-json/{REVISION}/cldr-json/'
SOURCES = {
    'emoji-test.txt': ('https://unicode.org/Public/18.0.0/emoji/emoji-test.txt', '8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a'),
    'annotations.json': (BASE + 'cldr-annotations-full/annotations/de/annotations.json', '4cf155867afb33b66b935edaac882e316c9c96a675e9c4a39af35c07f382d87c'),
    'annotationsDerived.json': (BASE + 'cldr-annotations-derived-full/annotationsDerived/de/annotations.json', 'f16e90bd7b197dbfa40ffc42ca284e01e4e614bd4f1c7874b67e244056699fb7'),
}


def generate(inputs):
    annotations = {}
    for name in ['annotations.json', 'annotationsDerived.json']:
        document = json.loads(inputs[name])
        root = next(iter(document.values()))
        annotations.update(root['annotations'])
    # CLDR keys omit optional emoji-presentation selectors.
    annotations = {key.replace('\ufe0f', ''): value for key, value in annotations.items()}
    groups, aliases = [], []
    for line in inputs['emoji-test.txt'].decode().splitlines():
        if line.startswith('# group: '):
            groups.append({'name': line[9:], 'emojis': []})
        match = re.match(r'^([0-9A-F ]+)\s*;\s*(\S+)\s*#\s*\S+\s+E[\d.]+\s+(.+)$', line)
        if not match:
            continue
        points, status, name = match.groups()
        emoji = ''.join(chr(int(point, 16)) for point in points.split())
        if status in ['minimally-qualified', 'unqualified']:
            aliases.append(emoji)
        if status != 'fully-qualified':
            continue
        annotation = annotations.get(emoji.replace('\ufe0f', ''), {})
        groups[-1]['emojis'].append({'emoji': emoji, 'name': name,
            'germanName': next(iter(annotation.get('tts', [])), name),
            'keywords': ' '.join(annotation.get('default', []))})
    groups = [group for group in groups if group['emojis']]
    return {'version': '18.0', 'groups': groups, 'aliases': aliases}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path)
    args = parser.parse_args()
    inputs = {}
    for name, (url, checksum) in SOURCES.items():
        cached = args.cache / name if args.cache else None
        data = cached.read_bytes() if cached and cached.exists() else urllib.request.urlopen(url, timeout=60).read()
        if hashlib.sha256(data).hexdigest() != checksum:
            raise SystemExit('Unicode source checksum mismatch: ' + name)
        inputs[name] = data
    catalog = generate(inputs)
    output = Path(__file__).resolve().parents[1] / 'SiskinIM/reactions/EmojiCatalog.json'
    output.write_text(json.dumps(catalog, ensure_ascii=False, separators=(',', ':')) + '\n')
    print(f'{sum(len(group["emojis"]) for group in catalog["groups"])} emojis in {len(catalog["groups"])} categories, {output.stat().st_size} bytes')


if __name__ == '__main__':
    main()
