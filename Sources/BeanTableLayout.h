/* Bean table layout. GPL version 2 or later. */
#import <Cocoa/Cocoa.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSHorizontalTypesetter.h>
#endif

/* Paragraph roles: 1…9 for headings, -1…-9 for contents entries. */
extern NSString * const BeanOutlineAttribute;
extern NSString * const BeanTableCellsAttribute;
extern NSString * const BeanTabLeaderOption;
void BeanDrawTabLeaders(NSLayoutManager *manager, NSRange glyphs, NSPoint origin);
BOOL BeanHasOutline(NSAttributedString *text);
BOOL BeanHasTables(NSAttributedString *text);
void BeanWriteTables(NSAttributedString *text, NSFileWrapper *wrapper);
NSAttributedString *BeanReadTables(NSAttributedString *text,
                                  NSFileWrapper *wrapper);
void BeanDrawTables(NSLayoutManager *manager, NSRange glyphs, NSPoint origin);
#ifdef GNUSTEP
@interface BeanTypesetter : GSHorizontalTypesetter

@end
#endif
