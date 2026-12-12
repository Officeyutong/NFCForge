// Native AVFoundation + Vision OCR live camera MRZ scanner for ICAO 9303 passports & permits
#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MRZScannerViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onMRZRecognized)(NSString *docNo, NSString *dobYYMMDD, NSString *expYYMMDD, NSString *rawLines);
@end

NS_ASSUME_NONNULL_END
