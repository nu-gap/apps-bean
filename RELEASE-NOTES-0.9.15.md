# Bean 0.9.15 for GNUstep

Bean 0.9.15 opens Microsoft Word documents and saves DOCX files directly, without LibreOffice. New tools in the **Format** menu let you organize longer documents with numbered headings, a table of contents, editable tables, and page numbers.

## Working with Word files

- Open DOC or DOCX files as untitled, editable copies. The original stays intact. Choose **File → Save As → Word Document (.docx)** to create a Word file. Subsequent saves update that file.
- Import formatted text, links, inline images, page breaks, paper size, and margins. Bean can now open documents larger than 64 MiB when memory permits.
- Edit DOCX tables directly in Bean. Column widths, horizontal cell merges, basic borders, and shading carry over. Rows reflow as you type, and tables remain editable when exported to DOCX.

## Organizing and printing documents

- Apply nine levels of heading styles and number sections and subsections. Insert a table of contents with indented entries, dot leaders, and right-aligned page numbers. After editing, choose **Format → Update Table of Contents** to refresh the entries and page references.
- Insert tables by choosing the number of rows and columns. Save as DOCX, RTFD, or Bean to retain the table structure in Bean.
- Add document-wide headers and footers with left, center, and right text. Choose a starting page number and insert live page numbers and totals such as “Page 2 of 7.” These appear in print and PDF output and remain live fields in DOCX.

## Compatibility

Keep the original Word file if it contains footnotes, comments, tracked changes, or section-specific layouts. Bean does not preserve those features, and page breaks can differ in Word. Legacy DOC files are import-only, and their tables open as tab-separated text. Heading numbers and tables of contents export as editable text and can be refreshed in Bean.

## Building from source

Word support requires libwv, libarchive, and libxml2. On Debian and Ubuntu, install the development packages `libwv-dev`, `libarchive-dev`, and `libxml2-dev` alongside the GNUstep build tools.

[Download Bean 0.9.15 source and SHA-256 checksum](https://github.com/nu-gap/apps-bean/releases/tag/bean-0_9_15)
