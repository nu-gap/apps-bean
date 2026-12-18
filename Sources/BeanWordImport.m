/* Part of Bean; licensed under the GNU GPL, version 2 or later. */
#import "BeanWordImport.h"
#import "BeanTableLayout.h"
#import "BeanPageDecorations.h"
#include <archive.h>
#include <archive_entry.h>
#include <libxml/parser.h>
#include <wv.h>
#include <gsf/gsf.h>
#include <limits.h>

static void WordError(NSError **error, NSString *message)
{
  if (error) *error = [NSError errorWithDomain:@"BeanWordImport" code:1
    userInfo:[NSDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey]];
}
static BOOL Named(xmlNode *node, const char *name)
{
  return node && node->type == XML_ELEMENT_NODE && !xmlStrcmp(node->name, BAD_CAST name);
}
static xmlNode *Child(xmlNode *node, const char *name)
{
  xmlNode *n;
  for (n = node ? node->children : NULL; n; n = n->next)
    if (Named(n, name)) return n;
  return NULL;
}
static NSString *Prop(xmlNode *node, const char *name)
{
  xmlAttr *a;
  for (a = node ? node->properties : NULL; a; a = a->next)
    if (!xmlStrcmp(a->name, BAD_CAST name))
      {
        xmlChar *v = xmlNodeListGetString(node->doc, a->children, 1);
        NSString *s = v ? [NSString stringWithUTF8String:(char *)v] : nil;
        xmlFree(v);
        return s;
      }
  return nil;
}
static NSString *Value(xmlNode *node, const char *name)
{
  return Prop(Child(node, name), "val");
}
static NSString *PageField(NSString *instruction)
{
  NSString *command = [[instruction stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
  command = [[command componentsSeparatedByCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] objectAtIndex:0];
  if ([command isEqual:@"PAGE"]) return @"{page}";
  if ([command isEqual:@"NUMPAGES"]) return @"{pages}";
  return nil;
}

/* Fields can span several runs. Keep their instructions separate from their
   cached results, so page numbers remain live after import. */
static void PageInline(xmlNode *node, NSMutableString *result,
                       NSMutableArray *fields)
{
  for (; node; node = node->next)
    {
      if (Named(node, "pPr") || Named(node, "rPr") || Named(node, "del"))
        continue;
      if (Named(node, "fldChar"))
        {
          NSString *type = Prop(node, "fldCharType");
          if ([type isEqual:@"begin"])
            [fields addObject:[NSMutableDictionary dictionaryWithObject:
              [NSMutableString string] forKey:@"instruction"]];
          else if ([type isEqual:@"end"] && [fields count])
            [fields removeLastObject];
          else if ([type isEqual:@"separate"] && [fields count])
            {
              NSMutableDictionary *field = [fields lastObject];
              NSString *token = PageField([field objectForKey:@"instruction"]);
              [field setObject:[NSNumber numberWithBool:YES] forKey:@"result"];
              if (token)
                {
                  [result appendString:token];
                  [field setObject:token forKey:@"token"];
                }
            }
        }
      else if (Named(node, "instrText"))
        {
          xmlChar *content = xmlNodeGetContent(node);
          if (content && [fields count])
            [[[fields lastObject] objectForKey:@"instruction"] appendString:
              [NSString stringWithUTF8String:(char *)content]];
          xmlFree(content);
        }
      else if (Named(node, "fldSimple"))
        {
          NSString *token = PageField(Prop(node, "instr"));
          if (token) [result appendString:token];
          else PageInline(node->children, result, fields);
        }
      else if (Named(node, "t") || Named(node, "tab")
          || Named(node, "br") || Named(node, "cr"))
        {
          NSDictionary *field = [fields lastObject];
          if (field && (![field objectForKey:@"result"]
              || [field objectForKey:@"token"])) continue;
          if (Named(node, "tab")) [result appendString:@"\t"];
          else if (!Named(node, "t")) [result appendString:@"\n"];
          else
            {
              xmlChar *content = xmlNodeGetContent(node);
              if (content) [result appendString:
                [NSString stringWithUTF8String:(char *)content]];
              xmlFree(content);
            }
        }
      else PageInline(node->children, result, fields);
    }
}

static void PageParagraphs(xmlNode *node, NSMutableArray *columns)
{
  for (; node; node = node->next)
    {
      if (Named(node, "p"))
        {
          NSMutableString *line = [NSMutableString string];
          PageInline(node->children, line, [NSMutableArray array]);
          NSString *align = Value(Child(node, "pPr"), "jc");
          NSUInteger column = [align isEqual:@"center"] ? 1
            : ([align isEqual:@"right"] || [align isEqual:@"end"]) ? 2 : 0;
          NSArray *segments = [line componentsSeparatedByString:@"\t"];
          NSUInteger i;
          for (i = 0; i < [segments count]; i++)
            {
              NSUInteger index = MIN(2, column + i);
              NSMutableString *value = [columns objectAtIndex:index];
              NSString *segment = [segments objectAtIndex:i];
              if ([value length] && [segment length]) [value appendString:@"\n"];
              [value appendString:segment];
            }
        }
      else PageParagraphs(node->children, columns);
    }
}

static BOOL On(xmlNode *node)
{
  NSString *v = [Prop(node, "val") lowercaseString];
  return node && ![v isEqual:@"0"] && ![v isEqual:@"false"] && ![v isEqual:@"off"];
}
static xmlDoc *ReadXML(NSData *data)
{
  /* xmlReadMemory takes an int length; never truncate it on conversion. */
  if (!data || [data length] > INT_MAX) return NULL;
  xmlDoc *doc = xmlReadMemory([data bytes], (int)[data length], NULL, NULL,
    XML_PARSE_NONET | XML_PARSE_NOERROR | XML_PARSE_NOWARNING);
  /* Never expand custom entities or accept a DTD, including internal subsets. */
  if (doc && (doc->intSubset || doc->extSubset)) { xmlFreeDoc(doc); return NULL; }
  return doc;
}
static NSFont *WordFont(NSString *name, CGFloat size, BOOL bold, BOOL italic)
{
  size = MAX(1, MIN(size, 512));
  NSFont *font = [NSFont fontWithName:name ? name : @"Times New Roman" size:size];
  if (!font) font = [NSFont userFontOfSize:size];
  NSFontTraitMask traits = (bold ? NSBoldFontMask : 0) | (italic ? NSItalicFontMask : 0);
  NSFont *converted = [[NSFontManager sharedFontManager] convertFont:font toHaveTrait:traits];
  return converted ? converted : font;
}
static NSColor *HexColor(NSString *hex)
{
  if ([hex length] != 6) return nil;
  unsigned int rgb;
  NSScanner *s = [NSScanner scannerWithString:hex];
  if (![s scanHexInt:&rgb] || ![s isAtEnd]) return nil;
  return [NSColor colorWithCalibratedRed:((rgb >> 16) & 255)/255.0
    green:((rgb >> 8) & 255)/255.0 blue:(rgb & 255)/255.0 alpha:1];
}
static NSString *WordNumber(NSInteger number, NSString *format)
{
  if (([format isEqual:@"lowerLetter"] || [format isEqual:@"upperLetter"])
      && number > 0)
    {
      NSMutableString *letters = [NSMutableString string];
      while (number > 0)
        {
          number--;
          [letters insertString:[NSString stringWithFormat:@"%C",
            (unichar)('A' + number % 26)] atIndex:0];
          number /= 26;
        }
      return [format isEqual:@"lowerLetter"]
        ? [letters lowercaseString] : letters;
    }
  if (([format isEqual:@"lowerRoman"] || [format isEqual:@"upperRoman"])
      && number > 0 && number < 4000)
    {
      const NSInteger values[] = {1000, 900, 500, 400, 100, 90, 50,
        40, 10, 9, 5, 4, 1};
      NSArray *symbols = [NSArray arrayWithObjects:@"M", @"CM", @"D", @"CD",
        @"C", @"XC", @"L", @"XL", @"X", @"IX", @"V", @"IV", @"I", nil];
      NSMutableString *roman = [NSMutableString string];
      NSUInteger i;
      for (i = 0; i < 13; i++)
        while (number >= values[i])
          {
            [roman appendString:[symbols objectAtIndex:i]];
            number -= values[i];
          }
      return [format isEqual:@"lowerRoman"] ? [roman lowercaseString] : roman;
    }
  return [NSString stringWithFormat:[format isEqual:@"decimalZero"]
    ? @"%02ld" : @"%ld", (long)number];
}

static void Append(NSMutableAttributedString *out, NSString *text, NSDictionary *attrs)
{
  if (text) [out appendAttributedString:[[[NSAttributedString alloc]
    initWithString:text attributes:attrs] autorelease]];
}
static BOOL AddImage(NSMutableAttributedString *out, NSData *data, NSString *name,
                     NSSize size, NSDictionary *attrs)
{
  NSImage *image = [[[NSImage alloc] initWithData:data] autorelease];
  if (!image || ![image isValid]) return NO;
  if (size.width > 0 && size.height > 0 && size.width < 20000 && size.height < 20000)
    [image setSize:size];
  NSFileWrapper *wrapper = [[[NSFileWrapper alloc] initRegularFileWithContents:data] autorelease];
  [wrapper setPreferredFilename:name];
  NSTextAttachment *attachment = [[[NSTextAttachment alloc] initWithFileWrapper:wrapper] autorelease];
  NSTextAttachmentCell *cell = [[[NSTextAttachmentCell alloc] initImageCell:image] autorelease];
  [attachment setAttachmentCell:cell];
  NSMutableAttributedString *s = [[[NSAttributedString attributedStringWithAttachment:attachment]
    mutableCopy] autorelease];
  [s addAttributes:attrs range:NSMakeRange(0, [s length])];
  [out appendAttributedString:s];
  return YES;
}

@interface BeanDOCXReader : NSObject
{
  NSDictionary *parts;
  NSMutableDictionary *relationships;
  NSMutableDictionary *styles;
  NSMutableDictionary *numbers;
  NSMutableDictionary *numberInstances;
  NSMutableDictionary *counters;
  NSMutableAttributedString *text;
  NSMutableDictionary *documentAttributes;
  xmlDoc *styleDoc;
  xmlDoc *numberDoc;
  BOOL failed;
}
- (NSAttributedString *)read:(NSData *)data attributes:(NSDictionary **)attrs error:(NSError **)error;
@end

@implementation BeanDOCXReader
- (void)dealloc
{
  [parts release]; [relationships release]; [styles release]; [numbers release];
  RELEASE(numberInstances);
  [counters release]; [text release]; [documentAttributes release];
  if (styleDoc) xmlFreeDoc(styleDoc);
  if (numberDoc) xmlFreeDoc(numberDoc);
  [super dealloc];
}
- (BOOL)unzip:(NSData *)data
{
  struct archive *a = archive_read_new();
  archive_read_support_format_zip(a);
  NSMutableDictionary *entries = [NSMutableDictionary dictionary];
  BOOL ok = archive_read_open_memory(a, [data bytes], [data length]) == ARCHIVE_OK;
  struct archive_entry *entry;
  NSUInteger count = 0;
  int status = ARCHIVE_EOF;
  while (ok && (status = archive_read_next_header(a, &entry)) == ARCHIVE_OK)
    {
      if (++count > 10000 || archive_entry_is_encrypted(entry)) { ok = NO; break; }
      const char *path = archive_entry_pathname_utf8(entry);
      NSString *name = path ? [NSString stringWithUTF8String:path] : nil;
      if (!name || [entries objectForKey:name]) { ok = NO; break; }
      NSMutableData *content = [NSMutableData data];
      char buffer[16384];
      la_ssize_t length;
      while ((length = archive_read_data(a, buffer, sizeof(buffer))) > 0)
        {
          [content appendBytes:buffer length:length];
        }
      if (length < 0) ok = NO;
      if (ok) [entries setObject:content forKey:name];
    }
  ok = ok && status == ARCHIVE_EOF;
  archive_read_free(a);
  if (ok) parts = [entries copy];
  return ok;
}
- (void)runProperties:(xmlNode *)props attributes:(NSMutableDictionary *)attrs
{
  NSFont *font = [attrs objectForKey:NSFontAttributeName];
  NSFontTraitMask traits = [[NSFontManager sharedFontManager] traitsOfFont:font];
  BOOL bold = traits & NSBoldFontMask, italic = traits & NSItalicFontMask;
  if (Child(props, "b")) bold = On(Child(props, "b"));
  if (Child(props, "i")) italic = On(Child(props, "i"));
  NSString *name = Prop(Child(props, "rFonts"), "ascii");
  CGFloat size = Value(props, "sz") ? [Value(props, "sz") doubleValue]/2 : [font pointSize];
  [attrs setObject:WordFont(name ? name : [font familyName], size, bold, italic) forKey:NSFontAttributeName];
  xmlNode *n = Child(props, "u");
  if (n) [attrs setObject:[NSNumber numberWithInt:[Prop(n, "val") isEqual:@"none"] ? 0 : NSUnderlineStyleSingle] forKey:NSUnderlineStyleAttributeName];
  n = Child(props, "strike");
  if (n) [attrs setObject:[NSNumber numberWithInt:On(n) ? NSUnderlineStyleSingle : 0] forKey:NSStrikethroughStyleAttributeName];
  NSColor *color = HexColor(Value(props, "color"));
  if (color) [attrs setObject:color forKey:NSForegroundColorAttributeName];
  NSString *vert = Value(props, "vertAlign");
  if (vert) [attrs setObject:[NSNumber numberWithInt:[vert isEqual:@"superscript"] ? 1 : ([vert isEqual:@"subscript"] ? -1 : 0)] forKey:NSSuperscriptAttributeName];
}
- (void)paragraphProperties:(xmlNode *)props attributes:(NSMutableDictionary *)attrs
{
  NSMutableParagraphStyle *p = [[[attrs objectForKey:NSParagraphStyleAttributeName] mutableCopy] autorelease];
  if (!p) p = [[[NSMutableParagraphStyle alloc] init] autorelease];
  NSString *outline = Value(props, "outlineLvl");
  if (outline)
    {
      NSInteger level = [outline integerValue];
      if (level >= 0 && level < 9)
        [attrs setObject:[NSNumber numberWithInteger:level + 1]
          forKey:BeanOutlineAttribute];
      else [attrs removeObjectForKey:BeanOutlineAttribute];
    }
  NSString *align = Value(props, "jc");
  if (align) [p setAlignment:[align isEqual:@"center"] ? NSCenterTextAlignment :
    ([align isEqual:@"right"] || [align isEqual:@"end"]) ? NSRightTextAlignment :
    ([align isEqual:@"both"] ? NSJustifiedTextAlignment : NSLeftTextAlignment)];
  xmlNode *n = Child(props, "ind");
  CGFloat firstOffset = [p firstLineHeadIndent] - [p headIndent];
  if (Prop(n, "left")) [p setHeadIndent:[Prop(n, "left") doubleValue]/20];
  if (Prop(n, "right")) [p setTailIndent:-[Prop(n, "right") doubleValue]/20];
  if (Prop(n, "hanging")) firstOffset = -[Prop(n, "hanging") doubleValue] / 20;
  else if (Prop(n, "firstLine"))
    firstOffset = [Prop(n, "firstLine") doubleValue] / 20;
  if (n) [p setFirstLineHeadIndent:[p headIndent] + firstOffset];
  n = Child(props, "spacing");
  if (Prop(n, "before")) [p setParagraphSpacingBefore:[Prop(n, "before") doubleValue]/20];
  if (Prop(n, "after")) [p setParagraphSpacing:[Prop(n, "after") doubleValue]/20];
  if (Prop(n, "line"))
    {
      CGFloat line = [Prop(n, "line") doubleValue];
      NSString *rule = Prop(n, "lineRule");
      if (!rule || [rule isEqual:@"auto"]) [p setLineHeightMultiple:line/240];
      else { [p setMinimumLineHeight:line/20]; if ([rule isEqual:@"exact"]) [p setMaximumLineHeight:line/20]; }
    }
  n = Child(props, "tabs");
  if (n)
    {
      NSMutableArray *tabs = [attrs objectForKey:@"BeanWordExplicitTabs"]
        ? [NSMutableArray arrayWithArray:[p tabStops]] : [NSMutableArray array];
      for (n = n->children; n; n = n->next)
        if (Named(n, "tab"))
          {
            CGFloat location = [Prop(n, "pos") doubleValue] / 20;
            NSInteger i;
            for (i = [tabs count] - 1; i >= 0; i--)
              if (fabs([[tabs objectAtIndex:i] location] - location) < .01)
                [tabs removeObjectAtIndex:i];
            NSString *val = Prop(n, "val");
            if ([val isEqual:@"clear"]) continue;
            NSTextAlignment alignment = [val isEqual:@"right"]
              ? NSRightTextAlignment : [val isEqual:@"center"]
              ? NSCenterTextAlignment : NSLeftTextAlignment;
            NSString *leader = Prop(n, "leader");
            NSDictionary *options = leader ? [NSDictionary
              dictionaryWithObject:leader forKey:BeanTabLeaderOption] : nil;
            NSTextTab *tab = AUTORELEASE([[NSTextTab alloc]
              initWithTextAlignment:alignment location:location options:options]);
            if ([val isEqual:@"decimal"])
              tab = AUTORELEASE([[NSTextTab alloc]
                initWithType:NSDecimalTabStopType location:location]);
            [tabs addObject:tab];
          }
      [attrs setObject:[NSNumber numberWithBool:YES]
        forKey:@"BeanWordExplicitTabs"];
      [p setTabStops:tabs];
    }
  xmlNode *numbering = Child(props, "numPr");
  if (Value(numbering, "numId"))
    [attrs setObject:Value(numbering, "numId") forKey:@"BeanWordNumId"];
  if (Value(numbering, "ilvl"))
    [attrs setObject:Value(numbering, "ilvl") forKey:@"BeanWordNumLevel"];
  [attrs setObject:p forKey:NSParagraphStyleAttributeName];
}
- (void)style:(NSString *)name attributes:(NSMutableDictionary *)attrs depth:(NSUInteger)depth
{
  if (!name || depth > 20) return;
  xmlNode *s = [[styles objectForKey:name] pointerValue];
  if (s) [self style:Value(s, "basedOn") attributes:attrs depth:depth+1];
  if (!s || ![Prop(s, "type") isEqual:@"character"])
    {
      NSString *key = [[(Value(s, "name") ?: name) lowercaseString]
        stringByReplacingOccurrencesOfString:@" " withString:@""];
      NSInteger sign = [key hasPrefix:@"heading"] && [key length] == 8
        ? 1 : ([key hasPrefix:@"toc"] && [key length] == 4 ? -1 : 0);
      if (sign)
        {
          NSInteger level = [key characterAtIndex:[key length] - 1] - '0';
          if (level >= 1 && level <= 9)
            [attrs setObject:[NSNumber numberWithInteger:sign * level]
              forKey:BeanOutlineAttribute];
        }
    }
  if (!s) return;
  [self paragraphProperties:Child(s, "pPr") attributes:attrs];
  [self runProperties:Child(s, "rPr") attributes:attrs];
}
- (xmlNode *)level:(NSInteger)level number:(NSString *)number
{
  xmlNode *instance = [[numberInstances objectForKey:number] pointerValue];
  xmlNode *n;
  for (n = instance ? instance->children : NULL; n; n = n->next)
    if (Named(n, "lvlOverride") && [Prop(n, "ilvl") integerValue] == level
        && Child(n, "lvl")) return Child(n, "lvl");
  xmlNode *abstract = [[numbers objectForKey:number] pointerValue];
  for (n = abstract ? abstract->children : NULL; n; n = n->next)
    if (Named(n, "lvl") && [Prop(n, "ilvl") integerValue] == level) return n;
  return NULL;
}

- (NSInteger)startForLevel:(NSInteger)level number:(NSString *)number
{
  xmlNode *instance = [[numberInstances objectForKey:number] pointerValue];
  xmlNode *n;
  for (n = instance ? instance->children : NULL; n; n = n->next)
    if (Named(n, "lvlOverride") && [Prop(n, "ilvl") integerValue] == level
        && Value(n, "startOverride"))
      return [Value(n, "startOverride") integerValue];
  NSString *start = Value([self level:level number:number], "start");
  return start ? [start integerValue] : 1;
}

- (void)appendNumberWithAttributes:(NSMutableDictionary *)attrs
                       properties:(xmlNode *)properties
                            style:(NSString *)styleName
{
  NSString *number = [attrs objectForKey:@"BeanWordNumId"];
  NSString *levelString = [attrs objectForKey:@"BeanWordNumLevel"];
  NSInteger level = levelString ? [levelString integerValue] : 0;
  if (!number || [number isEqual:@"0"]) return;
  if (!levelString)
    {
      NSInteger i;
      for (i = 0; i < 9; i++)
        if ([Value([self level:i number:number], "pStyle") isEqual:styleName])
          { level = i; break; }
    }
  if (level < 0 || level > 8) return;
  xmlNode *definition = [self level:level number:number];
  if (!definition) return;
  NSString *key = [NSString stringWithFormat:@"%@:%ld", number, (long)level];
  NSNumber *previous = [counters objectForKey:key];
  NSInteger value = previous ? [previous integerValue] + 1
    : [self startForLevel:level number:number];
  [counters setObject:[NSNumber numberWithInteger:value] forKey:key];
  NSInteger i;
  for (i = level + 1; i < 9; i++)
    {
      NSString *restart = Value([self level:i number:number], "lvlRestart");
      NSInteger trigger = restart ? [restart integerValue] - 1 : i - 1;
      if (trigger >= 0 && level <= trigger)
        [counters removeObjectForKey:[NSString stringWithFormat:
          @"%@:%ld", number, (long)i]];
    }
  NSString *format = Value(definition, "numFmt");
  NSString *pattern = Value(definition, "lvlText");
  if (!pattern) pattern = [format isEqual:@"bullet"] ? @"•" : @"%1.";
  NSMutableString *label = [NSMutableString stringWithString:pattern];
  if ([format isEqual:@"bullet"])
    {
      /* Word's Symbol-font bullet is in a private-use code point. */
      [label replaceOccurrencesOfString:@"\uf0b7" withString:@"•"
        options:0 range:NSMakeRange(0, [label length])];
    }
  else
    for (i = 0; i <= level; i++)
      {
        NSNumber *count = [counters objectForKey:[NSString stringWithFormat:
          @"%@:%ld", number, (long)i]];
        NSInteger n = count ? [count integerValue]
          : [self startForLevel:i number:number];
        NSString *fmt = On(Child(definition, "isLgl")) ? @"decimal"
          : Value([self level:i number:number], "numFmt");
        [label replaceOccurrencesOfString:
          [NSString stringWithFormat:@"%%%ld", (long)i + 1]
          withString:WordNumber(n, fmt) options:0
          range:NSMakeRange(0, [label length])];
      }
  [self paragraphProperties:Child(definition, "pPr") attributes:attrs];
  [self paragraphProperties:properties attributes:attrs];
  NSMutableDictionary *marker =
    [NSMutableDictionary dictionaryWithDictionary:attrs];
  [self runProperties:Child(definition, "rPr") attributes:marker];
  [marker removeObjectForKey:@"BeanWordNumId"];
  [marker removeObjectForKey:@"BeanWordNumLevel"];
  [marker removeObjectForKey:@"BeanWordExplicitTabs"];
  if ([format isEqual:@"none"] || ![label length]) return;
  Append(text, label, marker);
  NSString *suffix = Value(definition, "suff");
  if (![suffix isEqual:@"nothing"])
    Append(text, [suffix isEqual:@"space"] ? @" " : @"\t", marker);
}

- (void)inlineNodes:(xmlNode *)node attributes:(NSDictionary *)base
{
  for (; node; node = node->next)
    {
      if (Named(node, "del") || Named(node, "moveFrom") || Named(node, "instrText")) continue;
      NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithDictionary:base];
      if (Named(node, "r"))
        {
          xmlNode *pr = Child(node, "rPr");
          [self style:Value(pr, "rStyle") attributes:attrs depth:0];
          [self runProperties:pr attributes:attrs];
          if (On(Child(pr, "vanish"))) continue;
          [self inlineNodes:node->children attributes:attrs];
        }
      else if (Named(node, "t"))
        {
          xmlChar *content = xmlNodeGetContent(node);
          if (content) Append(text, [NSString stringWithUTF8String:(char *)content], attrs);
          xmlFree(content);
        }
      else if (Named(node, "tab")) Append(text, @"\t", attrs);
      else if (Named(node, "br") || Named(node, "cr"))
        Append(text, [Prop(node, "type") isEqual:@"page"] ? @"\f" : @"\u2028", attrs);
      else if (Named(node, "noBreakHyphen")) Append(text, @"\u2011", attrs);
      else if (Named(node, "softHyphen")) Append(text, @"\u00ad", attrs);
      else if (Named(node, "hyperlink"))
        {
          NSDictionary *rel = [relationships objectForKey:Prop(node, "id")];
          NSURL *url = [NSURL URLWithString:[rel objectForKey:@"target"]];
          if (url && [[NSArray arrayWithObjects:@"http", @"https", @"mailto", nil] containsObject:[[url scheme] lowercaseString]])
            [attrs setObject:url forKey:NSLinkAttributeName];
          [self inlineNodes:node->children attributes:attrs];
        }
      else if (Named(node, "blip") || Named(node, "imagedata"))
        {
          NSString *rid = Prop(node, Named(node, "blip") ? "embed" : "id");
          NSDictionary *rel = [relationships objectForKey:rid];
          NSString *target = [rel objectForKey:@"target"];
          if (!target || [[rel objectForKey:@"external"] boolValue]) { failed = YES; continue; }
          NSString *path = [target hasPrefix:@"/"] ? [target substringFromIndex:1] :
            [[@"word" stringByAppendingPathComponent:target] stringByStandardizingPath];
          NSData *data = [parts objectForKey:path];
          NSSize size = NSZeroSize;
          xmlNode *ancestor;
          for (ancestor = node->parent; ancestor; ancestor = ancestor->parent)
            {
              xmlNode *extent = Child(ancestor, "extent");
              if (extent) { size = NSMakeSize([Prop(extent, "cx") doubleValue]/12700,
                  [Prop(extent, "cy") doubleValue]/12700); break; }
            }
          if (!data || !AddImage(text, data, [path lastPathComponent], size, attrs)) failed = YES;
        }
      else if (Named(node, "object") || Named(node, "OLEObject") || Named(node, "chart") || Named(node, "oMath"))
        failed = YES;
      else if (Named(node, "AlternateContent"))
        {
          xmlNode *choice = Child(node, "Choice");
          if (!choice) choice = Child(node, "Fallback");
          [self inlineNodes:choice ? choice->children : NULL attributes:attrs];
        }
      else if (!Named(node, "rPr") && !Named(node, "pPr"))
        [self inlineNodes:node->children attributes:attrs];
    }
}
- (void)blocks:(xmlNode *)node attributes:(NSDictionary *)base
{
  for (; node; node = node->next)
    {
      if (Named(node, "p"))
        {
          NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithDictionary:base];
          xmlNode *pr = Child(node, "pPr");
          [self style:Value(pr, "pStyle") attributes:attrs depth:0];
          [self paragraphProperties:pr attributes:attrs];
          [self runProperties:Child(pr, "rPr") attributes:attrs];
          if (On(Child(pr, "pageBreakBefore")) && [text length] > 0
              && [[text string] characterAtIndex:[text length]-1] != '\f')
            Append(text, @"\f", attrs);
          [self appendNumberWithAttributes:attrs properties:pr
            style:Value(pr, "pStyle")];
          [attrs removeObjectForKey:@"BeanWordNumId"];
          [attrs removeObjectForKey:@"BeanWordNumLevel"];
          [attrs removeObjectForKey:@"BeanWordExplicitTabs"];
          [self inlineNodes:node->children attributes:attrs];
          Append(text, @"\n", attrs);
        }
      else if (Named(node, "tbl"))
        {
          xmlNode *row, *cell, *column;
          NSMutableArray *grid = [NSMutableArray array];
          CGFloat total = 0;
          xmlNode *gridNode = Child(node, "tblGrid");
          for (column = gridNode ? gridNode->children : NULL;
               column; column = column->next)
            if (Named(column, "gridCol"))
              {
                CGFloat width = MAX(12, MIN(20000,
                  [Prop(column, "w") doubleValue] / 20));
                [grid addObject:[NSNumber numberWithDouble:width]];
                total += width;
              }
          if (![grid count])
            {
              xmlNode *firstRow = Child(node, "tr");
              for (cell = firstRow ? firstRow->children : NULL;
                   cell; cell = cell->next)
                if (Named(cell, "tc"))
                  [grid addObject:[NSNumber numberWithDouble:100]];
              total = 100 * [grid count];
            }
          NSString *identifier = [[NSProcessInfo processInfo] globallyUniqueString];
          xmlNode *tableBorders = Child(Child(node, "tblPr"), "tblBorders");
          NSInteger rowIndex = 0;
          NSInteger rowCount = 0;
          for (row = node->children; row; row = row->next)
            if (Named(row, "tr")) rowCount++;
          for (row = node->children; row; row = row->next)
            if (Named(row, "tr"))
              {
                NSUInteger col = 0;
                CGFloat x = 0;
                for (cell = row->children; cell; cell = cell->next)
                  if (Named(cell, "tc"))
                    {
                      xmlNode *pr = Child(cell, "tcPr");
                      NSUInteger span = MAX(1, [Value(pr, "gridSpan") intValue]);
                      CGFloat width = 0;
                      NSUInteger k;
                      for (k = col; k < col + span && k < [grid count]; k++)
                        width += [[grid objectAtIndex:k] doubleValue];
                      if (width <= 0) width = 100;
                      NSMutableDictionary *info = [NSMutableDictionary
                        dictionaryWithObjectsAndKeys:identifier, @"id",
                        [NSNumber numberWithInteger:rowIndex], @"row",
                        [NSNumber numberWithDouble:x], @"x",
                        [NSNumber numberWithDouble:width], @"width",
                        [NSNumber numberWithDouble:total], @"total", nil];
                      NSString *fill = Prop(Child(pr, "shd"), "fill");
                      if (HexColor(fill)) [info setObject:fill forKey:@"fill"];
                      NSMutableArray *borders = [NSMutableArray array];
                      const char *names[] = {"left", "right", "top", "bottom"};
                      for (k = 0; k < 4; k++)
                        {
                          xmlNode *border = Child(Child(pr, "tcBorders"), names[k]);
                          if (!border)
                            {
                              BOOL outside = (k == 0 && col == 0)
                                || (k == 1 && col + span >= [grid count])
                                || (k == 2 && rowIndex == 0)
                                || (k == 3 && rowIndex == rowCount - 1);
                              border = Child(tableBorders, outside ? names[k]
                                : (k < 2 ? "insideV" : "insideH"));
                            }
                          NSString *kind = Prop(border, "val");
                          CGFloat size = border && ![kind isEqual:@"nil"]
                            && ![kind isEqual:@"none"]
                            ? MAX(.5, [Prop(border, "sz") doubleValue] / 8) : 0;
                          NSString *color = Prop(border, "color");
                          [borders addObject:[NSDictionary
                            dictionaryWithObjectsAndKeys:
                            [NSNumber numberWithDouble:size], @"width",
                            HexColor(color) ? color : @"000000", @"color", nil]];
                        }
                      [info setObject:borders forKey:@"borders"];
                      NSMutableDictionary *attrs = [NSMutableDictionary
                        dictionaryWithDictionary:base];
                      NSArray *parent = [base objectForKey:BeanTableCellsAttribute];
                      NSMutableArray *stack = parent
                        ? [NSMutableArray arrayWithArray:parent]
                        : [NSMutableArray array];
                      [stack addObject:info];
                      [attrs setObject:stack forKey:BeanTableCellsAttribute];
                      NSUInteger start = [text length];
                      [self blocks:cell->children attributes:attrs];
                      if ([text length] == start) Append(text, @"\n", attrs);
                      col += span;
                      x += width;
                    }
                rowIndex++;
              }
        }
      else if (Named(node, "sectPr"))
        {
          xmlNode *size = Child(node, "pgSz"), *margins = Child(node, "pgMar");
          NSMutableDictionary *decorations = [NSMutableDictionary
            dictionaryWithDictionary:[documentAttributes
              objectForKey:BeanPageDecorationsKey] ?: [NSDictionary dictionary]];
          xmlNode *reference;
          for (reference = node->children; reference; reference = reference->next)
            if ((Named(reference, "headerReference")
                || Named(reference, "footerReference"))
                && [Prop(reference, "type") isEqual:@"default"])
              {
                NSDictionary *rel = [relationships objectForKey:
                  Prop(reference, "id")];
                NSString *target = [rel objectForKey:@"target"];
                NSString *path = [target hasPrefix:@"/"]
                  ? [target substringFromIndex:1]
                  : [[@"word" stringByAppendingPathComponent:target ?: @""]
                    stringByStandardizingPath];
                xmlDoc *part = [[rel objectForKey:@"external"] boolValue]
                  ? NULL : ReadXML([parts objectForKey:path]);
                if (!part) { failed = YES; continue; }
                NSMutableArray *columns = [NSMutableArray arrayWithObjects:
                  [NSMutableString string], [NSMutableString string],
                  [NSMutableString string], nil];
                PageParagraphs(xmlDocGetRootElement(part)->children, columns);
                [decorations setObject:columns forKey:
                  Named(reference, "headerReference") ? @"header" : @"footer"];
                xmlFreeDoc(part);
              }
          NSString *start = Prop(Child(node, "pgNumType"), "start");
          if (start) [decorations setObject:[NSNumber numberWithInteger:
            MAX(1, [start integerValue])] forKey:@"start"];
          if ([decorations count]) [documentAttributes setObject:
            BeanPageDecorations(decorations) forKey:BeanPageDecorationsKey];
          if (size) [documentAttributes setObject:[NSValue valueWithSize:NSMakeSize(
            [Prop(size, "w") doubleValue]/20, [Prop(size, "h") doubleValue]/20)] forKey:NSPaperSizeDocumentAttribute];
          const char *names[] = {"left", "right", "top", "bottom"};
          NSArray *keys = [NSArray arrayWithObjects:NSLeftMarginDocumentAttribute, NSRightMarginDocumentAttribute,
            NSTopMarginDocumentAttribute, NSBottomMarginDocumentAttribute, nil];
          NSUInteger i;
          for (i=0; i<4; i++) if (Prop(margins, names[i]))
            [documentAttributes setObject:[NSNumber numberWithDouble:[Prop(margins, names[i]) doubleValue]/20] forKey:[keys objectAtIndex:i]];
        }
      else if (Named(node, "altChunk")) failed = YES;
      else if (!Named(node, "del") && !Named(node, "moveFrom")) [self blocks:node->children attributes:base];
    }
}
- (NSAttributedString *)read:(NSData *)data attributes:(NSDictionary **)attrs error:(NSError **)error
{
  if (![self unzip:data]) { WordError(error, @"This DOCX file is damaged, encrypted, or too large to import."); return nil; }
  xmlDoc *doc = ReadXML([parts objectForKey:@"word/document.xml"]);
  xmlNode *root = doc ? xmlDocGetRootElement(doc) : NULL;
  if (!Named(root, "document") || !Child(root, "body") || !root->ns ||
      (xmlStrcmp(root->ns->href, BAD_CAST "http://schemas.openxmlformats.org/wordprocessingml/2006/main") &&
       xmlStrcmp(root->ns->href, BAD_CAST "http://purl.oclc.org/ooxml/wordprocessingml/main")))
    { if (doc) xmlFreeDoc(doc); WordError(error, @"This file is not a valid Word DOCX document."); return nil; }
  relationships = [NSMutableDictionary new]; styles = [NSMutableDictionary new];
  numbers = [NSMutableDictionary new]; counters = [NSMutableDictionary new];
  numberInstances = [[NSMutableDictionary alloc] init];
  text = [[NSMutableAttributedString alloc] init]; documentAttributes = [NSMutableDictionary new];
  xmlDoc *rels = ReadXML([parts objectForKey:@"word/_rels/document.xml.rels"]);
  xmlNode *n;
  for (n = rels ? xmlDocGetRootElement(rels)->children : NULL; n; n = n->next)
    if (Named(n, "Relationship") && Prop(n, "Id") && Prop(n, "Target"))
      [relationships setObject:[NSDictionary dictionaryWithObjectsAndKeys:Prop(n, "Target"), @"target",
        [NSNumber numberWithBool:[Prop(n, "TargetMode") isEqual:@"External"]], @"external", nil] forKey:Prop(n, "Id")];
  if ([parts objectForKey:@"word/_rels/document.xml.rels"] && !rels) failed = YES;
  if (rels) xmlFreeDoc(rels);
  styleDoc = ReadXML([parts objectForKey:@"word/styles.xml"]);
  if ([parts objectForKey:@"word/styles.xml"] && !styleDoc) failed = YES;
  xmlNode *styleRoot = styleDoc ? xmlDocGetRootElement(styleDoc) : NULL;
  for (n = styleRoot ? styleRoot->children : NULL; n; n = n->next)
    if (Named(n, "style") && Prop(n, "styleId")) [styles setObject:[NSValue valueWithPointer:n] forKey:Prop(n, "styleId")];
  numberDoc = ReadXML([parts objectForKey:@"word/numbering.xml"]);
  if ([parts objectForKey:@"word/numbering.xml"] && !numberDoc) failed = YES;
  xmlNode *numberRoot = numberDoc ? xmlDocGetRootElement(numberDoc) : NULL;
  for (n = numberRoot ? numberRoot->children : NULL; n; n = n->next)
    if (Named(n, "num") && Prop(n, "numId"))
      {
        [numberInstances setObject:[NSValue valueWithPointer:n]
          forKey:Prop(n, "numId")];
        xmlNode *a;
        for (a = numberRoot->children; a; a = a->next)
          if (Named(a, "abstractNum") && [Prop(a, "abstractNumId") isEqual:Value(n, "abstractNumId")])
            [numbers setObject:[NSValue valueWithPointer:a] forKey:Prop(n, "numId")];
      }
  NSMutableDictionary *base = [NSMutableDictionary dictionaryWithObject:WordFont(nil,12,NO,NO) forKey:NSFontAttributeName];
  xmlNode *defaults = Child(styleRoot, "docDefaults");
  [self runProperties:Child(Child(defaults, "rPrDefault"), "rPr") attributes:base];
  [self paragraphProperties:Child(Child(defaults, "pPrDefault"), "pPr") attributes:base];
  for (n = styleRoot ? styleRoot->children : NULL; n; n = n->next)
    if (Named(n, "style") && [Prop(n, "type") isEqual:@"paragraph"] && [Prop(n, "default") isEqual:@"1"])
      [self style:Prop(n, "styleId") attributes:base depth:0];
  [self blocks:Child(root, "body")->children attributes:base];
  xmlFreeDoc(doc);
  if (failed) { WordError(error, @"This document contains missing or unsupported embedded content and could not be imported completely."); return nil; }
  if (attrs) *attrs = [[documentAttributes copy] autorelease];
  return [[text copy] autorelease];
}
@end

/* libwv resolves binary Word piece tables and style inheritance. We translate
   its callbacks directly into AppKit attributes rather than invoking a tool. */
typedef struct {
  NSMutableAttributedString *text;
  NSMutableDictionary *attributes;
  NSMutableDictionary *document;
  NSMutableArray *fields;
  NSMutableDictionary *listCounters;
  BOOL hidden, failed, rowEnd;
} BeanDOCContext;
static BOOL DOCVisible(wvParseStruct *ps)
{
  BeanDOCContext *c = ps->userData;
  if (ps->currentcp >= ps->fib.ccpText || c->hidden) return NO;
  for (NSDictionary *field in c->fields) if (![[field objectForKey:@"result"] boolValue]) return NO;
  return YES;
}
static int DOCChar(wvParseStruct *ps, U16 character, U8 chartype, U16 language)
{
  BeanDOCContext *c = ps->userData;
  if (character == 19)
    {
      [c->fields addObject:[NSMutableDictionary dictionaryWithObjectsAndKeys:
        [NSMutableString string], @"instruction", [NSNumber numberWithBool:NO], @"result", nil]];
      return 0;
    }
  if (character == 20)
    {
      NSMutableDictionary *field = [c->fields lastObject];
      [field setObject:[NSNumber numberWithBool:YES] forKey:@"result"];
      NSString *instruction = [field objectForKey:@"instruction"];
      NSScanner *scanner = [NSScanner scannerWithString:instruction];
      if ([scanner scanString:@"HYPERLINK" intoString:NULL])
        {
          NSString *target = nil;
          if ([scanner scanString:@"\"" intoString:NULL]) [scanner scanUpToString:@"\"" intoString:&target];
          else [scanner scanUpToCharactersFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet] intoString:&target];
          NSURL *url = target ? [NSURL URLWithString:target] : nil;
          if ([[NSArray arrayWithObjects:@"http", @"https", @"mailto", nil] containsObject:[[url scheme] lowercaseString]])
            [field setObject:url forKey:@"url"];
        }
      return 0;
    }
  if (character == 21) { if ([c->fields count]) [c->fields removeLastObject]; return 0; }
  NSMutableDictionary *field = [c->fields lastObject];
  if (field && ![[field objectForKey:@"result"] boolValue])
    {
      unichar ch = chartype ? wvHandleCodePage(character, language) : character;
      [[field objectForKey:@"instruction"] appendString:[NSString stringWithCharacters:&ch length:1]];
      return 0;
    }
  if (!DOCVisible(ps)) return 0;
  if (chartype) character = wvHandleCodePage(character, language);
  if (character == 13) character = '\n';
  else if (character == 11) character = 0x2028;
  else if (character == 7) character = c->rowEnd ? '\n' : '\t';
  else if (character < 32 && character != '\t' && character != '\n' && character != '\f') return 0;
  unichar ch = character;
  NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithDictionary:c->attributes];
  for (NSDictionary *f in c->fields)
    if ([f objectForKey:@"url"]) [attrs setObject:[f objectForKey:@"url"] forKey:NSLinkAttributeName];
  Append(c->text, [NSString stringWithCharacters:&ch length:1], attrs);
  return 0;
}
static int DOCElement(wvParseStruct *ps, wvTag tag, void *props, int dirty)
{
  BeanDOCContext *c = ps->userData;
  if (ps->currentcp >= ps->fib.ccpText) return 0;
  if (tag == CHARPROPBEGIN)
    {
      CHP *p = props;
      c->hidden = p->fVanish || p->fRMarkDel;
      char *font = wvGetFontnameFromCode(&ps->fonts, p->ftcAscii);
      NSString *name = font ? [NSString stringWithUTF8String:font] : nil;
      [c->attributes setObject:WordFont(name, p->hps ? p->hps/2.0 : 12, p->fBold, p->fItalic) forKey:NSFontAttributeName];
      if (font) wvFree(font);
      [c->attributes setObject:[NSNumber numberWithInt:p->kul ? NSUnderlineStyleSingle : 0] forKey:NSUnderlineStyleAttributeName];
      [c->attributes setObject:[NSNumber numberWithInt:p->fStrike ? NSUnderlineStyleSingle : 0] forKey:NSStrikethroughStyleAttributeName];
      [c->attributes setObject:[NSNumber numberWithInt:p->iss == 1 ? 1 : p->iss == 2 ? -1 : 0] forKey:NSSuperscriptAttributeName];
      NSArray *colors = [NSArray arrayWithObjects:@"000000", @"000000", @"0000FF", @"00FFFF", @"00FF00", @"FF00FF", @"FF0000", @"FFFF00", @"FFFFFF", @"000080", @"008080", @"008000", @"800080", @"800000", @"808000", @"808080", @"C0C0C0", nil];
      [c->attributes setObject:HexColor([colors objectAtIndex:p->ico < [colors count] ? p->ico : 0]) forKey:NSForegroundColorAttributeName];
    }
  else if (tag == PARABEGIN)
    {
      PAP *p = props;
      c->rowEnd = p->fTtp;
      NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
      [style setAlignment:p->jc == 1 ? NSCenterTextAlignment : p->jc == 2 ? NSRightTextAlignment : p->jc == 3 ? NSJustifiedTextAlignment : NSLeftTextAlignment];
      [style setHeadIndent:p->dxaLeft/20.0];
      [style setFirstLineHeadIndent:(p->dxaLeft+p->dxaLeft1)/20.0];
      [style setTailIndent:-p->dxaRight/20.0];
      [style setParagraphSpacing:p->dyaAfter/20.0];
      [style setParagraphSpacingBefore:p->dyaBefore/20.0];
      if (p->lspd.fMultLinespace) [style setLineHeightMultiple:p->lspd.dyaLine/240.0];
      [c->attributes setObject:style forKey:NSParagraphStyleAttributeName];
      if (p->ilfo > 0 && (U32)p->ilfo <= ps->nolfo && p->ilvl < 9)
        {
          LST *list = wvSearchLST(ps->lfo[p->ilfo-1].lsid, ps->lst, ps->noofLST);
          if (list && list->lvl && (!list->lstf.fSimpleList || p->ilvl == 0))
            {
              LVLF *level = &list->lvl[p->ilvl].lvlf;
              NSString *key = [NSString stringWithFormat:@"%d:%d", p->ilfo, p->ilvl];
              NSInteger count = [c->listCounters objectForKey:key] ? [[c->listCounters objectForKey:key] integerValue]+1 : level->iStartAt;
              [c->listCounters setObject:[NSNumber numberWithInteger:count] forKey:key];
              Append(c->text, level->nfc == 23 ? @"•\t" : [NSString stringWithFormat:@"%ld.\t", (long)count], c->attributes);
            }
        }
    }
  else if (tag == SECTIONBEGIN && ![c->document count])
    {
      SEP *p = props;
      [c->document setObject:[NSValue valueWithSize:NSMakeSize(p->xaPage/20.0,p->yaPage/20.0)] forKey:NSPaperSizeDocumentAttribute];
      [c->document setObject:[NSNumber numberWithDouble:p->dxaLeft/20.0] forKey:NSLeftMarginDocumentAttribute];
      [c->document setObject:[NSNumber numberWithDouble:p->dxaRight/20.0] forKey:NSRightMarginDocumentAttribute];
      [c->document setObject:[NSNumber numberWithDouble:abs(p->dyaTop)/20.0] forKey:NSTopMarginDocumentAttribute];
      [c->document setObject:[NSNumber numberWithDouble:abs(p->dyaBottom)/20.0] forKey:NSBottomMarginDocumentAttribute];
    }
  return 0;
}
static int DOCDocument(wvParseStruct *ps, wvTag tag) { return 0; }
static int DOCSpecial(wvParseStruct *ps, U16 ch, CHP *props)
{
  BeanDOCContext *c = ps->userData;
  if (ch != 1 && ch != 8) return DOCChar(ps, ch, 0, props->lidDefault);
  if (!DOCVisible(ps)) return 0;
  if (props->fOle2) { c->failed = YES; return 0; }
  Blip blip;
  memset(&blip, 0, sizeof(blip));
  NSSize size = NSZeroSize;
  BOOL found = NO;
  if (ch == 1 && ps->data)
    {
      long position = wvStream_tell(ps->data);
      if (props->fcPic_fcObj_lTagObj >= 0 && (U32)props->fcPic_fcObj_lTagObj < wvStream_size(ps->data))
        {
          PICF pic;
          wvStream_goto(ps->data, props->fcPic_fcObj_lTagObj);
          wvGetPICF(wvQuerySupported(&ps->fib, NULL), &pic, ps->data);
          if (pic.rgb && pic.lcb >= pic.cbHeader)
            {
              found = wv0x01(&blip, pic.rgb, pic.lcb-pic.cbHeader) != 0;
              /* Some writers leave padding after the BSE. libwv reports a
                 trailing-record failure after already decoding the image. */
              if ((blip.type == msoblipPNG || blip.type == msoblipJPEG)
                  && blip.blip.bitmap.m_pvBits) found = YES;
            }
          size = NSMakeSize(pic.dxaGoal/20.0, pic.dyaGoal/20.0);
        }
      wvStream_goto(ps->data, position);
    }
  else if (ch == 8 && ps->nooffspa)
    {
      FSPA *p = wvGetFSPAFromCP(ps->currentcp, ps->fspa, ps->fspapos, ps->nooffspa);
      if (p) { found = wv0x08(&blip, p->spid, ps) != 0; size = NSMakeSize((p->xaRight-p->xaLeft)/20.0,(p->yaBottom-p->yaTop)/20.0); }
    }
  BOOL added = NO;
  if (found)
    {
      if (blip.type == msoblipPNG || blip.type == msoblipJPEG)
        {
          wvStream *stream = blip.blip.bitmap.m_pvBits;
          NSUInteger length = stream ? wvStream_size(stream) : 0;
          if (length)
            {
              NSMutableData *data = [NSMutableData dataWithLength:length];
              wvStream_rewind(stream);
              wvStream_read([data mutableBytes], 1, length, stream);
              added = AddImage(c->text, data, blip.type == msoblipPNG ? @"image.png" : @"image.jpg", size, c->attributes);
            }
        }
      wvReleaseBlip(&blip);
    }
  if (!added) c->failed = YES;
  return 0;
}
static NSAttributedString *ReadDOC(NSData *data, NSDictionary **attrs, NSError **error)
{
  static BOOL initialized = NO;
  if (!initialized) { wvInit(); initialized = YES; }
  GsfInput *input = gsf_input_memory_new([data bytes], [data length], FALSE);
  GsfInfile *ole = gsf_infile_msole_new(input, NULL);
  GsfInput *word = ole ? gsf_infile_child_by_name(ole, "WordDocument") : NULL;
  BOOL valid = word && gsf_input_size(word) >= 68;
  const guint8 *fib = valid ? gsf_input_read(word, 12, NULL) : NULL;
  BOOL encrypted = fib && (fib[11] & 1);

  if (word) g_object_unref(word);
  if (ole) g_object_unref(ole);
  if (encrypted)
    { g_object_unref(input); WordError(error, @"Password-protected Word documents cannot be imported. Save an unencrypted copy first."); return nil; }
  if (!valid)
    { g_object_unref(input); WordError(error, @"This file is not a valid binary Word document."); return nil; }
  wvParseStruct parser;
  int status = wvInitParser_gsf(&parser, input);
  if (status)
    {
      BOOL encrypted = status > 0 && (status & 0x8000);
      /* libwv closes streams itself on initialization errors. */
      if (encrypted) wvOLEFree(&parser);
      g_object_unref(input);
      WordError(error, encrypted ? @"Password-protected Word documents cannot be imported. Save an unencrypted copy first." : @"This Word document is damaged or uses an unsupported version.");
      return nil;
    }
  if (parser.fib.fcMin > parser.fib.fcMac ||
      parser.fib.fcMac > wvStream_size(parser.mainfd))
    {
      wvOLEFree(&parser); g_object_unref(input);
      WordError(error, @"This Word document has invalid text ranges."); return nil;
    }
  BeanDOCContext c;
  c.text = [[[NSMutableAttributedString alloc] init] autorelease];
  c.attributes = [NSMutableDictionary dictionaryWithObject:WordFont(nil,12,NO,NO) forKey:NSFontAttributeName];
  c.document = [NSMutableDictionary dictionary]; c.fields = [NSMutableArray array]; c.hidden = NO; c.failed = NO; c.rowEnd = NO; c.listCounters = [NSMutableDictionary dictionary];
  parser.userData = &c;
  wvSetCharHandler(&parser, DOCChar); wvSetSpecialCharHandler(&parser, DOCSpecial);
  wvSetElementHandler(&parser, DOCElement); wvSetDocumentHandler(&parser, DOCDocument);
  @try { status = wvText(&parser); }
  @finally { wvOLEFree(&parser); g_object_unref(input); }
  if (status || c.failed)
    { WordError(error, @"This Word document is damaged or contains unsupported embedded content."); return nil; }
  if (attrs) *attrs = [[c.document copy] autorelease];
  return [[c.text copy] autorelease];
}

NSAttributedString *BeanImportWord(NSData *data, BOOL docx, NSDictionary **attributes, NSError **error)
{
  if (attributes) *attributes = nil;
  if (error) *error = nil;
  if (data == nil)
    {
      WordError(error, @"The Word document could not be read.");
      return nil;
    }
  if (![data length])
    {
      WordError(error, @"The Word document is empty.");
      return nil;
    }
  @try
    {
      if (docx)
        {
          BeanDOCXReader *reader = [[[BeanDOCXReader alloc] init] autorelease];
          return [reader read:data attributes:attributes error:error];
        }
      /* Word has also historically saved RTF documents with a .doc suffix. */
      if ([data length] >= 5 && !memcmp([data bytes], "{\\rtf", 5))
        {
          NSAttributedString *text = [[[NSAttributedString alloc] initWithRTF:data documentAttributes:attributes] autorelease];
          if (!text) WordError(error, @"This RTF-based Word document is damaged.");
          return text;
        }
      @synchronized([BeanDOCXReader class]) { return ReadDOC(data, attributes, error); }
    }
  @catch (NSException *exception)
    { WordError(error, @"The Word document could not be read because its contents are invalid."); return nil; }
}
