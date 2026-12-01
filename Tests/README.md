# Page button resize regression

Run from the repository root. The test uses AppKit views and an archived
scroll view, matching the application's nib initialization path. It checks
both sibling orders, repeated width and height changes, horizontal scroller
and ruler changes, and preservation of the buttons' vertical positions.

GNUstep (requires a GUI backend and Xvfb):

```sh
clang $(gnustep-config --objc-flags) -I. \
  Tests/PageButtonResize.m JHScrollView.m \
  -o /tmp/bean-page-button-test $(gnustep-config --gui-libs)
xvfb-run -a /tmp/bean-page-button-test
```

macOS (run in a graphical login session):

```sh
clang -fno-objc-arc -I. Tests/PageButtonResize.m JHScrollView.m \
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
clang $(gnustep-config --objc-flags) -I. Tests/InfoSheet.m \
  $(find obj/Bean.obj -name '*.o' ! -name main.m.o) \
  -o "$info_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs) -lX11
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
clang $(gnustep-config --objc-flags) -I. Tests/DocumentRoundTrip.m \
  $(find obj/Bean.obj -name '*.o' ! -name main.m.o) \
  -o "$roundtrip_dir/Bean.app/Bean" $(gnustep-config --gui-libs)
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
