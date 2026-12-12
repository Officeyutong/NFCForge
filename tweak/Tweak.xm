// NFCForgeNFCD - roothide nfcd extension tweak for iOS 17.2.1 (iPhone14,5 / 21C66)
// Extends com.apple.nfcd.hwmanager XPC with verified libPN548_API & libNFC_Comet primitives.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <os/log.h>
#import <substrate.h>
#include <mach-o/dyld.h>
#include <string.h>
#include <float.h>
#if __has_include(<ptrauth.h>)
#include <ptrauth.h>
#endif

#import "NFCForgeIPC.h"
#import "NFCForgeCore.h"
#import "NFCDDriverPrivate.h"

static os_log_t gLog = nil;
static Protocol *gCombinedHWProtocol = nil;

// Scoped overrides (only active while explicitly armed by NFCForge client)
static BOOL gExtendedPollingArmed = NO;
static uint32_t gExtendedPollingOrMask = 0;
static uint16_t gExtendedDiscoveryOrMask = 0;

// ============================================================================
// Dynamic symbol & ivar helpers (never assume unsafe pointers)
// ============================================================================

static BOOL isPlausibleUserPointer(const void *p) {
    uintptr_t v = (uintptr_t)p;
    return (v >= 0x100000000ULL && v < 0x800000000000ULL && (v & 0x7) == 0);
}

static void *readPointerIvar(id obj, const char *ivarName) {
    if (!obj || !ivarName) return NULL;
    Ivar iv = class_getInstanceVariable([obj class], ivarName);
    if (!iv) return NULL;
    ptrdiff_t off = ivar_getOffset(iv);
    void *ptrVal = *(void * const *)((const uint8_t *)(__bridge const void *)obj + off);
    return ptrVal;
}

static id getPrimaryHardwareManager(void) {
    Class cls = objc_getClass("_NFHardwareManager");
    SEL sel = sel_registerName("sharedHardwareManager");
    if (!cls || ![cls respondsToSelector:sel]) return nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    return [cls performSelector:sel];
#pragma clang diagnostic pop
}

static id getMagSafeHardwareManager(void) {
    Class cls = objc_getClass("_NFACHardwareManager");
    SEL sel = sel_registerName("sharedHardwareManager");
    if (!cls || ![cls respondsToSelector:sel]) return nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    return [cls performSelector:sel];
#pragma clang diagnostic pop
}

static id getDriverWrapperForTarget(NSString *target) {
    if ([target isEqualToString:@"magsafe"]) {
        id acMgr = getMagSafeHardwareManager();
        if (!acMgr) return nil;
        Ivar iv = class_getInstanceVariable([acMgr class], "_driverWrapper");
        if (!iv) iv = class_getInstanceVariable([acMgr class], "_driver");
        if (!iv) return nil;
        return object_getIvar(acMgr, iv);
    }
    id hwMgr = getPrimaryHardwareManager();
    if (!hwMgr) return nil;
    SEL sel = sel_registerName("driverWrapper");
    if ([hwMgr respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        return [hwMgr performSelector:sel];
#pragma clang diagnostic pop
    }
    return nil;
}

static void *getRawDriverHandle(NSString *target) {
    id wrapper = getDriverWrapperForTarget(target);
    if (!wrapper) return NULL;
    void *drv = readPointerIvar(wrapper, "_driver");
    return isPlausibleUserPointer(drv) ? drv : NULL;
}

// Verified chain on iOS 17.2.1 (21C66) libPN548_API.dylib & live nfcd:
//   _NFDriver + 0xF8 -> internalCtx -> +0x00 -> phLibNfc pDriverHandle (opaque non-NULL handle, e.g. 0x1)
static void *getCometDriverHandle(void *nfDriver) {
    if (!isPlausibleUserPointer(nfDriver)) return NULL;
    void *internalCtx = *(void * const *)((const uint8_t *)nfDriver + NFDRIVER_OFFSET_INTERNAL_CTX);
    if (!isPlausibleUserPointer(internalCtx)) return NULL;
    void *cometHdl = *(void * const *)((const uint8_t *)internalCtx + NFDRIVER_INTERNAL_OFFSET_COMET_HDL);
    return cometHdl;
}

static BOOL isImageLoadedMatching(const char *substr) {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, substr) != NULL) {
            return YES;
        }
    }
    return NO;
}

// ============================================================================
// phLibNfc async callback bridge
// ============================================================================

typedef struct {
    dispatch_semaphore_t sem;
    uint16_t status;
} NFCometSyncContext;

// Verified from libNFC_Comet.dylib @ 0xc318 / 0x16c18 / 0x4017c:
//   phLibNfc invokes callback as cb(pDriverHandle, pContext, wStatus)
static void cometSyncCallback(void *pDriverHandle, void *ctxPtr, uint16_t wStatus) {
    (void)pDriverHandle;
    NFCometSyncContext *ctx = (NFCometSyncContext *)ctxPtr;
    if (!ctx) return;
    ctx->status = wStatus;
    if (ctx->sem) dispatch_semaphore_signal(ctx->sem);
}

// ============================================================================
// arm64e Apple Block ABI ptrauth bridge (verified against nfcd @ 0x100014014)
// Apple signs block->invoke (+0x10) with IA key & address discriminator (&block->invoke).
// Upstream LLVM 20 does not enable Apple's ObjC block ptrauth ABI automatically.
// ============================================================================

typedef void (*NFReplyBlockInvokeFn)(void *block, NSDictionary *response);

static void invokeAppleReplyBlock(void (^reply)(NSDictionary *), NSDictionary *response) {
    if (!reply) return;
#if __has_feature(ptrauth_calls)
    void *blk = (__bridge void *)reply;
    void **invokeSlot = (void **)((uint8_t *)blk + 0x10);
    void *signedInvoke = *invokeSlot;
    NFReplyBlockInvokeFn fn = (NFReplyBlockInvokeFn)ptrauth_auth_and_resign(
        signedInvoke,
        ptrauth_key_function_pointer, (uintptr_t)invokeSlot,
        ptrauth_key_function_pointer, 0);
    fn(blk, response);
#else
    reply(response);
#endif
}

typedef struct {
    void *semRaw;    // __bridge dispatch_semaphore_t (owned on caller stack)
    void *errRaw;    // __bridge_retained NSError* written by callback
} NFErrorBlockCtx;

struct NFBlockDescriptorSimple {
    unsigned long reserved;
    unsigned long size;
};

struct NFErrorStackBlock {
    void *isa;
    int32_t flags;
    int32_t reserved;
    void *invoke;
    const struct NFBlockDescriptorSimple *descriptor;
    NFErrorBlockCtx *ctx;
};

static const struct NFBlockDescriptorSimple kNFErrorBlockDesc = { 0, sizeof(struct NFErrorStackBlock) };

static void nfErrorBlockInvoke(struct NFErrorStackBlock *blk, NSError *err) {
    if (!blk || !blk->ctx) return;
    if (err) blk->ctx->errRaw = (__bridge_retained void *)err;
    dispatch_semaphore_signal((__bridge dispatch_semaphore_t)blk->ctx->semRaw);
}

static void initAppleErrorStackBlock(struct NFErrorStackBlock *blk, NFErrorBlockCtx *ctx) {
    blk->isa = _NSConcreteStackBlock;
    blk->flags = 0;
    blk->reserved = 0;
    blk->descriptor = &kNFErrorBlockDesc;
    blk->ctx = ctx;
#if __has_feature(ptrauth_calls)
    void *rawFn = ptrauth_strip((void *)nfErrorBlockInvoke, ptrauth_key_function_pointer);
    blk->invoke = ptrauth_sign_unauthenticated(rawFn, ptrauth_key_function_pointer, (uintptr_t)&blk->invoke);
#else
    blk->invoke = (void *)nfErrorBlockInvoke;
#endif
}

// ============================================================================
// Caller entitlement check
// ============================================================================

static BOOL callerIsEntitled(void) {
    NSXPCConnection *conn = [NSXPCConnection currentConnection];
    if (!conn) return NO;
    SEL valSel = sel_registerName("valueForEntitlement:");
    if (![conn respondsToSelector:valSel]) return NO;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id extEnt = [conn performSelector:valSel withObject:kNFCForgeEntitlementExtension];
    id hwEnt  = [conn performSelector:valSel withObject:kNFCForgeMachServicePrimary];
#pragma clang diagnostic pop
    return ([extEnt respondsToSelector:@selector(boolValue)] && [extEnt boolValue])
        || ([hwEnt respondsToSelector:@selector(boolValue)] && [hwEnt boolValue]);
}

// ============================================================================
// RPC Dispatcher inside nfcd
// ============================================================================

static NSDictionary *handleNFCForgeRequest(NSDictionary *req) {
    if (!callerIsEntitled()) {
        return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Caller lacks required NFCForge/hwmanager entitlement"};
    }
    if (![req isKindOfClass:[NSDictionary class]]) {
        return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Invalid request dictionary"};
    }

    NSString *action = [req[kNFCForgeReqAction] isKindOfClass:[NSString class]] ? req[kNFCForgeReqAction] : @"";
    NSString *target = [req[kNFCForgeReqTarget] isKindOfClass:[NSString class]] ? req[kNFCForgeReqTarget] : @"primary";
    NSDictionary *params = [req[kNFCForgeReqParams] isKindOfClass:[NSDictionary class]] ? req[kNFCForgeReqParams] : @{};

    // --- ping ---
    if ([action isEqualToString:kNFCForgeActPing]) {
        return @{kNFCForgeRespOK: @YES, kNFCForgeRespData: @{@"pong": @YES, @"pid": @(getpid())}};
    }

    // --- status ---
    if ([action isEqualToString:kNFCForgeActStatus]) {
        void *primDrv = getRawDriverHandle(@"primary");
        void *msDrv   = getRawDriverHandle(@"magsafe");
        void *comet   = getCometDriverHandle(primDrv);
        fn_phLibNfc_Mgt_GetMwVersionStr getMw = (fn_phLibNfc_Mgt_GetMwVersionStr)dlsym(RTLD_DEFAULT, "phLibNfc_Mgt_GetMwVersionStr");
        const char *mwStr = getMw ? getMw() : "unknown";

        // Detect whether AemuloNFCD.dylib is co-loaded (works under roothide .jbroot)
        BOOL aemuloPresent = isImageLoadedMatching("AemuloNFCD.dylib");

        id wrapper = getDriverWrapperForTarget(@"primary");
        NSString *routingDesc = @"";
        SEL curRouteSel = sel_registerName("currentRouting");
        if (wrapper && [wrapper respondsToSelector:curRouteSel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            id rObj = [wrapper performSelector:curRouteSel];
#pragma clang diagnostic pop
            if (rObj) routingDesc = [rObj description];
        }

        return @{
            kNFCForgeRespOK: @YES,
            kNFCForgeRespData: @{
                @"pid": @(getpid()),
                @"version": @"1.0.0",
                @"cometMwVersion": mwStr ? @(mwStr) : @"unknown",
                @"primaryDriverReady": @(primDrv != NULL),
                @"magsafeDriverReady": @(msDrv != NULL),
                @"cometHandleReady": @(comet != NULL),
                @"extendedPollingArmed": @(gExtendedPollingArmed),
                @"extendedPollingMask": @(gExtendedPollingOrMask),
                @"extendedDiscoveryMask": @(gExtendedDiscoveryOrMask),
                @"aemuloDetected": @(aemuloPresent),
                @"currentRouting": routingDesc ?: @""
            }
        };
    }

    // --- get_routing_info ---
    if ([action isEqualToString:kNFCForgeActGetRoutingInfo]) {
        id wrapper = getDriverWrapperForTarget(target);
        SEL curRouteSel = sel_registerName("currentRouting");
        NSString *desc = @"<unavailable>";
        if (wrapper && [wrapper respondsToSelector:curRouteSel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            id rObj = [wrapper performSelector:curRouteSel];
#pragma clang diagnostic pop
            if (rObj) desc = [rObj description];
        }
        return @{kNFCForgeRespOK: @YES, kNFCForgeRespData: @{@"target": target, @"currentRouting": desc}};
    }

    // --- set_extended_polling ---
    if ([action isEqualToString:kNFCForgeActSetExtendedPolling]) {
        uint32_t pollMask = [params[@"pollingMask"] unsignedIntValue];
        uint16_t discMask = (uint16_t)[params[@"discoveryMask"] unsignedIntValue];
        if (discMask == 0) discMask = NFDRIVER_DISCOVERY_ALL_EXTENDED;
        gExtendedPollingOrMask = pollMask;
        gExtendedDiscoveryOrMask = discMask;
        gExtendedPollingArmed = YES;
        return @{
            kNFCForgeRespOK: @YES,
            kNFCForgeRespData: @{
                @"armed": @YES,
                @"pollingMask": @(pollMask),
                @"discoveryMask": @(discMask)
            }
        };
    }

    // --- clear_extended_polling ---
    if ([action isEqualToString:kNFCForgeActClearExtendedPoll]) {
        gExtendedPollingArmed = NO;
        gExtendedPollingOrMask = 0;
        gExtendedDiscoveryOrMask = 0;
        return @{kNFCForgeRespOK: @YES, kNFCForgeRespData: @{@"armed": @NO}};
    }

    // --- set_ce_listen_params (phLibNfc_Mgt_SetCE_ConfigParams) ---
    if ([action isEqualToString:kNFCForgeActSetCEListenParams]) {
        void *drv = getRawDriverHandle(@"primary");
        void *comet = getCometDriverHandle(drv);
        if (!comet) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Comet pDriverHandle unavailable (stack may be unloaded; start a session first)"};
        }
        fn_phLibNfc_Mgt_SetCE_ConfigParams setCE = (fn_phLibNfc_Mgt_SetCE_ConfigParams)dlsym(RTLD_DEFAULT, "phLibNfc_Mgt_SetCE_ConfigParams");
        if (!setCE) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"phLibNfc_Mgt_SetCE_ConfigParams symbol not found"};
        }

        NSString *type = [params[@"type"] isKindOfClass:[NSString class]] ? [params[@"type"] lowercaseString] : @"a";
        NFCometCEConfigParams ce;
        memset(&ce, 0, sizeof(ce));

        if ([type isEqualToString:@"a"]) {
            NSString *uidHex = params[@"uid"];
            uint8_t uidBuf[16] = {0};
            int uidLen = uidHex ? nfc_hex_decode(uidHex.UTF8String, uidBuf, sizeof(uidBuf)) : -1;
            if (uidLen < 0 || !nfc_validate_listen_type_a(uidBuf, (size_t)uidLen)) {
                return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Invalid Type A UID (must be 4, 7, or 10 bytes hex)"};
            }
            ce.techType = NFCometCETech_TypeA;
            ce.cfg.typeA.enable = 1;
            memcpy(ce.cfg.typeA.uid, uidBuf, (size_t)uidLen);
            ce.cfg.typeA.uidLen = (uint8_t)uidLen;
        } else if ([type isEqualToString:@"b"]) {
            NSString *pupiHex = params[@"pupi"];
            NSString *appHex  = params[@"appData"];
            uint8_t pupi[4] = {0}, appData[4] = {0};
            int pLen = pupiHex ? nfc_hex_decode(pupiHex.UTF8String, pupi, sizeof(pupi)) : -1;
            int aLen = (appHex.length > 0) ? nfc_hex_decode(appHex.UTF8String, appData, sizeof(appData)) : 0;
            if (pLen != 4 || aLen < 0 || !nfc_validate_listen_type_b(pupi, (size_t)pLen, aLen ? appData : NULL, (size_t)aLen)) {
                return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Invalid Type B params (PUPI must be 4 bytes, appData 0 or 4 bytes)"};
            }
            ce.techType = NFCometCETech_TypeB;
            ce.cfg.typeB.enable = 1;
            memcpy(ce.cfg.typeB.pupi, pupi, 4);
            if (aLen == 4) memcpy(ce.cfg.typeB.appData, appData, 4);
            ce.cfg.typeB.sensbFlag = [params[@"sensbFlag"] unsignedCharValue] ?: 0x01;
            ce.cfg.typeB.adcBits   = [params[@"adcBits"] unsignedCharValue];
            ce.cfg.typeB.foBit     = [params[@"foBit"] unsignedCharValue];
            ce.cfg.typeB.sfgi      = [params[@"sfgi"] unsignedCharValue];
            ce.cfg.typeB.maxBitrate = [params[@"maxBitrate"] unsignedCharValue];
        } else if ([type isEqualToString:@"f"]) {
            NSString *idmHex = params[@"idm"];
            NSString *sysHex = params[@"sysCode"];
            NSString *pmmHex = params[@"pmmTail"];
            uint8_t idm[8] = {0}, sys[2] = {0xFF, 0xFF}, pmm[6] = {0};
            int iLen = idmHex ? nfc_hex_decode(idmHex.UTF8String, idm, sizeof(idm)) : -1;
            int sLen = (sysHex.length > 0) ? nfc_hex_decode(sysHex.UTF8String, sys, sizeof(sys)) : 0;
            if (iLen != 8 || sLen < 0 || !nfc_validate_listen_type_f(idm, (size_t)iLen, sLen ? sys : NULL, (size_t)sLen)) {
                return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Invalid Type F params (IDm must be 8 bytes, sysCode 0 or 2 bytes)"};
            }
            if (pmmHex.length > 0) nfc_hex_decode(pmmHex.UTF8String, pmm, sizeof(pmm));
            ce.techType = NFCometCETech_TypeF;
            ce.cfg.typeF.enable = 1;
            memcpy(ce.cfg.typeF.idm, idm, 8);
            memcpy(ce.cfg.typeF.pmmTail, pmm, 6);
            if (sLen == 2) memcpy(ce.cfg.typeF.sysCode, sys, 2);
        } else {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Unsupported listen tech type (use a, b, or f)"};
        }

        // Stop active RF discovery first so Comet does not return 0x0031 (NFCSTATUS_INVALID_STATE)
        id hwMgr = getPrimaryHardwareManager();
        Class rcCls = objc_getClass("NFRoutingConfig");
        SEL offSel = sel_registerName("routingOffWithFD:");
        SEL setRouteSel = sel_registerName("setRoutingConfig:");
        if (hwMgr && rcCls && [rcCls respondsToSelector:offSel] && [hwMgr respondsToSelector:setRouteSel]) {
            id offCfg = ((id (*)(id, SEL, unsigned long long))objc_msgSend)(rcCls, offSel, 0ULL);
            if (offCfg) {
                ((id (*)(id, SEL, id))objc_msgSend)(hwMgr, setRouteSel, offCfg);
            }
        }

        NFCometSyncContext syncCtx = { .sem = dispatch_semaphore_create(0), .status = 0xFFFF };
        uint16_t st = setCE(comet, &ce, cometSyncCallback, &syncCtx);
        if (st == NFCSTATUS_PENDING) {
            long timedOut = dispatch_semaphore_wait(syncCtx.sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)));
            if (timedOut != 0) {
                return @{kNFCForgeRespOK: @NO, kNFCForgeRespStatusCode: @(st), kNFCForgeRespError: @"phLibNfc_Mgt_SetCE_ConfigParams callback timed out"};
            }
            st = syncCtx.status;
        }
        BOOL ok = (st == NFCSTATUS_SUCCESS);
        return @{
            kNFCForgeRespOK: @(ok),
            kNFCForgeRespStatusCode: @(st),
            kNFCForgeRespData: @{@"tech": type, @"nfcStatus": [NSString stringWithFormat:@"0x%04X", st]},
            kNFCForgeRespError: ok ? @"" : [NSString stringWithFormat:@"Comet SetCE_ConfigParams returned 0x%04X", st]
        };
    }

    // --- clear_ce_listen_params ---
    if ([action isEqualToString:kNFCForgeActClearCEListen]) {
        void *drv = getRawDriverHandle(@"primary");
        fn_NFDriverRestartDiscovery restartFn = (fn_NFDriverRestartDiscovery)dlsym(RTLD_DEFAULT, "NFDriverRestartDiscovery");
        int rc = (drv && restartFn) ? restartFn(drv) : -1;
        return @{kNFCForgeRespOK: @(rc == 0), kNFCForgeRespStatusCode: @(rc)};
    }

    // --- set_rf_gain ---
    if ([action isEqualToString:kNFCForgeActSetRFGain]) {
        void *drv = getRawDriverHandle(target);
        fn_NFDriverSetReaderModeRFGain gainFn = (fn_NFDriverSetReaderModeRFGain)dlsym(RTLD_DEFAULT, "NFDriverSetReaderModeRFGain");
        if (!drv || !gainFn) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Driver or NFDriverSetReaderModeRFGain unavailable"};
        }
        NSString *hex = params[@"gainHex"];
        uint8_t buf[64] = {0};
        int len = hex ? nfc_hex_decode(hex.UTF8String, buf, sizeof(buf)) : -1;
        if (len <= 0) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"gainHex must be 1..64 hex bytes"};
        }
        int rc = gainFn(drv, buf, (uint32_t)len);
        return @{kNFCForgeRespOK: @(rc == 0), kNFCForgeRespStatusCode: @(rc), kNFCForgeRespData: @{@"bytesWritten": @(len)}};
    }

    // --- antenna_selftest ---
    if ([action isEqualToString:kNFCForgeActAntennaSelfTest]) {
        void *drv = getRawDriverHandle(target);
        fn_NFDriverAntennaSelfTest testFn = (fn_NFDriverAntennaSelfTest)dlsym(RTLD_DEFAULT, "NFDriverAntennaSelfTest");
        if (!drv || !testFn) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Driver or NFDriverAntennaSelfTest unavailable"};
        }
        uint8_t resultBuf[128] = {0};
        uint32_t resultLen = sizeof(resultBuf);
        int rc = testFn(drv, resultBuf, &resultLen);
        char hexOut[300] = {0};
        nfc_hex_encode(resultBuf, resultLen <= sizeof(resultBuf) ? resultLen : sizeof(resultBuf), YES, hexOut, sizeof(hexOut));
        return @{
            kNFCForgeRespOK: @(rc == 0),
            kNFCForgeRespStatusCode: @(rc),
            kNFCForgeRespData: @{@"rawHex": @(hexOut), @"length": @(resultLen)}
        };
    }

    // --- set_typea_datarate ---
    if ([action isEqualToString:kNFCForgeActSetTypeADataRate]) {
        void *drv = getRawDriverHandle(target);
        fn_NFDriverSetTypeATagDataRate rateFn = (fn_NFDriverSetTypeATagDataRate)dlsym(RTLD_DEFAULT, "NFDriverSetTypeATagDataRate");
        if (!drv || !rateFn) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Driver or NFDriverSetTypeATagDataRate unavailable"};
        }
        uint32_t rate = [params[@"rate"] unsignedIntValue];
        int rc = rateFn(drv, rate);
        return @{kNFCForgeRespOK: @(rc == 0), kNFCForgeRespStatusCode: @(rc), kNFCForgeRespData: @{@"rate": @(rate)}};
    }

    // --- restart_discovery ---
    if ([action isEqualToString:kNFCForgeActRestartDiscovery]) {
        void *drv = getRawDriverHandle(target);
        fn_NFDriverRestartDiscovery fn = (fn_NFDriverRestartDiscovery)dlsym(RTLD_DEFAULT, "NFDriverRestartDiscovery");
        if (!drv || !fn) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Driver or NFDriverRestartDiscovery unavailable"};
        }
        int rc = fn(drv);
        return @{kNFCForgeRespOK: @(rc == 0), kNFCForgeRespStatusCode: @(rc)};
    }

    // --- set_radio_enabled ---
    if ([action isEqualToString:kNFCForgeActSetRadioEnabled]) {
        id hwMgr = getPrimaryHardwareManager();
        BOOL enabled = [params[@"enabled"] boolValue];
        SEL sel = sel_registerName("enableRadio:completion:");
        if (!hwMgr || ![hwMgr respondsToSelector:sel]) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"_NFHardwareManager enableRadio:completion: unavailable"};
        }
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        NFErrorBlockCtx ctx = { .semRaw = (__bridge void *)sem, .errRaw = NULL };
        struct NFErrorStackBlock cbBlk;
        initAppleErrorStackBlock(&cbBlk, &ctx);
        ((void (*)(id, SEL, BOOL, void *))objc_msgSend)(hwMgr, sel, enabled, &cbBlk);
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)));
        NSError *outErr = ctx.errRaw ? (__bridge_transfer NSError *)ctx.errRaw : nil;
        return @{
            kNFCForgeRespOK: @(outErr == nil),
            kNFCForgeRespError: outErr ? outErr.localizedDescription : @"",
            kNFCForgeRespData: @{@"radioEnabled": @(enabled)}
        };
    }

    // --- set_chipscope (direct libPN548_API NFDriverSetChipscope) ---
    if ([action isEqualToString:kNFCForgeActSetChipscope]) {
        void *drv = getRawDriverHandle(target);
        typedef int (*fn_NFDriverSetChipscope)(void *driver, BOOL enabled);
        fn_NFDriverSetChipscope fn = (fn_NFDriverSetChipscope)dlsym(RTLD_DEFAULT, "NFDriverSetChipscope");
        if (!drv || !fn) {
            return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: @"Driver or NFDriverSetChipscope unavailable"};
        }
        BOOL enabled = [params[@"enabled"] boolValue];
        int rc = fn(drv, enabled);
        return @{
            kNFCForgeRespOK: @(rc == 0),
            kNFCForgeRespStatusCode: @(rc),
            kNFCForgeRespData: @{@"chipscope": @(enabled)}
        };
    }

    return @{kNFCForgeRespOK: @NO, kNFCForgeRespError: [NSString stringWithFormat:@"Unknown action: %@", action]};
}

// ============================================================================
// Logos Hooks on NSXPCInterface & _NFHardwareManager
// ============================================================================

%hook NSXPCInterface

+ (NSXPCInterface *)interfaceWithProtocol:(Protocol *)protocol {
    Protocol *origHW = objc_getProtocol("NFHardwareManagerInterface");
    if (gCombinedHWProtocol && origHW && protocol && protocol_isEqual(protocol, origHW)) {
        NSXPCInterface *iface = %orig(gCombinedHWProtocol);
        if (iface) {
            NSSet *allowed = [NSSet setWithObjects:[NSDictionary class], [NSArray class],
                              [NSString class], [NSNumber class], [NSData class], [NSNull class], nil];
            [iface setClasses:allowed forSelector:@selector(nfcforge_handleRequest:reply:) argumentIndex:0 ofReply:NO];
            [iface setClasses:allowed forSelector:@selector(nfcforge_handleRequest:reply:) argumentIndex:0 ofReply:YES];
        }
        return iface;
    }
    return %orig;
}

%end

%hook _NFHardwareManager

%new
- (void)nfcforge_handleRequest:(NSDictionary *)request reply:(void (^)(NSDictionary *response))reply {
    NSDictionary *resp = handleNFCForgeRequest(request);
    invokeAppleReplyBlock(reply, resp);
}

%end

// Pure ObjC hooks (PAC-safe via MSHookMessageEx, zero dyld_shared_cache inline patching)
%hook NFRoutingConfig

- (unsigned int)polling {
    unsigned int orig = %orig;
    if (gExtendedPollingArmed && orig != 0) {
        return orig | gExtendedPollingOrMask;
    }
    return orig;
}

- (unsigned int)tagDiscoveryConfig {
    unsigned int orig = %orig;
    if (gExtendedPollingArmed && orig != 0) {
        return orig | gExtendedDiscoveryOrMask;
    }
    return orig;
}

%end

%hook NFACDriverWrapper

- (void)setPollingConfig:(unsigned int)pollingMask tagNotificationConfig:(unsigned short)tagNtfMask {
    if (gExtendedPollingArmed) {
        pollingMask |= gExtendedPollingOrMask;
        tagNtfMask  |= gExtendedDiscoveryOrMask;
    }
    %orig(pollingMask, tagNtfMask);
}

%end

// Compatibility guard for co-loaded AemuloNFCD.dylib on iOS 17.2.1:
// AemuloNFCD's _old_aemulo_nfservicewhitelistchecker_sessionTimeLimit is NULL (0x0),
// which causes SIGSEGV in nfcd whenever any non-Aemulo client opens an NFReaderSession.
%hook NFServiceWhitelistChecker

- (double)sessionTimeLimit {
    id obj = (id)self;
    SEL clientSel = sel_registerName("clientName");
    NSString *name = nil;
    if ([obj respondsToSelector:clientSel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        name = [obj performSelector:clientSel];
#pragma clang diagnostic pop
    }
    if ([name isKindOfClass:[NSString class]]) {
        if ([name isEqualToString:@"Aemulo"] ||
            [name isEqualToString:@"nfcforge"] ||
            [name isEqualToString:@"NFCForge"] ||
            [name isEqualToString:@"com.nfcforge.app"]) {
            return DBL_MAX;
        }
    }
    if (!isImageLoadedMatching("AemuloNFCD.dylib")) {
        return %orig;
    }
    SEL intSel = sel_registerName("internalAccess");
    if ([obj respondsToSelector:intSel]) {
        BOOL isInternal = ((BOOL (*)(id, SEL))objc_msgSend)(obj, intSel);
        if (isInternal) return 0.0;
    }
    return 60.0;
}

%end

// ============================================================================
// Constructor: build combined XPC protocol (100% pure ObjC, zero C hooks)
// ============================================================================

%ctor {
    gLog = os_log_create("com.nfcforge.nfcd", "extension");
    os_log(gLog, "[NFCForgeNFCD] Initializing inside nfcd (pid=%d)", getpid());

    Protocol *hwProto = objc_getProtocol("NFHardwareManagerInterface");
    Protocol *extProto = @protocol(NFCForgeDaemonExtension);
    if (hwProto && extProto) {
        Protocol *combined = objc_allocateProtocol("NFCForgeCombinedHWManagerProtocol");
        if (combined) {
            protocol_addProtocol(combined, hwProto);
            protocol_addProtocol(combined, extProto);
            objc_registerProtocol(combined);
            gCombinedHWProtocol = combined;
        }
        Class hwMgrCls = objc_getClass("_NFHardwareManager");
        if (hwMgrCls) {
            class_addProtocol(hwMgrCls, extProto);
        }
    }
}
