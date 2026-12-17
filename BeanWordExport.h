/* DOCX export for Bean. GPL version 3 or later. */
#import <Cocoa/Cocoa.h>

/* Returns an autoreleased OOXML package, or nil with an encoding error. */
NSData *BeanExportDOCX(NSAttributedString *text, NSDictionary *attributes,
                      NSError **error);
