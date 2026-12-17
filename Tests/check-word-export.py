#!/usr/bin/env python3
"""Validate exported OOXML independently of Bean's importer."""
import posixpath
import sys
import struct
from pathlib import Path
from zipfile import ZipFile
import xml.etree.ElementTree as ET

ROOT = Path(sys.argv[1])
W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
P = 'http://schemas.openxmlformats.org/package/2006/relationships'
CT = 'http://schemas.openxmlformats.org/package/2006/content-types'
NS = {'w': W, 'r': R,
      'a': 'http://schemas.openxmlformats.org/drawingml/2006/main',
      'wp': 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing'}


def validate(path):
    data = path.read_bytes()
    # Generic ZIP readers tolerate trailing junk; Office packages must end at
    # the EOCD record (including its declared comment), without block padding.
    end = data.rfind(b'PK\x05\x06')
    assert end >= 0 and end + 22 <= len(data), 'ZIP end record exists'
    comment_size = struct.unpack_from('<H', data, end + 20)[0]
    assert end + 22 + comment_size == len(data), (
        'No bytes after the ZIP end record', path)
    with ZipFile(path) as archive:
        assert archive.testzip() is None, 'ZIP CRC validation'
        names = archive.namelist()
        assert len(set(names)) == len(names), 'No duplicate package members'
        assert '[Content_Types].xml' in names and '_rels/.rels' in names
        xml = {n: ET.fromstring(archive.read(n)) for n in names
               if n.endswith(('.xml', '.rels'))}
        types = xml['[Content_Types].xml']
        defaults = {e.get('Extension'): e.get('ContentType')
                    for e in types.findall(f'{{{CT}}}Default')}
        overrides = {e.get('PartName'): e.get('ContentType')
                     for e in types.findall(f'{{{CT}}}Override')}
        assert overrides['/word/document.xml'].endswith('document.main+xml')
        for name in names:
            if name != '[Content_Types].xml':
                assert '/' + name in overrides or name.rsplit('.', 1)[-1] in defaults
        for name, tree in xml.items():
            if not name.endswith('.rels'):
                continue
            source = posixpath.dirname(posixpath.dirname(name))
            identifiers = set()
            for rel in tree.findall(f'{{{P}}}Relationship'):
                assert rel.get('Id') not in identifiers
                identifiers.add(rel.get('Id'))
                if rel.get('TargetMode') != 'External':
                    target = posixpath.normpath(posixpath.join(source, rel.get('Target')))
                    assert target in names, ('Relationship target exists', target)
        body = xml['word/document.xml'].find('w:body', NS)
        assert body is not None and body[-1].tag == f'{{{W}}}sectPr'
        assert len(body.findall('w:sectPr', NS)) == 1
        for child in body:
            assert child.tag in {f'{{{W}}}{n}' for n in ('p', 'tbl', 'sectPr')}
        relationships = {e.get('Id'): e for e in
                         xml['word/_rels/document.xml.rels']}
        for blip in body.findall('.//a:blip', NS):
            rel = relationships[blip.get(f'{{{R}}}embed')]
            assert rel.get('Type') == R + '/image'
            assert archive.read('word/' + rel.get('Target'))
        ids = [e.get('id') for e in body.findall('.//wp:docPr', NS)]
        assert len(ids) == len(set(ids)), 'Drawing IDs must be unique'
        for extent in body.findall('.//wp:extent', NS):
            assert int(extent.get('cx')) > 0 and int(extent.get('cy')) > 0
        for cell in body.findall('.//w:tc', NS):
            assert cell[-1].tag == f'{{{W}}}p', 'A table cell must end in a paragraph'
        for table in body.findall('.//w:tbl', NS):
            grid = table.findall('w:tblGrid/w:gridCol', NS)
            assert grid and all(int(col.get(f'{{{W}}}w')) > 0 for col in grid)
            for row in table.findall('w:tr', NS):
                span = 0
                for cell in row.findall('w:tc', NS):
                    merge = cell.find('w:tcPr/w:gridSpan', NS)
                    span += int(merge.get(f'{{{W}}}val')) if merge is not None else 1
                assert span == len(grid), 'Every row covers the table grid'
        return xml, body


for package in ROOT.glob('*.docx'):
    validate(package)
xml, body = validate(ROOT / 'rich.docx.docx')
assert len(body.findall('w:tbl', NS)) == 1
assert len(body.findall('.//w:tc', NS)) == 2
assert len(body.findall('.//w:drawing', NS)) == 1
extent = body.find('.//wp:extent', NS)
assert extent.get('cx') == extent.get('cy') == '254000'
with ZipFile(ROOT / 'rich.docx.docx') as output, ZipFile(
        'Tests/Fixtures/Word/rich.docx') as source:
    assert output.read('word/media/image1.png') == source.read('word/media/pixel.png')
core = xml['docProps/core.xml']
assert core.find('{http://purl.org/dc/elements/1.1/}title').text == 'Bean & Word <export> café'
assert core.find('{http://purl.org/dc/elements/1.1/}creator').text == 'Author "quoted"'
_, layout = validate(ROOT / 'layout.docx.docx')
assert layout.find('.//w:gridSpan', NS).get(f'{{{W}}}val') == '2'
assert layout.find('.//w:shd', NS).get(f'{{{W}}}fill') == '00FFFF'
assert len(layout.findall('.//w:br[@w:type="page"]', NS)) == 2
_, headings = validate(ROOT / 'headings.docx.docx')
assert any(t.get(f'{{{W}}}val') == 'right' and t.get(f'{{{W}}}leader') == 'dot'
           for t in headings.findall('.//w:pPr/w:tabs/w:tab', NS))
text = ''.join(t.text or '' for t in headings.findall('.//w:t', NS))
assert 'Chapter 1: First section' in text and '1.1.2 Second detail' in text
print('PASS: DOCX ZIP, XML, relationships, images, editable tables, TOC, and metadata')

# Optional independent consumer. This is a test dependency, never an app dependency.
try:
    from docx import Document
except ImportError:
    print('python-docx is not installed; independent consumer check not run')
else:
    for package in ROOT.glob('*.docx'):
        Document(package)
    rich = Document(ROOT / 'rich.docx.docx')
    assert len(rich.tables) == 1 and len(rich.inline_shapes) == 1
    assert [cell.text for cell in rich.tables[0].rows[0].cells] == ['Cell one', 'Cell two']
    assert abs(rich.sections[0].left_margin.pt - 60) < .1
    layout = Document(ROOT / 'layout.docx.docx')
    assert len(layout.tables[0].rows) == 2
    assert layout.tables[0].rows[1].cells[0].text == 'Merged editable cell'
    print('PASS: python-docx independently opens every exported document')
