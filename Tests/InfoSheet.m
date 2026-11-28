#import <Cocoa/Cocoa.h>
#import "MyDocument.h"
#include <stdlib.h>
#include <unistd.h>

@interface MyDocument (InfoSheetTestActions)

- (IBAction)closeInfoSheet:(id)sender;

@end

@interface InfoSheetTest : NSObject
{
  MyDocument *document;
  BOOL checked;
}

- (void)checkSheet:(NSTimer *)timer;
- (void)run;

@end

@implementation InfoSheetTest

- (void)checkSheet:(NSTimer *)timer
{
  NSDictionary *expected = [timer userInfo];
  NSWindow *sheet = [document valueForKey:@"infoSheet"];
  NSEnumerator *keys = [expected keyEnumerator];
  NSString *key;

  if (![sheet isVisible])
    abort();
  while ((key = [keys nextObject]))
    {
      int actual = [[document valueForKey:key] intValue];
      if (actual != [[expected objectForKey:key] intValue])
        {
          NSLog(@"%@: got %d, expected %@", key, actual,
                [expected objectForKey:key]);
          abort();
        }
    }
  [[document valueForKey:@"doAutosaveTextField"] setIntValue:5];
  [document closeInfoSheet:nil];
  checked = YES;
}

- (void)run
{
  NSArray *strings = [NSArray arrayWithObjects:@"", @"Hello world",
    @"One\nTwo", @"One\n\nTwo", @"\n\n", @"\nOne\n\nTwo\n", nil];
  int paragraphs[] = {0, 1, 2, 2, 0, 2};
  int returns[] = {0, 0, 1, 2, 2, 4};
  NSUInteger i;

  document = [[MyDocument alloc] init];
  [document makeWindowControllers];
  [document showWindows];
  if (![document firstTextView])
    abort();
  for (i = 0; i < [strings count]; i++)
    {
      NSString *string = [strings objectAtIndex:i];
      NSDictionary *expected = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:paragraphs[i]], @"paragraphCountField",
        [NSNumber numberWithInt:returns[i]], @"lineCountField",
        [NSNumber numberWithUnsignedInteger:[string length]],
        @"charCountField", nil];
      [[[document firstTextView] textStorage] setAttributedString:
        AUTORELEASE([[NSAttributedString alloc] initWithString:string])];
      [[document firstTextView] setSelectedRange:NSMakeRange(0, 0)];
      checked = NO;
      NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.1
        target:self selector:@selector(checkSheet:)
        userInfo:expected repeats:NO];
      [[NSRunLoop currentRunLoop] addTimer:timer
        forMode:NSModalPanelRunLoopMode];
      alarm(5);
      [document getInfoSheet:nil];
      while (!checked)
        [[NSRunLoop currentRunLoop] runUntilDate:
          [NSDate dateWithTimeIntervalSinceNow:0.1]];
      alarm(0);
      // GNUstep's beginSheet returns after the modal loop ends.
      [[document valueForKey:@"infoSheet"] orderOut:nil];
    }
  NSLog(@"Info sheet checks passed");
}

@end

int
main(void)
{
  CREATE_AUTORELEASE_POOL(pool);
  [NSApplication sharedApplication];
  InfoSheetTest *test = [[InfoSheetTest alloc] init];
  [test run];
  RELEASE(test);
  RELEASE(pool);
  return 0;
}

