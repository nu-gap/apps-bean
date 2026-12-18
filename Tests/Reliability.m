#import <Cocoa/Cocoa.h>
#import "MyDocument.h"
#import "BeanSafety.h"
#include <signal.h>
#include <unistd.h>
#include <sys/stat.h>
#include <math.h>

static NSString *directory;
static NSString *rtfd = @"Rich Text with Graphics Document (.rtfd)";
static NSString *rtf = @"Rich Text Format (.rtf)";

static void
Check(BOOL condition, NSString *message)
{
  if (!condition)
    {
      NSLog(@"FAIL: %@", message);
      abort();
    }
}

static NSButton *
FindButton(NSView *view, NSString *title)
{
  if ([view isKindOfClass:[NSButton class]]
      && [[(NSButton *)view title] isEqual:title]) return (NSButton *)view;
  NSEnumerator *children = [[view subviews] objectEnumerator];
  NSView *child;
  while ((child = [children nextObject]))
    {
      NSButton *button = FindButton(child, title);
      if (button != nil) return button;
    }
  return nil;
}

@interface TestDocument : MyDocument

- (void)acceptLossWarning:(NSTimer *)timer;

@end

@implementation TestDocument

- (void)acceptLossWarning:(NSTimer *)timer
{
  Check([NSApp modalWindow] != nil, @"loss warning is presented");
  NSButton *button = FindButton([[NSApp modalWindow] contentView],
    @"Save Anyway");
  Check(button != nil, @"loss warning has an explicit acceptance button");
  [button performClick:nil];
  NSEvent *event = [NSEvent otherEventWithType:NSApplicationDefined
    location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
    context:nil subtype:0 data1:0 data2:0];
  [NSApp postEvent:event atStart:YES];
}

+ (NSString *)recoveryDirectory
{
  return [directory stringByAppendingPathComponent:@"Recovery"];
}

@end

static TestDocument *
NewDocument(void)
{
  NSError *error = nil;
  TestDocument *doc = [[TestDocument alloc] initWithType:rtfd error:&error];
  Check(doc != nil, [error description]);
  [doc makeWindowControllers];
  [doc showWindows];
  return AUTORELEASE(doc);
}

static NSAttributedString *
Fixture(BOOL image)
{
  NSMutableString *text = [NSMutableString string];
  int i;
  for (i = 0; i < 120; i++)
    [text appendFormat:@"%d.\tRésumé — Ελληνικά — 日本語\n"
      @"A paragraph with enough text to wrap across lines and pages. "
      @"Saving this document must retain its content and formatting.\n", i];
  NSMutableParagraphStyle *style =
    AUTORELEASE([[NSMutableParagraphStyle alloc] init]);
  [style setParagraphSpacing:8];
  [style setParagraphSpacingBefore:4];
  [style setLineHeightMultiple:1.25];
  [style setFirstLineHeadIndent:12];
  [style setHeadIndent:18];
  [style setTailIndent:-20];
  NSTextTab *tab = AUTORELEASE([[NSTextTab alloc]
    initWithType:NSLeftTabStopType location:64]);
  [style setTabStops:[NSArray arrayWithObject:tab]];
  NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSFont systemFontOfSize:13], NSFontAttributeName,
    style, NSParagraphStyleAttributeName, nil];
  NSMutableAttributedString *result = AUTORELEASE(
    [[NSMutableAttributedString alloc] initWithString:text attributes:attrs]);
  NSFont *bold = [[NSFontManager sharedFontManager]
    convertFont:[NSFont systemFontOfSize:13] toHaveTrait:NSBoldFontMask];
  [result addAttribute:NSFontAttributeName value:bold range:NSMakeRange(0, 12)];
  [result addAttribute:NSUnderlineStyleAttributeName
    value:[NSNumber numberWithInt:1] range:NSMakeRange(20, 10)];
  if (image)
    {
      NSString *path = [[NSBundle mainBundle] pathForResource:
        @"TBInsertPicture" ofType:@"tiff"];
      NSFileWrapper *wrapper = AUTORELEASE([[NSFileWrapper alloc]
        initWithPath:path]);
      Check(wrapper != nil, @"image fixture exists");
      NSTextAttachment *attachment = AUTORELEASE([[NSTextAttachment alloc]
        initWithFileWrapper:wrapper]);
      [result appendAttributedString:
        [NSAttributedString attributedStringWithAttachment:attachment]];
    }
  /* Normalize font fallback before comparing serialized attributes. */
  [result fixAttributesInRange:NSMakeRange(0, [result length])];
  return result;
}

static void
CheckContent(NSAttributedString *expected, NSAttributedString *actual)
{
  Check([[expected string] isEqual:[actual string]], @"all Unicode text");
  NSUInteger indices[] = {0, 25, 100};
  int i;
  for (i = 0; i < 3; i++)
    {
      NSUInteger index = indices[i];
      NSFont *a = [expected attribute:NSFontAttributeName
        atIndex:index effectiveRange:NULL];
      NSFont *b = [actual attribute:NSFontAttributeName
        atIndex:index effectiveRange:NULL];
      Check([[a fontName] isEqual:[b fontName]]
        && fabs([a pointSize] - [b pointSize]) < 0.1, @"font fidelity");
      NSParagraphStyle *p = [expected attribute:NSParagraphStyleAttributeName
        atIndex:index effectiveRange:NULL];
      NSParagraphStyle *q = [actual attribute:NSParagraphStyleAttributeName
        atIndex:index effectiveRange:NULL];
      Check(fabs([p paragraphSpacing] - [q paragraphSpacing]) < 0.1
        && fabs([p paragraphSpacingBefore] - [q paragraphSpacingBefore]) < 0.1
        && fabs([p lineHeightMultiple] - [q lineHeightMultiple]) < 0.01
        && fabs([p headIndent] - [q headIndent]) < 0.1
        && fabs([p tailIndent] - [q tailIndent]) < 0.1,
        @"paragraph fidelity");
      Check([[p tabStops] isEqual:[q tabStops]], @"tab fidelity");
    }
  Check([[expected attribute:NSUnderlineStyleAttributeName atIndex:25
    effectiveRange:NULL] isEqual:[actual attribute:NSUnderlineStyleAttributeName
    atIndex:25 effectiveRange:NULL]], @"underline fidelity");
  Check([expected containsAttachments] == [actual containsAttachments],
        @"attachment presence");
  if ([expected containsAttachments])
    {
      NSTextAttachment *a = [expected attribute:NSAttachmentAttributeName
        atIndex:[expected length] - 1 effectiveRange:NULL];
      NSTextAttachment *b = [actual attribute:NSAttachmentAttributeName
        atIndex:[actual length] - 1 effectiveRange:NULL];
      Check([[[a fileWrapper] regularFileContents] isEqual:
        [[b fileWrapper] regularFileContents]], @"image bytes");
    }
}

static void
RoundTrips(void)
{
  int format, pass;
  for (format = 0; format < 2; format++)
    {
      NSString *type = format == 0 ? rtf : rtfd;
      NSString *path = [directory stringByAppendingPathComponent:
        format == 0 ? @"Document.rtf" : @"Document.rtfd"];
      TestDocument *doc = NewDocument();
      NSAttributedString *expected = Fixture(format == 1);
      [[doc textStorage] setAttributedString:expected];
      [doc textDidChange:nil];
      for (pass = 0; pass < 3; pass++)
        {
          NSError *error = nil;
          Check([doc saveToURL:[NSURL fileURLWithPath:path] ofType:type
            forSaveOperation:pass ? NSSaveOperation : NSSaveAsOperation
            error:&error], [NSString stringWithFormat:@"save: %@", error]);
          TestDocument *next = AUTORELEASE([[TestDocument alloc]
            initWithContentsOfURL:[NSURL fileURLWithPath:path]
            ofType:type error:&error]);
          Check(next != nil, @"reopen");
          [next makeWindowControllers];
          CheckContent(expected, [next textStorage]);
          [doc close];
          doc = next;
        }
      [doc close];
    }
  NSLog(@"Rich RTF and RTFD round trips passed");
}

static void
FailedWrites(void)
{
  TestDocument *doc = NewDocument();
  [[doc firstTextView] insertText:@"Original"];
  NSString *path = [directory stringByAppendingPathComponent:@"Safe.rtfd"];
  NSURL *url = [NSURL fileURLWithPath:path];
  NSError *error = nil;
  Check([doc saveToURL:url ofType:rtfd forSaveOperation:NSSaveAsOperation
    error:&error], @"initial safe save");
  NSData *original = [NSData dataWithContentsOfFile:
    [path stringByAppendingPathComponent:@"TXT.rtf"]];
  [[doc firstTextView] insertText:@" edits"];
  chmod([path fileSystemRepresentation], 0500);
  Check(![doc saveToURL:url ofType:rtfd forSaveOperation:NSSaveOperation
    error:&error] && error != nil, @"unwritable original reports failure");
  Check([doc isDirty], @"failed save keeps dirty flag");
  Check([original isEqual:[NSData dataWithContentsOfFile:
    [path stringByAppendingPathComponent:@"TXT.rtf"]]],
    @"failed save preserves original");
  chmod([path fileSystemRepresentation], 0700);
  error = nil;
  Check(![doc writeToURL:[NSURL fileURLWithPath:
    [directory stringByAppendingPathComponent:@"missing/doc.rtfd"]]
    ofType:rtfd error:&error] && error != nil, @"missing parent fails");
  error = nil;
  Check(![doc writeToURL:url ofType:@"Word 97 (.doc)" error:&error]
    && error != nil, @"unsupported format fails explicitly");
  Check([doc writeRecoverySnapshot:&error], @"recovery after failed save");
  /* A failed child write must not replace even part of a package. */
  NSFileWrapper *badChild = AUTORELEASE([[NSFileWrapper alloc]
    initSymbolicLinkWithDestination:@"/missing"]);
  NSFileWrapper *badPackage = AUTORELEASE([[NSFileWrapper alloc]
    initDirectoryWithFileWrappers:[NSDictionary dictionaryWithObject:badChild
    forKey:@"bad"]]);
  Check(!BeanWriteWrapper(badPackage, path, &error), @"child write failure");
  Check([original isEqual:[NSData dataWithContentsOfFile:
    [path stringByAppendingPathComponent:@"TXT.rtf"]]],
    @"failed staged child preserves original");
  [doc close];
  NSLog(@"Failed save checks passed");
}

static void
LossWarning(void)
{
  TestDocument *doc = NewDocument();
  [[doc textStorage] setAttributedString:Fixture(YES)];
  [doc textDidChange:nil];
  NSAttributedString *original = AUTORELEASE([[NSAttributedString alloc]
    initWithAttributedString:[doc textStorage]]);
  NSPasteboard *clipboard = [NSPasteboard generalPasteboard];
  [clipboard declareTypes:[NSArray arrayWithObject:NSStringPboardType]
    owner:nil];
  [clipboard setString:@"Clipboard sentinel" forType:NSStringPboardType];
  NSTimer *timer = [NSTimer timerWithTimeInterval:0.2 target:doc
    selector:@selector(acceptLossWarning:) userInfo:nil repeats:NO];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
  Check([doc panel:[NSSavePanel savePanel] isValidFilename:@"Loss.txt"],
    @"explicit lossy save accepted");
  Check([[doc textStorage] isEqualToAttributedString:original],
    @"loss warning does not mutate the editor");
  Check([[clipboard stringForType:NSStringPboardType]
    isEqual:@"Clipboard sentinel"], @"loss warning preserves clipboard");
  [doc close];
  NSLog(@"Loss warning checks passed");
}

static void
FormatsAndBackups(void)
{
  NSArray *types = [TestDocument writableTypes];
  NSArray *extensions = [NSArray arrayWithObjects:@"rtfd", @"bean", @"rtf",
    @"txt", @"custom", @"html", @"docx", nil];
  Check([types count] == [extensions count], @"test every writable format");
  NSUInteger i;
  for (i = 0; i < [types count]; i++)
    {
      TestDocument *doc = NewDocument();
      NSString *text = @"Résumé — Ελληνικά — 日本語\nSecond line\n";
      [[doc firstTextView] insertText:text];
      NSString *path = [[directory stringByAppendingPathComponent:@"Format"]
        stringByAppendingPathExtension:[extensions objectAtIndex:i]];
      NSError *error = nil;
      Check([doc saveToURL:[NSURL fileURLWithPath:path]
        ofType:[types objectAtIndex:i] forSaveOperation:NSSaveAsOperation
        error:&error], @"advertised format saves");
      TestDocument *read = AUTORELEASE([[TestDocument alloc]
        initWithContentsOfURL:[NSURL fileURLWithPath:path]
        ofType:[types objectAtIndex:i] error:&error]);
      Check(read != nil, @"advertised format reopens");
      [read makeWindowControllers];
      Check([[[read firstTextView] string] isEqual:text],
        @"advertised format retains Unicode text");
      Check([doc backupDocument], @"dated backup succeeds");
      Check([doc backupDocument], @"second backup uses a different filename");
      chmod([directory fileSystemRepresentation], 0500);
      Check(![doc backupDocument], @"unwritable backup directory fails");
      chmod([directory fileSystemRepresentation], 0700);
      [read close];
      [doc close];
    }
  NSLog(@"Advertised formats and backups passed");
}

static void
Editing(void)
{
  TestDocument *doc = NewDocument();
  NSTextView *view = [doc firstTextView];
  NSUndoManager *undo = [doc undoManager];
  [undo setGroupsByEvent:NO];
  [undo beginUndoGrouping];
  [view insertText:@"alpha beta"];
  [undo endUndoGrouping];
  [undo undo];
  Check([[view string] length] == 0, @"typing undo");
  [undo redo];
  Check([[view string] isEqual:@"alpha beta"], @"typing redo");
  [view setSelectedRange:NSMakeRange(6, 4)];
  [undo beginUndoGrouping];
  [view insertText:@"gamma"];
  [undo endUndoGrouping];
  Check([[view string] isEqual:@"alpha gamma"], @"selection replacement");
  [undo undo];
  Check([[view string] isEqual:@"alpha beta"], @"replacement undo");
  [view selectAll:nil];
  [view copy:nil];
  [view setSelectedRange:NSMakeRange([[view string] length], 0)];
  [undo beginUndoGrouping];
  [view paste:nil];
  [undo endUndoGrouping];
  Check([[view string] isEqual:@"alpha betaalpha beta"], @"clipboard paste");
  [undo undo];
  Check([[view string] isEqual:@"alpha beta"], @"paste undo");
  NSMenuItem *item = AUTORELEASE([[NSMenuItem alloc]
    initWithTitle:@"Date" action:NULL keyEquivalent:@""]);
  int i;
  for (i = 0; i < 4; i++)
    {
      [item setTag:i];
      NSUInteger length = [[view string] length];
      [view setSelectedRange:NSMakeRange(length, 0)];
      [undo beginUndoGrouping];
      [doc insertDateTimeStamp:item];
      [undo endUndoGrouping];
      Check([[view string] length] > length, @"date/time insertion");
      [undo undo];
      Check([[view string] length] == length, @"date/time undo");
    }
  [view setSelectedRange:NSMakeRange(0, 5)];
  [undo beginUndoGrouping];
  [view underline:nil];
  [undo endUndoGrouping];
  Check([[[doc textStorage] attribute:NSUnderlineStyleAttributeName
    atIndex:0 effectiveRange:NULL] intValue] != 0, @"format selection");
  [undo undo];
  Check([[[doc textStorage] attribute:NSUnderlineStyleAttributeName
    atIndex:0 effectiveRange:NULL] intValue] == 0, @"format undo");
  [view setSelectedRange:NSMakeRange(6, 4)];
  [item setTag:NSFindPanelActionSetFindString];
  [doc performFind:item];
  [view setSelectedRange:NSMakeRange(0, 0)];
  [item setTag:NSFindPanelActionNext];
  [doc performFind:item];
  Check(NSEqualRanges([view selectedRange], NSMakeRange(6, 4)), @"find next");
  [item setTag:NSFindPanelActionShowFindPanel];
  [doc performFind:item];
  id finder = [NSClassFromString(@"GSTextFinder")
    performSelector:@selector(sharedTextFinder)];
  [[finder valueForKey:@"replaceText"] setStringValue:@"gamma"];
  [item setTag:NSFindPanelActionReplaceAll];
  [undo beginUndoGrouping];
  [doc performFind:item];
  [undo endUndoGrouping];
  Check([[view string] isEqual:@"alpha gamma"], @"find panel replace all");
  [undo undo];
  Check([[view string] isEqual:@"alpha beta"], @"replace all undo");
  [[finder valueForKey:@"panel"] orderOut:nil];
  [doc close];
  NSLog(@"Editing checks passed");
}

static void
ListsAndOutput(void)
{
  TestDocument *doc = NewDocument();
  NSTextView *view = [doc firstTextView];
  NSUndoManager *undo = [doc undoManager];
  [undo setGroupsByEvent:NO];
  [undo beginUndoGrouping];
  [view insertText:@"First item\nSecond item\n"];
  [undo endUndoGrouping];
  [view selectAll:nil];
  NSMenuItem *item = AUTORELEASE([[NSMenuItem alloc]
    initWithTitle:@"List" action:NULL keyEquivalent:@""]);
  [item setTag:0];
  [undo beginUndoGrouping];
  [doc specialTextListAction:item];
  [undo endUndoGrouping];
  Check([[view string] isEqual:@"•\tFirst item\n•\tSecond item\n"],
    @"bullet list markers");
  NSAttributedString *expected = AUTORELEASE([[NSAttributedString alloc]
    initWithAttributedString:[doc textStorage]]);
  NSString *path = [directory stringByAppendingPathComponent:@"List.rtf"];
  NSError *error = nil;
  Check([doc writeToURL:[NSURL fileURLWithPath:path] ofType:rtf error:&error],
    @"list save");
  NSAttributedString *loaded = AUTORELEASE([[NSAttributedString alloc]
    initWithPath:path documentAttributes:NULL]);
  Check([[expected string] isEqual:[loaded string]], @"list round trip");
  [undo undo];
  Check([[view string] isEqual:@"First item\nSecond item\n"], @"list undo");
  [undo redo];
  Check([[view string] isEqual:[expected string]], @"list redo");
  [[doc textStorage] setAttributedString:Fixture(YES)];
  [doc textDidChange:nil];
  if (![doc hasMultiplePages]) [doc setTheViewType:nil];
  [[doc layoutManager] glyphRangeForTextContainer:
    [[[doc layoutManager] textContainers] lastObject]];
  NSView *pages = [[doc valueForKey:@"theScrollView"] documentView];
  NSRange range = NSMakeRange(999, 999);
  Check([pages knowsPageRange:&range] && range.location == 1
    && range.length > 1, @"multipage printing starts at page one");
  NSMutableData *pdf = [NSMutableData data];
  NSPrintOperation *operation = [NSPrintOperation PDFOperationWithView:pages
    insideRect:[pages bounds] toData:pdf printInfo:[doc printInfo]];
  [operation setShowsPrintPanel:NO];
  [operation setShowsProgressPanel:NO];
  Check([operation runOperation], @"PDF operation succeeds");
  Check([pdf length] > 100 && memcmp([pdf bytes], "%PDF-", 5) == 0,
    @"PDF output is a PDF, not PostScript");
  [pdf writeToFile:@"/tmp/bean-reliability-output.pdf" atomically:YES];
  NSLog(@"PDF pages expected: %lu", (unsigned long)range.length);
  [doc close];
  NSLog(@"Lists and printing passed");
}

static void
Recovery(NSString *executable)
{
  NSTask *child = AUTORELEASE([[NSTask alloc] init]);
  [child setLaunchPath:executable];
  [child setArguments:[NSArray arrayWithObjects:@"--crash", directory, nil]];
  [child launch];
  [child waitUntilExit];
  Check([child terminationStatus] != 0, @"crash subprocess terminated");
  [TestDocument recoverInterruptedDocuments];
  NSArray *documents = [[NSDocumentController sharedDocumentController]
    documents];
  Check([documents count] == 1, @"one recovered draft");
  MyDocument *doc = [documents objectAtIndex:0];
  CheckContent(Fixture(YES), [doc textStorage]);
  Check([doc fileURL] == nil && [doc isDirty],
    @"recovery opens unsaved and cannot overwrite source");
  [TestDocument recoverInterruptedDocuments];
  Check([documents count] == 1, @"live recovery is not opened twice");
  [doc close];
  Check([[[NSFileManager defaultManager] contentsOfDirectoryAtPath:
    [TestDocument recoveryDirectory] error:NULL] count] == 0,
    @"closing explicitly discards recovery");
  NSLog(@"Crash recovery checks passed");
}

static void
Spelling(void)
{
  NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
  NSRange typo = [checker checkSpellingOfString:@"hello qzxqzxqzx"
    startingAt:0];
  Check(typo.length > 0, @"spell checker finds a misspelling");
  NSLog(@"Spelling checks passed");
}

int
main(int argc, char **argv)
{
  CREATE_AUTORELEASE_POOL(pool);
  alarm(90);
  [[NSProcessInfo processInfo] setProcessName:@"BeanReliabilityTests"];
  [NSApplication sharedApplication];
  if (argc > 1 && strcmp(argv[1], "--spelling") == 0)
    {
      Spelling();
      RELEASE(pool);
      return 0;
    }
  if (argc == 3 && strcmp(argv[1], "--crash") == 0)
    {
      directory = [NSString stringWithUTF8String:argv[2]];
      TestDocument *doc = NewDocument();
      [[doc textStorage] setAttributedString:Fixture(YES)];
      [doc textDidChange:nil];
      NSTimer *timer = [doc valueForKey:@"recoveryTimer"];
      Check(timer != nil, @"untitled draft starts recovery automatically");
      [timer fire];
      Check([[NSFileManager defaultManager] fileExistsAtPath:
        [doc valueForKey:@"recoveryPath"]], @"timer wrote recovery");
      kill(getpid(), SIGKILL);
      return 1;
    }
  directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:directory
    withIntermediateDirectories:YES attributes:nil error:NULL];
  Editing();
  FailedWrites();
  LossWarning();
  FormatsAndBackups();
  RoundTrips();
  ListsAndOutput();
  Recovery([NSString stringWithUTF8String:argv[0]]);
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSLog(@"Reliability checks passed");
  RELEASE(pool);
  return 0;
}
