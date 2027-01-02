"""Local diagnostic resource arguments and auditable input identities."""
from hashlib import sha256
from pathlib import Path


def model_arguments(parser):
    for key in ("sentence", "selection", "syntax"):
        parser.add_argument("--" + key, type=Path, help=f"Optional local {key} weights to evaluate")


def probe_arguments(sentence=None, selection=None, syntax=None):
    if selection and not sentence:
        raise ValueError("Selection requires the matching sentence predictor")
    params, identities = [], {}
    for name, path in (("sentence", sentence), ("selection", selection), ("syntax", syntax)):
        digest = sha256(path.read_bytes()).hexdigest() if path else None
        identities[name + "_sha256"] = digest
        if path:
            if name == "syntax":
                params.append("--syntax")
            params.extend([path, digest])
    return params, identities
