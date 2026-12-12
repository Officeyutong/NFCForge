#include "NFCForgePassportCore.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>

// ============================================================================
// 1. Pure-C SHA-1 (FIPS 180-4)
// ============================================================================

static inline uint32_t rol32(uint32_t v, unsigned int n) {
    return (v << n) | (v >> (32U - n));
}

static void sha1_compress(uint32_t state[5], const uint8_t block[64]) {
    uint32_t w[80];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)block[i * 4] << 24) | ((uint32_t)block[i * 4 + 1] << 16) |
               ((uint32_t)block[i * 4 + 2] << 8) | (uint32_t)block[i * 4 + 3];
    }
    for (int i = 16; i < 80; i++) {
        w[i] = rol32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    uint32_t a = state[0], b = state[1], c = state[2], d = state[3], e = state[4];
    for (int i = 0; i < 80; i++) {
        uint32_t f, k;
        if (i < 20)      { f = (b & c) | ((~b) & d); k = 0x5A827999U; }
        else if (i < 40) { f = b ^ c ^ d;            k = 0x6ED9EBA1U; }
        else if (i < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDCU; }
        else             { f = b ^ c ^ d;            k = 0xCA62C1D6U; }
        uint32_t tmp = rol32(a, 5) + f + e + k + w[i];
        e = d; d = c; c = rol32(b, 30); b = a; a = tmp;
    }
    state[0] += a; state[1] += b; state[2] += c; state[3] += d; state[4] += e;
}

void nfc_sha1(const uint8_t *data, size_t len, uint8_t out20[20]) {
    uint32_t state[5] = { 0x67452301U, 0xEFCDAB89U, 0x98BADCFEU, 0x10325476U, 0xC3D2E1F0U };
    uint8_t buf[64];
    size_t pos = 0;
    while (pos + 64 <= len) {
        sha1_compress(state, data + pos);
        pos += 64;
    }
    size_t rem = len - pos;
    memset(buf, 0, sizeof(buf));
    if (rem > 0) memcpy(buf, data + pos, rem);
    buf[rem] = 0x80;
    if (rem >= 56) {
        sha1_compress(state, buf);
        memset(buf, 0, sizeof(buf));
    }
    uint64_t bitLen = (uint64_t)len * 8ULL;
    for (int i = 0; i < 8; i++) {
        buf[56 + i] = (uint8_t)(bitLen >> (56 - i * 8));
    }
    sha1_compress(state, buf);
    for (int i = 0; i < 5; i++) {
        out20[i * 4 + 0] = (uint8_t)(state[i] >> 24);
        out20[i * 4 + 1] = (uint8_t)(state[i] >> 16);
        out20[i * 4 + 2] = (uint8_t)(state[i] >> 8);
        out20[i * 4 + 3] = (uint8_t)(state[i]);
    }
}

// ============================================================================
// 2. Pure-C Standard DES / 2-Key 3DES-CBC / ISO 9797-1 Retail MAC
// ============================================================================

static const uint8_t DES_IP[64] = {
    58,50,42,34,26,18,10,2, 60,52,44,36,28,20,12,4, 62,54,46,38,30,22,14,6, 64,56,48,40,32,24,16,8,
    57,49,41,33,25,17, 9,1, 59,51,43,35,27,19,11,3, 61,53,45,37,29,21,13,5, 63,55,47,39,31,23,15,7
};
static const uint8_t DES_FP[64] = {
    40,8,48,16,56,24,64,32, 39,7,47,15,55,23,63,31, 38,6,46,14,54,22,62,30, 37,5,45,13,53,21,61,29,
    36,4,44,12,52,20,60,28, 35,3,43,11,51,19,59,27, 34,2,42,10,50,18,58,26, 33,1,41, 9,49,17,57,25
};
static const uint8_t DES_E[48] = {
    32, 1, 2, 3, 4, 5,  4, 5, 6, 7, 8, 9,  8, 9,10,11,12,13, 12,13,14,15,16,17,
    16,17,18,19,20,21, 20,21,22,23,24,25, 24,25,26,27,28,29, 28,29,30,31,32, 1
};
static const uint8_t DES_P[32] = {
    16, 7,20,21,29,12,28,17,  1,15,23,26, 5,18,31,10,
     2, 8,24,14,32,27, 3, 9, 19,13,30, 6,22,11, 4,25
};
static const uint8_t DES_PC1[56] = {
    57,49,41,33,25,17, 9,  1,58,50,42,34,26,18, 10, 2,59,51,43,35,27, 19,11, 3,60,52,44,36,
    63,55,47,39,31,23,15,  7,62,54,46,38,30,22, 14, 6,61,53,45,37,29, 21,13, 5,28,20,12, 4
};
static const uint8_t DES_PC2[48] = {
    14,17,11,24, 1, 5,  3,28,15, 6,21,10, 23,19,12, 4,26, 8, 16, 7,27,20,13, 2,
    41,52,31,37,47,55, 30,40,51,45,33,48, 44,49,39,56,34,53, 46,42,50,36,29,32
};
static const uint8_t DES_SHIFTS[16] = { 1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1 };
static const uint8_t DES_SBOX[8][64] = {
    {14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7, 0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,
      4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0, 15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13},
    {15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10, 3,13,4,7,15,2,8,14,12,0,1,10,6,9,11,5,
      0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15, 13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9},
    {10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8, 13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,
     13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,  1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12},
    { 7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15, 13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,
     10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,  3,15,0,6,10,1,13,8,9,4,5,11,12,7,2,14},
    { 2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9, 14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,
      4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14, 11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3},
    {12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11, 10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,
      9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,  4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13},
    { 4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1, 13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,
      1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,  6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12},
    {13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,  1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,
      7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,  2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11}
};

static uint64_t permute(uint64_t in, const uint8_t *tbl, int nOut, int nIn) {
    uint64_t out = 0;
    for (int i = 0; i < nOut; i++) {
        out <<= 1;
        out |= (in >> (nIn - tbl[i])) & 1ULL;
    }
    return out;
}

static uint64_t load_be64(const uint8_t b[8]) {
    uint64_t v = 0;
    for (int i = 0; i < 8; i++) v = (v << 8) | b[i];
    return v;
}

static void store_be64(uint64_t v, uint8_t b[8]) {
    for (int i = 7; i >= 0; i--) { b[i] = (uint8_t)(v & 0xFF); v >>= 8; }
}

static void des_key_schedule(const uint8_t key8[8], uint64_t subkeys[16]) {
    uint64_t k56 = permute(load_be64(key8), DES_PC1, 56, 64);
    uint32_t c = (uint32_t)((k56 >> 28) & 0x0FFFFFFFULL);
    uint32_t d = (uint32_t)(k56 & 0x0FFFFFFFULL);
    for (int r = 0; r < 16; r++) {
        uint8_t s = DES_SHIFTS[r];
        c = ((c << s) | (c >> (28 - s))) & 0x0FFFFFFFU;
        d = ((d << s) | (d >> (28 - s))) & 0x0FFFFFFFU;
        uint64_t cd = ((uint64_t)c << 28) | d;
        subkeys[r] = permute(cd, DES_PC2, 48, 56);
    }
}

static uint64_t des_block(uint64_t blk, const uint64_t subkeys[16], bool decrypt) {
    uint64_t ip = permute(blk, DES_IP, 64, 64);
    uint32_t l = (uint32_t)(ip >> 32);
    uint32_t r = (uint32_t)(ip & 0xFFFFFFFFU);
    for (int round = 0; round < 16; round++) {
        uint64_t sk = subkeys[decrypt ? (15 - round) : round];
        uint64_t er = permute((uint64_t)r, DES_E, 48, 32) ^ sk;
        uint32_t sOut = 0;
        for (int box = 0; box < 8; box++) {
            uint8_t chunk = (uint8_t)((er >> (42 - box * 6)) & 0x3F);
            uint8_t row = (uint8_t)(((chunk & 0x20) >> 4) | (chunk & 0x01));
            uint8_t col = (uint8_t)((chunk >> 1) & 0x0F);
            sOut = (sOut << 4) | DES_SBOX[box][row * 16 + col];
        }
        uint32_t f = (uint32_t)permute((uint64_t)sOut, DES_P, 32, 32);
        uint32_t nextL = r;
        r = l ^ f;
        l = nextL;
    }
    uint64_t pre = ((uint64_t)r << 32) | l;
    return permute(pre, DES_FP, 64, 64);
}

void nfc_des_adjust_parity(uint8_t *key, size_t len) {
    for (size_t i = 0; i < len; i++) {
        uint8_t b = key[i] & 0xFE;
        int ones = 0;
        for (int bit = 1; bit < 8; bit++) {
            if ((b >> bit) & 1) ones++;
        }
        if ((ones & 1) == 0) b |= 1;
        key[i] = b;
    }
}

int nfc_3des_cbc_encrypt(const uint8_t key16[16], const uint8_t iv8[8],
                         const uint8_t *in, size_t len, uint8_t *out) {
    if (!key16 || !in || !out || (len % 8) != 0) return -1;
    uint64_t sk1[16], sk2[16];
    des_key_schedule(key16, sk1);
    des_key_schedule(key16 + 8, sk2);
    uint64_t prev = iv8 ? load_be64(iv8) : 0ULL;
    for (size_t i = 0; i < len; i += 8) {
        uint64_t x = load_be64(in + i) ^ prev;
        uint64_t y = des_block(des_block(des_block(x, sk1, false), sk2, true), sk1, false);
        store_be64(y, out + i);
        prev = y;
    }
    return 0;
}

int nfc_3des_cbc_decrypt(const uint8_t key16[16], const uint8_t iv8[8],
                         const uint8_t *in, size_t len, uint8_t *out) {
    if (!key16 || !in || !out || (len % 8) != 0) return -1;
    uint64_t sk1[16], sk2[16];
    des_key_schedule(key16, sk1);
    des_key_schedule(key16 + 8, sk2);
    uint64_t prev = iv8 ? load_be64(iv8) : 0ULL;
    for (size_t i = 0; i < len; i += 8) {
        uint64_t c = load_be64(in + i);
        uint64_t p = des_block(des_block(des_block(c, sk1, true), sk2, false), sk1, true) ^ prev;
        store_be64(p, out + i);
        prev = c;
    }
    return 0;
}

size_t nfc_iso9797_pad_m2(const uint8_t *in, size_t len, uint8_t *out, size_t outCap) {
    size_t padded = ((len + 1 + 7) / 8) * 8;
    if (padded > outCap) return 0;
    if (len > 0 && in != out) memcpy(out, in, len);
    out[len] = 0x80;
    if (padded > len + 1) memset(out + len + 1, 0x00, padded - len - 1);
    return padded;
}

int nfc_iso9797_unpad_m2(const uint8_t *in, size_t len) {
    if (!in || len == 0 || (len % 8) != 0) return -1;
    size_t i = len;
    while (i > 0) {
        i--;
        if (in[i] == 0x80) return (int)i;
        if (in[i] != 0x00) return -1;
    }
    return -1;
}

void nfc_retail_mac(const uint8_t key16[16], const uint8_t *data, size_t len, uint8_t mac8[8]) {
    uint64_t sk1[16], sk2[16];
    des_key_schedule(key16, sk1);
    des_key_schedule(key16 + 8, sk2);

    uint64_t y = 0;
    size_t pos = 0;
    while (pos + 8 <= len) {
        y = des_block(load_be64(data + pos) ^ y, sk1, false);
        pos += 8;
    }
    uint8_t tail[8];
    memset(tail, 0, sizeof(tail));
    size_t rem = len - pos;
    if (rem > 0) memcpy(tail, data + pos, rem);
    tail[rem] = 0x80;
    y = des_block(load_be64(tail) ^ y, sk1, false);

    // Final 3DES transform: D(K2, y) then E(K1, ...)
    y = des_block(y, sk2, true);
    y = des_block(y, sk1, false);
    store_be64(y, mac8);
}

// ============================================================================
// 3. ICAO 9303 MRZ & BAC Protocol Engine
// ============================================================================

char nfc_icao_check_digit(const char *str, size_t len) {
    static const int w[3] = { 7, 3, 1 };
    int sum = 0;
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)toupper((unsigned char)str[i]);
        int val = 0;
        if (c >= '0' && c <= '9') val = c - '0';
        else if (c >= 'A' && c <= 'Z') val = c - 'A' + 10;
        else val = 0; // '<' or space
        sum += val * w[i % 3];
    }
    return (char)('0' + (sum % 10));
}

bool nfc_icao_parse_mrz_input(const char *rawInput,
                              char *docOut, size_t docCap,
                              char *dobOut, size_t dobCap,
                              char *expOut, size_t expCap) {
    if (!rawInput || docCap < 10 || dobCap < 7 || expCap < 7) return false;
    // Split into clean uppercase lines on CR/LF or whitespace boundaries (handles iOS Live Text copies)
    char lines[4][128];
    int nLines = 0;
    int col = 0;
    for (const char *p = rawInput; *p && nLines < 4; p++) {
        if (*p == '\r' || *p == '\n' || *p == ' ' || *p == '\t') {
            if (col > 0) { lines[nLines][col] = '\0'; nLines++; col = 0; }
            continue;
        }
        if (col < 126) lines[nLines][col++] = (char)toupper((unsigned char)*p);
    }
    if (col > 0 && nLines < 4) { lines[nLines][col] = '\0'; nLines++; }
    if (nLines == 0) return false;

    // Also handle single concatenated 88-char TD3 or 90-char TD1 without delimiters
    if (nLines == 1 && strlen(lines[0]) >= 72) {
        size_t fullLen = strlen(lines[0]);
        if (fullLen >= 88 && fullLen <= 92 && lines[0][0] == 'P') {
            memcpy(lines[1], lines[0] + 44, fullLen - 44);
            lines[1][fullLen - 44] = '\0';
            lines[0][44] = '\0';
            nLines = 2;
        } else if (fullLen >= 88 && fullLen <= 92) {
            memcpy(lines[1], lines[0] + 30, 30);
            lines[1][30] = '\0';
            lines[0][30] = '\0';
            nLines = 2;
        }
    }

    // Case A: TD3 2-line passport MRZ (line 2 is 44 chars, or user pasted only line 2 >= 28 chars)
    const char *td3 = NULL;
    if (nLines >= 2 && strlen(lines[1]) >= 28) td3 = lines[1];
    else if (nLines == 1 && strlen(lines[0]) >= 28 && strlen(lines[0]) <= 46) td3 = lines[0];

    if (td3) {
        // Verify DOB (13..18) and EXP (21..26) are digits
        bool digitsOK = true;
        for (int i = 0; i < 6; i++) {
            if (!isdigit((unsigned char)td3[13 + i]) || !isdigit((unsigned char)td3[21 + i])) {
                digitsOK = false;
                break;
            }
        }
        if (digitsOK) {
            memcpy(docOut, td3, 9);
            docOut[9] = '\0';
            // Trim trailing '<' from docOut for display cleanliness (derivation pads back to 9)
            for (int i = 8; i >= 0 && docOut[i] == '<'; i--) docOut[i] = '\0';
            memcpy(dobOut, td3 + 13, 6); dobOut[6] = '\0';
            memcpy(expOut, td3 + 21, 6); expOut[6] = '\0';
            return true;
        }
    }

    // Case B: TD1 3-line ID/permit MRZ (30 chars each: line0[5..13]=doc, line1[0..5]=dob, line1[8..13]=exp)
    if (nLines >= 2 && strlen(lines[0]) >= 15 && strlen(lines[1]) >= 15) {
        bool digitsOK = true;
        for (int i = 0; i < 6; i++) {
            if (!isdigit((unsigned char)lines[1][i]) || !isdigit((unsigned char)lines[1][8 + i])) {
                digitsOK = false;
                break;
            }
        }
        if (digitsOK) {
            memcpy(docOut, lines[0] + 5, 9);
            docOut[9] = '\0';
            for (int i = 8; i >= 0 && docOut[i] == '<'; i--) docOut[i] = '\0';
            memcpy(dobOut, lines[1], 6); dobOut[6] = '\0';
            memcpy(expOut, lines[1] + 8, 6); expOut[6] = '\0';
            return true;
        }
    }
    return false;
}

static void bac_kdf(const uint8_t kSeed[16], uint32_t counter, uint8_t outKey[16]) {
    uint8_t d[20];
    memcpy(d, kSeed, 16);
    d[16] = (uint8_t)(counter >> 24);
    d[17] = (uint8_t)(counter >> 16);
    d[18] = (uint8_t)(counter >> 8);
    d[19] = (uint8_t)(counter);
    uint8_t h[20];
    nfc_sha1(d, 20, h);
    memcpy(outKey, h, 16);
    nfc_des_adjust_parity(outKey, 16);
}

bool nfc_bac_derive_document_keys(const char *docNo, const char *dobYYMMDD, const char *expYYMMDD,
                                  uint8_t kEnc[16], uint8_t kMac[16]) {
    if (!docNo || !dobYYMMDD || !expYYMMDD || !kEnc || !kMac) return false;
    if (strlen(dobYYMMDD) != 6 || strlen(expYYMMDD) != 6) return false;
    for (int i = 0; i < 6; i++) {
        if (!isdigit((unsigned char)dobYYMMDD[i]) || !isdigit((unsigned char)expYYMMDD[i])) return false;
    }

    char docClean[32];
    size_t dLen = 0;
    for (const char *p = docNo; *p && dLen < sizeof(docClean) - 1; p++) {
        if (*p == ' ' || *p == '\t' || *p == '-') continue;
        docClean[dLen++] = (char)toupper((unsigned char)*p);
    }
    if (dLen == 0) return false;
    while (dLen < 9) docClean[dLen++] = '<';
    docClean[dLen] = '\0';

    char mrzInfo[64];
    char cdDoc = nfc_icao_check_digit(docClean, dLen);
    char cdDob = nfc_icao_check_digit(dobYYMMDD, 6);
    char cdExp = nfc_icao_check_digit(expYYMMDD, 6);
    int n = snprintf(mrzInfo, sizeof(mrzInfo), "%s%c%s%c%s%c", docClean, cdDoc, dobYYMMDD, cdDob, expYYMMDD, cdExp);
    if (n <= 0 || (size_t)n >= sizeof(mrzInfo)) return false;

    uint8_t hash[20];
    nfc_sha1((const uint8_t *)mrzInfo, (size_t)n, hash);
    bac_kdf(hash, 1, kEnc);
    bac_kdf(hash, 2, kMac);
    return true;
}

int nfc_bac_build_mutual_auth(const uint8_t kEnc[16], const uint8_t kMac[16],
                              const uint8_t rndIC[8], const uint8_t rndIFD[8], const uint8_t kIFD[16],
                              uint8_t outApdu[46]) {
    uint8_t s[32];
    memcpy(s, rndIFD, 8);
    memcpy(s + 8, rndIC, 8);
    memcpy(s + 16, kIFD, 16);

    uint8_t eIfd[32], mIfd[8];
    uint8_t iv[8] = {0};
    if (nfc_3des_cbc_encrypt(kEnc, iv, s, 32, eIfd) != 0) return -1;
    nfc_retail_mac(kMac, eIfd, 32, mIfd);

    outApdu[0] = 0x00;
    outApdu[1] = 0x82;
    outApdu[2] = 0x00;
    outApdu[3] = 0x00;
    outApdu[4] = 0x28;
    memcpy(outApdu + 5, eIfd, 32);
    memcpy(outApdu + 37, mIfd, 8);
    outApdu[45] = 0x28;
    return 46;
}

bool nfc_bac_complete_mutual_auth(const uint8_t kEnc[16], const uint8_t kMac[16],
                                  const uint8_t rndIC[8], const uint8_t rndIFD[8], const uint8_t kIFD[16],
                                  const uint8_t resp40[40],
                                  nfc_bac_session_t *session) {
    if (!resp40 || !session) return false;
    uint8_t expectedMac[8];
    nfc_retail_mac(kMac, resp40, 32, expectedMac);
    if (memcmp(expectedMac, resp40 + 32, 8) != 0) return false;

    uint8_t r[32];
    uint8_t iv[8] = {0};
    if (nfc_3des_cbc_decrypt(kEnc, iv, resp40, 32, r) != 0) return false;
    if (memcmp(r, rndIC, 8) != 0) return false;
    if (memcmp(r + 8, rndIFD, 8) != 0) return false;

    uint8_t kSeed[16];
    for (int i = 0; i < 16; i++) kSeed[i] = kIFD[i] ^ r[16 + i];
    bac_kdf(kSeed, 1, session->ksEnc);
    bac_kdf(kSeed, 2, session->ksMac);
    memcpy(session->ssc, rndIC + 4, 4);
    memcpy(session->ssc + 4, rndIFD + 4, 4);
    session->active = true;
    return true;
}

static void ssc_increment(uint8_t ssc[8]) {
    for (int i = 7; i >= 0; i--) {
        ssc[i]++;
        if (ssc[i] != 0) break;
    }
}

static size_t encode_ber_len(size_t len, uint8_t *out) {
    if (len < 0x80) {
        out[0] = (uint8_t)len;
        return 1;
    } else if (len <= 0xFF) {
        out[0] = 0x81;
        out[1] = (uint8_t)len;
        return 2;
    } else {
        out[0] = 0x82;
        out[1] = (uint8_t)(len >> 8);
        out[2] = (uint8_t)(len & 0xFF);
        return 3;
    }
}

int nfc_bac_wrap_apdu(nfc_bac_session_t *session,
                      uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                      const uint8_t *data, size_t dataLen,
                      bool hasLe, uint8_t le,
                      uint8_t *outApdu, size_t outCap) {
    if (!session || !session->active || !outApdu || dataLen > 230) return -1;
    ssc_increment(session->ssc);

    uint8_t hdr[4] = { (uint8_t)(cla | 0x0C), ins, p1, p2 };
    uint8_t paddedHdr[8];
    nfc_iso9797_pad_m2(hdr, 4, paddedHdr, sizeof(paddedHdr));

    uint8_t do87[260];
    size_t do87Len = 0;
    if (data && dataLen > 0) {
        uint8_t paddedData[248];
        uint8_t encData[248];
        size_t pLen = nfc_iso9797_pad_m2(data, dataLen, paddedData, sizeof(paddedData));
        if (pLen == 0) return -1;
        uint8_t iv[8] = {0};
        if (nfc_3des_cbc_encrypt(session->ksEnc, iv, paddedData, pLen, encData) != 0) return -1;
        do87[0] = 0x87;
        size_t lBytes = encode_ber_len(1 + pLen, do87 + 1);
        do87[1 + lBytes] = 0x01;
        memcpy(do87 + 2 + lBytes, encData, pLen);
        do87Len = 2 + lBytes + pLen;
    }

    uint8_t do97[3];
    size_t do97Len = 0;
    if (hasLe) {
        do97[0] = 0x97;
        do97[1] = 0x01;
        do97[2] = le;
        do97Len = 3;
    }

    // Build MAC input: SSC || paddedHdr || DO'87' || DO'97'
    uint8_t macIn[300];
    size_t macInLen = 0;
    memcpy(macIn + macInLen, session->ssc, 8); macInLen += 8;
    memcpy(macIn + macInLen, paddedHdr, 8);    macInLen += 8;
    if (do87Len) { memcpy(macIn + macInLen, do87, do87Len); macInLen += do87Len; }
    if (do97Len) { memcpy(macIn + macInLen, do97, do97Len); macInLen += do97Len; }

    uint8_t cc[8];
    nfc_retail_mac(session->ksMac, macIn, macInLen, cc);
    uint8_t do8e[10] = { 0x8E, 0x08 };
    memcpy(do8e + 2, cc, 8);

    size_t bodyLen = do87Len + do97Len + 10;
    if (bodyLen > 255 || 5 + bodyLen + 1 > outCap) return -1;

    size_t pos = 0;
    memcpy(outApdu + pos, hdr, 4); pos += 4;
    outApdu[pos++] = (uint8_t)bodyLen;
    if (do87Len) { memcpy(outApdu + pos, do87, do87Len); pos += do87Len; }
    if (do97Len) { memcpy(outApdu + pos, do97, do97Len); pos += do97Len; }
    memcpy(outApdu + pos, do8e, 10); pos += 10;
    outApdu[pos++] = 0x00; // Le = 256
    return (int)pos;
}

int nfc_tlv_next(const uint8_t *buf, size_t len, nfc_tlv_t *out) {
    if (!buf || len < 2 || !out) return -1;
    size_t pos = 0;
    uint32_t tag = buf[pos++];
    if ((tag & 0x1F) == 0x1F) {
        if (pos >= len) return -1;
        tag = (tag << 8) | buf[pos++];
        if ((tag & 0x80) != 0) {
            if (pos >= len) return -1;
            tag = (tag << 8) | buf[pos++];
        }
    }
    if (pos >= len) return -1;
    size_t vLen = buf[pos++];
    if (vLen == 0x81) {
        if (pos >= len) return -1;
        vLen = buf[pos++];
    } else if (vLen == 0x82) {
        if (pos + 2 > len) return -1;
        vLen = ((size_t)buf[pos] << 8) | buf[pos + 1];
        pos += 2;
    } else if (vLen == 0x83) {
        if (pos + 3 > len) return -1;
        vLen = ((size_t)buf[pos] << 16) | ((size_t)buf[pos + 1] << 8) | buf[pos + 2];
        pos += 3;
    } else if ((vLen & 0x80) != 0) {
        return -1;
    }
    if (pos + vLen > len) return -1;

    out->tag = tag;
    out->headerLen = pos;
    out->valueLen = vLen;
    out->raw = buf;
    out->value = buf + pos;
    return (int)(pos + vLen);
}

int nfc_bac_unwrap_response(nfc_bac_session_t *session,
                            const uint8_t *resp, size_t respLen,
                            uint8_t *outData, size_t outCap,
                            uint16_t *outInnerSW) {
    if (!session || !session->active || !resp || respLen < 14) return -1;
    ssc_increment(session->ssc);

    nfc_tlv_t t87 = {0}, t99 = {0}, t8e = {0};
    bool has87 = false, has99 = false, has8e = false;
    size_t pos = 0;
    while (pos < respLen) {
        nfc_tlv_t t;
        int adv = nfc_tlv_next(resp + pos, respLen - pos, &t);
        if (adv <= 0) return -1;
        if (t.tag == 0x87) { t87 = t; has87 = true; }
        else if (t.tag == 0x99) { t99 = t; has99 = true; }
        else if (t.tag == 0x8E) { t8e = t; has8e = true; }
        pos += (size_t)adv;
    }
    if (!has99 || !has8e || t99.valueLen != 2 || t8e.valueLen != 8) return -1;

    // Verify MAC over SSC || raw(DO'87') || raw(DO'99')
    size_t kLen = 8 + (has87 ? (t87.headerLen + t87.valueLen) : 0) + (t99.headerLen + t99.valueLen);
    if (kLen > 600) return -1;
    uint8_t kBuf[600];
    size_t kp = 0;
    memcpy(kBuf + kp, session->ssc, 8); kp += 8;
    if (has87) {
        size_t n87 = t87.headerLen + t87.valueLen;
        memcpy(kBuf + kp, t87.raw, n87); kp += n87;
    }
    size_t n99 = t99.headerLen + t99.valueLen;
    memcpy(kBuf + kp, t99.raw, n99); kp += n99;

    uint8_t expectedCC[8];
    nfc_retail_mac(session->ksMac, kBuf, kp, expectedCC);
    if (memcmp(expectedCC, t8e.value, 8) != 0) return -2;

    if (outInnerSW) {
        *outInnerSW = (uint16_t)(((uint16_t)t99.value[0] << 8) | t99.value[1]);
    }

    if (!has87) return 0;
    if (t87.valueLen < 9 || t87.value[0] != 0x01) return -3;
    size_t encLen = t87.valueLen - 1;
    if ((encLen % 8) != 0 || encLen > 512) return -3;

    uint8_t dec[512];
    uint8_t iv[8] = {0};
    if (nfc_3des_cbc_decrypt(session->ksEnc, iv, t87.value + 1, encLen, dec) != 0) return -3;
    int plainLen = nfc_iso9797_unpad_m2(dec, encLen);
    if (plainLen < 0 || (size_t)plainLen > outCap) return -3;
    if (plainLen > 0 && outData) memcpy(outData, dec, (size_t)plainLen);
    return plainLen;
}

// ============================================================================
// 4. ICAO 9303 Data Group Parsers (EF.CardAccess, EF.COM, DG1, DG2)
// ============================================================================

static bool bytes_contains(const uint8_t *hay, size_t hLen, const uint8_t *needle, size_t nLen) {
    if (nLen == 0 || hLen < nLen) return false;
    for (size_t i = 0; i + nLen <= hLen; i++) {
        if (memcmp(hay + i, needle, nLen) == 0) return true;
    }
    return false;
}

int nfc_icao_parse_card_access(const uint8_t *data, size_t len, char *out, size_t outCap) {
    if (!data || len == 0 || !out || outCap < 32) return 0;
    out[0] = '\0';
    // Known ICAO 9303 / BSI TR-03110 OID byte sequences (under 0.4.0.127.0.7.2.2.4 = 04 00 7F 00 07 02 02 04)
    struct { const uint8_t oid[10]; size_t oidLen; const char *name; } known[] = {
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x02,0x01}, 10, "PACE-ECDH-GM-3DES" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x02,0x02}, 10, "PACE-ECDH-GM-AES-128" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x02,0x03}, 10, "PACE-ECDH-GM-AES-192" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x02,0x04}, 10, "PACE-ECDH-GM-AES-256" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x01,0x02}, 10, "PACE-DH-GM-AES-128" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x04,0x02}, 10, "PACE-ECDH-IM-AES-128" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x04,0x04}, 10, "PACE-ECDH-IM-AES-256" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x06,0x02}, 10, "PACE-ECDH-CAM-AES-128" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x03,0x02,0x01}, 10, "CA-ECDH-3DES" },
        { {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x03,0x02,0x02}, 10, "CA-ECDH-AES-128" },
        { {0x67,0x81,0x08,0x01,0x01,0x01,0x00,0x00,0x00,0x00},  6, "ActiveAuth (AA)" },
    };
    size_t pos = 0;
    for (size_t i = 0; i < sizeof(known) / sizeof(known[0]); i++) {
        if (bytes_contains(data, len, known[i].oid, known[i].oidLen)) {
            int n = snprintf(out + pos, outCap - pos, "%s%s", pos ? ", " : "", known[i].name);
            if (n > 0 && pos + (size_t)n < outCap) pos += (size_t)n;
        }
    }
    if (pos == 0) {
        pos = (size_t)snprintf(out, outCap, "EF.CardAccess (%zu 字节)", len);
    }
    return (int)pos;
}

int nfc_icao_parse_com(const uint8_t *data, size_t len, char *out, size_t outCap) {
    if (!data || len < 4 || !out || outCap < 32) return 0;
    out[0] = '\0';
    nfc_tlv_t outer;
    if (nfc_tlv_next(data, len, &outer) <= 0 || outer.tag != 0x60) return 0;
    size_t p = 0;
    size_t outPos = 0;
    while (p < outer.valueLen) {
        nfc_tlv_t t;
        int adv = nfc_tlv_next(outer.value + p, outer.valueLen - p, &t);
        if (adv <= 0) break;
        if (t.tag == 0x5C) {
            for (size_t i = 0; i < t.valueLen; i++) {
                const char *dg = NULL;
                switch (t.value[i]) {
                    case 0x61: dg = "DG1(机读资料)"; break;
                    case 0x75: dg = "DG2(人像照片)"; break;
                    case 0x63: dg = "DG3(指纹-EAC)"; break;
                    case 0x76: dg = "DG4(虹膜-EAC)"; break;
                    case 0x6B: dg = "DG11(个人附加)"; break;
                    case 0x6C: dg = "DG12(签发信息)"; break;
                    case 0x6E: dg = "DG14(安全参数)"; break;
                    case 0x6F: dg = "DG15(芯片公钥)"; break;
                    default: break;
                }
                if (dg) {
                    int n = snprintf(out + outPos, outCap - outPos, "%s%s", outPos ? ", " : "", dg);
                    if (n > 0 && outPos + (size_t)n < outCap) outPos += (size_t)n;
                }
            }
        }
        p += (size_t)adv;
    }
    return (int)outPos;
}

static void format_yymmdd(const char *src6, bool isExpiry, char *dst, size_t cap) {
    if (!src6 || strlen(src6) < 6) { snprintf(dst, cap, "-"); return; }
    int yy = (src6[0] - '0') * 10 + (src6[1] - '0');
    int yyyy = isExpiry ? (2000 + yy) : ((yy > 30) ? (1900 + yy) : (2000 + yy));
    snprintf(dst, cap, "%04d-%c%c-%c%c", yyyy, src6[2], src6[3], src6[4], src6[5]);
}

static void clean_mrz_name(const char *src, size_t len, char *dst, size_t cap) {
    size_t o = 0;
    bool prevSpace = true;
    for (size_t i = 0; i < len && o + 1 < cap; i++) {
        char c = src[i];
        if (c == '<') {
            if (!prevSpace) { dst[o++] = ' '; prevSpace = true; }
        } else {
            dst[o++] = c;
            prevSpace = false;
        }
    }
    while (o > 0 && dst[o - 1] == ' ') o--;
    dst[o] = '\0';
}

bool nfc_icao_parse_dg1(const uint8_t *data, size_t len, nfc_icao_dg1_t *out) {
    if (!data || !out || len < 10) return false;
    memset(out, 0, sizeof(*out));
    nfc_tlv_t outer;
    if (nfc_tlv_next(data, len, &outer) <= 0 || outer.tag != 0x61) return false;
    nfc_tlv_t inner;
    if (nfc_tlv_next(outer.value, outer.valueLen, &inner) <= 0 || inner.tag != 0x5F1F) return false;

    const char *mrz = (const char *)inner.value;
    size_t mLen = inner.valueLen;
    size_t cp = mLen < sizeof(out->rawMRZ) - 1 ? mLen : sizeof(out->rawMRZ) - 1;
    memcpy(out->rawMRZ, mrz, cp);
    out->rawMRZ[cp] = '\0';

    if (mLen == 88) {
        // TD3 Passport (2 x 44 chars)
        clean_mrz_name(mrz, 2, out->docType, sizeof(out->docType));
        clean_mrz_name(mrz + 2, 3, out->issuingState, sizeof(out->issuingState));
        // Name field: mrz[5..43], separated by "<<"
        const char *nameStart = mrz + 5;
        const char *sep = NULL;
        for (int i = 0; i < 38; i++) {
            if (nameStart[i] == '<' && nameStart[i + 1] == '<') { sep = nameStart + i; break; }
        }
        if (sep) {
            clean_mrz_name(nameStart, (size_t)(sep - nameStart), out->surname, sizeof(out->surname));
            clean_mrz_name(sep + 2, (size_t)((mrz + 44) - (sep + 2)), out->givenNames, sizeof(out->givenNames));
        } else {
            clean_mrz_name(nameStart, 39, out->surname, sizeof(out->surname));
        }
        const char *l2 = mrz + 44;
        clean_mrz_name(l2, 9, out->docNumber, sizeof(out->docNumber));
        clean_mrz_name(l2 + 10, 3, out->nationality, sizeof(out->nationality));
        format_yymmdd(l2 + 13, false, out->birthDate, sizeof(out->birthDate));
        out->sex[0] = (l2[20] == 'M' || l2[20] == 'F') ? l2[20] : '-';
        out->sex[1] = '\0';
        format_yymmdd(l2 + 21, true, out->expiryDate, sizeof(out->expiryDate));
        clean_mrz_name(l2 + 28, 14, out->optionalData, sizeof(out->optionalData));
        return true;
    } else if (mLen == 90) {
        // TD1 ID Card / Permit (3 x 30 chars)
        clean_mrz_name(mrz, 2, out->docType, sizeof(out->docType));
        clean_mrz_name(mrz + 2, 3, out->issuingState, sizeof(out->issuingState));
        clean_mrz_name(mrz + 5, 9, out->docNumber, sizeof(out->docNumber));
        const char *l2 = mrz + 30;
        format_yymmdd(l2, false, out->birthDate, sizeof(out->birthDate));
        out->sex[0] = (l2[7] == 'M' || l2[7] == 'F') ? l2[7] : '-';
        out->sex[1] = '\0';
        format_yymmdd(l2 + 8, true, out->expiryDate, sizeof(out->expiryDate));
        clean_mrz_name(l2 + 15, 3, out->nationality, sizeof(out->nationality));
        const char *l3 = mrz + 60;
        const char *sep = NULL;
        for (int i = 0; i < 29; i++) {
            if (l3[i] == '<' && l3[i + 1] == '<') { sep = l3 + i; break; }
        }
        if (sep) {
            clean_mrz_name(l3, (size_t)(sep - l3), out->surname, sizeof(out->surname));
            clean_mrz_name(sep + 2, (size_t)((l3 + 30) - (sep + 2)), out->givenNames, sizeof(out->givenNames));
        } else {
            clean_mrz_name(l3, 30, out->surname, sizeof(out->surname));
        }
        return true;
    }
    return true;
}

bool nfc_icao_extract_dg2_image(const uint8_t *data, size_t len,
                                const uint8_t **outImgPtr, size_t *outImgLen,
                                char *outFmt, size_t outFmtCap) {
    if (!data || len < 32 || !outImgPtr || !outImgLen) return false;
    // Search for JPEG (FF D8 FF), JP2 box (00 00 00 0C 6A 50 20 20), or J2K codestream (FF 4F FF 51)
    for (size_t i = 0; i + 8 <= len; i++) {
        if (data[i] == 0xFF && data[i + 1] == 0xD8 && data[i + 2] == 0xFF) {
            *outImgPtr = data + i;
            *outImgLen = len - i;
            if (outFmt && outFmtCap) snprintf(outFmt, outFmtCap, "JPEG");
            return true;
        }
        if (data[i] == 0x00 && data[i + 1] == 0x00 && data[i + 2] == 0x00 && data[i + 3] == 0x0C &&
            data[i + 4] == 0x6A && data[i + 5] == 0x50 && data[i + 6] == 0x20 && data[i + 7] == 0x20) {
            *outImgPtr = data + i;
            *outImgLen = len - i;
            if (outFmt && outFmtCap) snprintf(outFmt, outFmtCap, "JP2");
            return true;
        }
        if (data[i] == 0xFF && data[i + 1] == 0x4F && data[i + 2] == 0xFF && data[i + 3] == 0x51) {
            *outImgPtr = data + i;
            *outImgLen = len - i;
            if (outFmt && outFmtCap) snprintf(outFmt, outFmtCap, "J2K");
            return true;
        }
    }
    return false;
}

// ============================================================================
// 5. Smartcard Parsers: EMV/PBOC, China T-Union, FeliCa Suica, NTAG
// ============================================================================

int nfc_bcd_to_str(const uint8_t *bcd, size_t len, char *out, size_t outCap) {
    if (!bcd || !out || outCap == 0) return 0;
    size_t pos = 0;
    for (size_t i = 0; i < len && pos + 1 < outCap; i++) {
        uint8_t hi = (uint8_t)((bcd[i] >> 4) & 0x0F);
        uint8_t lo = (uint8_t)(bcd[i] & 0x0F);
        if (hi == 0x0F) break;
        out[pos++] = (char)(hi < 10 ? ('0' + hi) : ('A' + hi - 10));
        if (pos + 1 >= outCap || lo == 0x0F) break;
        out[pos++] = (char)(lo < 10 ? ('0' + lo) : ('A' + lo - 10));
    }
    out[pos] = '\0';
    return (int)pos;
}

bool nfc_pboc_parse_transit_log(const uint8_t *rec, size_t len, char *out, size_t outCap) {
    if (!rec || len < 23 || !out || outCap < 64) return false;
    // Standard PBOC 23-byte transaction log (SFI 24 / 0x18):
    // [0..1]=ATC, [2..4]=overdraft, [5..8]=amount(fen BE), [9]=txType (02=充值, 06/09=消费),
    // [10..15]=terminal(6B), [16..19]=date YYYYMMDD(BCD), [20..22]=time HHMMSS(BCD)
    uint32_t fen = ((uint32_t)rec[5] << 24) | ((uint32_t)rec[6] << 16) | ((uint32_t)rec[7] << 8) | rec[8];
    if (fen == 0 && rec[16] == 0 && rec[17] == 0) return false;
    const char *typeStr = (rec[9] == 0x02) ? "充值" : ((rec[9] == 0x06 || rec[9] == 0x09) ? "消费" : "交易");
    char dateStr[12], timeStr[10];
    nfc_bcd_to_str(rec + 16, 4, dateStr, sizeof(dateStr));
    nfc_bcd_to_str(rec + 20, 3, timeStr, sizeof(timeStr));
    snprintf(out, outCap, "%c%c%c%c-%c%c-%c%c %c%c:%c%c  %s  ¥%u.%02u",
             dateStr[0], dateStr[1], dateStr[2], dateStr[3],
             dateStr[4], dateStr[5], dateStr[6], dateStr[7],
             timeStr[0], timeStr[1], timeStr[2], timeStr[3],
             typeStr, fen / 100U, fen % 100U);
    return true;
}

bool nfc_felica_parse_suica_block(const uint8_t blk[16], int *outBalanceJPY, char *outLine, size_t outCap) {
    if (!blk) return false;
    // All-zero block = empty entry
    bool any = false;
    for (int i = 0; i < 16; i++) if (blk[i]) { any = true; break; }
    if (!any) return false;

    uint16_t dateRaw = (uint16_t)(((uint16_t)blk[4] << 8) | blk[5]);
    int year  = 2000 + ((dateRaw >> 9) & 0x7F);
    int month = (dateRaw >> 5) & 0x0F;
    int day   = dateRaw & 0x1F;
    int bal   = (int)((uint16_t)blk[10] | ((uint16_t)blk[11] << 8));
    if (outBalanceJPY) *outBalanceJPY = bal;

    const char *proc = "使用";
    switch (blk[1]) {
        case 0x01: proc = "检票出站"; break;
        case 0x02: proc = "充值"; break;
        case 0x03: case 0x04: case 0x05: proc = "购票/精算"; break;
        case 0x0D: case 0x0F: proc = "巴士"; break;
        case 0x46: case 0x48: case 0x49: case 0xC7: proc = "物贩消费"; break;
        default: break;
    }
    if (outLine && outCap > 0) {
        snprintf(outLine, outCap, "%04d-%02d-%02d  %-8s  余额 ¥%d (JPY)", year, month, day, proc, bal);
    }
    return true;
}

void nfc_ntag_describe_version(const uint8_t ver[8], char *out, size_t outCap) {
    if (!ver || !out || outCap == 0) return;
    const char *vendor = (ver[1] == 0x04) ? "NXP" : "其他厂商";
    const char *model = "Ultralight / NTAG";
    if (ver[2] == 0x04) {
        switch (ver[6]) {
            case 0x0F: model = "NTAG213 (144 字节用户区)"; break;
            case 0x11: model = "NTAG215 (504 字节用户区)"; break;
            case 0x13: model = "NTAG216 (888 字节用户区)"; break;
            default:   model = "NTAG21x"; break;
        }
    } else if (ver[2] == 0x03) {
        model = (ver[6] == 0x0B) ? "MIFARE Ultralight EV1 (48B)" : "MIFARE Ultralight EV1 (128B)";
    }
    snprintf(out, outCap, "%s %s (版本 %u.%u)", vendor, model, ver[4], ver[5]);
}
