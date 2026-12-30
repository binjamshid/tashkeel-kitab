"""Exercise the packaged worker and local authorization path without any user input."""
import json
import multiprocessing
from pathlib import Path
import tempfile

from port_font import KITAB_SHA, ROOT
from workshop_jobs import run_job


def check():
    ctx = multiprocessing.get_context("spawn")

    def run(**request):
        reader, writer = ctx.Pipe(duplex=False)
        process = ctx.Process(target=run_job, args=(writer, request), daemon=True)
        process.start()
        writer.close()
        try:
            if not reader.poll(1800):
                raise TimeoutError("workshop worker timed out")
            reply = json.loads(reader.recv_bytes(8 << 20))
            if "error" in reply:
                raise RuntimeError(f"Workshop check failed: {reply['error']}")
            return reply["result"]
        finally:
            reader.close()
            process.join(10)
            if process.is_alive():
                process.kill()
                process.join()
            process.close()

    with tempfile.TemporaryDirectory() as temp:
        source = Path(temp) / "input.woff2"
        source.write_bytes((ROOT / "base/Kitab-Regular.woff2").read_bytes())
        prepared = run(action="inspect", path=str(source))
        if prepared["sha256"] != KITAB_SHA or prepared["faces"][0]["issues"]:
            raise ValueError("Unexpected base face")
        if not run(action="text", text="كُتِبَ الدرس").startswith("كُتِبَ "):
            raise ValueError("Lost supplied marks")
        result = run(action="export", path=str(source), face=0, axes={}, stage=temp,
                     formats=["desktop"], family="Local Sample", sha256=KITAB_SHA,
                     modify=True, embed=False)
        if not result["checks"] or not all(v["predictions"] and v["native"] for v in result["checks"].values()):
            raise ValueError("No output checks")
    return 0
