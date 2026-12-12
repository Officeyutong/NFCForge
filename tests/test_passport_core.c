#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "NFCForgeCore.h"
#include "NFCForgePassportCore.h"
#include "NFCForgeCryptoPro.h"

static void hex_to_bytes(const char *hex, uint8_t *out, size_t expected) {
    size_t n = strlen(hex);
    assert(n == expected * 2);
    for (size_t i = 0; i < expected; i++) {
        unsigned int v = 0;
        assert(sscanf(hex + i * 2, "%2x", &v) == 1);
        out[i] = (uint8_t)v;
    }
}

static void assert_hex_eq(const char *label, const uint8_t *got, size_t len, const char *expHex) {
    uint8_t exp[256];
    hex_to_bytes(expHex, exp, len);
    if (memcmp(got, exp, len) != 0) {
        fprintf(stderr, "FAIL %s\n", label);
        assert(0);
    }
}

int main(void) {
    // 1. Official ICAO Doc 9303 Part 11 Appendix D worked example
    uint8_t kEnc[16], kMac[16];
    assert(nfc_bac_derive_document_keys("L898902C", "690806", "940623", kEnc, kMac));
    assert_hex_eq("K_enc", kEnc, 16, "AB94FDECF2674FDFB9B391F85D7F76F2");
    assert_hex_eq("K_mac", kMac, 16, "7962D9ECE03D1ACD4C76089DCE131543");

    uint8_t rndIC[8], rndIFD[8], kIFD[16];
    hex_to_bytes("4608F91988702212", rndIC, 8);
    hex_to_bytes("781723860C06C226", rndIFD, 8);
    hex_to_bytes("0B795240CB7049B01C19B33E32804F0B", kIFD, 16);

    uint8_t mutApdu[46];
    assert(nfc_bac_build_mutual_auth(kEnc, kMac, rndIC, rndIFD, kIFD, mutApdu) == 46);
    assert_hex_eq("E_IFD", mutApdu + 5, 32,
                  "72C29C2371CC9BDB65B779B8E8D37B29ECC154AA56A8799FAE2F498F76ED92F2");
    assert_hex_eq("M_IFD", mutApdu + 37, 8, "5F1448EEA8AD90A7");

    uint8_t resp40[40];
    hex_to_bytes(
        "46B9342A41396CD7386BF5803104D7CEDC122B9132139BAF2EEDC94EE178534F"
        "2F2D235D074D7449",
        resp40, 40);
    nfc_bac_session_t sess;
    memset(&sess, 0, sizeof(sess));
    assert(nfc_bac_complete_mutual_auth(kEnc, kMac, rndIC, rndIFD, kIFD, resp40, &sess));
    assert_hex_eq("KS_enc", sess.ksEnc, 16, "979EC13B1CBFE9DCD01AB0FED307EAE5");
    assert_hex_eq("KS_mac", sess.ksMac, 16, "F1CB1F1FB5ADF208806B89DC579DC1F8");
    assert_hex_eq("SSC", sess.ssc, 8, "887022120C06C226");

    // SM wrap SELECT EF.COM (011E)
    uint8_t fidCom[2] = {0x01, 0x1E};
    uint8_t wrapped[128];
    int wLen = nfc_bac_wrap_apdu(&sess, 0x00, 0xA4, 0x02, 0x0C, fidCom, 2, false, 0, wrapped, sizeof(wrapped));
    assert(wLen == 27);
    assert_hex_eq("SM SELECT EF.COM", wrapped, 27,
                  "0CA4020C158709016375432908C044F68E08BF8B92D635FF24F800");

    uint8_t smSelResp[14];
    hex_to_bytes("990290008E08FA855A5D4C50A8ED", smSelResp, 14);
    uint8_t plain[64];
    uint16_t innerSW = 0;
    assert(nfc_bac_unwrap_response(&sess, smSelResp, 14, plain, sizeof(plain), &innerSW) == 0);
    assert(innerSW == 0x9000);

    // SM wrap READ BINARY 4 bytes
    wLen = nfc_bac_wrap_apdu(&sess, 0x00, 0xB0, 0x00, 0x00, NULL, 0, true, 0x04, wrapped, sizeof(wrapped));
    assert(wLen == 19);
    assert_hex_eq("SM READ BINARY 4B", wrapped, 19,
                  "0CB000000D9701048E08ED6705417E96BA5500");

    uint8_t smRdResp[25];
    hex_to_bytes("8709019FF0EC34F9922651990290008E08AD55CC17140B2DED", smRdResp, 25);
    int pLen = nfc_bac_unwrap_response(&sess, smRdResp, 25, plain, sizeof(plain), &innerSW);
    assert(pLen == 4 && innerSW == 0x9000);
    assert_hex_eq("EF.COM HDR", plain, 4, "60145F01");

    // 2. MRZ input parser (newline, space-separated, and concatenated 88-char TD3)
    char doc[32], dob[16], exp[16];
    assert(nfc_icao_parse_mrz_input(
        "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\nL898902C36UTO7408122F1204159ZE184226B<<<<<10",
        doc, sizeof(doc), dob, sizeof(dob), exp, sizeof(exp)));
    assert(strcmp(doc, "L898902C3") == 0 && strcmp(dob, "740812") == 0 && strcmp(exp, "120415") == 0);

    assert(nfc_icao_parse_mrz_input(
        "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<< L898902C36UTO7408122F1204159ZE184226B<<<<<10",
        doc, sizeof(doc), dob, sizeof(dob), exp, sizeof(exp)));
    assert(strcmp(doc, "L898902C3") == 0 && strcmp(dob, "740812") == 0 && strcmp(exp, "120415") == 0);

    assert(nfc_icao_parse_mrz_input(
        "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<L898902C36UTO7408122F1204159ZE184226B<<<<<10",
        doc, sizeof(doc), dob, sizeof(dob), exp, sizeof(exp)));
    assert(strcmp(doc, "L898902C3") == 0 && strcmp(dob, "740812") == 0 && strcmp(exp, "120415") == 0);

    // 3. DG1 parser
    uint8_t dg1Buf[128] = {0x61, 0x5B, 0x5F, 0x1F, 0x58};
    const char *mrz88 = "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<L898902C36UTO7408122F1204159ZE184226B<<<<<10";
    memcpy(dg1Buf + 5, mrz88, 88);
    nfc_icao_dg1_t dg1;
    assert(nfc_icao_parse_dg1(dg1Buf, 93, &dg1));
    assert(strcmp(dg1.surname, "ERIKSSON") == 0);
    assert(strcmp(dg1.givenNames, "ANNA MARIA") == 0);
    assert(strcmp(dg1.docNumber, "L898902C3") == 0);
    assert(strcmp(dg1.birthDate, "1974-08-12") == 0);
    assert(strcmp(dg1.expiryDate, "2012-04-15") == 0);

    // 4. NTAG GET_VERSION decoder
    uint8_t ntag215[8] = {0x00, 0x04, 0x04, 0x02, 0x01, 0x00, 0x11, 0x03};
    char ntagDesc[128];
    nfc_ntag_describe_version(ntag215, ntagDesc, sizeof(ntagDesc));
    assert(strstr(ntagDesc, "NTAG215") != NULL);

    // 5. Anti-brick MIFARE Classic Block 0 & Access Bits + NTAG 7-byte UID pages
    uint8_t uid4[4] = {0x12, 0x34, 0x56, 0x78};
    uint8_t atqa[2] = {0x04, 0x00};
    uint8_t b0[16] = {0};
    assert(nfc_mifare_build_block0(uid4, 0x08, atqa, NULL, b0));
    assert(b0[4] == (0x12 ^ 0x34 ^ 0x56 ^ 0x78));
    assert(nfc_mifare_validate_block0(b0));
    b0[4] ^= 0xFF;
    assert(!nfc_mifare_validate_block0(b0));

    uint8_t goodTrailer[16] = {0xFF,0xFF,0xFF,0xFF,0xFF,0xFF, 0xFF,0x07,0x80,0x69, 0xFF,0xFF,0xFF,0xFF,0xFF,0xFF};
    uint8_t badTrailer[16]  = {0xFF,0xFF,0xFF,0xFF,0xFF,0xFF, 0x00,0x00,0x00,0x69, 0xFF,0xFF,0xFF,0xFF,0xFF,0xFF};
    assert(nfc_mifare_validate_access_bits(goodTrailer, NULL, NULL, NULL));
    assert(!nfc_mifare_validate_access_bits(badTrailer, NULL, NULL, NULL));

    uint8_t uid7[7] = {0x04, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6};
    uint8_t p0[4], p1[4], p2[4];
    assert(nfc_ntag_build_uid_pages(uid7, p0, p1, p2));
    assert(p0[3] == (0x88 ^ 0x04 ^ 0xA1 ^ 0xB2));
    assert(p2[0] == (0xC3 ^ 0xD4 ^ 0xE5 ^ 0xF6));
    assert(p2[2] == 0x00 && p2[3] == 0x00);

    // 6. SHA-256 FIPS 180-4 ("abc")
    uint8_t sha256Out[32];
    nfc_sha256((const uint8_t *)"abc", 3, sha256Out);
    assert_hex_eq("SHA-256(abc)", sha256Out, 32,
                  "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD");

    // 7. AES-128 & AES-256 FIPS 197 + RFC 4493 AES-128-CMAC
    uint8_t aesKey128[16], aesPt[16], aesCt[16], aesDec[16];
    hex_to_bytes("000102030405060708090A0B0C0D0E0F", aesKey128, 16);
    hex_to_bytes("00112233445566778899AABBCCDDEEFF", aesPt, 16);
    nfc_aes_encrypt_block(aesKey128, 16, aesPt, aesCt);
    assert_hex_eq("AES-128-ENC", aesCt, 16, "69C4E0D86A7B0430D8CDB78070B4C55A");
    nfc_aes_decrypt_block(aesKey128, 16, aesCt, aesDec);
    assert(memcmp(aesDec, aesPt, 16) == 0);

    uint8_t aesKey256[32];
    hex_to_bytes("000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F", aesKey256, 32);
    nfc_aes_encrypt_block(aesKey256, 32, aesPt, aesCt);
    assert_hex_eq("AES-256-ENC", aesCt, 16, "8EA2B7CA516745BFEAFC49904B496089");
    nfc_aes_decrypt_block(aesKey256, 32, aesCt, aesDec);
    assert(memcmp(aesDec, aesPt, 16) == 0);

    // RFC 4493 AES-128-CMAC empty & 16-byte message
    uint8_t cmacKey[16], cmacOut[16], cmacMsg16[16];
    hex_to_bytes("2B7E151628AED2A6ABF7158809CF4F3C", cmacKey, 16);
    nfc_aes_cmac(cmacKey, 16, NULL, 0, cmacOut);
    assert_hex_eq("RFC4493 CMAC(empty)", cmacOut, 16, "BB1D6929E95937287FA37D129B756746");
    hex_to_bytes("6BC1BEE22E409F96E93D7E117393172A", cmacMsg16, 16);
    nfc_aes_cmac(cmacKey, 16, cmacMsg16, 16, cmacOut);
    assert_hex_eq("RFC4493 CMAC(16B)", cmacOut, 16, "070A16B46B4D4144F79BDD9DD04A287C");

    // 8. Elliptic Curves P-256 (12) & BrainpoolP256r1 (13) PACE-GM commutativity:
    // Alice: G_A' = s*G + a*(b*G), Bob: G_B' = s*G + b*(a*G) -> MUST BE BIT-IDENTICAL!
    uint8_t privA[32] = {0}, privB[32] = {0}, nonceS[16] = {0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x01};
    privA[31] = 0x17; privA[0] = 0x05;
    privB[31] = 0x29; privB[0] = 0x03;
    nfc_ec_curve_id_t curves[2] = { NFC_EC_P256, NFC_EC_BRAINPOOL256R1 };
    for (int ci = 0; ci < 2; ci++) {
        uint8_t G[65], pubA[65], pubB[65], gmA[65], gmB[65];
        assert(nfc_ec_get_generator(curves[ci], G));
        assert(nfc_ec_point_mul(curves[ci], privA, G, pubA));
        assert(nfc_ec_point_mul(curves[ci], privB, G, pubB));
        assert(nfc_pace_gm_map_generator(curves[ci], nonceS, 16, privA, pubB, gmA));
        assert(nfc_pace_gm_map_generator(curves[ci], nonceS, 16, privB, pubA, gmB));
        assert(memcmp(gmA, gmB, 65) == 0);
    }

    // 9. EF.SOD SHA-256 hash integrity verifier
    uint8_t fakeDG1[8] = {0x61, 0x06, 0x5F, 0x1F, 0x03, 'P', '<', 'C'};
    uint8_t dg1Hash[32];
    nfc_sha256(fakeDG1, sizeof(fakeDG1), dg1Hash);
    // Build minimal LDSSecurityObject SEQUENCE { INT 0, SEQ { OID sha256 }, SEQ { SEQ { INT 1, OCTET dg1Hash } } }
    uint8_t sod[80];
    size_t sp = 0;
    sod[sp++] = 0x30; sod[sp++] = 57;
    sod[sp++] = 0x02; sod[sp++] = 0x01; sod[sp++] = 0x00;
    sod[sp++] = 0x30; sod[sp++] = 11;
    sod[sp++] = 0x06; sod[sp++] = 9;
    static const uint8_t kSha256Oid[9] = {0x60,0x86,0x48,0x01,0x65,0x03,0x04,0x02,0x01};
    memcpy(sod + sp, kSha256Oid, 9); sp += 9;
    sod[sp++] = 0x30; sod[sp++] = 39;
    sod[sp++] = 0x30; sod[sp++] = 37;
    sod[sp++] = 0x02; sod[sp++] = 0x01; sod[sp++] = 0x01;
    sod[sp++] = 0x04; sod[sp++] = 32;
    memcpy(sod + sp, dg1Hash, 32); sp += 32;
    nfc_dg_blob_t blobs[1] = {{ .dgNum = 1, .data = fakeDG1, .len = sizeof(fakeDG1) }};
    nfc_sod_verify_result_t vr;
    assert(nfc_icao_verify_sod(sod, sp, blobs, 1, &vr));
    assert(vr.checked == 1 && vr.matched == 1 && strcmp(vr.hashAlg, "SHA-256") == 0);

    // 10. Expanded ECP 2.0 decoder
    uint8_t ecpHomeKey[10] = {0x6A, 0x02, 0x89, 0x05, 0x02, 0x00, 0xAA, 0xBB, 0xCC, 0xDD};
    char ecpBuf[160];
    assert(nfc_ecp_decode(ecpHomeKey, sizeof(ecpHomeKey), ecpBuf, sizeof(ecpBuf)));
    assert(strstr(ecpBuf, "Home Key") != NULL);

    printf("ALL NFCForgeCore, PassportCore & CryptoPro unit tests PASSED\n");
    return 0;
}
