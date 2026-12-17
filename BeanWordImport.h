/* Word import returns an autoreleased rich-text document. No office suite is used. */
#import <Cocoa/Cocoa.h>
NSAttributedString *BeanImportWord(NSData *data, BOOL docx,
                                  NSDictionary **attributes, NSError **error);
