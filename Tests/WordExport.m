#import <Cocoa/Cocoa.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import "BeanWordExport.h"
#import "BeanWordImport.h"
#import "BeanTableLayout.h"
#import "JHDocumentController.h"
#import "MyDocument.h"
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
    @"layout.docx", @"headings.docx", @"empty.docx", nil];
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
