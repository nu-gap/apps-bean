/* Page headers and footers. GPL version 3 or later.
   Copyright (C) 2026 Gregory Casamento <greg.casamento@gmail.com> */
#import "BeanPageDecorations.h"
#import "MyDocument.h"
#include <limits.h>
#include <math.h>

NSString * const BeanPageDecorationsKey = @"BeanPageDecorations";

NSDictionary *BeanPageDecorations(id value)
{
  NSMutableDictionary *result = [NSMutableDictionary dictionary];
  if (![value isKindOfClass:[NSDictionary class]]) return result;
  NSEnumerator *names = [[NSArray arrayWithObjects:@"header", @"footer", nil]
    objectEnumerator];
  NSString *name;
  while ((name = [names nextObject]))
    {
      id entries = [value objectForKey:name];
      NSMutableArray *columns = [NSMutableArray array];
      NSUInteger i;
      for (i = 0; i < 3; i++)
        {
          id entry = [entries isKindOfClass:[NSArray class]]
            && [entries count] > i ? [entries objectAtIndex:i] : @"";
          [columns addObject:[entry isKindOfClass:[NSString class]]
            ? entry : @""];
        }
      [result setObject:columns forKey:name];
    }
  id number = [value objectForKey:@"start"];
  NSInteger start = [number respondsToSelector:@selector(integerValue)]
    ? [number integerValue] : 1;
  [result setObject:[NSNumber numberWithInteger:MAX(1, MIN(INT_MAX, start))]
    forKey:@"start"];
  return result;
}

BOOL BeanHasPageDecorations(NSDictionary *value)
{
  NSDictionary *settings = BeanPageDecorations(value);
  NSEnumerator *names = [[NSArray arrayWithObjects:@"header", @"footer", nil]
    objectEnumerator];
  NSString *name;
  while ((name = [names nextObject]))
    {
      NSEnumerator *columns = [[settings objectForKey:name] objectEnumerator];
      NSString *column;
      while ((column = [columns nextObject])) if ([column length]) return YES;
    }
  return NO;
}

NSString *BeanPageText(NSString *value, NSInteger page, NSInteger total)
{
  return [[value stringByReplacingOccurrencesOfString:@"{page}"
    withString:[NSString stringWithFormat:@"%ld", (long)page]]
    stringByReplacingOccurrencesOfString:@"{pages}"
    withString:[NSString stringWithFormat:@"%ld", (long)total]];
}

void BeanDrawPageDecorations(NSPrintInfo *info, NSRect page,
                             NSInteger index, NSInteger total)
{
  NSDictionary *settings = BeanPageDecorations([[info dictionary]
    objectForKey:BeanPageDecorationsKey]);
  CGFloat width = (page.size.width - [info leftMargin]
    - [info rightMargin]) / 3;
  NSInteger number = MAX(1, [[settings objectForKey:@"start"] integerValue]);
  NSUInteger row, column;
  for (row = 0; row < 2; row++)
    {
      NSArray *columns = [settings objectForKey:row ? @"footer" : @"header"];
      CGFloat margin = row ? [info bottomMargin] : [info topMargin];
      CGFloat offset = MIN(24, MAX(0, margin / 3));
      CGFloat height = MAX(0, margin - offset - 6);
      CGFloat y = NSMinY(page) + offset;
      for (column = 0; column < [columns count]; column++)
        {
          NSMutableParagraphStyle *style = AUTORELEASE(
            [[NSMutableParagraphStyle alloc] init]);
          [style setAlignment:column == 0 ? NSLeftTextAlignment
            : column == 1 ? NSCenterTextAlignment : NSRightTextAlignment];
          NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSFont fontWithName:@"DejaVu Sans" size:10]
              ?: [NSFont systemFontOfSize:10], NSFontAttributeName,
            [NSColor blackColor], NSForegroundColorAttributeName,
            style, NSParagraphStyleAttributeName, nil];
          NSString *rendered = BeanPageText([columns objectAtIndex:column],
            number + index, total);
          if (row)
            {
              NSRect measured = [rendered boundingRectWithSize:
                NSMakeSize(MAX(1, width), height)
                options:NSStringDrawingUsesLineFragmentOrigin
                attributes:attributes];
              y = NSMaxY(page) - offset
                - MIN(height, ceil(measured.size.height));
            }
          NSRect area = NSMakeRect(NSMinX(page) + [info leftMargin]
            + column * width, y, width, height);
          if (width > 0 && height > 0)
            [rendered drawInRect:area withAttributes:attributes];
        }
    }
}

void BeanWritePageDecorations(NSDictionary *value, NSFileWrapper *wrapper)
{
  if (![wrapper isDirectory] || !BeanHasPageDecorations(value)) return;
  NSData *data = [NSPropertyListSerialization dataFromPropertyList:
    BeanPageDecorations(value) format:NSPropertyListXMLFormat_v1_0
    errorDescription:NULL];
  [wrapper addRegularFileWithContents:data
    preferredFilename:@"BeanPageDecorations.plist"];
}

NSDictionary *BeanReadPageDecorations(NSFileWrapper *wrapper)
{
  NSFileWrapper *file = [[wrapper fileWrappers]
    objectForKey:@"BeanPageDecorations.plist"];
  if (![file isRegularFile]) return nil;
  id value = [NSPropertyListSerialization propertyListFromData:
    [file regularFileContents] mutabilityOption:NSPropertyListImmutable
    format:NULL errorDescription:NULL];
  return BeanPageDecorations(value);
}

static NSTextField *Label(NSView *view, NSString *text, NSRect rect)
{
  NSTextField *field = AUTORELEASE([[NSTextField alloc] initWithFrame:rect]);
  [field setStringValue:text];
  [field setEditable:NO]; [field setSelectable:NO];
  [field setBordered:NO]; [field setDrawsBackground:NO];
  [view addSubview:field];
  return field;
}

@interface MyDocument (BeanPageDecorations)

- (void)setBeanPageDecorations:(NSDictionary *)settings;
- (IBAction)editPageDecorations:(id)sender;
- (IBAction)finishPageDecorations:(id)sender;
- (IBAction)insertPageField:(id)sender;

@end

@implementation MyDocument (BeanPageDecorations)

- (void)setBeanPageDecorations:(NSDictionary *)settings
{
  NSDictionary *previous = [[[self printInfo] dictionary]
    objectForKey:BeanPageDecorationsKey];
  [[[self undoManager] prepareWithInvocationTarget:self]
    setBeanPageDecorations:previous ?: [NSDictionary dictionary]];
  [[self undoManager] setActionName:@"Headers and Footers"];
  [[[self printInfo] dictionary] setObject:BeanPageDecorations(settings)
    forKey:BeanPageDecorationsKey];
  [self printInfoUpdated];
  [self doForegroundLayoutToCharacterIndex:INT_MAX];
  [self setDocEdited:YES];
  [self updateChangeCount:NSChangeDone];
}

- (IBAction)finishPageDecorations:(id)sender
{
  [NSApp stopModalWithCode:[sender tag]];
}

- (IBAction)insertPageField:(id)sender
{
  NSPanel *panel = (NSPanel *)[sender window];
  id editor = [panel firstResponder];
  if ([editor isKindOfClass:[NSTextView class]])
    {
      id field = [editor delegate];
      if ([field isKindOfClass:[NSTextField class]]
          && [field tag] >= 100 && [field tag] < 106)
        [editor insertText:[sender tag] == 1 ? @"{page}" : @"{pages}"];
    }
}

- (IBAction)editPageDecorations:(id)sender
{
  NSPanel *panel = [[NSPanel alloc]
    initWithContentRect:NSMakeRect(0, 0, 660, 330)
    styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
  [panel setTitle:@"Headers, Footers and Page Numbers"];
  [panel setReleasedWhenClosed:NO];
  NSView *view = [panel contentView];
  NSDictionary *settings = BeanPageDecorations([[[self printInfo] dictionary]
    objectForKey:BeanPageDecorationsKey] ?: [NSDictionary dictionary]);
  NSMutableArray *fields = [NSMutableArray array];
  NSArray *titles = [NSArray arrayWithObjects:
    @"Left", @"Center", @"Right", nil];
  NSUInteger row, column;
  for (column = 0; column < 3; column++)
    Label(view, [titles objectAtIndex:column],
      NSMakeRect(100 + column * 180, 290, 170, 22));
  for (row = 0; row < 2; row++)
    {
      Label(view, row ? @"Footer" : @"Header",
        NSMakeRect(15, 245 - row * 65, 80, 22));
      NSArray *values = [settings objectForKey:row ? @"footer" : @"header"];
      for (column = 0; column < 3; column++)
        {
          NSTextField *field = AUTORELEASE([[NSTextField alloc]
            initWithFrame:NSMakeRect(100 + column * 180, 230 - row * 65,
              170, 45)]);
          [field setStringValue:[values objectAtIndex:column]];
          [field setTag:100 + row * 3 + column];
          [view addSubview:field]; [fields addObject:field];
        }
    }
  Label(view, @"Use {page} for the page number and {pages} for the page count.",
    NSMakeRect(15, 128, 630, 24));
  Label(view, @"Example: Page {page} of {pages}. Leave fields blank to remove.",
    NSMakeRect(15, 102, 630, 24));
  Label(view, @"Start numbering at:", NSMakeRect(15, 65, 155, 24));
  NSTextField *start = AUTORELEASE([[NSTextField alloc]
    initWithFrame:NSMakeRect(175, 65, 65, 24)]);
  [start setIntegerValue:[[settings objectForKey:@"start"] integerValue]];
  [view addSubview:start];
  for (column = 0; column < 2; column++)
    {
      NSButton *button = AUTORELEASE([[NSButton alloc]
        initWithFrame:NSMakeRect(295 + column * 175, 62, 170, 30)]);
      [button setTitle:column ? @"Insert Page Count" : @"Insert Page Number"];
      [button setTag:column + 1]; [button setTarget:self];
      [button setAction:@selector(insertPageField:)];
      [view addSubview:button];
    }
  for (column = 0; column < 2; column++)
    {
      NSButton *button = AUTORELEASE([[NSButton alloc]
        initWithFrame:NSMakeRect(445 + column * 100, 15, 95, 30)]);
      [button setTitle:column ? @"Apply" : @"Cancel"];
      [button setTag:column]; [button setTarget:self];
      [button setAction:@selector(finishPageDecorations:)];
      [button setKeyEquivalent:column ? @"\r" : @"\e"];
      [view addSubview:button];
    }
  [panel center];
  [panel makeFirstResponder:[fields objectAtIndex:4]];
  if ([NSApp runModalForWindow:panel] == 1)
    {
      [panel makeFirstResponder:panel];
      NSMutableDictionary *result = [NSMutableDictionary dictionary];
      for (row = 0; row < 2; row++)
        {
          NSMutableArray *values = [NSMutableArray array];
          for (column = 0; column < 3; column++)
            [values addObject:[[fields objectAtIndex:row * 3 + column]
              stringValue]];
          [result setObject:values forKey:row ? @"footer" : @"header"];
        }
      [result setObject:[NSNumber numberWithInteger:
        MAX(1, [start integerValue])]
        forKey:@"start"];
      [self setBeanPageDecorations:result];
      if (![self hasMultiplePages]) [self setTheViewType:nil];
    }
  [panel orderOut:nil]; RELEASE(panel);
}

@end

void BeanInstallPageDecorationsMenu(void)
{
  NSMenu *main = [NSApp mainMenu];
  NSMenu *menu = [[main itemWithTitle:@"Format"] submenu];
  if (!menu) menu = [[main itemWithTitle:@"File"] submenu];
  if (!menu) menu = main;
  NSMenuItem *item = AUTORELEASE([[NSMenuItem alloc]
    initWithTitle:@"Headers, Footers and Page Numbers…"
    action:@selector(editPageDecorations:) keyEquivalent:@""]);
  [menu addItem:item];
}
