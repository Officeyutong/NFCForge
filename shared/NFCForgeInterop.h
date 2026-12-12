// Flipper Zero (.nfc) & Proxmark3 (.mfd / .bin / Amiibo NTAG215) Import & Export
#pragma once

#import <Foundation/Foundation.h>
#import "NFCForgeVault.h"

NS_ASSUME_NONNULL_BEGIN

@interface NFCForgeInterop : NSObject

// Export a Vault entry to Flipper Zero .nfc format (v4 compatible)
+ (NSString *)exportFlipperNFCString:(NFCForgeTagEntry *)entry;

// Parse a Flipper Zero .nfc file string into a ready-to-use NFCForgeTagEntry
+ (nullable NFCForgeTagEntry *)importFlipperNFCString:(NSString *)text
                                          defaultName:(nullable NSString *)name
                                                error:(NSError * _Nullable * _Nullable)error;

// Export MIFARE Classic (1024B/4096B) or NTAG/Ultralight pages to raw binary .mfd/.bin
+ (nullable NSData *)exportRawDumpData:(NFCForgeTagEntry *)entry
                                 error:(NSError * _Nullable * _Nullable)error;

// Import raw .mfd (1024B/4096B MIFARE Classic) or .bin (532B/540B/572B NTAG215/Amiibo)
+ (nullable NFCForgeTagEntry *)importRawDumpData:(NSData *)data
                                     defaultName:(nullable NSString *)name
                                           error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
