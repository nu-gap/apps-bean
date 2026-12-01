#import <Cocoa/Cocoa.h>
#import "MyDocument.h"
#include <stdlib.h>
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <string.h>

/* AppKit's isVisible can be YES even when the X window was never mapped. */
static BOOL
InfoPanelIsMapped(Display *display, Window window)
{
  XTextProperty name;
  Window root, parent, *children = NULL;
  unsigned int count, i;
  BOOL mapped = NO;

  if (XGetWMName(display, window, &name) && name.value != NULL)
    {
      if (strcmp((char *)name.value, "Get Info") == 0)
        {
          XWindowAttributes attributes;
          mapped = XGetWindowAttributes(display, window, &attributes)
            && attributes.map_state == IsViewable;
        }
      XFree(name.value);
    }
  if (!mapped && XQueryTree(display, window, &root, &parent,
                            &children, &count))
    {
      for (i = 0; i < count && !mapped; i++)
        mapped = InfoPanelIsMapped(display, children[i]);
      if (children != NULL)
        XFree(children);
    }
  return mapped;
}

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
  Display *display = XOpenDisplay(NULL);
  if (display == NULL)
    abort();
  BOOL mapped = InfoPanelIsMapped(display, DefaultRootWindow(display));
  XCloseDisplay(display);
  if (!mapped)
    {
      // The window manager maps asynchronously. Retry within the watchdog.
      return;
    }
  [timer invalidate];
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
  [NSApp activateIgnoringOtherApps:YES];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow:0.2]];
  if (![document firstTextView])
    abort();
  NSToolbarItem *infoItem = nil;
  NSEnumerator *items = [[[[document valueForKey:@"docWindow"] toolbar]
    items] objectEnumerator];
  NSToolbarItem *item;
  while ((item = [items nextObject]))
    if ([item action] == @selector(getInfoSheet:))
      infoItem = item;
  if (infoItem == nil)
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
      NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.3
        target:self selector:@selector(checkSheet:)
        userInfo:expected repeats:YES];
      [[NSRunLoop currentRunLoop] addTimer:timer
        forMode:NSModalPanelRunLoopMode];
      alarm(5);
      if (![NSApp sendAction:[infoItem action] to:[infoItem target]
                        from:infoItem])
        abort();
      while (!checked)
        [[NSRunLoop currentRunLoop] runUntilDate:
          [NSDate dateWithTimeIntervalSinceNow:0.1]];
      alarm(0);
      if ([[document valueForKey:@"infoSheet"] isVisible]
          || [NSApp modalWindow] != nil)
        {
          NSLog(@"Info sheet remained open after Close");
          abort();
        }
    }
  NSLog(@"Info sheet checks passed");
  [NSApp stop:nil];
}

@end

int
main(void)
{
  CREATE_AUTORELEASE_POOL(pool);
  [NSApplication sharedApplication];
  InfoSheetTest *test = [[InfoSheetTest alloc] init];
  [test performSelector:@selector(run) withObject:nil afterDelay:0.1];
  [NSApp run];
  RELEASE(test);
  RELEASE(pool);
  return 0;
}

