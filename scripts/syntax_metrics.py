"""Evaluate the subset of UD relations with an explicit Arabic reading.

A dependency head is not necessarily an Arabic governor. Only the constructions
below have a target, and no partial match receives joint credit. These metrics
do not assess explanations or infer a scholar's opinion.
"""
from collections import Counter
import re


def metrics(confusion):
    support, predicted, correct = Counter(), Counter(), Counter()
    for (truth, guess), n in confusion.items():
        support[truth] += n
        predicted[guess] += n
        if truth == guess:
            correct[truth] += n
    if not support:
        raise ValueError("No scored labels")
    per_class = {}
    for label in sorted(support):
        n, offered, hits = support[label], predicted[label], correct[label]
        per_class[label] = dict(support=n, predicted=offered, correct=hits,
                                precision=hits/offered if offered else None, recall=hits/n,
                                f1=2*hits/(n+offered))
    return dict(macro_f1=sum(row["f1"] for row in per_class.values())/len(per_class),
                per_class=per_class)


def relation_report(source, rows, outputs):
    """Map whole, independently tagged tokens with an overt unambiguous head."""
    from measure_padt import ARABIC, NOMINAL, fields
    from structure_data import surface

    counts, totals, matrix = Counter(), Counter(), Counter()
    nouns = {"NOUN", "ADJ", "PROPN", "NUM"}
    roles = {"فاعل": "subject", "نائب فاعل": "deputy", "نعت": "adjective",
             "مضاف إليه": "construct", "اسم مجرور": "preposition", "معطوف": "coordinate"}
    blocks = (block for block in re.split(r"\n\s*\n", source.strip())
              if any(line and not line.startswith("#") for line in block.splitlines()))
    for block, (text, _), row in zip(blocks, rows, outputs, strict=True):
        words, positions = surface(block)
        if " ".join(form for form, _ in words) != text:
            raise ValueError("Mismatched tokenization")
        offsets = []
        offset = 0
        for token, _ in words:
            offsets.append(offset)
            offset += len(token.encode("utf-16-le"))//2 + 1
        actual = {word["offset"]: word for word in row}
        if len(actual) != len(row):
            raise ValueError("Duplicate occurrence in attachment report")

        def single(index):
            if index is None or not 0 <= index < len(words):
                return None
            form, parts = words[index]
            return parts[0] if len(parts) == 1 and ARABIC.fullmatch(form) else None

        for i in range(len(words)):
            child = single(i)
            if child is None or child[3] not in nouns:
                continue
            case = fields(child[5]).get("Case")
            if case not in NOMINAL:
                continue
            totals["simple_nominals_with_case"] += 1
            head_id = positions.get(int(child[6])) if child[6].isdigit() else None
            parent = single(head_id)
            previous = single(i-1)
            relation = child[7]
            label = None
            # In Arabic, the preposition itself assigns genitive. In UD the
            # preposition is a child of the noun, not its dependency parent.
            if (previous and previous[3] == "ADP" and previous[7] == "case"
                    and previous[6] == child[0] and case == "Gen"
                    and previous[1] in {"في", "من", "على", "عن", "إلى", "منذ", "حتى"}):
                head_id, label = i-1, "preposition"
            elif parent and head_id < i:
                features = fields(parent[5])
                if parent[3] == "VERB":
                    if relation == "nsubj" and case == "Nom" and features.get("Voice") == "Act":
                        label = "subject"
                    elif relation in {"nsubj", "nsubj:pass"} and case == "Nom" and features.get("Voice") == "Pass":
                        label = "deputy"
                    elif relation in {"obj", "iobj"} and case == "Acc":
                        label = "object"
                elif parent[3] in nouns:
                    if relation == "nmod" and case == "Gen" and head_id == i-1 and features.get("Definite") == "Cons":
                        label = "construct"
                    elif relation == "amod" and child[3] == "ADJ" and case == features.get("Case"):
                        label = "adjective"
                    elif relation == "conj" and case == features.get("Case") and previous and previous[3] == "CCONJ":
                        label = "coordinate"
            if not label:
                totals["outside_mapping"] += 1
                continue
            expected = NOMINAL[case]
            item = actual.get(offsets[i])
            if not item or item["length"] != len(child[1]):
                raise ValueError("Missing or shifted attachment target")
            if type(item.get("governor")) is not int:
                raise ValueError("Missing governor diagnostic")
            predicted = "object" if item["role"].startswith("مفعول به") else roles.get(item["role"], "other")
            if item["conflict"]:
                predicted = "conflict"
            elif not item["pos"].startswith(("اسم", "عدد", "صفة")):
                predicted = "unresolved"
            matrix[label, predicted] += 1
            counts["total"] += 1
            match = predicted == label
            aligned = item["governor"] == offsets[head_id]
            state = item["state"] == expected
            joint = match and aligned and state
            counts["role_correct"] += match
            counts["role_and_head_correct"] += match and aligned
            counts["joint_correct"] += joint
            if not item["uncertain"] and predicted not in {"unresolved", "conflict", "other"}:
                counts["unflagged"] += 1
                counts["unflagged_joint_correct"] += joint
    if not counts["total"] or totals["simple_nominals_with_case"] != counts["total"] + totals["outside_mapping"]:
        raise ValueError("Empty or inconsistent attachment coverage")
    return dict(counts=counts, coverage=totals, metrics=metrics(matrix),
                confusion={f"{a} → {b}": n for (a,b), n in sorted(matrix.items())})
