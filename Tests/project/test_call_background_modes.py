from pathlib import Path
import plistlib
import unittest


class CallBackgroundModesTests(unittest.TestCase):
    def test_voip_calls_can_use_audio_with_a_locked_screen(self):
        root = Path(__file__).resolve().parents[2]
        info = plistlib.loads((root / 'SiskinIM/Info.plist').read_bytes())
        self.assertIn('voip', info['UIBackgroundModes'])
        self.assertIn('audio', info['UIBackgroundModes'])
