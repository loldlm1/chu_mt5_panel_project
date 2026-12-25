"""Structural guard for the public panel title. Confirm rendering on demo."""
from pathlib import Path
import re
import unittest

EXPERTS = Path(__file__).resolve().parents[1] / 'Experts'


class PanelVersionTests(unittest.TestCase):
    def test_title_shows_the_ea_version(self):
        ea = (EXPERTS / 'Chu_Sniper_Manager.mq5').read_text()
        version = re.search(r'^#property\s+version\s+"(\d+)\.(\d{2})(\d)"', ea, re.M)
        self.assertIsNotNone(version, 'Expected MAJOR.YYY EA metadata')
        major, minor, patch = map(int, version.groups())
        panel = (EXPERTS / 'ChuSniper/Panel.mqh').read_text()
        title = re.search(r'"Chu Sniper \| (v[\d.]+) \| ', panel)
        self.assertIsNotNone(title, 'Missing version in panel title')
        self.assertEqual(title.group(1), f'v{major}.{minor}.{patch}')

    def test_price_levels_stay_behind_panel_controls(self):
        objects = (EXPERTS / 'ChuSniper/ChartObjects.mqh').read_text()
        levels = objects.split('void DrawPriceLevel(', 1)[1]
        self.assertIn('OBJPROP_BACK,true', levels)
        self.assertIn('OBJPROP_WIDTH,3', levels)
        self.assertIn('OBJPROP_SELECTABLE,false', levels)
