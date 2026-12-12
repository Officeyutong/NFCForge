// Verified against NearField.framework & NearFieldAccessory.framework on iPhone14,5 iOS 17.2.1 (21C66)
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// ============================================================================
// Core Tag & NDEF Models (NearField.framework)
// ============================================================================

@protocol NFTag <NSObject>
@property (nonatomic, readonly) unsigned int technology; // 1=TypeA, 2=TypeB, 4=FeliCa, 8/16=ISO15693
@property (nonatomic, readonly) unsigned int type;       // 1=UL, 2=MifareStd, 3=ISO7816/4A, 4=NDEF, 5=DESFire, 6=4B, 7=FeliCa, 8=ISO15693
@property (nonatomic, readonly, copy, nullable) NSData *tagID;
@property (nonatomic, readonly, copy, nullable) NSData *UID;
@property (nonatomic, readonly, copy, nullable) NSData *AppData;
@property (nonatomic, readonly) unsigned int ndefAvailability;
@property (nonatomic, readonly) unsigned long long ndefMessageSize;
@property (nonatomic, readonly) unsigned long long ndefContainerSize;
@property (nonatomic, readonly, nullable) NSData *atqa;
@property (nonatomic, readonly, nullable) NSData *sak;
@property (nonatomic, readonly, nullable) NSData *historicalBytes;
@property (nonatomic, readonly, nullable) NSData *selectedAID;
@property (nonatomic, readonly, nullable) NSData *pupi;
@property (nonatomic, readonly, nullable) NSData *applicationData;
@property (nonatomic, readonly, nullable) NSData *IDm;
@property (nonatomic, readonly, nullable) NSData *PMm;
@property (nonatomic, readonly, nullable) NSData *SystemCode;
@property (nonatomic, readonly, nullable) NSArray<NSData *> *allSystemCodes;
@end

@interface NFTag : NSObject <NFTag, NSSecureCoding>
@end

@interface NFNdefRecord : NSObject <NSSecureCoding>
+ (instancetype)emptyRecord;
+ (nullable instancetype)recordWithURI:(NSString *)uri;
+ (nullable instancetype)recordWithText:(NSString *)text lang:(NSString *)lang;
+ (nullable instancetype)recordWithTelephone:(NSString *)tel;
+ (nullable NSArray<NFNdefRecord *> *)recordsFromBytes:(const void *)bytes length:(unsigned int)length;
- (nullable instancetype)initWithBytes:(const void *)bytes length:(unsigned int)length;
- (nullable NSData *)asData;
- (nullable NSString *)decode;
@property (nonatomic) unsigned char header;
@property (nonatomic) unsigned char typeNameFormat;
@property (nonatomic, strong, nullable) NSData *type;
@property (nonatomic, strong, nullable) NSData *identifier;
@property (nonatomic, strong, nullable) NSData *payload;
@property (nonatomic) BOOL messageBegin;
@property (nonatomic) BOOL messageEnd;
@property (nonatomic) BOOL shortRecord;
@property (nonatomic) BOOL chunked;
@end

@interface NFNdefMessage : NSObject <NSSecureCoding>
- (instancetype)init;
- (nullable instancetype)initWithBytes:(const void *)bytes length:(unsigned int)length;
- (void)addRecord:(NFNdefRecord *)record;
- (void)addRecordArray:(NSArray<NFNdefRecord *> *)records;
- (nullable NSData *)asData;
- (nullable NSString *)decode;
- (NSArray<NFNdefRecord *> *)records;
@end

// ============================================================================
// Hardware Controller & Field Notifications (NearField.framework)
// ============================================================================

@interface NFHardwareControllerInfo : NSObject <NSSecureCoding>
- (NSDictionary *)asDictionary;
@property (nonatomic, readonly) unsigned long long siliconName;
@property (nonatomic, readonly) unsigned long long siliconVersion;
@property (nonatomic, readonly) unsigned long long ROMVersion;
@property (nonatomic, readonly) unsigned long long firmwareVersion;
@property (nonatomic, readonly) unsigned long long firmwareRevision;
@property (nonatomic, readonly) unsigned long long middlewareVersion;
@property (nonatomic, readonly) BOOL hasAntenna;
@property (nonatomic, readonly) BOOL hasMFW;
@property (nonatomic, readonly) BOOL hasLPEMSupport;
@property (nonatomic, readonly) BOOL hasHLMSupport;
@property (nonatomic, readonly) BOOL hasCarKeySupport;
@property (nonatomic, readonly) BOOL hasReaderModeSupport;
@property (nonatomic, readonly) BOOL hasIcfResistor;
@property (nonatomic, readonly) BOOL poweredRunDuringSleep;
@end

@interface NFFieldNotification : NSObject <NSSecureCoding>
@property (nonatomic, readonly) unsigned long long notificationType;
@property (nonatomic, readonly) unsigned int rfTechnology;
@property (nonatomic, readonly) unsigned short typeFSystemCode;
@property (nonatomic, readonly, nullable) NSDate *creationDate;
@property (nonatomic, readonly) BOOL cachedBeforeRFReset;
@end

@interface NFFieldNotificationECP1_0 : NFFieldNotification
@property (nonatomic, readonly) BOOL odaRequired;
@property (nonatomic, readonly) unsigned int terminalMode;
@property (nonatomic, readonly) unsigned int terminalType;
@end

@interface NFFieldNotificationECP2_0 : NFFieldNotification
@property (nonatomic, readonly) BOOL odaRequired;
@property (nonatomic, readonly) unsigned long long terminalType;
@property (nonatomic, readonly) unsigned char terminalSubType;
@property (nonatomic, readonly, nullable) NSArray<NSData *> *tciArray;
@property (nonatomic, readonly, nullable) NSData *openLoopSchemeBitfield;
@property (nonatomic, readonly, nullable) NSData *homeKitSchemeDataPayload;
@property (nonatomic, readonly, nullable) NSData *readerIdentifier;
@property (nonatomic, readonly) unsigned int pairingMode;
@property (nonatomic, readonly, nullable) NSData *terminalTypeData;
@property (nonatomic, readonly, nullable) NSDictionary *userInfo;
@end

// ============================================================================
// Sessions (NearField.framework)
// ============================================================================

@interface NFSession : NSObject
- (void)endSession;
- (void)endSessionWithCompletion:(nullable void (^)(void))completion;
- (BOOL)isFirstInQueue;
- (unsigned long long)state;
@end

@interface NFReaderSessionPollConfig : NSObject
+ (instancetype)pollConfigWithTechnology:(unsigned int)tech;
- (NSDictionary *)asDictionary;
@property (nonatomic) unsigned int technology;
@property (nonatomic) unsigned int pollDuration;
@property (nonatomic) BOOL lpcd;
@property (nonatomic) BOOL fieldDetect;
@property (nonatomic) BOOL skipMifareClassify;
@property (nonatomic, strong, nullable) NSData *ecp;
@end

@class NFReaderSession;
@protocol NFReaderSessionDelegate <NSObject>
@optional
- (void)readerSession:(NFReaderSession *)session didDetectTags:(NSArray<id<NFTag>> *)tags;
- (void)readerSessionDidEndUnexpectedly:(NFReaderSession *)session;
- (void)readerSession:(NFReaderSession *)session externalReaderFieldNotification:(NFFieldNotification *)notification;
@end

@interface NFReaderSession : NFSession
@property (nonatomic, weak, nullable) id<NFReaderSessionDelegate> delegate;
- (BOOL)startPollingWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)startPollingForTechnology:(unsigned int)tech error:(NSError * _Nullable * _Nullable)error;
- (BOOL)startPollingWithConfig:(NFReaderSessionPollConfig *)config error:(NSError * _Nullable * _Nullable)error;
- (BOOL)startLPCDPollingWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)stopPollingWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)restartPollingWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)connectTag:(id<NFTag>)tag error:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)disconnectTagWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)disconnectTagWithCardRemoval:(NSError * _Nullable * _Nullable)error;
- (BOOL)checkPresenceWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)transceive:(NSData *)apdu error:(NSError * _Nullable * _Nullable)error;
- (BOOL)checkNdefSupportsRead:(BOOL *)read andWrite:(BOOL *)write error:(NSError * _Nullable * _Nullable)error;
- (nullable NFNdefMessage *)ndefReadWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)ndefWrite:(NFNdefMessage *)message error:(NSError * _Nullable * _Nullable)error;
- (BOOL)formatNdefWithKey:(nullable NSData *)key error:(NSError * _Nullable * _Nullable)error;
- (BOOL)setECPPayload:(NSData *)payload error:(NSError * _Nullable * _Nullable)error;
- (BOOL)setPollingProfile:(long long)profile error:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)skipMifareClassification;
- (nullable NSError *)enableContinuousWave:(BOOL)enable withFrequencySweep:(BOOL)sweep;
- (nullable NSDictionary *)felicaStateWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)felicaRequestService:(NSArray<NSData *> *)nodes error:(NSError * _Nullable * _Nullable)error;
@end

@class NFHCESession;
@protocol NFHCESessionDelegate <NSObject>
@optional
- (void)hceSession:(NFHCESession *)session didReceiveAPDU:(NSData *)apdu;
- (void)hceSessionDidConnect:(NFHCESession *)session;
- (void)hceSessionDidDisconnect:(NFHCESession *)session;
- (void)hceSessionDidEndUnexpectedly:(NFHCESession *)session;
- (void)hceSession:(NFHCESession *)session didReceiveField:(NFFieldNotification *)field;
@end

@interface NFHCESession : NFSession
@property (nonatomic, weak, nullable) id<NFHCESessionDelegate> delegate;
- (nullable NSError *)startEmulation;
- (nullable NSError *)stopEmulation;
- (nullable NSError *)sendAPDU:(NSData *)apdu;
- (nullable NSError *)sendAPDU:(NSData *)apdu startReadOnCompletion:(BOOL)startRead;
- (nullable NSData *)readAPDU:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)readAPDUWithCompletion:(void (^)(NSData * _Nullable apdu, NSError * _Nullable err))completion;
- (nullable NSError *)requestEmulationAssertion:(double)duration;
- (void)restartDiscovery;
@end

@class NFNdefTagSession;
@protocol NFNdefTagSessionDelegate <NSObject>
@optional
- (void)ndefTagSession:(NFNdefTagSession *)session didTagStateChange:(unsigned int)state;
- (void)ndefTagSessionDidEndUnexpectedly:(NFNdefTagSession *)session;
@end

@interface NFNdefTagSession : NFSession
@property (nonatomic, weak, nullable) id<NFNdefTagSessionDelegate> delegate;
- (BOOL)startEmulation:(NSData *)data error:(NSError * _Nullable * _Nullable)error;
- (BOOL)startEmulation:(NSData *)data withMessageType:(unsigned int)type error:(NSError * _Nullable * _Nullable)error;
- (BOOL)startEmulationWithNdefMessage:(NFNdefMessage *)msg error:(NSError * _Nullable * _Nullable)error;
- (BOOL)stopEmulationWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)setTagData:(NSData *)data error:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)getTagDataWithError:(NSError * _Nullable * _Nullable)error;
- (BOOL)enableWrite:(BOOL)enable error:(NSError * _Nullable * _Nullable)error;
@end

@class NFFieldDetectSession;
@protocol NFFieldDetectSessionDelegate <NSObject>
@optional
- (void)fieldDetectSession:(NFFieldDetectSession *)session didDetectField:(BOOL)present;
- (void)fieldDetectSession:(NFFieldDetectSession *)session didEnterFieldWithNotification:(NFFieldNotification *)notification;
- (void)fieldDetectSessionDidEndUnexpectedly:(NFFieldDetectSession *)session;
@end

@interface NFFieldDetectSession : NFSession
@property (nonatomic, weak, nullable) id<NFFieldDetectSessionDelegate> delegate;
- (BOOL)isTimeLimited;
@end

@interface NFHardwareManager : NSObject
+ (instancetype)sharedHardwareManager;
+ (instancetype)sharedHardwareManagerWithNoUI;
- (nullable NFHardwareControllerInfo *)controllerInfoWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)getDieIDWithError:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)getTemperature:(double *)temperature;
- (nullable NSDictionary *)getPowerCounters:(NSError * _Nullable * _Nullable)error;
- (nullable NSDictionary *)getFlashWriteCounters:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)rfSettings;
- (nullable NSDictionary *)stateInfo:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)getRadioEnabledState:(long long *)state;
- (nullable NSError *)setRadioEnabledSetting:(BOOL)enabled;
- (BOOL)setFieldDetectEnabled:(BOOL)enabled;
- (void)setSuspendBackgroundTagReading:(BOOL)suspend;
- (BOOL)isBackgroundTagReadingAvailable;
- (BOOL)areFeaturesSupported:(unsigned long long)features outError:(NSError * _Nullable * _Nullable)error;
- (nullable NFSession *)startReaderSession:(void (^)(NFReaderSession * _Nullable session, NSError * _Nullable error))completion;
- (nullable NFSession *)startHCESession:(void (^)(NFHCESession * _Nullable session, NSError * _Nullable error))completion;
- (nullable NFSession *)startHCESessionWithConfiguration:(NSDictionary *)config completion:(void (^)(NFHCESession * _Nullable session, NSError * _Nullable error))completion;
- (nullable NFSession *)startNdefTagSession:(void (^)(NFNdefTagSession * _Nullable session, NSError * _Nullable error))completion;
- (nullable NFSession *)startFieldDetectSession:(void (^)(NFFieldDetectSession * _Nullable session, NSError * _Nullable error))completion;
- (nullable NFSession *)startUnfilteredFieldDetectSession:(void (^)(NFFieldDetectSession * _Nullable session, NSError * _Nullable error))completion;
@end

// ============================================================================
// Secondary MagSafe Controller (NearFieldAccessory.framework)
// ============================================================================

@interface NFACTag : NSObject <NSSecureCoding>
@property (nonatomic, readonly) unsigned int technology;
@property (nonatomic, readonly) unsigned int type;
@property (nonatomic, readonly, nullable) NSData *tagID;
@property (nonatomic, readonly, nullable) NSData *UID;
@property (nonatomic, readonly, nullable) NSData *atqa;
@property (nonatomic, readonly, nullable) NSData *sak;
@property (nonatomic, readonly, nullable) NSData *historicalBytes;
@property (nonatomic, readonly, nullable) NSData *pupi;
@property (nonatomic, readonly, nullable) NSData *IDm;
@property (nonatomic, readonly, nullable) NSData *PMm;
@property (nonatomic, readonly, nullable) NSData *SystemCode;
- (NSDictionary *)asDictionary;
@end

@interface NFAccessorySession : NSObject
- (void)endSessionWithCompletion:(nullable void (^)(void))completion;
- (unsigned long long)state;
@end

@class NFAccessoryReaderSession;
@protocol NFAccessoryReaderSessionDelegate <NSObject>
@optional
- (void)readerSession:(NFAccessoryReaderSession *)session didDetectTags:(NSArray<NFACTag *> *)tags;
- (void)readerSessionDidEndUnexpectedly:(NFAccessoryReaderSession *)session;
@end

@interface NFAccessoryReaderSession : NFAccessorySession
@property (nonatomic, weak, nullable) id<NFAccessoryReaderSessionDelegate> delegate;
- (BOOL)startPolling:(NSError * _Nullable * _Nullable)error;
- (BOOL)startPollingForTechnology:(unsigned int)tech error:(NSError * _Nullable * _Nullable)error;
- (BOOL)stopPolling:(NSError * _Nullable * _Nullable)error;
- (BOOL)connectTag:(NFACTag *)tag error:(NSError * _Nullable * _Nullable)error;
- (BOOL)disconnectTag:(NSError * _Nullable * _Nullable)error;
- (BOOL)checkPresence:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)transceive:(NSData *)data error:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)readNDEF:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)setTagDataRate:(int)rate;
- (nullable NSError *)enableContinuousWave:(BOOL)enable withFrequencySweep:(BOOL)sweep;
@end

@interface NFAccessoryHardwareManager : NSObject
+ (instancetype)sharedHardwareManager;
- (BOOL)connect;
- (void)disconnect;
- (nullable NSDictionary *)getInfo;
- (nullable NSData *)getDieId:(NSError * _Nullable * _Nullable)error;
- (nullable NSDictionary *)getPowerCounters:(NSError * _Nullable * _Nullable)error;
- (nullable NSData *)getRfSettings:(NSError * _Nullable * _Nullable)error;
- (nullable NSError *)enableLPCD:(BOOL)enable;
- (nullable NSError *)enableMultiTag:(BOOL)enable;
- (nullable NFAccessorySession *)startReaderSession:(void (^)(NFAccessoryReaderSession * _Nullable session, NSError * _Nullable error))completion;
@end

NS_ASSUME_NONNULL_END
