#import "RFLabViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgeClient.h"
#import "NFCForgeIPC.h"

@interface RFLabViewController ()
@property (nonatomic, strong) NFCForgeMetricTile *primaryTile;
@property (nonatomic, strong) NFCForgeMetricTile *magsafeTile;
@property (nonatomic, strong) NFCForgeMetricTile *extTile;
@property (nonatomic, strong) NFCForgeMetricTile *routingTile;
@property (nonatomic, strong) NFCForgeMetricTile *radioTile;
@property (nonatomic, strong) NFCForgeMetricTile *coexistTile;

@property (nonatomic, strong) UISegmentedControl *antennaSeg;
@property (nonatomic, strong) UISwitch *sweepSwitch;
@property (nonatomic, strong) UIButton *fieldBtn;
@property (nonatomic, strong) UIButton *cwBtn;
@property (nonatomic, strong) UITextField *rfGainField;
@property (nonatomic, strong) UITextView *outputView;

@property (nonatomic, copy) NSString *lastRawJSON;
@property (nonatomic) BOOL fieldActive;
@property (nonatomic) BOOL cwActive;
@property (nonatomic) BOOL chipscopeOn;
@end

@implementation RFLabViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"射频实验室";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.lastRawJSON = @"";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(refreshTelemetry)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scroll];

    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 14;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:root];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [root.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:10],
        [root.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [root.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-22],
        [root.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32],
    ]];

    // 1. 6-Tile Hardware Telemetry Grid
    self.primaryTile = [[NFCForgeMetricTile alloc] initWithTitle:@"主芯片 (顶部)" iconName:@"cpu.fill" tint:[NFCForgeTheme accentBlue]];
    self.magsafeTile = [[NFCForgeMetricTile alloc] initWithTitle:@"副芯片 (MagSafe)" iconName:@"circle.dashed.inset.filled" tint:[NFCForgeTheme accentPurple]];
    self.extTile     = [[NFCForgeMetricTile alloc] initWithTitle:@"nfcd 扩展引擎" iconName:@"bolt.shield.fill" tint:[NFCForgeTheme accentEmerald]];
    self.routingTile = [[NFCForgeMetricTile alloc] initWithTitle:@"钱包 / 路由状态" iconName:@"wallet.pass.fill" tint:[NFCForgeTheme accentAmber]];
    self.radioTile   = [[NFCForgeMetricTile alloc] initWithTitle:@"射频与闪存" iconName:@"thermometer.medium" tint:[NFCForgeTheme accentCyan]];
    self.coexistTile = [[NFCForgeMetricTile alloc] initWithTitle:@"共存与护盾" iconName:@"checkmark.shield.fill" tint:[NFCForgeTheme accentEmerald]];

    [root addArrangedSubview:[self makeTileRow:self.primaryTile right:self.magsafeTile]];
    [root addArrangedSubview:[self makeTileRow:self.extTile right:self.routingTile]];
    [root addArrangedSubview:[self makeTileRow:self.radioTile right:self.coexistTile]];

    // 2. RF Tools Card
    UIStackView *toolStack = [[UIStackView alloc] init];
    toolStack.axis = UILayoutConstraintAxisVertical;
    toolStack.spacing = 10;

    self.antennaSeg = [[UISegmentedControl alloc] initWithItems:@[@"顶部主天线 (Stockholm)", @"背部 MagSafe (Hammerfest)"]];
    self.antennaSeg.selectedSegmentIndex = 1; // Default MagSafe for CW / SelfTest safety
    [toolStack addArrangedSubview:self.antennaSeg];

    UIStackView *row1 = [[UIStackView alloc] init];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.distribution = UIStackViewDistributionFillEqually;
    row1.spacing = 10;
    self.fieldBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"场强 / ECP 嗅探" iconName:@"dot.radiowaves.right" color:[NFCForgeTheme accentCyan] target:self action:@selector(toggleFieldDetect)];
    self.cwBtn    = [NFCForgeTheme makePrimaryButtonWithTitle:@"13.56MHz 连续波" iconName:@"waveform.path" color:[NFCForgeTheme accentPurple] target:self action:@selector(toggleCW)];
    [row1 addArrangedSubview:self.fieldBtn];
    [row1 addArrangedSubview:self.cwBtn];
    [toolStack addArrangedSubview:row1];

    [toolStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"连续波扫频模式 (Frequency Sweep)"
                                                               subtitle:@"注：iPhone 13 (FW 0x0195) 连续波与天线自检请优先选用 MagSafe 副天线"
                                                              switchOut:&_sweepSwitch]];

    UIStackView *row2 = [[UIStackView alloc] init];
    row2.axis = UILayoutConstraintAxisHorizontal;
    row2.distribution = UIStackViewDistributionFillEqually;
    row2.spacing = 8;
    [row2 addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"天线自检" color:[NFCForgeTheme accentBlue] target:self action:@selector(runSelfTest)]];
    [row2 addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"重启轮询" color:[NFCForgeTheme accentAmber] target:self action:@selector(restartDiscovery)]];
    [row2 addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"ChipScope" color:[NFCForgeTheme accentEmerald] target:self action:@selector(toggleChipscope)]];
    [toolStack addArrangedSubview:row2];

    UIButton *msProbeBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"MagSafe 配件深度探测（背部线圈）"
                                                            iconName:@"magsafe.batterypack.fill"
                                                               color:[NFCForgeTheme accentBlue]
                                                              target:self
                                                              action:@selector(runMagSafeProbe)];
    [toolStack addArrangedSubview:msProbeBtn];

    UIStackView *gainRow = [[UIStackView alloc] init];
    gainRow.axis = UILayoutConstraintAxisHorizontal;
    gainRow.spacing = 8;
    self.rfGainField = [NFCForgeTheme makeStyledTextField:@"RF 增益十六进制字节（如 0102）" monospace:YES];
    UIButton *gainBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"应用增益" iconName:nil color:[NFCForgeTheme accentBlue] target:self action:@selector(applyRFGain)];
    [gainBtn.widthAnchor constraintEqualToConstant:98].active = YES;
    [gainRow addArrangedSubview:self.rfGainField];
    [gainRow addArrangedSubview:gainBtn];
    [toolStack addArrangedSubview:gainRow];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"射频测试与底层诊断"
                                                           iconName:@"antenna.radiowaves.left.and.right"
                                                               tint:[NFCForgeTheme accentPurple]
                                                        contentView:toolStack]];

    // 3. Console + Raw JSON Toggle
    UIStackView *logStack = [[UIStackView alloc] init];
    logStack.axis = UILayoutConstraintAxisVertical;
    logStack.spacing = 8;

    self.outputView = [NFCForgeTheme makeConsoleTextViewWithPlaceholder:@"正在查询双芯片遥测与 NFCForgeNFCD 状态…" height:220];
    UIButton *jsonBtn = [NFCForgeTheme makeChipButtonWithTitle:@"查看完整硬件 JSON" color:[NFCForgeTheme accentBlue] target:self action:@selector(showFullJSON)];
    UIButton *clrBtn  = [NFCForgeTheme makeChipButtonWithTitle:@"清空日志" color:[UIColor systemGrayColor] target:self action:@selector(clearLog)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[jsonBtn, [UIView new], clrBtn]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.spacing = 8;

    [logStack addArrangedSubview:self.outputView];
    [logStack addArrangedSubview:bar];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"实时嗅探与诊断日志"
                                                           iconName:@"terminal.fill"
                                                               tint:[NFCForgeTheme accentCyan]
                                                        contentView:logStack]];

    [self refreshTelemetry];
}

- (UIStackView *)makeTileRow:(UIView *)left right:(UIView *)right {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[left, right]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 10;
    return row;
}

- (NSString *)targetName {
    return (self.antennaSeg.selectedSegmentIndex == 1) ? @"magsafe" : @"primary";
}

- (void)appendLog:(NSString *)line {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.outputView.text = [self.outputView.text stringByAppendingFormat:@"%@\n", line];
        [self.outputView scrollRangeToVisible:NSMakeRange(self.outputView.text.length, 0)];
    });
}

- (void)clearLog {
    self.outputView.text = @"";
    [NFCForgeTheme hapticLight];
}

- (void)showFullJSON {
    if (self.lastRawJSON.length > 0) {
        self.outputView.text = self.lastRawJSON;
        [self.outputView scrollRangeToVisible:NSMakeRange(0, 0)];
        [NFCForgeTheme hapticLight];
    }
}

- (void)refreshTelemetry {
    [NFCForgeTheme hapticLight];
    [self appendLog:@"[刷新] 正在读取主/副 NFC 芯片遥测与 NFCForgeNFCD 扩展状态…"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *info = [[NFCForgeClient sharedClient] collectHardwareTelemetry:YES];
        id safe = [NFCForgeClient sanitizeForJSON:info];
        NSData *json = [NSJSONSerialization isValidJSONObject:safe]
            ? [NSJSONSerialization dataWithJSONObject:safe options:NSJSONWritingPrettyPrinted error:nil]
            : nil;
        NSString *txt = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : [safe description];
        self.lastRawJSON = txt ?: @"";

        NSDictionary *prim = [info[@"primary"] isKindOfClass:[NSDictionary class]] ? info[@"primary"] : @{};
        NSDictionary *pci  = [prim[@"controllerInfo"] isKindOfClass:[NSDictionary class]] ? prim[@"controllerInfo"] : @{};
        NSDictionary *ms   = [info[@"magsafe"] isKindOfClass:[NSDictionary class]] ? info[@"magsafe"] : @{};
        NSDictionary *msInfo = [ms[@"info"] isKindOfClass:[NSDictionary class]] ? ms[@"info"] : @{};
        NSDictionary *msCtrl = [msInfo[@"Controller"] isKindOfClass:[NSDictionary class]] ? msInfo[@"Controller"] : @{};
        NSDictionary *ext  = [info[@"extension"] isKindOfClass:[NSDictionary class]] ? info[@"extension"] : @{};
        NSDictionary *extD = [ext[@"data"] isKindOfClass:[NSDictionary class]] ? ext[@"data"] : @{};

        dispatch_async(dispatch_get_main_queue(), ^{
            NSNumber *temp = prim[@"temperatureC"];
            NSString *pVal = temp ? [NSString stringWithFormat:@"%.1f °C", temp.doubleValue] : @"在线";
            NSString *pDet = [NSString stringWithFormat:@"%@ · FW %@", pci[@"siliconName"] ?: @"0x000c", pci[@"firmwareVersion"] ?: @"-"];
            [self.primaryTile setValue:pVal detail:pDet tint:[NFCForgeTheme accentBlue]];

            NSString *msSil = msCtrl[@"siliconName"] ?: @"未知";
            NSString *msDet = [NSString stringWithFormat:@"FW %@ · Rev %@", msCtrl[@"firmwareVersion"] ?: @"-", msCtrl[@"firmwareRevision"] ?: @"-"];
            [self.magsafeTile setValue:[NSString stringWithFormat:@"在线 (%@)", msSil] detail:msDet tint:[NFCForgeTheme accentPurple]];

            BOOL extOK = [ext[@"ok"] boolValue];
            BOOL cometOK = [extD[@"cometHandleReady"] boolValue];
            [self.extTile setValue:(extOK ? @"已连接" : @"未响应")
                            detail:(extOK ? [NSString stringWithFormat:@"PID %@ · Comet %@", extD[@"pid"] ?: @"-", cometOK ? @"就绪" : @"待机"] : (ext[@"error"] ?: @""))
                              tint:(extOK ? [NFCForgeTheme accentEmerald] : [NFCForgeTheme accentCoral])];

            NSString *routeStr = [extD[@"currentRouting"] isKindOfClass:[NSString class]] ? extD[@"currentRouting"] : @"";
            BOOL expYes = [routeStr containsString:@"express=yes"];
            [self.routingTile setValue:(expYes ? @"快捷刷卡正常" : @"自定义 / 空闲")
                                detail:(routeStr.length ? routeStr : @"等待读取路由")
                                  tint:(expYes ? [NFCForgeTheme accentEmerald] : [NFCForgeTheme accentAmber])];

            NSInteger radioSt = [prim[@"radioState"] integerValue];
            NSDictionary *flash = [prim[@"flashWriteCounters"] isKindOfClass:[NSDictionary class]] ? prim[@"flashWriteCounters"] : @{};
            id fwCnt = flash[@"NFCC Write Counters"] ?: @0;
            [self.radioTile setValue:(radioSt == 1 ? @"射频已开启" : @"射频关闭")
                              detail:[NSString stringWithFormat:@"闪存写入 %@ 次", fwCnt]
                                tint:(radioSt == 1 ? [NFCForgeTheme accentCyan] : [NFCForgeTheme accentCoral])];

            BOOL aemulo = [extD[@"aemuloDetected"] boolValue];
            [self.coexistTile setValue:(aemulo ? @"Aemulo 护盾激活" : @"独立运行")
                                detail:(aemulo ? @"已拦截 iOS17 空指针冲突" : @"无第三方 nfcd 冲突")
                                  tint:[NFCForgeTheme accentEmerald]];

            [self appendLog:[NSString stringWithFormat:@"[完成] 主芯片 %.1f°C | 副芯片 %@ | 扩展 %@ | 点击“查看完整硬件 JSON”可看全量信息",
                             temp ? temp.doubleValue : 0.0, msSil, extOK ? @"OK" : @"FAIL"]];
        });
    });
}

- (void)runMagSafeProbe {
    [NFCForgeTheme hapticMedium];
    [self appendLog:@"[MagSafe 探测] 请将 MagSafe 保护壳 / 卡包 / 外接电池吸附在手机背面中央…"];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] probeMagSafeAccessoryWithProgress:^(NSString *step) {
        [weakSelf appendLog:[NSString stringWithFormat:@"• %@", step]];
    } completion:^(NFCForgeTagEntry *entry, NSDictionary *details, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) {
                [NFCForgeTheme hapticError];
                [weakSelf appendLog:[NSString stringWithFormat:@"[MagSafe 探测失败] %@", err.localizedDescription]];
            } else if (entry) {
                [NFCForgeTheme hapticSuccess];
                [weakSelf appendLog:[NSString stringWithFormat:@"\n=== MagSafe 配件探测结果 ===\n%@", entry.parsedSummary ?: entry.name]];
                if (entry.memoryBlocks.count > 0) {
                    NSArray *ks = [entry.memoryBlocks.allKeys sortedArrayUsingSelector:@selector(compare:)];
                    for (NSString *k in ks) {
                        [weakSelf appendLog:[NSString stringWithFormat:@"  %@: %@", k, entry.memoryBlocks[k]]];
                    }
                }
            }
        });
    }];
}

- (void)toggleFieldDetect {
    UIButtonConfiguration *cfg = self.fieldBtn.configuration;
    if (self.fieldActive) {
        [[NFCForgeClient sharedClient] stopFieldDetect];
        self.fieldActive = NO;
        cfg.baseBackgroundColor = [NFCForgeTheme accentCyan];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"场强 / ECP 嗅探" attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold]}];
        self.fieldBtn.configuration = cfg;
        [NFCForgeTheme hapticLight];
        [self appendLog:@"[已停止场强与 ECP 嗅探]"];
        return;
    }
    self.fieldActive = YES;
    cfg.baseBackgroundColor = [NFCForgeTheme accentCoral];
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"停止嗅探" attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold]}];
    self.fieldBtn.configuration = cfg;
    self.outputView.text = @"[场强 / ECP 嗅探已开启] 请靠近闸机、POS 机或外部读卡器…\n";
    [NFCForgeTheme hapticMedium];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] startFieldDetectUnfiltered:YES onEvent:^(NSString *summary, BOOL present) {
        if (present) [NFCForgeTheme hapticLight];
        [weakSelf appendLog:[NSString stringWithFormat:@"[%@] %@", present ? @"检测到射频场" : @"空闲", summary]];
    } onError:^(NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.fieldActive = NO;
            UIButtonConfiguration *c2 = weakSelf.fieldBtn.configuration;
            c2.baseBackgroundColor = [NFCForgeTheme accentCyan];
            c2.attributedTitle = [[NSAttributedString alloc] initWithString:@"场强 / ECP 嗅探" attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold]}];
            weakSelf.fieldBtn.configuration = c2;
            [NFCForgeTheme hapticError];
            [weakSelf appendLog:[NSString stringWithFormat:@"[错误] %@", err.localizedDescription]];
        });
    }];
}

- (void)toggleCW {
    NFCForgeAntenna ant = (self.antennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    BOOL next = !self.cwActive;
    [NFCForgeTheme hapticMedium];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] setContinuousWave:next frequencySweep:self.sweepSwitch.isOn antenna:ant completion:^(BOOL ok, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                weakSelf.cwActive = next;
                UIButtonConfiguration *cfg = weakSelf.cwBtn.configuration;
                cfg.baseBackgroundColor = next ? [NFCForgeTheme accentCoral] : [NFCForgeTheme accentPurple];
                cfg.attributedTitle = [[NSAttributedString alloc] initWithString:(next ? @"关闭连续波" : @"13.56MHz 连续波")
                                                                      attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold]}];
                weakSelf.cwBtn.configuration = cfg;
                [NFCForgeTheme hapticSuccess];
                [weakSelf appendLog:[NSString stringWithFormat:@"[CW] 13.56MHz 连续波%@（%@）成功",
                                     next ? @"开启" : @"关闭", ant == NFCForgeAntennaMagSafe ? @"MagSafe" : @"顶部主天线"]];
            } else {
                [NFCForgeTheme hapticError];
                [weakSelf appendLog:[NSString stringWithFormat:@"[CW 失败] %@", err.localizedDescription ?: @"固件不支持"]];
            }
        });
    }];
}

- (void)runSelfTest {
    [NFCForgeTheme hapticMedium];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] callExtensionAction:kNFCForgeActAntennaSelfTest target:[self targetName] params:nil completion:^(NSDictionary *resp) {
        BOOL ok = [resp[kNFCForgeRespOK] boolValue];
        if (ok) [NFCForgeTheme hapticSuccess]; else [NFCForgeTheme hapticError];
        [weakSelf appendLog:[NSString stringWithFormat:@"[天线自检 %@] status=%@ data=%@",
                             [weakSelf targetName], resp[kNFCForgeRespStatusCode], resp[kNFCForgeRespData] ?: resp[kNFCForgeRespError]]];
    }];
}

- (void)restartDiscovery {
    [NFCForgeTheme hapticLight];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] callExtensionAction:kNFCForgeActRestartDiscovery target:[self targetName] params:nil completion:^(NSDictionary *resp) {
        [weakSelf appendLog:[NSString stringWithFormat:@"[重启轮询 %@] ok=%@ status=%@",
                             [weakSelf targetName], resp[kNFCForgeRespOK], resp[kNFCForgeRespStatusCode]]];
    }];
}

- (void)toggleChipscope {
    self.chipscopeOn = !self.chipscopeOn;
    [NFCForgeTheme hapticLight];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] callExtensionAction:kNFCForgeActSetChipscope
                                                target:[self targetName]
                                                params:@{@"enabled": @(self.chipscopeOn)}
                                            completion:^(NSDictionary *resp) {
        [weakSelf appendLog:[NSString stringWithFormat:@"[ChipScope -> %@] ok=%@ status=%@",
                             weakSelf.chipscopeOn ? @"开启" : @"关闭", resp[kNFCForgeRespOK], resp[kNFCForgeRespStatusCode]]];
    }];
}

- (void)applyRFGain {
    [self.view endEditing:YES];
    NSString *hex = self.rfGainField.text ?: @"";
    [NFCForgeTheme hapticLight];
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] callExtensionAction:kNFCForgeActSetRFGain
                                                target:[self targetName]
                                                params:@{@"gainHex": hex}
                                            completion:^(NSDictionary *resp) {
        [weakSelf appendLog:[NSString stringWithFormat:@"[RF 增益 %@] %@", [weakSelf targetName], resp]];
    }];
}

@end
