import tempfile
from pathlib import Path
import unittest
from Tools.validate_project_sources import missing_sources


class ProjectSourcePathsTests(unittest.TestCase):
    def test_profile_source_must_belong_to_its_real_group(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'SiskinIM/settings').mkdir(parents=True)
            (root / 'SiskinIM/settings/Profile.swift').write_text('')
            objects = {
                'main': {'isa': 'PBXGroup', 'children': ['app']},
                'app': {'isa': 'PBXGroup', 'path': 'SiskinIM', 'children': ['settings', 'source']},
                'settings': {'isa': 'PBXGroup', 'path': 'settings', 'children': []},
                'source': {'isa': 'PBXFileReference', 'path': 'Profile.swift', 'sourceTree': '<group>'},
                'build': {'isa': 'PBXBuildFile', 'fileRef': 'source'},
                'phase': {'isa': 'PBXSourcesBuildPhase', 'files': ['build']},
            }
            self.assertEqual(missing_sources({'objects': objects}, root), [str(root / 'SiskinIM/Profile.swift')])
            objects['app']['children'].remove('source')
            objects['settings']['children'].append('source')
            self.assertEqual(missing_sources({'objects': objects}, root), [])

    def test_source_root_reference_does_not_inherit_virtual_group_path(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'Shared.swift').write_text('')
            objects = {
                'group': {'isa': 'PBXGroup', 'path': 'Virtual', 'children': ['source']},
                'source': {'isa': 'PBXFileReference', 'path': 'Shared.swift', 'sourceTree': 'SOURCE_ROOT'},
                'build': {'isa': 'PBXBuildFile', 'fileRef': 'source'},
                'phase': {'isa': 'PBXSourcesBuildPhase', 'files': ['build']},
            }
            self.assertEqual(missing_sources({'objects': objects}, root), [])
