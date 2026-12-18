<img src="Resources/icn-beanapp.png" alt="" width="88" align="right">

# Bean for GNUstep

Bean is a graphical rich-text editor and word processor. Use it to write a
letter, edit a Word document, or lay out a report with numbered headings,
tables, illustrations, and a table of contents. Bean reads DOC and DOCX
files and writes DOCX directly, without LibreOffice or an online converter.

[Download source releases](https://github.com/nu-gap/apps-bean/releases) ·
[What's new in 0.9.15](RELEASE-NOTES-0.9.15.md) ·
[Build and install](#build-and-install) ·
[File formats](#file-formats) ·
[Report an issue](https://github.com/nu-gap/apps-bean/issues)

## What you can do

- Write in continuous view or switch to page layout to see margins, page
  breaks, headers, and footers as they will appear in print.
- Format text and paragraphs, set tab stops, insert links and inline images,
  and check word and character counts.
- Organize a long document with nine heading levels, decimal section numbers,
  and a table of contents with indented entries and aligned page numbers.
- Create tables, edit individual cells, and let rows reflow as you type.
- Print or export a PDF with page numbers and a running page count.
- Recover unsaved edits after an interruption, even for an untitled draft.

## Build and install

These instructions cover the GNUstep port on Linux. The repository also
contains the original Cocoa project. The build and tests described here
use [GNUmakefile](GNUmakefile) and [BeanInfo.plist](BeanInfo.plist).

### Get the source

Download and extract a [source archive](https://github.com/nu-gap/apps-bean/releases)
and open its directory, or clone the development branch.

```sh
git clone https://github.com/nu-gap/apps-bean.git
cd apps-bean
```

### Install dependencies

You need GNU Make, an Objective-C compiler compatible with your GNUstep
runtime, GNUstep Make, Base and GUI development files, and a working
graphics backend. Bean also requires `pkg-config`, libwv, libarchive, and
libxml2 for Word documents.

If you already have a GNUstep development environment, install the additional
packages on Debian or Ubuntu with

```sh
sudo apt-get update
sudo apt-get install pkg-config libwv-dev libarchive-dev libxml2-dev
```

For a fresh installation on Ubuntu 24.04, start in a clean shell. This
package list matches the [automated build](.github/workflows/ci.yml) and
includes the tools for the Word regression tests.

```sh
sudo apt-get update
sudo apt-get install --no-install-recommends \
  build-essential clang lld cmake ninja-build git ca-certificates \
  pkg-config robin-map-dev libffi-dev libgnutls28-dev libxml2-dev \
  libxslt1-dev libicu-dev libcurl4-gnutls-dev libcairo2-dev libjpeg-dev \
  libtiff-dev libpng-dev libicns-dev libxt-dev libxmu-dev libxft-dev \
  libxrandr-dev libxfixes-dev libxcursor-dev fonts-liberation \
  libwv-dev libarchive-dev poppler-utils python3 xvfb xauth fonts-dejavu-core
```

Then run the following from the repository root. The
[build script](.github/scripts/build-gnustep.sh)
downloads pinned revisions of libobjc2 and GNUstep Make, Base, GUI, and Back,
then builds them with Clang and the Cairo backend under the chosen prefix.

```sh
export GNUSTEP_PREFIX="$HOME/.local/bean-gnustep"
bash .github/scripts/build-gnustep.sh
. "$GNUSTEP_PREFIX/share/GNUstep/Makefiles/GNUstep.sh"
```

In a new shell, set the same prefix and source `GNUstep.sh` again. You only
need to build the dependencies once.

### Compile, register, and launch

With your GNUstep environment active, run these commands as your regular
user from the source directory.

```sh
make -j2
make install GNUSTEP_INSTALLATION_DOMAIN=USER
make_services
openapp Bean
```

The install step copies `Bean.app` into your GNUstep applications directory.
Run `gnustep-config --variable=GNUSTEP_USER_APPS` to find it.
**Run `make_services` after installation.** This refreshes the list of
applications that handle each file type so GNUstep can recognize an RTFD
folder as a document when you reopen it.

For a quick launch from the build directory, use `openapp ./Bean.app` after
`make`. Launch Bean in a graphical desktop session.

## Working with documents

### Choose a format

For a document you plan to keep editing in Bean, use **Bean** or **RTFD**.
Use **DOCX** when someone else needs to edit it in Word. For a fixed copy
to read or print, export **PDF** and keep the editable source.

### File formats

| Format | Support | What to expect |
| --- | --- | --- |
| Bean (`.bean`) and RTFD | Open and save | Rich text, inline images, page settings, tables, headers, and footers. Keep the entire document folder together when copying it. |
| DOCX | Import and export | Common text and paragraph formatting, links, images, editable tables, page settings, and page fields. |
| Word 97–2003 (`.doc`) | Import only | Table cells become tab-separated text. Legacy headers and footers are omitted. |
| RTF | Open and save | Formatted text and page settings. Choose RTFD for documents with pictures. |
| Plain text (`.txt` or a custom extension) | Open and save | Text in the selected encoding. Formatting, images, and page settings are lost. |
| HTML | Edit source | Bean displays the markup for editing. |
| PDF | Export and print | A copy of the laid-out pages for sharing. |

Bean stores table layout and other additional information inside its native
document packages. Other RTFD readers may display only the text of a table.
The GNUstep build does not support ODT, WordML, or WebArchive.

### Edit a Word document

1. Choose **File → Open** and select a DOC or DOCX file. Bean opens an
   untitled, editable copy and leaves the original in place.
2. Make your changes. Choose **File → Save As** and select **Word Document
   (.docx)** to create a Word file. Use a new name to keep the original.
3. Subsequent saves update the file you chose. Check page breaks and
   formatting in the receiving application before distributing the document.

Keep the original if it contains footnotes, comments, tracked changes,
complex numbering, or section-specific layouts. Bean cannot restore these
features on export. Floating images become inline images. Vertical cell
merges, repeating table headers, and rows taller than a page have limited
support. An unsupported object or missing image can prevent import.
Password-protected documents must first be saved as unencrypted copies.

### Create a structured report

1. Select a paragraph and choose **Format → Paragraph Style → Heading 1**.
   Use **Heading 2** for subsections and **Body Text** to resume normal text.
2. Choose **Format → Paragraph Style → Number Headings** to add labels such
   as 1 and 1.1. Run the command again after rearranging sections.
3. Place the cursor where the contents should go and choose **Format →
   Insert Table of Contents**. After edits, choose **Format → Update Table
   of Contents**. This rebuilds the entries and replaces manual edits to them.
4. Choose **Format → Insert Table**, enter the row and column counts, and
   click in a cell to edit it. Bean inserts the table before the current
   paragraph.
5. Choose **Format → Headers, Footers and Page Numbers**. For “Page 2 of 7,”
   type “Page ”, insert the page number, type “ of ”, and insert the page
   count. You can also set the starting number.

Headers and footers use one plain-text layout throughout the document.
Leave enough space in the top and bottom margins. Page numbers and totals
remain live fields in DOCX. Heading numbers and contents entries export as
editable text. Refresh them in Bean when the document changes.

See the bundled [GNUstep file format and recovery guide](Resources/English.lproj/Bean%20Help/pages/fileformats-gnustep.html)
for more examples and compatibility details.

## Saving and recovery

Bean writes a private recovery copy every 30 seconds while a document has
unsaved changes. After an interruption, launch Bean again. Recovered drafts
open as unsaved documents so you can review them and choose where to save.
The original files remain untouched.

Recovery copies are stored under `Bean/Recovery` in your GNUstep Application
Support directory. A successful save or deliberate close removes the copy.
Edits since the previous snapshot can still be lost. For a named document,
**Get Info** also offers autosave and dated backups alongside the file.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Make cannot find GNUstep | Source the `GNUstep.sh` for your installation. Check that `gnustep-config --variable=GNUSTEP_MAKEFILES` prints a directory. |
| Make reports missing Word libraries | Run `pkg-config --modversion wv-1.0 libarchive libxml-2.0`. Install any missing development packages. |
| Bean cannot open a display | Check that a GNUstep graphics backend is installed and that the shell has access to your desktop display. |
| An RTFD document opens as a folder or fails to reopen | Install Bean in the user domain, run `make_services`, and relaunch Bean. |
| Saving an existing RTFD package fails on Linux | The filesystem must support `renameat2(RENAME_EXCHANGE)` for safe replacement. Use **Save As** with a new name to keep the old package intact. |
| Spelling misses obvious errors | Install a GNUstep spelling service built with Aspell support and a dictionary, then select its language in the spelling panel. The fallback service cannot check words. |

## Development and testing

- [Sources](Sources/) contains the application’s Objective-C implementations,
  headers, and prefix header.
- [Resources](Resources/) contains artwork, defaults, the Cocoa property list,
  and the localized interface and help files in `English.lproj`.
- [Tests](Tests/) contains regression tests and document fixtures.
- [Scripts](Scripts/) contains release tools and their tests.

Run the following from the repository root. The release tests use Python 3,
Git, Bash, and `sha256sum` in temporary repositories. They simulate GitHub
operations locally.

```sh
python3 Scripts/Tests/test_release.py
```

For the Word regression tests, build and register Bean first. The scripts
use Clang, Python 3, Xvfb, `xauth`, and Poppler utilities. Run them as a
regular user so the file permission checks are meaningful.

```sh
Tests/run-word-import.sh
Tests/run-word-export.sh
```

These tests exercise document opening, editing, saving, and reopening.
They also inspect exported DOCX packages and rendered PDFs. They do not
run Microsoft Word. The [test guide](Tests/README.md) covers additional
checks for document layout, the Info sheet, recovery, and spelling. It
also documents an unresolved paragraph-formatting regression and an
intermittent crash in the broader reliability tests.

When [reporting a problem](https://github.com/nu-gap/apps-bean/issues),
include the Bean version, operating system, GNUstep versions, steps to
reproduce, and expected and actual results. For document-specific issues,
a small example with private material removed is helpful.

See [Releasing Bean](RELEASE.md) for the source archive, checksum, and
GitHub draft workflow.

## Credits and license

James Hoover created Bean for macOS. Gregory John Casamento ported Bean to
GNUstep and developed the Word extensions. Riccardo Mottola also contributed
to the GNUstep port. The [import history](NU-GAP-IMPORT.md) records the
project's origins in the GNUstep Application Project (GAP).

Bean is free software distributed under the [GNU General Public License,
version 2](Resources/English.lproj/Bean%20Help/pages/GNU-GPL.html) or any later version.
See the individual source files for copyright and license notices.
