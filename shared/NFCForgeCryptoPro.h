// Pure-C cryptographic extensions for NFCForge:
// - SHA-256 (FIPS 180-4)
// - AES-128 / AES-256 (FIPS 197) + CBC + AES-CMAC (RFC 4493)
// - 256-bit Elliptic Curve arithmetic (NIST P-256 paramId=12 & BrainpoolP256r1 paramId=13)
// - ICAO 9303 PACE-ECDH-GM (Generic Mapping) + AES Secure Messaging
// - EF.SOD LDSSecurityObject hash integrity verifier & DG15 key descriptor
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// 1. SHA-256 & AES-128 / AES-256 / AES-CMAC
// ============================================================================

void nfc_sha256(const uint8_t *data, size_t len, uint8_t out32[32]);

void nfc_aes_encrypt_block(const uint8_t *key, size_t keyLen, const uint8_t in[16], uint8_t out[16]);
void nfc_aes_decrypt_block(const uint8_t *key, size_t keyLen, const uint8_t in[16], uint8_t out[16]);
int  nfc_aes_cbc_encrypt(const uint8_t *key, size_t keyLen, const uint8_t iv[16],
                         const uint8_t *in, size_t len, uint8_t *out);
int  nfc_aes_cbc_decrypt(const uint8_t *key, size_t keyLen, const uint8_t iv[16],
                         const uint8_t *in, size_t len, uint8_t *out);
void nfc_aes_cmac(const uint8_t *key, size_t keyLen, const uint8_t *msg, size_t len, uint8_t mac16[16]);

// ============================================================================
// 2. 256-bit Elliptic Curves for PACE (paramId 12 = NIST P-256, 13 = BrainpoolP256r1)
// ============================================================================

typedef enum {
    NFC_EC_P256          = 12, // NIST P-256 / secp256r1
    NFC_EC_BRAINPOOL256R1 = 13 // brainpoolP256r1
} nfc_ec_curve_id_t;

// Uncompressed EC point: 0x04 || X(32B BE) || Y(32B BE) = 65 bytes
bool nfc_ec_get_generator(nfc_ec_curve_id_t curve, uint8_t out65[65]);
bool nfc_ec_point_mul(nfc_ec_curve_id_t curve, const uint8_t scalar32[32],
                      const uint8_t point65[65], uint8_t out65[65]);
bool nfc_ec_point_add(nfc_ec_curve_id_t curve, const uint8_t p65[65],
                      const uint8_t q65[65], uint8_t out65[65]);

// ============================================================================
// 3. ICAO 9303 PACE-ECDH-GM & AES Secure Messaging
// ============================================================================

typedef struct {
    uint8_t oid[12];
    size_t  oidLen;
    uint8_t cipherKeyLen; // 16 (AES-128) or 32 (AES-256)
    int     paramId;      // 12 (NIST P-256) or 13 (BrainpoolP256r1)
    char    name[40];
} nfc_pace_info_t;

// Parse EF.CardAccess to find a supported PACE-ECDH-GM-AES-128/256 entry with paramId 12 or 13
bool nfc_icao_parse_pace_info(const uint8_t *cardAccess, size_t len, nfc_pace_info_t *out);

// Derive K_pi = KDF_pi(MRZ_info) for PACE
bool nfc_pace_derive_kpi(const char *docNo, const char *dobYYMMDD, const char *expYYMMDD,
                         size_t keyLen, uint8_t *outKey);

// PACE Generic Mapping: G' = [s]G + [privA]Pub_IC
bool nfc_pace_gm_map_generator(nfc_ec_curve_id_t curve,
                               const uint8_t *sBytes, size_t sLen,
                               const uint8_t privA32[32],
                               const uint8_t pubChip65[65],
                               uint8_t outMappedG65[65]);

typedef struct {
    uint8_t ksEnc[32];
    uint8_t ksMac[32];
    size_t  keyLen;   // 16 or 32
    uint8_t ssc[16];  // 128-bit big-endian Send Sequence Counter
    bool    active;
} nfc_aes_sm_session_t;

// Derive AES-SM session keys from shared ECDH X-coordinate (32B) and compute 8-byte auth tokens T_IFD & T_IC
bool nfc_pace_derive_session(const nfc_pace_info_t *info,
                             const uint8_t sharedX32[32],
                             const uint8_t pubIFD65[65],
                             const uint8_t pubIC65[65],
                             nfc_aes_sm_session_t *sess,
                             uint8_t outTokenIFD8[8],
                             uint8_t outExpectedTokenIC8[8]);

// AES-SM APDU wrap & response unwrap (ICAO 9303 Part 11 Section 9.8)
int nfc_aes_sm_wrap_apdu(nfc_aes_sm_session_t *sess,
                         uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                         const uint8_t *data, size_t dataLen,
                         bool hasLe, uint8_t le,
                         uint8_t *outApdu, size_t outCap);

int nfc_aes_sm_unwrap_response(nfc_aes_sm_session_t *sess,
                               const uint8_t *resp, size_t respLen,
                               uint8_t *outData, size_t outCap,
                               uint16_t *outInnerSW);

// ============================================================================
// 4. EF.SOD LDSSecurityObject Hash Integrity Verifier & DG15 Key Inspector
// ============================================================================

typedef struct {
    int            dgNum;   // 1, 2, 11, 12, 15...
    const uint8_t *data;
    size_t         len;
} nfc_dg_blob_t;

typedef struct {
    char hashAlg[16];  // "SHA-256" or "SHA-1"
    int  totalInSOD;   // Number of DG hashes declared in EF.SOD
    int  checked;      // Number of provided DGs found in EF.SOD
    int  matched;      // Number of provided DGs whose hash matched
    char detail[256];  // e.g. "DG1 ✓, DG2 ✓, DG11 ✓, DG12 ✓"
} nfc_sod_verify_result_t;

bool nfc_icao_verify_sod(const uint8_t *sod, size_t sodLen,
                         const nfc_dg_blob_t *dgs, size_t dgCount,
                         nfc_sod_verify_result_t *out);

void nfc_icao_describe_dg15(const uint8_t *dg15, size_t dg15Len, char *out, size_t outCap);

#ifdef __cplusplus
}
#endif
