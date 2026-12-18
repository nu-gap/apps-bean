#import <Cocoa/Cocoa.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import "BeanWordExport.h"
#import "BeanPageDecorations.h"
#import "BeanWordImport.h"
#import "BeanTableLayout.h"
#import "JHDocumentController.h"
#import "BeanAuthoring.h"
#include <unistd.h>

static void Check(BOOL value, NSString *message)
{
  if (!value) { NSLog(@"FAIL: %@", message); abort(); }
}

static NSArray *Images(NSAttributedString *text)
{
  NSMutableArray *result = [NSMutableArray array];
  NSUInteger i;
  for (i = 0; i < [text length]; i++)
    if ([[text string] characterAtIndex:i] == NSAttachmentCharacter)
      {
        NSTextAttachment *image = [text attribute:NSAttachmentAttributeName
          atIndex:i effectiveRange:NULL];
        [result addObject:[NSDictionary dictionaryWithObjectsAndKeys:
          [[image fileWrapper] regularFileContents], @"data",
          [NSValue valueWithSize:[[image attachmentCell] cellSize]], @"size",
            nil]];
      }
  return result;
}

static void CompareCells(NSAttributedString *source, NSAttributedString *copy)
{
  NSUInteger i = 0, count = 0;
  while (i < [source length])
    {
      NSRange range;
      NSArray *cells = [source attribute:BeanTableCellsAttribute atIndex:i
        effectiveRange:&range];
      if ([cells count])
        {
          NSArray *other = [copy attribute:BeanTableCellsAttribute atIndex:i
            effectiveRange:NULL];
          Check([other count] == [cells count],
            @"table nesting survives export");
          NSUInteger j;
          for (j = 0; j < [cells count]; j++)
            {
              NSDictionary *a = [cells objectAtIndex:j];
              NSDictionary *b = [other objectAtIndex:j];
              NSArray *keys = [NSArray arrayWithObjects:@"row", @"x", @"width",
                @"total", @"fill", @"borders", nil];
              NSEnumerator *enumerator = [keys objectEnumerator];
              NSString *key;
              while ((key = [enumerator nextObject]))
                Check(([a objectForKey:key] == nil && [b objectForKey:key] ==
                  nil)
                  || [[a objectForKey:key] isEqual:[b objectForKey:key]],
                  [NSString stringWithFormat:@"editable table property %@",
                    key]);
            }
          count++;
        }
      i = NSMaxRange(range);
    }
  NSLog(@"Verified %lu table runs", (unsigned long)count);
}

static void ExportFixture(NSString *path, NSString *output)
{
  NSError *error = nil;
  NSData *before = [NSData dataWithContentsOfFile:path];
  NSDictionary *attributes = nil;
  NSAttributedString *source = BeanImportWord(before,
    [[[path pathExtension] lowercaseString] isEqual:@"docx"], &attributes,
      &error);
  Check(source != nil, [NSString stringWithFormat:@"import source: %@", error]);
  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:
    attributes ? attributes : [NSDictionary dictionary]];
  [settings setObject:@"Bean & Word <export> café"
    forKey:NSTitleDocumentAttribute];
  [settings setObject:@"Author \"quoted\"" forKey:NSAuthorDocumentAttribute];
  NSData *data = BeanExportDOCX(source, settings, &error);
  Check(data != nil && error == nil, [NSString stringWithFormat:@"export: %@",
    error]);
  Check([data writeToFile:output atomically:YES], @"write exported DOCX");
  NSDictionary *restoredSettings = nil;
  NSAttributedString *restored = BeanImportWord(data, YES, &restoredSettings,
    &error);
  Check(restored != nil, [NSString stringWithFormat:@"reimport export: %@",
    error]);
  Check([[restored string] isEqual:[source string]],
    @"all document text survives");
  Check([Images(source) isEqual:Images(restored)],
    @"image bytes and display sizes");
  CompareCells(source, restored);
  if ([[path lastPathComponent] isEqual:@"page-fields.docx"])
    {
      NSDictionary *pages = [restoredSettings objectForKey:BeanPageDecorationsKey];
      Check([pages isEqual:[attributes objectForKey:BeanPageDecorationsKey]],
        @"imported headers and footers survive re-export");
      Check([[[pages objectForKey:@"header"] objectAtIndex:1]
        isEqual:@"Imported header"], @"header alignment is retained");
      Check([[[pages objectForKey:@"footer"] objectAtIndex:2]
        isEqual:@"Page {page} of {pages}"],
        @"complex fields replace stale cached numbers with live fields");
    }
  NSEnumerator *keys = [[NSArray arrayWithObjects:NSPaperSizeDocumentAttribute,
    NSLeftMarginDocumentAttribute, NSRightMarginDocumentAttribute,
    NSTopMarginDocumentAttribute, NSBottomMarginDocumentAttribute, nil]
    objectEnumerator];
  NSString *key;
  while ((key = [keys nextObject]))
    if ([attributes objectForKey:key])
      Check([[attributes objectForKey:key] isEqual:[restoredSettings
        objectForKey:key]],
        [NSString stringWithFormat:@"page setting %@", key]);
  NSRange formatted = [[source string] rangeOfString:@"Formatted"];
  if (formatted.location != NSNotFound)
    {
      NSDictionary *a = [restored attributesAtIndex:formatted.location
        effectiveRange:NULL];
      NSFontTraitMask traits = [[NSFontManager sharedFontManager]
        traitsOfFont:[a objectForKey:NSFontAttributeName]];
      Check((traits & NSBoldFontMask) && (traits & NSItalicFontMask),
        @"bold and italic survive export");
      Check([[a objectForKey:NSUnderlineStyleAttributeName] intValue] != 0,
        @"underline survives export");
      NSColor *color = [[a objectForKey:NSForegroundColorAttributeName]
        colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      Check([color redComponent] > .99 && [color greenComponent] < .01,
        @"text color survives export");
      NSRange link = [[restored string] rangeOfString:@"Example link"];
      Check([restored attribute:NSLinkAttributeName atIndex:link.location
        effectiveRange:NULL] != nil, @"hyperlink survives export");
    }
  Check([[NSData dataWithContentsOfFile:path] isEqual:before],
    @"export never modifies the input document");
  NSLog(@"PASS: exported %@", [path lastPathComponent]);
}

static void DocumentSave(NSString *directory)
{
  NSString *source = [[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent:@"Tests/Fixtures/Word/rich.docx"];
  NSError *error = nil;
  MyDocument *doc = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:[NSURL fileURLWithPath:source]
    display:YES error:&error]);
  Check(doc != nil, @"open rich fixture for Save As");
  NSString *type = @"Word Document (.docx)";
  Check([[MyDocument writableTypes] containsObject:type],
    @"DOCX in Save As formats");
  NSString *output = [directory stringByAppendingPathComponent:@"saved.docx"];
  NSURL *url = [NSURL fileURLWithPath:output];
  Check([doc panel:[NSSavePanel savePanel] isValidFilename:output],
    @"DOCX with images does not trigger a formatting-loss warning");
  Check([doc writeSafelyToURL:url ofType:type forSaveOperation:NSSaveAsOperation
    error:&error], [NSString stringWithFormat:@"Save As DOCX: %@", error]);
  Check([[doc fileURL] isEqual:url] && [[doc fileType] isEqual:type],
    @"Save As adopts the DOCX destination and type");
  [[doc textStorage] appendAttributedString:AUTORELEASE([[NSAttributedString
    alloc]
    initWithString:@"Saved again\n"] )];
  Check([doc writeSafelyToURL:url ofType:type forSaveOperation:NSSaveOperation
    error:&error], @"subsequent Save updates DOCX");
  NSAttributedString *saved = BeanImportWord([NSData
    dataWithContentsOfFile:output],
    YES, NULL, &error);
  Check([[saved string] hasSuffix:@"Saved again\n"],
    @"updated DOCX contains edit");
  NSData *original = [NSData dataWithContentsOfFile:output];
  [[doc textStorage] replaceCharactersInRange:NSMakeRange(0, 0)
    withString:[NSString stringWithFormat:@"%C", (unichar)1]];
  Check(![doc writeSafelyToURL:url ofType:type forSaveOperation:NSSaveOperation
    error:&error] && error != nil, @"invalid XML text fails with an error");
  Check([[NSData dataWithContentsOfFile:output] isEqual:original],
    @"failed export preserves the existing destination bytes");
  [doc setDocEdited:NO]; [doc updateChangeCount:NSChangeCleared];
  [doc close]; RELEASE(doc);
  doc = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:url display:YES error:&error]);
  Check(doc != nil && [[[doc textStorage] string] isEqual:[saved string]],
    @"exported DOCX opens in the actual editor");
  [doc setDocEdited:NO]; [doc updateChangeCount:NSChangeCleared];
  [doc close]; RELEASE(doc);
  NSLog(@"PASS: Save As, Save, safe failure, and editor reopening");
}

@interface MyDocument (PageDecorationTests)

- (void)setBeanPageDecorations:(NSDictionary *)settings;
- (void)editPageDecorations:(id)sender;

@end

@interface PagePanelDriver : NSObject

- (void)apply:(NSTimer *)timer;
- (void)insertTable:(NSTimer *)timer;

@end

@implementation PagePanelDriver

- (void)insertTable:(NSTimer *)timer
{
  NSView *view = [[NSApp modalWindow] contentView];
  Check([view viewWithTag:200] && [view viewWithTag:201],
    @"table editor shows row and column fields");
  [(NSTextField *)[view viewWithTag:200] setIntegerValue:2];
  NSEnumerator *buttons = [[view subviews] objectEnumerator];
  NSButton *button;
  while ((button = [buttons nextObject]))
    if ([button isKindOfClass:[NSButton class]]
        && [[button title] isEqual:@"Insert"])
      { [button performClick:nil]; break; }
  [NSApp postEvent:[NSEvent otherEventWithType:NSApplicationDefined
    location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
    context:nil subtype:0 data1:0 data2:0] atStart:YES];
}

- (void)apply:(NSTimer *)timer
{
  NSLog(@"Driving header/footer panel");
  NSWindow *panel = [NSApp modalWindow];
  NSView *view = [panel contentView];
  Check(panel != nil && [view viewWithTag:104] != nil,
    @"header/footer editor opens with editable fields");
  [(NSTextField *)[view viewWithTag:101] setStringValue:@"Edited header"];
  NSTextField *footer = (NSTextField *)[view viewWithTag:104];
  [footer setStringValue:@"Page "];
  [panel makeFirstResponder:footer];
  NSTextView *editor = (NSTextView *)[panel firstResponder];
  [editor setSelectedRange:NSMakeRange([[editor string] length], 0)];
  NSArray *buttons = [view subviews];
  NSEnumerator *enumerator = [buttons objectEnumerator];
  NSButton *button;
  while ((button = [enumerator nextObject]))
    if ([button isKindOfClass:[NSButton class]]
        && [[button title] isEqual:@"Insert Page Number"])
      [button performClick:nil];
  [editor insertText:@" of "];
  enumerator = [buttons objectEnumerator];
  while ((button = [enumerator nextObject]))
    if ([button isKindOfClass:[NSButton class]]
        && [[button title] isEqual:@"Insert Page Count"])
      [button performClick:nil];
  enumerator = [buttons objectEnumerator];
  while ((button = [enumerator nextObject]))
    if ([button isKindOfClass:[NSButton class]]
        && [[button title] isEqual:@"Apply"])
      { [button performClick:nil]; break; }
  /* Wake GNUstep's event peek after a timer-driven modal action. */
  [NSApp postEvent:[NSEvent otherEventWithType:NSApplicationDefined
    location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
    context:nil subtype:0 data1:0 data2:0] atStart:YES];
}

@end

static void Authoring(MyDocument *doc, NSString *directory)
{
  NSTextView *view = [doc firstTextView];
  NSTextStorage *text = [doc textStorage];
  [view selectAll:nil];
  [view insertText:AUTORELEASE([[NSAttributedString alloc]
    initWithString:@"First\nBody\f\nSecond\n" attributes:[NSDictionary
      dictionaryWithObject:[NSFont userFontOfSize:12] forKey:NSFontAttributeName]])];
  NSMenu *main = AUTORELEASE([[NSMenu alloc] initWithTitle:@"Bean"]);
  NSMenu *format = AUTORELEASE([[NSMenu alloc] initWithTitle:@"Format"]);
  [main setSubmenu:format forItem:[main addItemWithTitle:@"Format"
    action:NULL keyEquivalent:@""]];
  [format addItemWithTitle:@"Table…" action:NULL keyEquivalent:@""];
  [NSApp setMainMenu:main];
  BeanInstallAuthoringMenu();
  NSMenu *styles = [[format itemWithTitle:@"Paragraph Style"] submenu];
  id item = [styles itemWithTitle:@"Heading 1"];
  Check([item tag] == 1 && [styles itemWithTitle:@"Heading 9"]
    && [format itemWithTitle:@"Insert Table of Contents"]
    && [format itemWithTitle:@"Update Table of Contents"]
    && [format itemWithTitle:@"Insert Table…"], @"rich authoring menu");
  [view setSelectedRange:NSMakeRange(0, 0)];
  [doc applyHeading:item];
  Check([[text attribute:BeanOutlineAttribute atIndex:0 effectiveRange:NULL]
    integerValue] == 1, @"apply heading to current paragraph");
  item = [styles itemWithTitle:@"Heading 2"];
  [view setSelectedRange:[[text string] rangeOfString:@"Second"]];
  [doc applyHeading:item];
  [view setSelectedRange:NSMakeRange(0, 0)];
  [[doc undoManager] removeAllActions];
  [[doc undoManager] beginUndoGrouping];
  [doc insertContents:nil];
  [[doc undoManager] endUndoGrouping];
  Check([[text string] hasPrefix:@"First\t5\nSecond\t6\nFirst\n"],
    [NSString stringWithFormat:@"generated contents with page offset: %@", [text string]]);
  [[doc undoManager] undo];
  Check([[text string] hasPrefix:@"First\nBody"], @"undo contents");
  [[doc undoManager] redo];
  [view setSelectedRange:[[text string] rangeOfString:@"Second" options:NSBackwardsSearch]];
  [view insertText:@"Changed"];
  [doc updateContents:nil];
  Check([[text string] hasPrefix:@"First\t5\nChanged\t6\nFirst\n"],
    [NSString stringWithFormat:@"refresh contents: %@", [text string]]);
  [view setSelectedRange:[[text string] rangeOfString:@"Body"]];
  PagePanelDriver *driver = AUTORELEASE([[PagePanelDriver alloc] init]);
  NSTimer *timer = [NSTimer timerWithTimeInterval:.5 target:driver
    selector:@selector(insertTable:) userInfo:nil repeats:NO];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
  [doc insertBeanTable:nil];
  [view insertText:@"Cell"];
  [doc doForegroundLayoutToCharacterIndex:INT_MAX];
  NSUInteger cell = [[text string] rangeOfString:@"Cell"].location;
  Check([text attribute:BeanTableCellsAttribute atIndex:cell effectiveRange:NULL]
    != nil, @"type in new table");
  [view setSelectedRange:NSMakeRange(cell + 5, 0)];
  [view insertText:@"Two"];
  NSArray *second = [text attribute:BeanTableCellsAttribute atIndex:cell + 5
    effectiveRange:NULL];
  Check([[[second lastObject] objectForKey:@"x"] doubleValue] > 0,
    @"typing in second cell keeps its column");
  NSError *error = nil;
  NSData *data = BeanExportDOCX(text, [doc fileDictionary], &error);
  [data writeToFile:[directory stringByAppendingPathComponent:@"authored.docx"] atomically:YES];
  NSAttributedString *copy = BeanImportWord(data, YES, NULL, &error);
  Check([[copy string] isEqual:[text string]], @"new document round trip");
  CompareCells(text, copy);
  NSURL *url = [NSURL fileURLWithPath:[directory
    stringByAppendingPathComponent:@"authored.rtfd"]];
  Check([doc writeSafelyToURL:url
    ofType:@"Rich Text with Graphics Document (.rtfd)"
    forSaveOperation:NSSaveAsOperation error:&error], @"save authored RTFD");
  [doc setDocEdited:NO]; [doc updateChangeCount:NSChangeCleared];
  [doc close];
  MyDocument *reopened = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:url display:YES error:&error]);
  Check(reopened != nil && reopened != doc, @"reopen authored RTFD");
  NSAttributedString *native = [reopened textStorage];
  NSArray *versions = [NSArray arrayWithObjects:copy, native, nil];
  NSEnumerator *enumerator = [versions objectEnumerator];
  NSAttributedString *saved;
  while ((saved = [enumerator nextObject]))
    {
      NSUInteger heading = [[saved string] rangeOfString:@"Changed" options:NSBackwardsSearch].location;
      Check([[saved attribute:BeanOutlineAttribute atIndex:0 effectiveRange:NULL] integerValue] == -1
        && [[saved attribute:BeanOutlineAttribute atIndex:heading effectiveRange:NULL] integerValue] == 2,
        @"preserve contents and headings");
    }
  [reopened numberHeadings:nil];
  [reopened numberHeadings:nil];
  Check([[[reopened textStorage] string] rangeOfString:@"1\tFirst\n"].length
    && [[[reopened textStorage] string] rangeOfString:@"1.1\tChanged"].length,
    @"number heading levels in the reopened document");
  [reopened updateContents:nil];
  Check([[[reopened textStorage] string] hasPrefix:@"1 First\t5\n1.1 Changed\t6\n"],
    @"refresh numbered contents after native reopen");
  view = [reopened firstTextView];
  [view selectAll:nil];
  [view delete:nil];
  [reopened applyHeading:item];
  [view insertText:@"New title"];
  Check([[[view textStorage] attribute:BeanOutlineAttribute atIndex:0
    effectiveRange:NULL] integerValue] == 2, @"type a new heading");
  [view insertNewline:nil];
  [view insertText:@"Paragraph"];
  Check(![[view textStorage] attribute:BeanOutlineAttribute atIndex:10
    effectiveRange:NULL], @"return to body after a heading");
  [view insertText:@"\t10"];
  [reopened applyDotLeader:nil];
  NSParagraphStyle *style = [[view textStorage]
    attribute:NSParagraphStyleAttributeName atIndex:10 effectiveRange:NULL];
  NSTextTab *tab = [[style tabStops] lastObject];
  Check([tab tabStopType] == NSRightTabStopType
    && [[[tab options] objectForKey:BeanTabLeaderOption] isEqual:@"dot"],
    @"apply dot leader to a body paragraph");
  [reopened setDocEdited:NO]; [reopened updateChangeCount:NSChangeCleared];
  [reopened close]; RELEASE(reopened);
  NSLog(@"PASS: authoring");
}

static void Decorations(NSString *directory)
{
  NSDictionary *decorations = BeanPageDecorations([NSDictionary
    dictionaryWithObjectsAndKeys:
      [NSArray arrayWithObjects:@"Left header", @"Report & title", @"Right", nil],
      @"header", [NSArray arrayWithObjects:@"Confidential", @"Page {page} of {pages}",
        @"Bean", nil], @"footer", [NSNumber numberWithInt:5], @"start", nil]);
  NSAttributedString *source = AUTORELEASE([[NSAttributedString alloc]
    initWithString:@"First page\fSecond page\n"]);
  NSError *error = nil;
  NSData *data = BeanExportDOCX(source, [NSDictionary dictionaryWithObject:
    decorations forKey:BeanPageDecorationsKey], &error);
  Check(data != nil, @"export page decorations");
  NSString *path = [directory stringByAppendingPathComponent:@"decorations.docx"];
  [data writeToFile:path atomically:YES];
  NSDictionary *attributes = nil;
  NSAttributedString *copy = BeanImportWord(data, YES, &attributes, &error);
  Check([[copy string] isEqual:[source string]], @"header text stays out of body");
  Check([[attributes objectForKey:BeanPageDecorationsKey] isEqual:decorations],
    @"headers, footers and live page fields survive DOCX round trip");
  MyDocument *doc = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:[NSURL fileURLWithPath:path]
    display:YES error:&error]);
  Check(doc != nil, @"open decorated document in editor");
  Check([[[doc fileDictionary] objectForKey:BeanPageDecorationsKey]
    isEqual:decorations], @"editor loads header/footer settings");
  PagePanelDriver *driver = AUTORELEASE([[PagePanelDriver alloc] init]);
  NSTimer *timer = [NSTimer timerWithTimeInterval:.5 target:driver
    selector:@selector(apply:) userInfo:nil repeats:NO];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
  [[doc undoManager] beginUndoGrouping];
  [doc editPageDecorations:nil];
  [[doc undoManager] endUndoGrouping];
  NSDictionary *edited = [[doc fileDictionary] objectForKey:BeanPageDecorationsKey];
  Check([[[edited objectForKey:@"header"] objectAtIndex:1]
    isEqual:@"Edited header"] && [[[edited objectForKey:@"footer"] objectAtIndex:1]
    isEqual:@"Page {page} of {pages}"], @"editor applies text and inserts fields");
  [[doc undoManager] undo];
  Check([[[doc fileDictionary] objectForKey:BeanPageDecorationsKey]
    isEqual:decorations], @"undo restores header/footer settings");
  [doc doForegroundLayoutToCharacterIndex:INT_MAX];
  NSView *pages = [[doc valueForKey:@"theScrollView"] documentView];
  NSRange range;
  Check([pages knowsPageRange:&range] && range.length == 2,
    @"decorated document has two pages");
  NSMutableData *pdf = [NSMutableData data];
  NSPrintOperation *op = [NSPrintOperation PDFOperationWithView:pages
    insideRect:[pages bounds] toData:pdf printInfo:[doc printInfo]];
  [op setShowsPrintPanel:NO]; [op setShowsProgressPanel:NO];
  Check([op runOperation], @"headers and footers render to PDF");
  [pdf writeToFile:[directory stringByAppendingPathComponent:@"decorations.pdf"]
    atomically:YES];
  NSUInteger length = [[doc textStorage] length];
  [[doc textStorage] appendAttributedString:AUTORELEASE(
    [[NSAttributedString alloc] initWithString:@"\fThird page\n"])];
  [doc doForegroundLayoutToCharacterIndex:INT_MAX];
  Check([pages knowsPageRange:&range] && range.length == 3,
    @"adding a page updates pagination");
  pdf = [NSMutableData data];
  op = [NSPrintOperation PDFOperationWithView:pages insideRect:[pages bounds]
    toData:pdf printInfo:[doc printInfo]];
  [op setShowsPrintPanel:NO]; [op setShowsProgressPanel:NO];
  Check([op runOperation], @"updated page fields render to PDF");
  [pdf writeToFile:[directory stringByAppendingPathComponent:
    @"decorations-three-pages.pdf"] atomically:YES];
  [[doc textStorage] deleteCharactersInRange:NSMakeRange(length,
    [[doc textStorage] length] - length)];
  [doc doForegroundLayoutToCharacterIndex:INT_MAX];
  NSURL *native = [NSURL fileURLWithPath:[directory
    stringByAppendingPathComponent:@"decorations.rtfd"]];
  Check([doc writeSafelyToURL:native ofType:@"Rich Text with Graphics Document (.rtfd)"
    forSaveOperation:NSSaveAsOperation error:&error],
    [NSString stringWithFormat:@"save native headers: %@", error]);
  [doc setDocEdited:NO]; [doc updateChangeCount:NSChangeCleared];
  [doc close]; RELEASE(doc);
  doc = RETAIN([[JHDocumentController sharedInstance]
    openDocumentWithContentsOfURL:native display:YES error:&error]);
  Check(doc != nil && [[[doc fileDictionary] objectForKey:BeanPageDecorationsKey]
    isEqual:decorations], @"native save/reopen preserves live page fields");
  Authoring(doc, directory);
  RELEASE(doc);
  NSLog(@"PASS: headers, footers, live page fields, PDF and native persistence");
}

int main(int argc, char **argv)
{
  CREATE_AUTORELEASE_POOL(pool);
  alarm(120);
  [[NSProcessInfo processInfo] setProcessName:@"BeanWordExportTests"];
  [NSApplication sharedApplication];
  Check(GSCurrentServer() != nil, @"GUI backend is installed and active");
  [JHDocumentController sharedInstance];
  Check(argc >= 2, @"output directory supplied");
  NSString *directory = [NSString stringWithUTF8String:argv[1]];
  /* Export must not invoke an office suite or another external converter. */
  setenv("PATH", "/nonexistent", 1);
  NSArray *fixtures = [NSArray arrayWithObjects:@"rich.docx", @"rich.doc",
    @"layout.docx", @"headings.docx", @"empty.docx", @"page-fields.docx", nil];
  NSEnumerator *enumerator = [fixtures objectEnumerator];
  NSString *name;
  while ((name = [enumerator nextObject]))
    ExportFixture([@"Tests/Fixtures/Word" stringByAppendingPathComponent:name],
      [directory stringByAppendingPathComponent:
        [name stringByAppendingString:@".docx"]]);
  if (argc > 2)
    ExportFixture([NSString stringWithUTF8String:argv[2]],
      [directory stringByAppendingPathComponent:@"home.docx"]);
  DocumentSave(directory);
  Decorations(directory);
  NSError *error = nil;
  Check(BeanExportDOCX(nil, nil, &error) == nil && error != nil,
    @"nil source is rejected");
  NSAttributedString *empty = AUTORELEASE([[NSAttributedString alloc]
    initWithString:@""]);
  NSData *emptyData = BeanExportDOCX(empty, nil, &error);
  Check(emptyData != nil, @"an empty document can be exported");
  [emptyData writeToFile:[directory stringByAppendingPathComponent:@"blank.docx"]
    atomically:YES];
  NSFileWrapper *folder = AUTORELEASE([[NSFileWrapper alloc]
    initDirectoryWithFileWrappers:[NSDictionary dictionary]]);
  NSTextAttachment *object = AUTORELEASE([[NSTextAttachment alloc]
    initWithFileWrapper:folder]);
  Check(BeanExportDOCX([NSAttributedString
    attributedStringWithAttachment:object],
    nil, &error) == nil && error != nil,
      @"unsupported attachments are not dropped");
  NSMutableAttributedString *unicode = AUTORELEASE(
    [[NSMutableAttributedString alloc] initWithString:@" A & <B> 😀 café\n"]);
  NSRange emoji = [[unicode string] rangeOfString:@"😀"];
  [unicode addAttribute:NSForegroundColorAttributeName value:[NSColor redColor]
    range:NSMakeRange(emoji.location, 1)];
  NSData *unicodeData = BeanExportDOCX(unicode, nil, &error);
  NSAttributedString *unicodeCopy = BeanImportWord(unicodeData, YES, NULL,
    &error);
  Check([[unicodeCopy string] isEqual:[unicode string]],
    @"XML escaping and Unicode split across formatting runs survive export");
  [unicodeData writeToFile:[directory stringByAppendingPathComponent:
    @"unicode.docx"] atomically:YES];
  NSLog(@"PASS: DOCX export regression tests");
  RELEASE(pool);
  return 0;
}
