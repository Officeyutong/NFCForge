// Smart contactless card auto-probe & ICAO 9303 ePassport BAC reader
#pragma once

#import <Foundation/Foundation.h>
#import "NFCForgeVault.h"

NS_ASSUME_NONNULL_BEGIN

typedef NSData * _Nullable (^NFCForgeRawTransceiveBlock)(NSData *tx, NSError * _Nullable * _Nullable error);

@interface NFCForgeSmartParser : NSObject

// Automatically probes connected tag (eMRTD EF.CardAccess, China T-Union/PBOC transit,
// EMV/UnionPay bank card, FeliCa Suica/Octopus, or NTAG GET_VERSION) and populates entry.
+ (void)autoProbeAndParseEntry:(NFCForgeTagEntry *)entry
                    transceive:(NFCForgeRawTransceiveBlock)transceive;

// Performs full ICAO 9303 BAC authentication + Secure Messaging reads of
// EF.CardAccess, EF.COM, DG1 (MRZ fields), DG2 (portrait JPEG/JP2), DG11/DG12, and EF.SOD.
+ (BOOL)readPassportEntry:(NFCForgeTagEntry *)entry
                docNumber:(NSString *)docNumber
                      dob:(NSString *)dobYYMMDD
                   expiry:(NSString *)expYYMMDD
               transceive:(NFCForgeRawTransceiveBlock)transceive
                 progress:(nullable void (^)(NSString *step))progress
                    error:(NSError * _Nullable * _Nullable)error;

// Reads offline-accessible fields of a Chinese 2nd-Gen Resident ID Card (ISO 14443-3B):
// chip unique 8-byte DN/GUID (00 36 00 00 08), optional ATTRIB activation, PUPI/AppData, and challenge probe.
+ (BOOL)readChinaIDEntry:(NFCForgeTagEntry *)entry
              transceive:(NFCForgeRawTransceiveBlock)transceive
                progress:(nullable void (^)(NSString *step))progress
                   error:(NSError * _Nullable * _Nullable)error;

// Enumerates 35+ common ISO 7816-4 AIDs on the connected tag and returns array of hit dictionaries
// ({@"name", @"aid", @"sw", @"label", @"fciHex"}).
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)enumerateAIDsWithTransceive:(NFCForgeRawTransceiveBlock)transceive
                                                                        progress:(nullable void (^)(NSString *step))progress;

@end

NS_ASSUME_NONNULL_END
