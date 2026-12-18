/* Rich document authoring on GNUstep. GPL version 3 or later.
   Copyright (C) 2026 Gregory Casamento <greg.casamento@gmail.com> */
#import "BeanAuthoring.h"
#import "BeanTableLayout.h"
#import "BeanPageDecorations.h"

void
BeanInstallAuthoringMenu(void)
{
  NSMenu *main = [NSApp mainMenu];
  NSMenu *format = [[main itemWithTitle:@"Format"] submenu] ?: main;
  [format addItem:[NSMenuItem separatorItem]];
  NSMenu *styles
      = AUTORELEASE([[NSMenu alloc] initWithTitle:@"Paragraph Style"]);
  [format setSubmenu:styles
             forItem:[format addItemWithTitle:@"Paragraph Style"
                                       action:NULL
                                keyEquivalent:@""]];
  NSInteger level;
  for (level = 0; level <= 9; level++)
    {
      NSString *title
          = level ? [NSString stringWithFormat:@"Heading %ld", (long)level]
                  : @"Body Text";
      [[styles addItemWithTitle:title
                         action:@selector(applyHeading:)
                  keyEquivalent:@""] setTag:level];
    }
  [styles addItem:[NSMenuItem separatorItem]];
  [styles addItemWithTitle:@"Number Headings"
                    action:@selector(numberHeadings:)
             keyEquivalent:@""];
  [styles addItemWithTitle:@"Right Tab with Dot Leader"
                    action:@selector(applyDotLeader:)
             keyEquivalent:@""];
  [format addItemWithTitle:@"Insert Table of Contents"
                    action:@selector(insertContents:)
             keyEquivalent:@""];
  [format addItemWithTitle:@"Update Table of Contents"
                    action:@selector(updateContents:)
             keyEquivalent:@""];
  // Replace the Cocoa table panel item in the shared nib.
  id<NSMenuItem> table = [format itemWithTitle:@"Table…"];
  if (table)
    {
      [table setTitle:@"Insert Table…"];
      [table setTarget:nil];
      [table setAction:@selector(insertBeanTable:)];
    }
  else
    [format addItemWithTitle:@"Insert Table…"
                      action:@selector(insertBeanTable:)
               keyEquivalent:@""];
}

static NSInteger
Role(NSAttributedString *text, NSUInteger i)
{
  return i < [text length] ? [[text attribute:BeanOutlineAttribute
                                        atIndex:i
                                 effectiveRange:NULL] integerValue]
                           : 0;
}

static BOOL
Editable(NSTextView *view)
{
  return [view isEditable] && [view isRichText];
}

static NSDictionary *
Body(void)
{
  return [NSDictionary
      dictionaryWithObjectsAndKeys:[NSFont userFontOfSize:12],
                                   NSFontAttributeName,
                                   [NSParagraphStyle defaultParagraphStyle],
                                   NSParagraphStyleAttributeName, nil];
}

static CGFloat
Width(MyDocument *doc)
{
  NSPrintInfo *info = [doc printInfo];
  return MAX(36,
             [info paperSize].width - [info leftMargin] - [info rightMargin]);
}

static NSTextTab *
LeaderTab(MyDocument *doc)
{
  return AUTORELEASE([[NSTextTab alloc]
      initWithTextAlignment:NSRightTextAlignment
                   location:Width(doc)
                    options:[NSDictionary
                                dictionaryWithObject:@"dot"
                                              forKey:BeanTabLeaderOption]]);
}

static NSParagraphStyle *
LeaderStyle(NSParagraphStyle *original, NSTextTab *tab)
{
  NSMutableParagraphStyle *style = AUTORELEASE(
      [(original ? original
                 : [NSParagraphStyle defaultParagraphStyle]) mutableCopy]);
  [style setTabStops:[NSArray arrayWithObject:tab]];
  return style;
}

@implementation MyDocument (BeanAuthoring)

- (IBAction)applyDotLeader:(id)sender
{
  NSTextView *view = [self firstTextView];
  if (!Editable(view))
    return;
  NSTextTab *tab = LeaderTab(self);
  NSRange selection = [view selectedRange];
  NSRange range = [[view string] paragraphRangeForRange:selection];
  if (!range.length)
    {
      NSMutableDictionary *attrs = [NSMutableDictionary
          dictionaryWithDictionary:[view typingAttributes]];
      [attrs
          setObject:LeaderStyle(
                        [attrs objectForKey:NSParagraphStyleAttributeName], tab)
             forKey:NSParagraphStyleAttributeName];
      [view setTypingAttributes:attrs];
      return;
    }
  NSMutableAttributedString *replacement = AUTORELEASE(
      [[[view textStorage] attributedSubstringFromRange:range] mutableCopy]);
  NSUInteger i = 0;
  while (i < range.length)
    {
      NSRange run;
      NSParagraphStyle *original =
          [replacement attribute:NSParagraphStyleAttributeName
                         atIndex:i
                  effectiveRange:&run];
      [replacement addAttribute:NSParagraphStyleAttributeName
                          value:LeaderStyle(original, tab)
                          range:run];
      i = NSMaxRange(run);
    }
  [view setSelectedRange:range];
  [view insertText:replacement];
  [view setSelectedRange:selection];
  [[self undoManager] setActionName:@"Right Tab with Dot Leader"];
}

- (void)finishHeadingIfNeeded
{
  NSTextView *view = [self firstTextView];
  NSUInteger i = [view selectedRange].location;
  NSTextStorage *text = [view textStorage];
  if (i && i <= [text length] && [[text string] characterAtIndex:i - 1] == '\n'
      && Role(text, i - 1) > 0
      && (i == [text length] || [[text string] characterAtIndex:i] == '\n')
      && ![text attribute:BeanTableCellsAttribute
                  atIndex:i - 1
           effectiveRange:NULL])
    [view setTypingAttributes:Body()];
}

- (IBAction)applyHeading:(id)sender
{
  NSTextView *view = [self firstTextView];
  if (!Editable(view))
    return;
  NSInteger level = [sender tag];
  NSRange selection = [view selectedRange];
  NSRange range = [[view string] paragraphRangeForRange:selection];
  NSMutableDictionary *style =
      [NSMutableDictionary dictionaryWithDictionary:Body()];
  if (level)
    {
      NSMutableParagraphStyle *paragraph
          = AUTORELEASE([[NSMutableParagraphStyle alloc] init]);
      [paragraph setParagraphSpacingBefore:10];
      [paragraph setParagraphSpacing:5];
      [style setObject:paragraph forKey:NSParagraphStyleAttributeName];
      [style setObject:[NSNumber numberWithInteger:level]
                forKey:BeanOutlineAttribute];
      [style setObject:[NSFont boldSystemFontOfSize:MAX(12, 24 - level * 2)]
                forKey:NSFontAttributeName];
    }
  if (range.length)
    {
      NSMutableAttributedString *replacement = AUTORELEASE([[[view textStorage]
          attributedSubstringFromRange:range] mutableCopy]);
      NSRange all = NSMakeRange(0, range.length);
      [replacement removeAttribute:BeanOutlineAttribute range:all];
      [replacement addAttributes:style range:all];
      [view setSelectedRange:range];
      [view insertText:replacement];
      [view setSelectedRange:selection];
      [[self undoManager] setActionName:level ? @"Heading" : @"Body Text"];
    }
  if (!selection.length)
    {
      NSMutableDictionary *typing = [NSMutableDictionary
          dictionaryWithDictionary:[view typingAttributes]];
      [typing removeObjectForKey:BeanOutlineAttribute];
      [typing addEntriesFromDictionary:style];
      [view setTypingAttributes:typing];
    }
}

// Like Bean's numbered lists, labels are editable text. Only replace a
// decimal outline label followed by a tab, the delimiter written here.
- (IBAction)numberHeadings:(id)sender
{
  NSTextView *view = [self firstTextView];
  if (!Editable(view))
    return;
  NSTextStorage *text = [view textStorage];
  NSUInteger counts[9] = { 0 };
  NSUInteger i = 0;
  NSMutableArray *ranges = [NSMutableArray array];
  NSMutableArray *labels = [NSMutableArray array];
  while (i < [text length])
    {
      NSRange range = [[text string] paragraphRangeForRange:NSMakeRange(i, 0)];
      i = NSMaxRange(range);
      NSInteger level = Role(text, range.location);
      if (level < 1 || level > 9)
        continue;
      NSString *title = [[text string] substringWithRange:range];
      if (![[title stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]]
              length])
        continue;
      NSInteger j;
      counts[level - 1]++;
      for (j = level; j < 9; j++)
        counts[j] = 0;
      NSMutableString *label = [NSMutableString string];
      for (j = 0; j < level; j++)
        if (counts[j])
          [label appendFormat:@"%@%lu", [label length] ? @"." : @"",
                              (unsigned long)counts[j]];
      [label appendString:@"\t"];
      if ([title hasPrefix:label])
        continue;
      NSUInteger n = [title rangeOfString:@"\t"].location;
      range.length = 0;
      if (n != NSNotFound && n > 0)
        {
          NSScanner *scanner =
              [NSScanner scannerWithString:[title substringToIndex:n]];
          [scanner setCharactersToBeSkipped:nil];
          while ([scanner
              scanCharactersFromSet:[NSCharacterSet decimalDigitCharacterSet]
                         intoString:NULL])
            {
              if ([scanner isAtEnd])
                {
                  range.length = n + 1;
                  break;
                }
              if (![scanner scanString:@"." intoString:NULL])
                break;
            }
        }
      NSMutableDictionary *attrs = [NSMutableDictionary
          dictionaryWithDictionary:[text attributesAtIndex:range.location
                                            effectiveRange:NULL]];
      [attrs removeObjectForKey:NSAttachmentAttributeName];
      [attrs removeObjectForKey:NSLinkAttributeName];
      [ranges addObject:[NSValue valueWithRange:range]];
      [labels addObject:AUTORELEASE([[NSAttributedString alloc]
                            initWithString:label
                                attributes:attrs])];
    }
  if (![ranges count])
    return;
  [[self undoManager] beginUndoGrouping];
  for (i = [ranges count]; i > 0; i--)
    {
      [view setSelectedRange:[[ranges objectAtIndex:i - 1] rangeValue]];
      [view insertText:[labels objectAtIndex:i - 1]];
    }
  [[self undoManager] setActionName:@"Number Headings"];
  [[self undoManager] endUndoGrouping];
}

// Paginate a private copy so provisional entries never enter the document
// or its undo history. Use the same typesetter and margins as page view.
- (NSAttributedString *)beanContentsForText:(NSAttributedString *)source
{
  NSTextStorage *text
      = AUTORELEASE([[NSTextStorage alloc] initWithAttributedString:source]);
  NSLayoutManager *manager = AUTORELEASE([[NSLayoutManager alloc] init]);
  [manager setTypesetter:AUTORELEASE([[BeanTypesetter alloc] init])];
  [text addLayoutManager:manager];
  NSPrintInfo *info = [self printInfo];
  NSSize size
      = NSMakeSize(Width(self), [info paperSize].height - [info topMargin] -
                                    [info bottomMargin]);
  NSRange laid = NSMakeRange(0, 0);
  NSDictionary *settings = BeanPageDecorations(
      [[[self printInfo] dictionary] objectForKey:BeanPageDecorationsKey]);
  NSInteger start = MAX(1, [[settings objectForKey:@"start"] integerValue]);
  NSUInteger page = 0;
  NSMutableAttributedString *result
      = AUTORELEASE([[NSMutableAttributedString alloc] init]);
  NSTextTab *tab = LeaderTab(self);
  NSUInteger i = 0;
  while (i < [text length])
    {
      NSRange range = [[text string] paragraphRangeForRange:NSMakeRange(i, 0)];
      i = NSMaxRange(range);
      NSInteger level = Role(text, range.location);
      if (level <= 0)
        continue;
      NSString *title = [[text string] substringWithRange:range];
      title = [title stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      title = [title stringByReplacingOccurrencesOfString:@"\t"
                                               withString:@" "];
      title = [title stringByReplacingOccurrencesOfString:@"\f"
                                               withString:@" "];
      if (![title length])
        continue;
      NSUInteger index = range.location;
      while (index + 1 < i && [[text string] characterAtIndex:index] == '\f')
        index++;
      NSRange glyph = [manager glyphRangeForCharacterRange:NSMakeRange(index, 1)
                                      actualCharacterRange:NULL];
      while (glyph.location >= NSMaxRange(laid))
        {
          NSTextContainer *container = AUTORELEASE(
              [[NSTextContainer alloc] initWithContainerSize:size]);
          [container setLineFragmentPadding:0];
          [manager addTextContainer:container];
          NSRange next = [manager glyphRangeForTextContainer:container];
          if (!next.length || next.location == NSNotFound
              || NSMaxRange(next) <= NSMaxRange(laid))
            return nil;
          laid = next;
          page++;
        }
      NSMutableParagraphStyle *p
          = AUTORELEASE([[NSMutableParagraphStyle alloc] init]);
      [p setTabStops:[NSArray arrayWithObject:tab]];
      [p setFirstLineHeadIndent:(level - 1) * 14];
      [p setHeadIndent:[p firstLineHeadIndent]];
      [p setParagraphSpacing:4];
      NSString *entry = [NSString
          stringWithFormat:@"%@\t%ld\n", title, (long)(start + page - 1)];
      NSFont *font = level == 1 ? [NSFont boldSystemFontOfSize:12]
                                : [NSFont userFontOfSize:12];
      NSDictionary *attrs = [NSDictionary
          dictionaryWithObjectsAndKeys:[NSNumber numberWithInteger:-level],
                                       BeanOutlineAttribute, p,
                                       NSParagraphStyleAttributeName, font,
                                       NSFontAttributeName, nil];
      [result appendAttributedString:AUTORELEASE([[NSAttributedString alloc]
                                         initWithString:entry
                                             attributes:attrs])];
    }
  return result;
}

- (void)writeContents:(BOOL)update
{
  NSTextView *view = [self firstTextView];
  if (!Editable(view))
    return;
  NSTextStorage *text = [self textStorage];
  NSRange target = [[text string] paragraphRangeForRange:[view selectedRange]];
  target.length = 0;
  if (update)
    {
      NSUInteger i = 0;
      while (i < [text length] && Role(text, i) >= 0)
        i = NSMaxRange(
            [[text string] paragraphRangeForRange:NSMakeRange(i, 0)]);
      target.location = i;
      while (i < [text length] && Role(text, i) < 0)
        i = NSMaxRange(
            [[text string] paragraphRangeForRange:NSMakeRange(i, 0)]);
      target.length = i - target.location;
      if (!target.length)
        {
          NSRunAlertPanel(@"No Table of Contents",
                          @"Use Insert Table of Contents first.", @"OK", nil,
                          nil);
          return;
        }
    }
  if (target.location < [text length] &&
      [text attribute:BeanTableCellsAttribute
                 atIndex:target.location
          effectiveRange:NULL])
    {
      NSBeep();
      return;
    }
  NSMutableAttributedString *draft = AUTORELEASE([text mutableCopy]);
  NSRange provisional = target;
  NSAttributedString *contents = nil;
  // Inserting entries may push headings to a later page. Repeat if wider
  // page numbers change wrapping.
  NSUInteger pass;
  for (pass = 0; pass < 5; pass++)
    {
      NSAttributedString *next = [self beanContentsForText:draft];
      if (!next || ![next length])
        {
          NSRunAlertPanel(
              next ? @"No Headings" : @"Unable to Lay Out Pages",
              next ? @"Choose Format > Paragraph Style to mark headings first."
                   : @"Check the paper size and margins.",
              @"OK", nil, nil);
          return;
        }
      if ([[next string] isEqual:[contents string]])
        break;
      contents = next;
      [draft replaceCharactersInRange:provisional
                 withAttributedString:contents];
      provisional.length = [contents length];
    }
  [view setSelectedRange:target];
  [view insertText:contents];
  [view setSelectedRange:NSMakeRange(NSMaxRange(provisional), 0)];
  if (NSMaxRange(provisional) < [text length])
    [view setTypingAttributes:[text attributesAtIndex:NSMaxRange(provisional)
                                       effectiveRange:NULL]];
  else
    [view setTypingAttributes:Body()];
  [[self undoManager] setActionName:update ? @"Update Table of Contents"
                                           : @"Insert Table of Contents"];
}

- (IBAction)insertContents:(id)sender
{
  [self writeContents:NO];
}

- (IBAction)updateContents:(id)sender
{
  [self writeContents:YES];
}

- (void)insertTableWithRows:(NSInteger)rows columns:(NSInteger)columns
{
  NSTextView *view = [self firstTextView];
  if (!Editable(view) || rows < 1 || rows > 100 || columns < 1 || columns > 20)
    return;
  NSUInteger position =
      [[view string] paragraphRangeForRange:[view selectedRange]].location;
  if (position < [[view string] length] &&
      [[view textStorage] attribute:BeanTableCellsAttribute
                            atIndex:position
                     effectiveRange:NULL])
    {
      NSBeep();
      return;
    }
  NSString *identifier = [[NSProcessInfo processInfo] globallyUniqueString];
  CGFloat total = Width(self), width = total / columns;
  NSDictionary *border = [NSDictionary
      dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:0.75], @"width",
                                   @"555555", @"color", nil];
  NSArray *borders =
      [NSArray arrayWithObjects:border, border, border, border, nil];
  NSMutableAttributedString *table
      = AUTORELEASE([[NSMutableAttributedString alloc] init]);
  NSInteger row, col;
  for (row = 0; row < rows; row++)
    for (col = 0; col < columns; col++)
      {
        NSDictionary *cell = [NSDictionary
            dictionaryWithObjectsAndKeys:identifier, @"id",
                                         [NSNumber numberWithInteger:row],
                                         @"row",
                                         [NSNumber
                                             numberWithDouble:col * width],
                                         @"x",
                                         [NSNumber numberWithDouble:width],
                                         @"width",
                                         [NSNumber numberWithDouble:total],
                                         @"total", borders, @"borders", nil];
        NSMutableDictionary *attrs =
            [NSMutableDictionary dictionaryWithDictionary:Body()];
        [attrs setObject:[NSArray arrayWithObject:cell]
                  forKey:BeanTableCellsAttribute];
        [table appendAttributedString:AUTORELEASE([[NSAttributedString alloc]
                                          initWithString:@"\n"
                                              attributes:attrs])];
      }
  [view setSelectedRange:NSMakeRange(position, 0)];
  [view insertText:table];
  [view setSelectedRange:NSMakeRange(position, 0)];
  [view setTypingAttributes:[table attributesAtIndex:0 effectiveRange:NULL]];
  [[self undoManager] setActionName:@"Insert Table"];
}

- (void)finishBeanTable:(id)sender
{
  [NSApp stopModalWithCode:[sender tag]];
}

- (IBAction)insertBeanTable:(id)sender
{
  if (!Editable([self firstTextView]))
    return;
  NSPanel *panel = AUTORELEASE([[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, 270, 145)
                styleMask:NSTitledWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO]);
  [panel setReleasedWhenClosed:NO];
  [panel setTitle:@"Insert Table"];
  NSTextField *fields[2];
  NSInteger i;
  for (i = 0; i < 2; i++)
    {
      NSTextField *label = AUTORELEASE([[NSTextField alloc]
          initWithFrame:NSMakeRect(15, 103 - i * 36, 150, 24)]);
      [label setStringValue:i ? @"Columns (1–20)" : @"Rows (1–100)"];
      [label setEditable:NO];
      [label setBordered:NO];
      [label setDrawsBackground:NO];
      [[panel contentView] addSubview:label];
      fields[i] = AUTORELEASE([[NSTextField alloc]
          initWithFrame:NSMakeRect(175, 105 - i * 36, 75, 24)]);
      [fields[i] setTag:200 + i];
      [fields[i] setIntegerValue:i ? 2 : 3];
      [[panel contentView] addSubview:fields[i]];
      NSButton *button = AUTORELEASE([[NSButton alloc]
          initWithFrame:NSMakeRect(55 + i * 100, 14, 95, 30)]);
      [button setTitle:i ? @"Insert" : @"Cancel"];
      [button setTag:i];
      [button setTarget:self];
      [button setAction:@selector(finishBeanTable:)];
      [button setKeyEquivalent:i ? @"\r" : @"\e"];
      [[panel contentView] addSubview:button];
    }
  [panel center];
  [panel makeFirstResponder:fields[0]];
  while ([NSApp runModalForWindow:panel] == 1)
    {
      [panel makeFirstResponder:panel];
      NSInteger rows = [fields[0] integerValue],
                columns = [fields[1] integerValue];
      if (rows > 0 && rows <= 100 && columns > 0 && columns <= 20)
        {
          [self insertTableWithRows:rows columns:columns];
          break;
        }
      NSBeep();
    }
  [panel orderOut:nil];
}

@end
