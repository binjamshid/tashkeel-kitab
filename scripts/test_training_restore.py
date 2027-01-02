"""Optional training environment tests. These require PyTorch, never the private data."""
from hashlib import sha256
import unittest

import torch

from train_sentence import SentenceModel, encode, restore
from train_keys import perturb_history


class TrainingRestoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.manual_seed(731)
        torch.set_num_threads(2)

    def test_checkpoints_round_trip_byte_for_byte(self):
        for params in ({}, {"keyboard": True}, {"keyboard": True, "wide": True},
                       {"keyboard": True, "large_prefix": True}):
            with self.subTest(params=params):
                raw = encode(SentenceModel(**params))
                model = SentenceModel(**params)
                restore(model, raw, sha256(raw).hexdigest())
                self.assertEqual(encode(model), raw)

    def test_refuse_changed_layout_or_identity(self):
        raw = encode(SentenceModel())
        digest = sha256(raw).hexdigest()
        for model, data, expected in (
            (SentenceModel(keyboard=True), raw, digest),
            (SentenceModel(keyboard=True, large_prefix=True), raw, digest),
            (SentenceModel(), raw, "f" * 64),
            (SentenceModel(), raw[:-2], sha256(raw[:-2]).hexdigest()),
        ):
            with self.assertRaisesRegex(ValueError, "initialization"):
                restore(model, data, expected)

    def test_prefix_layout_and_editor_cannot_be_confused_even_at_equal_length(self):
        with self.assertRaisesRegex(ValueError, "layout"):
            SentenceModel(large_prefix=True)
        with self.assertRaisesRegex(ValueError, "layout"):
            SentenceModel(keyboard=True, wide=True, large_prefix=True)
        large = encode(SentenceModel(keyboard=True, large_prefix=True))
        self.assertEqual(large[:8], b"TKKEYS03")
        self.assertEqual(len(large), len(encode(SentenceModel())))
        with self.assertRaisesRegex(ValueError, "initialization"):
            restore(SentenceModel(), large, sha256(large).hexdigest())

    def test_history_noise_never_changes_pending_letters_internal_vowels_or_masked_positions(self):
        torch.manual_seed(727)
        features = torch.zeros(2048, 7, 4, dtype=torch.int32)
        features[..., 0] = torch.tensor([30, 85, 22, 90, 88, 45, 76])
        active = torch.zeros(2048, 7, dtype=torch.bool)
        active[:, 5:] = True
        hints = torch.tensor([4, 6, 5, 0, 14, 4, 6]).expand(2048, -1).clone()
        before = hints.clone()
        result = perturb_history(features, active, hints)
        self.assertTrue(torch.equal(hints, before))
        self.assertGreater((result[:, 1] != before[:, 1]).sum().item(), 0)
        self.assertTrue(torch.all((result[:, 1] >= 1) & (result[:, 1] <= 7)))
        for i in (0, 2, 3, 4, 5, 6):
            self.assertTrue(torch.equal(result[:, i], before[:, i]))

    def test_refuse_invalid_floats_and_changed_padding(self):
        model = SentenceModel(keyboard=True, wide=True)
        raw = encode(model)
        for offset, value, reason in [(len(raw)-2, b"\x00\x7c", "weights")] + [
            (8+2*start, b"\x00\x3c", "padding") for start in (0, 11600, 11872, 12144)
        ]:
            with self.subTest(offset=offset):
                data = raw[:offset] + value + raw[offset+2:]
                with self.assertRaisesRegex(ValueError, reason):
                    restore(model, data, sha256(data).hexdigest())
