/* DOCX export for Bean. GPL version 3 or later.
   Copyright (C) 2026 Gregory Casamento <greg.casamento@gmail.com> */
#import "BeanWordExport.h"
#import "BeanTableLayout.h"
#import "BeanPageDecorations.h"
#include <archive.h>
#include <archive_entry.h>
#include <libxml/xmlwriter.h>
#include <math.h>

static NSString * const WordNS =
  @"http://schemas.openxmlformats.org/wordprocessingml/2006/main";
static NSString * const OfficeRelNS =
  @"http://schemas.openxmlformats.org/officeDocument/2006/relationships";
static NSString * const PackageRelNS =
  @"http://schemas.openxmlformats.org/package/2006/relationships";

static void Start(xmlTextWriterPtr w, const char *name)
{
  xmlTextWriterStartElement(w, BAD_CAST name);
}

static void End(xmlTextWriterPtr w)
{
  xmlTextWriterEndElement(w);
}

static void Attribute(xmlTextWriterPtr w, const char *name, NSString *value)
{
  if (value) xmlTextWriterWriteAttribute(w, BAD_CAST name,
    BAD_CAST [value UTF8String]);
}

static NSString *Measure(CGFloat value, CGFloat units)
{
  return [NSString stringWithFormat:@"%.0f", isfinite(value) ? value * units :
    0];
}

static void Value(xmlTextWriterPtr w, const char *name, NSString *value)
{
  Start(w, name);
  Attribute(w, "w:val", value);
  End(w);
}

static NSString *Color(NSColor *color)
{
  NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  if (!rgb) return nil;
  return [NSString stringWithFormat:@"%02X%02X%02X",
    (unsigned)lround(MAX(0, MIN(1, [rgb redComponent])) * 255),
    (unsigned)lround(MAX(0, MIN(1, [rgb greenComponent])) * 255),
    (unsigned)lround(MAX(0, MIN(1, [rgb blueComponent])) * 255)];
}

static NSDictionary *Cell(NSAttributedString *text, NSUInteger index,
                          NSUInteger depth)
{
  NSArray *stack = [text attribute:BeanTableCellsAttribute atIndex:index
    effectiveRange:NULL];
  return [stack count] > depth ? [stack objectAtIndex:depth] : nil;
}

static NSUInteger CellEnd(NSAttributedString *text, NSUInteger index,
                          NSUInteger limit, NSUInteger depth)
{
  NSDictionary *cell = Cell(text, index, depth);
  NSUInteger end = index;
  do
    {
      NSRange range;
      [text attribute:BeanTableCellsAttribute atIndex:end
        effectiveRange:&range];
      end = MIN(limit, NSMaxRange(range));
    }
  while (end < limit && [Cell(text, end, depth) isEqual:cell]);
  return end;
}

static la_ssize_t ZipWrite(struct archive *archive, void *context,
                           const void *bytes, size_t length)
{
  [(NSMutableData *)context appendBytes:bytes length:length];
  return length;
}

@interface BeanDOCXWriter : NSObject
{
  NSAttributedString *text;
  NSDictionary *settings;
  NSMutableDictionary *parts;
  NSMutableArray *relationships;
  xmlBufferPtr buffer;
  xmlTextWriterPtr writer;
  NSError *failure;
  NSUInteger imageCount;
  CGFloat contentWidth;
  NSMutableDictionary *pageParts;
}

- (NSData *)write:(NSAttributedString *)source
       attributes:(NSDictionary *)attributes error:(NSError **)error;
- (void)blocks:(NSRange)range depth:(NSUInteger)depth;

@end

@implementation BeanDOCXWriter

- (void)dealloc
{
  DESTROY(pageParts);
  if (writer) xmlFreeTextWriter(writer);
  if (buffer) xmlBufferFree(buffer);
  DESTROY(text);
  DESTROY(settings);
  DESTROY(parts);
  DESTROY(relationships);
  DESTROY(failure);
  DEALLOC;
}

- (void)fail:(NSString *)message
{
  if (!failure)
    ASSIGN(failure, [NSError errorWithDomain:@"BeanWordExport" code:1
      userInfo:[NSDictionary dictionaryWithObject:message
        forKey:NSLocalizedDescriptionKey]]);
}

- (BOOL)beginXML:(const char *)root
{
  if (failure) return NO;
  buffer = xmlBufferCreate();
  writer = buffer ? xmlNewTextWriterMemory(buffer, 0) : NULL;
  if (!writer)
    {
      [self fail:@"There is not enough memory to create the Word document."];
      return NO;
    }
  xmlTextWriterStartDocument(writer, NULL, "UTF-8", "yes");
  Start(writer, root);
  return YES;
}

- (void)finishXML:(NSString *)path
{
  if (xmlTextWriterEndDocument(writer) < 0)
    [self fail:@"The Word document XML could not be encoded."];
  else
    [parts setObject:[NSData dataWithBytes:xmlBufferContent(buffer)
      length:xmlBufferLength(buffer)] forKey:path];
  xmlFreeTextWriter(writer);
  xmlBufferFree(buffer);
  writer = NULL;
  buffer = NULL;
}

- (NSString *)relationship:(NSString *)kind target:(NSString *)target
                 external:(BOOL)external
{
  NSString *identifier = [NSString stringWithFormat:@"rId%lu",
    (unsigned long)[relationships count] + 1];
  [relationships addObject:[NSDictionary dictionaryWithObjectsAndKeys:
    identifier, @"id", kind, @"kind", target, @"target",
    [NSNumber numberWithBool:external], @"external", nil]];
  return identifier;
}

static NSString *OutlineStyle(NSInteger level)
{
  return [NSString stringWithFormat:@"%@%ld", level > 0 ? @"Heading" : @"TOC",
    labs(level)];
}

- (void)outlineStyles
{
  NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
  NSUInteger i = 0;
  while (i < [text length])
    {
      NSRange range;
      NSInteger level = [[text attribute:BeanOutlineAttribute atIndex:i
        effectiveRange:&range] integerValue];
      if (level && level >= -9 && level <= 9) [used addIndex:level + 9];
      i = NSMaxRange(range);
    }
  if (![used count] || ![self beginXML:"w:styles"]) return;
  Attribute(writer, "xmlns:w", WordNS);
  for (i = [used firstIndex]; i != NSNotFound; i = [used indexGreaterThanIndex:i])
    {
      NSInteger level = (NSInteger)i - 9;
      Start(writer, "w:style");
      Attribute(writer, "w:type", @"paragraph");
      Attribute(writer, "w:styleId", OutlineStyle(level));
      Value(writer, "w:name", [NSString stringWithFormat:@"%@ %ld",
        level > 0 ? @"heading" : @"toc", labs(level)]);
      if (level > 0)
        {
          Start(writer, "w:pPr");
          Value(writer, "w:outlineLvl",
            [[NSNumber numberWithInteger:level - 1] stringValue]);
          End(writer);
        }
      End(writer);
    }
  [self finishXML:@"word/styles.xml"];
  [self relationship:@"styles" target:@"styles.xml" external:NO];
}

- (void)paragraphProperties:(NSDictionary *)attributes
{
  NSParagraphStyle *p = [attributes objectForKey:NSParagraphStyleAttributeName];
  if (!p) p = [NSParagraphStyle defaultParagraphStyle];
  Start(writer, "w:pPr");
  NSInteger level = [[attributes objectForKey:BeanOutlineAttribute] integerValue];
  if (level) Value(writer, "w:pStyle", OutlineStyle(level));
  NSArray *tabs = [p tabStops];
  if ([tabs count])
    {
      Start(writer, "w:tabs");
      NSEnumerator *enumerator = [tabs objectEnumerator];
      NSTextTab *tab;
      while ((tab = [enumerator nextObject]))
        {
          Start(writer, "w:tab");
          NSString *type = @"left";
          if ([tab tabStopType] == NSRightTabStopType) type = @"right";
          else if ([tab tabStopType] == NSCenterTabStopType) type = @"center";
          else if ([tab tabStopType] == NSDecimalTabStopType) type = @"decimal";
          Attribute(writer, "w:val", type);
          Attribute(writer, "w:pos", Measure([tab location], 20));
          NSString *leader = [[tab options] objectForKey:BeanTabLeaderOption];
          if ([[NSArray arrayWithObjects:@"dot", @"hyphen", @"underscore",
                @"heavy", @"middleDot", @"none", nil] containsObject:leader])
            Attribute(writer, "w:leader", leader);
          End(writer);
        }
      End(writer);
    }
  Start(writer, "w:spacing");
  Attribute(writer, "w:before", Measure(MAX(0, [p paragraphSpacingBefore]),
    20));
  Attribute(writer, "w:after", Measure(MAX(0, [p paragraphSpacing]), 20));
  if ([p lineHeightMultiple] > 0)
    {
      Attribute(writer, "w:line", Measure([p lineHeightMultiple], 240));
      Attribute(writer, "w:lineRule", @"auto");
    }
  else if ([p minimumLineHeight] > 0 || [p lineSpacing] > 0)
    {
      NSFont *font = [attributes objectForKey:NSFontAttributeName];
      CGFloat height = MAX([p minimumLineHeight],
        [p lineSpacing] > 0
        ? [font defaultLineHeightForFont] + [p lineSpacing] : 0);
      Attribute(writer, "w:line", Measure(height, 20));
      Attribute(writer, "w:lineRule", [p maximumLineHeight] > 0
        && [p maximumLineHeight] == [p minimumLineHeight] ? @"exact" :
          @"atLeast");
    }
  End(writer);
  Start(writer, "w:ind");
  Attribute(writer, "w:left", Measure([p headIndent], 20));
  CGFloat tail = [p tailIndent];
  Attribute(writer, "w:right", Measure(tail > 0 ? contentWidth - tail : -tail,
    20));
  CGFloat first = [p firstLineHeadIndent] - [p headIndent];
  Attribute(writer, first < 0 ? "w:hanging" : "w:firstLine",
    Measure(fabs(first), 20));
  End(writer);
  if ([p baseWritingDirection] == NSWritingDirectionRightToLeft)
    Value(writer, "w:bidi", @"1");
  NSString *alignment = @"left";
  if ([p alignment] == NSCenterTextAlignment) alignment = @"center";
  else if ([p alignment] == NSRightTextAlignment) alignment = @"right";
  else if ([p alignment] == NSJustifiedTextAlignment) alignment = @"both";
  Value(writer, "w:jc", alignment);
  End(writer);
}

- (void)runProperties:(NSDictionary *)attributes
{
  NSFont *font = [attributes objectForKey:NSFontAttributeName];
  if (!font) font = [NSFont userFontOfSize:12];
  NSFontTraitMask traits = [[NSFontManager sharedFontManager]
    traitsOfFont:font];
  Start(writer, "w:rPr");
  Start(writer, "w:rFonts");
  Attribute(writer, "w:ascii", [font familyName]);
  Attribute(writer, "w:hAnsi", [font familyName]);
  Attribute(writer, "w:eastAsia", [font familyName]);
  Attribute(writer, "w:cs", [font familyName]);
  End(writer);
  Value(writer, "w:b", traits & NSBoldFontMask ? @"1" : @"0");
  Value(writer, "w:i", traits & NSItalicFontMask ? @"1" : @"0");
  if ([[attributes objectForKey:NSStrikethroughStyleAttributeName] intValue])
    Value(writer, "w:strike", @"1");
  NSString *color = Color([attributes
    objectForKey:NSForegroundColorAttributeName]);
  if (color) Value(writer, "w:color", color);
  NSNumber *kern = [attributes objectForKey:NSKernAttributeName];
  if (kern) Value(writer, "w:spacing", Measure([kern doubleValue], 20));
  NSNumber *offset = [attributes objectForKey:NSBaselineOffsetAttributeName];
  if (offset) Value(writer, "w:position", Measure([offset doubleValue], 2));
  Value(writer, "w:sz", Measure([font pointSize], 2));
  Value(writer, "w:szCs", Measure([font pointSize], 2));
  NSInteger underline = [[attributes objectForKey:NSUnderlineStyleAttributeName]
    integerValue];
  if (underline)
    Value(writer, "w:u", (underline & 0xF) == NSUnderlineStyleDouble
      ? @"double" : @"single");
  color = Color([attributes objectForKey:NSBackgroundColorAttributeName]);
  if (color)
    {
      Start(writer, "w:shd");
      Attribute(writer, "w:val", @"clear");
      Attribute(writer, "w:fill", color);
      End(writer);
    }
  NSInteger superscript = [[attributes objectForKey:NSSuperscriptAttributeName]
    integerValue];
  if (superscript)
    Value(writer, "w:vertAlign", superscript > 0 ? @"superscript" :
      @"subscript");
  End(writer);
}

- (void)image:(NSTextAttachment *)attachment
{
  NSFileWrapper *file = [attachment fileWrapper];
  NSData *data = [file isRegularFile] ? [file regularFileContents] : nil;
  id cell = [attachment attachmentCell];
  NSImage *image = [cell respondsToSelector:@selector(image)] ? [cell image] :
    nil;
  NSSize size = [cell cellSize];
  if (size.width <= 0 || size.height <= 0) size = [image size];
  NSString *extension = nil;
  const unsigned char *bytes = [data bytes];
  NSUInteger length = [data length];
  if (length >= 8 && !memcmp(bytes, "\x89PNG\r\n\x1a\n", 8)) extension = @"png";
  else if (length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255)
    extension = @"jpg";
  else if (length >= 6 && (!memcmp(bytes, "GIF87a", 6)
      || !memcmp(bytes, "GIF89a", 6))) extension = @"gif";
  else if (length >= 2 && bytes[0] == 'B' && bytes[1] == 'M') extension =
    @"bmp";
  else if (length >= 4 && (!memcmp(bytes, "II\x2a\0", 4)
      || !memcmp(bytes, "MM\0\x2a", 4))) extension = @"tif";
  /* A file attachment must decode as an image, not merely have an icon. */
  if (file)
    {
      NSImage *decoded = data ? AUTORELEASE([[NSImage alloc]
        initWithData:data]) : nil;
      if (!decoded || ![decoded isValid])
        {
          [self fail:@"An attachment is not a supported image."];
          return;
        }
      if (!extension) image = decoded;
    }
  if (!extension && image)
    {
      NSBitmapImageRep *bitmap = [NSBitmapImageRep
        imageRepWithData:[image TIFFRepresentation]];
      data = [bitmap representationUsingType:NSPNGFileType
        properties:[NSDictionary dictionary]];
      extension = @"png";
    }
  if (!extension || ![data length] || !isfinite(size.width)
      || !isfinite(size.height) || size.width <= 0 || size.height <= 0)
    {
      [self fail:@"An attachment cannot be exported as a Word image. "
        @"Replace it with an image before saving as DOCX."];
      return;
    }
  imageCount++;
  NSString *name = [NSString stringWithFormat:@"image%lu.%@",
    (unsigned long)imageCount, extension];
  NSString *path = [@"media" stringByAppendingPathComponent:name];
  [parts setObject:data forKey:[@"word" stringByAppendingPathComponent:path]];
  NSString *rid = [self relationship:@"image" target:path external:NO];
  NSString *cx = Measure(size.width, 12700), *cy = Measure(size.height, 12700);
  Start(writer, "w:drawing");
  Start(writer, "wp:inline");
  Attribute(writer, "distT", @"0"); Attribute(writer, "distB", @"0");
  Attribute(writer, "distL", @"0"); Attribute(writer, "distR", @"0");
  Start(writer, "wp:extent");
  Attribute(writer, "cx", cx); Attribute(writer, "cy", cy); End(writer);
  Start(writer, "wp:docPr");
  Attribute(writer, "id", Measure(imageCount, 1));
  Attribute(writer, "name", name); End(writer);
  Start(writer, "a:graphic"); Start(writer, "a:graphicData");
  Attribute(writer, "uri",
    @"http://schemas.openxmlformats.org/drawingml/2006/picture");
  Start(writer, "pic:pic"); Start(writer, "pic:nvPicPr");
  Start(writer, "pic:cNvPr"); Attribute(writer, "id", @"0");
  Attribute(writer, "name", name); End(writer);
  Start(writer, "pic:cNvPicPr"); End(writer); End(writer);
  Start(writer, "pic:blipFill"); Start(writer, "a:blip");
  Attribute(writer, "r:embed", rid); End(writer);
  Start(writer, "a:stretch"); Start(writer, "a:fillRect"); End(writer);
  End(writer); End(writer);
  Start(writer, "pic:spPr"); Start(writer, "a:xfrm");
  Start(writer, "a:off"); Attribute(writer, "x", @"0");
  Attribute(writer, "y", @"0"); End(writer);
  Start(writer, "a:ext"); Attribute(writer, "cx", cx);
  Attribute(writer, "cy", cy); End(writer); End(writer);
  Start(writer, "a:prstGeom"); Attribute(writer, "prst", @"rect");
  Start(writer, "a:avLst"); End(writer); End(writer); End(writer);
  End(writer); End(writer); End(writer); End(writer); End(writer);
}

- (void)run:(NSRange)range attributes:(NSDictionary *)attributes
{
  id link = [attributes objectForKey:NSLinkAttributeName];
  NSString *target = [link isKindOfClass:[NSURL class]] ? [link absoluteString]
    : [link isKindOfClass:[NSString class]] ? link : nil;
  if ([target length])
    {
      Start(writer, "w:hyperlink");
      Attribute(writer, "r:id", [self relationship:@"hyperlink"
        target:target external:YES]);
    }
  Start(writer, "w:r");
  [self runProperties:attributes];
  NSString *string = [text string];
  NSUInteger i = range.location;
  while (i < NSMaxRange(range) && !failure)
    {
      unichar c = [string characterAtIndex:i];
      if (c == '\t') { Start(writer, "w:tab"); End(writer); i++; }
      else if (c == '\f' || c == '\r' || c == 0x2028)
        {
          Start(writer, "w:br");
          if (c == '\f') Attribute(writer, "w:type", @"page");
          End(writer); i++;
        }
      else if (c == NSAttachmentCharacter)
        {
          NSTextAttachment *attachment = [attributes
            objectForKey:NSAttachmentAttributeName];
          if (attachment) [self image:attachment];
          else [self fail:@"The document contains an image placeholder "
            @"without an attachment."];
          i++;
        }
      else
        {
          NSUInteger start = i;
          do
            {
              i++;
              if (i == NSMaxRange(range)) break;
              c = [string characterAtIndex:i];
            }
          while (c != '\t' && c != '\f' && c != '\r' && c != 0x2028
              && c != NSAttachmentCharacter);
          Start(writer, "w:t"); Attribute(writer, "xml:space", @"preserve");
          xmlTextWriterWriteString(writer, BAD_CAST [[string
            substringWithRange:NSMakeRange(start, i - start)] UTF8String]);
          End(writer);
        }
    }
  End(writer);
  if ([target length]) End(writer);
}

- (void)paragraph:(NSRange)range
{
  Start(writer, "w:p");
  NSDictionary *attributes = range.location < [text length]
    ? [text attributesAtIndex:range.location effectiveRange:NULL]
    : [NSDictionary dictionary];
  [self paragraphProperties:attributes];
  NSUInteger i = range.location;
  while (i < NSMaxRange(range) && !failure)
    {
      NSRange run;
      attributes = [text attributesAtIndex:i effectiveRange:&run];
      NSUInteger end = MIN(NSMaxRange(run), NSMaxRange(range));
      /* Do not split a Unicode scalar at an attributed-run boundary. */
      if (end < NSMaxRange(range))
        {
          unichar last = [[text string] characterAtIndex:end - 1];
          if (last >= 0xD800 && last <= 0xDBFF) end++;
        }
      run = NSMakeRange(i, end - i);
      [self run:run attributes:attributes];
      i = NSMaxRange(run);
    }
  End(writer);
}

- (NSUInteger)tableAt:(NSUInteger)start limit:(NSUInteger)limit
                 depth:(NSUInteger)depth
{
  NSDictionary *first = Cell(text, start, depth);
  NSString *identifier = [first objectForKey:@"id"];
  NSMutableArray *cells = [NSMutableArray array];
  NSMutableSet *edges = [NSMutableSet setWithObject:[NSNumber numberWithInt:0]];
  NSUInteger end = start;
  while (end < limit)
    {
      NSDictionary *cell = Cell(text, end, depth);
      if (![[cell objectForKey:@"id"] isEqual:identifier]) break;
      NSUInteger next = CellEnd(text, end, limit, depth);
      CGFloat x = [[cell objectForKey:@"x"] doubleValue];
      CGFloat width = [[cell objectForKey:@"width"] doubleValue];
      if (!isfinite(x) || !isfinite(width) || x < 0 || width <= 0)
        { [self fail:@"A table has invalid column dimensions."]; return limit; }
      [edges addObject:[NSNumber numberWithLongLong:llround(x * 20)]];
      [edges addObject:[NSNumber numberWithLongLong:llround((x + width) * 20)]];
      [cells addObject:[NSDictionary dictionaryWithObjectsAndKeys:cell, @"cell",
        [NSValue valueWithRange:NSMakeRange(end, next - end)], @"range", nil]];
      end = next;
    }
  NSArray *grid = [[edges allObjects]
    sortedArrayUsingSelector:@selector(compare:)];
  Start(writer, "w:tbl"); Start(writer, "w:tblPr");
  Start(writer, "w:tblW"); Attribute(writer, "w:type", @"dxa");
  Attribute(writer, "w:w", [[grid lastObject] stringValue]); End(writer);
  Value(writer, "w:jc", @"center");
  Start(writer, "w:tblLayout"); Attribute(writer, "w:type", @"fixed");
  End(writer); End(writer);
  Start(writer, "w:tblGrid");
  NSUInteger i;
  for (i = 1; i < [grid count]; i++)
    {
      Start(writer, "w:gridCol");
      Attribute(writer, "w:w", Measure([[grid objectAtIndex:i] doubleValue]
        - [[grid objectAtIndex:i - 1] doubleValue], 1));
      End(writer);
    }
  End(writer);
  id row = nil;
  NSEnumerator *enumerator = [cells objectEnumerator];
  NSDictionary *entry;
  while ((entry = [enumerator nextObject]) && !failure)
    {
      NSDictionary *cell = [entry objectForKey:@"cell"];
      id nextRow = [cell objectForKey:@"row"];
      if (![row isEqual:nextRow])
        {
          if (row) End(writer);
          Start(writer, "w:tr"); row = nextRow;
        }
      Start(writer, "w:tc"); Start(writer, "w:tcPr");
      CGFloat width = [[cell objectForKey:@"width"] doubleValue];
      Start(writer, "w:tcW"); Attribute(writer, "w:type", @"dxa");
      Attribute(writer, "w:w", Measure(width, 20)); End(writer);
      CGFloat x = [[cell objectForKey:@"x"] doubleValue];
      NSUInteger left = [grid indexOfObject:
        [NSNumber numberWithLongLong:llround(x * 20)]];
      NSUInteger right = [grid indexOfObject:
        [NSNumber numberWithLongLong:llround((x + width) * 20)]];
      if (right > left + 1) Value(writer, "w:gridSpan", Measure(right - left,
        1));
      NSArray *borders = [cell objectForKey:@"borders"];
      if ([borders count])
        {
          Start(writer, "w:tcBorders");
          /* OOXML order is top, left, bottom, right. Bean stores L/R/T/B. */
          const NSUInteger indices[] = {2, 0, 3, 1};
          const char *names[] = {"w:top", "w:left", "w:bottom", "w:right"};
          for (i = 0; i < 4; i++)
            if (indices[i] < [borders count])
              {
                NSDictionary *border = [borders objectAtIndex:indices[i]];
                CGFloat thickness = [[border objectForKey:@"width"]
                  doubleValue];
                Start(writer, names[i]);
                Attribute(writer, "w:val", thickness > 0 ? @"single" : @"nil");
                if (thickness > 0)
                  {
                    Attribute(writer, "w:sz", Measure(thickness, 8));
                    Attribute(writer, "w:color", [border
                      objectForKey:@"color"]);
                  }
                End(writer);
              }
          End(writer);
        }
      if ([cell objectForKey:@"fill"])
        {
          Start(writer, "w:shd"); Attribute(writer, "w:val", @"clear");
          Attribute(writer, "w:fill", [cell objectForKey:@"fill"]); End(writer);
        }
      Start(writer, "w:tcMar");
      const char *margins[] = {"w:top", "w:left", "w:bottom", "w:right"};
      for (i = 0; i < 4; i++)
        {
          Start(writer, margins[i]); Attribute(writer, "w:type", @"dxa");
          Attribute(writer, "w:w", @"80"); End(writer);
        }
      End(writer); End(writer);
      NSRange cellRange = [[entry objectForKey:@"range"] rangeValue];
      [self blocks:cellRange depth:depth + 1];
      /* Word requires a paragraph after a nested table at the end of a cell. */
      if (cellRange.length && Cell(text, NSMaxRange(cellRange) - 1, depth + 1))
        { Start(writer, "w:p"); End(writer); }
      End(writer);
    }
  if (row) End(writer);
  End(writer);
  return end;
}

- (void)blocks:(NSRange)range depth:(NSUInteger)depth
{
  NSUInteger i = range.location;
  if (!range.length) { [self paragraph:range]; return; }
  while (i < NSMaxRange(range) && !failure)
    {
      if (Cell(text, i, depth))
        { i = [self tableAt:i limit:NSMaxRange(range) depth:depth]; continue; }
      NSUInteger end = i;
      while (end < NSMaxRange(range)
          && [[text string] characterAtIndex:end] != '\n'
          && [[text string] characterAtIndex:end] != 0x2029
          && !Cell(text, end, depth)) end++;
      [self paragraph:NSMakeRange(i, end - i)];
      i = end;
      if (i < NSMaxRange(range) && !Cell(text, i, depth)) i++;
    }
}

- (void)section
{
  NSSize paper = [[settings objectForKey:NSPaperSizeDocumentAttribute]
    sizeValue];
  if (paper.width <= 0 || paper.height <= 0) paper = NSMakeSize(612, 792);
  Start(writer, "w:sectPr");
  NSEnumerator *kinds = [[NSArray arrayWithObjects:@"header", @"footer", nil]
    objectEnumerator];
  NSString *kind;
  while ((kind = [kinds nextObject]))
    if ([pageParts objectForKey:kind])
      {
        Start(writer, [kind isEqual:@"header"]
          ? "w:headerReference" : "w:footerReference");
        Attribute(writer, "w:type", @"default");
        Attribute(writer, "r:id", [pageParts objectForKey:kind]);
        End(writer);
      }
  Start(writer, "w:pgSz");
  Attribute(writer, "w:w", Measure(paper.width, 20));
  Attribute(writer, "w:h", Measure(paper.height, 20));
  if (paper.width > paper.height) Attribute(writer, "w:orient", @"landscape");
  End(writer); Start(writer, "w:pgMar");
  NSArray *keys = [NSArray arrayWithObjects:NSTopMarginDocumentAttribute,
    NSRightMarginDocumentAttribute, NSBottomMarginDocumentAttribute,
    NSLeftMarginDocumentAttribute, nil];
  const char *names[] = {"w:top", "w:right", "w:bottom", "w:left"};
  NSUInteger i;
  for (i = 0; i < 4; i++)
    {
      NSNumber *number = [settings objectForKey:[keys objectAtIndex:i]];
      Attribute(writer, names[i], Measure(number ? [number doubleValue] : 72,
        20));
    }
  NSNumber *top = [settings objectForKey:NSTopMarginDocumentAttribute];
  NSNumber *bottom = [settings objectForKey:NSBottomMarginDocumentAttribute];
  Attribute(writer, "w:header", Measure(MIN(24, MAX(0,
    (top ? [top doubleValue] : 72) / 3)), 20));
  Attribute(writer, "w:footer", Measure(MIN(24, MAX(0,
    (bottom ? [bottom doubleValue] : 72) / 3)), 20));
  Attribute(writer, "w:gutter", @"0"); End(writer);
  if ([pageParts count])
    {
      Start(writer, "w:pgNumType");
      NSDictionary *decorations = BeanPageDecorations([settings
        objectForKey:BeanPageDecorationsKey]);
      Attribute(writer, "w:start", [[decorations objectForKey:@"start"]
        stringValue]);
      End(writer);
    }
  End(writer);
}

- (void)pageRun
{
  Start(writer, "w:r");
  [self runProperties:[NSDictionary dictionaryWithObject:
    [NSFont fontWithName:@"DejaVu Sans" size:10]
      ?: [NSFont systemFontOfSize:10] forKey:NSFontAttributeName]];
}

- (void)pageTemplate:(NSString *)value
{
  NSUInteger offset = 0;
  while (offset < [value length])
    {
      NSRange range = NSMakeRange(offset, [value length] - offset);
      NSRange page = [value rangeOfString:@"{page}" options:0 range:range];
      NSRange pages = [value rangeOfString:@"{pages}" options:0 range:range];
      BOOL total = pages.location < page.location;
      NSRange field = total ? pages : page;
      NSUInteger end = field.location == NSNotFound ? [value length]
        : field.location;
      if (end > offset)
        {
          NSString *literal = [value substringWithRange:
            NSMakeRange(offset, end - offset)];
          NSArray *lines = [literal componentsSeparatedByCharactersInSet:
            [NSCharacterSet newlineCharacterSet]];
          NSUInteger index;
          [self pageRun];
          for (index = 0; index < [lines count]; index++)
            {
              if (index) { Start(writer, "w:br"); End(writer); }
              Start(writer, "w:t");
              Attribute(writer, "xml:space", @"preserve");
              xmlTextWriterWriteString(writer,
                BAD_CAST [[lines objectAtIndex:index] UTF8String]);
              End(writer);
            }
          End(writer);
        }
      if (field.location == NSNotFound) break;
      Start(writer, "w:fldSimple");
      Attribute(writer, "w:instr", total ? @" NUMPAGES " : @" PAGE ");
      Attribute(writer, "w:dirty", @"true");
      [self pageRun]; Start(writer, "w:t");
      xmlTextWriterWriteString(writer, BAD_CAST "1");
      End(writer); End(writer); End(writer);
      offset = NSMaxRange(field);
    }
}

- (void)pageDecorations
{
  NSDictionary *decorations = BeanPageDecorations([settings
    objectForKey:BeanPageDecorationsKey]);
  if (!BeanHasPageDecorations(decorations)) return;
  pageParts = [[NSMutableDictionary alloc] init];
  NSArray *kinds = [NSArray arrayWithObjects:@"header", @"footer", nil];
  NSUInteger row, column;
  for (row = 0; row < 2; row++)
    {
      NSString *kind = [kinds objectAtIndex:row];
      NSArray *values = [decorations objectForKey:kind];
      if (![[values componentsJoinedByString:@""] length]) continue;
      NSString *name = [kind stringByAppendingString:@"1.xml"];
      [pageParts setObject:[self relationship:kind target:name external:NO]
        forKey:kind];
      if (![self beginXML:row ? "w:ftr" : "w:hdr"]) return;
      Attribute(writer, "xmlns:w", WordNS);
      Start(writer, "w:p"); Start(writer, "w:pPr");
      Start(writer, "w:tabs");
      for (column = 1; column < 3; column++)
        {
          Start(writer, "w:tab");
          Attribute(writer, "w:val", column == 1 ? @"center" : @"right");
          Attribute(writer, "w:pos", Measure(contentWidth * column / 2, 20));
          End(writer);
        }
      End(writer);
      Start(writer, "w:spacing");
      Attribute(writer, "w:before", @"0"); Attribute(writer, "w:after", @"0");
      End(writer); End(writer);
      for (column = 0; column < 3; column++)
        {
          if (column)
            { [self pageRun]; Start(writer, "w:tab");
              End(writer); End(writer); }
          [self pageTemplate:[values objectAtIndex:column]];
        }
      End(writer);
      [self finishXML:[@"word" stringByAppendingPathComponent:name]];
    }
  if (![self beginXML:"w:settings"]) return;
  Attribute(writer, "xmlns:w", WordNS);
  Value(writer, "w:updateFields", @"true");
  [self finishXML:@"word/settings.xml"];
  [self relationship:@"settings" target:@"settings.xml" external:NO];
}

- (void)document
{
  if (![self beginXML:"w:document"]) return;
  Attribute(writer, "xmlns:w", WordNS);
  Attribute(writer, "xmlns:r", OfficeRelNS);
  Attribute(writer, "xmlns:wp",
    @"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing");
  Attribute(writer, "xmlns:a",
    @"http://schemas.openxmlformats.org/drawingml/2006/main");
  Attribute(writer, "xmlns:pic",
    @"http://schemas.openxmlformats.org/drawingml/2006/picture");
  Start(writer, "w:body");
  [self blocks:NSMakeRange(0, [text length]) depth:0];
  [self section]; End(writer);
  [self finishXML:@"word/document.xml"];
}

- (void)packageRelationships
{
  if (![self beginXML:"Relationships"]) return;
  Attribute(writer, "xmlns", PackageRelNS);
  NSEnumerator *enumerator = [relationships objectEnumerator];
  NSDictionary *rel;
  while ((rel = [enumerator nextObject]))
    {
      Start(writer, "Relationship");
      Attribute(writer, "Id", [rel objectForKey:@"id"]);
      Attribute(writer, "Type", [OfficeRelNS stringByAppendingFormat:
        @"/%@", [rel objectForKey:@"kind"]]);
      Attribute(writer, "Target", [rel objectForKey:@"target"]);
      if ([[rel objectForKey:@"external"] boolValue])
        Attribute(writer, "TargetMode", @"External");
      End(writer);
    }
  [self finishXML:@"word/_rels/document.xml.rels"];
  if (![self beginXML:"Relationships"]) return;
  Attribute(writer, "xmlns", PackageRelNS);
  Start(writer, "Relationship"); Attribute(writer, "Id", @"document");
  Attribute(writer, "Type", [OfficeRelNS
    stringByAppendingString:@"/officeDocument"]);
  Attribute(writer, "Target", @"word/document.xml"); End(writer);
  Start(writer, "Relationship"); Attribute(writer, "Id", @"properties");
  Attribute(writer, "Type", [PackageRelNS stringByAppendingString:
    @"/metadata/core-properties"]);
  Attribute(writer, "Target", @"docProps/core.xml"); End(writer);
  [self finishXML:@"_rels/.rels"];
}

- (void)properties
{
  if (![self beginXML:"cp:coreProperties"]) return;
  Attribute(writer, "xmlns:cp",
    @"http://schemas.openxmlformats.org/package/2006/metadata/core-properties");
  Attribute(writer, "xmlns:dc", @"http://purl.org/dc/elements/1.1/");
  NSArray *keys = [NSArray arrayWithObjects:NSTitleDocumentAttribute,
    NSSubjectDocumentAttribute, NSAuthorDocumentAttribute,
    NSCommentDocumentAttribute, nil];
  const char *names[] = {"dc:title", "dc:subject", "dc:creator",
    "dc:description"};
  NSUInteger i;
  for (i = 0; i < [keys count]; i++)
    {
      NSString *value = [settings objectForKey:[keys objectAtIndex:i]];
      if ([value length])
        {
          Start(writer, names[i]);
          xmlTextWriterWriteString(writer, BAD_CAST [value UTF8String]);
          End(writer);
        }
    }
  Start(writer, "cp:lastModifiedBy");
  xmlTextWriterWriteString(writer, BAD_CAST "Bean"); End(writer);
  [self finishXML:@"docProps/core.xml"];
}

- (void)contentTypes
{
  if (![self beginXML:"Types"]) return;
  Attribute(writer, "xmlns",
    @"http://schemas.openxmlformats.org/package/2006/content-types");
  NSDictionary *types = [NSDictionary dictionaryWithObjectsAndKeys:
    @"application/vnd.openxmlformats-package.relationships+xml", @"rels",
    @"application/xml", @"xml", @"image/png", @"png", @"image/jpeg", @"jpg",
    @"image/gif", @"gif", @"image/bmp", @"bmp", @"image/tiff", @"tif", nil];
  NSEnumerator *enumerator = [[[types allKeys]
    sortedArrayUsingSelector:@selector(compare:)] objectEnumerator];
  NSString *extension;
  while ((extension = [enumerator nextObject]))
    {
      Start(writer, "Default"); Attribute(writer, "Extension", extension);
      Attribute(writer, "ContentType", [types objectForKey:extension]);
        End(writer);
    }
  if ([parts objectForKey:@"word/styles.xml"])
    {
      Start(writer, "Override"); Attribute(writer, "PartName", @"/word/styles.xml");
      Attribute(writer, "ContentType",
        @"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml");
      End(writer);
    }
  Start(writer, "Override"); Attribute(writer, "PartName",
    @"/word/document.xml");
  Attribute(writer, "ContentType", @"application/vnd.openxmlformats-officedocument."
    @"wordprocessingml.document.main+xml"); End(writer);
  Start(writer, "Override"); Attribute(writer, "PartName",
    @"/docProps/core.xml");
  Attribute(writer, "ContentType",
    @"application/vnd.openxmlformats-package.core-properties+xml"); End(writer);
  NSEnumerator *kinds = [[pageParts allKeys] objectEnumerator];
  NSString *kind;
  while ((kind = [kinds nextObject]))
    {
      Start(writer, "Override");
      Attribute(writer, "PartName", [NSString stringWithFormat:
        @"/word/%@1.xml", kind]);
      Attribute(writer, "ContentType", [NSString stringWithFormat:
        @"application/vnd.openxmlformats-officedocument.wordprocessingml.%@+xml",
        kind]);
      End(writer);
    }
  if ([pageParts count])
    {
      Start(writer, "Override");
      Attribute(writer, "PartName", @"/word/settings.xml");
      Attribute(writer, "ContentType",
        @"application/vnd.openxmlformats-officedocument."
        @"wordprocessingml.settings+xml");
      End(writer);
    }
  [self finishXML:@"[Content_Types].xml"];
}

- (NSData *)zip
{
  NSMutableData *data = [NSMutableData data];
  struct archive *zip = archive_write_new();
  /* DOCX is a file package, not a block device. Do not append libarchive's
     default block padding after the ZIP end-of-central-directory record. */
  BOOL ok = archive_write_set_format_zip(zip) == ARCHIVE_OK
    && archive_write_set_bytes_in_last_block(zip, 1) == ARCHIVE_OK
    && archive_write_open(zip, data, NULL, ZipWrite, NULL) == ARCHIVE_OK;
  NSEnumerator *enumerator = [[[parts allKeys]
    sortedArrayUsingSelector:@selector(compare:)] objectEnumerator];
  NSString *name;
  while (ok && (name = [enumerator nextObject]))
    {
      NSData *part = [parts objectForKey:name];
      struct archive_entry *entry = archive_entry_new();
      archive_entry_set_pathname(entry, [name UTF8String]);
      archive_entry_set_size(entry, [part length]);
      archive_entry_set_filetype(entry, AE_IFREG);
      archive_entry_set_perm(entry, 0644);
      ok = archive_write_header(zip, entry) == ARCHIVE_OK;
      NSUInteger offset = 0;
      while (ok && offset < [part length])
        {
          la_ssize_t count = archive_write_data(zip,
            (const char *)[part bytes] + offset, [part length] - offset);
          if (count <= 0) ok = NO;
          else offset += count;
        }
      archive_entry_free(entry);
    }
  if (archive_write_close(zip) != ARCHIVE_OK) ok = NO;
  archive_write_free(zip);
  if (!ok) { [self fail:@"The Word ZIP package could not be written."]; return
    nil; }
  return data;
}

- (NSData *)write:(NSAttributedString *)source
       attributes:(NSDictionary *)attributes error:(NSError **)error
{
  if (error) *error = nil;
  if (!source)
    { [self fail:@"There is no document to export."]; }
  else
    {
      /* XML 1.0 cannot represent arbitrary controls or unpaired surrogates.
         Reject those instead of silently truncating the user's text. */
      NSMutableString *string = [NSMutableString stringWithString:[source string]];
      NSDictionary *decorations = BeanPageDecorations([attributes
        objectForKey:BeanPageDecorationsKey]);
      NSEnumerator *kinds = [[NSArray arrayWithObjects:@"header", @"footer", nil]
        objectEnumerator];
      NSString *kind;
      while ((kind = [kinds nextObject]))
        [string appendString:[[decorations objectForKey:kind]
          componentsJoinedByString:@""] ?: @""];
      NSUInteger i;
      for (i = 0; i < [string length]; i++)
        {
          unichar c = [string characterAtIndex:i];
          if (c >= 0xD800 && c <= 0xDBFF && i + 1 < [string length]
              && [string characterAtIndex:i + 1] >= 0xDC00
              && [string characterAtIndex:i + 1] <= 0xDFFF) { i++; continue; }
          if ((c < 32 && c != '\t' && c != '\n' && c != '\r' && c != '\f')
              || (c >= 0xD800 && c <= 0xDFFF) || c >= 0xFFFE)
            {
              [self fail:@"The document contains a character that Word XML "
                @"cannot represent. Remove the invalid control character "
                @"before saving as DOCX."];
              break;
            }
        }
    }
  if (failure) { if (error) *error = failure; return nil; }
  ASSIGNCOPY(text, source);
  ASSIGNCOPY(settings, attributes ? attributes : [NSDictionary dictionary]);
  parts = [[NSMutableDictionary alloc] init];
  relationships = [[NSMutableArray alloc] init];
  NSSize paper = [[settings objectForKey:NSPaperSizeDocumentAttribute]
    sizeValue];
  contentWidth = (paper.width > 0 ? paper.width : 612)
    - ([settings objectForKey:NSLeftMarginDocumentAttribute]
      ? [[settings objectForKey:NSLeftMarginDocumentAttribute] doubleValue] :
        72)
    - ([settings objectForKey:NSRightMarginDocumentAttribute]
      ? [[settings objectForKey:NSRightMarginDocumentAttribute] doubleValue] :
        72);
  [self outlineStyles];
  [self pageDecorations];
  [self document];
  [self packageRelationships];
  [self properties];
  [self contentTypes];
  NSData *data = failure ? nil : [self zip];
  if (failure && error) *error = failure;
  return data;
}

@end

NSData *BeanExportDOCX(NSAttributedString *text, NSDictionary *attributes,
                      NSError **error)
{
  BeanDOCXWriter *writer = AUTORELEASE([[BeanDOCXWriter alloc] init]);
  return [writer write:text attributes:attributes error:error];
}
