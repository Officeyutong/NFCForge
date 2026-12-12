// Pure-C cryptographic & protocol parser core for ICAO 9303 ePassport (BAC + Secure Messaging),
// EMV/PBOC bank cards, China T-Union transit cards, FeliCa Suica/Octopus, and NTAG version decoding.
#pragma once

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// 1. Low-level Crypto Primitives (SHA-1, DES, 2-key 3DES-CBC, ISO 9797-1 Alg 3)
// ============================================================================

void nfc_sha1(const uint8_t *data, size_t len, uint8_t out20[20]);
void nfc_des_adjust_parity(uint8_t *key, size_t len);
int  nfc_3des_cbc_encrypt(const uint8_t key16[16], const uint8_t iv8[8],
                          const uint8_t *in, size_t len, uint8_t *out);
int  nfc_3des_cbc_decrypt(const uint8_t key16[16], const uint8_t iv8[8],
                          const uint8_t *in, size_t len, uint8_t *out);
size_t nfc_iso9797_pad_m2(const uint8_t *in, size_t len, uint8_t *out, size_t outCap);
int    nfc_iso9797_unpad_m2(const uint8_t *in, size_t len);
void   nfc_retail_mac(const uint8_t key16[16], const uint8_t *data, size_t len, uint8_t mac8[8]);

// ============================================================================
// 2. ICAO 9303 MRZ & BAC Session Engine
// ============================================================================

char nfc_icao_check_digit(const char *str, size_t len);

// Parse raw MRZ text (2-line TD3, 3-line TD1, or single line) into docNo, dob(YYMMDD), exp(YYMMDD)
bool nfc_icao_parse_mrz_input(const char *rawInput,
                              char *docOut, size_t docCap,
                              char *dobOut, size_t dobCap,
                              char *expOut, size_t expCap);

// Build MRZ_information string ("DOC<CD><DOB><CD><EXP><CD>") and derive K_enc & K_mac
bool nfc_bac_derive_document_keys(const char *docNo, const char *dobYYMMDD, const char *expYYMMDD,
                                  uint8_t kEnc[16], uint8_t kMac[16]);

typedef struct {
    uint8_t ksEnc[16];
    uint8_t ksMac[16];
    uint8_t ssc[8];
    bool    active;
} nfc_bac_session_t;

// Build 46-byte MUTUAL AUTHENTICATE APDU (00 82 00 00 28 <E_IFD:32> <M_IFD:8> 28)
int nfc_bac_build_mutual_auth(const uint8_t kEnc[16], const uint8_t kMac[16],
                              const uint8_t rndIC[8], const uint8_t rndIFD[8], const uint8_t kIFD[16],
                              uint8_t outApdu[46]);

// Verify 40-byte MUTUAL AUTHENTICATE response payload (without SW) and populate session keys + SSC
bool nfc_bac_complete_mutual_auth(const uint8_t kEnc[16], const uint8_t kMac[16],
                                  const uint8_t rndIC[8], const uint8_t rndIFD[8], const uint8_t kIFD[16],
                                  const uint8_t resp40[40],
                                  nfc_bac_session_t *session);

// Wrap a plain short ISO 7816-4 APDU into Secure Messaging (0C ...) APDU
int nfc_bac_wrap_apdu(nfc_bac_session_t *session,
                      uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                      const uint8_t *data, size_t dataLen,
                      bool hasLe, uint8_t le,
                      uint8_t *outApdu, size_t outCap);

// Unwrap a Secure Messaging response (excluding outer SW1/SW2) -> decrypted data & inner SW
int nfc_bac_unwrap_response(nfc_bac_session_t *session,
                            const uint8_t *resp, size_t respLen,
                            uint8_t *outData, size_t outCap,
                            uint16_t *outInnerSW);

// ============================================================================
// 3. BER-TLV & ICAO 9303 Data Group Parsers (CardAccess, COM, DG1, DG2, DG11/12)
// ============================================================================

typedef struct {
    uint32_t tag;
    size_t   headerLen;
    size_t   valueLen;
    const uint8_t *raw;
    const uint8_t *value;
} nfc_tlv_t;

// Parse one BER-TLV at buf[0..len). Returns total bytes consumed (headerLen+valueLen), or -1 on error.
int nfc_tlv_next(const uint8_t *buf, size_t len, nfc_tlv_t *out);

// Decode EF.CardAccess (011C) OIDs into human-readable summary string (PACE / CA / AA protocols)
int nfc_icao_parse_card_access(const uint8_t *data, size_t len, char *out, size_t outCap);

// Decode EF.COM (011E) tag list into human-readable list of present DGs (e.g. "DG1, DG2, DG11, DG12")
int nfc_icao_parse_com(const uint8_t *data, size_t len, char *out, size_t outCap);

typedef struct {
    char docType[8];
    char issuingState[8];
    char surname[64];
    char givenNames[64];
    char docNumber[32];
    char nationality[8];
    char birthDate[16];     // YYYY-MM-DD
    char sex[8];
    char expiryDate[16];    // YYYY-MM-DD
    char optionalData[32];
    char rawMRZ[128];
} nfc_icao_dg1_t;

bool nfc_icao_parse_dg1(const uint8_t *data, size_t len, nfc_icao_dg1_t *out);

// Locate embedded JPEG (FF D8 FF) or JPEG2000 (0000000C6A502020 / FF4FFF51) portrait inside DG2
bool nfc_icao_extract_dg2_image(const uint8_t *data, size_t len,
                                const uint8_t **outImgPtr, size_t *outImgLen,
                                char *outFmt, size_t outFmtCap);

// ============================================================================
// 4. Smartcard Parsers: EMV/PBOC, China T-Union Transit, FeliCa Suica/Octopus, NTAG
// ============================================================================

// Decode BCD digits (e.g. Track 2 / PAN / date) into ASCII string; stops at 0xF nibble
int nfc_bcd_to_str(const uint8_t *bcd, size_t len, char *out, size_t outCap);

// Parse China T-Union / PBOC transit transaction record (23 bytes) into Chinese summary line
bool nfc_pboc_parse_transit_log(const uint8_t *rec, size_t len, char *out, size_t outCap);

// Parse FeliCa Suica/PASMO/ICOCA 16-byte service 0x090F block into balance(JPY) and summary line
bool nfc_felica_parse_suica_block(const uint8_t blk[16], int *outBalanceJPY, char *outLine, size_t outCap);

// Decode NTAG/Ultralight 8-byte GET_VERSION response into exact model string
void nfc_ntag_describe_version(const uint8_t ver[8], char *out, size_t outCap);

#ifdef __cplusplus
}
#endif
