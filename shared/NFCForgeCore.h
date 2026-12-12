// Pure C portable NFC protocol parsers, encoders, and validators
// Shared across NFCForgeNFCD, nfcforge CLI, and NFCForge.app
#pragma once

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// Hex Utilities
// ============================================================================

// Decodes hex string (ignores spaces, ':', '-'). Returns decoded byte count or -1 on error.
int nfc_hex_decode(const char *hex, uint8_t *out, size_t max_out);

// Encodes bytes to uppercase hex string (null-terminated). Returns length written (excluding NUL) or -1.
int nfc_hex_encode(const uint8_t *data, size_t len, bool spaced, char *out, size_t max_out);

// ============================================================================
// NDEF Encoder & Decoder (NFC Forum NDEF 1.0 + RTD URI/Text/MIME/Wi-Fi WSC)
// ============================================================================

typedef enum {
    NFC_TNF_EMPTY         = 0x00,
    NFC_TNF_WELL_KNOWN    = 0x01,
    NFC_TNF_MIME_MEDIA    = 0x02,
    NFC_TNF_ABSOLUTE_URI  = 0x03,
    NFC_TNF_EXTERNAL      = 0x04,
    NFC_TNF_UNKNOWN       = 0x05,
    NFC_TNF_UNCHANGED     = 0x06,
} nfc_ndef_tnf_t;

typedef struct {
    uint8_t tnf;
    bool mb;
    bool me;
    bool cf;
    bool sr;
    bool il;
    const uint8_t *type;
    uint8_t type_len;
    const uint8_t *id;
    uint8_t id_len;
    const uint8_t *payload;
    uint32_t payload_len;
} nfc_ndef_record_view_t;

// Encodes a single NDEF URI record (automatically compresses standard NFC Forum URI prefixes 0x01..0x23).
// Returns total encoded NDEF message bytes, or -1 on error.
int nfc_ndef_encode_uri(const char *uri, uint8_t *out, size_t max_out);

// Encodes a single NDEF Text record (UTF-8, e.g. lang="en"). Returns bytes written or -1.
int nfc_ndef_encode_text(const char *text, const char *lang, uint8_t *out, size_t max_out);

// Encodes a single NDEF MIME Media record. Returns bytes written or -1.
int nfc_ndef_encode_mime(const char *mime_type, const uint8_t *payload, size_t payload_len, uint8_t *out, size_t max_out);

// Encodes a single NDEF Wi-Fi Simple Config (application/vnd.wfa.wsc) credential record.
// auth_type: 0x0001=Open, 0x0020=WPA2-Personal; enc_type: 0x0001=None, 0x0008=AES.
int nfc_ndef_encode_wifi(const char *ssid, const char *password, uint16_t auth_type, uint16_t enc_type, uint8_t *out, size_t max_out);

// Parses an NDEF message into record views. Returns number of records parsed, or -1 on malformed input.
int nfc_ndef_parse(const uint8_t *msg, size_t msg_len, nfc_ndef_record_view_t *records, size_t max_records);

// Formats a parsed NDEF record into human-readable UTF-8 summary. Returns bytes written.
int nfc_ndef_describe_record(const nfc_ndef_record_view_t *rec, char *out, size_t max_out);

// ============================================================================
// ISO 7816-4 APDU & SW1/SW2 Helpers
// ============================================================================

// Returns a static human-readable description for an ISO 7816-4 status word (SW1 << 8 | SW2).
const char *nfc_iso7816_sw_string(uint16_t sw);

// Builds a SELECT BY NAME (00 A4 04 00 Lc <AID> 00) APDU. Returns length or -1.
int nfc_iso7816_build_select_aid(const uint8_t *aid, size_t aid_len, uint8_t *out, size_t max_out);

// ============================================================================
// Apple ECP 1.0 & ECP 2.0 Polling Frame Decoder
// ============================================================================

// Decodes a raw Apple ECP polling frame (starts with 0x6A 0x01 or 0x6A 0x02) into human-readable summary.
// Returns true if recognized as valid ECP frame, false otherwise.
bool nfc_ecp_decode(const uint8_t *frame, size_t len, char *out, size_t max_out);

// ============================================================================
// MIFARE Classic Utilities
// ============================================================================

// Number of built-in standard MIFARE Classic 6-byte keys (factory / NDEF / MAD / transit common keys).
size_t nfc_mifare_default_key_count(void);
const uint8_t *nfc_mifare_default_key_at(size_t index);

// Validates MIFARE Classic sector trailer access bits (bytes 6,7,8 of trailer block).
// Returns true if complement bits match (valid trailer), false if corrupted.
bool nfc_mifare_validate_access_bits(const uint8_t trailer[16], uint8_t out_c1[4], uint8_t out_c2[4], uint8_t out_c3[4]);

// Builds a safe 16-byte MIFARE Classic Block 0 with auto-computed BCC0 (uid0^uid1^uid2^uid3).
// If existing_block0 is non-NULL, preserves its manufacturer bytes [8..15]; otherwise uses standard defaults.
bool nfc_mifare_build_block0(const uint8_t uid4[4], uint8_t sak, const uint8_t atqa[2],
                             const uint8_t *existing_block0, uint8_t out_block0[16]);

// Validates Block 0 BCC0 checksum (returns true iff block0[4] == block0[0]^block0[1]^block0[2]^block0[3]).
bool nfc_mifare_validate_block0(const uint8_t block0[16]);

// Builds NTAG / Ultralight 7-byte UID pages 0, 1, and page 2 (with BCC0, BCC1, internal=0x48, lock=00 00).
bool nfc_ntag_build_uid_pages(const uint8_t uid7[7], uint8_t out_page0[4], uint8_t out_page1[4], uint8_t out_page2[4]);

// ============================================================================
// NCI Listen-Mode Parameter Validation
// ============================================================================

bool nfc_validate_listen_type_a(const uint8_t *uid, size_t uid_len);
bool nfc_validate_listen_type_b(const uint8_t *pupi, size_t pupi_len, const uint8_t *app_data, size_t app_len);
bool nfc_validate_listen_type_f(const uint8_t *idm, size_t idm_len, const uint8_t *sys_code, size_t sys_len);

#ifdef __cplusplus
}
#endif
