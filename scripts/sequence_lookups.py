"""Compile the learned word sequences while preserving prior and explicit marks."""

from collections import defaultdict

from build_font import (
    DIAC_CLASSES,
    DIAC_TO_MARK_GLYPHS,
    build_chunked_chain_subtables,
    make_chain_fmt2_subtable,
    make_mult_lookup,
    make_single_lookup,
    wrap_extension_lookup,
)
from case_grammar import Word
from case_lookups import END, MIDDLE, TOKEN_FLAGS
from sequence_grammar import CONDITIONAL_PATTERN, CONDITIONAL_TAGS


def tag_conditionals(compiler):
    """Reclassify both مَنْ and its verb before the neighbours are recorded."""
    classes = dict.fromkeys(compiler.joins, 1)
    groups = []
    for number, kinds in enumerate(CONDITIONAL_PATTERN, 2):
        group = {g: end for g, (word, end) in compiler.tokens.items() if word.kind in kinds}
        groups.append(group)
        classes.update(dict.fromkeys(group, number))
    actions = []
    for i, kind in enumerate(CONDITIONAL_TAGS):
        terminals = set(groups[i].values())
        compiler.tag(kind, [c for c, pair in END.items() if terminals.intersection(pair)])
        mapping = {g: compiler.tags[kind][end] for g, end in groups[i].items()}
        actions.append((2 * i, compiler.lookup(make_single_lookup(mapping))))
    # Input: particle, separator, verb. Look ahead for object and result.
    table = make_chain_fmt2_subtable(
        compiler.gmap, classes, {}, classes, {2: [([], [1, 3], [1, 4, 1, 5], actions)]}, list(groups[0])
    )
    compiler.lookup(wrap_extension_lookup([table], TOKEN_FLAGS), active=True)


def apply_sequence(compiler, sequence):
    """Give undecided letters a second pass through the surrounding word classes."""
    labels = sequence["labels"]
    coarse = sequence["coarse"]
    phrases = sequence.get("phrases", [])
    compiler.apply_words([entry for entry in phrases if entry[1]])
    compiler.apply_words([entry for entry in phrases if entry[2]])
    compiler.mark_spaces()
    # A terminal has a locked (.DE) and an unlocked (.E) form. Changing
    # its vowel retains its context identity and locks out weaker rules.
    groups = defaultdict(set)
    for spelling, label in labels.items():
        groups[spelling[-1]].add(label)
    replacements = defaultdict(dict)
    original = {}
    classes = {}
    locked = {}
    compiler.tokens = {}
    for char, ends in END.items():
        for label in sorted(groups[char] | {0}):
            pair = []
            for end in ends:
                glyph = compiler.glyph(f"seq.{label}.{end}")
                pair.append(glyph)
                replacements[label][end] = glyph
                compiler.tokens[glyph] = (Word(f"s{coarse[label]}"), end)
                original[glyph] = end
                classes[glyph] = label + 2
            if char not in "اىآ":
                locked[pair[0]] = pair[1]

    actions = {k: compiler.lookup(make_single_lookup(mapping)) for k, mapping in replacements.items() if k}
    entries = [(word, "", "", [(len(word) - 1, actions[label])]) for word, label in sorted(labels.items())]
    compiler.apply_words(entries, indices=True)
    compiler.lookup(make_single_lookup(replacements[0]), active=True)
    compiler.tag_neighbours(previous=True)
    compiler.tag_neighbours(previous=False)
    # Dedicate one helper per requested vowel. Native Kitab helpers still
    # handle internal positions, including the manual-vowel guard.
    endings = {mark for _, _, _, mark in sequence["roles"]}
    for word, _, _, changes in sequence["readings"]:
        endings.update(mark for p, mark in changes if p == len(word) - 1)
    vowels = {}
    for mark in sorted(endings):
        marks = DIAC_TO_MARK_GLYPHS[mark]
        mapping = {g: [final, *marks] for g, final in locked.items()}
        vowels[mark] = compiler.lookup(make_mult_lookup(mapping))

    layers = defaultdict(list)
    for word, left, right, updates in sequence["readings"]:
        subs = [(p, vowels[d] if p == len(word) - 1 else DIAC_CLASSES.index(d)) for p, d in updates]
        before = f":s{left}" if left else ""
        after = f":s{right}" if right else ""
        layers[bool(left), bool(right)].append((word, before, after, subs))
    for layer in ((True, True), (True, False), (False, True), (False, False)):
        compiler.apply_words(layers[layer], categories=True, tagged_ends=original, indices=True)

    # Ignore the non-terminal bases and marks so that lookup distances
    # count whole words. Every edge must contain a real inter-word space.
    # Index on the tagged space, which carries both adjacent classes. This
    # keeps a common noun from scanning every possible governing context.
    inputs = classes.copy()
    pair_codes = {}
    for glyph, (_, left, right) in compiler.joins.items():
        if left and right:
            inputs[glyph] = pair_codes.setdefault((left, right), len(coarse) + 2 + len(pair_codes))
    classes.update(dict.fromkeys(compiler.joins, 1))
    buckets = defaultdict(list)
    for history, current, future, mark in sequence["roles"]:
        before = [value for label in reversed(history) for value in (1, label + 2)]
        after = [value for label in future for value in (1, label + 2)]
        pair = (f"s{coarse[history[-1]]}", f"s{coarse[current]}")
        if pair in pair_codes:
            buckets[pair_codes[pair]].append((before[1:], [current + 2], after, [(1, vowels[mark])]))
    if buckets:
        tables = build_chunked_chain_subtables(
            compiler.gmap, inputs, classes, classes, buckets, max_bytes_est=16500
        )
        compiler.lookup(wrap_extension_lookup(tables, TOKEN_FLAGS), active=True)
    original.update({glyph: origin for glyph, (origin, _, _) in compiler.joins.items()})
    compiler.lookup(make_single_lookup(original), active=True)


def preserve_sense_vowels(compiler):
    """Constrain a neighbouring unmarked letter using a supplied stem vowel.

    Outer rules use full word boundaries. Only the inner rule observes marks.
    If multiple senses permit a different neighbour, do not infer it here.
    Already marked targets cannot match the native vowel helpers.
    """
    from build_font import parse_word

    families = [
        ("الْعَلَم", "الْعِلْم"),
        ("بِالْعَلَم", "بِالْعِلْم"),
        ("الدَّيْن", "الدِّين"),
        ("الشَّعْر", "الشِّعْر"),
        ("الْمَلِك", "الْمُلْك", "الْمَلَك", "الْمِلْك"),
    ]
    entries = []
    for family in families:
        forms = [parse_word(template) for template in family]
        word = forms[0][0]
        if {text for text, _ in forms} != {word}:
            raise ValueError("Sense alternatives do not have the same spelling")
        actions = []
        for target, anchor in ((len(word) - 2, len(word) - 3), (len(word) - 3, len(word) - 2)):
            implied = defaultdict(set)
            for _, marks in forms:
                cue = marks[anchor].replace("ّ", "")
                if cue:
                    implied[cue].add(marks[target])
            if len(implied) < 2:
                continue
            base = MIDDLE[word[target]][0]
            neighbour = dict.fromkeys(MIDDLE[word[anchor]], 1)
            neighbour["uni0651"] = 2
            rules = []
            for code, (cue, vowels) in enumerate(sorted(implied.items()), 3):
                if len(vowels) != 1:
                    continue
                neighbour[DIAC_TO_MARK_GLYPHS[cue][0]] = code
                action = [(0, DIAC_CLASSES.index(next(iter(vowels))))]
                # Some shapers reorder shadda before the short vowel.
                for marks in ([code], [2, code], [code, 2]):
                    if anchor < target:
                        rules.append(([*reversed(marks), 1], [], [], action))
                    else:
                        rules.append(([], [], [1, *marks], action))
            if rules:
                table = make_chain_fmt2_subtable(compiler.gmap, {base: 1}, neighbour, neighbour,
                                                  {1: rules}, [base])
                actions.append((target, compiler.lookup(wrap_extension_lookup([table]))))
        if actions:
            entries.append((word, "", "", actions))
    compiler.apply_words(entries, indices=True)


def preserve_typed_vowels(compiler):
    """Keep typed and already reserved vowels outside the final harmony pass."""
    protected = {g: compiler.glyph("manual." + g, gdef_class=3) for g in ("uni064F", "uni0650")}
    action = compiler.lookup(make_single_lookup(protected))
    adjacent = dict.fromkeys(END["ه"], 1)
    adjacent["uni0651"] = 2
    patterns = []
    for edge in ([1], [2, 1]):
        patterns.append((edge, [], [], [(0, action)]))
        patterns.append(([], [], edge, [(0, action)]))
    table = make_chain_fmt2_subtable(
        compiler.gmap, dict.fromkeys(protected, 1), adjacent, adjacent, {1: patterns}, list(protected)
    )
    compiler.lookup(wrap_extension_lookup([table]), active=True)
    return protected


def reconcile_pronouns(compiler, pronouns, protected):
    """Apply vowel harmony to recognized singular possessive and object suffixes."""
    final = END["ه"][1]
    targets = {
        mark: compiler.glyph("pronoun." + name)
        for mark, name in [("ُ", "damma"), ("َ", "fatha"), ("", "default")]
    }
    tags = {vowel: compiler.lookup(make_single_lookup({final: g})) for vowel, g in targets.items()}
    entries = [
        (word, "", "", [(len(word) - 1, tags.get(vowel, tags[""]))])
        for word, vowel in sorted(pronouns.items())
    ]
    compiler.apply_words(entries, indices=True)
    damma, kasra, fatha = "uni064F", "uni0650", "uni064E"
    # When the ending confidently indicates ـهُ, the penultimate vowel
    # is often the erroneous one. Keep its shadda in place.
    replace_i = compiler.lookup(make_single_lookup({kasra: damma}))
    replace_a = compiler.lookup(make_single_lookup({kasra: fatha}))
    stem = make_chain_fmt2_subtable(
        compiler.gmap,
        {kasra: 1},
        {},
        {targets["ُ"]: 1, targets["َ"]: 2, damma: 3},
        {1: [([], [], [1, 3], [(0, replace_i)]), ([], [], [2, 3], [(0, replace_a)])]},
        [kasra],
    )
    compiler.lookup(wrap_extension_lookup([stem]), active=True)
    # An unvowelled ya or kasra requires ـهِ. Other vowels and consonants
    # with sukun require ـهُ. Only automatic marks can match these inputs.
    back = {
        **dict.fromkeys(targets.values(), 1),
        kasra: 2,
        protected[kasra]: 2,
        "uni0652": 3,
        damma: 4,
        protected[damma]: 4,
        fatha: 4,
    }
    back.update(dict.fromkeys(MIDDLE["ي"], 2))
    for char in "او":
        back.update(dict.fromkeys(MIDDLE[char], 4))
    to_kasra = compiler.lookup(make_single_lookup({damma: kasra}))
    suffix = make_chain_fmt2_subtable(
        compiler.gmap,
        {damma: 1, kasra: 2},
        back,
        {},
        {
            1: [([1, 2], [], [], [(0, to_kasra)]), ([1, 3, 2], [], [], [(0, to_kasra)])],
            2: [
                ([1, 3, 2], [], [], []),
                ([1, 3], [], [], [(0, replace_i)]),
                ([1, 4], [], [], [(0, replace_i)]),
            ],
        },
        [damma, kasra],
    )
    compiler.lookup(wrap_extension_lookup([suffix]), active=True)
    restore = dict.fromkeys(targets.values(), final)
    restore.update({alias: mark for mark, alias in protected.items()})
    compiler.lookup(make_single_lookup(restore), active=True)
