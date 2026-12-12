#import "NFCForgeSmartParser.h"
#import "NFCForgePassportCore.h"
#import "NFCForgeCryptoPro.h"
#import "NFCForgeCore.h"
#import "NFCForgeClient.h"
#import <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>

@implementation NFCForgeSmartParser

#pragma mark - APDU Helpers

static BOOL splitSW(NSData * _Nullable rsp, NSData **payloadOut, uint16_t *swOut) {
    if (!rsp || rsp.length < 2) {
        if (payloadOut) *payloadOut = nil;
        if (swOut) *swOut = 0;
        return NO;
    }
    const uint8_t *b = (const uint8_t *)rsp.bytes;
    uint16_t sw = (uint16_t)(((uint16_t)b[rsp.length - 2] << 8) | b[rsp.length - 1]);
    if (swOut) *swOut = sw;
    if (payloadOut) *payloadOut = (rsp.length > 2) ? [rsp subdataWithRange:NSMakeRange(0, rsp.length - 2)] : [NSData data];
    return YES;
}

static NSData * _Nullable sendAPDU(NFCForgeRawTransceiveBlock tx, const uint8_t *bytes, size_t len, uint16_t *swOut) {
    NSData *rsp = tx([NSData dataWithBytes:bytes length:len], nil);
    NSData *payload = nil;
    uint16_t sw = 0;
    if (!splitSW(rsp, &payload, &sw)) {
        if (swOut) *swOut = 0;
        return nil;
    }
    // Handle 61 XX (GET RESPONSE) or 6C XX (wrong Le)
    if ((sw & 0xFF00) == 0x6100) {
        uint8_t getRsp[5] = { 0x00, 0xC0, 0x00, 0x00, (uint8_t)(sw & 0xFF) };
        rsp = tx([NSData dataWithBytes:getRsp length:5], nil);
        splitSW(rsp, &payload, &sw);
    } else if ((sw & 0xFF00) == 0x6C00 && len >= 5) {
        NSMutableData *retry = [NSMutableData dataWithBytes:bytes length:len];
        ((uint8_t *)retry.mutableBytes)[len - 1] = (uint8_t)(sw & 0xFF);
        rsp = tx(retry, nil);
        splitSW(rsp, &payload, &sw);
    }
    if (swOut) *swOut = sw;
    return payload;
}

static NSData * _Nullable selectAID(NFCForgeRawTransceiveBlock tx, const uint8_t *aid, size_t aidLen, uint8_t p2, uint16_t *swOut) {
    if (aidLen > 16) return nil;
    uint8_t cmd[24];
    cmd[0] = 0x00; cmd[1] = 0xA4; cmd[2] = 0x04; cmd[3] = p2; cmd[4] = (uint8_t)aidLen;
    memcpy(cmd + 5, aid, aidLen);
    if (p2 == 0x00) {
        cmd[5 + aidLen] = 0x00;
        return sendAPDU(tx, cmd, 6 + aidLen, swOut);
    }
    return sendAPDU(tx, cmd, 5 + aidLen, swOut);
}

// Parse BER-TLV total declared length from the first 4 bytes of an EF file
static size_t parseTLVTotalLength(const uint8_t *hdr, size_t hdrLen) {
    if (!hdr || hdrLen < 2) return 0;
    size_t pos = 1;
    if ((hdr[0] & 0x1F) == 0x1F) {
        pos++;
        if (pos < hdrLen && (hdr[pos - 1] & 0x80)) pos++;
    }
    if (pos >= hdrLen) return 0;
    uint8_t l0 = hdr[pos++];
    if (l0 < 0x80) return pos + l0;
    if (l0 == 0x81 && pos < hdrLen) return pos + 1 + hdr[pos];
    if (l0 == 0x82 && pos + 1 < hdrLen) return pos + 2 + (((size_t)hdr[pos] << 8) | hdr[pos + 1]);
    if (l0 == 0x83 && pos + 2 < hdrLen) return pos + 3 + (((size_t)hdr[pos] << 16) | ((size_t)hdr[pos + 1] << 8) | hdr[pos + 2]);
    return 0;
}

static NSData * _Nullable readPlainEF(NFCForgeRawTransceiveBlock tx, uint16_t fid, size_t maxBytes) {
    uint8_t sel[7] = { 0x00, 0xA4, 0x02, 0x0C, 0x02, (uint8_t)(fid >> 8), (uint8_t)(fid & 0xFF) };
    uint16_t sw = 0;
    sendAPDU(tx, sel, sizeof(sel), &sw);
    if (sw != 0x9000) return nil;

    uint8_t rd4[5] = { 0x00, 0xB0, 0x00, 0x00, 0x04 };
    NSData *h = sendAPDU(tx, rd4, 5, &sw);
    if (sw != 0x9000 || h.length < 2) return nil;

    size_t total = parseTLVTotalLength((const uint8_t *)h.bytes, h.length);
    if (total == 0 || total > maxBytes) total = MIN(maxBytes, (size_t)256);

    NSMutableData *out = [NSMutableData dataWithData:h];
    while (out.length < total) {
        size_t rem = total - out.length;
        uint8_t chunk = (uint8_t)MIN(rem, (size_t)0xDF);
        uint16_t off = (uint16_t)out.length;
        uint8_t rd[5] = { 0x00, 0xB0, (uint8_t)(off >> 8), (uint8_t)(off & 0xFF), chunk };
        NSData *part = sendAPDU(tx, rd, 5, &sw);
        if (!part.length || (sw != 0x9000 && (sw & 0xFF00) != 0x6200)) break;
        [out appendData:part];
        if (part.length < chunk) break;
    }
    return out;
}

// Recursive BER-TLV finder for EMV / DG11 / DG12
static void collectTLVTags(const uint8_t *buf, size_t len, NSMutableDictionary<NSNumber *, NSData *> *map, int depth) {
    if (!buf || len < 2 || depth > 6) return;
    size_t pos = 0;
    while (pos < len) {
        if (buf[pos] == 0x00 || buf[pos] == 0xFF) { pos++; continue; }
        nfc_tlv_t t;
        int adv = nfc_tlv_next(buf + pos, len - pos, &t);
        if (adv <= 0) break;
        if (!map[@(t.tag)]) {
            map[@(t.tag)] = [NSData dataWithBytes:t.value length:t.valueLen];
        }
        // Constructed bit (bit 5 of first tag byte)
        uint8_t firstByte = buf[pos];
        if ((firstByte & 0x20) != 0 && t.valueLen > 0) {
            collectTLVTags(t.value, t.valueLen, map, depth + 1);
        }
        pos += (size_t)adv;
    }
}

#pragma mark - Auto-Probe Parsers

+ (BOOL)tryParseNTAG:(NFCForgeTagEntry *)entry tx:(NFCForgeRawTransceiveBlock)tx {
    uint8_t cmd[1] = { 0x60 }; // GET_VERSION
    NSData *rsp = tx([NSData dataWithBytes:cmd length:1], nil);
    if (!rsp || rsp.length != 8) return NO;
    char desc[128];
    nfc_ntag_describe_version((const uint8_t *)rsp.bytes, desc, sizeof(desc));
    NSString *model = [NSString stringWithUTF8String:desc];
    entry.cardCategory = @"ntag";
    entry.parsedHeadline = model;
    entry.parsedSummary = [NSString stringWithFormat:@"芯片型号：%@\nGET_VERSION：%@",
                           model, [NFCForgeClient hexStringFromData:rsp spaced:YES]];
    entry.parsedFields = @{@"model": model, @"getVersionHex": [NFCForgeClient hexStringFromData:rsp spaced:NO]};
    return YES;
}

+ (BOOL)tryParseFeliCa:(NFCForgeTagEntry *)entry tx:(NFCForgeRawTransceiveBlock)tx {
    NSData *idm = [NFCForgeClient dataFromHexString:entry.idmHex ?: @""];
    if (idm.length != 8) return NO;

    // 1. Try Suica / PASMO / ICOCA (Service 0x090F -> LE: 0x0F, 0x09)
    // Read Without Encryption: [06] [IDm:8] [numSvc=1] [svcLE:2] [numBlk=10] [blockList: 2*10]
    uint8_t nBlk = 10;
    uint8_t cmd[1 + 8 + 1 + 2 + 1 + 20];
    size_t p = 0;
    cmd[p++] = 0x06;
    memcpy(cmd + p, idm.bytes, 8); p += 8;
    cmd[p++] = 0x01;
    cmd[p++] = 0x0F; cmd[p++] = 0x09; // Service 0x090F (Suica History)
    cmd[p++] = nBlk;
    for (uint8_t i = 0; i < nBlk; i++) {
        cmd[p++] = 0x80; // 2-byte block list element, service idx 0
        cmd[p++] = i;
    }
    NSData *rsp = tx([NSData dataWithBytes:cmd length:p], nil);
    // Response: [07] [IDm:8] [SF1] [SF2] [numBlk] [blocks: 16*numBlk] (or prefixed with length byte)
    if (rsp.length >= 12) {
        const uint8_t *b = (const uint8_t *)rsp.bytes;
        size_t off = (b[0] == rsp.length && rsp.length > 1 && b[1] == 0x07) ? 1 : 0;
        if (off + 12 <= rsp.length && b[off] == 0x07 && b[off + 9] == 0x00 && b[off + 10] == 0x00) {
            uint8_t count = b[off + 11];
            if (count > 0 && off + 12 + (size_t)count * 16 <= rsp.length) {
                NSMutableArray<NSString *> *logs = [NSMutableArray array];
                int latestBal = -1;
                for (uint8_t i = 0; i < count; i++) {
                    int bal = 0;
                    char line[128];
                    if (nfc_felica_parse_suica_block(b + off + 12 + (size_t)i * 16, &bal, line, sizeof(line))) {
                        if (latestBal < 0) latestBal = bal;
                        [logs addObject:[NSString stringWithUTF8String:line]];
                    }
                }
                if (latestBal >= 0) {
                    entry.cardCategory = @"felica";
                    entry.name = [NSString stringWithFormat:@"Suica / 交通卡 (¥%d)", latestBal];
                    entry.parsedHeadline = [NSString stringWithFormat:@"FeliCa 交通卡 · 余额 ¥%d (JPY)", latestBal];
                    entry.parsedSummary = [NSString stringWithFormat:@"卡片类型：Suica / PASMO / ICOCA (FeliCa 0003)\n当前余额：¥%d 日元\n\n最近乘车/消费记录：\n%@",
                                           latestBal, [logs componentsJoinedByString:@"\n"]];
                    entry.parsedFields = @{@"balanceJPY": @(latestBal), @"logs": logs};
                    return YES;
                }
            }
        }
    }

    // 2. Try Hong Kong Octopus (Service 0x0117 -> LE: 0x17, 0x01, 1 block)
    p = 0;
    cmd[p++] = 0x06;
    memcpy(cmd + p, idm.bytes, 8); p += 8;
    cmd[p++] = 0x01;
    cmd[p++] = 0x17; cmd[p++] = 0x01;
    cmd[p++] = 0x01;
    cmd[p++] = 0x80; cmd[p++] = 0x00;
    rsp = tx([NSData dataWithBytes:cmd length:p], nil);
    if (rsp.length >= 28) {
        const uint8_t *b = (const uint8_t *)rsp.bytes;
        size_t off = (b[0] == rsp.length && rsp.length > 1 && b[1] == 0x07) ? 1 : 0;
        if (off + 28 <= rsp.length && b[off] == 0x07 && b[off + 9] == 0x00 && b[off + 10] == 0x00) {
            const uint8_t *blk = b + off + 12;
            uint32_t raw = ((uint32_t)blk[0] << 24) | ((uint32_t)blk[1] << 16) | ((uint32_t)blk[2] << 8) | blk[3];
            double hkd = ((double)((int64_t)raw - 350)) / 10.0;
            entry.cardCategory = @"felica";
            entry.name = [NSString stringWithFormat:@"八达通 (HK$%.1f)", hkd];
            entry.parsedHeadline = [NSString stringWithFormat:@"香港八达通 · 余额 HK$%.1f", hkd];
            entry.parsedSummary = [NSString stringWithFormat:@"卡片类型：香港八达通 (Octopus / FeliCa 8008)\n当前余额：HK$%.1f", hkd];
            entry.parsedFields = @{@"balanceHKD": @(hkd)};
            return YES;
        }
    }
    return NO;
}

+ (BOOL)tryParsePassportUnauth:(NFCForgeTagEntry *)entry tx:(NFCForgeRawTransceiveBlock)tx {
    // 1. Read EF.CardAccess (FID 011C) before selecting eMRTD AID (per ICAO 9303 it resides under MF)
    NSData *cardAccess = readPlainEF(tx, 0x011C, 512);
    // 2. Probe ICAO 9303 eMRTD AID: A0 00 00 02 47 10 01
    static const uint8_t kEmrtdAID[7] = { 0xA0, 0x00, 0x00, 0x02, 0x47, 0x10, 0x01 };
    uint16_t sw = 0;
    selectAID(tx, kEmrtdAID, sizeof(kEmrtdAID), 0x0C, &sw);
    if (sw != 0x9000 && !cardAccess.length) return NO;

    char caSummary[256] = "无 EF.CardAccess（仅支持传统 BAC）";
    if (cardAccess.length > 0) {
        nfc_icao_parse_card_access((const uint8_t *)cardAccess.bytes, cardAccess.length, caSummary, sizeof(caSummary));
    }
    // Check whether EF.COM (011E) requires BAC/PACE (0x6982)
    uint16_t comSW = 0;
    uint8_t selCom[7] = { 0x00, 0xA4, 0x02, 0x0C, 0x02, 0x01, 0x1E };
    sendAPDU(tx, selCom, sizeof(selCom), &comSW);
    if (comSW == 0x9000) {
        uint8_t rdCom[5] = { 0x00, 0xB0, 0x00, 0x00, 0x04 };
        sendAPDU(tx, rdCom, 5, &comSW);
    }

    NSString *caStr = [NSString stringWithUTF8String:caSummary];
    entry.cardCategory = @"passport";
    entry.name = @"电子护照 / 电子旅行证件";
    entry.parsedHeadline = @"ICAO 9303 电子证件 · 点“护照读取”输入 MRZ 解锁资料与人像";
    entry.parsedSummary = [NSString stringWithFormat:
                           @"证件类型：ICAO 9303 电子旅行证件 (eMRTD)\n"
                           @"eMRTD 应用 (A0000002471001)：%@\n"
                           @"免密安全协议 (EF.CardAccess)：%@\n"
                           @"数据组访问状态：%@\n\n"
                           @"提示：点击“护照读取”输入证件号、出生日期、有效期（或粘贴机读码），即可通过 BAC 解密读取姓名、国籍、证件号、有效期与芯片内高清证件人像照片。",
                           sw == 0x9000 ? @"已确认 (SW=9000)" : @"未直接选通",
                           caStr,
                           comSW == 0x6982 ? @"受 BAC/PACE 加密保护 (SW=6982)" : [NSString stringWithFormat:@"SW=%04X", comSW]];
    entry.parsedFields = @{
        @"isPassport": @YES,
        @"unlocked": @NO,
        @"cardAccess": caStr,
        @"emrtdSW": [NSString stringWithFormat:@"%04X", sw]
    };
    return YES;
}

+ (BOOL)tryParseChinaTransit:(NFCForgeTagEntry *)entry tx:(NFCForgeRawTransceiveBlock)tx {
    struct { const uint8_t aid[16]; size_t len; const char *label; } apps[] = {
        { {0xA0,0x00,0x00,0x06,0x32,0x01,0x01,0x05}, 8, "中国交通联合 (T-Union)" },
        { {0xA0,0x00,0x00,0x00,0x03,0x86,0x98,0x07,0x01}, 9, "住建部城建通 / 市政一卡通" },
        { {0x31,0x50,0x41,0x59,0x2E,0x53,0x59,0x53,0x2E,0x44,0x44,0x46,0x30,0x31}, 14, "PBOC 市政交通卡 (1PAY)" },
    };
    const char *matchedLabel = NULL;
    for (size_t i = 0; i < sizeof(apps) / sizeof(apps[0]); i++) {
        uint16_t sw = 0;
        selectAID(tx, apps[i].aid, apps[i].len, 0x00, &sw);
        if (sw == 0x9000) { matchedLabel = apps[i].label; break; }
    }
    if (!matchedLabel) return NO;

    // Balance: 80 5C 00 02 04
    uint16_t sw = 0;
    uint8_t balCmd[5] = { 0x80, 0x5C, 0x00, 0x02, 0x04 };
    NSData *balData = sendAPDU(tx, balCmd, 5, &sw);
    if (sw != 0x9000 || balData.length < 4) {
        // Some cards require selecting DF 0x1001 first
        uint8_t sel1001[7] = { 0x00, 0xA4, 0x00, 0x00, 0x02, 0x10, 0x01 };
        sendAPDU(tx, sel1001, 7, &sw);
        balData = sendAPDU(tx, balCmd, 5, &sw);
        if (sw != 0x9000 || balData.length < 4) return NO;
    }
    const uint8_t *bb = (const uint8_t *)balData.bytes;
    uint32_t fen = ((uint32_t)bb[0] << 24) | ((uint32_t)bb[1] << 16) | ((uint32_t)bb[2] << 8) | bb[3];

    // Basic info file SFI 0x15 -> P1=0x95: 00 B0 95 00 00
    uint8_t infoCmd[5] = { 0x00, 0xB0, 0x95, 0x00, 0x00 };
    NSData *infoData = sendAPDU(tx, infoCmd, 5, &sw);
    NSString *cardNo = @"-", *issueDate = @"-", *expDate = @"-";
    if (sw == 0x9000 && infoData.length >= 28) {
        const uint8_t *ib = (const uint8_t *)infoData.bytes;
        char cBuf[24], d1[12], d2[12];
        nfc_bcd_to_str(ib + 10, 10, cBuf, sizeof(cBuf));
        nfc_bcd_to_str(ib + 20, 4, d1, sizeof(d1));
        nfc_bcd_to_str(ib + 24, 4, d2, sizeof(d2));
        cardNo = [NSString stringWithUTF8String:cBuf];
        issueDate = [NSString stringWithUTF8String:d1];
        expDate = [NSString stringWithUTF8String:d2];
    }

    // Recent 10 transaction records (SFI 24 / 0x18 -> P2 = (24<<3)|4 = 0xC4)
    NSMutableArray<NSString *> *logs = [NSMutableArray array];
    for (uint8_t rec = 1; rec <= 10; rec++) {
        uint8_t logCmd[5] = { 0x00, 0xB2, rec, 0xC4, 0x00 };
        NSData *recData = sendAPDU(tx, logCmd, 5, &sw);
        if (sw != 0x9000 || recData.length < 23) break;
        char line[128];
        if (nfc_pboc_parse_transit_log((const uint8_t *)recData.bytes, recData.length, line, sizeof(line))) {
            [logs addObject:[NSString stringWithUTF8String:line]];
        }
    }

    NSString *balStr = [NSString stringWithFormat:@"¥%u.%02u", fen / 100U, fen % 100U];
    NSString *labelStr = [NSString stringWithUTF8String:matchedLabel] ?: @"交通卡";
    entry.cardCategory = @"transit";
    entry.name = [NSString stringWithFormat:@"%@ (%@)", labelStr, balStr];
    entry.parsedHeadline = [NSString stringWithFormat:@"%@ · 余额 %@", labelStr, balStr];
    NSMutableString *sum = [NSMutableString stringWithFormat:
                            @"卡片类型：%@\n当前余额：%@\n卡号：%@\n发卡/有效期：%@ ~ %@\n",
                            labelStr, balStr, cardNo, issueDate, expDate];
    if (logs.count > 0) {
        [sum appendFormat:@"\n最近 %lu 条交易流水：\n%@", (unsigned long)logs.count, [logs componentsJoinedByString:@"\n"]];
    }
    entry.parsedSummary = sum;
    entry.parsedFields = @{@"balanceFen": @(fen), @"cardNo": cardNo, @"logs": logs};
    return YES;
}

+ (BOOL)tryParseEMVBankCard:(NFCForgeTagEntry *)entry tx:(NFCForgeRawTransceiveBlock)tx {
    static const uint8_t kPPSE[14] = "2PAY.SYS.DDF01";
    uint16_t sw = 0;
    NSData *ppse = selectAID(tx, kPPSE, 14, 0x00, &sw);
    if (sw != 0x9000 || ppse.length < 8) return NO;

    NSMutableDictionary<NSNumber *, NSData *> *ppseTags = [NSMutableDictionary dictionary];
    collectTLVTags((const uint8_t *)ppse.bytes, ppse.length, ppseTags, 0);
    NSData *aid = ppseTags[@(0x4F)];
    if (aid.length < 5) return NO;

    NSData *lblData = ppseTags[@(0x50)] ?: ppseTags[@(0x9F12)];
    NSString *appLabel = lblData ? [[NSString alloc] initWithData:lblData encoding:NSUTF8StringEncoding] : @"EMV / PBOC 银行卡";
    if (!appLabel.length) appLabel = @"EMV / PBOC 银行卡";

    NSData *fci = selectAID(tx, (const uint8_t *)aid.bytes, aid.length, 0x00, &sw);
    if (sw != 0x9000) return NO;

    NSMutableDictionary<NSNumber *, NSData *> *tags = [NSMutableDictionary dictionary];
    if (fci.length) collectTLVTags((const uint8_t *)fci.bytes, fci.length, tags, 0);
    if (!lblData && (tags[@(0x50)] || tags[@(0x9F12)])) {
        NSData *ld = tags[@(0x50)] ?: tags[@(0x9F12)];
        NSString *s = [[NSString alloc] initWithData:ld encoding:NSUTF8StringEncoding];
        if (s.length) appLabel = s;
    }

    // Build PDOL value bytes for GPO (80 A8 00 00)
    NSMutableData *pdolVals = [NSMutableData data];
    NSData *pdolDef = tags[@(0x9F38)];
    if (pdolDef.length > 0) {
        const uint8_t *pb = (const uint8_t *)pdolDef.bytes;
        size_t pos = 0;
        while (pos < pdolDef.length) {
            uint32_t tag = pb[pos++];
            if ((tag & 0x1F) == 0x1F && pos < pdolDef.length) tag = (tag << 8) | pb[pos++];
            if (pos >= pdolDef.length) break;
            uint8_t reqLen = pb[pos++];
            NSMutableData *item = [NSMutableData dataWithLength:reqLen];
            uint8_t *m = (uint8_t *)item.mutableBytes;
            if (tag == 0x9F66 && reqLen >= 4) { m[0] = 0x36; m[1] = 0x00; m[2] = 0x00; m[3] = 0x00; } // TTQ
            else if ((tag == 0x9F1A || tag == 0x5F2A) && reqLen == 2) { m[0] = 0x01; m[1] = 0x56; }   // CNY 0156
            else if (tag == 0x9A && reqLen == 3) { m[0] = 0x26; m[1] = 0x12; m[2] = 0x12; }            // Date
            else if (tag == 0x9F37 && reqLen == 4) { arc4random_buf(m, 4); }                           // Unpredictable No
            [pdolVals appendData:item];
        }
    }
    NSMutableData *gpo = [NSMutableData data];
    uint8_t gpoHdr[4] = { 0x80, 0xA8, 0x00, 0x00 };
    [gpo appendBytes:gpoHdr length:4];
    uint8_t lc = (uint8_t)(2 + pdolVals.length);
    [gpo appendBytes:&lc length:1];
    uint8_t tag83[2] = { 0x83, (uint8_t)pdolVals.length };
    [gpo appendBytes:tag83 length:2];
    [gpo appendData:pdolVals];
    uint8_t le0 = 0x00;
    [gpo appendBytes:&le0 length:1];

    NSData *gpoRsp = sendAPDU(tx, (const uint8_t *)gpo.bytes, gpo.length, &sw);
    if (sw == 0x9000 && gpoRsp.length > 2) {
        collectTLVTags((const uint8_t *)gpoRsp.bytes, gpoRsp.length, tags, 0);
        // Handle Format 1 GPO response (tag 0x80: 2B AIP + AFL)
        NSData *fmt1 = tags[@(0x80)];
        if (fmt1.length >= 6 && !tags[@(0x94)]) {
            tags[@(0x94)] = [fmt1 subdataWithRange:NSMakeRange(2, fmt1.length - 2)];
        }
    }

    // Read AFL records (or fallback SFI 1..2, rec 1..3)
    NSData *afl = tags[@(0x94)];
    if (afl.length >= 4) {
        const uint8_t *ab = (const uint8_t *)afl.bytes;
        for (size_t i = 0; i + 4 <= afl.length; i += 4) {
            uint8_t sfi = (uint8_t)(ab[i] >> 3);
            uint8_t rStart = ab[i + 1], rEnd = MIN(ab[i + 2], (uint8_t)(ab[i + 1] + 4));
            for (uint8_t r = rStart; r <= rEnd; r++) {
                uint8_t rd[5] = { 0x00, 0xB2, r, (uint8_t)((sfi << 3) | 4), 0x00 };
                NSData *rec = sendAPDU(tx, rd, 5, &sw);
                if (sw == 0x9000 && rec.length > 2) collectTLVTags((const uint8_t *)rec.bytes, rec.length, tags, 0);
            }
        }
    } else {
        for (uint8_t sfi = 1; sfi <= 2; sfi++) {
            for (uint8_t r = 1; r <= 3; r++) {
                uint8_t rd[5] = { 0x00, 0xB2, r, (uint8_t)((sfi << 3) | 4), 0x00 };
                NSData *rec = sendAPDU(tx, rd, 5, &sw);
                if (sw == 0x9000 && rec.length > 2) collectTLVTags((const uint8_t *)rec.bytes, rec.length, tags, 0);
            }
        }
    }

    // Extract PAN & Expiry from 5A / 5F24 or Track 2 (57)
    NSString *pan = nil, *expiry = nil, *holder = nil;
    if (tags[@(0x5A)]) {
        char buf[32];
        nfc_bcd_to_str((const uint8_t *)tags[@(0x5A)].bytes, tags[@(0x5A)].length, buf, sizeof(buf));
        pan = [NSString stringWithUTF8String:buf];
    }
    if (tags[@(0x5F24)] && tags[@(0x5F24)].length >= 2) {
        char buf[16];
        nfc_bcd_to_str((const uint8_t *)tags[@(0x5F24)].bytes, tags[@(0x5F24)].length, buf, sizeof(buf));
        if (strlen(buf) >= 4) expiry = [NSString stringWithFormat:@"20%c%c-%c%c", buf[0], buf[1], buf[2], buf[3]];
    }
    if ((!pan || !expiry) && tags[@(0x57)]) {
        char buf[64];
        nfc_bcd_to_str((const uint8_t *)tags[@(0x57)].bytes, tags[@(0x57)].length, buf, sizeof(buf));
        NSString *t2 = [NSString stringWithUTF8String:buf];
        NSRange dPos = [t2 rangeOfString:@"D"];
        if (dPos.location != NSNotFound) {
            if (!pan) pan = [t2 substringToIndex:dPos.location];
            if (!expiry && dPos.location + 5 <= t2.length) {
                NSString *ym = [t2 substringWithRange:NSMakeRange(dPos.location + 1, 4)];
                expiry = [NSString stringWithFormat:@"20%@-%@", [ym substringToIndex:2], [ym substringFromIndex:2]];
            }
        }
    }
    if (tags[@(0x5F20)]) {
        holder = [[[NSString alloc] initWithData:tags[@(0x5F20)] encoding:NSUTF8StringEncoding]
                  stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }

    // Optional PBOC Electronic Cash balance (80 CA 9F 79 00) & ATC (80 CA 9F 36 00)
    NSString *ecBal = nil;
    uint8_t ecCmd[5] = { 0x80, 0xCA, 0x9F, 0x79, 0x00 };
    NSData *ecRsp = sendAPDU(tx, ecCmd, 5, &sw);
    if (sw == 0x9000 && ecRsp.length >= 6) {
        NSMutableDictionary<NSNumber *, NSData *> *ecT = [NSMutableDictionary dictionary];
        collectTLVTags((const uint8_t *)ecRsp.bytes, ecRsp.length, ecT, 0);
        NSData *v = ecT[@(0x9F79)];
        if (v.length == 6) {
            char bcd[16];
            nfc_bcd_to_str((const uint8_t *)v.bytes, 6, bcd, sizeof(bcd));
            unsigned long long fen = strtoull(bcd, NULL, 10);
            ecBal = [NSString stringWithFormat:@"¥%llu.%02llu", fen / 100ULL, fen % 100ULL];
        }
    }

    NSString *aidHex = [NFCForgeClient hexStringFromData:aid spaced:NO];
    NSString *panDisplay = pan.length ? pan : @"未公开 (需联机)";
    entry.cardCategory = @"emv";
    entry.name = appLabel;
    entry.parsedHeadline = pan.length ? [NSString stringWithFormat:@"%@ · %@", appLabel, pan] : appLabel;
    NSMutableString *sum = [NSMutableString stringWithFormat:
                            @"应用名称：%@\nAID：%@\n卡号 (PAN)：%@\n有效期：%@\n",
                            appLabel, aidHex, panDisplay, expiry ?: @"-"];
    if (holder.length > 0 && ![holder isEqualToString:@"/"]) [sum appendFormat:@"持卡人：%@\n", holder];
    if (ecBal.length > 0) [sum appendFormat:@"PBOC 电子现金余额：%@\n", ecBal];
    entry.parsedSummary = sum;
    entry.parsedFields = @{
        @"appLabel": appLabel,
        @"aid": aidHex,
        @"pan": pan ?: @"",
        @"expiry": expiry ?: @"",
        @"holder": holder ?: @"",
        @"ecBalance": ecBal ?: @""
    };
    return YES;
}

#pragma mark - 6. China 2nd-Gen Resident ID Card (ISO 14443-3B / Chip DN 00 36 00 00 08)

+ (BOOL)tryParseChinaResidentID:(NFCForgeTagEntry *)entry
                             tx:(NFCForgeRawTransceiveBlock)tx
                       progress:(nullable void (^)(NSString *step))progress
                     allowBasic:(BOOL)allowBasic {
    if (entry.technology != 2 && !allowBasic) return NO;

    uint16_t sw = 0;
    static const uint8_t kReadDN[5] = { 0x00, 0x36, 0x00, 0x00, 0x08 };
    if (progress) progress(@"正在发送二代证芯片 DN 读取指令 (00 36 00 00 08)…");
    NSData *dn = sendAPDU(tx, kReadDN, sizeof(kReadDN), &sw);
    NSString *attribRespHex = nil;

    // If direct 00 36 failed (e.g. Frame RF / Type 3B needs explicit ATTRIB 1D <PUPI:4> 00 08 01 08)
    if (sw != 0x9000 || dn.length < 8) {
        NSData *pupiData = entry.pupiHex.length == 8 ? [NFCForgeClient dataFromHexString:entry.pupiHex] : nil;
        uint8_t attrib[9] = { 0x1D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x01, 0x08 };
        if (pupiData.length == 4) {
            memcpy(attrib + 1, pupiData.bytes, 4);
        }
        if (progress) progress(@"尝试发送 ISO 14443-3B ATTRIB (1D … 00 08 01 08) 并重试读取 DN…");
        NSError *aErr = nil;
        NSData *aRsp = tx([NSData dataWithBytes:attrib length:sizeof(attrib)], &aErr);
        if (aRsp.length > 0) {
            attribRespHex = [NFCForgeClient hexStringFromData:aRsp spaced:YES];
        }
        sw = 0;
        dn = sendAPDU(tx, kReadDN, sizeof(kReadDN), &sw);
    }

    BOOL gotDN = (sw == 0x9000 && dn.length >= 8);
    if (!gotDN && !allowBasic) {
        return NO;
    }

    // Optional challenge probe (00 84 00 00 08) to verify APDU channel responsiveness for SAM relay
    uint16_t chalSW = 0;
    static const uint8_t kGetChal[5] = { 0x00, 0x84, 0x00, 0x00, 0x08 };
    NSData *chal = sendAPDU(tx, kGetChal, sizeof(kGetChal), &chalSW);
    NSString *chalHex = (chalSW == 0x9000 && chal.length > 0) ? [NFCForgeClient hexStringFromData:chal spaced:YES] : nil;

    NSString *dnHex = gotDN ? [NFCForgeClient hexStringFromData:[dn subdataWithRange:NSMakeRange(0, 8)] spaced:NO] : @"";
    NSString *dnSpaced = gotDN ? [NFCForgeClient hexStringFromData:[dn subdataWithRange:NSMakeRange(0, 8)] spaced:YES] : @"未返回";

    entry.cardCategory = @"cnid";
    if (gotDN) {
        entry.name = [NSString stringWithFormat:@"中国二代身份证 [%@]", [dnHex substringToIndex:MIN(dnHex.length, 8)]];
        entry.parsedHeadline = [NSString stringWithFormat:@"芯片 DN：%@", dnSpaced];
    } else {
        entry.name = @"ISO 14443-B 证件 / 二代证探测";
        entry.parsedHeadline = [NSString stringWithFormat:@"已发现 Type B 芯片 (0036 SW=%04X)", sw];
    }

    NSMutableString *sum = [NSMutableString string];
    [sum appendString:@"证件标准：中华人民共和国第二代居民身份证 (ISO 14443-3B)\n"];
    [sum appendFormat:@"芯片唯一标识 DN / GUID (00 36 00 00 08)：%@\n", dnSpaced];
    if (!gotDN) {
        [sum appendFormat:@"00 36 状态字：SW=%04X（未返回 8 字节 DN，可切换 Frame RF 开关后重试）\n", sw];
    }
    if (entry.pupiHex.length)    [sum appendFormat:@"PUPI：%@\n", entry.pupiHex];
    if (entry.appDataHex.length) [sum appendFormat:@"AppData：%@\n", entry.appDataHex];
    if (attribRespHex.length)    [sum appendFormat:@"ATTRIB (1D) 响应：%@\n", attribRespHex];
    if (chalHex.length)          [sum appendFormat:@"芯片随机数 (00 84)：%@\n", chalHex];
    [sum appendString:@"\n安全边界说明：\n"];
    [sum appendString:@"• 芯片 DN 码与 Type 3B 底层参数可直接离线读取（常用于门禁/核验识别）。\n"];
    [sum appendString:@"• 姓名、性别、住址、18 位身份证号、WLT 证件照及指纹信息受公安部物理 SAM 安全模组与国密算法加密保护（需 00 88 / 00 82 双向认证），任何纯手机本地离线方式均无法直接解密明文，需对接持有合法 SAM 模组的云解码透传服务或外置 SAM 读卡器。"];

    entry.parsedSummary = sum;
    entry.parsedFields = @{
        @"isChinaID": @YES,
        @"dnReadOK": @(gotDN),
        @"dnHex": dnHex,
        @"dnSpaced": dnSpaced,
        @"dnStatusWord": [NSString stringWithFormat:@"%04X", sw],
        @"pupi": entry.pupiHex ?: @"",
        @"appData": entry.appDataHex ?: @"",
        @"challengeHex": chalHex ?: @"",
        @"samRequired": @YES
    };
    return YES;
}

+ (BOOL)readChinaIDEntry:(NFCForgeTagEntry *)entry
              transceive:(NFCForgeRawTransceiveBlock)transceive
                progress:(nullable void (^)(NSString *))progress
                   error:(NSError * _Nullable * _Nullable)error {
    if (!entry || !transceive) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgeCNID" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无效的二代证读取会话"}];
        return NO;
    }
    return [self tryParseChinaResidentID:entry tx:transceive progress:progress allowBasic:YES];
}

+ (void)autoProbeAndParseEntry:(NFCForgeTagEntry *)entry
                    transceive:(NFCForgeRawTransceiveBlock)transceive {
    if (!entry || !transceive) return;
    if (entry.technology == 4) {
        [self tryParseFeliCa:entry tx:transceive];
        return;
    }
    if (entry.technology == 1 && (entry.tagType == 1 || entry.tagType == 14)) {
        if ([self tryParseNTAG:entry tx:transceive]) return;
    }
    if (entry.technology == 2) {
        if ([self tryParseChinaResidentID:entry tx:transceive progress:nil allowBasic:NO]) return;
    }
    if (entry.technology == 1 || entry.technology == 2) {
        if ([self tryParsePassportUnauth:entry tx:transceive]) return;
        if ([self tryParseChinaTransit:entry tx:transceive]) return;
        if ([self tryParseEMVBankCard:entry tx:transceive]) return;
    }
}

#pragma mark - Full ICAO 9303 BAC Passport Reader

static NSData * _Nullable smSendAPDU(nfc_bac_session_t *sess,
                                     NFCForgeRawTransceiveBlock tx,
                                     uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                                     const uint8_t * _Nullable data, size_t dataLen,
                                     BOOL hasLe, uint8_t le,
                                     uint16_t *innerSWOut) {
    uint8_t wrapped[320];
    int wLen = nfc_bac_wrap_apdu(sess, cla, ins, p1, p2, data, dataLen, hasLe ? true : false, le, wrapped, sizeof(wrapped));
    if (wLen <= 0) return nil;

    uint16_t outerSW = 0;
    NSData *smResp = sendAPDU(tx, wrapped, (size_t)wLen, &outerSW);
    if (!smResp.length) return nil;

    uint8_t plain[512];
    uint16_t innerSW = 0;
    int pLen = nfc_bac_unwrap_response(sess, (const uint8_t *)smResp.bytes, smResp.length, plain, sizeof(plain), &innerSW);
    if (pLen < 0) return nil;
    if (innerSWOut) *innerSWOut = innerSW;
    return [NSData dataWithBytes:plain length:(size_t)pLen];
}

typedef NSData * _Nullable (^NFCForgeSMSendBlock)(uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                                                const uint8_t * _Nullable data, size_t dataLen,
                                                BOOL hasLe, uint8_t le, uint16_t * _Nullable innerSWOut);

static NSData * _Nullable readProtectedEFWithSender(NFCForgeSMSendBlock smSend,
                                                    uint16_t fid,
                                                    size_t maxBytes,
                                                    void (^ _Nullable onChunk)(size_t got, size_t total)) {
    uint8_t fidBytes[2] = { (uint8_t)(fid >> 8), (uint8_t)(fid & 0xFF) };
    uint16_t sw = 0;
    smSend(0x00, 0xA4, 0x02, 0x0C, fidBytes, 2, NO, 0, &sw);
    if (sw != 0x9000) return nil;

    NSData *hdr = smSend(0x00, 0xB0, 0x00, 0x00, NULL, 0, YES, 0x04, &sw);
    if (sw != 0x9000 || hdr.length < 2) return nil;

    size_t total = parseTLVTotalLength((const uint8_t *)hdr.bytes, hdr.length);
    if (total == 0 || total > maxBytes) total = MIN(maxBytes, (size_t)65536);

    NSMutableData *out = [NSMutableData dataWithData:hdr];
    while (out.length < total) {
        size_t rem = total - out.length;
        uint8_t chunk = (uint8_t)MIN(rem, (size_t)0xD0); // Safe for both 3DES-SM and AES-SM short APDU
        uint16_t off = (uint16_t)out.length;
        NSData *part = smSend(0x00, 0xB0, (uint8_t)(off >> 8), (uint8_t)(off & 0xFF), NULL, 0, YES, chunk, &sw);
        if (!part.length || (sw != 0x9000 && (sw & 0xFF00) != 0x6200)) break;
        [out appendData:part];
        if (onChunk) onChunk(out.length, total);
        if (part.length < chunk) break;
    }
    return out;
}

static BOOL performPACEHandshake(const nfc_pace_info_t *info,
                                 NSString *docNumber, NSString *dobYYMMDD, NSString *expYYMMDD,
                                 NFCForgeRawTransceiveBlock tx,
                                 void (^ _Nullable progress)(NSString *),
                                 nfc_aes_sm_session_t *aesSess) {
    uint8_t kPi[32] = {0};
    if (!nfc_pace_derive_kpi(docNumber.UTF8String, dobYYMMDD.UTF8String, expYYMMDD.UTF8String, info->cipherKeyLen, kPi)) {
        return NO;
    }
    if (progress) progress([NSString stringWithFormat:@"正在尝试 %@ 握手 (MSE:SET AT)…", [NSString stringWithUTF8String:info->name]]);

    // 1. MSE:SET AT (00 22 C1 A4 <lc> 80 <oidLen> <oid> 83 01 01 84 01 <paramId>)
    uint8_t mse[32];
    size_t mp = 0;
    mse[mp++] = 0x00; mse[mp++] = 0x22; mse[mp++] = 0xC1; mse[mp++] = 0xA4;
    size_t bodyLen = 2 + info->oidLen + 3 + 3;
    mse[mp++] = (uint8_t)bodyLen;
    mse[mp++] = 0x80; mse[mp++] = (uint8_t)info->oidLen;
    memcpy(mse + mp, info->oid, info->oidLen); mp += info->oidLen;
    mse[mp++] = 0x83; mse[mp++] = 0x01; mse[mp++] = 0x01; // Password ref = MRZ (0x01)
    mse[mp++] = 0x84; mse[mp++] = 0x01; mse[mp++] = (uint8_t)info->paramId;
    uint16_t sw = 0;
    sendAPDU(tx, mse, mp, &sw);
    if (sw != 0x9000) return NO;

    // 2. GA Step 1: Request encrypted nonce z (10 86 00 00 02 7C 00 00)
    static const uint8_t ga1[8] = { 0x10, 0x86, 0x00, 0x00, 0x02, 0x7C, 0x00, 0x00 };
    NSData *r1 = sendAPDU(tx, ga1, sizeof(ga1), &sw);
    if (sw != 0x9000 || r1.length < 18) return NO;
    NSMutableDictionary<NSNumber *, NSData *> *t1 = [NSMutableDictionary dictionary];
    collectTLVTags((const uint8_t *)r1.bytes, r1.length, t1, 0);
    NSData *zData = t1[@(0x80)];
    if (!zData.length || (zData.length % 16) != 0 || zData.length > 32) return NO;
    uint8_t iv0[16] = {0}, sBuf[32] = {0};
    if (nfc_aes_cbc_decrypt(kPi, info->cipherKeyLen, iv0, (const uint8_t *)zData.bytes, zData.length, sBuf) != 0) return NO;

    // 3. GA Step 2: Map Nonce (send PubA = privA * G, receive PubIC_map)
    if (progress) progress(@"PACE Step 2/4：正在执行椭圆曲线 Generic Mapping…");
    nfc_ec_curve_id_t curve = (nfc_ec_curve_id_t)info->paramId;
    uint8_t G[65], privA[32], pubA[65];
    arc4random_buf(privA, 32); privA[0] &= 0x3F; privA[31] |= 0x01;
    if (!nfc_ec_get_generator(curve, G) || !nfc_ec_point_mul(curve, privA, G, pubA)) return NO;

    uint8_t ga2[80];
    size_t p2 = 0;
    ga2[p2++] = 0x10; ga2[p2++] = 0x86; ga2[p2++] = 0x00; ga2[p2++] = 0x00;
    ga2[p2++] = 69; // 7C 43 81 41 <65>
    ga2[p2++] = 0x7C; ga2[p2++] = 67;
    ga2[p2++] = 0x81; ga2[p2++] = 65;
    memcpy(ga2 + p2, pubA, 65); p2 += 65;
    ga2[p2++] = 0x00;
    NSData *r2 = sendAPDU(tx, ga2, p2, &sw);
    if (sw != 0x9000 || r2.length < 67) return NO;
    NSMutableDictionary<NSNumber *, NSData *> *t2 = [NSMutableDictionary dictionary];
    collectTLVTags((const uint8_t *)r2.bytes, r2.length, t2, 0);
    NSData *pubICMap = t2[@(0x82)];
    if (pubICMap.length != 65) return NO;

    uint8_t mappedG[65];
    if (!nfc_pace_gm_map_generator(curve, sBuf, zData.length, privA, (const uint8_t *)pubICMap.bytes, mappedG)) return NO;

    // 4. GA Step 3: Key Agreement on mapped generator G'
    if (progress) progress(@"PACE Step 3/4：正在协商临时 ECDH 会话密钥…");
    uint8_t privB[32], pubB[65];
    arc4random_buf(privB, 32); privB[0] &= 0x3F; privB[31] |= 0x01;
    if (!nfc_ec_point_mul(curve, privB, mappedG, pubB)) return NO;

    uint8_t ga3[80];
    size_t p3 = 0;
    ga3[p3++] = 0x10; ga3[p3++] = 0x86; ga3[p3++] = 0x00; ga3[p3++] = 0x00;
    ga3[p3++] = 69;
    ga3[p3++] = 0x7C; ga3[p3++] = 67;
    ga3[p3++] = 0x83; ga3[p3++] = 65;
    memcpy(ga3 + p3, pubB, 65); p3 += 65;
    ga3[p3++] = 0x00;
    NSData *r3 = sendAPDU(tx, ga3, p3, &sw);
    if (sw != 0x9000 || r3.length < 67) return NO;
    NSMutableDictionary<NSNumber *, NSData *> *t3 = [NSMutableDictionary dictionary];
    collectTLVTags((const uint8_t *)r3.bytes, r3.length, t3, 0);
    NSData *pubIC2 = t3[@(0x84)];
    if (pubIC2.length != 65) return NO;

    uint8_t sharedPt[65];
    if (!nfc_ec_point_mul(curve, privB, (const uint8_t *)pubIC2.bytes, sharedPt)) return NO;
    uint8_t tokIFD[8], expTokIC[8];
    if (!nfc_pace_derive_session(info, sharedPt + 1, pubB, (const uint8_t *)pubIC2.bytes, aesSess, tokIFD, expTokIC)) return NO;

    // 5. GA Step 4: Mutual Authentication Token exchange (00 86 00 00 0C 7C 0A 85 08 <tokIFD> 00)
    if (progress) progress(@"PACE Step 4/4：正在校验双向认证令牌…");
    uint8_t ga4[18] = { 0x00, 0x86, 0x00, 0x00, 0x0C, 0x7C, 0x0A, 0x85, 0x08 };
    memcpy(ga4 + 9, tokIFD, 8);
    ga4[17] = 0x00;
    NSData *r4 = sendAPDU(tx, ga4, sizeof(ga4), &sw);
    if (sw != 0x9000 || r4.length < 10) return NO;
    NSMutableDictionary<NSNumber *, NSData *> *t4 = [NSMutableDictionary dictionary];
    collectTLVTags((const uint8_t *)r4.bytes, r4.length, t4, 0);
    NSData *tokIC = t4[@(0x86)];
    return (tokIC.length == 8 && memcmp(tokIC.bytes, expTokIC, 8) == 0);
}

static BOOL hasNonPrintableControls(NSString *s) {
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < 0x20 && c != '\n' && c != '\r' && c != '\t') return YES;
        if (c == 0x7F || c == 0xFFFD) return YES;
    }
    return NO;
}

static NSString * _Nullable cleanICAOText(NSString * _Nullable raw) {
    if (!raw.length) return nil;
    NSString *s = [raw stringByReplacingOccurrencesOfString:@"\0" withString:@""];
    NSMutableString *out = [NSMutableString stringWithCapacity:s.length];
    BOOL inFiller = NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '<') {
            inFiller = YES;
        } else {
            if (inFiller && out.length > 0) {
                unichar prev = [out characterAtIndex:out.length - 1];
                BOOL bothCJK = (prev >= 0x4E00 && prev <= 0x9FFF && c >= 0x4E00 && c <= 0x9FFF);
                if (!bothCJK && prev != ' ') [out appendString:@" "];
            }
            inFiller = NO;
            [out appendFormat:@"%C", c];
        }
    }
    NSString *trimmed = [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return trimmed.length ? trimmed : nil;
}

static NSString * _Nullable decodePassportText(NSData * _Nullable d) {
    if (!d.length) return nil;
    const uint8_t *b = (const uint8_t *)d.bytes;
    size_t len = d.length;
    while (len > 0 && b[len - 1] == 0x00) len--;
    if (len == 0) return nil;
    NSData *trimmedData = (len == d.length) ? d : [NSData dataWithBytes:b length:len];

    // 1. Check UTF-16 BOM
    if (len >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
        NSString *s = [[NSString alloc] initWithData:trimmedData encoding:NSUTF16BigEndianStringEncoding];
        if (s.length) return cleanICAOText(s);
    }
    if (len >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
        NSString *s = [[NSString alloc] initWithData:trimmedData encoding:NSUTF16LittleEndianStringEncoding];
        if (s.length) return cleanICAOText(s);
    }

    // 2. Heuristic for BOM-less UTF-16BE ASCII (alternating 0x00 bytes)
    if ((d.length % 2) == 0 && d.length >= 4 && b[0] == 0x00 && b[1] >= 0x20 && b[1] < 0x7F) {
        NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF16BigEndianStringEncoding];
        if (s.length && !hasNonPrintableControls(s)) return cleanICAOText(s);
    }

    // 3. Strict UTF-8 (standard ICAO 9303 national characters)
    NSString *utf8 = [[NSString alloc] initWithData:trimmedData encoding:NSUTF8StringEncoding];
    if (utf8.length && !hasNonPrintableControls(utf8)) {
        return cleanICAOText(utf8);
    }

    // 4. GB18030 / GBK (common on Chinese domestic documents & older chips)
    NSStringEncoding gbEnc = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    NSString *gb = [[NSString alloc] initWithData:trimmedData encoding:gbEnc];
    if (gb.length && !hasNonPrintableControls(gb)) {
        return cleanICAOText(gb);
    }

    // 5. BOM-less UTF-16BE fallback
    if ((d.length % 2) == 0 && d.length >= 2) {
        NSString *u16 = [[NSString alloc] initWithData:d encoding:NSUTF16BigEndianStringEncoding];
        if (u16.length && !hasNonPrintableControls(u16)) return cleanICAOText(u16);
    }

    // 6. Fallback hex representation instead of printing binary garbage
    return [NSString stringWithFormat:@"[HEX] %@", [NFCForgeClient hexStringFromData:d spaced:YES]];
}

static NSString * _Nullable decodePassportDate(NSData * _Nullable d) {
    if (!d.length) return nil;
    const uint8_t *b = (const uint8_t *)d.bytes;
    // Case A: 4-byte packed BCD YYYYMMDD (e.g. 0x20 0x22 0x05 0x18)
    if (d.length == 4) {
        BOOL allBCD = YES;
        for (size_t i = 0; i < 4; i++) {
            if (((b[i] >> 4) > 9) || ((b[i] & 0x0F) > 9)) { allBCD = NO; break; }
        }
        if (allBCD) {
            char bcd[16];
            nfc_bcd_to_str(b, 4, bcd, sizeof(bcd));
            if (strlen(bcd) == 8) {
                return [NSString stringWithFormat:@"%c%c%c%c-%c%c-%c%c",
                        bcd[0], bcd[1], bcd[2], bcd[3], bcd[4], bcd[5], bcd[6], bcd[7]];
            }
        }
    }
    // Case B: 8-byte ASCII YYYYMMDD
    if (d.length == 8) {
        BOOL allDig = YES;
        for (size_t i = 0; i < 8; i++) {
            if (b[i] < '0' || b[i] > '9') { allDig = NO; break; }
        }
        if (allDig) {
            return [NSString stringWithFormat:@"%c%c%c%c-%c%c-%c%c",
                    b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]];
        }
    }
    return decodePassportText(d);
}

+ (BOOL)readPassportEntry:(NFCForgeTagEntry *)entry
                docNumber:(NSString *)docNumber
                      dob:(NSString *)dobYYMMDD
                   expiry:(NSString *)expYYMMDD
               transceive:(NFCForgeRawTransceiveBlock)transceive
                 progress:(nullable void (^)(NSString *))progress
                    error:(NSError * _Nullable * _Nullable)error {
    uint8_t kEnc[16], kMac[16];
    if (!nfc_bac_derive_document_keys(docNumber.UTF8String, dobYYMMDD.UTF8String, expYYMMDD.UTF8String, kEnc, kMac)) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgePassport" code:-1
                                            userInfo:@{NSLocalizedDescriptionKey: @"MRZ 三要素格式无效（日期需为 6 位 YYMMDD）"}];
        return NO;
    }

    if (progress) progress(@"正在读取免密安全配置 EF.CardAccess…");
    NSData *cardAccess = readPlainEF(transceive, 0x011C, 512);
    char caBuf[256] = "无";
    if (cardAccess.length > 0) {
        nfc_icao_parse_card_access((const uint8_t *)cardAccess.bytes, cardAccess.length, caBuf, sizeof(caBuf));
    }

    if (progress) progress(@"正在选通 ICAO 9303 eMRTD 应用…");
    static const uint8_t kEmrtdAID[7] = { 0xA0, 0x00, 0x00, 0x02, 0x47, 0x10, 0x01 };
    uint16_t sw = 0;
    __block nfc_bac_session_t bacSess;
    __block nfc_aes_sm_session_t aesSess;
    memset(&bacSess, 0, sizeof(bacSess));
    memset(&aesSess, 0, sizeof(aesSess));
    BOOL usePACE = NO;
    NSString *authModeLabel = @"BAC (3DES Secure Messaging)";

    selectAID(transceive, kEmrtdAID, sizeof(kEmrtdAID), 0x0C, &sw);
    BOOL bacOK = NO;
    if (sw == 0x9000) {
        if (progress) progress(@"正在请求芯片随机数 (GET CHALLENGE)…");
        uint8_t getChal[5] = { 0x00, 0x84, 0x00, 0x00, 0x08 };
        NSData *rndIC = sendAPDU(transceive, getChal, 5, &sw);
        if (sw == 0x9000 && rndIC.length == 8) {
            if (progress) progress(@"正在执行 BAC 双向加密认证 (MUTUAL AUTHENTICATE)…");
            uint8_t rndIFD[8], kIFD[16], authApdu[46];
            arc4random_buf(rndIFD, sizeof(rndIFD));
            arc4random_buf(kIFD, sizeof(kIFD));
            nfc_bac_build_mutual_auth(kEnc, kMac, (const uint8_t *)rndIC.bytes, rndIFD, kIFD, authApdu);
            NSData *authRsp = sendAPDU(transceive, authApdu, sizeof(authApdu), &sw);
            if (sw == 0x9000 && authRsp.length == 40 &&
                nfc_bac_complete_mutual_auth(kEnc, kMac, (const uint8_t *)rndIC.bytes, rndIFD, kIFD,
                                             (const uint8_t *)authRsp.bytes, &bacSess)) {
                bacOK = YES;
            }
        }
    }

    // Automatic PACE-ECDH-GM-AES fallback for newer PACE-only ePassports / EU ID cards
    if (!bacOK && cardAccess.length > 0) {
        nfc_pace_info_t paceInfo;
        if (nfc_icao_parse_pace_info((const uint8_t *)cardAccess.bytes, cardAccess.length, &paceInfo)) {
            if (performPACEHandshake(&paceInfo, docNumber, dobYYMMDD, expYYMMDD, transceive, progress, &aesSess)) {
                usePACE = YES;
                authModeLabel = [NSString stringWithUTF8String:paceInfo.name] ?: @"PACE-ECDH-GM (AES-SM)";
                // Select eMRTD AID inside AES Secure Messaging channel
                uint8_t wBuf[128], pBuf[64];
                int wLen = nfc_aes_sm_wrap_apdu(&aesSess, 0x00, 0xA4, 0x04, 0x0C, kEmrtdAID, sizeof(kEmrtdAID), false, 0, wBuf, sizeof(wBuf));
                if (wLen > 0) {
                    uint16_t osw = 0, isw = 0;
                    NSData *sr = sendAPDU(transceive, wBuf, (size_t)wLen, &osw);
                    if (sr.length) nfc_aes_sm_unwrap_response(&aesSess, (const uint8_t *)sr.bytes, sr.length, pBuf, sizeof(pBuf), &isw);
                }
            }
        }
    }

    if (!bacOK && !usePACE) {
        NSString *hint = (sw == 0x6300) ? @"BAC/PACE 认证被拒 (SW=6300)：请核对证件号、出生日期与有效期是否完全正确"
                                        : [NSString stringWithFormat:@"电子证件认证失败 (SW=%04X)", sw];
        if (error) *error = [NSError errorWithDomain:@"NFCForgePassport" code:-4 userInfo:@{NSLocalizedDescriptionKey: hint}];
        return NO;
    }

    NFCForgeSMSendBlock smSender = ^NSData * _Nullable (uint8_t cla, uint8_t ins, uint8_t p1, uint8_t p2,
                                                        const uint8_t *data, size_t dataLen,
                                                        BOOL hasLe, uint8_t le, uint16_t *innerSWOut) {
        if (!usePACE) {
            return smSendAPDU(&bacSess, transceive, cla, ins, p1, p2, data, dataLen, hasLe, le, innerSWOut);
        }
        uint8_t wrapped[320], plain[512];
        int wLen = nfc_aes_sm_wrap_apdu(&aesSess, cla, ins, p1, p2, data, dataLen, hasLe ? true : false, le, wrapped, sizeof(wrapped));
        if (wLen <= 0) return nil;
        uint16_t outerSW = 0, innerSW = 0;
        NSData *smResp = sendAPDU(transceive, wrapped, (size_t)wLen, &outerSW);
        if (!smResp.length) return nil;
        int pLen = nfc_aes_sm_unwrap_response(&aesSess, (const uint8_t *)smResp.bytes, smResp.length, plain, sizeof(plain), &innerSW);
        if (pLen < 0) return nil;
        if (innerSWOut) *innerSWOut = innerSW;
        return [NSData dataWithBytes:plain length:(size_t)pLen];
    };

    if (progress) progress([NSString stringWithFormat:@"%@ 加密通道已建立！正在读取 EF.COM 与 DG1…", usePACE ? @"PACE" : @"BAC"]);
    NSData *efCom = readProtectedEFWithSender(smSender, 0x011E, 256, nil);
    char comBuf[256] = "未知";
    if (efCom.length > 0) nfc_icao_parse_com((const uint8_t *)efCom.bytes, efCom.length, comBuf, sizeof(comBuf));

    NSData *dg1Data = readProtectedEFWithSender(smSender, 0x0101, 512, nil);
    nfc_icao_dg1_t dg1;
    memset(&dg1, 0, sizeof(dg1));
    BOOL hasDG1 = dg1Data.length > 0 && nfc_icao_parse_dg1((const uint8_t *)dg1Data.bytes, dg1Data.length, &dg1);

    if (progress) progress(@"正在读取 DG2 芯片高清证件人像照片（请保持贴稳）…");
    NSData *dg2Data = readProtectedEFWithSender(smSender, 0x0102, 65536, ^(size_t got, size_t total) {
        if (progress && total > 0 && (got == total || (got % 2048) < 230)) {
            progress([NSString stringWithFormat:@"正在读取 DG2 人像：%zu / %zu 字节 (%zu%%)…", got, total, (got * 100) / total]);
        }
    });
    NSString *imgFmt = @"无";
    if (dg2Data.length > 0) {
        const uint8_t *imgPtr = NULL;
        size_t imgLen = 0;
        char fmtBuf[16] = {0};
        if (nfc_icao_extract_dg2_image((const uint8_t *)dg2Data.bytes, dg2Data.length, &imgPtr, &imgLen, fmtBuf, sizeof(fmtBuf))) {
            entry.portraitData = [NSData dataWithBytes:imgPtr length:imgLen];
            imgFmt = [NSString stringWithFormat:@"%@ (%zu 字节)", [NSString stringWithUTF8String:fmtBuf] ?: @"IMG", imgLen];
        }
    }

    // Optional DG11 (Additional personal details: local full name 5F0E / 5F0F, birthplace 5F11, full DOB 5F2B)
    if (progress) progress(@"正在读取 DG11 / DG12 / DG15 与安全签名 EF.SOD 并校验哈希…");
    NSData *dg11Data = readProtectedEFWithSender(smSender, 0x010B, 2048, nil);
    NSString *localName = nil, *birthPlace = nil, *fullDOB11 = nil;
    if (dg11Data.length > 0) {
        NSMutableDictionary<NSNumber *, NSData *> *t11 = [NSMutableDictionary dictionary];
        collectTLVTags((const uint8_t *)dg11Data.bytes, dg11Data.length, t11, 0);
        if (t11[@(0x5F0E)]) localName = decodePassportText(t11[@(0x5F0E)]);
        if (!localName.length && t11[@(0x5F0F)]) localName = decodePassportText(t11[@(0x5F0F)]);
        if (t11[@(0x5F11)]) birthPlace = decodePassportText(t11[@(0x5F11)]);
        if (t11[@(0x5F2B)]) fullDOB11 = decodePassportDate(t11[@(0x5F2B)]);
    }

    // Optional DG12 (Document details: issuing authority 5F19, issue date 5F26)
    NSData *dg12Data = readProtectedEFWithSender(smSender, 0x010C, 2048, nil);
    NSString *issuerAuth = nil, *issueDate = nil;
    if (dg12Data.length > 0) {
        NSMutableDictionary<NSNumber *, NSData *> *t12 = [NSMutableDictionary dictionary];
        collectTLVTags((const uint8_t *)dg12Data.bytes, dg12Data.length, t12, 0);
        if (t12[@(0x5F19)]) issuerAuth = decodePassportText(t12[@(0x5F19)]);
        if (t12[@(0x5F26)]) issueDate = decodePassportDate(t12[@(0x5F26)]);
    }

    // Optional DG15 (Active Authentication Public Key)
    NSData *dg15Data = readProtectedEFWithSender(smSender, 0x010F, 2048, nil);
    char dg15Desc[128] = {0};
    if (dg15Data.length > 0) nfc_icao_describe_dg15((const uint8_t *)dg15Data.bytes, dg15Data.length, dg15Desc, sizeof(dg15Desc));
    NSString *dg15Str = dg15Desc[0] ? [NSString stringWithUTF8String:dg15Desc] : nil;

    // Optional EF.SOD (011D) + Local Hash Integrity Verification
    NSData *sodData = readProtectedEFWithSender(smSender, 0x011D, 8192, nil);
    NSString *sodVerifyStr = sodData.length ? [NSString stringWithFormat:@"已读取 (%lu 字节 CMS/PKCS#7)", (unsigned long)sodData.length] : @"未读取";
    if (sodData.length > 0) {
        nfc_dg_blob_t blobs[5];
        size_t bc = 0;
        if (dg1Data.length)  blobs[bc++] = (nfc_dg_blob_t){ 1,  (const uint8_t *)dg1Data.bytes,  dg1Data.length };
        if (dg2Data.length)  blobs[bc++] = (nfc_dg_blob_t){ 2,  (const uint8_t *)dg2Data.bytes,  dg2Data.length };
        if (dg11Data.length) blobs[bc++] = (nfc_dg_blob_t){ 11, (const uint8_t *)dg11Data.bytes, dg11Data.length };
        if (dg12Data.length) blobs[bc++] = (nfc_dg_blob_t){ 12, (const uint8_t *)dg12Data.bytes, dg12Data.length };
        if (dg15Data.length) blobs[bc++] = (nfc_dg_blob_t){ 15, (const uint8_t *)dg15Data.bytes, dg15Data.length };
        nfc_sod_verify_result_t vr;
        if (nfc_icao_verify_sod((const uint8_t *)sodData.bytes, sodData.length, blobs, bc, &vr) && vr.checked > 0) {
            NSString *alg = [NSString stringWithUTF8String:vr.hashAlg] ?: @"HASH";
            NSString *det = [NSString stringWithUTF8String:vr.detail] ?: @"";
            sodVerifyStr = [NSString stringWithFormat:@"%@ %d/%d 哈希一致 (%@): %@ (%lu B)",
                            (vr.matched == vr.checked) ? @"✅" : @"⚠️",
                            vr.matched, vr.checked, alg, det, (unsigned long)sodData.length];
        }
    }

    // Populate entry (always convert UTF-8 C buffers via stringWithUTF8String:, never %s!)
    NSString *docTypeStr = (hasDG1 && dg1.docType[0]) ? ([NSString stringWithUTF8String:dg1.docType] ?: @"P") : @"P";
    NSString *surnameStr = hasDG1 ? ([NSString stringWithUTF8String:dg1.surname] ?: @"") : @"";
    NSString *givenStr   = hasDG1 ? ([NSString stringWithUTF8String:dg1.givenNames] ?: @"") : @"";
    NSString *fullName   = hasDG1 ? [[NSString stringWithFormat:@"%@ %@", surnameStr, givenStr]
                                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] : @"电子护照";
    NSString *stateStr   = hasDG1 ? ([NSString stringWithUTF8String:dg1.issuingState] ?: @"-") : @"-";
    NSString *natStr     = hasDG1 ? ([NSString stringWithUTF8String:dg1.nationality] ?: @"-") : @"-";
    NSString *docStr     = hasDG1 ? ([NSString stringWithUTF8String:dg1.docNumber] ?: docNumber) : docNumber;
    NSString *dobStr     = fullDOB11.length ? fullDOB11 : (hasDG1 ? ([NSString stringWithUTF8String:dg1.birthDate] ?: dobYYMMDD) : dobYYMMDD);
    NSString *expStr     = hasDG1 ? ([NSString stringWithUTF8String:dg1.expiryDate] ?: expYYMMDD) : expYYMMDD;
    NSString *sexStr     = (hasDG1 && dg1.sex[0] == 'M') ? @"男 (M)" : ((hasDG1 && dg1.sex[0] == 'F') ? @"女 (F)" : @"-");
    NSString *comStr     = [NSString stringWithUTF8String:comBuf] ?: @"未知";
    NSString *caStr      = [NSString stringWithUTF8String:caBuf] ?: @"无";

    entry.cardCategory = @"passport";
    entry.name = [NSString stringWithFormat:@"%@ 护照 · %@", stateStr, localName.length ? localName : fullName];
    entry.parsedHeadline = [NSString stringWithFormat:@"%@ · %@ · 有效期至 %@",
                            localName.length ? localName : fullName, docStr, expStr];

    NSMutableString *sum = [NSMutableString string];
    [sum appendFormat:@"证件类型：%@  |  签发国：%@\n", docTypeStr, stateStr];
    [sum appendFormat:@"姓名 (MRZ)：%@\n", fullName];
    if (localName.length) [sum appendFormat:@"本国语言姓名 (DG11)：%@\n", localName];
    [sum appendFormat:@"证件号码：%@\n", docStr];
    [sum appendFormat:@"国籍：%@  |  性别：%@\n", natStr, sexStr];
    [sum appendFormat:@"出生日期：%@  |  有效期至：%@\n", dobStr, expStr];
    if (birthPlace.length) [sum appendFormat:@"出生地 (DG11)：%@\n", birthPlace];
    if (issuerAuth.length) [sum appendFormat:@"签发机关 (DG12)：%@\n", issuerAuth];
    if (issueDate.length)  [sum appendFormat:@"签发日期 (DG12)：%@\n", issueDate];
    [sum appendFormat:@"\n安全通道：%@\n", authModeLabel];
    [sum appendFormat:@"芯片人像照片 (DG2)：%@\n", imgFmt];
    [sum appendFormat:@"数据组清单 (EF.COM)：%@\n", comStr];
    [sum appendFormat:@"安全协议 (EF.CardAccess)：%@\n", caStr];
    if (dg15Str.length) [sum appendFormat:@"芯片公钥 (DG15)：%@\n", dg15Str];
    [sum appendFormat:@"完整性验真 (EF.SOD)：%@\n", sodVerifyStr];
    entry.parsedSummary = sum;

    entry.parsedFields = @{
        @"isPassport": @YES,
        @"unlocked": @YES,
        @"authMode": authModeLabel,
        @"issuingState": stateStr,
        @"fullName": fullName,
        @"localName": localName ?: @"",
        @"docNumber": docStr,
        @"nationality": natStr,
        @"sex": sexStr,
        @"birthDate": dobStr,
        @"expiryDate": expStr,
        @"birthPlace": birthPlace ?: @"",
        @"issuerAuth": issuerAuth ?: @"",
        @"issueDate": issueDate ?: @"",
        @"portraitFormat": imgFmt,
        @"comList": comStr,
        @"cardAccess": caStr,
        @"dg15": dg15Str ?: @"",
        @"sodVerify": sodVerifyStr,
        @"sodBytes": @(sodData.length)
    };
    return YES;
}

#pragma mark - AID Enumerator (35+ Real-World ISO 7816-4 AIDs)

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)enumerateAIDsWithTransceive:(NFCForgeRawTransceiveBlock)transceive
                                                                        progress:(nullable void (^)(NSString *))progress {
    if (!transceive) return @[];
    NSArray<NSArray<NSString *> *> *catalog = @[
        @[@"EMV PPSE (非接支付目录)",          @"325041592E5359532E4444463031"],
        @[@"PBOC PSE (接触/传统支付目录)",     @"315041592E5359532E4444463031"],
        @[@"银联借记卡 (UnionPay Debit)",      @"A000000333010101"],
        @[@"银联贷记卡 (UnionPay Credit)",     @"A000000333010102"],
        @[@"银联准贷记卡 (Quasi-Credit)",      @"A000000333010103"],
        @[@"银联电子现金 (PBOC E-Cash)",       @"A000000333010106"],
        @[@"Visa 借/贷记 (Visa Classic)",      @"A0000000031010"],
        @[@"Visa Electron",                    @"A0000000032010"],
        @[@"Mastercard",                       @"A0000000041010"],
        @[@"Maestro",                          @"A0000000043060"],
        @[@"American Express",                 @"A00000002501"],
        @[@"JCB",                              @"A0000000651010"],
        @[@"中国交通联合 (T-Union)",           @"A000000632010105"],
        @[@"住建部城建通 (MoHURD Transit)",    @"A00000000386980701"],
        @[@"北京一卡通 (BMAC)",                @"9156000014010001"],
        @[@"上海公共交通卡 (SPTC)",            @"A00000000386980702"],
        @[@"深圳通 (Shenzhen Tong)",           @"535A542E57414C4C45542E454E56"],
        @[@"岭南通 / 羊城通",                  @"5943542E55534552"],
        @[@"武汉通",                           @"4150312E5748435443"],
        @[@"ICAO 9303 电子护照 (eMRTD)",       @"A0000002471001"],
        @[@"NFC Forum Type 4 NDEF",            @"D2760000850101"],
        @[@"MIFARE DESFire NDEF",              @"D2760000850100"],
        @[@"FIDO2 / CTAP2 安全密钥",           @"A0000006472F0001"],
        @[@"FIDO U2F",                         @"A0000005272001"],
        @[@"YubiKey OATH",                     @"A0000005272101"],
        @[@"YubiKey Management",               @"A000000527471117"],
        @[@"OpenPGP Smart Card",               @"D27600012401"],
        @[@"NIST PIV 身份卡",                  @"A000000308000010000100"],
        @[@"GlobalPlatform ISD (v2.1+)",       @"A0000001510000"],
        @[@"GlobalPlatform ISD (Visa OP)",     @"A000000003000000"],
        @[@"GlobalPlatform CASD",              @"A000000151535041"],
        @[@"Apple Pay VAS",                    @"4F53452E5641532E3031"],
        @[@"CCC Digital Car Key",              @"A000000809434343444B417631"],
        @[@"ISO 18013-5 mDL 移动驾照",         @"A0000002480400"],
        @[@"中国社保卡 (PBOC SSSE)",           @"7378312E73682EC9E7BBE1B1A3D5CF"]
    ];

    NSMutableArray<NSDictionary<NSString *, NSString *> *> *hits = [NSMutableArray array];
    for (NSUInteger i = 0; i < catalog.count; i++) {
        NSString *name = catalog[i][0];
        NSString *aidHex = catalog[i][1];
        NSData *aid = [NFCForgeClient dataFromHexString:aidHex];
        if (!aid.length) continue;
        uint16_t sw = 0;
        NSData *fci = selectAID(transceive, (const uint8_t *)aid.bytes, aid.length, 0x00, &sw);
        if (sw == 0x9000 || sw == 0x6283 || sw == 0x6982 || (sw & 0xFF00) == 0x6100) {
            NSString *lbl = @"";
            if (fci.length > 2) {
                NSMutableDictionary<NSNumber *, NSData *> *t = [NSMutableDictionary dictionary];
                collectTLVTags((const uint8_t *)fci.bytes, fci.length, t, 0);
                NSData *ld = t[@(0x50)] ?: t[@(0x9F12)];
                if (ld.length) lbl = decodePassportText(ld) ?: @"";
            }
            NSDictionary *row = @{
                @"name": name,
                @"aid": aidHex,
                @"sw": [NSString stringWithFormat:@"%04X", sw],
                @"label": lbl,
                @"fciHex": fci.length ? [NFCForgeClient hexStringFromData:fci spaced:NO] : @""
            };
            [hits addObject:row];
            if (progress) progress([NSString stringWithFormat:@"命中 [%04X] %@ (%@)%@", sw, name, aidHex, lbl.length ? [NSString stringWithFormat:@" · %@", lbl] : @""]);
        }
    }
    return hits;
}

@end
