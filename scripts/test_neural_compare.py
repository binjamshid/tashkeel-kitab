"""Synthetic controls for the offline neural experiment. No corpus is needed."""
from argparse import Namespace
from collections import Counter
from contextlib import redirect_stdout
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import neural_compare as runner
import neural_model as nn
import numpy as np
import scorer


def row(text):
    return [scorer.parse(word)[:2] for word in text.split()]


def corpus(*texts):
    return runner.Corpus(map(row, texts), Counter(), {}, {}, fit=True)


class NeuralTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.args = Namespace(train=self.root/"train", diagnostic=self.root/"diag",
                              output=self.root/"run", train_roles=None, diagnostic_roles=None,
                              epochs=1, batch_size=8, seed=7, max_train_words=0)
        self.args.train.write_text("كَتَبَ قَلَمًا\nجَاءَ الوَلَدُ\n", encoding="utf8")
        self.args.diagnostic.write_text("قَرَأَ كِتَابَهُ\nمَرَّ\n", encoding="utf8")

    def test_gradients_including_repeated_embeddings_and_split_head(self):
        batch = next(corpus("كَتَبَ كَتَبَ").batches(2))
        batch = (*batch[:3], np.array([0, 1]))
        for encoder in ("conv", "rnn"):
            model = nn.Model(encoder, "both", "split", ["A", "B"])
            model.p = {k: v.astype(np.float64) for k, v in model.p.items()}
            _, grads = model.gradients(*batch)
            self.assertEqual(grads.keys(), model.p.keys())
            for key, weights in model.p.items():
                with self.subTest(encoder=encoder, key=key):
                    index = np.unravel_index(np.abs(grads[key]).argmax(), weights.shape)
                    delta = 1e-5
                    weights[index] += delta
                    plus = model.gradients(*batch)[0]
                    weights[index] -= 2*delta
                    minus = model.gradients(*batch)[0]
                    weights[index] += delta
                    self.assertAlmostEqual(grads[key][index], (plus-minus)/(2*delta), places=6)

    def test_models_learn_without_roles(self):
        data = corpus("كَتَبَ قَلَمًا قَرَأَ")
        for encoder in ("conv", "rnn"):
            for heads in ("joint", "split"):
                model = nn.Model(encoder, "left", heads)
                self.assertNotIn("role", model.p)
                initial = model.p["embedding"].copy()
                before = runner.evaluate(model, data, 4)
                nn.train(model, lambda rng: data.batches(4, rng), 20, 123)
                after = runner.evaluate(model, data, 4)
                self.assertFalse(np.array_equal(initial, model.p["embedding"]))
                self.assertLess(after["der"], before["der"])
                self.assertEqual(after["ending_accuracy"], 1.0)
                self.assertIsNone(after["role_accuracy"])

    def test_left_model_sees_only_two_preceding_words_and_complete_current_word(self):
        def target(model, text):
            batch = next(corpus(text).batches(16))
            return model.forward(*batch[:2])[0][3]

        for encoder in ("conv", "rnn"):
            left = nn.Model(encoder, "left", "joint")
            both = nn.Model(encoder, "both", "joint")
            text = "قَرَأَ كَتَبَ عِلم قَلَم"
            for model in (left, both):
                np.testing.assert_array_equal(target(model, text), target(model, "فَهِمَ كتب علم قلم"))
                self.assertFalse(np.array_equal(target(model, text), target(model, "قَرَأَ فهم علم قلم")))
            extension = text + " بَاب"
            np.testing.assert_allclose(target(left, text), target(left, extension), atol=1e-6)
            self.assertFalse(np.allclose(target(both, text), target(both, extension)))

    def test_exact_errors_match_scorer_including_unmarked_and_shadda(self):
        text = "مَرَّ كُتِبَ ب"
        data = corpus(text)
        model = nn.Model("conv", "left", "joint")
        for value in model.p.values():
            value.fill(0)  # argmax ties select the null label
        metrics = runner.evaluate(model, data, 8)
        reference = Counter()
        bare = [w for w, _ in row(text)]
        scorer.measure(reference, row(text), bare, bare)
        for key in reference.keys() - {"fixed_letters", "regressed_letters", "internal_word_errors"}:
            self.assertEqual(metrics[key], reference[key], key)
        self.assertEqual(metrics["ending_accuracy"], 1/3)
        self.assertEqual(metrics["required_ending_accuracy"], 0)
        self.assertEqual(metrics["der"], 5/6)
        self.assertEqual(metrics["internal_der"], 1)

    def test_probe_integrity_and_pre_suffix_errors(self):
        model = nn.Model("conv", "left", "joint")
        for v in model.p.values():
            v.fill(0)
        text = "كُتِبَ الدرسُ"
        self.assertEqual(runner.probe_output(model, text), text)
        result = runner.probes(model)
        self.assertEqual(result["targets"], 28)
        self.assertEqual(result["passed"], 1)
        self.assertIn("pronoun-object", result["failed"])
        self.assertIn("pronoun-object-suffix", result["failed"])
        self.assertNotIn("explicit", result["failed"])

    def test_quantized_round_trip_and_corruption(self):
        model = nn.Model("rnn", "both", "joint", ["A", "B"])
        path = self.root/"test.npz"
        digest = model.save(path, True)
        replay = nn.Model.load(path, digest)
        self.assertEqual(replay.config, model.config)
        for k, value in model.p.items():
            np.testing.assert_allclose(value, replay.p[k], atol=np.max(np.abs(value))/254 + 1e-7)
        path.write_bytes(path.read_bytes()[:-1])
        with self.assertRaisesRegex(ValueError, "checksum"):
            nn.Model.load(path, digest)

    def test_deterministic_matrix_and_diagnostic_isolation(self):
        with redirect_stdout(StringIO()):
            first = runner.compare(self.args)
            self.args.output = self.root/"second"
            self.args.diagnostic.write_text("قُرِئَ كِتَابُهُ\nمَرَّ\n", encoding="utf8")
            second = runner.compare(self.args)
        self.assertEqual(first["role_classes"], 0)
        self.assertEqual(len(first["candidates"]), 8)
        self.assertEqual(len(list(self.args.output.glob("*.npz"))), 16)
        for name, item in first["candidates"].items():
            for precision in ("float32", "int8"):
                self.assertEqual(item[precision]["sha256"], second["candidates"][name][precision]["sha256"])
                self.assertEqual(item[precision]["metrics"]["words"], 3)
            self.assertLess(item["int8"]["bytes"], item["float32"]["bytes"])
        self.assertEqual(json.loads((self.args.output/"report.json").read_text()), second)

    def test_optional_reviewed_roles_are_aligned_and_missing_labels_masked(self):
        def sidecar(path, bare, roles):
            # Test-only opaque IDs exercise the plumbing, never part of the training command.
            path.write_text(json.dumps(dict(segment=1, bare_sha256=sha256(bare.encode()).hexdigest(),
                                            source="unit test", reviewed=True, roles=roles)), encoding="utf8")

        self.args.train_roles = self.root/"labels"
        self.args.diagnostic_roles = self.root/"held"
        sidecar(self.args.train_roles, "كتب قلما", ["A", "B"])
        sidecar(self.args.diagnostic_roles, "قرأ كتابه", [None, "C"])
        with redirect_stdout(StringIO()):
            report = runner.compare(self.args)
        self.assertEqual(report["role_classes"], 2)
        self.assertEqual(len(report["candidates"]), 12)
        metrics = report["candidates"]["conv-left-joint-roles"]["int8"]["metrics"]
        self.assertEqual(metrics["role_targets"], 1)
        self.assertEqual(metrics["role_accuracy"], 0)
        sidecar(self.args.train_roles, "كتب", ["A", "B"])
        with self.assertRaisesRegex(ValueError, "Misaligned"):
            runner.corpora(self.args)
        self.args.train_roles.write_text('{"segment":1,"roles":["A"]}')
        with self.assertRaisesRegex(ValueError, "reviewed"):
            runner.corpora(self.args)

    def test_prefix_limit_finishes_segment_and_reports_partial_overlap(self):
        self.args.max_train_words = 1
        self.args.diagnostic.write_text("كُتِبَ قَلَمًا\nمَرَّ\n", encoding="utf8")
        _, test, _, training, diagnostic = runner.corpora(self.args)
        self.assertEqual(training["words"], 2)
        self.assertEqual(training["diagnostic_exact_segments"], 1)
        self.assertEqual(diagnostic["words"], 3)
        counts = runner.evaluate(nn.Model("conv", "left", "split"), test, 1)
        self.assertEqual(counts["words"], 3)
        alone = runner.evaluate(nn.Model("conv", "both", "joint"), corpus("بَ"), 1)
        self.assertIsNone(alone["internal_der"])

    def test_no_empty_identical_or_entirely_overlapping_split(self):
        for text, reason in (("abc", "vocalized"), ("قال", "vocalized"),
                             (self.args.train.read_text(), "identical"), ("كُتِبَ قَلَمًا", "overlaps")):
            self.args.diagnostic.write_text(text, encoding="utf8")
            with self.assertRaisesRegex(ValueError, reason):
                runner.compare(self.args)


if __name__ == "__main__":
    unittest.main()
