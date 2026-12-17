#import <Cocoa/Cocoa.h>
#import "BeanWordImport.h"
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
  Check([[NSData dataWithContentsOfFile:path] isEqual:before],
    @"existing DOCX bytes are unchanged");
  [document setDocEdited:NO];
  [document updateChangeCount:NSChangeCleared];
  [document close];
  RELEASE(document);
  NSLog(@"PASS: existing DOCX opens with %lu characters",
    (unsigned long)[expected length]);
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  alarm(90);
  [[NSProcessInfo processInfo] setProcessName:@"BeanWordImportTests"];
  [NSApplication sharedApplication];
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
      Check(![[MyDocument writableTypes] containsObject:type], @"Word is import-only");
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
  if (argc > 2)
    CheckExistingDocument([NSString stringWithUTF8String:argv[2]]);
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSLog(@"PASS: Word import and document save regression tests");
  [pool drain];
  return 0;
}

