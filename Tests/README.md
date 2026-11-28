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

This test opens and closes the real Info sheet repeatedly and checks character,
paragraph, and hard-return counts for empty text, ordinary text, and leading,
trailing, and consecutive blank paragraphs. A five-second watchdog catches
an unresponsive action. The original 64-bit range truncation bug triggers it.
The test uses an isolated display and a temporary copy of the app bundle.

Run from the repository root:

```sh
make
info_test_dir=$(mktemp -d)
cp -R Bean.app "$info_test_dir/"
clang $(gnustep-config --objc-flags) -I. Tests/InfoSheet.m \
  $(find obj/Bean.obj -name '*.o' ! -name main.m.o) \
  -o "$info_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs)
xvfb-run -a "$info_test_dir/Bean.app/Bean"
```
