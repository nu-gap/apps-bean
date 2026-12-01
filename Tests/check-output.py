"""Check the multipage PDF produced by Reliability.m (requires Poppler)."""
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

pdf = "/tmp/bean-reliability-output.pdf"
info = subprocess.check_output(["pdfinfo", pdf], text=True)
pages = int(next(line.split(":")[1] for line in info.splitlines()
                 if line.startswith("Pages:")))
assert pages > 1, "Expected multiple printed pages"
with tempfile.TemporaryDirectory() as directory:
    prefix = str(Path(directory) / "page")
    subprocess.run(["pdftoppm", "-f", "1", "-l", "1", "-r", "72",
                    "-singlefile", pdf, prefix], check=True)
    image = Path(prefix + ".ppm").read_bytes()
    magic, size, maximum, pixels = image.split(b"\n", 3)
    assert magic == b"P6" and maximum == b"255"
    white = sum(min(pixels[i:i + 3]) > 240
                for i in range(0, len(pixels), 3))
    assert white / (len(pixels) / 3) > .85, "Editor background leaked to PDF"
    bbox = subprocess.check_output(["pdftotext", "-bbox", pdf, "-"])
    root = ET.fromstring(bbox)
    ns = {"x": "http://www.w3.org/1999/xhtml"}
    first = root.find(".//x:page", ns)
    words = first.findall("x:word", ns)
    assert words, "First printed page is empty"
    assert min(float(w.attrib["xMin"]) for w in words) > 25, "Left margin"
    assert min(float(w.attrib["yMin"]) for w in words) > 25, "Top margin"
    text = subprocess.check_output(["pdftotext", pdf, "-"], text=True)
    assert "119." in text, "Final paragraph missing from printed output"
print(f"PDF content, margins and background checks passed ({pages} pages)")
