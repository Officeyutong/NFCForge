#pragma once
#import <UIKit/UIKit.h>
#import "NFCForgeVault.h"

@interface EmulateViewController : UIViewController
- (void)preloadTagEntryForEmulation:(NFCForgeTagEntry *)entry;
- (void)preloadAndStartEmulationForEntry:(NFCForgeTagEntry *)entry autoStopSeconds:(NSInteger)seconds;
@end
