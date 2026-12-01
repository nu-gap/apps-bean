#import <Cocoa/Cocoa.h>
#import "MyDocument.h"
#include <math.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *type = @"Rich Text with Graphics Document (.rtfd)";

static void
FailOnException(NSException *exception)
{
  NSLog(@"Unexpected exception: %@", exception);
  abort();
}

static NSArray *
LayoutSnapshot(MyDocument *document)
{
  NSLayoutManager *layout = [[document firstTextView] layoutManager];
  NSMutableArray *result = [NSMutableArray array];
  NSUInteger i;
  for (i = 0; i < [[layout textContainers] count]; i++)
    {
      NSTextContainer *container = [[layout textContainers] objectAtIndex:i];
      NSRange range = [layout glyphRangeForTextContainer:container];
      [result addObject:[NSValue valueWithRange:range]];
      [result addObject:[NSValue valueWithRect:
        [layout usedRectForTextContainer:container]]];
    }
  return result;
}

static MyDocument *
OpenDocument(NSString *path)
{
  NSError *error = nil;
  MyDocument *document = [[MyDocument alloc]
    initWithContentsOfURL:[NSURL fileURLWithPath:path]
    ofType:type error:&error];
  if (document == nil)
    {
      NSLog(@"Open failed: %@", error);
      abort();
    }
  [document makeWindowControllers];
  [document showWindows];
  [[[document firstTextView] layoutManager]
    glyphRangeForTextContainer:[[document firstTextView] textContainer]];
  return document;
}

static void
CheckSettings(MyDocument *document, NSDictionary *expected, NSRect textFrame,
              NSSize windowSize)
{
  NSDictionary *actual = [document fileDictionary];
  NSEnumerator *keys = [expected keyEnumerator];
  NSString *key;
  while ((key = [keys nextObject]))
    {
      id value = [actual objectForKey:key];
      id wanted = [expected objectForKey:key];
      BOOL matches = [value isEqual:wanted];
      if ([wanted isKindOfClass:[NSNumber class]])
        matches = fabs([value doubleValue] - [wanted doubleValue]) < 0.1;
      if (!matches)
        {
          NSLog(@"%@ changed from %@ to %@", key, wanted, value);
          abort();
        }
    }
  if (!NSEqualRects([[document firstTextView] frame], textFrame)
      || !NSEqualSizes([[document valueForKey:@"docWindow"] frame].size,
                      windowSize))
    {
      NSLog(@"View geometry changed: %@, %@ (expected %@, %@)",
        NSStringFromRect([[document firstTextView] frame]),
        NSStringFromSize([[document valueForKey:@"docWindow"] frame].size),
        NSStringFromRect(textFrame), NSStringFromSize(windowSize));
      abort();
    }
}

int
main(int argc, char **argv)
{
  CREATE_AUTORELEASE_POOL(pool);
  [NSApplication sharedApplication];
  NSSetUncaughtExceptionHandler(FailOnException);
  alarm(30);
  NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:directory
    withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *source = [directory stringByAppendingPathComponent:@"Source.rtfd"];
  NSDictionary *settings = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSValue valueWithSize:NSMakeSize(620, 840)], NSPaperSizeDocumentAttribute,
    [NSNumber numberWithDouble:60], NSLeftMarginDocumentAttribute,
    [NSNumber numberWithDouble:80], NSRightMarginDocumentAttribute,
    [NSNumber numberWithDouble:45], NSTopMarginDocumentAttribute,
    [NSNumber numberWithDouble:65], NSBottomMarginDocumentAttribute,
    [NSValue valueWithSize:NSMakeSize(770, 845)], NSViewSizeDocumentAttribute,
    [NSNumber numberWithInt:119], NSViewZoomDocumentAttribute,
    [NSNumber numberWithInt:2], NSViewModeDocumentAttribute, nil];
  NSMutableParagraphStyle *style =
    AUTORELEASE([[NSMutableParagraphStyle alloc] init]);
  [style setLineHeightMultiple:1.5];
  [style setParagraphSpacingBefore:6];
  NSDictionary *textAttributes = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSFont systemFontOfSize:12], NSFontAttributeName,
    style, NSParagraphStyleAttributeName, nil];
  NSAttributedString *text = AUTORELEASE([[NSAttributedString alloc]
    initWithString:@"Round trips must preserve page margins and line wrapping. "
      @"This paragraph should occupy the same space after every reload."
    attributes:textAttributes]);
  NSFileWrapper *wrapper = [text RTFDFileWrapperFromRange:
    NSMakeRange(0, [text length]) documentAttributes:settings];
  if (![wrapper writeToFile:source atomically:YES updateFilenames:YES])
    abort();
  if (argc > 1)
    source = [NSString stringWithUTF8String:argv[1]];
  MyDocument *document = OpenDocument(source);
  if (argc == 1)
    CheckSettings(document, settings, [[document firstTextView] frame],
      [[document valueForKey:@"docWindow"] frame].size);
  NSArray *originalLayout = [LayoutSnapshot(document) copy];
  NSDictionary *first = [document fileDictionary];
  NSMutableDictionary *expected = [NSMutableDictionary dictionary];
  NSEnumerator *keys = [settings keyEnumerator];
  NSString *key;
  while ((key = [keys nextObject]))
    [expected setObject:[first objectForKey:key] forKey:key];
  NSRect textFrame = [[document firstTextView] frame];
  NSSize windowSize = [[document valueForKey:@"docWindow"] frame].size;
  NSString *originalText = [[[document firstTextView] string] copy];
  int iteration;
  for (iteration = 0; iteration < 3; iteration++)
    {
      NSString *path = [directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"Reload-%d.rtfd", iteration]];
      NSError *error = nil;
      if (![document writeToURL:[NSURL fileURLWithPath:path]
                         ofType:type error:&error])
        abort();
      document = OpenDocument(path);
      CheckSettings(document, expected, textFrame, windowSize);
      if (![LayoutSnapshot(document) isEqual:originalLayout])
        {
          NSLog(@"Line wrapping or pagination changed after reload");
          abort();
        }
      if (![[[document firstTextView] string] isEqualToString:originalText])
        abort();
    }
  NSLog(@"Document save/reload layout checks passed");
  RELEASE(originalText);
  RELEASE(originalLayout);
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  alarm(0);
  RELEASE(pool);
  return 0;
}

