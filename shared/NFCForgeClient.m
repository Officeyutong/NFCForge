#import "NFCForgeClient.h"
#import "NFCForgeCore.h"
#import "NFCForgeIPC.h"
#import "NFCDDriverPrivate.h"
#import "NFCForgeSmartParser.h"
#import <objc/message.h>
#include <math.h>

@implementation NFCForgeReadOptions
- (instancetype)init {
    self = [super init];
    if (self) {
        _antenna = NFCForgeAntennaPrimary;
        _technologyMask = 0x17; // A(1) | B(2) | F(4) | ISO15693(16)
        _continuous = NO;
        _readNDEF = YES;
        _autoParseSmartCard = YES;
        _dumpMemory = NO;
        _enableExtendedPolling = NO;
        _enableFrameRF = NO;
        _skipMifareClassify = NO;
        _lpcd = NO;
    }
    return self;
}
@end

@implementation NFCForgeCloneOptions
- (instancetype)init {
    self = [super init];
    if (self) {
        _mode = NFCForgeCloneModeAuto;
        _antenna = NFCForgeAntennaPrimary;
        _writeBlock0UID = YES;
        _writeDataBlocks = YES;
        _writeSectorTrailers = NO;
    }
    return self;
}
@end

@interface NFCForgeClient () <NFReaderSessionDelegate, NFAccessoryReaderSessionDelegate, NFHCESessionDelegate, NFNdefTagSessionDelegate, NFFieldDetectSessionDelegate>
@property (nonatomic, strong, nullable) NFReaderSession *activePrimaryReader;
@property (nonatomic, strong, nullable) NFAccessoryReaderSession *activeMagSafeReader;
@property (nonatomic, strong, nullable) NFHCESession *activeHCESession;
@property (nonatomic, strong, nullable) NFNdefTagSession *activeNdefSession;
@property (nonatomic, strong, nullable) NFFieldDetectSession *activeFieldSession;
@property (nonatomic, strong, nullable) NFReaderSession *activeCWSession;
@property (nonatomic, strong, nullable) NFAccessoryReaderSession *activeMagSafeCWSession;

@property (nonatomic, strong, nullable) NFCForgeReadOptions *currentReadOptions;
@property (nonatomic, copy, nullable) void (^onTagCallback)(NFCForgeTagEntry *, id, id);
@property (nonatomic, copy, nullable) void (^onReadErrorCallback)(NSError *);
@property (nonatomic, copy, nullable) void (^onHCELogCallback)(NSString *);
@property (nonatomic, strong, nullable) NSDictionary<NSString *, NSString *> *activeHCERules;
@property (nonatomic, copy, nullable) NSString *activeHCEAidHex;
@property (nonatomic, copy, nullable) void (^onFieldEventCallback)(NSString *, BOOL);
@property (nonatomic, copy, nullable) void (^onFieldErrorCallback)(NSError *);
@property (nonatomic) BOOL extendedListenActive;
@end

@implementation NFCForgeClient {
    dispatch_queue_t _workQueue;
}

+ (instancetype)sharedClient {
    static NFCForgeClient *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[NFCForgeClient alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("com.nfcforge.client", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - Helpers

+ (NSString *)hexStringFromData:(nullable NSData *)data spaced:(BOOL)spaced {
    if (!data || data.length == 0) return @"";
    size_t maxLen = data.length * (spaced ? 3 : 2) + 2;
    char *buf = (char *)malloc(maxLen);
    if (!buf) return @"";
    int n = nfc_hex_encode((const uint8_t *)data.bytes, data.length, spaced, buf, maxLen);
    NSString *s = (n >= 0) ? [NSString stringWithUTF8String:buf] : @"";
    free(buf);
    return s;
}

+ (nullable NSData *)dataFromHexString:(NSString *)hex {
    if (!hex || hex.length == 0) return nil;
    const char *cstr = hex.UTF8String;
    size_t cap = strlen(cstr) / 2 + 4;
    uint8_t *buf = (uint8_t *)malloc(cap);
    if (!buf) return nil;
    int n = nfc_hex_decode(cstr, buf, cap);
    if (n < 0) {
        free(buf);
        return nil;
    }
    NSData *d = [NSData dataWithBytes:buf length:(NSUInteger)n];
    free(buf);
    return d;
}

+ (NSString *)technologyName:(uint32_t)tech type:(uint32_t)type {
    NSMutableString *s = [NSMutableString string];
    if (tech == 1) [s appendString:@"ISO14443-A"];
    else if (tech == 2) [s appendString:@"ISO14443-B"];
    else if (tech == 4) [s appendString:@"FeliCa"];
    else if (tech == 8 || tech == 16) [s appendString:@"ISO15693"];
    else [s appendFormat:@"Tech(0x%X)", tech];

    switch (type) {
        case 1: [s appendString:@" / Ultralight-NTAG"]; break;
        case 2: [s appendString:@" / MIFARE Classic"]; break;
        case 3: [s appendString:@" / ISO7816-4A"]; break;
        case 4: [s appendString:@" / NDEF"]; break;
        case 5: [s appendString:@" / DESFire"]; break;
        case 6: [s appendString:@" / ISO7816-4B"]; break;
        case 7: [s appendString:@" / FeliCa"]; break;
        case 8: [s appendString:@" / ISO15693"]; break;
        default: if (type != 0) [s appendFormat:@" / Type(%u)", type]; break;
    }
    return s;
}

+ (id)sanitizeForJSON:(nullable id)obj {
    if (!obj || obj == [NSNull null]) {
        return [NSNull null];
    }
    if ([obj isKindOfClass:[NSString class]]) {
        return obj;
    }
    if ([obj isKindOfClass:[NSNumber class]]) {
        double v = [(NSNumber *)obj doubleValue];
        if (!isfinite(v)) {
            return [obj description];
        }
        return obj;
    }
    if ([obj isKindOfClass:[NSData class]]) {
        return [self hexStringFromData:(NSData *)obj spaced:NO];
    }
    if ([obj isKindOfClass:[NSDate class]]) {
        static NSISO8601DateFormatter *fmt = nil;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            fmt = [[NSISO8601DateFormatter alloc] init];
        });
        return [fmt stringFromDate:(NSDate *)obj] ?: [obj description];
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)obj;
        NSMutableDictionary *res = [NSMutableDictionary dictionaryWithCapacity:dict.count];
        for (id key in dict) {
            NSString *k = [key isKindOfClass:[NSString class]] ? (NSString *)key : [key description];
            if (!k) continue;
            res[k] = [self sanitizeForJSON:dict[key]];
        }
        return res;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *arr = (NSArray *)obj;
        NSMutableArray *res = [NSMutableArray arrayWithCapacity:arr.count];
        for (id item in arr) {
            [res addObject:[self sanitizeForJSON:item]];
        }
        return res;
    }
    if ([obj isKindOfClass:[NSSet class]]) {
        NSSet *set = (NSSet *)obj;
        NSMutableArray *res = [NSMutableArray arrayWithCapacity:set.count];
        for (id item in set) {
            [res addObject:[self sanitizeForJSON:item]];
        }
        return res;
    }
    return [obj description] ?: @"<nil>";
}

static NSData * _Nullable safeTagData(id tag, SEL sel) {
    if (!tag || ![tag respondsToSelector:sel]) return nil;
    @try {
        id val = ((id (*)(id, SEL))objc_msgSend)(tag, sel);
        return [val isKindOfClass:[NSData class]] ? (NSData *)val : nil;
    } @catch (NSException *ex) {
        (void)ex;
        return nil;
    }
}

- (NFCForgeTagEntry *)entryFromTagObject:(id)tag antenna:(NFCForgeAntenna)antenna {
    NFCForgeTagEntry *e = [[NFCForgeTagEntry alloc] init];
    e.antenna = (antenna == NFCForgeAntennaMagSafe) ? @"magsafe" : @"primary";
    uint32_t tech = 0, type = 0;
    @try {
        if ([tag respondsToSelector:@selector(technology)]) tech = [(id<NFTag>)tag technology];
        if ([tag respondsToSelector:@selector(type)]) type = [(id<NFTag>)tag type];
    } @catch (NSException *ex) {
        (void)ex;
    }
    e.technology = tech;
    e.tagType = type;
    e.techName = [[self class] technologyName:tech type:type];

    // NearField.framework's unified NFTag responds to A/B/F selectors regardless of actual technology
    // and throws NSRangeException inside -[NSSubrangeData initWithData:range:] (e.g. -[NFTag applicationData])
    // on non-matching or unknown-protocol cards. Gate by technology and guard every getter.
    // Prefer tagID (raw RF anti-collision NFCID1/PUPI/IDm) over UID for Type A/B/F; keep differing UID in notes.
    NSData *tagIDData = safeTagData(tag, @selector(tagID));
    NSData *uidData   = safeTagData(tag, @selector(UID));
    NSData *uid = (tech == 1 || tech == 2 || tech == 4)
        ? (tagIDData.length ? tagIDData : uidData)
        : (uidData.length ? uidData : tagIDData);
    e.uidHex = [[self class] hexStringFromData:uid spaced:NO];
    if (tagIDData.length && uidData.length && ![tagIDData isEqualToData:uidData]) {
        e.notes = [NSString stringWithFormat:@"tagID=%@ | UID=%@",
                   [[self class] hexStringFromData:tagIDData spaced:NO],
                   [[self class] hexStringFromData:uidData spaced:NO]];
    }

    if (tech == 1 || tech == 0) {
        NSData *atqa = safeTagData(tag, @selector(atqa));
        NSData *sak  = safeTagData(tag, @selector(sak));
        NSData *ats  = safeTagData(tag, @selector(historicalBytes));
        if (atqa.length) e.atqaHex = [[self class] hexStringFromData:atqa spaced:NO];
        if (sak.length)  e.sakHex  = [[self class] hexStringFromData:sak spaced:NO];
        if (ats.length)  e.atsHex  = [[self class] hexStringFromData:ats spaced:NO];
    }
    if (tech == 2 || tech == 0) {
        NSData *pupi = safeTagData(tag, @selector(pupi));
        NSData *appD = safeTagData(tag, @selector(applicationData));
        if (pupi.length) e.pupiHex    = [[self class] hexStringFromData:pupi spaced:NO];
        if (appD.length) e.appDataHex = [[self class] hexStringFromData:appD spaced:NO];
    }
    if (tech == 4 || tech == 0) {
        NSData *idm = safeTagData(tag, @selector(IDm));
        NSData *pmm = safeTagData(tag, @selector(PMm));
        NSData *sys = safeTagData(tag, @selector(SystemCode));
        if (idm.length) e.idmHex        = [[self class] hexStringFromData:idm spaced:NO];
        if (pmm.length) e.pmmHex        = [[self class] hexStringFromData:pmm spaced:NO];
        if (sys.length) e.systemCodeHex = [[self class] hexStringFromData:sys spaced:NO];
    }

    if (e.uidHex.length > 0) {
        e.name = [NSString stringWithFormat:@"%@ [%@]", e.techName, [e.uidHex substringToIndex:MIN(e.uidHex.length, 8)]];
    } else if (e.idmHex.length > 0) {
        e.name = [NSString stringWithFormat:@"FeliCa [%@]", [e.idmHex substringToIndex:MIN(e.idmHex.length, 8)]];
    } else if (e.pupiHex.length > 0) {
        e.name = [NSString stringWithFormat:@"ISO14443-B [%@]", [e.pupiHex substringToIndex:MIN(e.pupiHex.length, 8)]];
    } else {
        e.name = e.techName.length ? e.techName : @"未知协议卡片";
    }
    return e;
}

#pragma mark - 1. Extension XPC RPC & Telemetry

- (void)callExtensionAction:(NSString *)action
                     target:(NSString *)target
                     params:(nullable NSDictionary *)params
                 completion:(void (^)(NSDictionary *response))completion {
    NSXPCConnection *conn = [[NSXPCConnection alloc] initWithMachServiceName:kNFCForgeMachServicePrimary
                                                                     options:NSXPCConnectionPrivileged];
    NSXPCInterface *iface = [NSXPCInterface interfaceWithProtocol:@protocol(NFCForgeDaemonExtension)];
    NSSet *allowed = [NSSet setWithObjects:[NSDictionary class], [NSArray class], [NSString class],
                      [NSNumber class], [NSData class], [NSNull class], nil];
    [iface setClasses:allowed forSelector:@selector(nfcforge_handleRequest:reply:) argumentIndex:0 ofReply:NO];
    [iface setClasses:allowed forSelector:@selector(nfcforge_handleRequest:reply:) argumentIndex:0 ofReply:YES];
    conn.remoteObjectInterface = iface;

    __block BOOL finished = NO;
    void (^finishOnce)(NSDictionary *) = ^(NSDictionary *resp) {
        if (finished) return;
        finished = YES;
        [conn invalidate];
        if (completion) completion(resp);
    };

    conn.invalidationHandler = ^{
        finishOnce(@{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"XPC connection invalidated (is NFCForgeNFCD.dylib loaded in nfcd?)"});
    };
    conn.interruptionHandler = ^{
        finishOnce(@{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"XPC connection interrupted"});
    };
    [conn resume];

    id<NFCForgeDaemonExtension> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError *err) {
        finishOnce(@{kNFCForgeRespOK: @NO, kNFCForgeRespError: err.localizedDescription ?: @"XPC remote error"});
    }];

    NSMutableDictionary *req = [NSMutableDictionary dictionary];
    req[kNFCForgeReqAction] = action ?: @"";
    req[kNFCForgeReqTarget] = target ?: @"primary";
    if (params) req[kNFCForgeReqParams] = params;

    [proxy nfcforge_handleRequest:req reply:^(NSDictionary *response) {
        finishOnce(response ?: @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Empty reply"});
    }];
}

- (NSDictionary *)callExtensionActionSync:(NSString *)action
                                   target:(NSString *)target
                                   params:(nullable NSDictionary *)params
                                  timeout:(NSTimeInterval)timeout {
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSDictionary *result = @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"RPC timeout"};
    [self callExtensionAction:action target:target params:params completion:^(NSDictionary *response) {
        result = response;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
    return result;
}

- (NSDictionary *)collectHardwareTelemetry:(BOOL)includeMagSafe {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];

    // Primary controller via NearField.framework
    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    NSMutableDictionary *prim = [NSMutableDictionary dictionary];
    NSError *err = nil;
    NFHardwareControllerInfo *ci = [hw controllerInfoWithError:&err];
    if (ci) prim[@"controllerInfo"] = [ci asDictionary];
    else if (err) prim[@"controllerInfoError"] = err.localizedDescription;

    err = nil;
    NSData *die = [hw getDieIDWithError:&err];
    if (die) prim[@"dieID"] = [[self class] hexStringFromData:die spaced:NO];

    double temp = 0.0;
    NSError *terr = [hw getTemperature:&temp];
    if (!terr) prim[@"temperatureC"] = @(temp);

    long long radioState = -1;
    if (![hw getRadioEnabledState:&radioState]) {
        prim[@"radioState"] = @(radioState);
    }
    prim[@"backgroundTagReadingAvailable"] = @([hw isBackgroundTagReadingAvailable]);

    err = nil;
    NSDictionary *pwr = [hw getPowerCounters:&err];
    if (pwr) prim[@"powerCounters"] = pwr;

    err = nil;
    NSDictionary *flash = [hw getFlashWriteCounters:&err];
    if (flash) prim[@"flashWriteCounters"] = flash;

    err = nil;
    NSDictionary *st = [hw stateInfo:&err];
    if (st) prim[@"stateInfo"] = st;
    out[@"primary"] = prim;

    // Secondary MagSafe controller via NearFieldAccessory.framework
    if (includeMagSafe) {
        NSMutableDictionary *ms = [NSMutableDictionary dictionary];
        NFAccessoryHardwareManager *ac = [NFAccessoryHardwareManager sharedHardwareManager];
        if (ac) {
            [ac connect];
            NSDictionary *acInfo = [ac getInfo];
            if (acInfo) ms[@"info"] = acInfo;
            err = nil;
            NSData *acDie = [ac getDieId:&err];
            if (acDie) ms[@"dieID"] = [[self class] hexStringFromData:acDie spaced:NO];
            err = nil;
            NSDictionary *acPwr = [ac getPowerCounters:&err];
            if (acPwr) ms[@"powerCounters"] = acPwr;
        } else {
            ms[@"error"] = @"NFAccessoryHardwareManager unavailable";
        }
        out[@"magsafe"] = ms;
    }

    // NFCForgeNFCD Tweak status
    out[@"extension"] = [self callExtensionActionSync:kNFCForgeActStatus target:@"primary" params:nil timeout:2.0];
    return [[self class] sanitizeForJSON:out];
}

#pragma mark - 2. Reader / Dump / Transceive

- (void)startReadingWithOptions:(NFCForgeReadOptions *)options
                          onTag:(void (^)(NFCForgeTagEntry *, id, id))onTag
                        onError:(void (^)(NSError *))onError {
    [self stopReading];
    self.currentReadOptions = options ?: [[NFCForgeReadOptions alloc] init];
    self.onTagCallback = onTag;
    self.onReadErrorCallback = onError;

    // If user enabled extended polling (MiFareStd/Jewel/Kovio/3B/NFCIP) or frameRF, arm nfcd extension first
    if (self.currentReadOptions.enableExtendedPolling || self.currentReadOptions.enableFrameRF) {
        uint32_t mask = 0;
        if (self.currentReadOptions.technologyMask & 1) mask |= NFDriverPollTech_TypeA;
        if (self.currentReadOptions.technologyMask & 2) mask |= NFDriverPollTech_TypeB;
        if (self.currentReadOptions.technologyMask & 4) mask |= NFDriverPollTech_FeliCa;
        if (self.currentReadOptions.technologyMask & 16) mask |= NFDriverPollTech_ISO15693;
        if (self.currentReadOptions.enableFrameRF) mask |= NFDriverPollTech_FrameRF;
        uint16_t discMask = self.currentReadOptions.enableExtendedPolling ? NFDRIVER_DISCOVERY_ALL_EXTENDED : NFDRIVER_DISCOVERY_ALL_STANDARD;
        [self callExtensionActionSync:kNFCForgeActSetExtendedPolling
                               target:(self.currentReadOptions.antenna == NFCForgeAntennaMagSafe ? @"magsafe" : @"primary")
                               params:@{@"pollingMask": @(mask), @"discoveryMask": @(discMask)}
                              timeout:2.0];
    }

    if (self.currentReadOptions.antenna == NFCForgeAntennaMagSafe) {
        NFAccessoryHardwareManager *ac = [NFAccessoryHardwareManager sharedHardwareManager];
        [ac connect];
        __weak typeof(self) weakSelf = self;
        [ac startReaderSession:^(NFAccessoryReaderSession * _Nullable session, NSError * _Nullable error) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error || !session) {
                if (strongSelf.onReadErrorCallback) {
                    strongSelf.onReadErrorCallback(error ?: [NSError errorWithDomain:@"NFCForge" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start MagSafe reader session"}]);
                }
                return;
            }
            strongSelf.activeMagSafeReader = session;
            session.delegate = strongSelf;
            NSError *pollErr = nil;
            BOOL ok = [session startPollingForTechnology:strongSelf.currentReadOptions.technologyMask error:&pollErr];
            if (!ok && strongSelf.onReadErrorCallback) {
                strongSelf.onReadErrorCallback(pollErr ?: [NSError errorWithDomain:@"NFCForge" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"MagSafe startPolling failed"}]);
            }
        }];
        return;
    }

    // Primary Top Antenna
    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    __weak typeof(self) weakSelf = self;
    [hw startReaderSession:^(NFReaderSession * _Nullable session, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error || !session) {
            if (strongSelf.onReadErrorCallback) {
                strongSelf.onReadErrorCallback(error ?: [NSError errorWithDomain:@"NFCForge" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start primary reader session"}]);
            }
            return;
        }
        strongSelf.activePrimaryReader = session;
        session.delegate = strongSelf;
        if (strongSelf.currentReadOptions.skipMifareClassify) {
            [session skipMifareClassification];
        }
        NSError *pollErr = nil;
        BOOL ok = NO;
        Class pollCfgCls = NSClassFromString(@"NFReaderSessionPollConfig");
        if (pollCfgCls && [session respondsToSelector:@selector(startPollingWithConfig:error:)]) {
            NFReaderSessionPollConfig *cfg = [pollCfgCls pollConfigWithTechnology:strongSelf.currentReadOptions.technologyMask];
            cfg.lpcd = strongSelf.currentReadOptions.lpcd;
            cfg.skipMifareClassify = strongSelf.currentReadOptions.skipMifareClassify;
            if (strongSelf.currentReadOptions.customECP) {
                cfg.ecp = strongSelf.currentReadOptions.customECP;
            }
            ok = [session startPollingWithConfig:cfg error:&pollErr];
        }
        if (!ok) {
            ok = [session startPollingForTechnology:strongSelf.currentReadOptions.technologyMask error:&pollErr];
        }
        if (!ok && strongSelf.onReadErrorCallback) {
            strongSelf.onReadErrorCallback(pollErr ?: [NSError errorWithDomain:@"NFCForge" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"Primary startPolling failed"}]);
        }
    }];
}

- (void)stopReading {
    if (self.activePrimaryReader) {
        [self.activePrimaryReader stopPollingWithError:nil];
        [self.activePrimaryReader endSession];
        self.activePrimaryReader = nil;
    }
    if (self.activeMagSafeReader) {
        [self.activeMagSafeReader stopPolling:nil];
        [self.activeMagSafeReader endSessionWithCompletion:nil];
        self.activeMagSafeReader = nil;
    }
    if (self.currentReadOptions.enableExtendedPolling || self.currentReadOptions.enableFrameRF) {
        [self callExtensionActionSync:kNFCForgeActClearExtendedPoll target:@"primary" params:nil timeout:1.5];
    }
    self.onTagCallback = nil;
    self.onReadErrorCallback = nil;
}

- (void)_enrichTagEntry:(NFCForgeTagEntry *)entry tag:(id)tag session:(id)session isMagSafe:(BOOL)isMagSafe {
    NSError *err = nil;
    BOOL connected = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:tag error:&err]
                               : [(NFReaderSession *)session connectTag:tag error:&err];
    if (!connected) return;

    // 1. NDEF read
    if (self.currentReadOptions.readNDEF) {
        NSData *ndefRaw = nil;
        if (isMagSafe) {
            ndefRaw = [(NFAccessoryReaderSession *)session readNDEF:&err];
        } else {
            NFNdefMessage *msg = [(NFReaderSession *)session ndefReadWithError:&err];
            ndefRaw = [msg asData];
        }
        if (ndefRaw.length > 0) {
            entry.ndefRawHex = [[self class] hexStringFromData:ndefRaw spaced:NO];
            nfc_ndef_record_view_t recs[16];
            int count = nfc_ndef_parse((const uint8_t *)ndefRaw.bytes, ndefRaw.length, recs, 16);
            if (count > 0) {
                NSMutableArray *lines = [NSMutableArray array];
                for (int i = 0; i < count; i++) {
                    char desc[512];
                    nfc_ndef_describe_record(&recs[i], desc, sizeof(desc));
                    [lines addObject:[NSString stringWithUTF8String:desc]];
                }
                entry.ndefSummary = [lines componentsJoinedByString:@"\n"];
            }
        }
    }

    // 2. Optional page/block memory dump (Ultralight/NTAG or ISO15693)
    if (self.currentReadOptions.dumpMemory) {
        NSMutableDictionary<NSString *, NSString *> *blocks = [NSMutableDictionary dictionary];
        if (entry.technology == 1 && entry.tagType == 1) {
            // MIFARE Ultralight / NTAG: READ command 0x30 <page> returns 16 bytes (4 pages)
            for (int page = 0; page < 45; page += 4) {
                uint8_t cmd[2] = { 0x30, (uint8_t)page };
                NSData *rsp = isMagSafe ? [(NFAccessoryReaderSession *)session transceive:[NSData dataWithBytes:cmd length:2] error:nil]
                                        : [(NFReaderSession *)session transceive:[NSData dataWithBytes:cmd length:2] error:nil];
                if (!rsp || rsp.length < 4) break;
                for (int k = 0; k < 4 && (size_t)(k * 4 + 4) <= rsp.length; k++) {
                    NSData *pg = [rsp subdataWithRange:NSMakeRange((NSUInteger)(k * 4), 4)];
                    blocks[[NSString stringWithFormat:@"page_%02d", page + k]] = [[self class] hexStringFromData:pg spaced:NO];
                }
            }
        } else if (entry.technology == 8 || entry.technology == 16 || entry.tagType == 8) {
            // ISO 15693: Read Single Block (flags=0x02, cmd=0x20, blockNo)
            for (int blk = 0; blk < 64; blk++) {
                uint8_t cmd[3] = { 0x02, 0x20, (uint8_t)blk };
                NSData *rsp = isMagSafe ? [(NFAccessoryReaderSession *)session transceive:[NSData dataWithBytes:cmd length:3] error:nil]
                                        : [(NFReaderSession *)session transceive:[NSData dataWithBytes:cmd length:3] error:nil];
                if (!rsp || rsp.length < 2 || ((const uint8_t *)rsp.bytes)[0] != 0x00) break;
                NSData *blkData = [rsp subdataWithRange:NSMakeRange(1, rsp.length - 1)];
                blocks[[NSString stringWithFormat:@"block_%02d", blk]] = [[self class] hexStringFromData:blkData spaced:NO];
            }
        }
        if (blocks.count > 0) entry.memoryBlocks = blocks;
    }

    // 3. Smart card auto-probe (ePassport EF.CardAccess, China T-Union/PBOC transit, EMV bank card, FeliCa Suica/Octopus, NTAG)
    if (self.currentReadOptions.autoParseSmartCard) {
        NFCForgeRawTransceiveBlock txBlock = ^NSData * _Nullable (NSData *txData, NSError **txErr) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:txData error:txErr]
                             : [(NFReaderSession *)session transceive:txData error:txErr];
        };
        [NFCForgeSmartParser autoProbeAndParseEntry:entry transceive:txBlock];
    }

    if (isMagSafe) {
        [(NFAccessoryReaderSession *)session disconnectTag:nil];
    } else {
        [(NFReaderSession *)session disconnectTagWithError:nil];
    }
}

- (void)readerSession:(id)session didDetectTags:(NSArray *)tags {
    if (tags.count == 0) return;
    BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
    id tag = tags.firstObject;
    NFCForgeTagEntry *entry = [self entryFromTagObject:tag antenna:isMagSafe ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary];
    @try {
        [self _enrichTagEntry:entry tag:tag session:session isMagSafe:isMagSafe];
    } @catch (NSException *ex) {
        entry.notes = [NSString stringWithFormat:@"部分协议解析异常已跳过：%@ (%@)", ex.name, ex.reason ?: @""];
    }

    void (^cb)(NFCForgeTagEntry *, id, id) = self.onTagCallback;
    BOOL cont = self.currentReadOptions.continuous;
    if (!cont) {
        [self stopReading];
    }
    if (cb) cb(entry, tag, session);
}

- (void)readerSessionDidEndUnexpectedly:(id)session {
    void (^errCb)(NSError *) = self.onReadErrorCallback;
    self.activePrimaryReader = nil;
    self.activeMagSafeReader = nil;
    if (errCb) {
        errCb([NSError errorWithDomain:@"NFCForge" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"Reader session ended unexpectedly"}]);
    }
}

- (void)transceiveCommands:(NSArray<NSData *> *)commands
                   options:(NFCForgeReadOptions *)options
                completion:(void (^)(NFCForgeTagEntry * _Nullable, NSArray<NSDictionary *> * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = options ?: [[NFCForgeReadOptions alloc] init];
    opts.continuous = NO;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;
    opts.dumpMemory = NO;

    __weak typeof(self) weakSelf = self;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        // Re-open or run synchronously inside a dedicated session? Notice startReading stopped session on !continuous,
        // so for interactive transceive we instead keep session open by running directly in a one-shot flow below.
        (void)weakSelf; (void)entry; (void)rawTag; (void)session;
    } onError:^(NSError *error) {
        if (completion) completion(nil, nil, error);
    }];

    // Override callback with continuous=YES so session stays alive while we exchange all commands, then stop cleanly.
    self.currentReadOptions.continuous = YES;
    self.onTagCallback = ^(NFCForgeTagEntry *entry, id rawTag, id session) {
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        NSError *connErr = nil;
        BOOL ok = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                            : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!ok) {
            [weakSelf stopReading];
            if (completion) completion(entry, nil, connErr);
            return;
        }
        NSMutableArray<NSDictionary *> *exchanges = [NSMutableArray array];
        for (NSData *cmd in commands) {
            NSError *txErr = nil;
            NSData *rsp = isMagSafe ? [(NFAccessoryReaderSession *)session transceive:cmd error:&txErr]
                                    : [(NFReaderSession *)session transceive:cmd error:&txErr];
            NSMutableDictionary *row = [NSMutableDictionary dictionary];
            row[@"tx"] = [NFCForgeClient hexStringFromData:cmd spaced:YES];
            if (rsp) {
                row[@"rx"] = [NFCForgeClient hexStringFromData:rsp spaced:YES];
                if (rsp.length >= 2) {
                    const uint8_t *b = (const uint8_t *)rsp.bytes;
                    uint16_t sw = ((uint16_t)b[rsp.length - 2] << 8) | b[rsp.length - 1];
                    row[@"sw"] = [NSString stringWithFormat:@"%04X", sw];
                    row[@"swDesc"] = [NSString stringWithUTF8String:nfc_iso7816_sw_string(sw)];
                }
            } else {
                row[@"error"] = txErr.localizedDescription ?: @"Transceive failed";
            }
            [exchanges addObject:row];
        }
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(entry, exchanges, nil);
    };
}

- (void)dumpMifareClassicWithKeys:(NSArray<NSData *> *)customKeys
                         progress:(nullable void (^)(NSString *))progress
                       completion:(void (^)(NFCForgeTagEntry * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = NFCForgeAntennaPrimary;
    opts.technologyMask = 1; // Type A only
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;
    opts.enableExtendedPolling = YES; // Unlocks MiFareStd bit in NFDriverTagDiscoveryNtf!
    opts.skipMifareClassify = NO;

    // Build combined key list (explicit custom + persistent Vault dictionary + built-in defaults)
    NSMutableArray<NSData *> *allKeys = [NSMutableArray array];
    if (customKeys) [allKeys addObjectsFromArray:customKeys];
    NSArray<NSData *> *vaultKeys = [[NFCForgeVault sharedVault] customMifareKeys];
    if (vaultKeys.count) [allKeys addObjectsFromArray:vaultKeys];
    for (size_t i = 0; i < nfc_mifare_default_key_count(); i++) {
        [allKeys addObject:[NSData dataWithBytes:nfc_mifare_default_key_at(i) length:6]];
    }

    __weak typeof(self) weakSelf = self;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        NFReaderSession *rs = (NFReaderSession *)session;
        NSError *err = nil;
        if (![rs connectTag:rawTag error:&err]) {
            [weakSelf stopReading];
            if (completion) completion(entry, err);
            return;
        }
        if (progress) progress([NSString stringWithFormat:@"Connected UID=%@ SAK=%@ Type=%u", entry.uidHex, entry.sakHex ?: @"?", entry.tagType]);
        NSData *uidData = [NFCForgeClient dataFromHexString:entry.uidHex];
        if (uidData.length < 4) {
            [rs disconnectTagWithError:nil];
            [weakSelf stopReading];
            if (completion) completion(entry, [NSError errorWithDomain:@"NFCForge" code:-10 userInfo:@{NSLocalizedDescriptionKey: @"Invalid UID for MIFARE Classic auth"}]);
            return;
        }
        // Standard 1K = 16 sectors x 4 blocks = 64 blocks (4K = 40 sectors if SAK == 0x18)
        int sectors = ([entry.sakHex isEqualToString:@"18"]) ? 40 : 16;
        NSMutableDictionary<NSString *, NSString *> *blocks = [NSMutableDictionary dictionary];
        const uint8_t *uidBytes = (const uint8_t *)uidData.bytes;
        // Use last 4 bytes of UID for 7-byte UID cascade
        const uint8_t *uid4 = uidBytes + (uidData.length - 4);

        for (int sec = 0; sec < sectors; sec++) {
            int firstBlock = (sec < 32) ? (sec * 4) : (128 + (sec - 32) * 16);
            int blocksInSec = (sec < 32) ? 4 : 16;
            BOOL authed = NO;
            for (int keyType = 0; keyType < 2 && !authed; keyType++) {
                uint8_t authCmdByte = (keyType == 0) ? 0x60 : 0x61; // Auth Key A / Key B
                for (NSData *key in allKeys) {
                    if (key.length != 6) continue;
                    // NXP phLibNfc MIFARE Raw Auth frame: [60/61, block, uid[0..3], key[0..5]]
                    uint8_t frame[12];
                    frame[0] = authCmdByte;
                    frame[1] = (uint8_t)firstBlock;
                    memcpy(frame + 2, uid4, 4);
                    memcpy(frame + 6, key.bytes, 6);
                    NSError *authErr = nil;
                    NSData *authRsp = [rs transceive:[NSData dataWithBytes:frame length:12] error:&authErr];
                    if (authRsp && !authErr) {
                        authed = YES;
                        if (progress) {
                            progress([NSString stringWithFormat:@"Sector %02d AUTH %s OK (key=%@)",
                                      sec, keyType == 0 ? "A" : "B", [NFCForgeClient hexStringFromData:key spaced:NO]]);
                        }
                        break;
                    }
                    // Re-connect after failed auth (MIFARE Classic drops to HALT on NACK)
                    [rs disconnectTagWithError:nil];
                    [rs connectTag:rawTag error:nil];
                }
            }
            if (!authed) {
                if (progress) progress([NSString stringWithFormat:@"Sector %02d: auth failed with key dictionary", sec]);
                continue;
            }
            for (int b = 0; b < blocksInSec; b++) {
                uint8_t readCmd[2] = { 0x30, (uint8_t)(firstBlock + b) };
                NSData *blkData = [rs transceive:[NSData dataWithBytes:readCmd length:2] error:nil];
                if (blkData.length >= 16) {
                    NSData *d16 = [blkData subdataWithRange:NSMakeRange(0, 16)];
                    blocks[[NSString stringWithFormat:@"s%02d_b%03d", sec, firstBlock + b]] = [NFCForgeClient hexStringFromData:d16 spaced:NO];
                }
            }
        }
        entry.memoryBlocks = blocks;
        [rs disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(entry, nil);
    } onError:^(NSError *error) {
        if (completion) completion(nil, error);
    }];
}

- (void)readPassportWithDocNumber:(NSString *)docNumber
                              dob:(NSString *)dobYYMMDD
                           expiry:(NSString *)expYYMMDD
                          antenna:(NFCForgeAntenna)antenna
                         progress:(nullable void (^)(NSString *))progress
                       completion:(void (^)(NFCForgeTagEntry * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = antenna;
    opts.technologyMask = 0x03; // ISO 14443-A | ISO 14443-B
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;
    opts.dumpMemory = NO;

    __weak typeof(self) weakSelf = self;
    __block BOOL handled = NO;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        if (handled) return;
        handled = YES;
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        NSError *connErr = nil;
        BOOL ok = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                            : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!ok) {
            [weakSelf stopReading];
            if (completion) completion(nil, connErr ?: [NSError errorWithDomain:@"NFCForgePassport" code:-10 userInfo:@{NSLocalizedDescriptionKey: @"连接电子护照芯片失败"}]);
            return;
        }
        NFCForgeRawTransceiveBlock txBlock = ^NSData * _Nullable (NSData *txData, NSError **txErr) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:txData error:txErr]
                             : [(NFReaderSession *)session transceive:txData error:txErr];
        };
        NSError *passErr = nil;
        BOOL parsed = [NFCForgeSmartParser readPassportEntry:entry
                                                   docNumber:docNumber
                                                         dob:dobYYMMDD
                                                      expiry:expYYMMDD
                                                  transceive:txBlock
                                                    progress:progress
                                                       error:&passErr];
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(parsed ? entry : nil, parsed ? nil : passErr);
    } onError:^(NSError *error) {
        if (handled) return;
        handled = YES;
        if (completion) completion(nil, error);
    }];
}

- (void)readChinaIDWithAntenna:(NFCForgeAntenna)antenna
                       frameRF:(BOOL)useFrameRF
                      progress:(nullable void (^)(NSString *))progress
                    completion:(void (^)(NFCForgeTagEntry * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = antenna;
    opts.technologyMask = 0x02; // ISO 14443-B (Type B / Type 3B)
    opts.enableExtendedPolling = YES; // Arms NFDriverDiscovery_Type3B via NFCForgeNFCD
    opts.enableFrameRF = useFrameRF;
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;
    opts.dumpMemory = NO;

    __weak typeof(self) weakSelf = self;
    __block BOOL handled = NO;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        if (handled) return;
        handled = YES;
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        if (progress) progress(@"已发现 ISO 14443-B 芯片，正在建立连接…");
        NSError *connErr = nil;
        BOOL ok = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                            : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!ok) {
            [weakSelf stopReading];
            if (completion) completion(nil, connErr ?: [NSError errorWithDomain:@"NFCForgeCNID" code:-10 userInfo:@{NSLocalizedDescriptionKey: @"连接二代身份证芯片失败"}]);
            return;
        }
        NFCForgeRawTransceiveBlock txBlock = ^NSData * _Nullable (NSData *txData, NSError **txErr) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:txData error:txErr]
                             : [(NFReaderSession *)session transceive:txData error:txErr];
        };
        NSError *idErr = nil;
        BOOL parsed = [NFCForgeSmartParser readChinaIDEntry:entry
                                                 transceive:txBlock
                                                   progress:progress
                                                      error:&idErr];
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(parsed ? entry : nil, parsed ? nil : idErr);
    } onError:^(NSError *error) {
        if (handled) return;
        handled = YES;
        if (completion) completion(nil, error);
    }];
}

#pragma mark - 3. NDEF Write / Format / Lock

- (void)writeNDEFData:(NSData *)rawNdef
          formatFirst:(BOOL)formatFirst
             lockCard:(BOOL)lockCard
           completion:(void (^)(BOOL, NFCForgeTagEntry * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;

    __weak typeof(self) weakSelf = self;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        NFReaderSession *rs = (NFReaderSession *)session;
        NSError *err = nil;
        if (![rs connectTag:rawTag error:&err]) {
            [weakSelf stopReading];
            if (completion) completion(NO, entry, err);
            return;
        }
        if (formatFirst) {
            [rs formatNdefWithKey:nil error:&err];
            err = nil;
        }
        NFNdefMessage *msg = [[NFNdefMessage alloc] initWithBytes:rawNdef.bytes length:(unsigned int)rawNdef.length];
        BOOL ok = msg ? [rs ndefWrite:msg error:&err] : NO;
        if (!msg && !err) {
            err = [NSError errorWithDomain:@"NFCForge" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"Invalid NDEF bytes"}];
        }
        if (ok && lockCard) {
            // Note: NFReaderSessionInternalInterface writeProtectNDEFTagWithCompletion: is handled via XPC;
            // we invoke it safely via respondsToSelector if exposed on client class.
            if ([rs respondsToSelector:NSSelectorFromString(@"writeProtectNDEFTagWithError:")]) {
                // Optional lock if supported
            }
        }
        [rs disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(ok, entry, err);
    } onError:^(NSError *error) {
        if (completion) completion(NO, nil, error);
    }];
}

static NFCForgeCloneMode resolveCloneMode(NFCForgeTagEntry *src, NFCForgeCloneMode requested) {
    if (requested != NFCForgeCloneModeAuto) return requested;
    if (src.technology == 8 || src.technology == 16) return NFCForgeCloneModeISO15693;
    for (NSString *k in src.memoryBlocks) {
        if ([k hasPrefix:@"s"] && [k containsString:@"_b"]) return NFCForgeCloneModeMifareCUID;
        if ([k hasPrefix:@"page"]) return NFCForgeCloneModeNTAGPages;
        if ([k hasPrefix:@"block"]) return NFCForgeCloneModeISO15693;
    }
    if (src.tagType == 2 || [src.sakHex isEqualToString:@"08"] || [src.sakHex isEqualToString:@"18"]) {
        return NFCForgeCloneModeMifareCUID;
    }
    if (src.tagType == 1 || src.tagType == 14 || src.uidHex.length == 14) {
        return NFCForgeCloneModeNTAGPages;
    }
    return NFCForgeCloneModeMifareCUID;
}

- (void)cloneTagEntry:(NFCForgeTagEntry *)sourceEntry
              options:(NFCForgeCloneOptions *)options
             progress:(nullable void (^)(NSString *))progress
           completion:(void (^)(BOOL, NSString *, NSError * _Nullable))completion {
    if (!sourceEntry) {
        if (completion) completion(NO, @"", [NSError errorWithDomain:@"NFCForgeClone" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"未指定源卡片"}]);
        return;
    }
    NFCForgeCloneOptions *opts = options ?: [[NFCForgeCloneOptions alloc] init];
    NFCForgeCloneMode mode = resolveCloneMode(sourceEntry, opts.mode);

    NFCForgeReadOptions *readOpts = [[NFCForgeReadOptions alloc] init];
    readOpts.antenna = opts.antenna;
    readOpts.continuous = YES;
    readOpts.readNDEF = NO;
    readOpts.autoParseSmartCard = NO;
    readOpts.dumpMemory = NO;
    if (mode == NFCForgeCloneModeMifareCUID) {
        readOpts.technologyMask = 0x01;
        readOpts.enableExtendedPolling = YES; // Unlock MiFareStd for CUID/FUID Gen2
    } else if (mode == NFCForgeCloneModeNTAGPages) {
        readOpts.technologyMask = 0x01;
    } else {
        readOpts.technologyMask = 0x10; // ISO 15693
    }

    __weak typeof(self) weakSelf = self;
    __block BOOL handled = NO;
    [self startReadingWithOptions:readOpts onTag:^(NFCForgeTagEntry *targetEntry, id rawTag, id session) {
        if (handled) return;
        handled = YES;
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        NSError *connErr = nil;
        BOOL connected = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                                   : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!connected) {
            [weakSelf stopReading];
            if (completion) completion(NO, @"", connErr ?: [NSError errorWithDomain:@"NFCForgeClone" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"连接目标白卡失败"}]);
            return;
        }
        NSData * (^txFn)(NSData *, NSError **) = ^NSData *(NSData *d, NSError **e) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:d error:e]
                             : [(NFReaderSession *)session transceive:d error:e];
        };
        void (^reconnectFn)(void) = ^{
            if (isMagSafe) {
                [(NFAccessoryReaderSession *)session disconnectTag:nil];
                [(NFAccessoryReaderSession *)session connectTag:rawTag error:nil];
            } else {
                [(NFReaderSession *)session disconnectTagWithError:nil];
                [(NFReaderSession *)session connectTag:rawTag error:nil];
            }
        };

        if (progress) {
            progress([NSString stringWithFormat:@"已连接目标白卡：UID=%@ SAK=%@ Type=%u",
                      targetEntry.uidHex.length ? targetEntry.uidHex : @"-",
                      targetEntry.sakHex ?: @"-", targetEntry.tagType]);
        }

        // ---- MODE 1: MIFARE Classic -> CUID / Gen2 / FUID ----
        if (mode == NFCForgeCloneModeMifareCUID) {
            NSData *targetUID = [NFCForgeClient dataFromHexString:targetEntry.uidHex];
            if (targetUID.length < 4) {
                reconnectFn();
                [weakSelf stopReading];
                if (completion) completion(NO, @"", [NSError errorWithDomain:@"NFCForgeClone" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"目标卡不是有效的 MIFARE Classic / CUID 白卡"}]);
                return;
            }
            const uint8_t *tUid4 = (const uint8_t *)targetUID.bytes + (targetUID.length - 4);

            // Build target blank auth key list (custom + Vault dictionary + factory FFFFFFFFFFFF + built-in defaults)
            NSMutableArray<NSData *> *blankKeys = [NSMutableArray array];
            if (opts.targetBlankKeys) [blankKeys addObjectsFromArray:opts.targetBlankKeys];
            NSArray<NSData *> *vaultKeys = [[NFCForgeVault sharedVault] customMifareKeys];
            if (vaultKeys.count) [blankKeys addObjectsFromArray:vaultKeys];
            for (size_t i = 0; i < nfc_mifare_default_key_count(); i++) {
                [blankKeys addObject:[NSData dataWithBytes:nfc_mifare_default_key_at(i) length:6]];
            }

            BOOL (^authSector)(int, int) = ^BOOL(int sec, int firstBlk) {
                for (int kt = 0; kt < 2; kt++) {
                    uint8_t cmdByte = (kt == 0) ? 0x60 : 0x61;
                    for (NSData *key in blankKeys) {
                        if (key.length != 6) continue;
                        uint8_t fr[12];
                        fr[0] = cmdByte;
                        fr[1] = (uint8_t)firstBlk;
                        memcpy(fr + 2, tUid4, 4);
                        memcpy(fr + 6, key.bytes, 6);
                        NSError *ae = nil;
                        NSData *ar = txFn([NSData dataWithBytes:fr length:12], &ae);
                        if (ar && !ae) return YES;
                        reconnectFn();
                    }
                }
                return NO;
            };

            BOOL (^writeBlock16)(uint8_t, const uint8_t *) = ^BOOL(uint8_t blkNo, const uint8_t *d16) {
                uint8_t fr[18];
                fr[0] = 0xA0; // MIFARE Classic WRITE
                fr[1] = blkNo;
                memcpy(fr + 2, d16, 16);
                NSError *we = nil;
                NSData *wr = txFn([NSData dataWithBytes:fr length:18], &we);
                return (wr != nil && !we);
            };

            int dataWritten = 0, dataFailed = 0, trailersWritten = 0, trailersSkipped = 0;

            // Step A: Write data blocks (and optional validated trailers) for Sectors 1..N and Sector 0 blocks 1..2 BEFORE Block 0
            if (opts.writeDataBlocks && sourceEntry.memoryBlocks.count > 0) {
                int sectors = ([sourceEntry.sakHex isEqualToString:@"18"]) ? 40 : 16;
                for (int sec = sectors - 1; sec >= 0; sec--) {
                    int firstBlk = (sec < 32) ? (sec * 4) : (128 + (sec - 32) * 16);
                    int count = (sec < 32) ? 4 : 16;
                    BOOL hasAny = NO;
                    for (int b = 0; b < count; b++) {
                        int absBlk = firstBlk + b;
                        if (absBlk == 0) continue;
                        if (sourceEntry.memoryBlocks[[NSString stringWithFormat:@"s%02d_b%03d", sec, absBlk]]) { hasAny = YES; break; }
                    }
                    if (!hasAny) continue;
                    if (!authSector(sec, firstBlk)) {
                        if (progress) progress([NSString stringWithFormat:@"扇区 %02d：目标白卡认证失败，已跳过", sec]);
                        dataFailed++;
                        continue;
                    }
                    for (int b = 0; b < count; b++) {
                        int absBlk = firstBlk + b;
                        if (absBlk == 0) continue; // Block 0 is written last!
                        NSString *hex = sourceEntry.memoryBlocks[[NSString stringWithFormat:@"s%02d_b%03d", sec, absBlk]];
                        if (!hex.length) continue;
                        NSData *bd = [NFCForgeClient dataFromHexString:hex];
                        if (bd.length != 16) continue;
                        BOOL isTrailer = (b == count - 1);
                        if (isTrailer) {
                            if (!opts.writeSectorTrailers) { trailersSkipped++; continue; }
                            if (!nfc_mifare_validate_access_bits((const uint8_t *)bd.bytes, NULL, NULL, NULL)) {
                                if (progress) progress([NSString stringWithFormat:@"扇区 %02d 控制块 Access Bits 非法，为防锁死已拒绝写入！", sec]);
                                trailersSkipped++;
                                continue;
                            }
                            if (writeBlock16((uint8_t)absBlk, (const uint8_t *)bd.bytes)) trailersWritten++;
                            else dataFailed++;
                        } else {
                            if (writeBlock16((uint8_t)absBlk, (const uint8_t *)bd.bytes)) dataWritten++;
                            else dataFailed++;
                        }
                    }
                    if (progress) progress([NSString stringWithFormat:@"扇区 %02d 数据写入完成", sec]);
                }
            }

            // Step B: Write verified Block 0 LAST (safe for both CUID and one-time FUID!)
            BOOL b0OK = NO;
            NSString *b0Msg = @"未启用 Block 0 改卡号";
            if (opts.writeBlock0UID) {
                NSData *srcUID = [NFCForgeClient dataFromHexString:sourceEntry.uidHex];
                NSData *srcB0  = sourceEntry.memoryBlocks[@"s00_b000"] ? [NFCForgeClient dataFromHexString:sourceEntry.memoryBlocks[@"s00_b000"]] : nil;
                uint8_t uid4[4] = {0};
                if (srcUID.length >= 4) {
                    memcpy(uid4, srcUID.bytes, 4);
                } else if (srcB0.length == 16) {
                    memcpy(uid4, srcB0.bytes, 4);
                } else {
                    if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
                    else [(NFReaderSession *)session disconnectTagWithError:nil];
                    [weakSelf stopReading];
                    if (completion) completion(NO, @"", [NSError errorWithDomain:@"NFCForgeClone" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"源卡片缺少有效的 4 字节 UID，无法构造 Block 0"}]);
                    return;
                }
                uint8_t sak = 0x08;
                NSData *sakD = sourceEntry.sakHex.length ? [NFCForgeClient dataFromHexString:sourceEntry.sakHex] : nil;
                if (sakD.length >= 1) sak = ((const uint8_t *)sakD.bytes)[0];
                else if (srcB0.length == 16) sak = ((const uint8_t *)srcB0.bytes)[5];

                uint8_t atqa[2] = {0x04, 0x00};
                NSData *atqaD = sourceEntry.atqaHex.length ? [NFCForgeClient dataFromHexString:sourceEntry.atqaHex] : nil;
                if (atqaD.length >= 2) memcpy(atqa, atqaD.bytes, 2);
                else if (srcB0.length == 16) memcpy(atqa, (const uint8_t *)srcB0.bytes + 6, 2);

                uint8_t block0[16] = {0};
                nfc_mifare_build_block0(uid4, sak, atqa, (srcB0.length == 16) ? (const uint8_t *)srcB0.bytes : NULL, block0);
                NSString *b0Hex = [NFCForgeClient hexStringFromData:[NSData dataWithBytes:block0 length:16] spaced:YES];
                if (progress) progress([NSString stringWithFormat:@"正在写入 Block 0（已自动校验 BCC0）：%@", b0Hex]);

                if (authSector(0, 0)) {
                    b0OK = writeBlock16(0, block0);
                    if (b0OK) {
                        uint8_t rd0[2] = { 0x30, 0x00 };
                        NSData *rb = txFn([NSData dataWithBytes:rd0 length:2], nil);
                        if (rb.length >= 16 && memcmp(rb.bytes, block0, 8) == 0) {
                            b0Msg = [NSString stringWithFormat:@"Block 0 写入并回读校验通过 (UID=%02X %02X %02X %02X, BCC=%02X)",
                                     block0[0], block0[1], block0[2], block0[3], block0[4]];
                        } else {
                            b0Msg = @"Block 0 写入指令已返回，请重新读卡确认新卡号是否生效";
                        }
                    } else {
                        b0Msg = @"Block 0 写入被拒绝（目标卡可能不是 CUID/FUID Gen2 可改卡号白卡，而是普通卡或 Gen1A 后门卡）";
                    }
                } else {
                    b0Msg = @"扇区 0 认证失败（目标卡密钥非默认 FFFFFFFFFFFF）";
                }
                if (progress) progress(b0Msg);
            }

            if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
            else [(NFReaderSession *)session disconnectTagWithError:nil];
            [weakSelf stopReading];

            BOOL overallOK = opts.writeBlock0UID ? (b0OK || dataWritten > 0) : (dataWritten > 0 || trailersWritten > 0);
            NSString *sum = [NSString stringWithFormat:
                             @"模式：MIFARE Classic -> CUID / FUID (Gen2)\n"
                             @"Block 0 (UID)：%@\n"
                             @"数据块写入：%d 成功 / %d 失败\n"
                             @"扇区密钥控制块：%d 写入 / %d 跳过\n"
                             @"提示：请拿开白卡再重新「开始读卡」验证复制结果。",
                             b0Msg, dataWritten, dataFailed, trailersWritten, trailersSkipped];
            if (completion) {
                completion(overallOK, sum, overallOK ? nil : [NSError errorWithDomain:@"NFCForgeClone" code:-5 userInfo:@{NSLocalizedDescriptionKey: b0Msg}]);
            }
            return;
        }

        // ---- MODE 2: NTAG / Ultralight Page Cloner ----
        if (mode == NFCForgeCloneModeNTAGPages) {
            int pagesOK = 0, pagesFail = 0;
            BOOL uidPagesOK = NO;
            NSString *uidMsg = @"未启用 UID 页写入（标准 NTAG 卡号出厂只读）";

            if (opts.writeDataBlocks) {
                // Collect sorted pageXX keys (page >= 4)
                NSMutableArray<NSNumber *> *pageNums = [NSMutableArray array];
                for (NSString *k in sourceEntry.memoryBlocks) {
                    if ([k hasPrefix:@"page"]) {
                        int pno = [[k substringFromIndex:4] intValue];
                        if (pno >= 4) [pageNums addObject:@(pno)];
                    }
                }
                [pageNums sortUsingSelector:@selector(compare:)];
                for (NSNumber *num in pageNums) {
                    int pno = num.intValue;
                    NSString *key = [NSString stringWithFormat:@"page%02d", pno];
                    NSData *pd = [NFCForgeClient dataFromHexString:sourceEntry.memoryBlocks[key] ?: @""];
                    if (pd.length != 4) continue;
                    uint8_t cmd[6] = { 0xA2, (uint8_t)pno, 0, 0, 0, 0 };
                    memcpy(cmd + 2, pd.bytes, 4);
                    NSError *we = nil;
                    NSData *wr = txFn([NSData dataWithBytes:cmd length:6], &we);
                    if (wr && !we) {
                        pagesOK++;
                    } else {
                        pagesFail++;
                        if (pno >= 36) break; // Reached target card config/capacity boundary
                    }
                }
                if (progress) progress([NSString stringWithFormat:@"NTAG 用户页写入完成：%d 页成功，%d 页跳过/到达容量上限", pagesOK, pagesFail]);
            }

            if (opts.writeBlock0UID) {
                NSData *srcUID = [NFCForgeClient dataFromHexString:sourceEntry.uidHex];
                if (srcUID.length >= 7) {
                    uint8_t p0[4], p1[4], p2[4];
                    nfc_ntag_build_uid_pages((const uint8_t *)srcUID.bytes, p0, p1, p2);
                    uint8_t c0[6] = {0xA2, 0x00, p0[0], p0[1], p0[2], p0[3]};
                    uint8_t c1[6] = {0xA2, 0x01, p1[0], p1[1], p1[2], p1[3]};
                    uint8_t c2[6] = {0xA2, 0x02, p2[0], p2[1], p2[2], p2[3]};
                    NSError *e0 = nil, *e1 = nil, *e2 = nil;
                    BOOL r0 = (txFn([NSData dataWithBytes:c0 length:6], &e0) != nil && !e0);
                    BOOL r1 = r0 && (txFn([NSData dataWithBytes:c1 length:6], &e1) != nil && !e1);
                    BOOL r2 = r1 && (txFn([NSData dataWithBytes:c2 length:6], &e2) != nil && !e2);
                    uidPagesOK = r2;
                    uidMsg = r2 ? @"魔术 NTAG UID 页 (Page 0~2, BCC0/BCC1) 写入成功"
                                : @"Page 0~2 写入被拒绝（标准 NTAG/Ultralight 芯片 UID 只读，需专用可改号魔术 NTAG 卡）";
                } else {
                    uidMsg = @"源卡片不是 7 字节 UID，跳过 Page 0~2";
                }
                if (progress) progress(uidMsg);
            }

            if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
            else [(NFReaderSession *)session disconnectTagWithError:nil];
            [weakSelf stopReading];

            BOOL ok = (pagesOK > 0 || uidPagesOK);
            NSString *sum = [NSString stringWithFormat:
                             @"模式：NTAG / Ultralight 页面克隆\n"
                             @"用户页写入 (Page 4+)：%d 成功 / %d 跳过\n"
                             @"UID 页 (Page 0~2)：%@",
                             pagesOK, pagesFail, uidMsg];
            if (completion) completion(ok, sum, ok ? nil : [NSError errorWithDomain:@"NFCForgeClone" code:-6 userInfo:@{NSLocalizedDescriptionKey: @"未写入任何 NTAG 页面（请先勾选“读取存储页”扫描源卡）"}]);
            return;
        }

        // ---- MODE 3: ISO 15693 Block Cloner ----
        int blkOK = 0, blkFail = 0;
        NSMutableArray<NSNumber *> *blkNums = [NSMutableArray array];
        for (NSString *k in sourceEntry.memoryBlocks) {
            if ([k hasPrefix:@"block"]) [blkNums addObject:@([[k substringFromIndex:5] intValue])];
        }
        [blkNums sortUsingSelector:@selector(compare:)];
        for (NSNumber *num in blkNums) {
            int bno = num.intValue;
            NSData *bd = [NFCForgeClient dataFromHexString:sourceEntry.memoryBlocks[[NSString stringWithFormat:@"block%02d", bno]] ?: @""];
            if (bd.length != 4) continue;
            uint8_t cmd[7] = { 0x02, 0x21, (uint8_t)bno, 0, 0, 0, 0 };
            memcpy(cmd + 3, bd.bytes, 4);
            NSError *we = nil;
            NSData *wr = txFn([NSData dataWithBytes:cmd length:7], &we);
            if (wr.length >= 1 && !we && ((const uint8_t *)wr.bytes)[0] == 0x00) blkOK++;
            else blkFail++;
        }
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];

        NSString *sum = [NSString stringWithFormat:@"模式：ISO 15693 数据块克隆\n写入成功：%d 块 / 失败：%d 块", blkOK, blkFail];
        if (completion) completion(blkOK > 0, sum, blkOK > 0 ? nil : [NSError errorWithDomain:@"NFCForgeClone" code:-7 userInfo:@{NSLocalizedDescriptionKey: @"ISO 15693 写入失败或源卡无块转储"}]);
    } onError:^(NSError *error) {
        if (handled) return;
        handled = YES;
        if (completion) completion(NO, @"", error);
    }];
}

- (void)enumerateAIDsWithAntenna:(NFCForgeAntenna)antenna
                        progress:(nullable void (^)(NSString *))progress
                      completion:(void (^)(NFCForgeTagEntry * _Nullable, NSArray<NSDictionary<NSString *, NSString *> *> * _Nullable, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = antenna;
    opts.technologyMask = 0x03; // ISO 14443-A | ISO 14443-B
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;
    opts.dumpMemory = NO;

    __weak typeof(self) weakSelf = self;
    __block BOOL handled = NO;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        if (handled) return;
        handled = YES;
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        NSError *connErr = nil;
        BOOL ok = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                            : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!ok) {
            [weakSelf stopReading];
            if (completion) completion(entry, nil, connErr ?: [NSError errorWithDomain:@"NFCForgeAID" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"连接卡片失败"}]);
            return;
        }
        NFCForgeRawTransceiveBlock txBlock = ^NSData * _Nullable (NSData *txData, NSError **txErr) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:txData error:txErr]
                             : [(NFReaderSession *)session transceive:txData error:txErr];
        };
        NSArray *hits = [NFCForgeSmartParser enumerateAIDsWithTransceive:txBlock progress:progress];
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(entry, hits, nil);
    } onError:^(NSError *error) {
        if (handled) return;
        handled = YES;
        if (completion) completion(nil, nil, error);
    }];
}

- (void)ntagPasswordWithPassword:(nullable NSData *)pwd4
                            pack:(nullable NSData *)pack2
                       auth0Page:(uint8_t)auth0Page
                 currentPassword:(nullable NSData *)curPwd4
                      isAuthOnly:(BOOL)isAuthOnly
                         isClear:(BOOL)isClear
                         antenna:(NFCForgeAntenna)antenna
                      completion:(void (^)(BOOL, NSString *, NSError * _Nullable))completion {
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = antenna;
    opts.technologyMask = 0x01; // ISO 14443-A
    opts.continuous = YES;
    opts.readNDEF = NO;
    opts.autoParseSmartCard = NO;

    __weak typeof(self) weakSelf = self;
    __block BOOL handled = NO;
    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        if (handled) return;
        handled = YES;
        BOOL isMagSafe = [session isKindOfClass:[NFAccessoryReaderSession class]];
        NSError *connErr = nil;
        BOOL ok = isMagSafe ? [(NFAccessoryReaderSession *)session connectTag:rawTag error:&connErr]
                            : [(NFReaderSession *)session connectTag:rawTag error:&connErr];
        if (!ok) {
            [weakSelf stopReading];
            if (completion) completion(NO, @"", connErr ?: [NSError errorWithDomain:@"NFCForgeNTAG" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"连接 NTAG 卡片失败"}]);
            return;
        }
        NSData * (^txFn)(NSData *, NSError **) = ^NSData *(NSData *d, NSError **e) {
            return isMagSafe ? [(NFAccessoryReaderSession *)session transceive:d error:e]
                             : [(NFReaderSession *)session transceive:d error:e];
        };

        // 1. Identify NTAG213/215/216 config pages via GET_VERSION (0x60)
        uint8_t gv = 0x60;
        NSData *ver = txFn([NSData dataWithBytes:&gv length:1], nil);
        uint8_t cfg0Page = 0x29; // Default NTAG213
        NSString *model = @"NTAG213 (默认)";
        if (ver.length >= 8) {
            uint8_t sz = ((const uint8_t *)ver.bytes)[6];
            if (sz == 0x11) { cfg0Page = 0x83; model = @"NTAG215"; }
            else if (sz == 0x13) { cfg0Page = 0xE3; model = @"NTAG216"; }
            else if (sz == 0x0F) { cfg0Page = 0x29; model = @"NTAG213"; }
        }
        uint8_t pwdPage  = (uint8_t)(cfg0Page + 2);
        uint8_t packPage = (uint8_t)(cfg0Page + 3);

        // 2. Authenticate with currentPassword (or pwd4 if auth-only)
        NSData *authKey = isAuthOnly ? pwd4 : curPwd4;
        NSString *packHex = nil;
        if (authKey.length == 4) {
            uint8_t authCmd[5] = { 0x1B, 0, 0, 0, 0 };
            memcpy(authCmd + 1, authKey.bytes, 4);
            NSError *ae = nil;
            NSData *ar = txFn([NSData dataWithBytes:authCmd length:5], &ae);
            if (!ar || ar.length < 2 || ae) {
                if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
                else [(NFReaderSession *)session disconnectTagWithError:nil];
                [weakSelf stopReading];
                if (completion) completion(NO, @"", [NSError errorWithDomain:@"NFCForgeNTAG" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"PWD_AUTH (1B) 密码认证失败（密码错误或芯片不支持 NTAG21x 密码）"}]);
                return;
            }
            packHex = [NFCForgeClient hexStringFromData:[ar subdataWithRange:NSMakeRange(0, 2)] spaced:YES];
        }

        if (isAuthOnly) {
            if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
            else [(NFReaderSession *)session disconnectTagWithError:nil];
            [weakSelf stopReading];
            NSString *sum = [NSString stringWithFormat:@"NTAG 密码认证成功！\n芯片型号：%@\n返回 PACK：%@", model, packHex ?: @"-"];
            if (completion) completion(YES, sum, nil);
            return;
        }

        // Read existing CFG0 page so we only modify byte 3 (AUTH0) safely
        uint8_t rdCfg[2] = { 0x30, cfg0Page };
        NSData *cfgData = txFn([NSData dataWithBytes:rdCfg length:2], nil);
        uint8_t cfg0[4] = { 0x04, 0x00, 0x00, 0xFF };
        if (cfgData.length >= 4) memcpy(cfg0, cfgData.bytes, 4);

        BOOL writeOK = NO;
        NSString *sum = @"";
        if (isClear) {
            cfg0[3] = 0xFF; // Disable password protection
            uint8_t wr[6] = { 0xA2, cfg0Page, cfg0[0], cfg0[1], cfg0[2], cfg0[3] };
            NSError *we = nil;
            writeOK = (txFn([NSData dataWithBytes:wr length:6], &we) != nil && !we);
            sum = writeOK ? [NSString stringWithFormat:@"已关闭 %@ 密码保护 (CFG0 Page 0x%02X AUTH0=0xFF)", model, cfg0Page]
                          : @"写入 AUTH0=0xFF 失败（请提供当前密码完成认证后再清除）";
        } else {
            if (pwd4.length != 4) {
                if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
                else [(NFReaderSession *)session disconnectTagWithError:nil];
                [weakSelf stopReading];
                if (completion) completion(NO, @"", [NSError errorWithDomain:@"NFCForgeNTAG" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"新密码必须为 4 字节（8 位十六进制）"}]);
                return;
            }
            uint8_t wrPwd[6] = { 0xA2, pwdPage, 0, 0, 0, 0 };
            memcpy(wrPwd + 2, pwd4.bytes, 4);
            uint8_t wrPack[6] = { 0xA2, packPage, 0x00, 0x00, 0x00, 0x00 };
            if (pack2.length == 2) memcpy(wrPack + 2, pack2.bytes, 2);
            cfg0[3] = auth0Page;
            uint8_t wrCfg[6] = { 0xA2, cfg0Page, cfg0[0], cfg0[1], cfg0[2], cfg0[3] };

            NSError *e1 = nil, *e2 = nil, *e3 = nil;
            BOOL r1 = (txFn([NSData dataWithBytes:wrPwd length:6], &e1) != nil && !e1);
            BOOL r2 = r1 && (txFn([NSData dataWithBytes:wrPack length:6], &e2) != nil && !e2);
            BOOL r3 = r2 && (txFn([NSData dataWithBytes:wrCfg length:6], &e3) != nil && !e3);
            writeOK = r3;
            sum = writeOK ? [NSString stringWithFormat:@"%@ 密码保护设置成功！\nPWD (Page 0x%02X)：%@\nPACK (Page 0x%02X)：%@\nAUTH0 (Page 0x%02X)：起始保护页 %u",
                             model, pwdPage, [NFCForgeClient hexStringFromData:pwd4 spaced:YES],
                             packPage, [NFCForgeClient hexStringFromData:[NSData dataWithBytes:wrPack + 2 length:2] spaced:YES],
                             cfg0Page, auth0Page]
                          : @"设置 NTAG 密码失败（若芯片已有密码，请先填写当前密码）";
        }
        if (isMagSafe) [(NFAccessoryReaderSession *)session disconnectTag:nil];
        else [(NFReaderSession *)session disconnectTagWithError:nil];
        [weakSelf stopReading];
        if (completion) completion(writeOK, sum, writeOK ? nil : [NSError errorWithDomain:@"NFCForgeNTAG" code:-4 userInfo:@{NSLocalizedDescriptionKey: sum}]);
    } onError:^(NSError *error) {
        if (handled) return;
        handled = YES;
        if (completion) completion(NO, @"", error);
    }];
}

- (void)probeMagSafeAccessoryWithProgress:(nullable void (^)(NSString *))progress
                               completion:(void (^)(NFCForgeTagEntry * _Nullable, NSDictionary * _Nullable, NSError * _Nullable))completion {
    if (progress) progress(@"正在唤醒背部 MagSafe Hammerfest 线圈并检测配件…");
    NFAccessoryHardwareManager *ac = [NFAccessoryHardwareManager sharedHardwareManager];
    NSDictionary *hwInfo = nil;
    if (ac) {
        [ac connect];
        hwInfo = [ac getInfo];
    }
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = NFCForgeAntennaMagSafe;
    opts.technologyMask = 0x17;
    opts.continuous = NO;
    opts.readNDEF = YES;
    opts.autoParseSmartCard = YES;
    opts.dumpMemory = YES;

    [self startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        (void)rawTag; (void)session;
        NSMutableDictionary *det = [NSMutableDictionary dictionary];
        if (hwInfo) det[@"hammerfestInfo"] = [[self class] sanitizeForJSON:hwInfo];
        det[@"tag"] = [entry toDictionary];
        // Decode Apple MagSafe accessory memory signature if present
        NSMutableString *msSum = [NSMutableString string];
        [msSum appendFormat:@"背部 MagSafe 配件探测成功\n协议：%@\nUID：%@\n已读取存储块/页：%lu\n",
         entry.techName ?: @"-", entry.uidHex ?: @"-", (unsigned long)entry.memoryBlocks.count];
        if (entry.memoryBlocks.count > 0) {
            NSString *b0 = entry.memoryBlocks[@"block00"] ?: entry.memoryBlocks[@"page04"];
            if (b0.length >= 4) {
                [msSum appendFormat:@"起始载荷特征：%@\n", b0];
            }
            if ([entry.uidHex hasPrefix:@"E004"] || [entry.uidHex hasPrefix:@"E002"] || [entry.uidHex hasPrefix:@"E007"]) {
                [msSum appendString:@"芯片厂商：ISO 15693 NFC 配件芯片（常见于 Apple MagSafe 保护壳 / 卡包 / 外接电池）\n"];
            }
        }
        if (entry.parsedSummary.length) {
            [msSum appendFormat:@"\n%@", entry.parsedSummary];
        }
        entry.parsedSummary = msSum;
        entry.parsedHeadline = [NSString stringWithFormat:@"MagSafe 配件 · %lu 块/页", (unsigned long)entry.memoryBlocks.count];
        if (completion) completion(entry, det, nil);
    } onError:^(NSError *error) {
        if (completion) completion(nil, hwInfo ? @{@"hammerfestInfo": [[self class] sanitizeForJSON:hwInfo]} : nil, error);
    }];
}

#pragma mark - 4. Emulation (NDEF Type 4, ISO-DEP HCE, Extended NCI Listen A/B/F)

- (void)startNDEFEmulationWithRawData:(NSData *)ndefData
                             writable:(BOOL)writable
                                onLog:(void (^)(NSString *))onLog
                           completion:(void (^)(BOOL, NSError * _Nullable))completion {
    [self stopEmulation];
    self.onHCELogCallback = onLog;
    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    __weak typeof(self) weakSelf = self;
    [hw startNdefTagSession:^(NFNdefTagSession * _Nullable session, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error || !session) {
            if (completion) completion(NO, error ?: [NSError errorWithDomain:@"NFCForge" code:-5 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start NFNdefTagSession"}]);
            return;
        }
        strongSelf.activeNdefSession = session;
        session.delegate = strongSelf;
        NSError *emErr = nil;
        if (writable) [session enableWrite:YES error:nil];
        BOOL ok = [session startEmulation:ndefData error:&emErr];
        if (onLog) onLog(ok ? @"Type 4 NDEF Tag emulation ACTIVE" : [NSString stringWithFormat:@"NDEF emulation failed: %@", emErr]);
        if (completion) completion(ok, emErr);
    }];
}

- (void)ndefTagSession:(NFNdefTagSession *)session didTagStateChange:(unsigned int)state {
    if (self.onHCELogCallback) {
        self.onHCELogCallback([NSString stringWithFormat:@"[NDEF Tag] state changed -> %u", state]);
    }
}

- (void)startHCEEmulationWithRules:(NSDictionary<NSString *, NSString *> *)apduRules
                        defaultAID:(nullable NSString *)aidHex
                         customECP:(nullable NSData *)ecp
                             onLog:(void (^)(NSString *))onLog
                        completion:(void (^)(BOOL, NSError * _Nullable))completion {
    [self stopEmulation];
    self.activeHCERules = apduRules ?: @{};
    self.activeHCEAidHex = aidHex.uppercaseString;
    self.onHCELogCallback = onLog;

    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    __weak typeof(self) weakSelf = self;
    void (^onSession)(NFHCESession * _Nullable, NSError * _Nullable) = ^(NFHCESession * _Nullable session, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error || !session) {
            if (completion) completion(NO, error ?: [NSError errorWithDomain:@"NFCForge" code:-6 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start NFHCESession"}]);
            return;
        }
        strongSelf.activeHCESession = session;
        session.delegate = strongSelf;
        NSError *emErr = [session startEmulation];
        if (!emErr) {
            [session requestEmulationAssertion:300.0];
            if (onLog) onLog(@"ISO-DEP HCE emulation ACTIVE (waiting for external reader)");
            if (completion) completion(YES, nil);
        } else {
            if (completion) completion(NO, emErr);
        }
    };

    if (ecp && [hw respondsToSelector:@selector(startHCESessionWithConfiguration:completion:)]) {
        [hw startHCESessionWithConfiguration:@{@"ecp": ecp} completion:onSession];
    } else {
        [hw startHCESession:onSession];
    }
}

- (void)startExtendedListenEmulationWithType:(NSString *)type
                                      params:(NSDictionary *)params
                                    hceRules:(nullable NSDictionary<NSString *, NSString *> *)hceRules
                                       onLog:(void (^)(NSString *))onLog
                                  completion:(void (^)(BOOL, NSError * _Nullable))completion {
    [self stopEmulation];
    NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:params ?: @{}];
    p[@"type"] = type.lowercaseString ?: @"a";

    NSDictionary *resp = [self callExtensionActionSync:kNFCForgeActSetCEListenParams target:@"primary" params:p timeout:3.0];
    if (![resp[kNFCForgeRespOK] boolValue]) {
        NSError *err = [NSError errorWithDomain:@"NFCForgeNFCD"
                                           code:[resp[kNFCForgeRespStatusCode] integerValue] ?: -7
                                       userInfo:@{NSLocalizedDescriptionKey: resp[kNFCForgeRespError] ?: @"SetCE_ConfigParams failed"}];
        if (completion) completion(NO, err);
        return;
    }
    self.extendedListenActive = YES;
    if (onLog) {
        onLog([NSString stringWithFormat:@"[NFCForgeNFCD] NCI Listen-%@ configured: %@", type.uppercaseString, resp[kNFCForgeRespData] ?: @"OK"]);
    }
    // Pair with active HCE session so card emulation routing stays active and APDUs are answered
    [self startHCEEmulationWithRules:hceRules ?: @{} defaultAID:nil customECP:nil onLog:onLog completion:completion];
}

- (void)hceSessionDidConnect:(NFHCESession *)session {
    if (self.onHCELogCallback) self.onHCELogCallback(@"[HCE] External reader CONNECTED");
}

- (void)hceSessionDidDisconnect:(NFHCESession *)session {
    if (self.onHCELogCallback) self.onHCELogCallback(@"[HCE] External reader DISCONNECTED");
}

- (void)hceSession:(NFHCESession *)session didReceiveAPDU:(NSData *)apdu {
    NSString *rxHex = [[self class] hexStringFromData:apdu spaced:NO];
    if (self.onHCELogCallback) {
        self.onHCELogCallback([NSString stringWithFormat:@"[HCE RX] %@", [[self class] hexStringFromData:apdu spaced:YES]]);
    }
    // Match exact or prefix rule from activeHCERules
    NSString *replyHex = nil;
    for (NSString *pattern in self.activeHCERules) {
        NSString *cleanPat = [[pattern stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
        if (cleanPat.length > 0 && [rxHex hasPrefix:cleanPat]) {
            replyHex = self.activeHCERules[pattern];
            break;
        }
    }
    // Default SELECT AID responder if defaultAID configured
    if (!replyHex && self.activeHCEAidHex.length >= 10 && [rxHex hasPrefix:@"00A40400"]) {
        if ([rxHex rangeOfString:self.activeHCEAidHex].location != NSNotFound) {
            replyHex = @"9000";
        } else {
            replyHex = @"6A82";
        }
    }
    if (!replyHex) replyHex = @"9000";

    NSData *txData = [[self class] dataFromHexString:replyHex] ?: [NSData dataWithBytes:"\x90\x00" length:2];
    [session sendAPDU:txData startReadOnCompletion:YES];
    if (self.onHCELogCallback) {
        self.onHCELogCallback([NSString stringWithFormat:@"[HCE TX] %@", [[self class] hexStringFromData:txData spaced:YES]]);
    }
}

- (void)stopEmulation {
    if (self.activeHCESession) {
        [self.activeHCESession stopEmulation];
        [self.activeHCESession endSession];
        self.activeHCESession = nil;
    }
    if (self.activeNdefSession) {
        [self.activeNdefSession stopEmulationWithError:nil];
        [self.activeNdefSession endSession];
        self.activeNdefSession = nil;
    }
    if (self.extendedListenActive) {
        [self callExtensionActionSync:kNFCForgeActClearCEListen target:@"primary" params:nil timeout:2.0];
        self.extendedListenActive = NO;
    }
    self.onHCELogCallback = nil;
}

#pragma mark - 5. RF Lab: Field Detect & Continuous Wave

- (void)startFieldDetectUnfiltered:(BOOL)unfiltered
                           onEvent:(void (^)(NSString *, BOOL))onEvent
                           onError:(void (^)(NSError *))onError {
    [self stopFieldDetect];
    self.onFieldEventCallback = onEvent;
    self.onFieldErrorCallback = onError;

    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    __weak typeof(self) weakSelf = self;
    void (^handler)(NFFieldDetectSession * _Nullable, NSError * _Nullable) = ^(NFFieldDetectSession * _Nullable session, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error || !session) {
            if (strongSelf.onFieldErrorCallback) {
                strongSelf.onFieldErrorCallback(error ?: [NSError errorWithDomain:@"NFCForge" code:-8 userInfo:@{NSLocalizedDescriptionKey: @"Failed to start NFFieldDetectSession"}]);
            }
            return;
        }
        strongSelf.activeFieldSession = session;
        session.delegate = strongSelf;
        if (onEvent) onEvent(@"Field Detect session active (waiting for external RF field / ECP)...", NO);
    };

    if (unfiltered && [hw respondsToSelector:@selector(startUnfilteredFieldDetectSession:)]) {
        [hw startUnfilteredFieldDetectSession:handler];
    } else {
        [hw startFieldDetectSession:handler];
    }
}

- (void)fieldDetectSession:(NFFieldDetectSession *)session didDetectField:(BOOL)present {
    if (self.onFieldEventCallback) {
        self.onFieldEventCallback(present ? @"RF Field ON" : @"RF Field OFF", present);
    }
}

- (void)fieldDetectSession:(NFFieldDetectSession *)session didEnterFieldWithNotification:(NFFieldNotification *)notification {
    if (!self.onFieldEventCallback) return;
    NSMutableString *desc = [NSMutableString stringWithFormat:@"Field Event | type=%llu tech=0x%X sysCode=0x%04X",
                             notification.notificationType, notification.rfTechnology, notification.typeFSystemCode];
    if ([notification isKindOfClass:[NFFieldNotificationECP2_0 class]]) {
        NFFieldNotificationECP2_0 *ecp2 = (NFFieldNotificationECP2_0 *)notification;
        [desc appendFormat:@" | ECP 2.0 termType=%llu sub=0x%02X oda=%d", ecp2.terminalType, ecp2.terminalSubType, ecp2.odaRequired];
        if (ecp2.tciArray.count > 0) {
            NSMutableArray *tcis = [NSMutableArray array];
            for (NSData *d in ecp2.tciArray) [tcis addObject:[[self class] hexStringFromData:d spaced:NO]];
            [desc appendFormat:@" TCIs=[%@]", [tcis componentsJoinedByString:@","]];
        }
        if (ecp2.readerIdentifier) {
            [desc appendFormat:@" readerID=%@", [[self class] hexStringFromData:ecp2.readerIdentifier spaced:NO]];
        }
    } else if ([notification isKindOfClass:[NFFieldNotificationECP1_0 class]]) {
        NFFieldNotificationECP1_0 *ecp1 = (NFFieldNotificationECP1_0 *)notification;
        [desc appendFormat:@" | ECP 1.0 termType=%u mode=%u oda=%d", ecp1.terminalType, ecp1.terminalMode, ecp1.odaRequired];
    }
    self.onFieldEventCallback(desc, YES);
}

- (void)stopFieldDetect {
    if (self.activeFieldSession) {
        [self.activeFieldSession endSession];
        self.activeFieldSession = nil;
    }
    self.onFieldEventCallback = nil;
    self.onFieldErrorCallback = nil;
}

- (void)setContinuousWave:(BOOL)enable
           frequencySweep:(BOOL)sweep
                  antenna:(NFCForgeAntenna)antenna
               completion:(void (^)(BOOL, NSError * _Nullable))completion {
    if (!enable) {
        if (self.activeCWSession) {
            [self.activeCWSession enableContinuousWave:NO withFrequencySweep:NO];
            [self.activeCWSession endSession];
            self.activeCWSession = nil;
        }
        if (self.activeMagSafeCWSession) {
            [self.activeMagSafeCWSession enableContinuousWave:NO withFrequencySweep:NO];
            [self.activeMagSafeCWSession endSessionWithCompletion:nil];
            self.activeMagSafeCWSession = nil;
        }
        if (completion) completion(YES, nil);
        return;
    }

    if (antenna == NFCForgeAntennaMagSafe) {
        NFAccessoryHardwareManager *ac = [NFAccessoryHardwareManager sharedHardwareManager];
        [ac connect];
        __weak typeof(self) weakSelf = self;
        [ac startReaderSession:^(NFAccessoryReaderSession * _Nullable session, NSError * _Nullable error) {
            if (error || !session) {
                if (completion) completion(NO, error);
                return;
            }
            weakSelf.activeMagSafeCWSession = session;
            NSError *cwErr = [session enableContinuousWave:YES withFrequencySweep:sweep];
            if (completion) completion(cwErr == nil, cwErr);
        }];
        return;
    }

    NFHardwareManager *hw = [NFHardwareManager sharedHardwareManagerWithNoUI];
    __weak typeof(self) weakSelf = self;
    [hw startReaderSession:^(NFReaderSession * _Nullable session, NSError * _Nullable error) {
        if (error || !session) {
            if (completion) completion(NO, error);
            return;
        }
        weakSelf.activeCWSession = session;
        NSError *cwErr = [session enableContinuousWave:YES withFrequencySweep:sweep];
        if (completion) completion(cwErr == nil, cwErr);
    }];
}

@end
