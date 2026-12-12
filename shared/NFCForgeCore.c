#include "NFCForgeCore.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

// ============================================================================
// Hex Utilities
// ============================================================================

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

int nfc_hex_decode(const char *hex, uint8_t *out, size_t max_out) {
    if (!hex || !out) return -1;
    // Allow optional "0x" prefix
    if (hex[0] == '0' && (hex[1] == 'x' || hex[1] == 'X')) {
        hex += 2;
    }
    // Pass 1: validate entire string atomically before writing output
    size_t nibbles = 0;
    for (const char *p = hex; *p; p++) {
        if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == ':' || *p == '-') {
            continue;
        }
        if (hex_nibble(*p) < 0) return -1;
        nibbles++;
    }
    if ((nibbles & 1u) != 0 || (nibbles / 2) > max_out) return -1;

    // Pass 2: decode cleanly
    size_t count = 0;
    int hi = -1;
    for (const char *p = hex; *p; p++) {
        if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == ':' || *p == '-') {
            continue;
        }
        int v = hex_nibble(*p);
        if (hi < 0) {
            hi = v;
        } else {
            out[count++] = (uint8_t)((hi << 4) | v);
            hi = -1;
        }
    }
    return (int)count;
}

int nfc_hex_encode(const uint8_t *data, size_t len, bool spaced, char *out, size_t max_out) {
    if (!out || max_out == 0) return -1;
    if (len == 0) {
        out[0] = '\0';
        return 0;
    }
    if (!data) return -1;
    static const char kHex[] = "0123456789ABCDEF";
    size_t pos = 0;
    for (size_t i = 0; i < len; i++) {
        size_t need = (spaced && i > 0) ? 3 : 2;
        if (pos + need + 1 > max_out) return -1;
        if (spaced && i > 0) out[pos++] = ' ';
        out[pos++] = kHex[(data[i] >> 4) & 0xF];
        out[pos++] = kHex[data[i] & 0xF];
    }
    out[pos] = '\0';
    return (int)pos;
}

// ============================================================================
// NDEF URI Prefix Table (NFC Forum RTD-URI 1.0)
// ============================================================================

static const char * const kUriPrefixes[] = {
    "",                         // 0x00
    "http://www.",              // 0x01
    "https://www.",             // 0x02
    "http://",                  // 0x03
    "https://",                 // 0x04
    "tel:",                     // 0x05
    "mailto:",                  // 0x06
    "ftp://anonymous:anonymous@", // 0x07
    "ftp://ftp.",               // 0x08
    "ftps://",                  // 0x09
    "sftp://",                  // 0x0A
    "smb://",                   // 0x0B
    "nfs://",                   // 0x0C
    "ftp://",                   // 0x0D
    "dav://",                   // 0x0E
    "news:",                    // 0x0F
    "telnet://",                // 0x10
    "imap:",                    // 0x11
    "rtsp://",                  // 0x12
    "urn:",                     // 0x13
    "pop:",                     // 0x14
    "sip:",                     // 0x15
    "sips:",                    // 0x16
    "tftp:",                    // 0x17
    "btspp://",                 // 0x18
    "btl2cap://",               // 0x19
    "btgoep://",                // 0x1A
    "tcpobex://",               // 0x1B
    "irdaobex://",              // 0x1C
    "file://",                  // 0x1D
    "urn:epc:id:",              // 0x1E
    "urn:epc:tag:",             // 0x1F
    "urn:epc:pat:",             // 0x20
    "urn:epc:raw:",             // 0x21
    "urn:epc:",                 // 0x22
    "urn:nfc:",                 // 0x23
};
static const size_t kUriPrefixCount = sizeof(kUriPrefixes) / sizeof(kUriPrefixes[0]);

static int ndef_write_single_record(uint8_t tnf,
                                    const uint8_t *type, size_t type_len,
                                    const uint8_t *payload, size_t payload_len,
                                    uint8_t *out, size_t max_out) {
    if (!out || type_len > 255) return -1;
    bool sr = (payload_len <= 255);
    size_t hdr_len = 2 + (sr ? 1 : 4) + type_len;
    if (hdr_len + payload_len > max_out) return -1;

    size_t pos = 0;
    uint8_t flags = (uint8_t)(0x80 | 0x40 | (sr ? 0x10 : 0x00) | (tnf & 0x07)); // MB=1, ME=1
    out[pos++] = flags;
    out[pos++] = (uint8_t)type_len;
    if (sr) {
        out[pos++] = (uint8_t)payload_len;
    } else {
        out[pos++] = (uint8_t)((payload_len >> 24) & 0xFF);
        out[pos++] = (uint8_t)((payload_len >> 16) & 0xFF);
        out[pos++] = (uint8_t)((payload_len >> 8) & 0xFF);
        out[pos++] = (uint8_t)(payload_len & 0xFF);
    }
    if (type_len > 0 && type) {
        memcpy(out + pos, type, type_len);
        pos += type_len;
    }
    if (payload_len > 0 && payload) {
        memcpy(out + pos, payload, payload_len);
        pos += payload_len;
    }
    return (int)pos;
}

int nfc_ndef_encode_uri(const char *uri, uint8_t *out, size_t max_out) {
    if (!uri || !out) return -1;
    uint8_t code = 0x00;
    size_t best_len = 0;
    for (size_t i = 1; i < kUriPrefixCount; i++) {
        size_t plen = strlen(kUriPrefixes[i]);
        if (plen > best_len && strncmp(uri, kUriPrefixes[i], plen) == 0) {
            code = (uint8_t)i;
            best_len = plen;
        }
    }
    const char *rest = uri + best_len;
    size_t rest_len = strlen(rest);
    size_t payload_len = 1 + rest_len;
    if (payload_len > 4096) return -1;

    uint8_t payload[4096];
    payload[0] = code;
    if (rest_len > 0) memcpy(payload + 1, rest, rest_len);
    const uint8_t type_u = 'U';
    return ndef_write_single_record(NFC_TNF_WELL_KNOWN, &type_u, 1, payload, payload_len, out, max_out);
}

int nfc_ndef_encode_text(const char *text, const char *lang, uint8_t *out, size_t max_out) {
    if (!text || !out) return -1;
    if (!lang || !lang[0]) lang = "en";
    size_t lang_len = strlen(lang);
    size_t text_len = strlen(text);
    if (lang_len > 63 || 1 + lang_len + text_len > 4096) return -1;

    uint8_t payload[4096];
    payload[0] = (uint8_t)(lang_len & 0x3F); // bit7=0 -> UTF-8
    memcpy(payload + 1, lang, lang_len);
    memcpy(payload + 1 + lang_len, text, text_len);
    const uint8_t type_t = 'T';
    return ndef_write_single_record(NFC_TNF_WELL_KNOWN, &type_t, 1, payload, 1 + lang_len + text_len, out, max_out);
}

int nfc_ndef_encode_mime(const char *mime_type, const uint8_t *payload, size_t payload_len, uint8_t *out, size_t max_out) {
    if (!mime_type || !mime_type[0] || !out) return -1;
    return ndef_write_single_record(NFC_TNF_MIME_MEDIA, (const uint8_t *)mime_type, strlen(mime_type), payload, payload_len, out, max_out);
}

static size_t wsc_put_tlv(uint8_t *buf, size_t pos, size_t max_len, uint16_t tag, const void *val, uint16_t vlen) {
    if (pos + 4 + vlen > max_len) return 0;
    buf[pos++] = (uint8_t)(tag >> 8);
    buf[pos++] = (uint8_t)(tag & 0xFF);
    buf[pos++] = (uint8_t)(vlen >> 8);
    buf[pos++] = (uint8_t)(vlen & 0xFF);
    if (vlen > 0 && val) {
        memcpy(buf + pos, val, vlen);
        pos += vlen;
    }
    return pos;
}

int nfc_ndef_encode_wifi(const char *ssid, const char *password, uint16_t auth_type, uint16_t enc_type, uint8_t *out, size_t max_out) {
    if (!ssid || !ssid[0] || !out) return -1;
    if (!password) password = "";
    size_t ssid_len = strlen(ssid);
    size_t pass_len = strlen(password);
    if (ssid_len > 32 || pass_len > 64) return -1;

    uint8_t cred[256];
    size_t cpos = 0;
    uint8_t net_idx = 0x01;
    uint8_t auth_be[2] = { (uint8_t)(auth_type >> 8), (uint8_t)(auth_type & 0xFF) };
    uint8_t enc_be[2]  = { (uint8_t)(enc_type >> 8),  (uint8_t)(enc_type & 0xFF) };
    uint8_t mac_all[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };

    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x1026, &net_idx, 1);         // Network Index
    if (!cpos) return -1;
    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x1045, ssid, (uint16_t)ssid_len); // SSID
    if (!cpos) return -1;
    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x1003, auth_be, 2);          // Auth Type
    if (!cpos) return -1;
    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x100F, enc_be, 2);           // Encryption Type
    if (!cpos) return -1;
    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x1027, password, (uint16_t)pass_len); // Network Key
    if (!cpos) return -1;
    cpos = wsc_put_tlv(cred, cpos, sizeof(cred), 0x1020, mac_all, 6);          // MAC Address
    if (!cpos) return -1;

    uint8_t wsc[300];
    size_t wpos = wsc_put_tlv(wsc, 0, sizeof(wsc), 0x100E, cred, (uint16_t)cpos); // Credential container
    if (!wpos) return -1;
    return nfc_ndef_encode_mime("application/vnd.wfa.wsc", wsc, wpos, out, max_out);
}

int nfc_ndef_parse(const uint8_t *msg, size_t msg_len, nfc_ndef_record_view_t *records, size_t max_records) {
    if (!msg || !records || max_records == 0 || msg_len < 3) return -1;
    size_t pos = 0;
    size_t count = 0;

    while (pos < msg_len) {
        if (count >= max_records) return -1;
        if (pos + 2 > msg_len) return -1;

        uint8_t hdr = msg[pos++];
        nfc_ndef_record_view_t r;
        memset(&r, 0, sizeof(r));
        r.mb = (hdr & 0x80) != 0;
        r.me = (hdr & 0x40) != 0;
        r.cf = (hdr & 0x20) != 0;
        r.sr = (hdr & 0x10) != 0;
        r.il = (hdr & 0x08) != 0;
        r.tnf = hdr & 0x07;

        if (count == 0 && !r.mb) return -1;
        r.type_len = msg[pos++];

        if (r.sr) {
            if (pos + 1 > msg_len) return -1;
            r.payload_len = msg[pos++];
        } else {
            if (pos + 4 > msg_len) return -1;
            r.payload_len = ((uint32_t)msg[pos] << 24) |
                            ((uint32_t)msg[pos + 1] << 16) |
                            ((uint32_t)msg[pos + 2] << 8) |
                            ((uint32_t)msg[pos + 3]);
            pos += 4;
        }

        if (r.il) {
            if (pos + 1 > msg_len) return -1;
            r.id_len = msg[pos++];
        }

        if (pos + r.type_len + r.id_len > msg_len) return -1;
        if (r.type_len > 0) {
            r.type = msg + pos;
            pos += r.type_len;
        }
        if (r.id_len > 0) {
            r.id = msg + pos;
            pos += r.id_len;
        }
        if ((size_t)r.payload_len > msg_len - pos) return -1;
        if (r.payload_len > 0) {
            r.payload = msg + pos;
            pos += r.payload_len;
        }

        records[count++] = r;
        if (r.me) break;
    }

    if (count == 0 || !records[count - 1].me) return -1;
    return (int)count;
}

int nfc_ndef_describe_record(const nfc_ndef_record_view_t *rec, char *out, size_t max_out) {
    if (!rec || !out || max_out == 0) return 0;
    if (rec->tnf == NFC_TNF_EMPTY) {
        return snprintf(out, max_out, "[Empty Record]");
    }
    if (rec->tnf == NFC_TNF_WELL_KNOWN && rec->type_len == 1 && rec->type) {
        if (rec->type[0] == 'U' && rec->payload_len >= 1 && rec->payload) {
            uint8_t code = rec->payload[0];
            const char *prefix = (code < kUriPrefixCount) ? kUriPrefixes[code] : "";
            return snprintf(out, max_out, "URI: %s%.*s", prefix, (int)(rec->payload_len - 1), (const char *)(rec->payload + 1));
        }
        if (rec->type[0] == 'T' && rec->payload_len >= 1 && rec->payload) {
            uint8_t status = rec->payload[0];
            size_t lang_len = status & 0x3F;
            if (1 + lang_len <= rec->payload_len) {
                const char *lang = (const char *)(rec->payload + 1);
                const char *txt = (const char *)(rec->payload + 1 + lang_len);
                size_t txt_len = rec->payload_len - 1 - lang_len;
                return snprintf(out, max_out, "Text (%.*s): %.*s", (int)lang_len, lang, (int)txt_len, txt);
            }
        }
    }
    char hex_preview[128];
    size_t preview_len = rec->payload_len > 32 ? 32 : rec->payload_len;
    nfc_hex_encode(rec->payload, preview_len, true, hex_preview, sizeof(hex_preview));
    return snprintf(out, max_out, "TNF=%u Type=%.*s (%u B): %s%s",
                    rec->tnf,
                    (int)rec->type_len, rec->type ? (const char *)rec->type : "",
                    rec->payload_len,
                    hex_preview,
                    rec->payload_len > 32 ? " ..." : "");
}

// ============================================================================
// ISO 7816-4 APDU & SW1/SW2 Helpers
// ============================================================================

const char *nfc_iso7816_sw_string(uint16_t sw) {
    switch (sw) {
        case 0x9000: return "OK (Normal completion)";
        case 0x6281: return "Warning: Returned data may be corrupted";
        case 0x6282: return "Warning: End of file/record reached before Le";
        case 0x6283: return "Warning: Selected file invalidated";
        case 0x6300: return "Warning: Verification failed / No info";
        case 0x6400: return "Error: Execution error (state unchanged)";
        case 0x6581: return "Error: Memory failure";
        case 0x6700: return "Error: Wrong length (Lc/Le)";
        case 0x6881: return "Error: Logical channel not supported";
        case 0x6882: return "Error: Secure messaging not supported";
        case 0x6981: return "Error: Command incompatible with file structure";
        case 0x6982: return "Error: Security status not satisfied";
        case 0x6983: return "Error: Authentication method blocked";
        case 0x6984: return "Error: Referenced data invalidated";
        case 0x6985: return "Error: Conditions of use not satisfied";
        case 0x6986: return "Error: Command not allowed (no current EF)";
        case 0x6A80: return "Error: Incorrect parameters in data field";
        case 0x6A81: return "Error: Function not supported";
        case 0x6A82: return "Error: File or application not found";
        case 0x6A83: return "Error: Record not found";
        case 0x6A84: return "Error: Not enough memory space";
        case 0x6A86: return "Error: Incorrect P1 or P2";
        case 0x6A88: return "Error: Referenced data not found";
        case 0x6B00: return "Error: Wrong P1/P2";
        case 0x6D00: return "Error: Instruction (INS) not supported";
        case 0x6E00: return "Error: Class (CLA) not supported";
        case 0x6F00: return "Error: Technical problem (no precise diagnosis)";
        default:
            if ((sw & 0xFF00) == 0x6100) return "More response bytes available (GET RESPONSE)";
            if ((sw & 0xFF00) == 0x6C00) return "Wrong Le (retry with SW2)";
            if ((sw & 0xFFF0) == 0x63C0) return "Verification failed (remaining retries in low nibble)";
            return "Unknown / Proprietary status word";
    }
}

int nfc_iso7816_build_select_aid(const uint8_t *aid, size_t aid_len, uint8_t *out, size_t max_out) {
    if (!aid || aid_len < 5 || aid_len > 16 || !out || max_out < aid_len + 6) return -1;
    out[0] = 0x00;
    out[1] = 0xA4;
    out[2] = 0x04;
    out[3] = 0x00;
    out[4] = (uint8_t)aid_len;
    memcpy(out + 5, aid, aid_len);
    out[5 + aid_len] = 0x00;
    return (int)(aid_len + 6);
}

// ============================================================================
// Apple ECP 1.0 & ECP 2.0 Frame Decoder
// ============================================================================

bool nfc_ecp_decode(const uint8_t *frame, size_t len, char *out, size_t max_out) {
    if (!frame || !out || max_out == 0 || len < 4 || frame[0] != 0x6A) {
        return false;
    }
    uint8_t ver = frame[1];
    if (ver == 0x01) {
        // ECP 1.0: 6A 01 <terminalType> <terminalMode> [TCI...]
        const char *tt = "Unknown";
        switch (frame[2]) {
            case 0x00: tt = "Apple Pay / Payment"; break;
            case 0x01: tt = "Express Transit (交通闸机)"; break;
            case 0x02: tt = "Access Control (门禁)"; break;
            case 0x03: tt = "Loyalty / Apple VAS"; break;
            default: break;
        }
        const char *detail = "";
        if (frame[2] == 0x01 && len >= 7) {
            if (frame[4] == 0x00 && frame[5] == 0x00 && frame[6] == 0x01) detail = " [Suica/PASMO]";
            else if (frame[4] == 0x00 && frame[5] == 0x00 && frame[6] == 0x02) detail = " [Beijing/Shanghai Transit]";
            else if (frame[4] == 0x00 && frame[5] == 0x00 && frame[6] == 0x03) detail = " [China T-Union 交通联合]";
            else if (frame[4] == 0x00 && frame[5] == 0x00 && frame[6] == 0x07) detail = " [Octopus 八达通]";
        }
        char tci_hex[48] = {0};
        if (len > 4) {
            size_t tci_len = (len - 4 > 10) ? 10 : (len - 4);
            nfc_hex_encode(frame + 4, tci_len, false, tci_hex, sizeof(tci_hex));
        }
        snprintf(out, max_out, "ECP 1.0 | %s%s (Type=0x%02X Mode=0x%02X TCI=%s)",
                 tt, detail, frame[2], frame[3], tci_hex[0] ? tci_hex : "-");
        return true;
    }
    if (ver == 0x02 && len >= 6) {
        // ECP 2.0: 6A 02 <cfg> <flags> <terminalType> <subType> [TCI/Payload...]
        uint8_t ttype = frame[4];
        uint8_t subtype = frame[5];
        const char *tt = "Unknown";
        const char *subDesc = "";
        switch (ttype) {
            case 0x00:
                tt = "Payment / Generic";
                break;
            case 0x01:
                tt = "Express Transit (快捷交通)";
                if (subtype == 0x01) subDesc = " · Open-Loop EMV";
                else if (subtype == 0x02) subDesc = " · Closed-Loop Transit";
                break;
            case 0x02:
                tt = "Access Control (门禁)";
                if (subtype == 0x00) subDesc = " · Apple Home Key / 家庭钥匙";
                else if (subtype == 0x01) subDesc = " · Corporate / HID / 办公门禁";
                else if (subtype == 0x02) subDesc = " · Hotel / Campus Key";
                else if (subtype == 0x06) subDesc = " · HomeKit Reader";
                break;
            case 0x03:
                tt = "Identity / Digital Car Key";
                if (subtype == 0x00) subDesc = " · CCC CarKey (数字车钥匙)";
                else if (subtype == 0x01) subDesc = " · Mobile ID / ISO 18013-5";
                break;
            case 0x05:
                tt = "Accessory / GymKit";
                if (subtype == 0x01) subDesc = " · GymKit Fitness";
                break;
            default:
                break;
        }
        char tci_hex[64] = {0};
        if (len > 6) {
            size_t tci_len = (len - 6 > 12) ? 12 : (len - 6);
            nfc_hex_encode(frame + 6, tci_len, false, tci_hex, sizeof(tci_hex));
        }
        snprintf(out, max_out, "ECP 2.0 | %s%s (Type=0x%02X Sub=0x%02X TCI=%s)",
                 tt, subDesc, ttype, subtype, tci_hex[0] ? tci_hex : "-");
        return true;
    }
    return false;
}

// ============================================================================
// MIFARE Classic Utilities
// ============================================================================

static const uint8_t kMifareDefaultKeys[][6] = {
    { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF }, // Factory default
    { 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5 }, // MAD Key A
    { 0xD3, 0xF7, 0xD3, 0xF7, 0xD3, 0xF7 }, // NFC Forum NDEF Key A
    { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 }, // All zeros
    { 0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5 },
    { 0x4D, 0x3A, 0x99, 0xC3, 0x51, 0xDD },
    { 0x1A, 0x98, 0x2C, 0x7E, 0x45, 0x9A },
    { 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF },
    { 0x71, 0x4C, 0x5C, 0x88, 0x6E, 0x97 },
    { 0x58, 0x7E, 0xE5, 0xF9, 0x35, 0x0F },
    { 0xA0, 0x47, 0x8C, 0xC3, 0x90, 0x91 },
    { 0x53, 0x3C, 0xB6, 0xC7, 0x23, 0xF6 },
    { 0x8F, 0xD0, 0xA4, 0xF2, 0x56, 0xE9 },
};

size_t nfc_mifare_default_key_count(void) {
    return sizeof(kMifareDefaultKeys) / sizeof(kMifareDefaultKeys[0]);
}

const uint8_t *nfc_mifare_default_key_at(size_t index) {
    if (index >= nfc_mifare_default_key_count()) return NULL;
    return kMifareDefaultKeys[index];
}

bool nfc_mifare_validate_access_bits(const uint8_t trailer[16], uint8_t out_c1[4], uint8_t out_c2[4], uint8_t out_c3[4]) {
    if (!trailer) return false;
    uint8_t b6 = trailer[6];
    uint8_t b7 = trailer[7];
    uint8_t b8 = trailer[8];

    uint8_t c1_inv = b6 & 0x0F;
    uint8_t c2_inv = (b6 >> 4) & 0x0F;
    uint8_t c3_inv = b7 & 0x0F;
    uint8_t c1     = (b7 >> 4) & 0x0F;
    uint8_t c2     = b8 & 0x0F;
    uint8_t c3     = (b8 >> 4) & 0x0F;

    if (((c1 ^ c1_inv) & 0x0F) != 0x0F) return false;
    if (((c2 ^ c2_inv) & 0x0F) != 0x0F) return false;
    if (((c3 ^ c3_inv) & 0x0F) != 0x0F) return false;

    for (int i = 0; i < 4; i++) {
        if (out_c1) out_c1[i] = (c1 >> i) & 1;
        if (out_c2) out_c2[i] = (c2 >> i) & 1;
        if (out_c3) out_c3[i] = (c3 >> i) & 1;
    }
    return true;
}

bool nfc_mifare_build_block0(const uint8_t uid4[4], uint8_t sak, const uint8_t atqa[2],
                             const uint8_t *existing_block0, uint8_t out_block0[16]) {
    if (!uid4 || !out_block0) return false;
    static const uint8_t kDefaultMfr[8] = { 0x88, 0x04, 0x00, 0xC8, 0x01, 0x00, 0x20, 0x00 };
    memcpy(out_block0, uid4, 4);
    out_block0[4] = (uint8_t)(uid4[0] ^ uid4[1] ^ uid4[2] ^ uid4[3]); // BCC0
    out_block0[5] = sak ? sak : 0x08;
    if (atqa && (atqa[0] != 0 || atqa[1] != 0)) {
        out_block0[6] = atqa[0];
        out_block0[7] = atqa[1];
    } else {
        out_block0[6] = (out_block0[5] == 0x18) ? 0x02 : 0x04;
        out_block0[7] = 0x00;
    }
    if (existing_block0) {
        memcpy(out_block0 + 8, existing_block0 + 8, 8);
    } else {
        memcpy(out_block0 + 8, kDefaultMfr, 8);
    }
    return true;
}

bool nfc_mifare_validate_block0(const uint8_t block0[16]) {
    if (!block0) return false;
    uint8_t expected_bcc = (uint8_t)(block0[0] ^ block0[1] ^ block0[2] ^ block0[3]);
    return block0[4] == expected_bcc;
}

bool nfc_ntag_build_uid_pages(const uint8_t uid7[7], uint8_t out_page0[4], uint8_t out_page1[4], uint8_t out_page2[4]) {
    if (!uid7 || !out_page0 || !out_page1 || !out_page2) return false;
    out_page0[0] = uid7[0];
    out_page0[1] = uid7[1];
    out_page0[2] = uid7[2];
    out_page0[3] = (uint8_t)(0x88 ^ uid7[0] ^ uid7[1] ^ uid7[2]); // BCC0
    out_page1[0] = uid7[3];
    out_page1[1] = uid7[4];
    out_page1[2] = uid7[5];
    out_page1[3] = uid7[6];
    out_page2[0] = (uint8_t)(uid7[3] ^ uid7[4] ^ uid7[5] ^ uid7[6]); // BCC1
    out_page2[1] = 0x48; // NXP standard internal byte
    out_page2[2] = 0x00; // Static lock bytes kept unlocked (00 00)
    out_page2[3] = 0x00;
    return true;
}

// ============================================================================
// NCI Listen-Mode Parameter Validation
// ============================================================================

bool nfc_validate_listen_type_a(const uint8_t *uid, size_t uid_len) {
    if (!uid) return false;
    return (uid_len == 4 || uid_len == 7 || uid_len == 10);
}

bool nfc_validate_listen_type_b(const uint8_t *pupi, size_t pupi_len, const uint8_t *app_data, size_t app_len) {
    if (!pupi || pupi_len != 4) return false;
    if (app_data && app_len != 0 && app_len != 4) return false;
    return true;
}

bool nfc_validate_listen_type_f(const uint8_t *idm, size_t idm_len, const uint8_t *sys_code, size_t sys_len) {
    if (!idm || idm_len != 8) return false;
    if (sys_code && sys_len != 0 && sys_len != 2) return false;
    return true;
}
