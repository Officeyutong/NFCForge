#import "NFCForgeVault.h"

@implementation NFCForgeTagEntry

- (instancetype)init {
    self = [super init];
    if (self) {
        _entryID = [[NSUUID UUID] UUIDString];
        _name = @"Untitled Tag";
        _antenna = @"primary";
        _techName = @"Unknown";
        _uidHex = @"";
        NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
        _createdAt = [fmt stringFromDate:[NSDate date]];
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"entryID"] = self.entryID ?: [[NSUUID UUID] UUIDString];
    d[@"name"] = self.name ?: @"Untitled Tag";
    d[@"antenna"] = self.antenna ?: @"primary";
    d[@"techName"] = self.techName ?: @"Unknown";
    d[@"technology"] = @(self.technology);
    d[@"tagType"] = @(self.tagType);
    d[@"uidHex"] = self.uidHex ?: @"";
    if (self.atqaHex) d[@"atqaHex"] = self.atqaHex;
    if (self.sakHex) d[@"sakHex"] = self.sakHex;
    if (self.atsHex) d[@"atsHex"] = self.atsHex;
    if (self.pupiHex) d[@"pupiHex"] = self.pupiHex;
    if (self.appDataHex) d[@"appDataHex"] = self.appDataHex;
    if (self.idmHex) d[@"idmHex"] = self.idmHex;
    if (self.pmmHex) d[@"pmmHex"] = self.pmmHex;
    if (self.systemCodeHex) d[@"systemCodeHex"] = self.systemCodeHex;
    if (self.ndefRawHex) d[@"ndefRawHex"] = self.ndefRawHex;
    if (self.ndefSummary) d[@"ndefSummary"] = self.ndefSummary;
    if (self.memoryBlocks) d[@"memoryBlocks"] = self.memoryBlocks;
    if (self.hceApduRules) d[@"hceApduRules"] = self.hceApduRules;
    if (self.cardCategory) d[@"cardCategory"] = self.cardCategory;
    if (self.parsedHeadline) d[@"parsedHeadline"] = self.parsedHeadline;
    if (self.parsedSummary) d[@"parsedSummary"] = self.parsedSummary;
    if (self.parsedFields) d[@"parsedFields"] = self.parsedFields;
    if (self.portraitData.length > 0) d[@"portraitBase64"] = [self.portraitData base64EncodedStringWithOptions:0];
    d[@"createdAt"] = self.createdAt ?: @"";
    if (self.notes) d[@"notes"] = self.notes;
    return d;
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NFCForgeTagEntry *e = [[NFCForgeTagEntry alloc] init];
    if ([dict[@"entryID"] isKindOfClass:[NSString class]]) e.entryID = dict[@"entryID"];
    if ([dict[@"name"] isKindOfClass:[NSString class]]) e.name = dict[@"name"];
    if ([dict[@"antenna"] isKindOfClass:[NSString class]]) e.antenna = dict[@"antenna"];
    if ([dict[@"techName"] isKindOfClass:[NSString class]]) e.techName = dict[@"techName"];
    if ([dict[@"technology"] respondsToSelector:@selector(unsignedIntValue)]) e.technology = [dict[@"technology"] unsignedIntValue];
    if ([dict[@"tagType"] respondsToSelector:@selector(unsignedIntValue)]) e.tagType = [dict[@"tagType"] unsignedIntValue];
    if ([dict[@"uidHex"] isKindOfClass:[NSString class]]) e.uidHex = dict[@"uidHex"];
    if ([dict[@"atqaHex"] isKindOfClass:[NSString class]]) e.atqaHex = dict[@"atqaHex"];
    if ([dict[@"sakHex"] isKindOfClass:[NSString class]]) e.sakHex = dict[@"sakHex"];
    if ([dict[@"atsHex"] isKindOfClass:[NSString class]]) e.atsHex = dict[@"atsHex"];
    if ([dict[@"pupiHex"] isKindOfClass:[NSString class]]) e.pupiHex = dict[@"pupiHex"];
    if ([dict[@"appDataHex"] isKindOfClass:[NSString class]]) e.appDataHex = dict[@"appDataHex"];
    if ([dict[@"idmHex"] isKindOfClass:[NSString class]]) e.idmHex = dict[@"idmHex"];
    if ([dict[@"pmmHex"] isKindOfClass:[NSString class]]) e.pmmHex = dict[@"pmmHex"];
    if ([dict[@"systemCodeHex"] isKindOfClass:[NSString class]]) e.systemCodeHex = dict[@"systemCodeHex"];
    if ([dict[@"ndefRawHex"] isKindOfClass:[NSString class]]) e.ndefRawHex = dict[@"ndefRawHex"];
    if ([dict[@"ndefSummary"] isKindOfClass:[NSString class]]) e.ndefSummary = dict[@"ndefSummary"];
    if ([dict[@"memoryBlocks"] isKindOfClass:[NSDictionary class]]) e.memoryBlocks = dict[@"memoryBlocks"];
    if ([dict[@"hceApduRules"] isKindOfClass:[NSDictionary class]]) e.hceApduRules = dict[@"hceApduRules"];
    if ([dict[@"cardCategory"] isKindOfClass:[NSString class]]) e.cardCategory = dict[@"cardCategory"];
    if ([dict[@"parsedHeadline"] isKindOfClass:[NSString class]]) e.parsedHeadline = dict[@"parsedHeadline"];
    if ([dict[@"parsedSummary"] isKindOfClass:[NSString class]]) e.parsedSummary = dict[@"parsedSummary"];
    if ([dict[@"parsedFields"] isKindOfClass:[NSDictionary class]]) e.parsedFields = dict[@"parsedFields"];
    if ([dict[@"portraitBase64"] isKindOfClass:[NSString class]]) {
        e.portraitData = [[NSData alloc] initWithBase64EncodedString:dict[@"portraitBase64"] options:0];
    }
    if ([dict[@"createdAt"] isKindOfClass:[NSString class]]) e.createdAt = dict[@"createdAt"];
    if ([dict[@"notes"] isKindOfClass:[NSString class]]) e.notes = dict[@"notes"];
    return e;
}

@end

@implementation NFCForgeVault {
    NSMutableArray<NFCForgeTagEntry *> *_entries;
    dispatch_queue_t _queue;
}

+ (instancetype)sharedVault {
    static NFCForgeVault *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[NFCForgeVault alloc] init];
    });
    return inst;
}

+ (NSString *)vaultFilePath {
    NSString *dir = @"/var/mobile/Documents/NFCForge";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [dir stringByAppendingPathComponent:@"vault.json"];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.nfcforge.vault", DISPATCH_QUEUE_SERIAL);
        _entries = [NSMutableArray array];
        [self _loadLocked];
    }
    return self;
}

- (void)_loadLocked {
    [_entries removeAllObjects];
    NSData *data = [NSData dataWithContentsOfFile:[[self class] vaultFilePath]];
    if (!data) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSArray class]]) return;
    for (id item in (NSArray *)obj) {
        NFCForgeTagEntry *e = [NFCForgeTagEntry fromDictionary:item];
        if (e) [_entries addObject:e];
    }
}

- (BOOL)_persistLocked:(NSError **)error {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:_entries.count];
    for (NFCForgeTagEntry *e in _entries) {
        [arr addObject:[e toDictionary]];
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:arr options:NSJSONWritingPrettyPrinted error:error];
    if (!json) return NO;
    return [json writeToFile:[[self class] vaultFilePath] options:NSDataWritingAtomic error:error];
}

- (NSArray<NFCForgeTagEntry *> *)allEntries {
    __block NSArray *res = nil;
    dispatch_sync(_queue, ^{
        [self _loadLocked];
        res = [_entries copy];
    });
    return res;
}

- (nullable NFCForgeTagEntry *)entryWithID:(NSString *)entryID {
    for (NFCForgeTagEntry *e in [self allEntries]) {
        if ([e.entryID isEqualToString:entryID]) return e;
    }
    return nil;
}

- (nullable NFCForgeTagEntry *)entryWithName:(NSString *)name {
    for (NFCForgeTagEntry *e in [self allEntries]) {
        if ([e.name caseInsensitiveCompare:name] == NSOrderedSame) return e;
    }
    return nil;
}

- (BOOL)saveEntry:(NFCForgeTagEntry *)entry error:(NSError **)error {
    __block BOOL ok = NO;
    __block NSError *localErr = nil;
    dispatch_sync(_queue, ^{
        [self _loadLocked];
        NSUInteger idx = [_entries indexOfObjectPassingTest:^BOOL(NFCForgeTagEntry *obj, NSUInteger i, BOOL *stop) {
            return [obj.entryID isEqualToString:entry.entryID];
        }];
        if (idx != NSNotFound) {
            _entries[idx] = entry;
        } else {
            [_entries insertObject:entry atIndex:0];
        }
        ok = [self _persistLocked:&localErr];
    });
    if (error && localErr) *error = localErr;
    return ok;
}

- (BOOL)deleteEntryWithID:(NSString *)entryID error:(NSError **)error {
    __block BOOL ok = NO;
    __block NSError *localErr = nil;
    dispatch_sync(_queue, ^{
        [self _loadLocked];
        NSUInteger before = _entries.count;
        [_entries filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NFCForgeTagEntry *e, NSDictionary *b) {
            return ![e.entryID isEqualToString:entryID];
        }]];
        if (_entries.count == before) {
            localErr = [NSError errorWithDomain:@"NFCForgeVault" code:404 userInfo:@{NSLocalizedDescriptionKey: @"Entry not found"}];
            return;
        }
        ok = [self _persistLocked:&localErr];
    });
    if (error && localErr) *error = localErr;
    return ok;
}

- (nullable NSData *)exportJSONData:(NSError **)error {
    NSArray<NFCForgeTagEntry *> *list = [self allEntries];
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:list.count];
    for (NFCForgeTagEntry *e in list) [arr addObject:[e toDictionary]];
    return [NSJSONSerialization dataWithJSONObject:arr options:NSJSONWritingPrettyPrinted error:error];
}

- (NSInteger)importJSONData:(NSData *)data error:(NSError **)error {
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![obj isKindOfClass:[NSArray class]]) return -1;
    __block NSInteger added = 0;
    __block NSError *localErr = nil;
    dispatch_sync(_queue, ^{
        [self _loadLocked];
        for (id item in (NSArray *)obj) {
            NFCForgeTagEntry *e = [NFCForgeTagEntry fromDictionary:item];
            if (!e) continue;
            NSUInteger idx = [_entries indexOfObjectPassingTest:^BOOL(NFCForgeTagEntry *existing, NSUInteger i, BOOL *stop) {
                return [existing.entryID isEqualToString:e.entryID];
            }];
            if (idx != NSNotFound) _entries[idx] = e;
            else [_entries addObject:e];
            added++;
        }
        [self _persistLocked:&localErr];
    });
    if (error && localErr) *error = localErr;
    return added;
}

@end
