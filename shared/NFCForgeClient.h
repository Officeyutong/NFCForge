// Unified NFC engine wrapping NearField.framework, NearFieldAccessory.framework, and NFCForgeNFCD XPC extension
#pragma once

#import <Foundation/Foundation.h>
#import "NearFieldPrivate.h"
#import "NFCForgeVault.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NFCForgeAntenna) {
    NFCForgeAntennaPrimary = 0, // Top NXP Stockholm controller (0x000c)
    NFCForgeAntennaMagSafe = 1, // Back NXP Hammerfest/Fury controller (0x0014)
};

@interface NFCForgeReadOptions : NSObject
@property (nonatomic) NFCForgeAntenna antenna;
@property (nonatomic) uint32_t technologyMask;      // 1=A, 2=B, 4=F, 16=ISO15693 (default 0x17 = all)
@property (nonatomic) BOOL continuous;
@property (nonatomic) BOOL readNDEF;
@property (nonatomic) BOOL autoParseSmartCard;      // Auto-probe ePassport/EMV/Transit/Suica/NTAG
@property (nonatomic) BOOL dumpMemory;              // NTAG/Ultralight pages or ISO15693 blocks
@property (nonatomic) BOOL enableExtendedPolling;   // via NFCForgeNFCD: unlocks MiFareStd, Jewel, Kovio, 3B, NFCIP
@property (nonatomic) BOOL enableFrameRF;           // via NFCForgeNFCD: bit 12 Frame RF interface
@property (nonatomic) BOOL skipMifareClassify;
@property (nonatomic) BOOL lpcd;
@property (nonatomic, copy, nullable) NSData *customECP;
@end

typedef NS_ENUM(NSInteger, NFCForgeCloneMode) {
    NFCForgeCloneModeAuto = 0,          // Infer from source entry (CUID for MIFARE/4B UID, NTAG for pages, ISO15693 for blocks)
    NFCForgeCloneModeMifareCUID = 1,    // MIFARE Classic 1K/4K -> CUID (Gen2) / FUID / UFUID blank card
    NFCForgeCloneModeNTAGPages = 2,     // NTAG21x / Ultralight -> blank NTAG/Ultralight (page 4+, optional magic UID pages 0..2)
    NFCForgeCloneModeISO15693 = 3,      // ISO 15693 -> blank ISO 15693 tag blocks
};

@interface NFCForgeCloneOptions : NSObject
@property (nonatomic) NFCForgeCloneMode mode;
@property (nonatomic) NFCForgeAntenna antenna;
@property (nonatomic) BOOL writeBlock0UID;      // CUID Block 0 (auto-BCC0) or magic NTAG UID pages 0..2
@property (nonatomic) BOOL writeDataBlocks;     // Write all dumped data blocks / pages
@property (nonatomic) BOOL writeSectorTrailers; // MIFARE sector trailers (validated Access Bits required)
@property (nonatomic, copy, nullable) NSArray<NSData *> *targetBlankKeys;
@end

@interface NFCForgeClient : NSObject

+ (instancetype)sharedClient;

// Hex & JSON helpers
+ (NSString *)hexStringFromData:(nullable NSData *)data spaced:(BOOL)spaced;
+ (nullable NSData *)dataFromHexString:(NSString *)hex;
+ (NSString *)technologyName:(uint32_t)tech type:(uint32_t)type;
+ (id)sanitizeForJSON:(nullable id)obj;

// ============================================================================
// 1. Hardware Telemetry & NFCForgeNFCD Extension RPC
// ============================================================================

- (NSDictionary *)collectHardwareTelemetry:(BOOL)includeMagSafe;
- (void)callExtensionAction:(NSString *)action
                     target:(NSString *)target
                     params:(nullable NSDictionary *)params
                 completion:(void (^)(NSDictionary *response))completion;
- (NSDictionary *)callExtensionActionSync:(NSString *)action
                                   target:(NSString *)target
                                   params:(nullable NSDictionary *)params
                                  timeout:(NSTimeInterval)timeout;

// ============================================================================
// 2. Reader / Transceive / Dump (Top Primary & Back MagSafe)
// ============================================================================

- (void)startReadingWithOptions:(NFCForgeReadOptions *)options
                          onTag:(void (^)(NFCForgeTagEntry *entry, id rawTag, id session))onTag
                        onError:(void (^)(NSError *error))onError;

- (void)stopReading;

// Single-shot interactive transceive (connects first detected tag, sends raw command(s), disconnects)
- (void)transceiveCommands:(NSArray<NSData *> *)commands
                   options:(NFCForgeReadOptions *)options
                completion:(void (^)(NFCForgeTagEntry * _Nullable tag, NSArray<NSDictionary *> * _Nullable exchanges, NSError * _Nullable error))completion;

// MIFARE Classic sector dump (requires NFCForgeNFCD extended polling with MiFareStd enabled)
- (void)dumpMifareClassicWithKeys:(NSArray<NSData *> *)customKeys
                         progress:(nullable void (^)(NSString *logLine))progress
                       completion:(void (^)(NFCForgeTagEntry * _Nullable entry, NSError * _Nullable error))completion;

// ICAO 9303 ePassport / Travel Document BAC reader (reads EF.CardAccess, EF.COM, DG1, DG2 portrait, DG11/12, EF.SOD)
- (void)readPassportWithDocNumber:(NSString *)docNumber
                              dob:(NSString *)dobYYMMDD
                           expiry:(NSString *)expYYMMDD
                          antenna:(NFCForgeAntenna)antenna
                         progress:(nullable void (^)(NSString *step))progress
                       completion:(void (^)(NFCForgeTagEntry * _Nullable entry, NSError * _Nullable error))completion;

// China 2nd-Gen Resident ID Card reader (arms NFCForgeNFCD Type 3B / optional Frame RF, reads 8-byte chip DN via 00 36 00 00 08)
- (void)readChinaIDWithAntenna:(NFCForgeAntenna)antenna
                       frameRF:(BOOL)useFrameRF
                      progress:(nullable void (^)(NSString *step))progress
                    completion:(void (^)(NFCForgeTagEntry * _Nullable entry, NSError * _Nullable error))completion;

// ============================================================================
// 3. NDEF Write / Format / Lock
// ============================================================================

- (void)writeNDEFData:(NSData *)rawNdef
          formatFirst:(BOOL)formatFirst
             lockCard:(BOOL)lockCard
           completion:(void (^)(BOOL success, NFCForgeTagEntry * _Nullable tag, NSError * _Nullable error))completion;

// Clone a saved/read tag entry onto a compatible blank/magic card (CUID/FUID MIFARE, NTAG/Ultralight, ISO 15693)
- (void)cloneTagEntry:(NFCForgeTagEntry *)sourceEntry
              options:(NFCForgeCloneOptions *)options
             progress:(nullable void (^)(NSString *logLine))progress
           completion:(void (^)(BOOL success, NSString *summary, NSError * _Nullable error))completion;

// Enumerate 35+ common ISO 7816-4 AIDs on the next tapped card
- (void)enumerateAIDsWithAntenna:(NFCForgeAntenna)antenna
                        progress:(nullable void (^)(NSString *step))progress
                      completion:(void (^)(NFCForgeTagEntry * _Nullable tag, NSArray<NSDictionary<NSString *, NSString *> *> * _Nullable hits, NSError * _Nullable error))completion;

// NTAG213/215/216 password tool: verify (isAuthOnly), set password+PACK+AUTH0, or clear (isClear -> AUTH0=0xFF)
- (void)ntagPasswordWithPassword:(nullable NSData *)pwd4
                            pack:(nullable NSData *)pack2
                       auth0Page:(uint8_t)auth0Page
                 currentPassword:(nullable NSData *)curPwd4
                      isAuthOnly:(BOOL)isAuthOnly
                         isClear:(BOOL)isClear
                         antenna:(NFCForgeAntenna)antenna
                      completion:(void (^)(BOOL success, NSString *summary, NSError * _Nullable error))completion;

// Deep probe Apple MagSafe accessory (case / wallet / battery) via back Hammerfest coil
- (void)probeMagSafeAccessoryWithProgress:(nullable void (^)(NSString *step))progress
                               completion:(void (^)(NFCForgeTagEntry * _Nullable entry, NSDictionary * _Nullable details, NSError * _Nullable error))completion;

// ============================================================================
// 4. Emulation (NDEF Type 4 Tag, ISO-DEP HCE, Extended NCI Listen A/B/F)
// ============================================================================

- (void)startNDEFEmulationWithRawData:(NSData *)ndefData
                             writable:(BOOL)writable
                               onLog:(void (^)(NSString *line))onLog
                           completion:(void (^)(BOOL started, NSError * _Nullable error))completion;

- (void)startHCEEmulationWithRules:(NSDictionary<NSString *, NSString *> *)apduRules
                        defaultAID:(nullable NSString *)aidHex
                         customECP:(nullable NSData *)ecp
                             onLog:(void (^)(NSString *line))onLog
                        completion:(void (^)(BOOL started, NSError * _Nullable error))completion;

// Extended NCI Listen-Mode Emulation via NFCForgeNFCD (Type A UID / Type B PUPI / Type F IDm+PMm+SysCode)
- (void)startExtendedListenEmulationWithType:(NSString *)type // @"a", @"b", @"f"
                                      params:(NSDictionary *)params
                                   hceRules:(nullable NSDictionary<NSString *, NSString *> *)hceRules
                                      onLog:(void (^)(NSString *line))onLog
                                 completion:(void (^)(BOOL started, NSError * _Nullable error))completion;

- (void)stopEmulation;

// ============================================================================
// 5. RF Lab: Field Detect + ECP Sniffer, Continuous Wave, RF Gain, Self-Test
// ============================================================================

- (void)startFieldDetectUnfiltered:(BOOL)unfiltered
                           onEvent:(void (^)(NSString *summary, BOOL fieldPresent))onEvent
                           onError:(void (^)(NSError *error))onError;
- (void)stopFieldDetect;

- (void)setContinuousWave:(BOOL)enable
           frequencySweep:(BOOL)sweep
                  antenna:(NFCForgeAntenna)antenna
               completion:(nullable void (^)(BOOL ok, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
