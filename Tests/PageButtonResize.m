#import <Cocoa/Cocoa.h>
#import "JHScrollView.h"
#include <math.h>
#include <stdlib.h>

#ifndef GNUSTEP
#define RELEASE(object) [(object) release]
#endif

static void
CheckAlignment(JHScrollView *scroll, NSButton *button)
{
  NSScroller *scroller = [scroll verticalScroller];
  NSRect frame = [[button superview] convertRect:[scroller frame]
                                       fromView:[scroller superview]];
  if (fabs(NSMinX([button frame]) - NSMinX(frame)) > 0.5)
    {
      NSLog(@"Button drifted: %@; scroller: %@",
            NSStringFromRect([button frame]), NSStringFromRect(frame));
      exit(1);
    }
}

static void
CheckResize(BOOL buttonsFirst)
{
  NSView *parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 791, 752)];
  NSScrollView *original = [[NSScrollView alloc]
    initWithFrame:NSMakeRect(0, 18, 791, 734)];
  [original setHasVerticalScroller:YES];
  [original setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  // Exercise the nib initialization path used by the application.
  NSData *data = [NSKeyedArchiver archivedDataWithRootObject:original];
  NSKeyedUnarchiver *decoder = [[NSKeyedUnarchiver alloc]
    initForReadingWithData:data];
  [decoder setClass:[JHScrollView class] forClassName:@"NSScrollView"];
  JHScrollView *scroll = [decoder decodeObjectForKey:@"root"];
  NSButton *up = [[NSButton alloc] initWithFrame:NSMakeRect(775, 35, 16, 20)];
  NSButton *down = [[NSButton alloc] initWithFrame:NSMakeRect(775, 17, 16, 20)];
  [up setAutoresizingMask:NSViewMinXMargin];
  [down setAutoresizingMask:NSViewMinXMargin];
  if (!buttonsFirst)
    [parent addSubview:scroll];
  [parent addSubview:up];
  [parent addSubview:down];
  if (buttonsFirst)
    [parent addSubview:scroll];
  [scroll setPageUpButton:up pageDownButton:down];
  [scroll tile];
  CheckAlignment(scroll, up);
  CheckAlignment(scroll, down);

  int i;
  for (i = 0; i < 12; i++)
    {
      [scroll setHasHorizontalScroller:(i % 2 == 0)];
      [scroll setHasVerticalRuler:YES];
      [scroll setRulersVisible:(i % 3 == 0)];
      [parent setFrameSize:NSMakeSize(i % 2 ? 640 : 1100,
                                     i % 3 ? 900 : 500)];
      // No corrective tile call: check the result of parent autoresizing.
      CheckAlignment(scroll, up);
      CheckAlignment(scroll, down);
      if ([up frame].origin.y != 35 || [down frame].origin.y != 17)
        exit(2);
    }
  RELEASE(up);
  RELEASE(down);
  RELEASE(parent);
  [decoder finishDecoding];
  RELEASE(decoder);
  RELEASE(original);
}

int
main(void)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  [NSApplication sharedApplication];
  CheckResize(NO);
  CheckResize(YES);
  NSLog(@"Page button resize checks passed");
  RELEASE(pool);
  return 0;
}

