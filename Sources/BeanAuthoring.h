/* Rich document authoring on GNUstep. GPL version 3 or later.
   Copyright (C) 2026 Gregory Casamento <greg.casamento@gmail.com> */
#import "MyDocument.h"

void BeanInstallAuthoringMenu(void);

@interface MyDocument (BeanAuthoring)

- (void)finishHeadingIfNeeded;
- (IBAction)applyHeading:(id)sender;
- (IBAction)applyDotLeader:(id)sender;
- (IBAction)numberHeadings:(id)sender;
- (IBAction)insertContents:(id)sender;
- (IBAction)updateContents:(id)sender;
- (IBAction)insertBeanTable:(id)sender;
- (void)insertTableWithRows:(NSInteger)rows columns:(NSInteger)columns;

@end
