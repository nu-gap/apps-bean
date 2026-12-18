/* Page headers and footers. GPL version 3 or later.
   Copyright (C) 2026 Gregory Casamento <greg.casamento@gmail.com> */
#import <Cocoa/Cocoa.h>

extern NSString * const BeanPageDecorationsKey;
NSDictionary *BeanPageDecorations(id value);
BOOL BeanHasPageDecorations(NSDictionary *value);
NSString *BeanPageText(NSString *value, NSInteger page, NSInteger total);
void BeanDrawPageDecorations(NSPrintInfo *info, NSRect page,
                             NSInteger index, NSInteger total);
void BeanWritePageDecorations(NSDictionary *value, NSFileWrapper *wrapper);
NSDictionary *BeanReadPageDecorations(NSFileWrapper *wrapper);
void BeanInstallPageDecorationsMenu(void);
