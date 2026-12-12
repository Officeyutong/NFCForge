// Persistent Tag / Card / HCE Profile Vault shared between nfcforge CLI and NFCForge.app
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface NFCForgeTagEntry : NSObject
@property (nonatomic, copy) NSString *entryID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *antenna;       // @"primary" or @"magsafe"
@property (nonatomic, copy) NSString *techName;      // @"ISO14443-A", @"ISO14443-B", @"FeliCa", @"ISO15693", etc.
@property (nonatomic) uint32_t technology;
@property (nonatomic) uint32_t tagType;
@property (nonatomic, copy) NSString *uidHex;
@property (nonatomic, copy, nullable) NSString *atqaHex;
@property (nonatomic, copy, nullable) NSString *sakHex;
@property (nonatomic, copy, nullable) NSString *atsHex;
@property (nonatomic, copy, nullable) NSString *pupiHex;
@property (nonatomic, copy, nullable) NSString *appDataHex;
@property (nonatomic, copy, nullable) NSString *idmHex;
@property (nonatomic, copy, nullable) NSString *pmmHex;
@property (nonatomic, copy, nullable) NSString *systemCodeHex;
@property (nonatomic, copy, nullable) NSString *ndefRawHex;
@property (nonatomic, copy, nullable) NSString *ndefSummary;
@property (nonatomic, strong, nullable) NSDictionary<NSString *, NSString *> *memoryBlocks; // @"block0" -> hex
@property (nonatomic, strong, nullable) NSDictionary<NSString *, NSString *> *hceApduRules; // @"00A40400..." -> @"9000"
@property (nonatomic, copy, nullable) NSString *cardCategory;     // @"passport", @"emv", @"transit", @"felica", @"ntag"
@property (nonatomic, copy, nullable) NSString *parsedHeadline;   // Short Chinese highlight (e.g. balance or passport holder)
@property (nonatomic, copy, nullable) NSString *parsedSummary;    // Structured multi-line Chinese summary
@property (nonatomic, strong, nullable) NSDictionary<NSString *, id> *parsedFields;
@property (nonatomic, strong, nullable) NSData *portraitData;     // DG2 JPEG/JP2 portrait photo (persisted as base64)
@property (nonatomic, copy) NSString *createdAt;
@property (nonatomic, copy, nullable) NSString *notes;

- (NSDictionary *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface NFCForgeVault : NSObject
+ (instancetype)sharedVault;
+ (NSString *)vaultFilePath;

- (NSArray<NFCForgeTagEntry *> *)allEntries;
- (nullable NFCForgeTagEntry *)entryWithID:(NSString *)entryID;
- (nullable NFCForgeTagEntry *)entryWithName:(NSString *)name;
- (BOOL)saveEntry:(NFCForgeTagEntry *)entry error:(NSError * _Nullable * _Nullable)error;
- (BOOL)deleteEntryWithID:(NSString *)entryID error:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)exportJSONData:(NSError * _Nullable * _Nullable)error;
- (NSInteger)importJSONData:(NSData *)data error:(NSError * _Nullable * _Nullable)error;

// Custom MIFARE Classic 6-byte key dictionary (persisted to mifare_keys.txt, shared between App & CLI)
- (NSArray<NSData *> *)customMifareKeys;
- (NSString *)customMifareKeysRawText;
- (BOOL)saveCustomMifareKeysRawText:(NSString *)rawText error:(NSError * _Nullable * _Nullable)error;

// Reusable APDU script presets (persisted to apdu_scripts.json, pre-populated with built-in Chinese presets)
- (NSArray<NSDictionary<NSString *, NSString *> *> *)allAPDUScripts;
- (BOOL)saveAPDUScriptWithName:(NSString *)name commands:(NSString *)commands error:(NSError * _Nullable * _Nullable)error;
- (BOOL)deleteAPDUScriptWithName:(NSString *)name error:(NSError * _Nullable * _Nullable)error;
@end

NS_ASSUME_NONNULL_END
