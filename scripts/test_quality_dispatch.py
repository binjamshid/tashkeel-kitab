"""Exercise the indexed character cascade without private model inputs."""
import unittest
from types import SimpleNamespace

from build_font import IGNORE_MARKS, make_chain_fmt2_subtable, wrap_extension_lookup
from case_lookups import CaseCompiler


class DispatchTests(unittest.TestCase):
    def setUp(self):
        self.gmap = {"a": 0, "b": 1, "c": 2, "d": 3}
        self.classes = {"a": 1, "b": 2, "c": 3, "d": 18}
        font = SimpleNamespace(getGlyphOrder=lambda: list(self.gmap), getReverseGlyphMap=lambda: self.gmap)
        self.compiler = CaseCompiler(font, 39)

    def table(self, rules):
        return make_chain_fmt2_subtable(self.gmap, self.classes, self.classes, self.classes,
                                       {1: rules}, ["a"])

    def test_preserves_priority_across_subtables_and_collisions(self):
        for back in (True, False):
            def rule(key, action):
                context = [key, 1]
                return (context if back else [], [], [] if back else context, [(0, action)])
            original = wrap_extension_lookup([self.table([rule(2, 1), rule(3, 2)]),
                                              self.table([rule(18, 3), rule(2, 4)])], IGNORE_MARKS)
            indexed = self.compiler.index_characters(original, back)
            self.assertEqual(self.compiler.active, [])
            for key, expected in [(2, [1, 4]), (3, [2]), (18, [3])]:
                lookup = indexed
                for level in range(2):
                    self.assertEqual(lookup.LookupFlag, IGNORE_MARKS)
                    matches = []
                    for part in lookup.SubTable:
                        sub = part.ExtSubTable
                        classes = (sub.BacktrackClassDef if back else sub.LookAheadClassDef).classDefs
                        glyph = next(g for g, c in self.classes.items() if c == key)
                        for r in sub.ChainSubClassSet[1].ChainSubClassRule:
                            self.assertEqual(r.Input, [])
                            context = r.Backtrack if back else r.LookAhead
                            if context == ([classes[glyph], 1] if level else [classes[glyph]]):
                                matches.append(r.SubstLookupRecord[0].LookupListIndex)
                    if not level:
                        self.assertEqual(len(matches), 1)
                        lookup = self.compiler.lookups[matches[0] - self.compiler.offset]
                self.assertEqual(matches, expected)

    def test_rejects_missing_neighbour_or_unexpected_input(self):
        for rule in [([], [], [1], [(0, 0)]), ([2], [1], [], [(0, 0)]), ([2], [], [], [(0, 39)])]:
            with self.assertRaises(ValueError):
                self.compiler.index_characters(wrap_extension_lookup([self.table([rule])], IGNORE_MARKS), True)
