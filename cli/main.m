// nfcforge - Full-featured CLI engine for dual-antenna iOS NFC & NFCForgeNFCD extension
#import <Foundation/Foundation.h>
#import <signal.h>
#import "NFCForgeCore.h"
#import "NFCForgePassportCore.h"
#import "NFCForgeIPC.h"
#import "NFCForgeVault.h"
#import "NFCForgeInterop.h"
#import "NFCForgeClient.h"

static volatile sig_atomic_t gRunning = 1;

static void handleSigInt(int sig) {
    (void)sig;
    gRunning = 0;
}

static void printJSON(id obj) {
    if (!obj) { printf("null\n"); return; }
    id safe = [NFCForgeClient sanitizeForJSON:obj];
    if ([NSJSONSerialization isValidJSONObject:safe]) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:safe options:NSJSONWritingPrettyPrinted error:nil];
        if (d) {
            fwrite(d.bytes, 1, d.length, stdout);
            printf("\n");
            return;
        }
    }
    printf("%s\n", [[safe description] UTF8String]);
}

static NSDictionary *printableEntryDict(NFCForgeTagEntry *entry) {
    if (!entry) return @{};
    NSMutableDictionary *d = [[entry toDictionary] mutableCopy];
    if (entry.portraitData.length > 0) {
        [d removeObjectForKey:@"portraitBase64"];
        d[@"portraitBytes"] = @(entry.portraitData.length);
    }
    return d;
}

static void printUsage(void) {
    printf(
        "NFCForge CLI v1.1.0 (Dual-Antenna iOS 17.2.1 + NFCForgeNFCD + ICAO 9303)\n"
        "Usage: nfcforge <command> [options]\n\n"
        "Commands:\n"
        "  info [--no-magsafe]                   Dual-chip hardware telemetry & nfcd extension status\n"
        "  read [--magsafe] [--tech a|b|f|v|all] [--continuous] [--dump-mem] [--no-parse]\n"
        "       [--extended] [--frame-rf] [--ecp <hex>] [--save <name>]\n"
        "                                        Auto-probes ePassport/EMV/Transit/Suica/Octopus/NTAG\n"
        "  passport (--doc <NO> --dob <YYMMDD> --exp <YYMMDD> | --mrz <STR>)\n"
        "           [--magsafe] [--save-photo <path>] [--save <name>]\n"
        "                                        ICAO 9303 BAC ePassport/eMRTD reader (DG1/DG2 portrait/DG11/DG12/SOD)\n"
        "  cnid     [--magsafe] [--frame-rf] [--save <name>]\n"
        "                                        China 2nd-Gen Resident ID reader (ISO 14443-3B + 8B Chip DN 0036000008)\n"
        "  transceive <hex1> [hex2 ...]          Send unfiltered raw APDU/frames [--magsafe] [--frame-rf] [--extended]\n"
        "  mifare-dump [--keys <hex,...>] [--save <name>]\n"
        "                                        MIFARE Classic 1K/4K Auth + Sector Dump (via NFCForgeNFCD)\n"
        "  clone    (--from <name/id> | --uid <hex> [--sak <hex>] [--atqa <hex>])\n"
        "           [--mode auto|cuid|ntag|15693] [--no-uid] [--uid-only] [--write-trailers]\n"
        "           [--keys <hex,...>] [--magsafe]\n"
        "                                        Clone saved card/UID onto CUID(Gen2)/FUID, NTAG/UL, or ISO 15693 blank\n"
        "  aid-scan [--magsafe]                  Enumerate 35+ common ISO 7816-4 AIDs on tapped smartcard\n"
        "  ntag-pwd (--auth <8hex> | --set <8hex> [--pack <4hex>] [--auth0 <page>] | --clear) [--cur <8hex>] [--magsafe]\n"
        "  magsafe-probe                         Deep probe Apple MagSafe accessory via back Hammerfest coil\n"
        "  write-ndef --uri <url> | --text <str> [--lang en] | --wifi <ssid>:<pass> | --raw <hex>\n"
        "             [--format] [--lock]\n"
        "  emu-ndef   --uri <url> | --text <str> | --raw <hex> [--writable]\n"
        "  emu-hce    [--aid <hex>] [--rule <prefix=resp>]... [--ecp <hex>]\n"
        "  emu-listen --type a --uid <hex> | --type b --pupi <hex> [--appdata <hex>] |\n"
        "             --type f --idm <hex> [--syscode <hex>] [--pmm <hex>]\n"
        "             [--rule <prefix=resp>]...  (via NFCForgeNFCD phLibNfc_Mgt_SetCE_ConfigParams)\n"
        "  field-detect [--filtered]             Live external RF field & ECP 1.0/2.0 analyzer\n"
        "  cw         --on|--off [--sweep] [--magsafe] [--seconds <N>]\n"
        "  rf-gain    <hex> [--magsafe]          Set reader RF gain bytes (via NFCForgeNFCD)\n"
        "  selftest   [--magsafe]                Run NFDriverAntennaSelfTest (via NFCForgeNFCD)\n"
        "  datarate   <rate_int> [--magsafe]     Set Type A tag data rate (via NFCForgeNFCD)\n"
        "  radio      --on|--off                 Toggle NFC radio (via NFCForgeNFCD)\n"
        "  chipscope  --on|--off                 Toggle ChipScope debug notifications (via NFCForgeNFCD)\n"
        "  vault      list | show <name/id> | delete <id> | export <file> | import <file>\n"
        "             export-flipper <name/id> <out.nfc> | import-flipper <in.nfc> [name]\n"
        "             export-mfd <name/id> <out.mfd> | import-mfd <in.mfd> [name]\n"
    );
}

static uint32_t parseTechFlag(NSString *val) {
    NSString *low = val.lowercaseString;
    if ([low isEqualToString:@"a"]) return 1;
    if ([low isEqualToString:@"b"]) return 2;
    if ([low isEqualToString:@"f"]) return 4;
    if ([low isEqualToString:@"v"] || [low isEqualToString:@"15693"]) return 16;
    return 0x17;
}

static NSData *buildNdefFromArgs(NSArray<NSString *> *args) {
    uint8_t buf[4096];
    int len = -1;
    NSString *lang = @"en";
    for (NSUInteger i = 0; i + 1 < args.count; i++) {
        if ([args[i] isEqualToString:@"--lang"]) lang = args[i + 1];
    }
    for (NSUInteger i = 0; i + 1 < args.count; i++) {
        if ([args[i] isEqualToString:@"--uri"]) {
            len = nfc_ndef_encode_uri(args[i + 1].UTF8String, buf, sizeof(buf));
            break;
        } else if ([args[i] isEqualToString:@"--text"]) {
            len = nfc_ndef_encode_text(args[i + 1].UTF8String, lang.UTF8String, buf, sizeof(buf));
            break;
        } else if ([args[i] isEqualToString:@"--wifi"]) {
            NSArray *parts = [args[i + 1] componentsSeparatedByString:@":"];
            NSString *ssid = parts.count > 0 ? parts[0] : @"";
            NSString *pass = parts.count > 1 ? [[parts subarrayWithRange:NSMakeRange(1, parts.count - 1)] componentsJoinedByString:@":"] : @"";
            len = nfc_ndef_encode_wifi(ssid.UTF8String, pass.UTF8String, pass.length ? 0x0020 : 0x0001, pass.length ? 0x0008 : 0x0001, buf, sizeof(buf));
            break;
        } else if ([args[i] isEqualToString:@"--raw"]) {
            return [NFCForgeClient dataFromHexString:args[i + 1]];
        }
    }
    return (len > 0) ? [NSData dataWithBytes:buf length:(NSUInteger)len] : nil;
}

static void pumpRunLoopUntilDone(BOOL (^isDone)(void)) {
    while (gRunning && !isDone()) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        setvbuf(stderr, NULL, _IOLBF, 0);
        signal(SIGINT, handleSigInt);
        signal(SIGTERM, handleSigInt);

        if (argc < 2) {
            printUsage();
            return 1;
        }
        NSMutableArray<NSString *> *args = [NSMutableArray array];
        for (int i = 1; i < argc; i++) [args addObject:@(argv[i])];
        NSString *cmd = args[0];
        NSArray<NSString *> *rest = (args.count > 1) ? [args subarrayWithRange:NSMakeRange(1, args.count - 1)] : @[];
        NFCForgeClient *client = [NFCForgeClient sharedClient];

        if ([cmd isEqualToString:@"info"]) {
            BOOL incMs = ![rest containsObject:@"--no-magsafe"];
            printJSON([client collectHardwareTelemetry:incMs]);
            return 0;
        }

        if ([cmd isEqualToString:@"read"]) {
            NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
            NSString *saveName = nil;
            for (NSUInteger i = 0; i < rest.count; i++) {
                NSString *a = rest[i];
                if ([a isEqualToString:@"--magsafe"]) opts.antenna = NFCForgeAntennaMagSafe;
                else if ([a isEqualToString:@"--continuous"]) opts.continuous = YES;
                else if ([a isEqualToString:@"--dump-mem"]) opts.dumpMemory = YES;
                else if ([a isEqualToString:@"--no-parse"]) opts.autoParseSmartCard = NO;
                else if ([a isEqualToString:@"--extended"]) opts.enableExtendedPolling = YES;
                else if ([a isEqualToString:@"--frame-rf"]) { opts.enableFrameRF = YES; opts.enableExtendedPolling = YES; }
                else if ([a isEqualToString:@"--skip-mifare"]) opts.skipMifareClassify = YES;
                else if ([a isEqualToString:@"--tech"] && i + 1 < rest.count) opts.technologyMask = parseTechFlag(rest[++i]);
                else if ([a isEqualToString:@"--ecp"] && i + 1 < rest.count) opts.customECP = [NFCForgeClient dataFromHexString:rest[++i]];
                else if ([a isEqualToString:@"--save"] && i + 1 < rest.count) saveName = rest[++i];
            }
            fprintf(stderr, "[NFCForge] Polling (%s, tech=0x%X, ext=%d, frameRF=%d, smartParse=%d)... Press Ctrl+C to stop.\n",
                    opts.antenna == NFCForgeAntennaMagSafe ? "MagSafe" : "Primary",
                    opts.technologyMask, opts.enableExtendedPolling, opts.enableFrameRF, opts.autoParseSmartCard);
            __block BOOL done = NO;
            [client startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
                (void)rawTag; (void)session;
                if (saveName.length > 0) {
                    entry.name = saveName;
                    [[NFCForgeVault sharedVault] saveEntry:entry error:nil];
                }
                if (entry.parsedSummary.length > 0) {
                    fprintf(stderr, "\n--- 智能卡解析 ---\n%s\n------------------\n", entry.parsedSummary.UTF8String);
                }
                printJSON(printableEntryDict(entry));
                fflush(stdout);
                if (!opts.continuous) done = YES;
            } onError:^(NSError *error) {
                fprintf(stderr, "ERROR: %s\n", error.localizedDescription.UTF8String);
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return 0;
        }

        if ([cmd isEqualToString:@"passport"]) {
            NSString *doc = nil, *dob = nil, *exp = nil, *mrz = nil;
            NSString *savePhotoPath = nil, *saveName = nil;
            NFCForgeAntenna ant = NFCForgeAntennaPrimary;
            for (NSUInteger i = 0; i < rest.count; i++) {
                NSString *a = rest[i];
                if ([a isEqualToString:@"--magsafe"]) ant = NFCForgeAntennaMagSafe;
                else if ([a isEqualToString:@"--doc"] && i + 1 < rest.count) doc = rest[++i];
                else if ([a isEqualToString:@"--dob"] && i + 1 < rest.count) dob = rest[++i];
                else if ([a isEqualToString:@"--exp"] && i + 1 < rest.count) exp = rest[++i];
                else if ([a isEqualToString:@"--mrz"] && i + 1 < rest.count) mrz = rest[++i];
                else if ([a isEqualToString:@"--save-photo"] && i + 1 < rest.count) savePhotoPath = rest[++i];
                else if ([a isEqualToString:@"--save"] && i + 1 < rest.count) saveName = rest[++i];
            }
            if (mrz.length > 0) {
                char dBuf[32] = {0}, bBuf[16] = {0}, eBuf[16] = {0};
                if (!nfc_icao_parse_mrz_input(mrz.UTF8String, dBuf, sizeof(dBuf), bBuf, sizeof(bBuf), eBuf, sizeof(eBuf))) {
                    fprintf(stderr, "ERROR: Failed to parse MRZ string. Provide TD3/TD1 MRZ lines or --doc/--dob/--exp.\n");
                    return 1;
                }
                doc = @(dBuf);
                dob = @(bBuf);
                exp = @(eBuf);
            }
            if (!doc.length || dob.length != 6 || exp.length != 6) {
                fprintf(stderr, "Usage: nfcforge passport --doc <NO> --dob <YYMMDD> --exp <YYMMDD> [--magsafe] [--save-photo <path>] [--save <name>]\n");
                fprintf(stderr, "   or: nfcforge passport --mrz \"<MRZ line(s)>\" [--magsafe] [--save-photo <path>] [--save <name>]\n");
                return 1;
            }
            fprintf(stderr, "[NFCForge] ePassport BAC reader (%s, doc=%s, dob=%s, exp=%s)... Hold passport steady on antenna.\n",
                    ant == NFCForgeAntennaMagSafe ? "MagSafe" : "Primary",
                    doc.UTF8String, dob.UTF8String, exp.UTF8String);
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client readPassportWithDocNumber:doc dob:dob expiry:exp antenna:ant progress:^(NSString *step) {
                fprintf(stderr, "  [BAC] %s\n", step.UTF8String);
            } completion:^(NFCForgeTagEntry *entry, NSError *err) {
                if (err) {
                    fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                    exitCode = 1;
                } else if (entry) {
                    if (savePhotoPath.length > 0 && entry.portraitData.length > 0) {
                        NSError *werr = nil;
                        if ([entry.portraitData writeToFile:savePhotoPath options:NSDataWritingAtomic error:&werr]) {
                            fprintf(stderr, "  [DG2] Saved portrait (%lu bytes) -> %s\n",
                                    (unsigned long)entry.portraitData.length, savePhotoPath.UTF8String);
                        } else {
                            fprintf(stderr, "  [DG2] Failed to save portrait: %s\n", werr.localizedDescription.UTF8String);
                        }
                    }
                    if (saveName.length > 0) {
                        entry.name = saveName;
                        [[NFCForgeVault sharedVault] saveEntry:entry error:nil];
                    }
                    if (entry.parsedSummary.length > 0) {
                        fprintf(stderr, "\n=== 电子护照 / 通行证读取结果 ===\n%s\n=================================\n",
                                entry.parsedSummary.UTF8String);
                    }
                    printJSON(printableEntryDict(entry));
                    fflush(stdout);
                }
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"cnid"]) {
            NFCForgeAntenna ant = [rest containsObject:@"--magsafe"] ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
            BOOL frameRF = [rest containsObject:@"--frame-rf"];
            NSString *saveName = nil;
            for (NSUInteger i = 0; i + 1 < rest.count; i++) {
                if ([rest[i] isEqualToString:@"--save"]) saveName = rest[++i];
            }
            fprintf(stderr, "[NFCForge] China 2nd-Gen ID reader (%s, Type3B=1, frameRF=%d)... Hold Resident ID card on antenna.\n",
                    ant == NFCForgeAntennaMagSafe ? "MagSafe" : "Primary", frameRF);
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client readChinaIDWithAntenna:ant frameRF:frameRF progress:^(NSString *step) {
                fprintf(stderr, "  [CNID] %s\n", step.UTF8String);
            } completion:^(NFCForgeTagEntry *entry, NSError *err) {
                if (err) {
                    fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                    exitCode = 1;
                } else if (entry) {
                    if (saveName.length > 0) {
                        entry.name = saveName;
                        [[NFCForgeVault sharedVault] saveEntry:entry error:nil];
                    }
                    if (entry.parsedSummary.length > 0) {
                        fprintf(stderr, "\n=== 中国二代身份证读取结果 ===\n%s\n==============================\n",
                                entry.parsedSummary.UTF8String);
                    }
                    printJSON(printableEntryDict(entry));
                    fflush(stdout);
                }
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"transceive"]) {
            NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
            NSMutableArray<NSData *> *cmds = [NSMutableArray array];
            for (NSUInteger i = 0; i < rest.count; i++) {
                NSString *a = rest[i];
                if ([a isEqualToString:@"--magsafe"]) opts.antenna = NFCForgeAntennaMagSafe;
                else if ([a isEqualToString:@"--extended"]) opts.enableExtendedPolling = YES;
                else if ([a isEqualToString:@"--frame-rf"]) { opts.enableFrameRF = YES; opts.enableExtendedPolling = YES; }
                else if ([a isEqualToString:@"--tech"] && i + 1 < rest.count) opts.technologyMask = parseTechFlag(rest[++i]);
                else {
                    NSData *d = [NFCForgeClient dataFromHexString:a];
                    if (d.length > 0) [cmds addObject:d];
                }
            }
            if (cmds.count == 0) { fprintf(stderr, "No valid hex commands provided.\n"); return 1; }
            fprintf(stderr, "[NFCForge] Tap tag to transceive %lu command(s)...\n", (unsigned long)cmds.count);
            __block BOOL done = NO;
            [client transceiveCommands:cmds options:opts completion:^(NFCForgeTagEntry *tag, NSArray<NSDictionary *> *exchanges, NSError *err) {
                if (err) fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                else printJSON(@{@"tag": tag ? [tag toDictionary] : @{}, @"exchanges": exchanges ?: @[]});
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            return 0;
        }

        if ([cmd isEqualToString:@"mifare-dump"]) {
            NSMutableArray<NSData *> *keys = [NSMutableArray array];
            NSString *saveName = nil;
            for (NSUInteger i = 0; i < rest.count; i++) {
                if ([rest[i] isEqualToString:@"--keys"] && i + 1 < rest.count) {
                    for (NSString *k in [rest[++i] componentsSeparatedByString:@","]) {
                        NSData *kd = [NFCForgeClient dataFromHexString:k];
                        if (kd.length == 6) [keys addObject:kd];
                    }
                } else if ([rest[i] isEqualToString:@"--save"] && i + 1 < rest.count) {
                    saveName = rest[++i];
                }
            }
            fprintf(stderr, "[NFCForge] Tap MIFARE Classic tag (using %lu custom + %zu default keys)...\n",
                    (unsigned long)keys.count, nfc_mifare_default_key_count());
            __block BOOL done = NO;
            [client dumpMifareClassicWithKeys:keys progress:^(NSString *line) {
                fprintf(stderr, "  %s\n", line.UTF8String);
            } completion:^(NFCForgeTagEntry *entry, NSError *err) {
                if (err) fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                else if (entry) {
                    if (saveName.length > 0) {
                        entry.name = saveName;
                        [[NFCForgeVault sharedVault] saveEntry:entry error:nil];
                    }
                    printJSON([entry toDictionary]);
                }
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            return 0;
        }

        if ([cmd isEqualToString:@"clone"]) {
            NSString *fromRef = nil, *rawUID = nil, *sak = nil, *atqa = nil;
            NFCForgeCloneOptions *opts = [[NFCForgeCloneOptions alloc] init];
            NSMutableArray<NSData *> *targetKeys = [NSMutableArray array];
            for (NSUInteger i = 0; i < rest.count; i++) {
                NSString *a = rest[i];
                if ([a isEqualToString:@"--from"] && i + 1 < rest.count) fromRef = rest[++i];
                else if ([a isEqualToString:@"--uid"] && i + 1 < rest.count) rawUID = rest[++i];
                else if ([a isEqualToString:@"--sak"] && i + 1 < rest.count) sak = rest[++i];
                else if ([a isEqualToString:@"--atqa"] && i + 1 < rest.count) atqa = rest[++i];
                else if ([a isEqualToString:@"--magsafe"]) opts.antenna = NFCForgeAntennaMagSafe;
                else if ([a isEqualToString:@"--no-uid"]) opts.writeBlock0UID = NO;
                else if ([a isEqualToString:@"--uid-only"]) opts.writeDataBlocks = NO;
                else if ([a isEqualToString:@"--write-trailers"]) opts.writeSectorTrailers = YES;
                else if ([a isEqualToString:@"--mode"] && i + 1 < rest.count) {
                    NSString *m = rest[++i].lowercaseString;
                    if ([m isEqualToString:@"cuid"] || [m isEqualToString:@"mifare"]) opts.mode = NFCForgeCloneModeMifareCUID;
                    else if ([m isEqualToString:@"ntag"] || [m isEqualToString:@"ul"]) opts.mode = NFCForgeCloneModeNTAGPages;
                    else if ([m isEqualToString:@"15693"]) opts.mode = NFCForgeCloneModeISO15693;
                    else opts.mode = NFCForgeCloneModeAuto;
                } else if ([a isEqualToString:@"--keys"] && i + 1 < rest.count) {
                    for (NSString *k in [rest[++i] componentsSeparatedByString:@","]) {
                        NSData *kd = [NFCForgeClient dataFromHexString:k];
                        if (kd.length == 6) [targetKeys addObject:kd];
                    }
                }
            }
            if (targetKeys.count > 0) opts.targetBlankKeys = targetKeys;

            NFCForgeTagEntry *src = nil;
            if (fromRef.length > 0) {
                NFCForgeVault *v = [NFCForgeVault sharedVault];
                src = [v entryWithID:fromRef] ?: [v entryWithName:fromRef];
                if (!src) {
                    fprintf(stderr, "ERROR: Vault entry '%s' not found.\n", fromRef.UTF8String);
                    return 1;
                }
            } else if (rawUID.length > 0) {
                src = [[NFCForgeTagEntry alloc] init];
                src.name = [NSString stringWithFormat:@"Custom UID [%@]", rawUID];
                src.uidHex = rawUID;
                if (sak.length) src.sakHex = sak;
                if (atqa.length) src.atqaHex = atqa;
                opts.writeDataBlocks = NO;
            } else {
                fprintf(stderr, "Usage: nfcforge clone --from <vault_name_or_id> | --uid <8_hex> [--mode auto|cuid|ntag|15693]\n");
                return 1;
            }
            fprintf(stderr, "[NFCForge] Cloning '%s' (UID=%s, writeUID=%d, writeData=%d, trailers=%d)... Hold blank card steady on antenna.\n",
                    src.name.UTF8String, src.uidHex.UTF8String, opts.writeBlock0UID, opts.writeDataBlocks, opts.writeSectorTrailers);
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client cloneTagEntry:src options:opts progress:^(NSString *line) {
                fprintf(stderr, "  [CLONE] %s\n", line.UTF8String);
            } completion:^(BOOL ok, NSString *summary, NSError *err) {
                if (summary.length) fprintf(stderr, "\n=== 复制结果 ===\n%s\n================\n", summary.UTF8String);
                if (!ok) {
                    fprintf(stderr, "ERROR: %s\n", err ? err.localizedDescription.UTF8String : "Clone failed");
                    exitCode = 1;
                }
                printJSON(@{@"ok": @(ok), @"summary": summary ?: @"", @"error": err ? err.localizedDescription : @""});
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"aid-scan"]) {
            NFCForgeAntenna ant = [rest containsObject:@"--magsafe"] ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
            fprintf(stderr, "[NFCForge] AID Enumerator (%s, 35+ AIDs)... Tap ISO 7816-4 smartcard.\n",
                    ant == NFCForgeAntennaMagSafe ? "MagSafe" : "Primary");
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client enumerateAIDsWithAntenna:ant progress:^(NSString *step) {
                fprintf(stderr, "  [AID] %s\n", step.UTF8String);
            } completion:^(NFCForgeTagEntry *tag, NSArray *hits, NSError *err) {
                if (err) { fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String); exitCode = 1; }
                else printJSON(@{@"tag": printableEntryDict(tag), @"hits": hits ?: @[]});
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"ntag-pwd"]) {
            NSData *pwd = nil, *cur = nil, *pack = nil;
            uint8_t auth0 = 0x04;
            BOOL authOnly = NO, isClear = [rest containsObject:@"--clear"];
            NFCForgeAntenna ant = [rest containsObject:@"--magsafe"] ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
            for (NSUInteger i = 0; i < rest.count; i++) {
                if ([rest[i] isEqualToString:@"--auth"] && i + 1 < rest.count) { pwd = [NFCForgeClient dataFromHexString:rest[++i]]; authOnly = YES; }
                else if ([rest[i] isEqualToString:@"--set"] && i + 1 < rest.count) pwd = [NFCForgeClient dataFromHexString:rest[++i]];
                else if ([rest[i] isEqualToString:@"--cur"] && i + 1 < rest.count) cur = [NFCForgeClient dataFromHexString:rest[++i]];
                else if ([rest[i] isEqualToString:@"--pack"] && i + 1 < rest.count) pack = [NFCForgeClient dataFromHexString:rest[++i]];
                else if ([rest[i] isEqualToString:@"--auth0"] && i + 1 < rest.count) auth0 = (uint8_t)[rest[++i] intValue];
            }
            fprintf(stderr, "[NFCForge] NTAG21x password tool... Tap tag.\n");
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client ntagPasswordWithPassword:pwd pack:pack auth0Page:auth0 currentPassword:cur isAuthOnly:authOnly isClear:isClear antenna:ant completion:^(BOOL ok, NSString *summary, NSError *err) {
                printJSON(@{@"ok": @(ok), @"summary": summary ?: @"", @"error": err ? err.localizedDescription : @""});
                exitCode = ok ? 0 : 1;
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"magsafe-probe"]) {
            fprintf(stderr, "[NFCForge] MagSafe accessory deep probe (back Hammerfest coil)... Attach accessory.\n");
            __block BOOL done = NO;
            __block int exitCode = 0;
            [client probeMagSafeAccessoryWithProgress:^(NSString *step) {
                fprintf(stderr, "  [MagSafe] %s\n", step.UTF8String);
            } completion:^(NFCForgeTagEntry *entry, NSDictionary *details, NSError *err) {
                if (err) { fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String); exitCode = 1; }
                else printJSON(details ?: printableEntryDict(entry));
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            [client stopReading];
            return exitCode;
        }

        if ([cmd isEqualToString:@"write-ndef"]) {
            NSData *ndef = buildNdefFromArgs(rest);
            if (!ndef.length) { fprintf(stderr, "Specify --uri, --text, --wifi, or --raw\n"); return 1; }
            BOOL fmt = [rest containsObject:@"--format"];
            BOOL lck = [rest containsObject:@"--lock"];
            fprintf(stderr, "[NFCForge] Tap tag to write %lu bytes NDEF (format=%d lock=%d)...\n",
                    (unsigned long)ndef.length, fmt, lck);
            __block BOOL done = NO;
            [client writeNDEFData:ndef formatFirst:fmt lockCard:lck completion:^(BOOL ok, NFCForgeTagEntry *tag, NSError *err) {
                printJSON(@{@"ok": @(ok), @"tag": tag ? [tag toDictionary] : @{}, @"error": err ? err.localizedDescription : @""});
                done = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return done; });
            return 0;
        }

        if ([cmd isEqualToString:@"emu-ndef"]) {
            NSData *ndef = buildNdefFromArgs(rest);
            if (!ndef.length) { fprintf(stderr, "Specify --uri, --text, --wifi, or --raw\n"); return 1; }
            BOOL writable = [rest containsObject:@"--writable"];
            __block BOOL failed = NO;
            [client startNDEFEmulationWithRawData:ndef writable:writable onLog:^(NSString *line) {
                fprintf(stderr, "%s\n", line.UTF8String);
            } completion:^(BOOL started, NSError *err) {
                if (!started) {
                    fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                    failed = YES;
                }
            }];
            pumpRunLoopUntilDone(^BOOL{ return failed; });
            [client stopEmulation];
            return failed ? 1 : 0;
        }

        if ([cmd isEqualToString:@"emu-hce"] || [cmd isEqualToString:@"emu-listen"]) {
            NSMutableDictionary<NSString *, NSString *> *rules = [NSMutableDictionary dictionary];
            NSString *aid = nil, *ltype = @"a", *uid = nil, *pupi = nil, *appData = nil, *idm = nil, *sysCode = nil, *pmm = nil;
            NSData *ecp = nil;
            for (NSUInteger i = 0; i < rest.count; i++) {
                NSString *a = rest[i];
                if ([a isEqualToString:@"--aid"] && i + 1 < rest.count) aid = rest[++i];
                else if ([a isEqualToString:@"--ecp"] && i + 1 < rest.count) ecp = [NFCForgeClient dataFromHexString:rest[++i]];
                else if ([a isEqualToString:@"--type"] && i + 1 < rest.count) ltype = rest[++i];
                else if ([a isEqualToString:@"--uid"] && i + 1 < rest.count) uid = rest[++i];
                else if ([a isEqualToString:@"--pupi"] && i + 1 < rest.count) pupi = rest[++i];
                else if ([a isEqualToString:@"--appdata"] && i + 1 < rest.count) appData = rest[++i];
                else if ([a isEqualToString:@"--idm"] && i + 1 < rest.count) idm = rest[++i];
                else if ([a isEqualToString:@"--syscode"] && i + 1 < rest.count) sysCode = rest[++i];
                else if ([a isEqualToString:@"--pmm"] && i + 1 < rest.count) pmm = rest[++i];
                else if ([a isEqualToString:@"--rule"] && i + 1 < rest.count) {
                    NSArray *kv = [rest[++i] componentsSeparatedByString:@"="];
                    if (kv.count == 2) rules[kv[0]] = kv[1];
                }
            }
            __block BOOL failed = NO;
            if ([cmd isEqualToString:@"emu-listen"]) {
                NSMutableDictionary *p = [NSMutableDictionary dictionary];
                if (uid) p[@"uid"] = uid;
                if (pupi) p[@"pupi"] = pupi;
                if (appData) p[@"appData"] = appData;
                if (idm) p[@"idm"] = idm;
                if (sysCode) p[@"sysCode"] = sysCode;
                if (pmm) p[@"pmmTail"] = pmm;
                [client startExtendedListenEmulationWithType:ltype params:p hceRules:rules onLog:^(NSString *line) {
                    fprintf(stderr, "%s\n", line.UTF8String);
                } completion:^(BOOL started, NSError *err) {
                    if (!started) { fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String); failed = YES; }
                }];
            } else {
                [client startHCEEmulationWithRules:rules defaultAID:aid customECP:ecp onLog:^(NSString *line) {
                    fprintf(stderr, "%s\n", line.UTF8String);
                } completion:^(BOOL started, NSError *err) {
                    if (!started) { fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String); failed = YES; }
                }];
            }
            pumpRunLoopUntilDone(^BOOL{ return failed; });
            [client stopEmulation];
            return failed ? 1 : 0;
        }

        if ([cmd isEqualToString:@"field-detect"]) {
            BOOL unfiltered = ![rest containsObject:@"--filtered"];
            __block BOOL failed = NO;
            [client startFieldDetectUnfiltered:unfiltered onEvent:^(NSString *summary, BOOL present) {
                printf("[%s] %s\n", present ? "FIELD" : "IDLE ", summary.UTF8String);
                fflush(stdout);
            } onError:^(NSError *err) {
                fprintf(stderr, "ERROR: %s\n", err.localizedDescription.UTF8String);
                failed = YES;
            }];
            pumpRunLoopUntilDone(^BOOL{ return failed; });
            [client stopFieldDetect];
            return failed ? 1 : 0;
        }

        if ([cmd isEqualToString:@"cw"]) {
            BOOL on = [rest containsObject:@"--on"];
            BOOL sweep = [rest containsObject:@"--sweep"];
            NFCForgeAntenna ant = [rest containsObject:@"--magsafe"] ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
            double secs = 10.0;
            for (NSUInteger i = 0; i + 1 < rest.count; i++) {
                if ([rest[i] isEqualToString:@"--seconds"]) secs = [rest[i + 1] doubleValue];
            }
            __block BOOL done = NO;
            [client setContinuousWave:on frequencySweep:sweep antenna:ant completion:^(BOOL ok, NSError *err) {
                fprintf(stderr, "CW %s (%s, sweep=%d): %s\n",
                        on ? "ON" : "OFF", ant == NFCForgeAntennaMagSafe ? "MagSafe" : "Primary", sweep,
                        ok ? "OK" : err.localizedDescription.UTF8String);
                if (!on || !ok) done = YES;
            }];
            if (on) {
                NSDate *until = [NSDate dateWithTimeIntervalSinceNow:secs];
                while (gRunning && !done && [[NSDate date] compare:until] == NSOrderedAscending) {
                    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
                }
                [client setContinuousWave:NO frequencySweep:NO antenna:ant completion:nil];
            }
            return 0;
        }

        if ([cmd isEqualToString:@"rf-gain"] && rest.count >= 1) {
            NSString *target = [rest containsObject:@"--magsafe"] ? @"magsafe" : @"primary";
            printJSON([client callExtensionActionSync:kNFCForgeActSetRFGain target:target params:@{@"gainHex": rest[0]} timeout:3.0]);
            return 0;
        }
        if ([cmd isEqualToString:@"selftest"]) {
            NSString *target = [rest containsObject:@"--magsafe"] ? @"magsafe" : @"primary";
            printJSON([client callExtensionActionSync:kNFCForgeActAntennaSelfTest target:target params:nil timeout:5.0]);
            return 0;
        }
        if ([cmd isEqualToString:@"datarate"] && rest.count >= 1) {
            NSString *target = [rest containsObject:@"--magsafe"] ? @"magsafe" : @"primary";
            printJSON([client callExtensionActionSync:kNFCForgeActSetTypeADataRate target:target params:@{@"rate": @([rest[0] intValue])} timeout:3.0]);
            return 0;
        }
        if ([cmd isEqualToString:@"radio"]) {
            BOOL on = [rest containsObject:@"--on"];
            printJSON([client callExtensionActionSync:kNFCForgeActSetRadioEnabled target:@"primary" params:@{@"enabled": @(on)} timeout:4.0]);
            return 0;
        }
        if ([cmd isEqualToString:@"chipscope"]) {
            BOOL on = [rest containsObject:@"--on"];
            printJSON([client callExtensionActionSync:kNFCForgeActSetChipscope target:@"primary" params:@{@"enabled": @(on)} timeout:4.0]);
            return 0;
        }

        if ([cmd isEqualToString:@"vault"] && rest.count >= 1) {
            NFCForgeVault *v = [NFCForgeVault sharedVault];
            NSString *sub = rest[0];
            if ([sub isEqualToString:@"list"]) {
                NSMutableArray *arr = [NSMutableArray array];
                for (NFCForgeTagEntry *e in [v allEntries]) [arr addObject:printableEntryDict(e)];
                printJSON(arr);
                return 0;
            } else if ([sub isEqualToString:@"show"] && rest.count >= 2) {
                NFCForgeTagEntry *e = [v entryWithID:rest[1]] ?: [v entryWithName:rest[1]];
                printJSON(e ? printableEntryDict(e) : @{@"error": @"not found"});
                return e ? 0 : 1;
            } else if ([sub isEqualToString:@"delete"] && rest.count >= 2) {
                NSError *err = nil;
                BOOL ok = [v deleteEntryWithID:rest[1] error:&err];
                printJSON(@{@"ok": @(ok), @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            } else if ([sub isEqualToString:@"export"] && rest.count >= 2) {
                NSError *err = nil;
                NSData *d = [v exportJSONData:&err];
                BOOL ok = d ? [d writeToFile:rest[1] options:NSDataWritingAtomic error:&err] : NO;
                printJSON(@{@"ok": @(ok), @"path": rest[1], @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            } else if ([sub isEqualToString:@"import"] && rest.count >= 2) {
                NSError *err = nil;
                NSData *d = [NSData dataWithContentsOfFile:rest[1] options:0 error:&err];
                NSInteger n = d ? [v importJSONData:d error:&err] : -1;
                printJSON(@{@"imported": @(n), @"error": err ? err.localizedDescription : @""});
                return n >= 0 ? 0 : 1;
            } else if ([sub isEqualToString:@"export-flipper"] && rest.count >= 3) {
                NFCForgeTagEntry *e = [v entryWithID:rest[1]] ?: [v entryWithName:rest[1]];
                if (!e) { printJSON(@{@"ok": @NO, @"error": @"not found"}); return 1; }
                NSError *err = nil;
                NSString *txt = [NFCForgeInterop exportFlipperNFCString:e];
                BOOL ok = [txt writeToFile:rest[2] atomically:YES encoding:NSUTF8StringEncoding error:&err];
                printJSON(@{@"ok": @(ok), @"path": rest[2], @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            } else if ([sub isEqualToString:@"import-flipper"] && rest.count >= 2) {
                NSError *err = nil;
                NSString *txt = [NSString stringWithContentsOfFile:rest[1] encoding:NSUTF8StringEncoding error:&err];
                NSString *nm = rest.count >= 3 ? rest[2] : [[rest[1] lastPathComponent] stringByDeletingPathExtension];
                NFCForgeTagEntry *e = txt ? [NFCForgeInterop importFlipperNFCString:txt defaultName:nm error:&err] : nil;
                BOOL ok = e ? [v saveEntry:e error:&err] : NO;
                printJSON(@{@"ok": @(ok), @"entry": e ? printableEntryDict(e) : @{}, @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            } else if ([sub isEqualToString:@"export-mfd"] && rest.count >= 3) {
                NFCForgeTagEntry *e = [v entryWithID:rest[1]] ?: [v entryWithName:rest[1]];
                if (!e) { printJSON(@{@"ok": @NO, @"error": @"not found"}); return 1; }
                NSError *err = nil;
                NSData *raw = [NFCForgeInterop exportRawDumpData:e error:&err];
                BOOL ok = raw ? [raw writeToFile:rest[2] options:NSDataWritingAtomic error:&err] : NO;
                printJSON(@{@"ok": @(ok), @"path": rest[2], @"bytes": @(raw.length), @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            } else if ([sub isEqualToString:@"import-mfd"] && rest.count >= 2) {
                NSError *err = nil;
                NSData *raw = [NSData dataWithContentsOfFile:rest[1] options:0 error:&err];
                NSString *nm = rest.count >= 3 ? rest[2] : [[rest[1] lastPathComponent] stringByDeletingPathExtension];
                NFCForgeTagEntry *e = raw ? [NFCForgeInterop importRawDumpData:raw defaultName:nm error:&err] : nil;
                BOOL ok = e ? [v saveEntry:e error:&err] : NO;
                printJSON(@{@"ok": @(ok), @"entry": e ? printableEntryDict(e) : @{}, @"error": err ? err.localizedDescription : @""});
                return ok ? 0 : 1;
            }
        }

        printUsage();
        return 1;
    }
}
