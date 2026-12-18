#import <Cocoa/Cocoa.h>
#import "BeanWordImport.h"
#import "BeanTableLayout.h"
#import "JHLayoutManager.h"
#import <GNUstepGUI/GSDisplayServer.h>
#import "MyDocument.h"
#import "JHDocumentController.h"
#include <unistd.h>
#include <sys/stat.h>

static void FailException(NSException *e) { NSLog(@"Unexpected exception: %@", e); abort(); }
static void Check(BOOL ok, NSString *message)
{
  if (!ok) { NSLog(@"FAIL: %@", message); abort(); }
}
static NSData *Fixture(NSString *name)
{
  return [NSData dataWithContentsOfFile:[@"Tests/Fixtures/Word" stringByAppendingPathComponent:name]];
}
static void CheckRich(NSAttributedString *text, NSDictionary *settings, BOOL docx)
{
  NSString *s = [text string];

  Check([s rangeOfString:@"Word import heading"].location != NSNotFound, @"heading text");
  Check([s rangeOfString:@"café Ελληνικά 日本語 😀"].location != NSNotFound, @"Unicode including surrogate pair");
  Check([s rangeOfString:@"Final paragraph"].location != NSNotFound, @"last paragraph");
  Check([s rangeOfString:@"Cell one"].location != NSNotFound && [s rangeOfString:@"Cell two"].location != NSNotFound, @"table text");
  Check([s rangeOfString:@"tabbed"].location != NSNotFound && [s rangeOfString:@"line two"].location != NSNotFound, @"tabs and line breaks");
  NSRange formatted = [s rangeOfString:@"Formatted"];
  Check(formatted.location != NSNotFound, @"formatted text exists");
  NSDictionary *attrs = [text attributesAtIndex:formatted.location effectiveRange:NULL];
  NSFontTraitMask traits = [[NSFontManager sharedFontManager] traitsOfFont:[attrs objectForKey:NSFontAttributeName]];
  Check((traits & NSBoldFontMask) && (traits & NSItalicFontMask), @"bold and italic");
  Check([[attrs objectForKey:NSUnderlineStyleAttributeName] intValue] != 0, @"underline");
  NSColor *color = [[attrs objectForKey:NSForegroundColorAttributeName] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  Check([color redComponent] > .9 && [color greenComponent] < .1, @"red text");
  Check([text containsAttachments], @"inline image");
  Check(fabs([[settings objectForKey:NSLeftMarginDocumentAttribute] doubleValue]-60)<.1, @"left margin");
  Check(fabs([[settings objectForKey:NSBottomMarginDocumentAttribute] doubleValue]-65)<.1, @"bottom margin");
  Check([text attribute:NSLinkAttributeName atIndex:[s rangeOfString:@"Example link"].location effectiveRange:NULL] != nil, @"hyperlink target");
      Check([s rangeOfString:@"•\tList item"].location != NSNotFound, @"bullet marker");
  if (docx)
    {
      NSParagraphStyle *p = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
      Check([p alignment] == NSCenterTextAlignment, @"inherited paragraph style");
      Check(fabs([[text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] pointSize]-18)<.1, @"inherited heading size");
    }
}
static void CheckLargeDocuments(NSString *directory)
{
  NSArray *names = [NSArray arrayWithObjects:@"expanded.docx",
    @"large-xml.docx", @"large.doc", nil];
  NSEnumerator *enumerator = [names objectEnumerator];
  NSString *name;

  while ((name = [enumerator nextObject]))
    {
      CREATE_AUTORELEASE_POOL(pool);
      NSString *path = [directory stringByAppendingPathComponent:name];
      NSData *data = [NSData dataWithContentsOfFile:path];
      BOOL docx = [[name pathExtension] isEqual:@"docx"];
      NSError *error = nil;
      NSDictionary *attrs = nil;
      NSAttributedString *text;

      Check(data != nil, @"large fixture exists");
      if (![name isEqual:@"expanded.docx"])
        Check([data length] > 64 * 1024 * 1024,
          @"fixture exceeds the former input cap");
      text = BeanImportWord(data, docx, &attrs, &error);
      Check(text != nil, [NSString stringWithFormat:
        @"large document %@ imports: %@", name, error]);
      CheckRich(text, attrs, docx);
      NSLog(@"PASS: %@ exceeds the former 64 MiB cap", name);
      RELEASE(pool);
    }
}

static void CheckReadErrors(NSString *directory)
{
  NSArray *extensions = [NSArray arrayWithObjects:@"doc", @"docx", nil];
  NSEnumerator *enumerator = [extensions objectEnumerator];
  NSString *extension;
  NSError *error = nil;

  Check(geteuid() != 0, @"permission tests must run as a normal user");
  while ((extension = [enumerator nextObject]))
    {
      NSString *path = [directory stringByAppendingPathComponent:
        [@"unreadable" stringByAppendingPathExtension:extension]];
      NSString *type = [extension isEqual:@"docx"]
        ? @"Word Document (.docx)" : @"Word 97 (.doc)";
      NSURL *url = [NSURL fileURLWithPath:path];
      NSError *expected = nil;
      MyDocument *document;

      Check([Fixture([@"rich" stringByAppendingPathExtension:extension])
        writeToFile:path atomically:YES], @"write permission fixture");
      Check(chmod([path fileSystemRepresentation], 0000) == 0,
        @"make fixture unreadable");
      Check([NSData dataWithContentsOfURL:url options:0 error:&expected]
        == nil && expected != nil, @"fixture read fails with an error");
      document = [[MyDocument alloc] initWithContentsOfURL:url
        ofType:type error:&error];
      Check(document == nil && [error code] == [expected code]
        && [[error domain] isEqual:[expected domain]],
        @"document preserves the filesystem read error");
      Check(chmod([path fileSystemRepresentation], 0600) == 0,
        @"restore fixture permissions");
      Check([[NSFileManager defaultManager] removeItemAtPath:path error:NULL],
        @"remove permission fixture");
      error = nil;
      document = [[MyDocument alloc] initWithContentsOfURL:url
        ofType:type error:&error];
      Check(document == nil && error != nil
        && ![[error domain] isEqual:@"BeanWordImport"],
        @"missing file reports a filesystem error");
    }
  error = nil;
  Check(BeanImportWord(nil, YES, NULL, &error) == nil && error != nil,
    @"missing data fails");
  Check(![[error localizedDescription] isEqual:@"The Word document is empty."],
    @"missing data is not reported as empty");
  error = nil;
  Check(BeanImportWord([NSData data], YES, NULL, &error) == nil
    && [[error localizedDescription] isEqual:@"The Word document is empty."],
    @"zero-byte file is still reported as empty");
}

static void CheckExistingDocument(NSString *path)
{
  NSData *before = [NSData dataWithContentsOfFile:path];
  NSError *error = nil;
  NSAttributedString *expected = BeanImportWord(before, YES, NULL, &error);
  MyDocument *document;

  Check(expected != nil && [expected length] > 0,
    [NSString stringWithFormat:@"existing DOCX imports: %@", error]);
  Check([[JHDocumentController sharedInstance]
    openUntitledDocumentAndDisplay:YES error:&error] != nil,
    @"initial untitled window opens");
  CREATE_AUTORELEASE_POOL(openPool);
  document = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:[NSURL fileURLWithPath:path]
    display:YES error:&error]);
  Check(document != nil, @"existing DOCX opens as a document");
  RELEASE(openPool);
  {
    NSControl *keywords = [document valueForKey:@"propsKeywords"];

    Check([keywords isKindOfClass:NSClassFromString(@"NSTokenField")]
      && [[keywords cell]
        isKindOfClass:NSClassFromString(@"NSTokenFieldCell")],
      @"keywords field and cell retain their token-field types");
    [keywords setStringValue:@"import regression"];
    Check([[keywords stringValue] isEqual:@"import regression"],
      @"keywords field remains usable after opening");
  }
  {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];

    while ([deadline timeIntervalSinceNow] > 0)
      {
        CREATE_AUTORELEASE_POOL(eventPool);
        NSEvent *event = [NSApp nextEventMatchingMask:NSAnyEventMask
          untilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]
          inMode:NSDefaultRunLoopMode dequeue:YES];

        if (event != nil)
          [NSApp sendEvent:event];
        [NSApp updateWindows];
        RELEASE(eventPool);
      }
  }
  Check([[[document textStorage] string] isEqual:[expected string]],
    @"existing DOCX text reaches the editor");
  Check([document hasMultiplePages], @"Word opens in paginated mode");
  JHLayoutManager *layout = [document layoutManager];
  [layout glyphRangeForTextContainer:[[layout textContainers] lastObject]];
  NSEnumerator *pageContainers = [[layout textContainers] objectEnumerator];
  NSTextContainer *pageContainer;
  while ((pageContainer = [pageContainers nextObject]))
    {
      NSColor *paper = [[[pageContainer textView] backgroundColor]
        colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      Check([paper redComponent] > .99 && [paper greenComponent] > .99
        && [paper blueComponent] > .99,
        @"every page has a white editing background under the active theme");
    }
  NSView *pages = [[document valueForKey:@"theScrollView"] documentView];
  NSRange pageRange;
  Check([pages knowsPageRange:&pageRange], @"Word exposes printable pages");
  if ([[path lastPathComponent] isEqual:@"layout.docx"])
    Check(pageRange.length == 3, @"all three explicit pages remain visible");
  if ([expected length] > 20000)
    Check(pageRange.length > 1, @"long Word document has separate pages");
  NSMutableData *pdf = [NSMutableData data];
  NSPrintOperation *op = [NSPrintOperation PDFOperationWithView:pages
    insideRect:[pages bounds] toData:pdf printInfo:[document printInfo]];
  [op setShowsPrintPanel:NO];
  [op setShowsProgressPanel:NO];
  Check([op runOperation], @"Word document renders to PDF");
  NSString *pdfPath = [[path lastPathComponent] isEqual:@"headings.docx"]
    ? @"/tmp/bean-word-headings.pdf"
    : [[path lastPathComponent] isEqual:@"layout.docx"]
    ? @"/tmp/bean-word-layout.pdf" : ([expected length] > 20000
      ? @"/tmp/bean-word-home.pdf" : @"/tmp/bean-word-rich.pdf");
  [pdf writeToFile:pdfPath atomically:YES];
  NSLog(@"Rendered %lu pages", (unsigned long)pageRange.length);
  Check([[NSData dataWithContentsOfFile:path] isEqual:before],
    @"existing DOCX bytes are unchanged");
  [document setDocEdited:NO];
  [document updateChangeCount:NSChangeCleared];
  [document close];
  RELEASE(document);
  NSLog(@"PASS: existing DOCX opens with %lu characters",
    (unsigned long)[expected length]);
}

static NSRect RectForText(NSLayoutManager *layout, NSString *needle)
{
  NSRange chars = [[[layout textStorage] string] rangeOfString:needle];
  Check(chars.location != NSNotFound, @"layout test text exists");
  NSRange glyphs = [layout glyphRangeForCharacterRange:chars
    actualCharacterRange:NULL];
  return [layout lineFragmentRectForGlyphAtIndex:glyphs.location
    effectiveRange:NULL];
}

static void CheckTableLayout(void)
{
  NSAttributedString *imported = BeanImportWord(Fixture(@"layout.docx"), YES,
    NULL, NULL);
  Check(imported != nil, @"layout fixture imports");
  NSTextStorage *storage = AUTORELEASE([[NSTextStorage alloc]
    initWithAttributedString:imported]);
  JHLayoutManager *layout = AUTORELEASE([[JHLayoutManager alloc] init]);
  [storage addLayoutManager:layout];
  NSUInteger i;
  for (i = 0; i < 5; i++)
    {
      NSTextContainer *container = AUTORELEASE([[NSTextContainer alloc]
        initWithContainerSize:NSMakeSize(468, 648)]);
      [layout addTextContainer:container];
    }
  [layout glyphRangeForTextContainer:[[layout textContainers] lastObject]];
  NSArray *names = [NSArray arrayWithObjects:@"Before page break",
    @"After page break", @"Third page", nil];
  for (i = 0; i < [names count]; i++)
    {
      NSRange chars = [[storage string] rangeOfString:[names objectAtIndex:i]];
      NSUInteger glyph = [layout glyphRangeForCharacterRange:chars
        actualCharacterRange:NULL].location;
      Check([layout textContainerForGlyphAtIndex:glyph effectiveRange:NULL]
        == [[layout textContainers] objectAtIndex:i],
        @"explicit Word page break advances to the next page");
    }
  NSRect left = RectForText(layout, @"Left first line");
  NSRect right = RectForText(layout, @"Right first line");
  Check(fabs(left.origin.y - right.origin.y) < .1,
    @"table columns start on the same row");
  Check(right.origin.x >= NSMaxX(left), @"table columns do not overlap");
  NSRect second = RectForText(layout, @"Right second line");
  Check(second.origin.y > right.origin.y, @"line break inside editable cell");
  NSPoint click = NSMakePoint(second.origin.x + 2, second.origin.y + 2);
  NSUInteger hit = [layout glyphIndexForPoint:click
    inTextContainer:[[layout textContainers] objectAtIndex:1]
    fractionOfDistanceThroughGlyph:NULL];
  NSUInteger character = [layout characterIndexForGlyphAtIndex:hit];
  Check(NSLocationInRange(character,
    [[storage string] rangeOfString:@"Right second line"]),
    @"mouse placement reaches the second line of the second cell");
  NSRect merged = RectForText(layout, @"Merged editable cell");
  Check(merged.size.width > left.size.width + right.size.width,
    @"horizontal merge spans both columns");
  NSRange edit = [[storage string] rangeOfString:@"Left first line"];
  NSDictionary *cell = [storage attributesAtIndex:edit.location
    effectiveRange:NULL];
  [storage replaceCharactersInRange:NSMakeRange(edit.location, 0)
    withAttributedString:AUTORELEASE([[NSAttributedString alloc]
      initWithString:@"Inserted text that wraps across several lines "
      attributes:cell])];
  [layout glyphRangeForTextContainer:[[layout textContainers] lastObject]];
  NSRect moved = RectForText(layout, @"Merged editable cell");
  Check(moved.origin.y > merged.origin.y,
    @"editing a cell reflows the following row");
  Check(fabs(RectForText(layout, @"Right first line").origin.x
    - right.origin.x) < .1, @"editing preserves the neighboring column");
  NSFileWrapper *wrapper = [storage RTFDFileWrapperFromRange:
    NSMakeRange(0, [storage length]) documentAttributes:nil];
  BeanWriteTables(storage, wrapper);
  NSAttributedString *rtfd = AUTORELEASE([[NSAttributedString alloc]
    initWithRTFDFileWrapper:wrapper documentAttributes:NULL]);
  NSAttributedString *restored = BeanReadTables(rtfd, wrapper);
  NSRange range = [[restored string] rangeOfString:@"Right first line"];
  Check([[restored attribute:BeanTableCellsAttribute atIndex:range.location
    effectiveRange:NULL] isEqual:[storage attribute:BeanTableCellsAttribute
    atIndex:[[storage string] rangeOfString:@"Right first line"].location
    effectiveRange:NULL]], @"native save restores editable table metadata");
  NSLog(@"PASS: pagination, table geometry, cell editing, and table persistence");
}

static void CheckTOCPositions(NSAttributedString *text)
{
  NSTextStorage *storage = AUTORELEASE([[NSTextStorage alloc]
    initWithAttributedString:text]);
  JHLayoutManager *layout = AUTORELEASE([[JHLayoutManager alloc] init]);
  [storage addLayoutManager:layout];
  NSTextContainer *container = AUTORELEASE([[NSTextContainer alloc]
    initWithContainerSize:NSMakeSize(468, 10000)]);
  [container setLineFragmentPadding:0];
  [layout addTextContainer:container];
  [layout glyphRangeForTextContainer:container];
  NSArray *entries = [NSArray arrayWithObjects:@"First entry\t1",
    @"Second entry\t123", @"Nested entry\t12", nil];
  NSEnumerator *enumerator = [entries objectEnumerator];
  NSString *entry;
  CGFloat lastY = -1;
  while ((entry = [enumerator nextObject]))
    {
      NSRange range = [[storage string] rangeOfString:entry];
      NSUInteger end = NSMaxRange(range) - 1;
      NSUInteger first = [layout glyphRangeForCharacterRange:
        NSMakeRange(range.location, 1) actualCharacterRange:NULL].location;
      NSUInteger last = [layout glyphRangeForCharacterRange:NSMakeRange(end, 1)
        actualCharacterRange:NULL].location;
      NSRange line;
      NSRect rect = [layout lineFragmentRectForGlyphAtIndex:first
        effectiveRange:&line];
      Check(NSLocationInRange(last, line), @"TOC page stays on the title line");
      NSPoint point = [layout locationForGlyphAtIndex:last];
      NSFont *font = [storage attribute:NSFontAttributeName atIndex:end
        effectiveRange:NULL];
      CGFloat edge = rect.origin.x + point.x + [font widthOfString:
        [[storage string] substringWithRange:NSMakeRange(end, 1)]];
      Check(fabs(edge - 468) < .5, @"TOC page numbers share the right margin");
      if (lastY >= 0)
        Check(fabs(rect.origin.y - lastY
          - 2 * [font defaultLineHeightForFont]) < .1,
          @"TOC preserves inherited double line spacing");
      lastY = rect.origin.y;
      NSParagraphStyle *p = [text attribute:NSParagraphStyleAttributeName
        atIndex:range.location effectiveRange:NULL];
      NSTextTab *lastTab = [[p tabStops] lastObject];
      Check([[[lastTab options] objectForKey:BeanTabLeaderOption] isEqual:@"dot"],
        @"TOC dot leader is retained");
      Check(fabs([p firstLineHeadIndent]
        - ([entry hasPrefix:@"Nested"] ? 24 : 12)) < .1,
        @"TOC level inherits the first-line indent relative to its left indent");
    }
}

static void CheckNumberedHeadings(void)
{
  NSAttributedString *text = BeanImportWord(Fixture(@"headings.docx"), YES,
    NULL, NULL);
  Check(text != nil, @"numbered headings fixture imports");
  NSArray *expected = [NSArray arrayWithObjects:@"Chapter 1: First section\n",
    @"1.1 Nested section\n", @"1.1.1 Detail\n", @"1.1.2 Second detail\n",
    @"1.2 Another subsection\n", @"1.2.1 Reset detail\n",
    @"Chapter 2: Second section\n", @"2.1 Nested again\n",
    @"\nUnnumbered heading\n", @"Chapter 4: Restarted section\n",
    @"IV) Roman item\n", @"AA. Alphabetic item\n", nil];
  NSEnumerator *enumerator = [expected objectEnumerator];
  NSString *value;
  while ((value = [enumerator nextObject]))
    Check([[text string] rangeOfString:value].location != NSNotFound,
      [NSString stringWithFormat:@"inherited numbering and restarts: %@", value]);
  NSRange cleared = [[text string] rangeOfString:@"Cleared tab"];
  NSParagraphStyle *p = [text attribute:NSParagraphStyleAttributeName
    atIndex:cleared.location effectiveRange:NULL];
  Check([[p tabStops] count] == 1
    && [[[p tabStops] objectAtIndex:0] tabStopType] == NSLeftTabStopType
    && fabs([[[p tabStops] objectAtIndex:0] location] - 36) < .1,
    @"direct tab clearing overrides inherited TOC tabs");
  CheckTOCPositions(text);
  NSFileWrapper *wrapper = [text RTFDFileWrapperFromRange:
    NSMakeRange(0, [text length]) documentAttributes:nil];
  BeanWriteTables(text, wrapper);
  NSAttributedString *saved = AUTORELEASE([[NSAttributedString alloc]
    initWithRTFDFileWrapper:wrapper documentAttributes:NULL]);
  saved = BeanReadTables(saved, wrapper);
  Check([[saved string] isEqual:[text string]], @"number labels survive saving");
  CheckTOCPositions(saved);
  NSLog(@"PASS: heading numbering, TOC alignment, spacing, and native reopening");
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  alarm(90);
  [[NSProcessInfo processInfo] setProcessName:@"BeanWordImportTests"];
  [NSApplication sharedApplication];
  Check(GSCurrentServer() != nil, @"GUI backend is installed and active");
  [JHDocumentController sharedInstance];
  NSSetUncaughtExceptionHandler(FailException);
  if (argc > 3 && strcmp(argv[3], "--open-only") == 0)
    {
      int iteration;
      for (iteration = 0; iteration < 10; iteration++)
        {
          CREATE_AUTORELEASE_POOL(iterationPool);
          CheckExistingDocument([NSString stringWithUTF8String:argv[2]]);
          RELEASE(iterationPool);
        }
      RELEASE(pool);
      return 0;
    }
  CheckTableLayout();
  CheckNumberedHeadings();
  /* Import must work without any external converter on PATH. */
  setenv("PATH", "/nonexistent", 1);
  NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *ext in [NSArray arrayWithObjects:@"docx", @"doc", nil])
    {
      NSString *fixture = [@"rich" stringByAppendingPathExtension:ext];
      NSData *data = Fixture(fixture);
      NSError *error = nil;
      NSDictionary *attrs = nil;
      NSAttributedString *text = BeanImportWord(data, [ext isEqual:@"docx"], &attrs, &error);
      Check(text != nil, [NSString stringWithFormat:@"%@ import: %@", ext, error]);
      CheckRich(text, attrs, [ext isEqual:@"docx"]);
      NSString *path = [directory stringByAppendingPathComponent:[@"Word café with spaces" stringByAppendingPathExtension:[ext uppercaseString]]];
      Check([data writeToFile:path atomically:YES], @"write source fixture");
      NSString *type = [ext isEqual:@"docx"] ? @"Word Document (.docx)" : @"Word 97 (.doc)";
      Check([[MyDocument readableTypes] containsObject:type], @"readable type");
      Check([[MyDocument writableTypes] containsObject:type]
        == [ext isEqual:@"docx"], @"DOCX is writable; legacy DOC is import-only");
      NSString *detected = [[NSDocumentController sharedDocumentController] typeFromFileExtension:[ext uppercaseString]];
      Check([detected isEqual:type], @"uppercase file association");
      Check([[[JHDocumentController sharedInstance] typeFromFileExtension:[ext capitalizedString]] isEqual:type], @"mixed-case association");
      MyDocument *document = [[[JHDocumentController sharedInstance]
        openDocumentWithContentsOfURL:[NSURL fileURLWithPath:path] display:YES error:&error] retain];
      Check(document != nil, [NSString stringWithFormat:@"document open: %@", error]);
      Check([[[JHDocumentController sharedInstance] recentDocumentURLs] containsObject:[NSURL fileURLWithPath:path]], @"source retained in Open Recent");
      Check([document fileURL] == nil, @"import is detached from original");
      Check([[document fileType] isEqual:@"Rich Text with Graphics Document (.rtfd)"], @"save defaults to native format");
      Check([[[document textStorage] string] isEqual:[text string]], @"editor receives imported text");
      [[document textStorage] appendAttributedString:[[[NSAttributedString alloc] initWithString:@"Edited"] autorelease]];
      [document textDidChange:nil];
      NSString *output = [directory stringByAppendingPathComponent:[ext stringByAppendingPathExtension:@"rtfd"]];
      Check([document writeToURL:[NSURL fileURLWithPath:output] ofType:@"Rich Text with Graphics Document (.rtfd)" error:&error], @"save edited import");
      Check([[NSData dataWithContentsOfFile:path] isEqual:data], @"source bytes unchanged");
      NSAttributedString *reopened = [[[NSAttributedString alloc] initWithRTFDFileWrapper:[[[NSFileWrapper alloc] initWithPath:output] autorelease] documentAttributes:NULL] autorelease];
      Check([[reopened string] isEqual:[[document textStorage] string]] && [reopened containsAttachments], @"saved text and image round trip");
      if ([ext isEqual:@"docx"])
        {
          MyDocument *reader = [[MyDocument alloc] init];
          NSFileWrapper *wrapper = AUTORELEASE([[NSFileWrapper alloc]
            initWithPath:output]);
          Check([reader fileName] == nil
            && [reader readFromFileWrapper:wrapper
              ofType:@"Rich Text with Graphics Document (.rtfd)" error:&error]
            && [[reader currentFileType]
              isEqual:@"Rich Text with Graphics Document (.rtfd)"]
            && [[[reader valueForKey:@"loadedText"] string]
              isEqual:[[document textStorage] string]],
            @"native package loads without a registered filename");
          RELEASE(reader);
          MyDocument *native = RETAIN([[JHDocumentController sharedInstance]
            openDocumentWithContentsOfURL:[NSURL fileURLWithPath:output]
            display:YES error:&error]);
          Check(native != nil, @"saved native table document opens in Bean");
          NSTextStorage *saved = [native textStorage];
          NSRange cell = [[saved string] rangeOfString:@"Cell two"];
          Check([saved attribute:BeanTableCellsAttribute atIndex:cell.location
            effectiveRange:NULL] != nil,
            @"document reader restores editable cells");
          NSRect savedLeft = RectForText([native layoutManager], @"Cell one");
          NSRect savedRight = RectForText([native layoutManager], @"Cell two");
          Check(savedLeft.size.width > 0 && savedRight.origin.x > savedLeft.origin.x
            && fabs(savedLeft.origin.y - savedRight.origin.y) < .1,
            @"saved document displays aligned table columns");
          id expectedCell = [saved attribute:BeanTableCellsAttribute
            atIndex:cell.location effectiveRange:NULL];
          NSTextView *view = [native firstTextView];
          [view setSelectedRange:NSMakeRange(cell.location, 0)];
          [view insertText:@"Typed "];
          Check([[saved attribute:BeanTableCellsAttribute atIndex:cell.location
            effectiveRange:NULL] isEqual:expectedCell],
            @"typing at the start of a cell stays in that cell");
          [[native undoManager] undo];
          Check([[saved string] rangeOfString:@"Typed "].location == NSNotFound,
            @"cell edit can be undone");
          Check([document fileWrapperOfType:@"Rich Text Document (.rtf)"
            error:&error] == nil && error != nil,
            @"unsupported save cannot silently flatten editable cells");
          [native setDocEdited:NO];
          [native updateChangeCount:NSChangeCleared];
          [native close];
          RELEASE(native);
        }
      [document setDocEdited:NO];
      [document updateChangeCount:NSChangeCleared];
      [document close];
      [document release];
    }
  for (NSString *name in [NSArray arrayWithObjects:@"invalid.doc", @"invalid.docx", @"malformed.docx", @"xxe.docx", @"missing-image.docx", nil])
    {
      NSError *error = nil;
      Check(BeanImportWord(Fixture(name), [[name pathExtension] isEqual:@"docx"], NULL, &error) == nil && error != nil,
        [NSString stringWithFormat:@"reject %@ with error", name]);
    }
  for (NSString *name in [NSArray arrayWithObjects:@"rich.doc", @"rich.docx", nil])
    {
      NSData *source = Fixture(name);
      for (NSNumber *length in [NSArray arrayWithObjects:@8, @512, [NSNumber numberWithUnsignedInteger:[source length]/2], nil])
        {
          NSError *error = nil;
          NSData *truncated = [source subdataWithRange:NSMakeRange(0, [length unsignedIntegerValue])];
          Check(BeanImportWord(truncated, [[name pathExtension] isEqual:@"docx"], NULL, &error) == nil && error != nil, @"reject truncated document");
        }
    }
  Check(BeanImportWord(Fixture(@"empty.docx"), YES, NULL, NULL) != nil, @"valid empty document");
  Check([[[BeanImportWord(Fixture(@"disguised.doc"), NO, NULL, NULL) string] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqual:@"A disguised Word document."], @"RTF disguised as DOC");
  CheckReadErrors(directory);
  Check(argc >= 2, @"large-fixture directory supplied by test runner");
  CheckLargeDocuments([NSString stringWithUTF8String:argv[1]]);
  CheckExistingDocument([[[NSFileManager defaultManager]
    currentDirectoryPath] stringByAppendingPathComponent:
      @"Tests/Fixtures/Word/rich.docx"]);
  CheckExistingDocument([[[NSFileManager defaultManager]
    currentDirectoryPath] stringByAppendingPathComponent:
      @"Tests/Fixtures/Word/layout.docx"]);
  CheckExistingDocument([[[NSFileManager defaultManager]
    currentDirectoryPath] stringByAppendingPathComponent:
      @"Tests/Fixtures/Word/headings.docx"]);
  if (argc > 2)
    CheckExistingDocument([NSString stringWithUTF8String:argv[2]]);
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSLog(@"PASS: Word import and document save regression tests");
  [pool drain];
  return 0;
}

