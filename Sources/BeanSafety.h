#import <Cocoa/Cocoa.h>

BOOL BeanWriteWrapper(NSFileWrapper *wrapper, NSString *path,
                      NSError **error);
NSString *BeanRecoveryDirectory(void);
