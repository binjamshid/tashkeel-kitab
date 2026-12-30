"""Synthetic structural controls. No treebank or trained weights enter CI."""
import unittest

from structure_data import COUNTS, annotation, examples, surface, vector
from fit_selection import collect, losses, held_out
from scorer import partition
from probe_options import probe_arguments


class StructureTest(unittest.TestCase):
    def test_fused_clitic_does_not_supervise_host_case(self):
        text = """1\tمر\t_\tVERB\t_\tAspect=Perf\t0\troot\t_\t_
2-3\tبالبيت\t_\t_\t_\t_\t_\t_\t_\t_
2\tب\t_\tADP\t_\t_\t3\tcase\t_\t_
3\tالبيت\t_\tNOUN\t_\tCase=Gen\t1\tobl\t_\t_
"""
        got = list(examples(text))
        self.assertEqual(len(got), 1)
        self.assertEqual(got[0][0][-4:], [5, 8, 0, 0])
        self.assertEqual(got[0][1][-4:], [1, 6, 3, 1])
        self.assertEqual(got[0][1][:-4], vector("بالبيت"))
        self.assertEqual(sum(COUNTS), 50)
        rows, parts = surface(text)
        self.assertEqual(annotation(rows[1][1]*2, parts, 1, 0, 2), [-1]*4)

    def test_bad_boundary(self):
        with self.assertRaises(ValueError):
            surface("1-2\tكتابك\t_\t_\t_\t_\t_\t_\t_\t_")
        self.assertEqual(len(vector("أراد")), 17)
        self.assertNotEqual(vector("كتب"), vector("كتيب"))

    def test_selector_guard_and_goals(self):
        self.assertEqual(losses([4, 6], [4, 4]), [1, 1, 1, 1, 0])
        self.assertEqual(losses([4, 4], [4, 6]), [1, 1, 1, 0, 1])
        with self.assertRaisesRegex(ValueError, "matching"):
            probe_arguments(selection="unpaired")
        with self.assertRaises(ValueError):
            collect([("ن", [("ن", ("َ",))])], ['[{"offset":0,"features":[],"choices":[[4],[4]]}]'])

    def test_selection_fold_is_independent_of_the_training_reservation(self):
        samples = ["نص" + str(i) for i in range(5000)]
        held = [held_out(s) for s in samples if partition(s) == "reserved"]
        self.assertTrue(.1 <= sum(held)/len(held) <= .3)
