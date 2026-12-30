"""Windowed entry point for the local desktop workshop."""
import multiprocessing
import sys
from pathlib import Path

if __name__ == "__main__":
    multiprocessing.freeze_support()
    if not getattr(sys, "frozen", False):
        sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
    if sys.argv[1:] == ["--check-bundle"]:
        from bundle_check import check
        raise SystemExit(check())

    from workshop_ui import main

    raise SystemExit(main())
