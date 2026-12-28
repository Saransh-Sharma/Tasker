"""Check SwiftUI argument types before a view first uses its stitchable function."""

from pathlib import Path
import re
import unittest


class ShaderArgumentsTests(unittest.TestCase):
    def test_bounding_rect_matches_metal(self):
        design = Path(__file__).resolve().parents[2] / "LifeBoard/DesignSystem"
        swift = (design / "LifeBoardSignatureEffects.swift").read_text()
        metal = (design / "Effects/LifeBoardSignatureEffects.metal").read_text()
        functions = re.findall(
            r'ShaderFunction\(library: \.default, name: "(\w+)"\),\s*arguments: \[\s*\.boundingRect',
            swift,
        )
        self.assertTrue(functions)
        self.assertEqual(len(functions), swift.count(".boundingRect"))
        for name in functions:
            with self.subTest(effect=name):
                declaration = re.search(rf"\b{name}\s*\(([^)]*)\)", metal)
                self.assertIsNotNone(declaration)
                parameters = declaration.group(1).split(",")
                # These layer and color effects receive position and source
                # before SwiftUI's user arguments. A rect includes its origin.
                self.assertEqual(parameters[2].split()[0], "float4")
