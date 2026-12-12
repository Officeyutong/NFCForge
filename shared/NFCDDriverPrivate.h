// Verified C driver & libNFC_Comet prototypes for iPhone14,5 iOS 17.2.1 (21C66)
// Provenance:
//   - /usr/libexec/nfcd (v342.4.1, MD5 c4142e3ce273fcd707a4dd0acc2bce8b)
//   - /usr/lib/libPN548_API.dylib (arm64e dyld_shared_cache dump @ 0x203f8b000)
//   - /usr/lib/libNFC_Comet.dylib (MW Version 5.1_R2.20, dump @ 0x2070fd000)
#pragma once

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// Provenance-tagged build offsets (resolved dynamically where possible)
// ============================================================================

// Verified from NFDriverWrapper ivar encoding `{_NFDriver=i**BBBBBiiiBB{?=ii[10[17C]]QBB}^vBB}`
// AND libPN548_API.dylib ARM64 disassembly at 0x203fc06b4 & 0x203fc4070:
//   _NFDriver + 0xF8 (248) -> void *internalCtx
//   internalCtx + 0x00     -> void *phLibNfcDriverHandle
//   internalCtx + 0xB0     -> dispatch_queue_t driverQueue
#define NFDRIVER_OFFSET_INTERNAL_CTX       0xF8u
#define NFDRIVER_INTERNAL_OFFSET_COMET_HDL 0x00u
#define NFDRIVER_INTERNAL_OFFSET_QUEUE     0xB0u

// Polling mask flags (verified in libPN548_API.dylib @ 0x203fae734 & _NFReaderSession @ 0x10018a350)
typedef enum {
    NFDriverPollTech_TypeA      = (1u << 0),  // 0x0001
    NFDriverPollTech_TypeB      = (1u << 1),  // 0x0002
    NFDriverPollTech_FeliCa     = (1u << 2),  // 0x0004
    NFDriverPollTech_ISO15693   = (1u << 3),  // 0x0008
    NFDriverPollTech_VAS_ECP    = (1u << 4),  // 0x0010
    NFDriverPollTech_CustomECP  = (1u << 11), // 0x0800
    NFDriverPollTech_FrameRF    = (1u << 12), // 0x1000 (Raw RF Frame Interface)
} NFDriverPollTechFlags;

// Tag discovery notification bitfield (verified from NFRoutingConfig._tagDiscoveryConfig ivar)
typedef struct {
    uint16_t MiFareStd   : 1; // bit 0  (0x0001) - MIFARE Classic 1K/2K/4K/Mini
    uint16_t MiFareUL    : 1; // bit 1  (0x0002) - MIFARE Ultralight / NTAG
    uint16_t Desfire     : 1; // bit 2  (0x0004) - MIFARE DESFire
    uint16_t Felica      : 1; // bit 3  (0x0008) - FeliCa
    uint16_t ISO14443_4A : 1; // bit 4  (0x0010) - ISO 14443-4 Type A
    uint16_t ISO14443_4B : 1; // bit 5  (0x0020) - ISO 14443-4 Type B
    uint16_t ISO14443_3B : 1; // bit 6  (0x0040) - ISO 14443-3 Type B
    uint16_t ISO15693    : 1; // bit 7  (0x0080) - ISO 15693 / Type V
    uint16_t NFCIP       : 1; // bit 8  (0x0100) - P2P / NFC-DEP
    uint16_t Kovio       : 1; // bit 9  (0x0200) - Kovio Barcode
    uint16_t Jewel       : 1; // bit 10 (0x0400) - Jewel / Topaz (Type 1)
    uint16_t Silent1     : 1; // bit 11 (0x0800)
    uint16_t Silent2     : 1; // bit 12 (0x1000)
    uint16_t Silent3     : 1; // bit 13 (0x2000)
    uint16_t reserved    : 2;
} NFDriverTagDiscoveryNtfBits;

#define NFDRIVER_DISCOVERY_ALL_STANDARD  0x00FFu
#define NFDRIVER_DISCOVERY_ALL_EXTENDED  0x07FFu

// ============================================================================
// libPN548_API.dylib C prototypes (resolved dynamically via dlsym at runtime)
// ============================================================================

typedef int      (*fn_NFDriverSetPollingConfig)(void *driver, uint32_t pollingMask, uint16_t tagNtfMask);
typedef int      (*fn_NFDriverSetPollingProfile)(void *driver, uint32_t profile);
typedef int      (*fn_NFDriverContinuousWave)(void *driver, bool enable, bool freqSweep);
typedef int      (*fn_NFDriverSetTypeATagDataRate)(void *driver, uint32_t rate);
typedef int      (*fn_NFDriverISO15693SetDataRate)(void *driver, void *tagHandle, uint32_t rate, uint32_t t1);
typedef int      (*fn_NFDriverSetReaderModeRFGain)(void *driver, const uint8_t *gainBytes, uint32_t length);
typedef int      (*fn_NFDriverAntennaSelfTest)(void *driver, void *outResult, uint32_t *outLen);
typedef int      (*fn_NFDriverRestartDiscovery)(void *driver);
typedef int      (*fn_NFDriverGetSWIOTemperature)(void *driver, double *outTemp);
typedef int      (*fn_NFDriverReadDieID)(void *driver, uint8_t *outBuf, uint32_t *inOutLen);

// ============================================================================
// libNFC_Comet.dylib phLibNfc_* C prototypes & structs
// Verified against libNFC_Comet.dylib @ 0x207110e8c..0x2071110a4 & 0x20711a0f8
// ============================================================================

#define NFCSTATUS_SUCCESS 0x0000u
#define NFCSTATUS_PENDING 0x000Du

typedef enum {
    NFCometCETech_TypeA = 1u,
    NFCometCETech_TypeB = 2u,
    NFCometCETech_TypeF = 4u,
} NFCometCETechType;

#pragma pack(push, 1)
typedef struct {
    uint32_t reserved0;        // +0x00
    uint32_t techType;         // +0x04: 1=ListenA, 2=ListenB, 4=ListenF
    union {
        struct {
            uint8_t enable;    // +0x08: 1 = enable
            uint8_t uid[10];   // +0x09..+0x12: LA_NFCID1 (4..10 bytes)
            uint8_t uidLen;    // +0x13: validated 4 <= uidLen <= 10
        } typeA;
        struct {
            uint8_t enable;    // +0x08
            uint8_t pupi[4];   // +0x09..+0x0C: LB_NFCID0
            uint8_t appData[4];// +0x0D..+0x10: LB_APPLICATION_DATA
            uint8_t sensbFlag; // +0x11: bit0 -> LB_SENSB_INFO bit0
            uint8_t hiLayer;   // +0x12
            uint8_t adcBits;   // +0x13: bits[1:2] of LB_ADC_FO
            uint8_t foBit;     // +0x14: bit[0] of LB_ADC_FO
            uint8_t sfgi;      // +0x15
            uint8_t maxBitrate;// +0x16
        } typeB;
        struct {
            uint8_t enable;    // +0x08
            uint8_t idm[8];    // +0x09..+0x10: LF_T3T IDm (8 bytes)
            uint8_t pad[5];    // +0x11..+0x15
            uint8_t pmmTail[6];// +0x16..+0x1B: PMm tail bytes (preceded by 0xFEFE)
            uint8_t sysCode[2];// +0x1C..+0x1D: System Code (0x0000 -> 0xFFFF)
        } typeF;
        uint8_t raw[64];
    } cfg;
} NFCometCEConfigParams;
#pragma pack(pop)

// Verified from libNFC_Comet.dylib @ 0xc318 / 0x16c18 / 0x4017c:
//   x0 = pDriverHandle (opaque handle e.g. 0x1), x1 = pContext, w2 = wStatus (uint16_t)
typedef void (*pphLibNfc_RspCb_t)(void *pDriverHandle, void *pContext, uint16_t wStatus);

typedef uint16_t (*fn_phLibNfc_Mgt_SetCE_ConfigParams)(
    void *pDriverHandle,
    NFCometCEConfigParams *pConfig,
    pphLibNfc_RspCb_t pConfigRspCb,
    void *pContext
);

typedef uint16_t (*fn_phLibNfc_Mgt_ConfigRoutingTable)(
    void *pDriverHandle,
    uint8_t bNumEntries,
    const void *pRoutingEntries,
    pphLibNfc_RspCb_t pConfigRspCb,
    void *pContext
);

typedef const char *(*fn_phLibNfc_Mgt_GetMwVersionStr)(void);

#ifdef __cplusplus
}
#endif
