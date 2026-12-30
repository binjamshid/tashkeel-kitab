"""Optional training environment tests. These require PyTorch, never the private data."""
from hashlib import sha256
import unittest

import torch

from train_sentence import SentenceModel, encode, restore


class TrainingRestoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        torch.manual_seed(731)
        torch.set_num_threads(2)

    def test_checkpoints_round_trip_byte_for_byte(self):
        for params in ({}, {"keyboard": True}, {"keyboard": True, "wide": True}):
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
            (SentenceModel(), raw, "f" * 64),
            (SentenceModel(), raw[:-2], sha256(raw[:-2]).hexdigest()),
        ):
            with self.assertRaisesRegex(ValueError, "initialization"):
                restore(model, data, expected)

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
