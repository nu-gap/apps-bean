#!/usr/bin/env python3
"""Generate temporary Word inputs above the former 64 MiB import cap."""
from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile

output = Path(sys.argv[1])
output.mkdir(parents=True, exist_ok=True)
fixtures = Path(__file__).parent / "Fixtures" / "Word"
size = 65 * 1024 * 1024

with ZipFile(fixtures / "rich.docx") as source:
    parts = {name: source.read(name) for name in source.namelist()}
    # Small on disk, but over the former aggregate decompression cap.
    with ZipFile(output / "expanded.docx", "w", ZIP_DEFLATED) as target:
        for name, data in parts.items():
            target.writestr(name, data)
        target.writestr("word/padding.bin", b"\0" * size)

    # Cross both the input-file cap and the individual XML-part cap. Small
    # comments keep this independent of libxml's per-text-node size limit.
    comment = b"<!--" + b"x" * (1024 * 1024) + b"-->"
    document = parts["word/document.xml"].replace(
        b"<w:body>", b"<w:body>" + comment * 65, 1
    )
    with ZipFile(output / "large-xml.docx", "w", ZIP_STORED) as target:
        for name, data in parts.items():
            target.writestr(name, document if name == "word/document.xml"
                            else data)

# Preserve the binary Word fixture's streams, extending only unused trailing
# storage to exercise the input-file cap without needing an office suite.
with (output / "large.doc").open("wb") as target:
    target.write((fixtures / "rich.doc").read_bytes())
    target.truncate(size)
