#pragma once
#import <UIKit/UIKit.h>
#import "NFCForgeVault.h"

@interface EmulateViewController : UIViewController
- (void)preloadTagEntryForEmulation:(NFCForgeTagEntry *)entry;
@end
