#import "NFCForgeInterop.h"
#import "NFCForgeClient.h"

@implementation NFCForgeInterop

static NSString *spacedHex(NSString *hex) {
    NSData *d = [NFCForgeClient dataFromHexString:hex ?: @""];
    return d.length ? [NFCForgeClient hexStringFromData:d spaced:YES] : @"";
}

+ (NSString *)exportFlipperNFCString:(NFCForgeTagEntry *)entry {
    NSMutableString *out = [NSMutableString string];
    [out appendString:@"Filetype: Flipper NFC device\n"];
    [out appendString:@"Version: 4\n"];

    BOOL isMifare = NO, isNTAG = NO, is15693 = (entry.technology == 8 || entry.technology == 16);
    int maxMifareBlk = -1, maxPage = -1, maxIsoBlk = -1;
    for (NSString *k in entry.memoryBlocks) {
        if ([k hasPrefix:@"s"] && [k containsString:@"_b"]) {
            isMifare = YES;
            NSRange r = [k rangeOfString:@"_b"];
            int b = [[k substringFromIndex:r.location + 2] intValue];
            if (b > maxMifareBlk) maxMifareBlk = b;
        } else if ([k hasPrefix:@"page"]) {
            isNTAG = YES;
            int p = [[k substringFromIndex:4] intValue];
            if (p > maxPage) maxPage = p;
        } else if ([k hasPrefix:@"block"]) {
            is15693 = YES;
            int b = [[k substringFromIndex:5] intValue];
            if (b > maxIsoBlk) maxIsoBlk = b;
        }
    }
    if (!isMifare && entry.tagType == 2) isMifare = YES;
    if (!isNTAG && (entry.tagType == 1 || entry.tagType == 14)) isNTAG = YES;

    if (isMifare) {
        [out appendString:@"Device type: Mifare Classic\n"];
    } else if (isNTAG) {
        [out appendString:@"Device type: NTAG/Ultralight\n"];
    } else if (is15693) {
        [out appendString:@"Device type: ISO15693-3\n"];
    } else {
        [out appendString:@"Device type: ISO14443-3A\n"];
    }

    NSString *uid = entry.uidHex.length ? entry.uidHex : (entry.idmHex.length ? entry.idmHex : (entry.pupiHex ?: @"00000000"));
    [out appendFormat:@"UID: %@\n", spacedHex(uid)];
    if (!is15693) {
        [out appendFormat:@"ATQA: %@\n", spacedHex(entry.atqaHex.length ? entry.atqaHex : @"0400")];
        [out appendFormat:@"SAK: %@\n", spacedHex(entry.sakHex.length ? entry.sakHex : (isMifare ? @"08" : @"00"))];
    }

    if (isMifare) {
        BOOL is4K = (maxMifareBlk >= 64 || [entry.sakHex isEqualToString:@"18"]);
        int totalBlocks = is4K ? 256 : 64;
        [out appendFormat:@"Mifare Classic type: %@\n", is4K ? @"4K" : @"1K"];
        [out appendString:@"Data format version: 2\n"];
        // Build block index map
        NSMutableDictionary<NSNumber *, NSString *> *byBlk = [NSMutableDictionary dictionary];
        for (NSString *k in entry.memoryBlocks) {
            NSRange r = [k rangeOfString:@"_b"];
            if (r.location != NSNotFound) {
                int b = [[k substringFromIndex:r.location + 2] intValue];
                byBlk[@(b)] = entry.memoryBlocks[k];
            }
        }
        for (int b = 0; b < totalBlocks; b++) {
            NSString *hx = byBlk[@(b)];
            if (hx.length == 32) {
                [out appendFormat:@"Block %d: %@\n", b, spacedHex(hx)];
            } else {
                [out appendFormat:@"Block %d: ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ??\n", b];
            }
        }
    } else if (isNTAG) {
        int totalPages = (maxPage >= 0) ? (maxPage + 1) : 45;
        NSString *ntType = (totalPages >= 231) ? @"NTAG216" : ((totalPages >= 135) ? @"NTAG215" : @"NTAG213");
        [out appendFormat:@"NTAG/Ultralight type: %@\n", ntType];
        [out appendString:@"Data format version: 2\n"];
        [out appendFormat:@"Pages total: %d\n", totalPages];
        int readCnt = 0;
        for (int p = 0; p < totalPages; p++) {
            if (entry.memoryBlocks[[NSString stringWithFormat:@"page%02d", p]]) readCnt++;
        }
        [out appendFormat:@"Pages read: %d\n", readCnt];
        for (int p = 0; p < totalPages; p++) {
            NSString *hx = entry.memoryBlocks[[NSString stringWithFormat:@"page%02d", p]];
            [out appendFormat:@"Page %d: %@\n", p, (hx.length == 8) ? spacedHex(hx) : @"00 00 00 00"];
        }
    } else if (is15693 && maxIsoBlk >= 0) {
        [out appendFormat:@"Block Count: %d\n", maxIsoBlk + 1];
        [out appendString:@"Block Size: 4\n"];
        for (int b = 0; b <= maxIsoBlk; b++) {
            NSString *hx = entry.memoryBlocks[[NSString stringWithFormat:@"block%02d", b]];
            [out appendFormat:@"Block %d: %@\n", b, (hx.length >= 8) ? spacedHex(hx) : @"00 00 00 00"];
        }
    }
    return out;
}

+ (nullable NFCForgeTagEntry *)importFlipperNFCString:(NSString *)text
                                          defaultName:(nullable NSString *)name
                                                error:(NSError * _Nullable * _Nullable)error {
    if (!text.length) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"空文件"}];
        return nil;
    }
    NFCForgeTagEntry *e = [[NFCForgeTagEntry alloc] init];
    e.antenna = @"primary";
    NSString *devType = @"";
    NSMutableDictionary<NSString *, NSString *> *blocks = [NSMutableDictionary dictionary];

    for (NSString *rawLine in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!line.length || [line hasPrefix:@"#"]) continue;
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        NSString *key = [[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *val = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

        if ([key isEqualToString:@"Device type"]) {
            devType = val;
        } else if ([key isEqualToString:@"UID"]) {
            NSData *d = [NFCForgeClient dataFromHexString:val];
            if (d.length) e.uidHex = [NFCForgeClient hexStringFromData:d spaced:NO];
        } else if ([key isEqualToString:@"ATQA"]) {
            NSData *d = [NFCForgeClient dataFromHexString:val];
            if (d.length) e.atqaHex = [NFCForgeClient hexStringFromData:d spaced:NO];
        } else if ([key isEqualToString:@"SAK"]) {
            NSData *d = [NFCForgeClient dataFromHexString:val];
            if (d.length) e.sakHex = [NFCForgeClient hexStringFromData:d spaced:NO];
        } else if ([key hasPrefix:@"Block "]) {
            if ([val containsString:@"?"]) continue;
            int blk = [[key substringFromIndex:6] intValue];
            NSData *d = [NFCForgeClient dataFromHexString:val];
            if (d.length == 16) {
                int sec = (blk < 128) ? (blk / 4) : (32 + (blk - 128) / 16);
                blocks[[NSString stringWithFormat:@"s%02d_b%03d", sec, blk]] = [NFCForgeClient hexStringFromData:d spaced:NO];
            } else if (d.length == 4) {
                blocks[[NSString stringWithFormat:@"block%02d", blk]] = [NFCForgeClient hexStringFromData:d spaced:NO];
            }
        } else if ([key hasPrefix:@"Page "]) {
            if ([val containsString:@"?"]) continue;
            int pg = [[key substringFromIndex:5] intValue];
            NSData *d = [NFCForgeClient dataFromHexString:val];
            if (d.length == 4) {
                blocks[[NSString stringWithFormat:@"page%02d", pg]] = [NFCForgeClient hexStringFromData:d spaced:NO];
            }
        }
    }

    if (!e.uidHex.length && blocks.count == 0) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"未识别到有效的 Flipper .nfc 数据"}];
        return nil;
    }

    if ([devType rangeOfString:@"Mifare" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        e.technology = 1; e.tagType = 2; e.techName = @"ISO14443-A / MIFARE Classic";
    } else if ([devType rangeOfString:@"NTAG" options:NSCaseInsensitiveSearch].location != NSNotFound ||
               [devType rangeOfString:@"Ultralight" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        e.technology = 1; e.tagType = 1; e.techName = @"ISO14443-A / Ultralight-NTAG";
        e.cardCategory = @"ntag";
    } else if ([devType rangeOfString:@"15693" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        e.technology = 16; e.tagType = 8; e.techName = @"ISO15693";
    } else {
        e.technology = 1; e.tagType = 3; e.techName = devType.length ? devType : @"ISO14443-A";
    }
    if (blocks.count > 0) e.memoryBlocks = blocks;
    e.name = name.length ? name : [NSString stringWithFormat:@"Flipper 导入 [%@]", e.uidHex.length ? [e.uidHex substringToIndex:MIN(e.uidHex.length, 8)] : @"NFC"];
    e.parsedHeadline = [NSString stringWithFormat:@"Flipper .nfc 导入 · %lu 块/页", (unsigned long)blocks.count];
    return e;
}

+ (nullable NSData *)exportRawDumpData:(NFCForgeTagEntry *)entry
                                 error:(NSError * _Nullable * _Nullable)error {
    if (!entry.memoryBlocks.count) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"该卡片没有可导出的扇区或页面转储数据"}];
        return nil;
    }
    // Check MIFARE Classic blocks first
    NSMutableDictionary<NSNumber *, NSData *> *mfBlocks = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSData *> *ntPages = [NSMutableDictionary dictionary];
    int maxMf = -1, maxPg = -1;
    for (NSString *k in entry.memoryBlocks) {
        NSData *d = [NFCForgeClient dataFromHexString:entry.memoryBlocks[k]];
        NSRange r = [k rangeOfString:@"_b"];
        if (r.location != NSNotFound && d.length == 16) {
            int b = [[k substringFromIndex:r.location + 2] intValue];
            mfBlocks[@(b)] = d;
            if (b > maxMf) maxMf = b;
        } else if ([k hasPrefix:@"page"] && d.length == 4) {
            int p = [[k substringFromIndex:4] intValue];
            ntPages[@(p)] = d;
            if (p > maxPg) maxPg = p;
        }
    }
    if (maxMf >= 0) {
        int total = (maxMf >= 64) ? 256 : 64;
        NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)(total * 16)];
        for (int b = 0; b < total; b++) {
            NSData *d = mfBlocks[@(b)];
            if (d) [out replaceBytesInRange:NSMakeRange((NSUInteger)(b * 16), 16) withBytes:d.bytes];
        }
        return out;
    }
    if (maxPg >= 0) {
        int total = maxPg + 1;
        NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)(total * 4)];
        for (int p = 0; p < total; p++) {
            NSData *d = ntPages[@(p)];
            if (d) [out replaceBytesInRange:NSMakeRange((NSUInteger)(p * 4), 4) withBytes:d.bytes];
        }
        return out;
    }
    if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"未找到标准 16B MIFARE 块或 4B NTAG 页数据"}];
    return nil;
}

+ (nullable NFCForgeTagEntry *)importRawDumpData:(NSData *)data
                                     defaultName:(nullable NSString *)name
                                           error:(NSError * _Nullable * _Nullable)error {
    if (!data.length) {
        if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-5 userInfo:@{NSLocalizedDescriptionKey: @"空二进制文件"}];
        return nil;
    }
    const uint8_t *b = (const uint8_t *)data.bytes;
    NFCForgeTagEntry *e = [[NFCForgeTagEntry alloc] init];
    e.antenna = @"primary";
    NSMutableDictionary<NSString *, NSString *> *blocks = [NSMutableDictionary dictionary];

    // MIFARE Classic 1K (1024B) or 4K (4096B) .mfd
    if (data.length == 1024 || data.length == 4096) {
        int total = (int)(data.length / 16);
        e.technology = 1;
        e.tagType = 2;
        e.techName = (data.length == 4096) ? @"ISO14443-A / MIFARE Classic 4K" : @"ISO14443-A / MIFARE Classic 1K";
        e.uidHex  = [NFCForgeClient hexStringFromData:[NSData dataWithBytes:b length:4] spaced:NO];
        e.sakHex  = [NSString stringWithFormat:@"%02X", b[5]];
        e.atqaHex = [NSString stringWithFormat:@"%02X%02X", b[6], b[7]];
        for (int blk = 0; blk < total; blk++) {
            int sec = (blk < 128) ? (blk / 4) : (32 + (blk - 128) / 16);
            blocks[[NSString stringWithFormat:@"s%02d_b%03d", sec, blk]] =
                [NFCForgeClient hexStringFromData:[NSData dataWithBytes:b + blk * 16 length:16] spaced:NO];
        }
        e.memoryBlocks = blocks;
        e.name = name.length ? name : [NSString stringWithFormat:@"PM3 MFD [%@]", e.uidHex];
        e.parsedHeadline = [NSString stringWithFormat:@"Proxmark3 .mfd · %d 扇区块", total];
        return e;
    }

    // NTAG215 / Amiibo .bin (532B, 540B, 572B) or NTAG213/216 multiples of 4
    if ((data.length % 4) == 0 && data.length >= 64 && data.length <= 1024) {
        int pages = (int)(data.length / 4);
        if (pages > 135 && data.length == 572) pages = 135; // Trim Amiibo key/tag trailing metadata if 572B
        e.technology = 1;
        e.tagType = 1;
        e.cardCategory = @"ntag";
        BOOL isAmiibo = (data.length == 532 || data.length == 540 || data.length == 572);
        e.techName = isAmiibo ? @"ISO14443-A / NTAG215 (Amiibo)" : @"ISO14443-A / Ultralight-NTAG";
        // Extract 7-byte UID from page 0 [0..2] + page 1 [0..3]
        uint8_t uid7[7] = { b[0], b[1], b[2], b[4], b[5], b[6], b[7] };
        e.uidHex = [NFCForgeClient hexStringFromData:[NSData dataWithBytes:uid7 length:7] spaced:NO];
        e.atqaHex = @"4400";
        e.sakHex = @"00";
        for (int p = 0; p < pages; p++) {
            blocks[[NSString stringWithFormat:@"page%02d", p]] =
                [NFCForgeClient hexStringFromData:[NSData dataWithBytes:b + p * 4 length:4] spaced:NO];
        }
        e.memoryBlocks = blocks;
        e.name = name.length ? name : (isAmiibo ? [NSString stringWithFormat:@"Amiibo NTAG215 [%@]", [e.uidHex substringToIndex:8]]
                                                : [NSString stringWithFormat:@"NTAG 转储 (%d 页)", pages]);
        e.parsedHeadline = isAmiibo ? @"Amiibo NTAG215 转储 · 可直接写入 NTAG215 白卡"
                                    : [NSString stringWithFormat:@"NTAG 二进制转储 · %d 页", pages];
        return e;
    }

    if (error) *error = [NSError errorWithDomain:@"NFCForgeInterop" code:-6 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"不支持的转储文件大小 (%lu 字节，支持 1024/4096B .mfd 或 532/540/572B NTAG/Amiibo)", (unsigned long)data.length]}];
    return nil;
}

@end
