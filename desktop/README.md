# Offline font workshop · ورشة الخطوط

Open **Tashkeel Workshop** from the unpacked application folder. A local file, permission to use it and a writable local destination are enough. No installation of Python, browser, account, terminal or network is required on the end-user computer. Read the in-app Help and [installation card](INSTALL.txt). For fonts that cannot be modified, open **Unicode text**, edit suggestions and copy them. If preview rights permit, preview that text in a usable face. If Arabic glyphs or positioning are missing, the text editor explicitly uses a system fallback.

افتح تطبيق ورشة الخطوط من المجلد بعد فك الضغط. اختر ملفًا محليًا، وراجع ترخيصه وحدد الوجه والوزن والاسم الجديد، ثم صدّر الحزمة إلى قرص محلي. لا يلزم اتصال أو حساب أو سطر أوامر. إذا تعذّر تعديل الخط فاستخدم تبويب نص يونيكود لمراجعة الحركات ونسخها. راجع [بطاقة التثبيت](INSTALL.txt).

## Build on each target OS

Use a clean CPython 3.12 environment, from the repository root. Prepare the pinned wheels on the builder first. The dependencies are FontTools for outline/layout processing, Brotli for WOFF2, uharfbuzz for independent shaping, Qt for native RTL text and local dialogs, and PyInstaller for windowed packaging. Keep the side-by-side Qt libraries replaceable. Review applicable Qt/PySide and third-party redistribution terms and supply the required licence texts, corresponding sources or offers and notices with the release. The recipe copies package metadata and project notices. It does not authorize distribution, sign or notarize.

```sh
uv run --no-project --python 3.12 --with-requirements desktop/requirements.txt python desktop/workshop_app.py
uv run --no-project --python 3.12 --with-requirements desktop/requirements.txt \
  pyinstaller --clean --distpath build/desktop --workpath build/packaging desktop/workshop.spec
```

Distribute the entire `build/desktop/Tashkeel Workshop.app` on macOS or the entire `build/desktop/Tashkeel Workshop` folder on Windows and Linux. Keep symlinks and executable permissions intact. For Linux include a desktop launcher targeting the executable in its final location. Verify packaging and code signatures on each platform before distribution. Exercise first launch offline on a fresh machine without Python, in both languages, including cancellation, blocked inputs and a verified export. See [FONT, OFF and LAYOUT](../docs/qa/offline/README.md).

The default bundle carries only the pinned Kitab prediction face, mapping base, verification cases and notices. To package a separately approved contextual or sequence model, set `WORKSHOP_MODEL` to its JSON file and `WORKSHOP_MODEL_SHA256` to its reviewed digest before building. The builder rejects a digest mismatch. Conversion checks that model against the bundled grammar and requires its extra regression cases. The independent Unicode suggestions and pre-conversion preview always use the original Kitab engine. They do not claim contextual accuracy. The release signature must authenticate the entire bundle. Local SHA-256 checks detect asset drift and are not digital signatures.

## Compiler and recovery

The existing `scripts/port_font.py` and `scripts/check_font_port.py` flags remain. Both require the pinned FontTools, Brotli and uharfbuzz packages because the compiler now verifies before writing. Invoking the compiler affirms the user's permission to modify, name and export the selected formats. Pass matching `--face 0`, `--instance 1`, repeated `--axis wght=700` overrides or `--format desktop|web|both` to the two commands. Face and named-instance indices start at zero. Unspecified axes freeze at defaults or the selected instance. The checker accepts `--font` as an alias for `--ttf`, including OTF. For a web-only check give the WOFF2 path. Retain the existing `--sequence`, `--contextual` and numbered `--verses` acceptance runs.

Inputs are bounded to 64 MiB on disk, 128 MiB of table data, 32 collection faces and 256 tables per face. The GUI runs jobs in separate processes with deadlines. CPU and file-size limits apply on Unix and an address-space limit on Linux. This is not an OS access sandbox. Use locally resident files. Standard Apple and Windows placeholder flags are rejected. Third-party sync providers may not expose those flags. No automatic font installation occurs.

The GUI publishes one verified ZIP by a no-clobber hard link on a local filesystem, adding a numeric suffix on collisions. Cancellation and failed writes discard private staging. The CLI retains flat outputs and writes a JSON completion manifest last. An ordinary error rolls back files linked by the current run. After abrupt power loss, treat any set without a matching manifest as incomplete. Preserve it, retry in a fresh directory and compare digests before deciding what to remove. A hard kill or power loss can leave a private staging directory. Never bulk-delete matching names.

Run focused tests without Qt or packaging tools.

```sh
uv run --no-project --python 3.12 --with 'fonttools[woff]==4.69.1' --with uharfbuzz==0.57.0 python -B scripts/test_workshop.py
```

## Offline package check

On the build host, run the packaged executable with `--check-bundle`. This path supplies the bundled OFL base in a temporary folder, starts separate workers for inspection, a marked text sample and a desktop export, then verifies the package and its checks. A nonzero exit is a failed check. Use a process-level outbound network deny rule to verify this path in isolation. The normal application requires no command-line arguments. This check does not replace the picker, real external font, CFF, variable or web export checks.

To qualify additional local containers with a temporary derivative of the bundled face, enter the pinned training environment and run `python -B scripts/qualify_formats.py --compile input.otc cff.otf`. A real right-cleared family and on-device visual inspection are also required. Keep non-public fonts and all measured outputs local.

A stopped worker, corrupt message or closed reply channel reports an interruption. A complete verification result already sent before the worker exited is still read. An explicit file validation error remains a file error. These cases are independent of the conversion deadline and a user cancellation. After an interruption keep the original file and retry with the same settings. A normal retry creates a new archive without replacing another export.
