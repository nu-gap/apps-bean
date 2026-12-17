#!/usr/bin/env python3
"""Check actual image and table pixels in the Word import PDF output."""
import subprocess
import tempfile
from pathlib import Path


def raster(pdf, page):
    with tempfile.TemporaryDirectory() as directory:
        prefix = str(Path(directory) / 'page')
        subprocess.run(['pdftoppm', '-f', str(page), '-l', str(page),
                        '-singlefile', '-r', '72', pdf, prefix], check=True)
        ppm = Path(prefix + '.ppm').read_bytes()
        magic, width, height, maximum, data = ppm.split(None, 4)
        assert magic == b'P6' and maximum == b'255'
        return int(width), int(height), data


width, height, data = raster('/tmp/bean-word-rich.pdf', 1)
red_rows = 0
for y in range(height):
    run = best = 0
    for x in range(width):
        r, g, b = data[(y * width + x) * 3: (y * width + x) * 3 + 3]
        run = run + 1 if r > 220 and g < 30 and b < 30 else 0
        best = max(best, run)
    red_rows += best >= 18
assert red_rows >= 18, 'Embedded image must render at its display size'
width, height, data = raster('/tmp/bean-word-layout.pdf', 2)
cyan = sum(data[i] < 30 and data[i + 1] > 220 and data[i + 2] > 220
           for i in range(0, len(data), 3))
assert cyan > 1000, 'The editable table cell must render its cyan shading'
print('PASS: embedded image and editable table shading render in PDF')

# These dots are drawn by Bean, so PDF extraction checks the rendering path.
import re
import unicodedata

toc = subprocess.check_output(
    ['pdftotext', '-f', '1', '-l', '1', '-layout',
     '/tmp/bean-word-headings.pdf', '-'], text=True)
for title, page in [('First entry', '1'), ('Second entry', '123'),
                    ('Nested entry', '12')]:
    assert re.search(re.escape(title) + r' +\.{3,} +' + page + r'\s', toc), (
        'TOC entry, leaders, and page number must render on one line', title)
headings = subprocess.check_output(
    ['pdftotext', '-f', '2', '-l', '2', '-layout',
     '/tmp/bean-word-headings.pdf', '-'], text=True)
headings = unicodedata.normalize('NFKC', headings)
for title in ['Chapter 1: First section', '1.1.2 Second detail',
              'Chapter 2: Second section', '2.1 Nested again']:
    assert title in headings, ('Numbered heading must render', title)
print('PASS: TOC dot leaders and numbered headings render in PDF')
