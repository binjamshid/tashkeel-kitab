"""Controls for literal text and page comparisons. Does not require a PDF renderer."""
import unittest

from check_pdf import compare, poppler_text, raster_digest


class PDFChecks(unittest.TestCase):
    def test_do_not_normalize_the_writers_text(self):
        self.assertEqual(poppler_text("\u202bعِلْم\u202c\n\n\f  a  b \n\f"), ["عِلْم", "  a  b "])
        self.assertEqual(compare(["كُتِبَ", "أيٌّ", "أ ب"], ["كُتِبَ", "أيٌّ", "أب"]),
                         dict(total=3, exact=1, changed_pages=[2, 3]))
        self.assertEqual(compare(["بِتُّ، 123"], ["بِتُّ123 ،"])["exact"], 0)

    def test_missing_extra_and_truncated_pages_are_failures(self):
        for a, b in (([], []), (["واحد"], []), (["ب"], ["ب", "ب"])):
            with self.assertRaisesRegex(ValueError, "PDF pages"):
                compare(a, b)
        with self.assertRaisesRegex(ValueError, "truncated"):
            poppler_text("نص\n")

    def test_pixels_reject_blank_clipped_or_truncated_pages(self):
        header = b"P5\n940 157\n255\n"
        empty = b"\xff" * (940 * 157)
        valid = header + empty[:15400] + bytes(75) + empty[15475:]
        self.assertNotEqual(raster_digest(valid), raster_digest(valid.replace(bytes(75), bytes(74) + b"\xf7")))
        for page in (header + empty, header + bytes(75) + empty[75:], valid[:-1], valid + b"x",
                     valid.replace(b"940 157", b"157 940"), valid[:-1] + b"\x10"):
            with self.assertRaises(ValueError):
                raster_digest(page)
