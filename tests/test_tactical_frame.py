"""The rounded Tactical frame's art: scripts/make_tactical_frame.py and its output."""

import importlib.util
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("make_tactical_frame", ROOT / "scripts" / "make_tactical_frame.py")
frame = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(frame)
BUILDER_SPEC = importlib.util.spec_from_file_location("build_release", ROOT / "scripts" / "build_release.py")
builder = importlib.util.module_from_spec(BUILDER_SPEC)
BUILDER_SPEC.loader.exec_module(builder)


def alpha(data, x, y):
    return data[18 + (y * frame.SIZE + x) * 4 + 3]


class TacticalFrameTest(unittest.TestCase):
    def test_committed_files_are_the_scripts_output(self):
        for name, data in frame.render().items():
            with self.subTest(name=name):
                self.assertEqual((ROOT / name).read_bytes(), data)

    def test_the_output_is_deterministic(self):
        self.assertEqual(frame.render(), frame.render())

    def test_the_builder_accepts_both(self):
        for name in frame.FILES.values():
            builder._validate_tga(name, (ROOT / name).read_bytes())
            self.assertIn(name, builder.MEDIA_FILES)

    def test_white_pixels_tinted_in_the_client(self):
        for name in frame.FILES.values():
            data = (ROOT / name).read_bytes()
            pixels = data[18:]
            for index in range(0, len(pixels), 4):
                self.assertEqual(pixels[index:index + 3], b"\xff\xff\xff", name)

    def test_rounded_corners_and_a_two_pixel_edge(self):
        fill = (ROOT / frame.FILES["fill"]).read_bytes()
        edge = (ROOT / frame.FILES["edge"]).read_bytes()
        self.assertEqual(alpha(fill, 0, 0), 0, "the corner is cut away")
        self.assertEqual(alpha(fill, 16, 0), 255, "the top edge is solid")
        self.assertEqual(alpha(fill, 16, 16), 255)
        self.assertEqual(alpha(edge, 16, 0), 255, "the border, first pixel")
        self.assertEqual(alpha(edge, 16, 1), 255, "the border, second pixel")
        self.assertEqual(alpha(edge, 16, 2), 0, "inside the border: empty")
        self.assertEqual(alpha(edge, 0, 0), 0)

    def test_the_slice_margin_matches_swing_lua(self):
        source = (ROOT / "Swing.lua").read_text(encoding="utf-8")
        match = re.search(r"Swing\.TACTICAL_SLICE = (\d+)", source)
        self.assertEqual(int(match.group(1)), frame.SLICE)
        self.assertGreater(frame.SLICE, frame.RADIUS)
        self.assertEqual(frame.RADIUS, 6, "Dyre, 2026-12-06: a 6 px radius")


if __name__ == "__main__":
    unittest.main()
