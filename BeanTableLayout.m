/* Bean table layout. GPL version 2 or later. */
#import "BeanTableLayout.h"

NSString * const BeanOutlineAttribute = @"BeanOutline";
NSString * const BeanTabLeaderOption = @"BeanTabLeader";
NSString * const BeanTableCellsAttribute = @"BeanTableCells";
static NSString * const TableFile = @"BeanTables.plist";

static BOOL HasAttribute(NSAttributedString *text, NSString *key)
{
  NSUInteger i = 0;
  while (i < [text length])
    {
      NSRange range;
      if ([text attribute:key atIndex:i
            effectiveRange:&range]) return YES;
      i = NSMaxRange(range);
    }
  return NO;
}

BOOL BeanHasTables(NSAttributedString *text)
{
  return HasAttribute(text, BeanTableCellsAttribute);
}

BOOL BeanHasOutline(NSAttributedString *text)
{
  return HasAttribute(text, BeanOutlineAttribute);
}

void BeanWriteTables(NSAttributedString *text, NSFileWrapper *wrapper)
{
  BOOL hasLayout = BeanHasTables(text) || BeanHasOutline(text);
  NSUInteger scan = 0;
  while (!hasLayout && scan < [text length])
    {
      NSRange range;
      NSParagraphStyle *p = [text attribute:NSParagraphStyleAttributeName
        atIndex:scan effectiveRange:&range];
      NSEnumerator *tabs = [[p tabStops] objectEnumerator];
      NSTextTab *tab;
      while ((tab = [tabs nextObject]))
        if ([[tab options] objectForKey:BeanTabLeaderOption]) hasLayout = YES;
      scan = NSMaxRange(range);
    }
  if (!hasLayout) return;
  NSMutableArray *runs = [NSMutableArray array];
  NSUInteger i = 0;
  while (i < [text length])
    {
      NSRange range;
      NSDictionary *attributes = [text attributesAtIndex:i
        effectiveRange:&range];
      id cells = [attributes objectForKey:BeanTableCellsAttribute];
      if (!cells) cells = [NSArray array];
        {
          NSParagraphStyle *p = [attributes
            objectForKey:NSParagraphStyleAttributeName];
          NSDictionary *indents = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithDouble:[p headIndent]], @"head",
            [NSNumber numberWithDouble:[p firstLineHeadIndent]], @"first",
            [NSNumber numberWithDouble:[p tailIndent]], @"tail", nil];
          NSMutableArray *tabs = [NSMutableArray array];
          NSEnumerator *te = [[p tabStops] objectEnumerator];
          NSTextTab *tab;
          while ((tab = [te nextObject]))
            {
              NSMutableDictionary *record = [NSMutableDictionary
                dictionaryWithObjectsAndKeys:
                [NSNumber numberWithDouble:[tab location]], @"location",
                [NSNumber numberWithInteger:[tab tabStopType]], @"type", nil];
              id leader = [[tab options] objectForKey:BeanTabLeaderOption];
              if (leader) [record setObject:leader forKey:@"leader"];
              [tabs addObject:record];
            }
          [runs addObject:[NSDictionary dictionaryWithObjectsAndKeys:
            NSStringFromRange(range), @"range", cells, @"cells",
            [attributes objectForKey:BeanOutlineAttribute] ?:
              [NSNumber numberWithInt:0], @"outline",
            indents, @"indents", tabs, @"tabs",
            [NSNumber numberWithDouble:[p lineHeightMultiple]], @"multiple",
            nil]];
        }
      i = NSMaxRange(range);
    }
  if ([runs count] && [wrapper isDirectory])
    {
      NSDictionary *contents = [NSDictionary dictionaryWithObjectsAndKeys:
        [text string], @"text", runs, @"runs", nil];
      NSData *data = [NSPropertyListSerialization dataFromPropertyList:contents
        format:NSPropertyListXMLFormat_v1_0 errorDescription:NULL];
      [wrapper addRegularFileWithContents:data preferredFilename:TableFile];
    }
}

NSAttributedString *BeanReadTables(NSAttributedString *text,
                                  NSFileWrapper *wrapper)
{
  NSFileWrapper *file = [[wrapper fileWrappers] objectForKey:TableFile];
  if (!text || ![file isRegularFile]) return text;
  id data = [NSPropertyListSerialization propertyListFromData:
    [file regularFileContents] mutabilityOption:NSPropertyListImmutable
    format:NULL errorDescription:NULL];
  if (![data isKindOfClass:[NSDictionary class]]
      || ![[data objectForKey:@"text"] isEqual:[text string]]
      || ![[data objectForKey:@"runs"] isKindOfClass:[NSArray class]])
    return text;
  NSMutableAttributedString *result = AUTORELEASE([text mutableCopy]);
  NSEnumerator *enumerator = [[data objectForKey:@"runs"] objectEnumerator];
  NSDictionary *run;
  while ((run = [enumerator nextObject]))
    {
      if (![run isKindOfClass:[NSDictionary class]]
          || ![[run objectForKey:@"range"] isKindOfClass:[NSString class]])
        return text;
      NSRange range = NSRangeFromString([run objectForKey:@"range"]);
      NSArray *cells = [run objectForKey:@"cells"];
      if (range.location > [text length]
          || range.length > [text length] - range.location
          || ![cells isKindOfClass:[NSArray class]]) return text;
      /* Only property lists are decoded. Validate layout inputs as well. */
      NSEnumerator *ce = [cells objectEnumerator];
      NSDictionary *cell;
      while ((cell = [ce nextObject]))
        {
          if (![cell isKindOfClass:[NSDictionary class]]
              || ![[cell objectForKey:@"id"] isKindOfClass:[NSString class]]
              || ![[cell objectForKey:@"row"] isKindOfClass:[NSNumber class]]
              || ![[cell objectForKey:@"x"] isKindOfClass:[NSNumber class]]
              || ![[cell objectForKey:@"width"] isKindOfClass:[NSNumber class]]
              || ![[cell objectForKey:@"total"] isKindOfClass:[NSNumber class]])
            return text;
          NSArray *keys = [NSArray arrayWithObjects:@"x", @"width",
            @"total", nil];
          NSEnumerator *ke = [keys objectEnumerator];
          NSString *key;
          while ((key = [ke nextObject]))
            {
              double value = [[cell objectForKey:key] doubleValue];
              if (!isfinite(value) || value < 0 || value > 10000000)
                return text;
            }
          if ([[cell objectForKey:@"width"] doubleValue] <= 0
              || [[cell objectForKey:@"total"] doubleValue] <= 0)
            return text;
          id borders = [cell objectForKey:@"borders"];
          if (borders && ![borders isKindOfClass:[NSArray class]]) return text;
          NSEnumerator *be = [borders objectEnumerator];
          NSDictionary *border;
          while ((border = [be nextObject]))
            if (![border isKindOfClass:[NSDictionary class]]
                || ![[border objectForKey:@"width"]
                     isKindOfClass:[NSNumber class]]) return text;
        }
      NSNumber *level = [run objectForKey:@"outline"];
      if (level && (![level isKindOfClass:[NSNumber class]]
          || [level integerValue] < -9 || [level integerValue] > 9)) return text;
      if ([level integerValue])
        [result addAttribute:BeanOutlineAttribute value:level range:range];
      if ([cells count])
        [result addAttribute:BeanTableCellsAttribute value:cells range:range];
      NSDictionary *indents = [run objectForKey:@"indents"];
      if (indents && range.length)
        {
          if (![indents isKindOfClass:[NSDictionary class]]) return text;
          NSArray *keys = [NSArray arrayWithObjects:@"head", @"first",
            @"tail", nil];
          NSEnumerator *ke = [keys objectEnumerator];
          NSString *key;
          while ((key = [ke nextObject]))
            {
              id number = [indents objectForKey:key];
              if (![number isKindOfClass:[NSNumber class]]
                  || !isfinite([number doubleValue])) return text;
            }
          NSParagraphStyle *old = [result
            attribute:NSParagraphStyleAttributeName atIndex:range.location
            effectiveRange:NULL];
          NSMutableParagraphStyle *p = AUTORELEASE([(old ? old
            : [NSParagraphStyle defaultParagraphStyle]) mutableCopy]);
          [p setHeadIndent:[[indents objectForKey:@"head"] doubleValue]];
          [p setFirstLineHeadIndent:
            [[indents objectForKey:@"first"] doubleValue]];
          [p setTailIndent:[[indents objectForKey:@"tail"] doubleValue]];
          id multiple = [run objectForKey:@"multiple"];
          if (multiple)
            {
              if (![multiple isKindOfClass:[NSNumber class]]
                  || !isfinite([multiple doubleValue])
                  || [multiple doubleValue] < 0) return text;
              [p setLineHeightMultiple:[multiple doubleValue]];
            }
          id savedTabs = [run objectForKey:@"tabs"];
          if (savedTabs)
            {
              if (![savedTabs isKindOfClass:[NSArray class]]) return text;
              NSMutableArray *tabs = [NSMutableArray array];
              NSEnumerator *te = [savedTabs objectEnumerator];
              NSDictionary *record;
              while ((record = [te nextObject]))
                {
                  if (![record isKindOfClass:[NSDictionary class]]) return text;
                  id location = [record objectForKey:@"location"];
                  id type = [record objectForKey:@"type"];
                  id leader = [record objectForKey:@"leader"];
                  if (![location isKindOfClass:[NSNumber class]]
                      || ![type isKindOfClass:[NSNumber class]]
                      || !isfinite([location doubleValue])
                      || [type intValue] < NSLeftTabStopType
                      || [type intValue] > NSDecimalTabStopType
                      || (leader && ![leader isKindOfClass:[NSString class]]))
                    return text;
                  NSTextTab *tab;
                  if (leader && [type intValue] != NSDecimalTabStopType)
                    {
                      NSTextAlignment alignment = [type intValue]
                        == NSRightTabStopType ? NSRightTextAlignment
                        : [type intValue] == NSCenterTabStopType
                        ? NSCenterTextAlignment : NSLeftTextAlignment;
                      tab = AUTORELEASE([[NSTextTab alloc]
                        initWithTextAlignment:alignment
                        location:[location doubleValue] options:[NSDictionary
                        dictionaryWithObject:leader
                        forKey:BeanTabLeaderOption]]);
                    }
                  else
                    tab = AUTORELEASE([[NSTextTab alloc] initWithType:
                      [type intValue] location:[location doubleValue]]);
                  [tabs addObject:tab];
                }
              [p setTabStops:tabs];
            }
          [result addAttribute:NSParagraphStyleAttributeName value:p
            range:range];
        }
    }
  return result;
}

static NSDictionary *CellAt(NSAttributedString *text, NSUInteger index,
                            NSRange *range)
{
  NSArray *cells = [text attribute:BeanTableCellsAttribute atIndex:index
    effectiveRange:range];
  return [cells count] ? [cells objectAtIndex:0] : nil;
}

static NSColor *TableColor(NSString *hex)
{
  if (![hex isKindOfClass:[NSString class]] || [hex length] != 6) return nil;
  unsigned int rgb;
  if (![[NSScanner scannerWithString:hex] scanHexInt:&rgb]) return nil;
  return [NSColor colorWithCalibratedRed:((rgb >> 16) & 255) / 255.0
    green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

void BeanDrawTables(NSLayoutManager *manager, NSRange glyphs, NSPoint origin)
{
  NSTextStorage *text = [manager textStorage];
  NSUInteger g = glyphs.location;
  while (g < NSMaxRange(glyphs))
    {
      NSUInteger c = [manager characterIndexForGlyphAtIndex:g];
      NSRange chars;
      NSDictionary *cell = CellAt(text, c, &chars);
      if (cell)
        {
          NSUInteger end = NSMaxRange(chars);
          while (end < [text length])
            {
              NSRange next;
              if (![CellAt(text, end, &next) isEqual:cell]) break;
              end = NSMaxRange(next);
            }
          while (chars.location > 0)
            {
              NSRange previous;
              if (![CellAt(text, chars.location - 1, &previous)
                    isEqual:cell]) break;
              chars.location = previous.location;
            }
          chars.length = end - chars.location;
        }
      NSRange all = [manager glyphRangeForCharacterRange:chars
        actualCharacterRange:NULL];
      NSRange visible = NSIntersectionRange(all, glyphs);
      if (cell && visible.length)
        {
          NSRect box = NSZeroRect;
          NSUInteger k = visible.location;
          while (k < NSMaxRange(visible))
            {
              NSRange line;
              NSRect r = [manager lineFragmentRectForGlyphAtIndex:k
                effectiveRange:&line];
              box = NSIsEmptyRect(box) ? r : NSUnionRect(box, r);
              k = NSMaxRange(line);
            }
          box.origin.x -= 4;
          box.size.width += 8;
          box.origin.x += origin.x;
          box.origin.y += origin.y;
          NSColor *fill = TableColor([cell objectForKey:@"fill"]);
          if (fill) { [fill set]; NSRectFill(box); }
          NSArray *borders = [cell objectForKey:@"borders"];
          NSUInteger edge;
          for (edge = 0; edge < [borders count] && edge < 4; edge++)
            {
              NSDictionary *border = [borders objectAtIndex:edge];
              if (![border isKindOfClass:[NSDictionary class]]) continue;
              CGFloat width = [[border objectForKey:@"width"] doubleValue];
              if (!isfinite(width) || width <= 0 || width > 100) continue;
              NSColor *color = TableColor([border objectForKey:@"color"]);
              [(color ? color : [NSColor blackColor]) set];
              NSRect r = box;
              if (edge < 2)
                {
                  r.size.width = width;
                  if (edge == 1) r.origin.x = NSMaxX(box) - width;
                }
              else
                {
                  r.size.height = width;
                  if (edge == 3) r.origin.y = NSMaxY(box) - width;
                }
              NSRectFill(r);
            }
        }
      g = MAX(g + 1, NSMaxRange(visible));
    }
}

void BeanDrawTabLeaders(NSLayoutManager *manager, NSRange glyphs,
                        NSPoint origin)
{
  NSTextStorage *text = [manager textStorage];
  NSString *string = [text string];
  NSUInteger g;
  for (g = glyphs.location; g < NSMaxRange(glyphs); g++)
    {
      NSUInteger c = [manager characterIndexForGlyphAtIndex:g];
      if ([string characterAtIndex:c] != '\t' || c + 1 >= [string length])
        continue;
      NSDictionary *attrs = [text attributesAtIndex:c effectiveRange:NULL];
      NSParagraphStyle *style =
        [attrs objectForKey:NSParagraphStyleAttributeName];
      NSTextTab *tab = [[style tabStops] lastObject];
      if (![[[tab options] objectForKey:BeanTabLeaderOption] isEqual:@"dot"])
        continue;
      NSUInteger next = [manager glyphRangeForCharacterRange:
        NSMakeRange(c + 1, 1) actualCharacterRange:NULL].location;
      NSRange line;
      NSRect rect = [manager lineFragmentRectForGlyphAtIndex:g
        effectiveRange:&line];
      if (!NSLocationInRange(next, line)) continue;
      NSPoint left = [manager locationForGlyphAtIndex:g];
      NSPoint right = [manager locationForGlyphAtIndex:next];
      NSFont *font = [attrs objectForKey:NSFontAttributeName];
      CGFloat step = [font widthOfString:@"."];
      if (step <= 0 || right.x - left.x < 3 * step) continue;
      NSUInteger count = floor((right.x - left.x - 2 * step) / step);
      NSMutableString *dots = [NSMutableString string];
      NSUInteger i;
      for (i = 0; i < count; i++) [dots appendString:@"."];
      NSColor *color = [attrs objectForKey:NSForegroundColorAttributeName];
      NSDictionary *drawing = [NSDictionary dictionaryWithObjectsAndKeys:
        font, NSFontAttributeName, color ? color : [NSColor blackColor],
        NSForegroundColorAttributeName, nil];
      [dots drawAtPoint:NSMakePoint(origin.x + rect.origin.x + left.x + step,
        origin.y + rect.origin.y + right.y - [font ascender])
        withAttributes:drawing];
    }
}

#ifdef GNUSTEP
@interface GSHorizontalTypesetter (BeanLayoutHooks)

- (void)_clearCache;
- (void)_moveCacheToGlyph:(unsigned int)glyph;
- (void)_cacheGlyphsUpToLength:(unsigned int)length;
- (int)layoutLineNewParagraph:(BOOL)newParagraph;

@end

@implementation BeanTypesetter

/* GNUstep's stock typesetter uses every tab as a left tab. For the trailing
   aligned field, give it the field's start rather than its right edge.
   The stored paragraph style stays unchanged for editing and saving. */
- (void)_moveCacheToGlyph:(unsigned int)glyph
{
  [super _moveCacheToGlyph:glyph];
  BOOL valid;
  [currentLayoutManager glyphAtIndex:glyph isValidIndex:&valid];
  if (!valid) return;
  NSUInteger c = [currentLayoutManager characterIndexForGlyphAtIndex:glyph];
  NSParagraphStyle *original = [currentTextStorage
    attribute:NSParagraphStyleAttributeName atIndex:c effectiveRange:NULL];
  CGFloat multiple = [original lineHeightMultiple];
  if (multiple > 0 && multiple != 1 && isfinite(multiple))
    {
      NSMutableParagraphStyle *spacing = AUTORELEASE([original mutableCopy]);
      NSFont *font = [currentTextStorage attribute:NSFontAttributeName
        atIndex:c effectiveRange:NULL];
      CGFloat height = [font defaultLineHeightForFont] * multiple;
      [spacing setMinimumLineHeight:MAX([original minimumLineHeight], height)];
      currentParagraphStyle = spacing;
    }
  NSArray *tabs = [original tabStops];
  NSTextTab *last = [tabs lastObject];
  if ([last tabStopType] != NSRightTabStopType
      && [last tabStopType] != NSCenterTabStopType) return;
  NSString *string = [currentTextStorage string];
  NSUInteger start, end, contentsEnd;
  [string getParagraphStart:&start end:&end contentsEnd:&contentsEnd
    forRange:NSMakeRange(c, 0)];
  NSRange tab = [string rangeOfString:@"\t" options:NSBackwardsSearch
    range:NSMakeRange(start, contentsEnd - start)];
  if (tab.location == NSNotFound) return;
  CGFloat width = 0;
  NSUInteger i = NSMaxRange(tab);
  while (i < contentsEnd)
    {
      NSRange run;
      NSFont *font = [currentTextStorage attribute:NSFontAttributeName
        atIndex:i effectiveRange:&run];
      NSUInteger stop = MIN(NSMaxRange(run), contentsEnd);
      width += [font widthOfString:[string substringWithRange:
        NSMakeRange(i, stop - i)]];
      i = stop;
    }
  if ([last tabStopType] == NSCenterTabStopType) width /= 2;
  NSMutableParagraphStyle *adjusted =
    AUTORELEASE([currentParagraphStyle mutableCopy]);
  NSMutableArray *stops = [NSMutableArray arrayWithArray:tabs];
  [stops removeLastObject];
  [stops addObject:AUTORELEASE([[NSTextTab alloc]
    initWithType:NSLeftTabStopType location:MAX(0, [last location] - width)])];
  [adjusted setTabStops:stops];
  currentParagraphStyle = adjusted;
  paragraphRange.length = MIN(NSMaxRange(paragraphRange), end)
    - paragraphRange.location;
  /* Cached glyphs may span several paragraphs with the same style, but
     each trailing field has its own width. */
  for (i = 0; i < cacheLength; i++)
    if ([currentLayoutManager characterIndexForGlyphAtIndex:cacheBase + i]
        >= end)
      { cacheLength = i; atEnd = YES; break; }
}

/* GNUstep does not break on Word's form feeds or Unicode line separators.
   End the cache at these characters so ordinary line layout stops there. */
- (void)_cacheGlyphsUpToLength:(unsigned int)length
{
  [super _cacheGlyphsUpToLength:length];
  unsigned int i;
  for (i = 0; i < cacheLength; i++)
    {
      NSUInteger c = [currentLayoutManager
        characterIndexForGlyphAtIndex:cacheBase + i];
      unichar ch = [[currentTextStorage string] characterAtIndex:c];
      if (ch == '\f' || ch == 0x2028)
        {
          cacheLength = i + 1;
          atEnd = YES;
          break;
        }
    }
}

- (int)layoutTableRow:(NSDictionary *)first characterIndex:(NSUInteger)start
{
  NSMutableArray *cells = [NSMutableArray array];
  NSUInteger end = start;
  CGFloat rowHeight = 0;
  CGFloat available = [currentTextContainer containerSize].width;
  CGFloat total = [[first objectForKey:@"total"] doubleValue];
  CGFloat scale = total > available ? available / total : 1;
  CGFloat left = MAX(0, (available - total * scale) / 2);
  while (end < [currentTextStorage length])
    {
      NSRange range;
      NSDictionary *cell = CellAt(currentTextStorage, end, &range);
      if (![[cell objectForKey:@"id"] isEqual:[first objectForKey:@"id"]]
          || ![[cell objectForKey:@"row"] isEqual:[first objectForKey:@"row"]])
        break;
      range = NSMakeRange(end, NSMaxRange(range) - end);
      /* Attribute runs may split a cell after editing or rich formatting. */
      NSUInteger next = NSMaxRange(range);
      while (next < [currentTextStorage length])
        {
          NSRange r;
          if (![CellAt(currentTextStorage, next, &r) isEqual:cell]) break;
          next = NSMaxRange(r);
        }
      range.length = next - end;
      NSMutableAttributedString *content = AUTORELEASE(
        [[currentTextStorage attributedSubstringFromRange:range] mutableCopy]);
      NSUInteger i = 0;
      while (i < [content length])
        {
          NSRange r;
          NSArray *stack = [content attribute:BeanTableCellsAttribute
            atIndex:i effectiveRange:&r];
          if ([stack count] > 1)
            [content addAttribute:BeanTableCellsAttribute value:
              [stack subarrayWithRange:NSMakeRange(1, [stack count] - 1)]
              range:r];
          else [content removeAttribute:BeanTableCellsAttribute range:r];
          i = NSMaxRange(r);
        }
      CGFloat width = MAX(12, [[cell objectForKey:@"width"] doubleValue]
        * scale - 8);
      /* Pasted paragraph indents may exceed the cell's available width.
         Keep the text editable and visible even with such formatting. */
      i = 0;
      while (i < [content length])
        {
          NSRange r;
          NSParagraphStyle *old = [content
            attribute:NSParagraphStyleAttributeName atIndex:i
            effectiveRange:&r];
          NSMutableParagraphStyle *p = AUTORELEASE([(old ? old
            : [NSParagraphStyle defaultParagraphStyle]) mutableCopy]);
          CGFloat head = MAX(0, MIN(width - 10, [p headIndent]));
          CGFloat firstIndent = MAX(0,
            MIN(width - 10, [p firstLineHeadIndent]));
          CGFloat tail = [p tailIndent];
          CGFloat right = tail > 0 ? tail : width + tail;
          [p setHeadIndent:head];
          [p setFirstLineHeadIndent:firstIndent];
          if (right <= MAX(head, firstIndent)) [p setTailIndent:0];
          [content addAttribute:NSParagraphStyleAttributeName value:p range:r];
          i = NSMaxRange(r);
        }
      for (i = 0; i < [content length]; i++)
        if ([[content string] characterAtIndex:i] == '\f')
          [content replaceCharactersInRange:NSMakeRange(i, 1)
            withString:@"\u2028"];
      NSTextStorage *storage = AUTORELEASE([[NSTextStorage alloc]
        initWithAttributedString:content]);
      NSLayoutManager *layout = AUTORELEASE([[NSLayoutManager alloc] init]);
      [layout setTypesetter:AUTORELEASE([[BeanTypesetter alloc] init])];
      NSTextContainer *container = AUTORELEASE([[NSTextContainer alloc]
        initWithContainerSize:NSMakeSize(width, 10000000)]);
      [container setLineFragmentPadding:0];
      [storage addLayoutManager:layout];
      [layout addTextContainer:container];
      [layout glyphRangeForTextContainer:container];
      CGFloat height = NSMaxY([layout usedRectForTextContainer:container]) + 8;
      rowHeight = MAX(rowHeight, height);
      [cells addObject:[NSDictionary dictionaryWithObjectsAndKeys:
        storage, @"storage", layout, @"layout", cell, @"cell",
        [NSValue valueWithRange:range], @"range", nil]];
      end = next;
    }
  CGFloat pageHeight = [currentTextContainer containerSize].height;
  if (currentPoint.y > 0 && currentPoint.y + rowHeight > pageHeight)
    return 1;
  NSRange rowGlyphs = [currentLayoutManager glyphRangeForCharacterRange:
    NSMakeRange(start, end - start) actualCharacterRange:NULL];
  [currentLayoutManager setTextContainer:currentTextContainer
    forGlyphRange:rowGlyphs];
  NSEnumerator *enumerator = [cells objectEnumerator];
  NSDictionary *entry;
  while ((entry = [enumerator nextObject]))
    {
      NSLayoutManager *layout = [entry objectForKey:@"layout"];
      NSDictionary *cell = [entry objectForKey:@"cell"];
      NSRange chars = [[entry objectForKey:@"range"] rangeValue];
      NSRange target = [currentLayoutManager glyphRangeForCharacterRange:chars
        actualCharacterRange:NULL];
      NSUInteger count = [layout numberOfGlyphs], g = 0;
      CGFloat x = left + [[cell objectForKey:@"x"] doubleValue] * scale + 4;
      while (g < count)
        {
          NSRange line;
          NSRect rect = [layout lineFragmentRectForGlyphAtIndex:g
            effectiveRange:&line];
          NSRect used = [layout lineFragmentUsedRectForGlyphAtIndex:g
            effectiveRange:NULL];
          rect.origin.x += x;
          rect.origin.y += currentPoint.y;
          used.origin.x += x;
          used.origin.y += currentPoint.y + 4;
          if (NSMaxRange(line) == count)
            rect.size.height = currentPoint.y + rowHeight - rect.origin.y;
          NSRange dest = NSMakeRange(target.location + line.location,
            line.length);
          [currentLayoutManager setLineFragmentRect:rect forGlyphRange:dest
            usedRect:used];
          NSUInteger k;
          for (k = line.location; k < NSMaxRange(line); k++)
            {
              NSPoint p = [layout locationForGlyphAtIndex:k];
              p.y += 4;
              [currentLayoutManager setLocation:p forStartOfGlyphRange:
                NSMakeRange(target.location + k, 1)];
              [currentLayoutManager setNotShownAttribute:
                [layout notShownAttributeForGlyphAtIndex:k]
                forGlyphAtIndex:target.location + k];
              NSUInteger c = [layout characterIndexForGlyphAtIndex:k];
              NSTextAttachment *attachment = [[layout textStorage]
                attribute:NSAttachmentAttributeName atIndex:c
                effectiveRange:NULL];
              if (attachment)
                [currentLayoutManager setAttachmentSize:
                  [[attachment attachmentCell] cellSize]
                  forGlyphRange:NSMakeRange(target.location + k, 1)];
            }
          g = NSMaxRange(line);
        }
    }
  currentGlyphIndex = NSMaxRange(rowGlyphs);
  currentPoint.y += rowHeight;
  [self _clearCache];
  return 3;
}

- (int)layoutLineNewParagraph:(BOOL)newParagraph
{
  BOOL valid;
  [currentLayoutManager glyphAtIndex:currentGlyphIndex isValidIndex:&valid];
  if (valid)
    {
      NSUInteger c = [currentLayoutManager
        characterIndexForGlyphAtIndex:currentGlyphIndex];
      NSDictionary *cell = CellAt(currentTextStorage, c, NULL);
      if (cell) return [self layoutTableRow:cell characterIndex:c];
      if (c && [[currentTextStorage string] characterAtIndex:c - 1] == '\f')
        newParagraph = YES;
    }
  unsigned int before = currentGlyphIndex;
  int result = [super layoutLineNewParagraph:newParagraph];
  if (currentGlyphIndex > before)
    {
      NSUInteger c = [currentLayoutManager
        characterIndexForGlyphAtIndex:currentGlyphIndex - 1];
      if ([[currentTextStorage string] characterAtIndex:c] == '\f')
        return [currentTextContainer containerSize].height < 1000000 ? 1 : 3;
    }
  return result;
}

@end
#endif
