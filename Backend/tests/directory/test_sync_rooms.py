import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('sync_rooms', Path(__file__).parents[2] / 'directory/sync_rooms.py')
sync = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync)


class DirectoryTests(unittest.TestCase):
    def test_paginated_snapshot_and_atomic_retention(self):
        pages = {None: {'items': [{'address': 'a@muc.example', 'name': 'Room A', 'nusers': 3}]},
                 'a@muc.example': {'items': [{'address': 'b@muc.example', 'name': 'Room B'}]},
                 'b@muc.example': {'items': []}}
        snapshot = sync.collect(pages.__getitem__, lambda _: None)
        self.assertEqual(len(snapshot['rooms']), 2)
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / 'rooms.json'
            sync.publish(snapshot, output)
            self.assertEqual(json.loads(output.read_text())['rooms'], snapshot['rooms'])
            self.assertTrue(output.with_suffix('.json.gz').exists())
            old = {'rooms': [{'address': f'{i}@muc.example'} for i in range(200)]}
            output.write_text(json.dumps(old))
            with self.assertRaises(ValueError):
                sync.publish(snapshot, output)
            self.assertEqual(json.loads(output.read_text()), old)

    def test_bad_upstream_does_not_publish(self):
        for result in [{}, {'items': None}, {'items': [{'address': 'https://evil.example/'}]}]:
            with self.assertRaises(ValueError):
                sync.collect(lambda _: result, lambda _: None)
        with self.assertRaises(ValueError):
            sync.collect(lambda _: {'items': [{'address': 'same@muc.example'}]}, lambda _: None)

    def test_only_public_metadata_is_preserved(self):
        room = sync.normalize({'address': 'room@muc.example', 'name': 'A\x00B', 'password': 'secret', 'nusers': -2})
        self.assertEqual(room['name'], 'AB')
        self.assertEqual(room['nusers'], 0)
        self.assertNotIn('password', room)


if __name__ == '__main__':
    unittest.main()
