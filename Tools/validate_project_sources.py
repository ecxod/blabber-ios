"""Fail early if an explicit Xcode source reference points at a missing file."""
import argparse
import json
from pathlib import Path
import subprocess


def missing_sources(project, root):
    objects = project['objects']
    parents = {child: key for key, value in objects.items()
               for child in value.get('children', [])}

    def location(identifier, seen=()):
        if identifier in seen:
            raise ValueError('Cyclic Xcode group reference')
        item = objects[identifier]
        tree = item.get('sourceTree', '<group>')
        if tree == 'SOURCE_ROOT':
            base = root
        elif tree == '<absolute>':
            base = Path('/')
        elif tree == '<group>':
            parent = parents.get(identifier)
            base = location(parent, (*seen, identifier)) if parent else root
        else:
            raise ValueError('Unsupported source tree for source: ' + tree)
        return base / item.get('path', '')

    missing = []
    checked = set()
    for phase in objects.values():
        if phase.get('isa') != 'PBXSourcesBuildPhase':
            continue
        for build in phase['files']:
            reference = objects[build].get('fileRef')
            if reference is None or reference in checked:
                continue
            checked.add(reference)
            file = location(reference)
            if not file.is_file():
                missing.append(str(file))
    return sorted(missing)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('project', type=Path)
    args = parser.parse_args()
    source = args.project / 'project.pbxproj'
    data = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', str(source)]))
    missing = missing_sources(data, args.project.resolve().parent)
    if missing:
        for file in missing:
            print('::error::Xcode source file not found: ' + file)
        raise SystemExit(1)
    print('All explicit Xcode source paths exist.')
