#include "NFCForgeCryptoPro.h"
#include "NFCForgePassportCore.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>

// ============================================================================
// 1. SHA-256 (FIPS 180-4)
// ============================================================================

static inline uint32_t rotr32(uint32_t x, unsigned n) { return (x >> n) | (x << (32 - n)); }

static const uint32_t kSha256K[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
};

static void sha256_compress(uint32_t st[8], const uint8_t blk[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)blk[i*4] << 24) | ((uint32_t)blk[i*4+1] << 16) |
               ((uint32_t)blk[i*4+2] << 8) | blk[i*4+3];
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i-15], 7) ^ rotr32(w[i-15], 18) ^ (w[i-15] >> 3);
        uint32_t s1 = rotr32(w[i-2], 17) ^ rotr32(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint32_t a=st[0], b=st[1], c=st[2], d=st[3], e=st[4], f=st[5], g=st[6], h=st[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + kSha256K[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    st[0]+=a; st[1]+=b; st[2]+=c; st[3]+=d; st[4]+=e; st[5]+=f; st[6]+=g; st[7]+=h;
}

void nfc_sha256(const uint8_t *data, size_t len, uint8_t out32[32]) {
    uint32_t st[8] = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    };
    size_t i = 0;
    while (i + 64 <= len) { sha256_compress(st, data + i); i += 64; }
    uint8_t tail[128];
    memset(tail, 0, sizeof(tail));
    size_t rem = len - i;
    if (rem > 0 && data) memcpy(tail, data + i, rem);
    tail[rem] = 0x80;
    size_t padLen = (rem < 56) ? 64 : 128;
    uint64_t bits = (uint64_t)len * 8ULL;
    for (int j = 0; j < 8; j++) tail[padLen - 1 - j] = (uint8_t)(bits >> (j * 8));
    sha256_compress(st, tail);
    if (padLen == 128) sha256_compress(st, tail + 64);
    for (int j = 0; j < 8; j++) {
        out32[j*4]   = (uint8_t)(st[j] >> 24);
        out32[j*4+1] = (uint8_t)(st[j] >> 16);
        out32[j*4+2] = (uint8_t)(st[j] >> 8);
        out32[j*4+3] = (uint8_t)(st[j]);
    }
}

// ============================================================================
// 2. AES-128 / AES-256 (FIPS 197) + CBC + AES-CMAC (RFC 4493)
// ============================================================================

static const uint8_t kAesSbox[256] = {
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16
};

static const uint8_t kAesInvSbox[256] = {
    0x52,0x09,0x6a,0xd5,0x30,0x36,0xa5,0x38,0xbf,0x40,0xa3,0x9e,0x81,0xf3,0xd7,0xfb,
    0x7c,0xe3,0x39,0x82,0x9b,0x2f,0xff,0x87,0x34,0x8e,0x43,0x44,0xc4,0xde,0xe9,0xcb,
    0x54,0x7b,0x94,0x32,0xa6,0xc2,0x23,0x3d,0xee,0x4c,0x95,0x0b,0x42,0xfa,0xc3,0x4e,
    0x08,0x2e,0xa1,0x66,0x28,0xd9,0x24,0xb2,0x76,0x5b,0xa2,0x49,0x6d,0x8b,0xd1,0x25,
    0x72,0xf8,0xf6,0x64,0x86,0x68,0x98,0x16,0xd4,0xa4,0x5c,0xcc,0x5d,0x65,0xb6,0x92,
    0x6c,0x70,0x48,0x50,0xfd,0xed,0xb9,0xda,0x5e,0x15,0x46,0x57,0xa7,0x8d,0x9d,0x84,
    0x90,0xd8,0xab,0x00,0x8c,0xbc,0xd3,0x0a,0xf7,0xe4,0x58,0x05,0xb8,0xb3,0x45,0x06,
    0xd0,0x2c,0x1e,0x8f,0xca,0x3f,0x0f,0x02,0xc1,0xaf,0xbd,0x03,0x01,0x13,0x8a,0x6b,
    0x3a,0x91,0x11,0x41,0x4f,0x67,0xdc,0xea,0x97,0xf2,0xcf,0xce,0xf0,0xb4,0xe6,0x73,
    0x96,0xac,0x74,0x22,0xe7,0xad,0x35,0x85,0xe2,0xf9,0x37,0xe8,0x1c,0x75,0xdf,0x6e,
    0x47,0xf1,0x1a,0x71,0x1d,0x29,0xc5,0x89,0x6f,0xb7,0x62,0x0e,0xaa,0x18,0xbe,0x1b,
    0xfc,0x56,0x3e,0x4b,0xc6,0xd2,0x79,0x20,0x9a,0xdb,0xc0,0xfe,0x78,0xcd,0x5a,0xf4,
    0x1f,0xdd,0xa8,0x33,0x88,0x07,0xc7,0x31,0xb1,0x12,0x10,0x59,0x27,0x80,0xec,0x5f,
    0x60,0x51,0x7f,0xa9,0x19,0xb5,0x4a,0x0d,0x2d,0xe5,0x7a,0x9f,0x93,0xc9,0x9c,0xef,
    0xa0,0xe0,0x3b,0x4d,0xae,0x2a,0xf5,0xb0,0xc8,0xeb,0xbb,0x3c,0x83,0x53,0x99,0x61,
    0x17,0x2b,0x04,0x7e,0xba,0x77,0xd6,0x26,0xe1,0x69,0x14,0x63,0x55,0x21,0x0c,0x7d
};

static const uint8_t kAesRcon[11] = { 0x00,0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36 };

static inline uint8_t xtime(uint8_t x) { return (uint8_t)((x << 1) ^ ((x & 0x80) ? 0x1b : 0x00)); }
static inline uint8_t gmul(uint8_t a, uint8_t b) {
    uint8_t p = 0;
    for (int i = 0; i < 8; i++) {
        if (b & 1) p ^= a;
        a = xtime(a);
        b >>= 1;
    }
    return p;
}

static int aes_expand_key(const uint8_t *key, size_t keyLen, uint8_t rk[240]) {
    int nk = (keyLen == 32) ? 8 : ((keyLen == 24) ? 6 : 4);
    int nr = nk + 6;
    memcpy(rk, key, (size_t)(nk * 4));
    uint8_t tmp[4];
    int i = nk;
    while (i < 4 * (nr + 1)) {
        memcpy(tmp, rk + (i - 1) * 4, 4);
        if ((i % nk) == 0) {
            uint8_t t = tmp[0];
            tmp[0] = kAesSbox[tmp[1]] ^ kAesRcon[i / nk];
            tmp[1] = kAesSbox[tmp[2]];
            tmp[2] = kAesSbox[tmp[3]];
            tmp[3] = kAesSbox[t];
        } else if (nk > 6 && (i % nk) == 4) {
            for (int j = 0; j < 4; j++) tmp[j] = kAesSbox[tmp[j]];
        }
        for (int j = 0; j < 4; j++) rk[i * 4 + j] = rk[(i - nk) * 4 + j] ^ tmp[j];
        i++;
    }
    return nr;
}

void nfc_aes_encrypt_block(const uint8_t *key, size_t keyLen, const uint8_t in[16], uint8_t out[16]) {
    uint8_t rk[240];
    int nr = aes_expand_key(key, keyLen, rk);
    uint8_t s[16];
    for (int i = 0; i < 16; i++) s[i] = in[i] ^ rk[i];
    for (int r = 1; r <= nr; r++) {
        for (int i = 0; i < 16; i++) s[i] = kAesSbox[s[i]];
        uint8_t t;
        t = s[1]; s[1] = s[5]; s[5] = s[9]; s[9] = s[13]; s[13] = t;
        t = s[2]; s[2] = s[10]; s[10] = t; t = s[6]; s[6] = s[14]; s[14] = t;
        t = s[15]; s[15] = s[11]; s[11] = s[7]; s[7] = s[3]; s[3] = t;
        if (r < nr) {
            for (int c = 0; c < 4; c++) {
                uint8_t *col = s + c * 4;
                uint8_t a0 = col[0], a1 = col[1], a2 = col[2], a3 = col[3];
                uint8_t xr = a0 ^ a1 ^ a2 ^ a3;
                col[0] ^= xr ^ xtime(a0 ^ a1);
                col[1] ^= xr ^ xtime(a1 ^ a2);
                col[2] ^= xr ^ xtime(a2 ^ a3);
                col[3] ^= xr ^ xtime(a3 ^ a0);
            }
        }
        for (int i = 0; i < 16; i++) s[i] ^= rk[r * 16 + i];
    }
    memcpy(out, s, 16);
}

void nfc_aes_decrypt_block(const uint8_t *key, size_t keyLen, const uint8_t in[16], uint8_t out[16]) {
    uint8_t rk[240];
    int nr = aes_expand_key(key, keyLen, rk);
    uint8_t s[16];
    for (int i = 0; i < 16; i++) s[i] = in[i] ^ rk[nr * 16 + i];
    for (int r = nr - 1; r >= 0; r--) {
        uint8_t t;
        t = s[13]; s[13] = s[9]; s[9] = s[5]; s[5] = s[1]; s[1] = t;
        t = s[2]; s[2] = s[10]; s[10] = t; t = s[6]; s[6] = s[14]; s[14] = t;
        t = s[3]; s[3] = s[7]; s[7] = s[11]; s[11] = s[15]; s[15] = t;
        for (int i = 0; i < 16; i++) s[i] = kAesInvSbox[s[i]];
        for (int i = 0; i < 16; i++) s[i] ^= rk[r * 16 + i];
        if (r > 0) {
            for (int c = 0; c < 4; c++) {
                uint8_t *col = s + c * 4;
                uint8_t a0 = col[0], a1 = col[1], a2 = col[2], a3 = col[3];
                col[0] = gmul(a0,14)^gmul(a1,11)^gmul(a2,13)^gmul(a3,9);
                col[1] = gmul(a0,9)^gmul(a1,14)^gmul(a2,11)^gmul(a3,13);
                col[2] = gmul(a0,13)^gmul(a1,9)^gmul(a2,14)^gmul(a3,11);
                col[3] = gmul(a0,11)^gmul(a1,13)^gmul(a2,9)^gmul(a3,14);
            }
        }
    }
    memcpy(out, s, 16);
}

int nfc_aes_cbc_encrypt(const uint8_t *key, size_t keyLen, const uint8_t iv[16],
                        const uint8_t *in, size_t len, uint8_t *out) {
    if (!key || !iv || !in || !out || (len % 16) != 0) return -1;
    uint8_t prev[16];
    memcpy(prev, iv, 16);
    for (size_t i = 0; i < len; i += 16) {
        uint8_t x[16];
        for (int j = 0; j < 16; j++) x[j] = in[i + j] ^ prev[j];
        nfc_aes_encrypt_block(key, keyLen, x, out + i);
        memcpy(prev, out + i, 16);
    }
    return 0;
}

int nfc_aes_cbc_decrypt(const uint8_t *key, size_t keyLen, const uint8_t iv[16],
                        const uint8_t *in, size_t len, uint8_t *out) {
    if (!key || !iv || !in || !out || (len % 16) != 0) return -1;
    uint8_t prev[16];
    memcpy(prev, iv, 16);
    for (size_t i = 0; i < len; i += 16) {
        uint8_t ct[16], dec[16];
        memcpy(ct, in + i, 16);
        nfc_aes_decrypt_block(key, keyLen, ct, dec);
        for (int j = 0; j < 16; j++) out[i + j] = dec[j] ^ prev[j];
        memcpy(prev, ct, 16);
    }
    return 0;
}

static void cmac_leftshift(const uint8_t in[16], uint8_t out[16]) {
    uint8_t overflow = 0;
    for (int i = 15; i >= 0; i--) {
        out[i] = (uint8_t)((in[i] << 1) | overflow);
        overflow = (in[i] & 0x80) ? 1 : 0;
    }
}

void nfc_aes_cmac(const uint8_t *key, size_t keyLen, const uint8_t *msg, size_t len, uint8_t mac16[16]) {
    uint8_t zero[16] = {0}, L[16], K1[16], K2[16];
    nfc_aes_encrypt_block(key, keyLen, zero, L);
    cmac_leftshift(L, K1);
    if (L[0] & 0x80) K1[15] ^= 0x87;
    cmac_leftshift(K1, K2);
    if (K1[0] & 0x80) K2[15] ^= 0x87;

    size_t n = (len + 15) / 16;
    bool complete = (n > 0) && ((len % 16) == 0);
    if (n == 0) { n = 1; complete = false; }

    uint8_t last[16];
    memset(last, 0, 16);
    if (complete) {
        for (int j = 0; j < 16; j++) last[j] = msg[(n - 1) * 16 + j] ^ K1[j];
    } else {
        size_t rem = len - (n - 1) * 16;
        if (rem > 0 && msg) memcpy(last, msg + (n - 1) * 16, rem);
        last[rem] = 0x80;
        for (int j = 0; j < 16; j++) last[j] ^= K2[j];
    }

    uint8_t X[16] = {0}, Y[16];
    for (size_t i = 0; i + 1 < n; i++) {
        for (int j = 0; j < 16; j++) Y[j] = X[j] ^ msg[i * 16 + j];
        nfc_aes_encrypt_block(key, keyLen, Y, X);
    }
    for (int j = 0; j < 16; j++) Y[j] = X[j] ^ last[j];
    nfc_aes_encrypt_block(key, keyLen, Y, mac16);
}

// ============================================================================
// 3. 256-bit Prime Field & Elliptic Curve Arithmetic (P-256 & BrainpoolP256r1)
// ============================================================================

typedef struct { uint64_t w[4]; } u256_t;
typedef struct { u256_t p, a, b, gx, gy, n; } ec_params_t;

static void u256_from_be(const uint8_t in[32], u256_t *out) {
    for (int i = 0; i < 4; i++) {
        const uint8_t *p = in + (3 - i) * 8;
        out->w[i] = ((uint64_t)p[0] << 56) | ((uint64_t)p[1] << 48) | ((uint64_t)p[2] << 40) | ((uint64_t)p[3] << 32) |
                    ((uint64_t)p[4] << 24) | ((uint64_t)p[5] << 16) | ((uint64_t)p[6] << 8)  | (uint64_t)p[7];
    }
}

static void u256_to_be(const u256_t *in, uint8_t out[32]) {
    for (int i = 0; i < 4; i++) {
        uint64_t v = in->w[3 - i];
        for (int j = 0; j < 8; j++) out[i * 8 + j] = (uint8_t)(v >> ((7 - j) * 8));
    }
}

static int u256_cmp(const u256_t *a, const u256_t *b) {
    for (int i = 3; i >= 0; i--) {
        if (a->w[i] < b->w[i]) return -1;
        if (a->w[i] > b->w[i]) return 1;
    }
    return 0;
}

static bool u256_is_zero(const u256_t *a) {
    return (a->w[0] | a->w[1] | a->w[2] | a->w[3]) == 0;
}

static uint64_t u256_add_raw(const u256_t *a, const u256_t *b, u256_t *out) {
    __uint128_t c = 0;
    for (int i = 0; i < 4; i++) {
        c += (__uint128_t)a->w[i] + b->w[i];
        out->w[i] = (uint64_t)c;
        c >>= 64;
    }
    return (uint64_t)c;
}

static uint64_t u256_sub_raw(const u256_t *a, const u256_t *b, u256_t *out) {
    __uint128_t borrow = 0;
    for (int i = 0; i < 4; i++) {
        __uint128_t ai = a->w[i];
        __uint128_t bi = (__uint128_t)b->w[i] + borrow;
        out->w[i] = (uint64_t)(ai - bi);
        borrow = (ai < bi) ? 1 : 0;
    }
    return (uint64_t)borrow;
}

static void fe_add(const u256_t *a, const u256_t *b, const u256_t *p, u256_t *out) {
    u256_t r;
    uint64_t c = u256_add_raw(a, b, &r);
    if (c || u256_cmp(&r, p) >= 0) u256_sub_raw(&r, p, &r);
    *out = r;
}

static void fe_sub(const u256_t *a, const u256_t *b, const u256_t *p, u256_t *out) {
    u256_t r;
    if (u256_sub_raw(a, b, &r)) u256_add_raw(&r, p, &r);
    *out = r;
}

static void fe_mul(const u256_t *a, const u256_t *b, const u256_t *p, u256_t *out) {
    // Double-and-add mod p (256 steps, zero curve-specific reduction bugs, ~2us on arm64)
    u256_t acc = {{0, 0, 0, 0}};
    u256_t addend = *a;
    while (u256_cmp(&addend, p) >= 0) u256_sub_raw(&addend, p, &addend);
    for (int i = 0; i < 256; i++) {
        if ((b->w[i >> 6] >> (i & 63)) & 1ULL) {
            fe_add(&acc, &addend, p, &acc);
        }
        fe_add(&addend, &addend, p, &addend);
    }
    *out = acc;
}

static void fe_sqr(const u256_t *a, const u256_t *p, u256_t *out) { fe_mul(a, a, p, out); }

static void fe_inv(const u256_t *a, const u256_t *p, u256_t *out) {
    // Fermat: a^(p-2) mod p
    u256_t two = {{2, 0, 0, 0}}, exp;
    u256_sub_raw(p, &two, &exp);
    u256_t res = {{1, 0, 0, 0}};
    u256_t base = *a;
    for (int i = 0; i < 256; i++) {
        if ((exp.w[i >> 6] >> (i & 63)) & 1ULL) fe_mul(&res, &base, p, &res);
        fe_sqr(&base, p, &base);
    }
    *out = res;
}

typedef struct { u256_t x, y, z; bool inf; } jac_pt_t;

static void jac_double(const ec_params_t *c, const jac_pt_t *P, jac_pt_t *R) {
    if (P->inf || u256_is_zero(&P->y)) { R->inf = true; return; }
    u256_t xx, yy, yyyy, zz, s, m, t1, t2, x3, y3, z3;
    fe_sqr(&P->x, &c->p, &xx);
    fe_sqr(&P->y, &c->p, &yy);
    fe_sqr(&yy, &c->p, &yyyy);
    fe_sqr(&P->z, &c->p, &zz);
    // S = 4*X*Y^2
    fe_mul(&P->x, &yy, &c->p, &s);
    fe_add(&s, &s, &c->p, &s);
    fe_add(&s, &s, &c->p, &s);
    // M = 3*X^2 + a*Z^4
    fe_add(&xx, &xx, &c->p, &m);
    fe_add(&m, &xx, &c->p, &m);
    fe_sqr(&zz, &c->p, &t1);
    fe_mul(&c->a, &t1, &c->p, &t2);
    fe_add(&m, &t2, &c->p, &m);
    // X3 = M^2 - 2*S
    fe_sqr(&m, &c->p, &x3);
    fe_sub(&x3, &s, &c->p, &x3);
    fe_sub(&x3, &s, &c->p, &x3);
    // Y3 = M*(S - X3) - 8*Y^4
    fe_sub(&s, &x3, &c->p, &t1);
    fe_mul(&m, &t1, &c->p, &y3);
    fe_add(&yyyy, &yyyy, &c->p, &t2);
    fe_add(&t2, &t2, &c->p, &t2);
    fe_add(&t2, &t2, &c->p, &t2);
    fe_sub(&y3, &t2, &c->p, &y3);
    // Z3 = 2*Y*Z
    fe_mul(&P->y, &P->z, &c->p, &z3);
    fe_add(&z3, &z3, &c->p, &z3);
    R->x = x3; R->y = y3; R->z = z3; R->inf = false;
}

static void jac_add(const ec_params_t *c, const jac_pt_t *P, const jac_pt_t *Q, jac_pt_t *R) {
    if (P->inf) { *R = *Q; return; }
    if (Q->inf) { *R = *P; return; }
    u256_t z1z1, z2z2, u1, u2, s1, s2, h, hh, hhh, r, v, x3, y3, z3, t1;
    fe_sqr(&P->z, &c->p, &z1z1);
    fe_sqr(&Q->z, &c->p, &z2z2);
    fe_mul(&P->x, &z2z2, &c->p, &u1);
    fe_mul(&Q->x, &z1z1, &c->p, &u2);
    fe_mul(&Q->z, &z2z2, &c->p, &t1);
    fe_mul(&P->y, &t1, &c->p, &s1);
    fe_mul(&P->z, &z1z1, &c->p, &t1);
    fe_mul(&Q->y, &t1, &c->p, &s2);
    if (u256_cmp(&u1, &u2) == 0) {
        if (u256_cmp(&s1, &s2) == 0) { jac_double(c, P, R); return; }
        R->inf = true; return;
    }
    fe_sub(&u2, &u1, &c->p, &h);
    fe_sub(&s2, &s1, &c->p, &r);
    fe_sqr(&h, &c->p, &hh);
    fe_mul(&h, &hh, &c->p, &hhh);
    fe_mul(&u1, &hh, &c->p, &v);
    // X3 = r^2 - hhh - 2*v
    fe_sqr(&r, &c->p, &x3);
    fe_sub(&x3, &hhh, &c->p, &x3);
    fe_sub(&x3, &v, &c->p, &x3);
    fe_sub(&x3, &v, &c->p, &x3);
    // Y3 = r*(v - X3) - s1*hhh
    fe_sub(&v, &x3, &c->p, &t1);
    fe_mul(&r, &t1, &c->p, &y3);
    fe_mul(&s1, &hhh, &c->p, &t1);
    fe_sub(&y3, &t1, &c->p, &y3);
    // Z3 = Z1*Z2*h
    fe_mul(&P->z, &Q->z, &c->p, &t1);
    fe_mul(&t1, &h, &c->p, &z3);
    R->x = x3; R->y = y3; R->z = z3; R->inf = false;
}

static bool jac_to_affine(const ec_params_t *c, const jac_pt_t *P, uint8_t out65[65]) {
    if (P->inf) return false;
    u256_t zi, zi2, zi3, ax, ay;
    fe_inv(&P->z, &c->p, &zi);
    fe_sqr(&zi, &c->p, &zi2);
    fe_mul(&zi2, &zi, &c->p, &zi3);
    fe_mul(&P->x, &zi2, &c->p, &ax);
    fe_mul(&P->y, &zi3, &c->p, &ay);
    out65[0] = 0x04;
    u256_to_be(&ax, out65 + 1);
    u256_to_be(&ay, out65 + 33);
    return true;
}

static bool get_curve_params(nfc_ec_curve_id_t curve, ec_params_t *out) {
    if (curve == NFC_EC_P256) {
        static const uint8_t p[32]  = {0xFF,0xFF,0xFF,0xFF,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF};
        static const uint8_t a[32]  = {0xFF,0xFF,0xFF,0xFF,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFC};
        static const uint8_t b[32]  = {0x5A,0xC6,0x35,0xD8,0xAA,0x3A,0x93,0xE7,0xB3,0xEB,0xBD,0x55,0x76,0x98,0x86,0xBC,0x65,0x1D,0x06,0xB0,0xCC,0x53,0xB0,0xF6,0x3B,0xCE,0x3C,0x3E,0x27,0xD2,0x60,0x4B};
        static const uint8_t gx[32] = {0x6B,0x17,0xD1,0xF2,0xE1,0x2C,0x42,0x47,0xF8,0xBC,0xE6,0xE5,0x63,0xA4,0x40,0xF2,0x77,0x03,0x7D,0x81,0x2D,0xEB,0x33,0xA0,0xF4,0xA1,0x39,0x45,0xD8,0x98,0xC2,0x96};
        static const uint8_t gy[32] = {0x4F,0xE3,0x42,0xE2,0xFE,0x1A,0x7F,0x9B,0x8E,0xE7,0xEB,0x4A,0x7C,0x0F,0x9E,0x16,0x2B,0xCE,0x33,0x57,0x6B,0x31,0x5E,0xCE,0xCB,0xB6,0x40,0x68,0x37,0xBF,0x51,0xF5};
        static const uint8_t n[32]  = {0xFF,0xFF,0xFF,0xFF,0x00,0x00,0x00,0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xBC,0xE6,0xFA,0xAD,0xA7,0x17,0x9E,0x84,0xF3,0xB9,0xCA,0xC2,0xFC,0x63,0x25,0x51};
        u256_from_be(p,&out->p); u256_from_be(a,&out->a); u256_from_be(b,&out->b);
        u256_from_be(gx,&out->gx); u256_from_be(gy,&out->gy); u256_from_be(n,&out->n);
        return true;
    }
    if (curve == NFC_EC_BRAINPOOL256R1) {
        static const uint8_t p[32]  = {0xA9,0xFB,0x57,0xDB,0xA1,0xEE,0xA9,0xBC,0x3E,0x66,0x0A,0x90,0x9D,0x83,0x8D,0x72,0x6E,0x3B,0xF6,0x23,0xD5,0x26,0x20,0x28,0x20,0x13,0x48,0x1D,0x1F,0x6E,0x53,0x77};
        static const uint8_t a[32]  = {0x7D,0x5A,0x09,0x75,0xFC,0x2C,0x30,0x57,0xEE,0xF6,0x75,0x30,0x41,0x7A,0xFF,0xE7,0xFB,0x80,0x55,0xC1,0x26,0xDC,0x5C,0x6C,0xE9,0x4A,0x4B,0x44,0xF3,0x30,0xB5,0xD9};
        static const uint8_t b[32]  = {0x26,0xDC,0x5C,0x6C,0xE9,0x4A,0x4B,0x44,0xF3,0x30,0xB5,0xD9,0xBB,0xD7,0x7C,0xBF,0x95,0x84,0x16,0x29,0x5C,0xF7,0xE1,0xCE,0x6B,0xCC,0xDC,0x18,0xFF,0x8C,0x07,0xB6};
        static const uint8_t gx[32] = {0x8B,0xD2,0xAE,0xB9,0xCB,0x7E,0x57,0xCB,0x2C,0x4B,0x48,0x2F,0xFC,0x81,0xB7,0xAF,0xB9,0xDE,0x27,0xE1,0xE3,0xBD,0x23,0xC2,0x3A,0x44,0x53,0xBD,0x9A,0xCE,0x32,0x62};
        static const uint8_t gy[32] = {0x54,0x7E,0xF8,0x35,0xC3,0xDA,0xC4,0xFD,0x97,0xF8,0x46,0x1A,0x14,0x61,0x1D,0xC9,0xC2,0x77,0x45,0x13,0x2D,0xED,0x8E,0x54,0x5C,0x1D,0x54,0xC7,0x2F,0x04,0x69,0x97};
        static const uint8_t n[32]  = {0xA9,0xFB,0x57,0xDB,0xA1,0xEE,0xA9,0xBC,0x3E,0x66,0x0A,0x90,0x9D,0x83,0x8D,0x71,0x8C,0x39,0x7A,0xA3,0xB5,0x61,0xA6,0xF7,0x90,0x1E,0x0E,0x82,0x97,0x48,0x56,0xA7};
        u256_from_be(p,&out->p); u256_from_be(a,&out->a); u256_from_be(b,&out->b);
        u256_from_be(gx,&out->gx); u256_from_be(gy,&out->gy); u256_from_be(n,&out->n);
        return true;
    }
    return false;
}

bool nfc_ec_get_generator(nfc_ec_curve_id_t curve, uint8_t out65[65]) {
    ec_params_t c;
    if (!get_curve_params(curve, &c) || !out65) return false;
    out65[0] = 0x04;
    u256_to_be(&c.gx, out65 + 1);
    u256_to_be(&c.gy, out65 + 33);
    return true;
}

bool nfc_ec_point_mul(nfc_ec_curve_id_t curve, const uint8_t scalar32[32],
                      const uint8_t point65[65], uint8_t out65[65]) {
    ec_params_t c;
    if (!get_curve_params(curve, &c) || !scalar32 || !point65 || !out65 || point65[0] != 0x04) return false;
    u256_t k;
    u256_from_be(scalar32, &k);
    jac_pt_t base = { .inf = false };
    u256_from_be(point65 + 1, &base.x);
    u256_from_be(point65 + 33, &base.y);
    base.z = (u256_t){{1, 0, 0, 0}};
    jac_pt_t acc = { .inf = true };
    for (int i = 255; i >= 0; i--) {
        jac_double(&c, &acc, &acc);
        if ((k.w[i >> 6] >> (i & 63)) & 1ULL) jac_add(&c, &acc, &base, &acc);
    }
    return jac_to_affine(&c, &acc, out65);
}

bool nfc_ec_point_add(nfc_ec_curve_id_t curve, const uint8_t p65[65],
                      const uint8_t q65[65], uint8_t out65[65]) {
    ec_params_t c;
    if (!get_curve_params(curve, &c) || !p65 || !q65 || !out65 || p65[0] != 0x04 || q65[0] != 0x04) return false;
    jac_pt_t P = { .inf = false }, Q = { .inf = false }, R;
    u256_from_be(p65 + 1, &P.x); u256_from_be(p65 + 33, &P.y); P.z = (u256_t){{1,0,0,0}};
    u256_from_be(q65 + 1, &Q.x); u256_from_be(q65 + 33, &Q.y); Q.z = (u256_t){{1,0,0,0}};
    jac_add(&c, &P, &Q, &R);
    return jac_to_affine(&c, &R, out65);
}

// ============================================================================
// 4. ICAO 9303 PACE-ECDH-GM & AES Secure Messaging
// ============================================================================

bool nfc_icao_parse_pace_info(const uint8_t *cardAccess, size_t len, nfc_pace_info_t *out) {
    if (!cardAccess || len < 16 || !out) return false;
    memset(out, 0, sizeof(*out));
    // Search for PACE-ECDH-GM-AES-128 (..02 02) or AES-256 (..02 04) inside SecurityInfos SET
    static const uint8_t kOidPrefix[9] = {0x04,0x00,0x7F,0x00,0x07,0x02,0x02,0x04,0x02};
    nfc_tlv_t outer;
    if (nfc_tlv_next(cardAccess, len, &outer) <= 0) return false;
    size_t pos = 0;
    while (pos < outer.valueLen) {
        nfc_tlv_t seq;
        int adv = nfc_tlv_next(outer.value + pos, outer.valueLen - pos, &seq);
        if (adv <= 0) break;
        if (seq.tag == 0x30) {
            nfc_tlv_t oidT, verT, paramT;
            size_t sp = 0;
            int a1 = nfc_tlv_next(seq.value + sp, seq.valueLen - sp, &oidT);
            if (a1 > 0 && oidT.tag == 0x06 && oidT.valueLen == 10 &&
                memcmp(oidT.value, kOidPrefix, 9) == 0 &&
                (oidT.value[9] == 0x02 || oidT.value[9] == 0x04)) {
                sp += (size_t)a1;
                int a2 = nfc_tlv_next(seq.value + sp, seq.valueLen - sp, &verT);
                if (a2 > 0) {
                    sp += (size_t)a2;
                    int paramId = 12; // default P-256 if omitted
                    if (sp < seq.valueLen) {
                        int a3 = nfc_tlv_next(seq.value + sp, seq.valueLen - sp, &paramT);
                        if (a3 > 0 && paramT.tag == 0x02 && paramT.valueLen == 1) {
                            paramId = paramT.value[0];
                        }
                    }
                    if (paramId == 12 || paramId == 13) {
                        memcpy(out->oid, oidT.value, 10);
                        out->oidLen = 10;
                        out->cipherKeyLen = (oidT.value[9] == 0x04) ? 32 : 16;
                        out->paramId = paramId;
                        snprintf(out->name, sizeof(out->name), "PACE-ECDH-GM-AES-%u (curve %d)",
                                 (unsigned)(out->cipherKeyLen * 8), paramId);
                        return true;
                    }
                }
            }
        }
        pos += (size_t)adv;
    }
    return false;
}

static void pace_kdf(const uint8_t *secret, size_t secretLen, uint32_t counter,
                     size_t keyLen, uint8_t *outKey) {
    uint8_t buf[128];
    if (secretLen + 4 > sizeof(buf)) return;
    memcpy(buf, secret, secretLen);
    buf[secretLen]     = (uint8_t)(counter >> 24);
    buf[secretLen + 1] = (uint8_t)(counter >> 16);
    buf[secretLen + 2] = (uint8_t)(counter >> 8);
    buf[secretLen + 3] = (uint8_t)(counter);
    if (keyLen == 16) {
        uint8_t h[20];
        nfc_sha1(buf, secretLen + 4, h);
        memcpy(outKey, h, 16);
    } else {
        uint8_t h[32];
        nfc_sha256(buf, secretLen + 4, h);
        memcpy(outKey, h, 32);
    }
}

bool nfc_pace_derive_kpi(const char *docNo, const char *dobYYMMDD, const char *expYYMMDD,
                         size_t keyLen, uint8_t *outKey) {
    if (!docNo || !dobYYMMDD || !expYYMMDD || !outKey || (keyLen != 16 && keyLen != 32)) return false;
    if (strlen(dobYYMMDD) != 6 || strlen(expYYMMDD) != 6) return false;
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
    // ICAO 9303: for MRZ password, K_pi = KDF_pi(SHA-1(MRZ_info))
    uint8_t mrzHash[20];
    nfc_sha1((const uint8_t *)mrzInfo, (size_t)n, mrzHash);
    pace_kdf(mrzHash, 20, 3, keyLen, outKey);
    return true;
}

bool nfc_pace_gm_map_generator(nfc_ec_curve_id_t curve,
                               const uint8_t *sBytes, size_t sLen,
                               const uint8_t privA32[32],
                               const uint8_t pubChip65[65],
                               uint8_t outMappedG65[65]) {
    if (!sBytes || sLen == 0 || sLen > 32) return false;
    uint8_t s32[32] = {0};
    memcpy(s32 + (32 - sLen), sBytes, sLen);
    uint8_t G[65], sG[65], H[65];
    if (!nfc_ec_get_generator(curve, G)) return false;
    if (!nfc_ec_point_mul(curve, s32, G, sG)) return false;
    if (!nfc_ec_point_mul(curve, privA32, pubChip65, H)) return false;
    return nfc_ec_point_add(curve, sG, H, outMappedG65);
}

static void build_pace_token(const nfc_pace_info_t *info, const uint8_t *ksMac, size_t keyLen,
                             const uint8_t pub65[65], uint8_t outToken8[8]) {
    // 7F 49 <len> { 06 <oidLen> <oid> 86 41 <pub65> }
    uint8_t inner[96];
    size_t ip = 0;
    inner[ip++] = 0x06; inner[ip++] = (uint8_t)info->oidLen;
    memcpy(inner + ip, info->oid, info->oidLen); ip += info->oidLen;
    inner[ip++] = 0x86; inner[ip++] = 65;
    memcpy(inner + ip, pub65, 65); ip += 65;

    uint8_t tlv[112];
    size_t tp = 0;
    tlv[tp++] = 0x7F; tlv[tp++] = 0x49;
    tlv[tp++] = (uint8_t)ip;
    memcpy(tlv + tp, inner, ip); tp += ip;

    uint8_t mac16[16];
    nfc_aes_cmac(ksMac, keyLen, tlv, tp, mac16);
    memcpy(outToken8, mac16, 8);
}

bool nfc_pace_derive_session(const nfc_pace_info_t *info,
                             const uint8_t sharedX32[32],
                             const uint8_t pubIFD65[65],
                             const uint8_t pubIC65[65],
                             nfc_aes_sm_session_t *sess,
                             uint8_t outTokenIFD8[8],
                             uint8_t outExpectedTokenIC8[8]) {
    if (!info || !sharedX32 || !pubIFD65 || !pubIC65 || !sess) return false;
    memset(sess, 0, sizeof(*sess));
    sess->keyLen = info->cipherKeyLen;
    pace_kdf(sharedX32, 32, 1, sess->keyLen, sess->ksEnc);
    pace_kdf(sharedX32, 32, 2, sess->keyLen, sess->ksMac);
    sess->active = true;
    // T_IFD = MAC(KS_mac, Pub_IC), T_IC = MAC(KS_mac, Pub_IFD)
    build_pace_token(info, sess->ksMac, sess->keyLen, pubIC65, outTokenIFD8);
    build_pace_token(info, sess->ksMac, sess->keyLen, pubIFD65, outExpectedTokenIC8);
    return true;
}

static void aes_ssc_inc(uint8_t ssc[16]) {
    for (int i = 15; i >= 0; i--) { if (++ssc[i] != 0) break; }
}

static size_t pad_m2_16(const uint8_t *in, size_t len, uint8_t *out, size_t cap) {
    size_t pLen = ((len / 16) + 1) * 16;
    if (pLen > cap) return 0;
    if (len > 0 && in) memcpy(out, in, len);
    out[len] = 0x80;
    if (pLen > len + 1) memset(out + len + 1, 0, pLen - len - 1);
    return pLen;
}

static int unpad_m2_16(const uint8_t *in, size_t len) {
    if (!in || len == 0 || (len % 16) != 0) return -1;
    size_t i = len;
    while (i > 0 && in[i - 1] == 0x00) i--;
    if (i == 0 || in[i - 1] != 0x80) return -1;
    return (int)(i - 1);
}

static size_t ber_len_enc(size_t l, uint8_t *out) {
    if (l < 0x80) { out[0] = (uint8_t)l; return 1; }
    if (l <= 0xFF) { out[0] = 0x81; out[1] = (uint8_t)l; return 2; }
    out[0] = 0x82; out[1] = (uint8_t)(l >> 8); out[2] = (uint8_t)(l & 0xFF); return 3;
}

int nfc_aes_sm_wrap_apdu(nfc_aes_sm_session_t *sess,
                         uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                         const uint8_t *data, size_t dataLen,
                         bool hasLe, uint8_t le,
                         uint8_t *outApdu, size_t outCap) {
    if (!sess || !sess->active || !outApdu || dataLen > 220) return -1;
    aes_ssc_inc(sess->ssc);
    uint8_t iv[16];
    nfc_aes_encrypt_block(sess->ksEnc, sess->keyLen, sess->ssc, iv);

    uint8_t hdr[4] = { (uint8_t)(cla | 0x0C), ins, p1, p2 };
    uint8_t paddedHdr[16];
    pad_m2_16(hdr, 4, paddedHdr, sizeof(paddedHdr));

    uint8_t do87[260];
    size_t do87Len = 0;
    if (data && dataLen > 0) {
        uint8_t padded[240], enc[240];
        size_t pLen = pad_m2_16(data, dataLen, padded, sizeof(padded));
        if (!pLen || nfc_aes_cbc_encrypt(sess->ksEnc, sess->keyLen, iv, padded, pLen, enc) != 0) return -1;
        do87[0] = 0x87;
        size_t lb = ber_len_enc(1 + pLen, do87 + 1);
        do87[1 + lb] = 0x01;
        memcpy(do87 + 2 + lb, enc, pLen);
        do87Len = 2 + lb + pLen;
    }

    uint8_t do97[3] = { 0x97, 0x01, le };
    size_t do97Len = hasLe ? 3 : 0;

    // MAC input N = SSC(16) || pad16(hdr) || pad16(DO'87' || DO'97')
    uint8_t macIn[336];
    size_t mp = 0;
    memcpy(macIn + mp, sess->ssc, 16); mp += 16;
    memcpy(macIn + mp, paddedHdr, 16); mp += 16;
    if (do87Len || do97Len) {
        uint8_t body[272];
        size_t bp = 0;
        if (do87Len) { memcpy(body + bp, do87, do87Len); bp += do87Len; }
        if (do97Len) { memcpy(body + bp, do97, do97Len); bp += do97Len; }
        size_t pBody = pad_m2_16(body, bp, macIn + mp, sizeof(macIn) - mp);
        if (!pBody) return -1;
        mp += pBody;
    }
    uint8_t mac16[16];
    nfc_aes_cmac(sess->ksMac, sess->keyLen, macIn, mp, mac16);
    uint8_t do8e[10] = { 0x8E, 0x08 };
    memcpy(do8e + 2, mac16, 8);

    size_t bodyLen = do87Len + do97Len + 10;
    if (bodyLen > 255 || 5 + bodyLen + 1 > outCap) return -1;
    size_t pos = 0;
    memcpy(outApdu + pos, hdr, 4); pos += 4;
    outApdu[pos++] = (uint8_t)bodyLen;
    if (do87Len) { memcpy(outApdu + pos, do87, do87Len); pos += do87Len; }
    if (do97Len) { memcpy(outApdu + pos, do97, do97Len); pos += do97Len; }
    memcpy(outApdu + pos, do8e, 10); pos += 10;
    outApdu[pos++] = 0x00;
    return (int)pos;
}

int nfc_aes_sm_unwrap_response(nfc_aes_sm_session_t *sess,
                               const uint8_t *resp, size_t respLen,
                               uint8_t *outData, size_t outCap,
                               uint16_t *outInnerSW) {
    if (!sess || !sess->active || !resp || respLen < 14) return -1;
    aes_ssc_inc(sess->ssc);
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

    uint8_t macIn[608];
    size_t mp = 0;
    memcpy(macIn + mp, sess->ssc, 16); mp += 16;
    uint8_t body[560];
    size_t bp = 0;
    if (has87) {
        size_t n87 = t87.headerLen + t87.valueLen;
        if (bp + n87 > sizeof(body)) return -1;
        memcpy(body + bp, t87.raw, n87); bp += n87;
    }
    size_t n99 = t99.headerLen + t99.valueLen;
    if (bp + n99 > sizeof(body)) return -1;
    memcpy(body + bp, t99.raw, n99); bp += n99;
    size_t pBody = pad_m2_16(body, bp, macIn + mp, sizeof(macIn) - mp);
    if (!pBody) return -1;
    mp += pBody;

    uint8_t expMac[16];
    nfc_aes_cmac(sess->ksMac, sess->keyLen, macIn, mp, expMac);
    if (memcmp(expMac, t8e.value, 8) != 0) return -2;

    if (outInnerSW) *outInnerSW = (uint16_t)(((uint16_t)t99.value[0] << 8) | t99.value[1]);
    if (!has87) return 0;
    if (t87.valueLen < 17 || t87.value[0] != 0x01) return -3;
    size_t encLen = t87.valueLen - 1;
    if ((encLen % 16) != 0 || encLen > 512) return -3;

    uint8_t iv[16], dec[512];
    nfc_aes_encrypt_block(sess->ksEnc, sess->keyLen, sess->ssc, iv);
    if (nfc_aes_cbc_decrypt(sess->ksEnc, sess->keyLen, iv, t87.value + 1, encLen, dec) != 0) return -3;
    int plainLen = unpad_m2_16(dec, encLen);
    if (plainLen < 0 || (size_t)plainLen > outCap) return -3;
    if (plainLen > 0 && outData) memcpy(outData, dec, (size_t)plainLen);
    return plainLen;
}

// ============================================================================
// 5. EF.SOD Hash Integrity Verifier & DG15 Inspector
// ============================================================================

static bool bytes_find(const uint8_t *hay, size_t hLen, const uint8_t *needle, size_t nLen, size_t *outPos) {
    if (!hay || !needle || nLen == 0 || hLen < nLen) return false;
    for (size_t i = 0; i + nLen <= hLen; i++) {
        if (memcmp(hay + i, needle, nLen) == 0) {
            if (outPos) *outPos = i;
            return true;
        }
    }
    return false;
}

bool nfc_icao_verify_sod(const uint8_t *sod, size_t sodLen,
                         const nfc_dg_blob_t *dgs, size_t dgCount,
                         nfc_sod_verify_result_t *out) {
    if (!sod || sodLen < 32 || !out) return false;
    memset(out, 0, sizeof(*out));
    // Locate LDSSecurityObject OID 2.23.136.1.1.1 = 67 81 08 01 01 01
    static const uint8_t kLdsOid[6] = { 0x67, 0x81, 0x08, 0x01, 0x01, 0x01 };
    size_t ldsPos = 0;
    const uint8_t *scan = sod;
    size_t scanLen = sodLen;
    if (bytes_find(sod, sodLen, kLdsOid, sizeof(kLdsOid), &ldsPos)) {
        scan = sod + ldsPos + sizeof(kLdsOid);
        scanLen = sodLen - (ldsPos + sizeof(kLdsOid));
    }
    // Locate the OCTET STRING containing LDSSecurityObject SEQUENCE (starts with 30 .. 02 01 00/01 30 ..)
    const uint8_t *ldsSeq = NULL;
    size_t ldsSeqLen = 0;
    for (size_t i = 0; i + 8 < scanLen; i++) {
        if (scan[i] == 0x04) {
            nfc_tlv_t oct;
            if (nfc_tlv_next(scan + i, scanLen - i, &oct) > 0 && oct.valueLen >= 20 && oct.value[0] == 0x30) {
                nfc_tlv_t seq;
                if (nfc_tlv_next(oct.value, oct.valueLen, &seq) > 0 && seq.tag == 0x30 &&
                    seq.valueLen >= 16 && seq.value[0] == 0x02) {
                    ldsSeq = seq.value;
                    ldsSeqLen = seq.valueLen;
                    break;
                }
            }
        }
    }
    // Fallback: direct SEQUENCE inside unwrapped test SOD
    if (!ldsSeq) {
        nfc_tlv_t top;
        if (nfc_tlv_next(sod, sodLen, &top) > 0 && top.tag == 0x30 && top.valueLen >= 16 && top.value[0] == 0x02) {
            ldsSeq = top.value;
            ldsSeqLen = top.valueLen;
        }
    }
    if (!ldsSeq) return false;

    // Parse LDSSecurityObject: version (INTEGER), hashAlgorithm (SEQUENCE), dataGroupHashValues (SEQUENCE)
    nfc_tlv_t verT, algT, listT;
    size_t p = 0;
    int a1 = nfc_tlv_next(ldsSeq + p, ldsSeqLen - p, &verT); if (a1 <= 0) return false; p += (size_t)a1;
    int a2 = nfc_tlv_next(ldsSeq + p, ldsSeqLen - p, &algT); if (a2 <= 0 || algT.tag != 0x30) return false; p += (size_t)a2;
    int a3 = nfc_tlv_next(ldsSeq + p, ldsSeqLen - p, &listT); if (a3 <= 0 || listT.tag != 0x30) return false;

    static const uint8_t kSha256Oid[9] = { 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01 };
    static const uint8_t kSha1Oid[5]   = { 0x2B, 0x0E, 0x03, 0x02, 0x1A };
    size_t hashLen = 0;
    if (bytes_find(algT.value, algT.valueLen, kSha256Oid, sizeof(kSha256Oid), NULL)) {
        hashLen = 32;
        snprintf(out->hashAlg, sizeof(out->hashAlg), "SHA-256");
    } else if (bytes_find(algT.value, algT.valueLen, kSha1Oid, sizeof(kSha1Oid), NULL)) {
        hashLen = 20;
        snprintf(out->hashAlg, sizeof(out->hashAlg), "SHA-1");
    } else {
        snprintf(out->hashAlg, sizeof(out->hashAlg), "其他算法");
        return false;
    }

    size_t lp = 0, dPos = 0;
    while (lp < listT.valueLen) {
        nfc_tlv_t item;
        int adv = nfc_tlv_next(listT.value + lp, listT.valueLen - lp, &item);
        if (adv <= 0) break;
        lp += (size_t)adv;
        if (item.tag != 0x30) continue;
        nfc_tlv_t numT, hashT;
        int n1 = nfc_tlv_next(item.value, item.valueLen, &numT);
        if (n1 <= 0 || numT.tag != 0x02 || numT.valueLen != 1) continue;
        int n2 = nfc_tlv_next(item.value + n1, item.valueLen - (size_t)n1, &hashT);
        if (n2 <= 0 || hashT.tag != 0x04 || hashT.valueLen != hashLen) continue;
        int dgNum = numT.value[0];
        out->totalInSOD++;

        for (size_t i = 0; i < dgCount; i++) {
            if (dgs[i].dgNum == dgNum && dgs[i].data && dgs[i].len > 0) {
                uint8_t digest[32];
                if (hashLen == 32) nfc_sha256(dgs[i].data, dgs[i].len, digest);
                else nfc_sha1(dgs[i].data, dgs[i].len, digest);
                bool ok = (memcmp(digest, hashT.value, hashLen) == 0);
                out->checked++;
                if (ok) out->matched++;
                int wn = snprintf(out->detail + dPos, sizeof(out->detail) - dPos,
                                  "%sDG%d %s", dPos ? ", " : "", dgNum, ok ? "✓" : "✗");
                if (wn > 0 && dPos + (size_t)wn < sizeof(out->detail)) dPos += (size_t)wn;
                break;
            }
        }
    }
    return out->totalInSOD > 0;
}

void nfc_icao_describe_dg15(const uint8_t *dg15, size_t dg15Len, char *out, size_t outCap) {
    if (!dg15 || dg15Len < 16 || !out || outCap < 32) {
        if (out && outCap) out[0] = '\0';
        return;
    }
    static const uint8_t kRsaOid[9] = { 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01 };
    static const uint8_t kEcOid[7]  = { 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01 };
    const char *alg = "未知公钥";
    if (bytes_find(dg15, dg15Len, kRsaOid, sizeof(kRsaOid), NULL)) alg = "RSA 主动认证公钥";
    else if (bytes_find(dg15, dg15Len, kEcOid, sizeof(kEcOid), NULL)) alg = "ECDSA 主动认证公钥";
    snprintf(out, outCap, "%s (%zu 字节)", alg, dg15Len);
}
