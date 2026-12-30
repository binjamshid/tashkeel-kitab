"""Compile the case grammar into the gap between verse matching and bigrams."""

from collections import defaultdict
from types import SimpleNamespace

from build_font import (
    ARABIC_LETTERS,
    DIAC_CLASSES,
    DIAC_TO_MARK_GLYPHS,
    IGNORE_MARKS,
    add_empty_glyph,
    build_chunked_chain_subtables,
    make_chain_fmt2_subtable,
    make_mult_lookup,
    make_single_lookup,
    wrap_extension_lookup,
)
from case_grammar import (
    FIXED_FINALS,
    PREFIXES,
    RULES,
    Word,
    context_tag,
    contextual_readings,
    lexicon,
)
from fontTools.otlLib.builder import ChainContextSubstBuilder, ChainContextualRule

# Only temporary role glyphs and explicitly tagged inter-word spaces participate
# in the word-level pass. Normal letters are GDEF bases and vowels are marks.
IGNORE_BASES = 0x0002
LIGATURE_CLASS = 2
TOKEN_FLAGS = IGNORE_BASES | IGNORE_MARKS
SPACE = ("space", "uni00A0")
LETTERS = {c: f"uni{ord(c):04X}" for c in ARABIC_LETTERS}
FIRST = {
    c: [f"{name}.{prefix}{length}" for prefix in ("L", "DL") for length in range(2, 10)]
    for c, name in LETTERS.items()
}
MIDDLE = {c: [name, name + ".DM"] for c, name in LETTERS.items()}
END = {c: [name + ".E", name + ".DE"] for c, name in LETTERS.items()}


def all_glyphs(group):
    return [g for values in group.values() for g in values]


class CaseCompiler:
    def __init__(self, font, offset):
        self.font = font
        self.order = list(font.getGlyphOrder())
        self.gmap = font.getReverseGlyphMap().copy()
        self.offset = offset
        self.lookups = []
        self.active = []
        self.tokens = {}
        self.restore = {}
        self.joins = {}
        self.tags = defaultdict(dict)

    def glyph(self, name, *, gdef_class=LIGATURE_CLASS):
        glyph = "case." + name
        if glyph not in self.gmap:
            self.gmap[glyph] = len(self.order)
            self.order.append(glyph)
            add_empty_glyph(self.font, glyph, gdef_class=gdef_class)
        return glyph

    def lookup(self, lookup, *, active=False):
        index = self.offset + len(self.lookups)
        self.lookups.append(lookup)
        if active:
            self.active.append(index)
        return index

    def tag(self, word, letters):
        mapping = self.tags[word]
        for c in letters:
            for original in END[c]:
                if original in mapping:
                    continue
                glyph = self.glyph(f"{len(self.tokens)}.{word.kind}")
                mapping[original] = glyph
                self.tokens[glyph] = (word, original)
                self.restore[glyph] = [original]
        return word

    def mark_spaces(self):
        # Requiring two Arabic neighbours prevents agreement leaking across
        # punctuation even when the shaper ignores base glyphs in the next pass.
        mapping = {s: self.glyph(s) for s in SPACE}
        self.joins = {value: (key, "", "") for key, value in mapping.items()}
        action = self.lookup(make_single_lookup(mapping))
        subtable = make_chain_fmt2_subtable(
            self.gmap,
            dict.fromkeys(SPACE, 1),
            dict.fromkeys(all_glyphs(END), 1),
            dict.fromkeys(all_glyphs(FIRST), 1),
            {1: [([1], [], [1], [(0, action)])]},
            SPACE,
        )
        self.lookup(wrap_extension_lookup([subtable], IGNORE_MARKS), active=True)

    def classify(self, words):
        # Lexical exceptions run before productive article and suffix patterns.
        patterns = []
        for form, word in sorted(words.items()):
            if len(form) >= 2:
                self.tag(word, form[-1])
        for prefix, kind in PREFIXES:
            start = [FIRST[prefix[0]], *(MIDDLE[c] for c in prefix[1:])]
            for length in range(2, 11):
                if length >= 3:
                    patterns.append(
                        (
                            start + [all_glyphs(MIDDLE)] * (length - 2) + [MIDDLE["ا"]],
                            "ت",
                            self.tag(Word(kind, plural_at=True), "ت"),
                        )
                    )
                endings = [c for c in LETTERS if c not in FIXED_FINALS]
                patterns.append(
                    (start + [all_glyphs(MIDDLE)] * (length - 1), endings, self.tag(Word(kind), endings))
                )
        patterns.append(([], "ة", self.tag(Word("noun"), "ة")))
        passive = self.tag(Word("passive"), LETTERS)
        neutral = self.tag(Word("other"), LETTERS)
        actions = {
            word: self.lookup(make_single_lookup(mapping))
            for word, mapping in self.tags.items()
            if word != neutral
        }

        # A hand-written فُعِلَ has a nominative patient. Inspect the marks
        # before the ordinary classifier starts ignoring them.
        builder = ChainContextSubstBuilder(self.font, None)
        builder.glyphMap = self.gmap
        triliteral = [g + ".DL3" for g in LETTERS.values()]
        four_letters = [g + ".DL4" for g in LETTERS.values()]
        imperfect = [LETTERS[c] + ".DL4" for c in "يت"]
        marked = [g + ".DM" for g in LETTERS.values()]
        damma, kasra, fatha, sukun = (["uni064F"], ["uni0650"], ["uni064E"], ["uni0652"])
        passive_rules = [
            ([triliteral, damma, marked, kasra], all_glyphs(END)),
            ([four_letters, damma, marked, kasra, marked, fatha], END["ت"]),
            ([imperfect, damma, marked, sukun, marked, fatha], all_glyphs(END)),
        ]
        action = SimpleNamespace(lookup_index=actions[passive])
        self.lookup(
            wrap_extension_lookup(
                [
                    builder.buildFormat3Subtable(ChainContextualRule(prefix, [suffix], [], [action]))
                    for prefix, suffix in passive_rules
                ]
            ),
            active=True,
        )

        # Class 1..36 is a non-initial letter, 37..72 is the corresponding initial.
        ends, before, codes = {}, {}, {}
        for i, c in enumerate(LETTERS, 1):
            codes[c] = i
            ends.update(dict.fromkeys(END[c], i))
            before.update(dict.fromkeys(MIDDLE[c], i))
            before.update(dict.fromkeys(FIRST[c], i + 36))
        buckets = defaultdict(list)
        for form, word in sorted(words.items()):
            if len(form) < 2:
                continue
            prior = [codes[c] for c in form[-2:0:-1]] + [codes[form[0]] + 36]
            buckets[codes[form[-1]]].append((prior, [], [], [(0, actions[word])]))
        tables = build_chunked_chain_subtables(self.gmap, ends, before, {}, buckets, max_bytes_est=38000)
        self.lookup(wrap_extension_lookup(tables, IGNORE_MARKS), active=True)

        tables = []
        for prefix, endings, word in patterns:
            action = SimpleNamespace(lookup_index=actions[word])
            rule = ChainContextualRule(prefix, [[g for c in endings for g in END[c]]], [], [action])
            tables.append(builder.buildFormat3Subtable(rule))
        self.lookup(wrap_extension_lookup(tables, IGNORE_MARKS), active=True)
        self.lookup(make_single_lookup(self.tags[neutral]), active=True)

    def tag_neighbours(self, *, previous, category=context_tag):
        # Save the neighbouring classes on the space so that word-specific
        # corrections can use them after the ordinary letter glyphs return.
        kinds = {}
        classes = {}
        for glyph, (word, _) in self.tokens.items():
            kind = category(word.kind)
            if kind:
                classes[glyph] = kinds.setdefault(kind, len(kinds) + 1)
        old = self.joins.copy()
        rules = []
        for kind, code in kinds.items():
            mapping = {}
            for glyph, (space, left, right) in old.items():
                pair = (space, kind, right) if previous else (space, left, kind)
                new = self.glyph(".".join(pair))
                self.joins[new] = pair
                mapping[glyph] = new
            prior, after = ([code], []) if previous else ([], [code])
            rules.append((prior, [], after, [(0, self.lookup(make_single_lookup(mapping)))]))
        table = make_chain_fmt2_subtable(
            self.gmap, dict.fromkeys(old, 1), classes, classes, {1: rules}, list(old)
        )
        self.lookup(wrap_extension_lookup([table], TOKEN_FLAGS), active=True)

    def resolve(self, grammar=RULES):
        # A single forward scan sees the role just assigned to the previous
        # word. Thus the subject of a transitive verb can govern its object.
        classes = dict.fromkeys(self.joins, 1)
        kinds = {}
        for glyph, (word, _) in self.tokens.items():
            classes[glyph] = kinds.setdefault(word.kind, len(kinds) + 2)
        rules = defaultdict(list)
        transitions = defaultdict(dict)
        results = {}
        for rule in grammar:
            current = rule.current.split()
            output = kinds.setdefault(rule.state, len(kinds) + 2)
            mapping = transitions[rule.state, rule.vowel]
            for glyph, (word, original) in self.tokens.items():
                if word.kind not in current or glyph in mapping:
                    continue
                ending = word.ending(rule.vowel) if original.endswith(".E") else ""
                key = (output, original, ending)
                if key not in results:
                    target = self.glyph(f"result.{len(results)}.{rule.state}")
                    results[key] = target
                    classes[target] = output
                    if ending:
                        self.restore[target] = [
                            original.removesuffix(".E") + ".DE",
                            *DIAC_TO_MARK_GLYPHS[ending],
                        ]
                    else:
                        self.restore[target] = [original]
                mapping[glyph] = results[key]

        actions = {key: self.lookup(make_single_lookup(mapping)) for key, mapping in transitions.items()}
        opening = set()
        for rule in grammar:
            for current in rule.current.split():
                for left in rule.left.split():
                    if left == "^" and current not in opening:
                        # The remaining rules for this class only apply at the
                        # start of a phrase. An inter-word space blocks them.
                        opening.add(current)
                        rules[kinds[current]].append(([1], [], [], []))
                    if left not in ("^", "*") and left not in kinds:
                        continue
                    for right in rule.right.split() or [None]:
                        prior = [] if left in ("^", "*") else [1, kinds[left]]
                        for later in getattr(rule, "next_kind", "").split() or [None]:
                            after = [1, kinds[right]] if right else []
                            if later:
                                after.extend([1, kinds[later]])
                            rules[kinds[current]].append(
                                (prior, [], after, [(0, actions[rule.state, rule.vowel])])
                            )
        # Extension lookups still use 16-bit offsets *inside* each class
        # subtable. Keep the ordered alternatives in one forward lookup,
        # limiting its input coverage to unresolved terminals.
        inputs = {g: classes[g] for g in self.tokens}
        tables = build_chunked_chain_subtables(
            self.gmap, inputs, classes, classes, rules, max_bytes_est=32000
        )
        self.lookup(wrap_extension_lookup(tables, TOKEN_FLAGS), active=True)
        self.lookup(make_mult_lookup(self.restore), active=True)

    def apply_words(self, entries, *, categories=False, tagged_ends=None, indices=False):
        """Match a complete word, with optional exact neighbours or classes."""
        if not entries:
            return
        input_classes, context = {}, {}
        spelling = {}
        for i, c in enumerate(LETTERS, 1):
            middle, final, first = i, i + 36, i + 72
            spelling[c] = (first, middle, final)
            for group, code in ((FIRST, first), (MIDDLE, middle), (END, final)):
                context.update(dict.fromkeys(group[c], code))
            context[LETTERS[c] + ".L1"] = context[LETTERS[c] + ".DSE"] = i + 108
            input_classes.update(dict.fromkeys(MIDDLE[c], middle))
            input_classes.update(dict.fromkeys(END[c], final))
            for length in range(2, 10):
                for prefix in ("L", "DL"):
                    input_classes[f"{LETTERS[c]}.{prefix}{length}"] = first + (length - 2) * 36

        def letters(word):
            if len(word) == 1:
                return [spelling[word][0] + 36]
            return [spelling[word[0]][0], *(spelling[c][1] for c in word[1:-1]), spelling[word[-1]][2]]

        if tagged_ends:
            for glyph, original in tagged_ends.items():
                input_classes[glyph] = input_classes[original]

        space = 145
        before, after = context.copy(), context.copy()
        tags = {}
        for glyph, (_, left, right) in self.joins.items():
            if categories:
                before[glyph] = tags.setdefault(":" + left, space + len(tags))
                after[glyph] = tags.setdefault(":" + right, space + len(tags))
            else:
                before[glyph] = after[glyph] = space
        for glyph in SPACE:
            before[glyph] = after[glyph] = space

        def neighbour(value, *, backtrack):
            if not value:
                return []
            if categories:
                return [tags[value]]
            words = value.split()
            if backtrack:
                return [code for token in reversed(words) for code in [space, *reversed(letters(token))]]
            return [code for token in words for code in [space, *letters(token)]]

        buckets = defaultdict(list)
        for word, left, right, changes in entries:
            first, *tail = letters(word)
            first += (min(len(word), 9) - 2) * 36
            actions = changes if indices else [(position, DIAC_CLASSES.index(diac)) for position, diac in changes]
            prior = neighbour(left, backtrack=True)
            following = neighbour(right, backtrack=False)
            buckets[first].append((prior, tail, following, actions))
        if not any(entry[1] for entry in entries):
            before = {}
        if not any(entry[2] for entry in entries):
            after = {}
        tables = build_chunked_chain_subtables(
            self.gmap, input_classes, before, after, buckets, max_bytes_est=36000
        )
        self.lookup(wrap_extension_lookup(tables, IGNORE_MARKS), active=True)

    def index_characters(self, lookup, backtrack):
        """Route a single-letter pass by its nearest mandatory neighbour.

        Each outer match consumes exactly one glyph. Only one bucket can
        match, so a miss in its nested lookup cannot mask another rule.
        Keep full contexts and original order, including across subtable
        boundaries. Sixteen buckets bound the extra lookup headers.
        """
        if lookup.LookupType != 7 or lookup.LookupFlag != IGNORE_MARKS:
            raise ValueError("Unexpected character lookup")
        groups = defaultdict(lambda: defaultdict(list))
        maps = None
        for part in lookup.SubTable:
            sub = part.ExtSubTable
            if part.ExtensionLookupType != 6 or sub.Format != 2:
                raise ValueError("Unexpected character subtable")
            classes = (sub.InputClassDef.classDefs, sub.BacktrackClassDef.classDefs,
                       sub.LookAheadClassDef.classDefs)
            if maps is not None and maps != classes:
                raise ValueError("Inconsistent character classes")
            maps = classes
            covered = set()
            for first, rules in enumerate(sub.ChainSubClassSet):
                if not rules:
                    continue
                covered.add(first)
                for rule in rules.ChainSubClassRule:
                    context = rule.Backtrack if backtrack else rule.LookAhead
                    actions = [(r.SequenceIndex, r.LookupListIndex) for r in rule.SubstLookupRecord]
                    if (rule.Input or not context or not context[0] or len(actions) != 1
                            or actions[0][0] != 0 or actions[0][1] >= self.offset):
                        raise ValueError("Unexpected character rule")
                    groups[1 + context[0] % 16][first].append(
                        (rule.Backtrack, [], rule.LookAhead, actions))
            if set(sub.Coverage.glyphs) != {g for g, c in classes[0].items() if c in covered}:
                raise ValueError("Partial character class coverage")
        if not groups:
            raise ValueError("Empty character lookup")

        dispatch = defaultdict(list)
        for key, rules in sorted(groups.items()):
            inner = build_chunked_chain_subtables(self.gmap, *maps, rules)
            index = self.lookup(wrap_extension_lookup(inner, IGNORE_MARKS))
            for first in rules:
                dispatch[first].append(([key] if backtrack else [], [],
                                        [] if backtrack else [key], [(0, index)]))
        neighbour = {g: 1 + c % 16 for g, c in maps[1 if backtrack else 2].items() if c}
        tables = build_chunked_chain_subtables(self.gmap, maps[0], neighbour if backtrack else {},
                                               {} if backtrack else neighbour, dispatch)
        return wrap_extension_lookup(tables, IGNORE_MARKS)

    def insert(self, lookups, predictions, model):
        sequence = model.get("sequence")
        if sequence:
            from sequence_grammar import agreement_rules, lexical_context, lexical_readings, vocabulary
            from sequence_lookups import (
                apply_sequence,
                preserve_typed_vowels,
                reconcile_pronouns,
                tag_conditionals,
            )

            extra_readings = list(lexical_readings())
            # Pinned v2 passes 5C, 4R, 4L, 3C, 3R, 3L. Only 3R has
            # no backtrack. Leave the small bigram tables unmodified.
            for index in range(45, 51):
                lookups[index] = self.index_characters(lookups[index], backtrack=index != 49)

        if sequence and model.get("sense_version") == 1:
            from sequence_lookups import preserve_sense_vowels
            preserve_sense_vowels(self)
        self.apply_words(model["guards"])
        if sequence and sequence.get("pronouns"):
            protected = preserve_typed_vowels(self)
        # A lexical reading can carry both a doubled consonant and case.
        # Resolve exact contexts before the more general case pass locks it.
        self.apply_words([row for row in contextual_readings() if not (row[1] or row[2]).startswith(":")])
        if sequence:
            self.apply_words([row for row in extra_readings if not (row[1] or row[2]).startswith(":")])
        self.mark_spaces()
        self.classify((vocabulary if sequence else lexicon)(model["governors"]))
        if sequence:
            tag_conditionals(self)
        category = lexical_context if sequence else context_tag
        self.tag_neighbours(previous=True, category=category)
        self.tag_neighbours(previous=False, category=category)
        self.resolve(agreement_rules() if sequence else RULES)
        if sequence:
            self.apply_words([row for row in extra_readings if row[1].startswith(":")], categories=True)
            self.apply_words([row for row in extra_readings if row[2].startswith(":")], categories=True)
        layers = defaultdict(list)
        for entry in model["changes"]:
            _, left, right, _ = entry
            if left or right:
                key = "left" if left else "right"
                if (left or right).startswith(":"):
                    key += "_class"
            else:
                key = "word"
            layers[key].append(entry)
        for key in ("left", "right", "left_class", "right_class", "word"):
            self.apply_words(layers[key], categories=key.endswith("_class"))
        self.lookup(make_single_lookup({g: value[0] for g, value in self.joins.items()}), active=True)
        if sequence:
            apply_sequence(self, sequence)
        self.font.setGlyphOrder(self.order)
        lookups[self.offset : self.offset] = self.lookups
        active = (
            [index for index in predictions if index < self.offset]
            + self.active
            + [index + len(self.lookups) for index in predictions if index >= self.offset]
        )
        if sequence and sequence.get("pronouns"):
            # Immediately before Kitab restores its nominal letters, every
            # word has its full set of marks and still retains its boundaries.
            final = active.pop()
            suffix = CaseCompiler(self.font, final)
            reconcile_pronouns(suffix, sequence["pronouns"], protected)
            self.font.setGlyphOrder(suffix.order)
            lookups[final:final] = suffix.lookups
            active.extend(suffix.active)
            active.append(final + len(suffix.lookups))
        return active


def add_contextual_case(font, lookups, predictions, model):
    # Tashkeel Kitab v2 has three boundary/manual passes, then three verse
    # tiers. All nested prediction actions point back to the initial helpers.
    if predictions[:7] != list(range(33, 40)) or len(lookups) != 55:
        raise ValueError("Expected the v2 Tashkeel Kitab prediction layout")
    compiler = CaseCompiler(font, predictions[6])
    return compiler.insert(lookups, predictions, model)
