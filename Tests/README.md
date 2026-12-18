# Page button resize regression

Run from the repository root. The test uses AppKit views and an archived
scroll view, matching the application's nib initialization path. It checks
both sibling orders, repeated width and height changes, horizontal scroller
and ruler changes, and preservation of the buttons' vertical positions.

GNUstep (requires a GUI backend and Xvfb):

```sh
clang $(gnustep-config --objc-flags) -ISources \
  Tests/PageButtonResize.m Sources/JHScrollView.m \
  -o /tmp/bean-page-button-test $(gnustep-config --gui-libs)
xvfb-run -a /tmp/bean-page-button-test
```

macOS (run in a graphical login session):

```sh
clang -fno-objc-arc -ISources Tests/PageButtonResize.m Sources/JHScrollView.m \
  -framework Cocoa -o /tmp/bean-page-button-test
/tmp/bean-page-button-test
```

# Info sheet freeze regression (GNUstep)

This test invokes the Get Info toolbar action and closes its sheet repeatedly.
It verifies that Close leaves no visible sheet or active modal session, and
checks character, paragraph, and hard-return counts for empty text, ordinary
text, and leading, trailing, and consecutive blank paragraphs. A five-second watchdog catches
an unresponsive action. The original 64-bit range truncation bug triggers it.
The test uses an isolated display and a temporary copy of the app bundle.
It requires X11 development headers, Xvfb, and Window Maker. It checks native
X window visibility because AppKit can report a panel visible without mapping
it. The Get Info nib must use a normal titled, closable panel (style 3):
Cocoa's nonactivating flag (128) collides with GNUstep's miniwindow flag.

Run from the repository root:

```sh
make
info_test_dir=$(mktemp -d)
cp -R Bean.app "$info_test_dir/"
clang $(gnustep-config --objc-flags) -ISources Tests/InfoSheet.m \
  $(find obj/Bean.obj/Sources -name '*.o' ! -name main.m.o) \
  -o "$info_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs) $(pkg-config --libs wv-1.0 libarchive libxml-2.0) -lX11
xvfb-run -a sh -c '
  wmaker --no-dock --no-clip --no-autolaunch --dont-restore --static &
  wm_pid=$!
  trap "kill $wm_pid" EXIT
  sleep 1
  "$1" -UseWindowMakerIcons YES
' sh "$info_test_dir/Bean.app/Bean"
```

# Document layout round trip (GNUstep)

`DocumentRoundTrip.m` writes an RTFD fixture with asymmetric margins, opens it
in Bean, and saves/reopens it three times. It checks page settings, zoom/view
mode, window and text-view geometry, glyph ranges, and layout bounds on each
page. An optional path tests an existing document without modifying it; all
saved copies go into a temporary directory.

This requires the corrected GNUstep RTFConverter: preserve bottom margins and
view attributes and line/paragraph spacing, and encode nonpositive tail
indents relative to the right margin. Its library regression is
`libs-gui/Tests/gui/NSAttributedString/rtfLayoutRoundTrip.m`.

```sh
make
roundtrip_dir=$(mktemp -d)
cp -R Bean.app "$roundtrip_dir/"
clang $(gnustep-config --objc-flags) -ISources Tests/DocumentRoundTrip.m \
  $(find obj/Bean.obj/Sources -name '*.o' ! -name main.m.o) \
  -o "$roundtrip_dir/Bean.app/Bean" $(gnustep-config --gui-libs) \
  $(pkg-config --libs wv-1.0 libarchive libxml-2.0)
xvfb-run -a "$roundtrip_dir/Bean.app/Bean"
```

# Reliability suite (GNUstep on Linux)

Run `Tests/run-reliability.sh`. It requires clang, the GNUstep development
libraries and GUI backend, Xvfb, Python 3, and Poppler (`pdfinfo`,
`pdftoppm`, `pdftotext`). Test documents and recovery copies are isolated
from the user's documents. The PDF inspection fixture is written to
`/tmp/bean-reliability-output.pdf`.

Coverage includes:

- Typing, formatting, clipboard, date insertion, find/replace, and undo/redo.
- Explicit loss warnings preserve the editor contents and clipboard.
- RTF/RTFD repeated saves with Unicode, mixed fonts, paragraph spacing,
  tabs, multiple pages, and an inline image; comparison against the source.
- Text round trips for every advertised writable format and dated backups.
- Unwritable originals, missing parents, unsupported formats, and partial
  package failures, checking that original bytes and dirty state survive.
- Untitled-draft recovery after forcibly killing a separate process;
  live snapshots are locked, reopened recovery is unsaved, and intentional
  close removes the recovery copy.
- Bullet-list creation, persistence and undo; PDF page ranges, image output,
  margins, text coverage and suppression of editor background colors.

Spell checking is a separate integration check:

```sh
Tests/run-reliability.sh --spelling -NSLanguages '(AmericanEnglish)'
```

This check intentionally fails if a real dictionary service is unavailable.
The service must be built with Aspell development headers and linked to
Aspell, with the requested dictionary installed. GNUstep's fallback
GSspell service registers AmericanEnglish but cannot detect misspellings.
The machine used for this change has that stub service; the spelling check
fails even though the app-level suite and original regressions pass.

The writer stages and flushes each file before replacing the destination.
Existing RTFD packages require Linux `renameat2(RENAME_EXCHANGE)` support.
If the filesystem lacks it, the save fails explicitly and leaves the old
package intact. These tests do not simulate disk power loss or exercise a
physical printer. PDF output exercises the shared page-printing view.

## Validation findings

The app-level suite passes, including the PDF visual and content checks.
The Info sheet and page-button resize regressions pass. The layout round-trip
regression had one intermittent segmentation fault during the final run;
20 subsequent ordinary runs, eight debugger runs, and an AddressSanitizer
run passed. An earlier reliability-suite run also terminated with a
segmentation fault before this final implementation. No root cause has
been established, so the intermittent crash remains an open reliability
issue; successful reruns do not establish that it is fixed.

## Word import (GNUstep)

Install the development packages `libwv-dev`, `libarchive-dev`, and
`libxml2-dev`, then run `Tests/run-word-import.sh`. The application links
these libraries directly. Neither building Bean nor running the tests requires
LibreOffice, an external conversion executable, or network access.

The tests cover DOC and DOCX Unicode text (including supplementary characters),
formatting, links, bullets, table text, images, margins, uppercase/mixed-case
extensions, filenames with spaces and Unicode, editor initialization, edits,
and RTFD save/reopen with source-byte preservation. Invalid/truncated files,
malformed XML, external entities, missing images, empty documents, and RTF
with a DOC extension are also exercised. The test process empties its `PATH`
before importing to guard against accidental reliance on conversion tools.

The runner also uses Python 3 to generate temporary fixtures above the former
64 MiB limit: a compressed DOCX with over 64 MiB of expanded contents, a DOCX
whose document XML and file size both exceed 64 MiB, and a binary DOC with
over 64 MiB of storage. Each must preserve its text, formatting, links,
images, and margins on import. Large fixtures are removed after the test.

Permission-denied and missing DOC/DOCX files must report filesystem errors,
distinct from a genuinely empty file. Run the suite as a normal user so the
permission checks are meaningful. An optional DOCX path also tests opening
that document in the editor without modifying its contents:

```sh
Tests/run-word-import.sh /path/to/document.docx
```

The window-lifecycle regression first opens a blank document, then opens the
DOCX through the document controller, drains the opening autorelease pool,
and processes window events before closing it. It also checks the keywords
token field remains usable. For ten repeated open/close cycles of one file:

```sh
Tests/run-word-import.sh /path/to/document.docx --open-only
```

The document nib archives its keywords control directly as `NSTokenField`
with an `NSTokenFieldCell`. Its former `NSClassSwapper` entry triggered a
double release in GNUstep's cell-replacement delegate during nib loading,
causing intermittent crashes even before document text was read. Direct
archiving preserves the control's type and connections without that swap.

`Fixtures/Word/rich.doc` was independently exported from `rich.docx` using
LibreOffice 25.2's Word 97 writer solely to produce a binary test input. It is
checked in; LibreOffice is **not** used by the importer or test runner.
`make-word-fixtures.py` regenerates the DOCX/RTF/invalid fixtures with Python's
standard library. See the application's GNUstep file-format help for fidelity
limits. macOS uses AppKit's Word importers and was not tested on this host.

The Word suite passes. The broader reliability suite currently fails its
existing paragraph-fidelity check; the same check fails in an isolated build
of the unchanged baseline. A baseline full-suite run also reproduced the
previously documented intermittent segmentation fault. These are not fixed by
Word import support.

DOCX layout regressions check explicit page breaks, aligned editable cells,
wrapping, horizontal merges, mouse placement in a multiline cell, row reflow
after editing, and native save/reopen of table metadata. Window tests render
PDFs to `/tmp/bean-word-{rich,layout,home}.pdf` (the home output is generated
only when a long optional input is provided). The visual check uses Poppler
to verify that the image and table shading actually render. All table layout
code lives in Bean; no GNUstep library changes are required.

The headings fixture covers numbering inherited through heading styles,
multilevel labels and restarts, explicit suppression, start overrides, Roman
and alphabetic markers, and inherited or cleared TOC tabs. Layout checks
verify right-aligned page numbers, hierarchical indents, double spacing,
and retention after a native save/reopen. PDF checks verify visible section
labels and dot leaders. The imported TOC retains Word's saved field results
until the user chooses Update Table of Contents.

## DOCX export (GNUstep)

Run `Tests/run-word-export.sh [optional-document.docx]` to test direct DOCX
export and GUI Save As, subsequent Save, and reopening. Tests check text,
formatting, images and their dimensions, editable tables, page settings,
Unicode run boundaries, and safe failure without overwriting a destination.
External converters are unavailable during the test. The optional document
is read only; exports are written into a temporary directory.

The editor test applies heading styles, inserts and refreshes contents across
a page break with custom numbering, exercises undo and redo, and drives the
table dialog. It checks edits in two cells, DOCX and RTFD round trips, heading
numbering, typing after a heading, and right tabs with dot leaders.

The Python checker validates ZIP integrity, XML, content types, relationships,
table grids, drawing references, metadata, and TOC formatting. If python-docx
is installed in the test Python environment, it also independently opens
every exported package. This is an optional test dependency, not an
application dependency. Microsoft Word and macOS were not tested.

DOCX packaging checks also require the ZIP end record and its declared
comment to reach the end of the file. The custom libarchive output callback
previously added block padding (8,211 zero bytes in the reported Test.docx),
which generic ZIP readers accepted. The exporter now disables that padding.
The new check rejects the reported package and accepts a copy with only the
padding removed. Fresh fixture exports also passed Microsoft's Open XML SDK
3.5.1 validator; SDK validation does not replace opening in Microsoft Word.

Header/footer regressions exercise the real editing panel and field insertion
buttons, undo, DOCX and native save/reopen, and PDF output before and after
adding a page. Poppler verifies that page numbers and total-page counts update
on each printed page. The independently constructed `page-fields.docx` fixture
uses PAGE instructions split across runs and stale cached field results.
Export checks require live PAGE/NUMPAGES fields and settings requesting Word
to update them. Header/footer layout is document-wide and plain text.
