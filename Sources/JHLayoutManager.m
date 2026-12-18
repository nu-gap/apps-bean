/*
 Subclass: JHLayoutManager.m
	adds 'showInvisibles' to layout manager

 Revised 30 DEC 2006 by JH
 Copyright (c) 2007 James Hoover

 This program is free software; you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation; either version 2 of the License, or
 (at your option) any later version.
 
 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.
 
 You should have received a copy of the GNU General Public License
 along with this program; if not, write to the Free Software
 Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA
 */
 
//---------------------------------------------------------------------------------------------------------------------------//
// this subclass is based on a code solution given by Peter Borg (see cocoabuilder.com Jan 3 2005) and Smultron also uses it //
// 20 June 2007																												 //
//---------------------------------------------------------------------------------------------------------------------------//

#import "JHLayoutManager.h"
#ifdef GNUSTEP
#import "BeanTableLayout.h"
#endif

#define SKT_RULER_MARKER_THICKNESS 12.0
#define SKT_RULER_ACCESSORY_THICKNESS 0.0

@implementation JHLayoutManager

-(id)init
{
	if (self = [super init])
	{
#ifdef GNUSTEP
        [self setTypesetter:AUTORELEASE([[BeanTypesetter alloc] init])];
#endif
		unichar spaceUnichar = 0x00B7;
		spaceCharacter = [[NSString alloc] initWithString:[NSString stringWithFormat:@"%C", spaceUnichar]];
		unichar tabUnichar = 0x2192;
		tabCharacter = [[NSString alloc] initWithString:[NSString stringWithFormat:@"%C", tabUnichar]];
		unichar newLineUnichar = 0x21B5;
		newLineCharacter = [[NSString alloc] initWithString:[NSString stringWithFormat:@"%C", newLineUnichar]];
		//	= unicode form feed char (see cocoa: insertContainerBreak)
		unichar newPageUnichar = 0x23AE; 
		newPageCharacter = [[NSString alloc] initWithString:[NSString stringWithFormat:@"%C", newPageUnichar]];
		[self setShowInvisibleCharacters:NO];
		[self setShowRulerAccessories:NO];
	}
	return self;
}

-(void)dealloc
{
	[attributes release];
	[spaceCharacter release];
	[tabCharacter release];
	[newLineCharacter release];
	[newPageCharacter release];
	attributes = nil;
	spaceCharacter = nil;
	tabCharacter = nil;
	newLineCharacter = nil;
	newPageCharacter = nil;
	[super dealloc];
}

#ifdef GNUSTEP
- (void)drawBackgroundForGlyphRange:(NSRange)range atPoint:(NSPoint)point
{
  BeanDrawTables(self, range, point);
  [super drawBackgroundForGlyphRange:range atPoint:point];
}

/* Table columns are stored in reading order, so their line fragments need
   not have increasing y coordinates. Use rectangles instead of GNUstep's
   binary search by y for display and mouse placement. */
- (NSRange)glyphRangeForBoundingRectWithoutAdditionalLayout:(NSRect)bounds
                                         inTextContainer:(NSTextContainer *)container
{
  NSUInteger g = 0, first = NSNotFound, last = 0;
  NSUInteger limit = [self firstUnlaidGlyphIndex];
  while (g < limit)
    {
      NSRange line;
      NSTextContainer *owner = [self textContainerForGlyphAtIndex:g
        effectiveRange:NULL withoutAdditionalLayout:YES];
      NSRect rect = [self lineFragmentRectForGlyphAtIndex:g
        effectiveRange:&line withoutAdditionalLayout:YES];
      if (owner == container && NSIntersectsRect(rect, bounds))
        {
          if (first == NSNotFound) first = line.location;
          last = NSMaxRange(line);
        }
      if (!line.length) break;
      g = NSMaxRange(line);
    }
  return first == NSNotFound ? NSMakeRange(0, 0)
    : NSMakeRange(first, last - first);
}

- (NSRange)glyphRangeForBoundingRect:(NSRect)bounds
                   inTextContainer:(NSTextContainer *)container
{
  if (!beanHasTables)
    return [super glyphRangeForBoundingRect:bounds inTextContainer:container];
  NSRange all = [self glyphRangeForTextContainer:container];
  NSUInteger g = all.location, first = NSNotFound, last = 0;
  while (g < NSMaxRange(all))
    {
      NSRange line;
      NSRect rect = [self lineFragmentRectForGlyphAtIndex:g
        effectiveRange:&line];
      if (NSIntersectsRect(rect, bounds))
        {
          if (first == NSNotFound) first = line.location;
          last = NSMaxRange(line);
        }
      g = NSMaxRange(line);
    }
  return first == NSNotFound ? NSMakeRange(all.location, 0)
    : NSMakeRange(first, last - first);
}

- (NSUInteger)glyphIndexForPoint:(NSPoint)point
                 inTextContainer:(NSTextContainer *)container
  fractionOfDistanceThroughGlyph:(CGFloat *)fraction
{
  if (!beanHasTables)
    return [super glyphIndexForPoint:point inTextContainer:container
      fractionOfDistanceThroughGlyph:fraction];
  NSRange all = [self glyphRangeForTextContainer:container];
  NSUInteger g = all.location;
  while (g < NSMaxRange(all))
    {
      NSRange line;
      NSRect rect = [self lineFragmentRectForGlyphAtIndex:g
        effectiveRange:&line];
      NSUInteger c = [self characterIndexForGlyphAtIndex:g];
      if ([[self textStorage] attribute:BeanTableCellsAttribute atIndex:c
          effectiveRange:NULL] && NSPointInRect(point, rect))
        {
          NSUInteger k;
          CGFloat x = point.x - rect.origin.x;
          for (k = line.location; k < NSMaxRange(line); k++)
            {
              CGFloat start = [self locationForGlyphAtIndex:k].x;
              CGFloat end = k + 1 < NSMaxRange(line)
                ? [self locationForGlyphAtIndex:k + 1].x
                : NSMaxX([self lineFragmentUsedRectForGlyphAtIndex:k
                    effectiveRange:NULL]) - rect.origin.x;
              if (x < end || k + 1 == NSMaxRange(line))
                {
                  if (fraction) *fraction = end > start
                    ? MAX(0, MIN(1, (x - start) / (end - start))) : 0;
                  return k;
                }
            }
        }
      g = NSMaxRange(line);
    }
  return [super glyphIndexForPoint:point inTextContainer:container
    fractionOfDistanceThroughGlyph:fraction];
}

- (void)textStorage:(NSTextStorage *)storage edited:(unsigned int)mask
              range:(NSRange)range changeInLength:(int)delta
   invalidatedRange:(NSRange)invalidated
{
  /* A cell edit can change every column's row height. Reflow from the start
     so GNUstep cannot reuse a fragment from the middle of the old row. */
  BOOL hadTables = beanHasTables;
  beanHasTables = BeanHasTables(storage);
  [super textStorage:storage edited:mask range:range changeInLength:delta
    invalidatedRange:hadTables || beanHasTables
      ? NSMakeRange(0, [storage length]) : invalidated];
}
#endif

- (void)drawGlyphsForGlyphRange:(NSRange)glyphRange atPoint:(NSPoint)containerOrigin
{
	//for blue colored invisibles
	NSDictionary *theNewAttributes =  [NSDictionary dictionaryWithObject:[NSColor blueColor] forKey:NSForegroundColorAttributeName];

	if ([self showInvisibleCharacters])
	{
		completeString = [[self textStorage] string];
		lengthToRedraw = NSMaxRange(glyphRange);	
		
		for (index = glyphRange.location; index < lengthToRedraw; index++)
		{
			characterToCheck = [completeString characterAtIndex:index];
			
			int theIndexToCheck = index; 
			if (theIndexToCheck > 0) theIndexToCheck = index - 1; 
			
			NSDictionary *currentAttributes = [[self textStorage] attributesAtIndex:theIndexToCheck effectiveRange:NULL];
			NSFont *theFont = [currentAttributes objectForKey: NSFontAttributeName];
			float pointSize = [theFont pointSize];
			//space character
			if (characterToCheck == ' ')
			{
				pointToDrawAt = [self locationForGlyphAtIndex:index];
				glyphFragment = [self lineFragmentRectForGlyphAtIndex:index effectiveRange:NULL];
				pointToDrawAt.x += glyphFragment.origin.x + .5;
				pointToDrawAt.y = glyphFragment.origin.y + (glyphFragment.size.height) - (pointSize * .5) - 9;
				[spaceCharacter drawAtPoint:pointToDrawAt withAttributes:theNewAttributes];
			}
			//tab character
			else if (characterToCheck == '\t')
			{
				pointToDrawAt = [self locationForGlyphAtIndex:index];
				glyphFragment = [self lineFragmentRectForGlyphAtIndex:index effectiveRange:NULL];
				pointToDrawAt.x += glyphFragment.origin.x + 1;
				pointToDrawAt.y = glyphFragment.origin.y + (glyphFragment.size.height) - (pointSize * .5) - 9;
				[tabCharacter drawAtPoint:pointToDrawAt withAttributes:theNewAttributes];
			}
			//return character
			else if (characterToCheck == '\n' 
					 || characterToCheck == '\r'
					 || characterToCheck == 0x2028
					 || characterToCheck == 0x2029)
			{
				pointToDrawAt = [self locationForGlyphAtIndex:index];
				glyphFragment = [self lineFragmentRectForGlyphAtIndex:index effectiveRange:NULL];
				pointToDrawAt.x += glyphFragment.origin.x;
				pointToDrawAt.y = glyphFragment.origin.y + (glyphFragment.size.height) - (pointSize * .5) - 9;
				[newLineCharacter drawAtPoint:pointToDrawAt withAttributes:theNewAttributes];
			}
			//page break character
			else if (characterToCheck == 0x000c)
			{
				pointToDrawAt = [self locationForGlyphAtIndex:index];
				glyphFragment = [self lineFragmentRectForGlyphAtIndex:index effectiveRange:NULL];
				pointToDrawAt.x += glyphFragment.origin.x - 2;
				pointToDrawAt.y = glyphFragment.origin.y + (glyphFragment.size.height) - (pointSize * .5) - 9;
				[newPageCharacter drawAtPoint:pointToDrawAt withAttributes:theNewAttributes];
				/*
				FIXME:
				What I would really like here is something that forces the line to return in continuous
				text view mode (which it doesn't) when the pagebreak character is encountered, and then 
				redraws the text appropriately. As it is now, it DOES show a 'return' (a new line) 
				at the page break, but then the previous line also shows up above, so it's in two places.
				You can force it to redraw, but then it's all on one line. You can force it to redraw all
				the time when it comes to a page break using the code below, but then 1) it's all on one 
				line -- not what I want, and 2) it's really slow in big docs because it's always redrawing
				*/
				/*
				NSRange aRange = NSMakeRange(glyphRange.location, glyphRange.length);
				NSRange anotherRange;
				[self invalidateLayoutForCharacterRange:aRange isSoft:YES actualCharacterRange:&anotherRange];
				*/
			}
		
		}
    } 
    [super drawGlyphsForGlyphRange:glyphRange atPoint:containerOrigin];
#ifdef GNUSTEP
    BeanDrawTabLeaders(self, glyphRange, containerOrigin);
#endif
}

-(void)setShowInvisibleCharacters:(BOOL)flag
{
	showInvisibleCharacters = flag;
}

-(BOOL)showInvisibleCharacters
{
	return showInvisibleCharacters;
}

-(void)setShowRulerAccessories:(BOOL)flag
{
	showRulerAccessories = flag;
}

-(BOOL)showRulerAccessories
{
	return showRulerAccessories;
}

- (NSView *)rulerAccessoryViewForTextView:(NSTextView *)view paragraphStyle:(NSParagraphStyle *)style ruler:(NSRulerView *)ruler enabled:(BOOL)isEnabled
{
	//	3 July 2007 formerly, widgets would show or not depending on the NSUserDefault showRulerWidgets ...now we use an accessor to set the initial state and maintain it, since Preferences are for settings for 'new documents' only BH
	//	show ruler widgets
	if ([self showRulerAccessories])
	{
		NSView *accessory = [super rulerAccessoryViewForTextView:view paragraphStyle:style ruler:ruler enabled:isEnabled];
		if  (ruler) [ruler display];
		return accessory;
	}
	else
	{
		//	adjust size of accessoryView, otherwise you get a big empty space
		[ruler setRuleThickness: 18.0];
		[ruler setReservedThicknessForMarkers:SKT_RULER_MARKER_THICKNESS];
		[ruler setReservedThicknessForAccessoryView:SKT_RULER_ACCESSORY_THICKNESS];
		//	hide ruler widgets
		return nil;
	}
}

@end
