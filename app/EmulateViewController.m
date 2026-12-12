#import "EmulateViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgeClient.h"
#import "NFCForgeCore.h"
#import "NFCForgeVault.h"
#include <stdlib.h>

@interface EmulateViewController ()
@property (nonatomic, strong) NFCForgeCardVisualView *liveCard;
@property (nonatomic, strong) UISegmentedControl *modeSeg;
@property (nonatomic, strong) UITextField *field1;
@property (nonatomic, strong) UITextField *field2;
@property (nonatomic, strong) UITextField *field3;
@property (nonatomic, strong) UILabel *switchTitleLabel;
@property (nonatomic, strong) UILabel *switchSubLabel;
@property (nonatomic, strong) UISwitch *modeSwitch;
@property (nonatomic, strong) UIView *rulesCard;
@property (nonatomic, strong) UITextView *rulesView;
@property (nonatomic, strong) UIButton *startStopBtn;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, strong) UISegmentedControl *timerSeg;
@property (nonatomic, strong, nullable) NSTimer *autoStopTimer;
@property (nonatomic) NSInteger remainingSeconds;
@property (nonatomic, strong, nullable) NFCForgeTagEntry *pendingEntry;
@property (nonatomic) BOOL pendingAutoStart;
@property (nonatomic) NSInteger pendingAutoStopSeconds;
@property (nonatomic, copy, nullable) NSString *loadedCardName;
@property (nonatomic) BOOL emulating;
@end

@implementation EmulateViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"卡模拟";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"从卡包导入"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(pickFromVault)];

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

    // 1. Aemulo-style Live Emulation Card Preview
    self.liveCard = [[NFCForgeCardVisualView alloc] init];
    [root addArrangedSubview:self.liveCard];

    // 2. Mode selector
    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"NDEF 标签", @"HCE 主机卡", @"Listen A", @"Listen B/F"]];
    self.modeSeg.selectedSegmentIndex = 2; // Default to NCI Listen A (most iconic jailbreak feature)
    [self.modeSeg addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [root addArrangedSubview:self.modeSeg];

    // 3. Parameters Section Card
    UIStackView *paramStack = [[UIStackView alloc] init];
    paramStack.axis = UILayoutConstraintAxisVertical;
    paramStack.spacing = 10;

    self.field1 = [NFCForgeTheme makeStyledTextField:@"Type A UID (4 / 7 / 10 字节十六进制)" monospace:YES];
    self.field2 = [NFCForgeTheme makeStyledTextField:@"附加参数（可选）" monospace:YES];
    self.field3 = [NFCForgeTheme makeStyledTextField:@"FeliCa PMm 尾部（可选 6 字节）" monospace:YES];
    [self.field1 addTarget:self action:@selector(updateLiveCardPreview) forControlEvents:UIControlEventEditingChanged];
    [self.field2 addTarget:self action:@selector(updateLiveCardPreview) forControlEvents:UIControlEventEditingChanged];

    // Quick preset chips
    UIStackView *chips = [[UIStackView alloc] init];
    chips.axis = UILayoutConstraintAxisHorizontal;
    chips.spacing = 8;
    chips.distribution = UIStackViewDistributionFillEqually;
    [chips addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"随机 7B UID" color:[NFCForgeTheme accentBlue] target:self action:@selector(fillRandomUID7)]];
    [chips addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"随机 4B UID" color:[NFCForgeTheme accentPurple] target:self action:@selector(fillRandomUID4)]];
    [chips addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"FeliCa 88B4" color:[NFCForgeTheme accentAmber] target:self action:@selector(fillFeliCaPreset)]];
    [chips addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"快捷指令链接" color:[NFCForgeTheme accentEmerald] target:self action:@selector(copyShortcutURL)]];

    // Auto-stop timer selector (restores Apple Wallet automatically after N seconds)
    UILabel *tLbl = [[UILabel alloc] init];
    tLbl.text = @"自动停止倒计时（停止后自动恢复 Apple 钱包）";
    tLbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    tLbl.textColor = [UIColor secondaryLabelColor];
    self.timerSeg = [[UISegmentedControl alloc] initWithItems:@[@"不限时", @"15 秒", @"30 秒", @"60 秒"]];
    self.timerSeg.selectedSegmentIndex = 2; // Default 30s safe auto-restore!

    // Context switch row
    UIStackView *swRow = [[UIStackView alloc] init];
    swRow.axis = UILayoutConstraintAxisHorizontal;
    swRow.alignment = UIStackViewAlignmentCenter;
    swRow.spacing = 10;
    UIStackView *swTxt = [[UIStackView alloc] init];
    swTxt.axis = UILayoutConstraintAxisVertical;
    swTxt.spacing = 2;
    self.switchTitleLabel = [[UILabel alloc] init];
    self.switchTitleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.switchSubLabel = [[UILabel alloc] init];
    self.switchSubLabel.font = [UIFont systemFontOfSize:11.5];
    self.switchSubLabel.textColor = [UIColor secondaryLabelColor];
    [swTxt addArrangedSubview:self.switchTitleLabel];
    [swTxt addArrangedSubview:self.switchSubLabel];
    self.modeSwitch = [[UISwitch alloc] init];
    self.modeSwitch.onTintColor = [NFCForgeTheme accentAmber];
    [self.modeSwitch addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [swRow addArrangedSubview:swTxt];
    [swRow addArrangedSubview:self.modeSwitch];

    [paramStack addArrangedSubview:self.field1];
    [paramStack addArrangedSubview:self.field2];
    [paramStack addArrangedSubview:self.field3];
    [paramStack addArrangedSubview:chips];
    [paramStack addArrangedSubview:swRow];
    [paramStack addArrangedSubview:tLbl];
    [paramStack addArrangedSubview:self.timerSeg];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"模拟参数配置"
                                                           iconName:@"slider.horizontal.3"
                                                               tint:[NFCForgeTheme accentAmber]
                                                        contentView:paramStack]];

    // 4. HCE APDU Auto-Responder Rules Card
    self.rulesView = [[UITextView alloc] init];
    self.rulesView.font = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.rulesView.backgroundColor = [UIColor tertiarySystemGroupedBackgroundColor];
    self.rulesView.textColor = [UIColor labelColor];
    self.rulesView.layer.cornerRadius = 12;
    self.rulesView.layer.cornerCurve = kCACornerCurveContinuous;
    self.rulesView.textContainerInset = UIEdgeInsetsMake(8, 10, 8, 10);
    self.rulesView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.rulesView.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.rulesView.text = @"00A40400=9000\n80CA=4E4643464F5247459000";
    [self.rulesView.heightAnchor constraintEqualToConstant:78].active = YES;

    self.rulesCard = [NFCForgeTheme makeSectionCardWithTitle:@"HCE APDU 自动应答规则（前缀=响应）"
                                                    iconName:@"arrow.left.arrow.right.circle.fill"
                                                        tint:[NFCForgeTheme accentPurple]
                                                 contentView:self.rulesView];
    [root addArrangedSubview:self.rulesCard];

    // 5. Big Start / Stop Button
    self.startStopBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"开始卡模拟"
                                                         iconName:@"wave.3.forward.circle.fill"
                                                            color:[NFCForgeTheme accentAmber]
                                                           target:self
                                                           action:@selector(toggleEmulation)];
    [root addArrangedSubview:self.startStopBtn];

    // 6. Emulation Traffic Console
    UIStackView *logStack = [[UIStackView alloc] init];
    logStack.axis = UILayoutConstraintAxisVertical;
    logStack.spacing = 8;
    self.logView = [NFCForgeTheme makeConsoleTextViewWithPlaceholder:@"模拟启动后，NCI 返回状态与外部读卡器发来的实时 APDU 将显示在这里。" height:180];
    UIButton *clrBtn = [NFCForgeTheme makeChipButtonWithTitle:@"清空日志" color:[UIColor systemGrayColor] target:self action:@selector(clearLogs)];
    UIStackView *logBar = [[UIStackView alloc] initWithArrangedSubviews:@[[UIView new], clrBtn]];
    logBar.axis = UILayoutConstraintAxisHorizontal;
    [logStack addArrangedSubview:self.logView];
    [logStack addArrangedSubview:logBar];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"实时空口与 NCI 日志"
                                                           iconName:@"terminal.fill"
                                                               tint:[NFCForgeTheme accentCyan]
                                                        contentView:logStack]];

    self.field1.text = @"04112233445566";
    [self modeChanged];

    if (self.pendingEntry) {
        NFCForgeTagEntry *e = self.pendingEntry;
        BOOL autoGo = self.pendingAutoStart;
        NSInteger secs = self.pendingAutoStopSeconds;
        self.pendingEntry = nil;
        self.pendingAutoStart = NO;
        [self applyTagEntry:e];
        if (autoGo) {
            [self selectTimerSeconds:secs];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!self.emulating) [self toggleEmulation];
            });
        }
    }
}

- (void)selectTimerSeconds:(NSInteger)secs {
    if (secs <= 0) self.timerSeg.selectedSegmentIndex = 0;
    else if (secs <= 15) self.timerSeg.selectedSegmentIndex = 1;
    else if (secs <= 30) self.timerSeg.selectedSegmentIndex = 2;
    else self.timerSeg.selectedSegmentIndex = 3;
}

- (NSInteger)selectedTimerSeconds {
    switch (self.timerSeg.selectedSegmentIndex) {
        case 1: return 15;
        case 2: return 30;
        case 3: return 60;
        default: return 0;
    }
}

- (void)preloadTagEntryForEmulation:(NFCForgeTagEntry *)entry {
    if (!self.isViewLoaded) {
        self.pendingEntry = entry;
        self.pendingAutoStart = NO;
        return;
    }
    [self applyTagEntry:entry];
}

- (void)preloadAndStartEmulationForEntry:(NFCForgeTagEntry *)entry autoStopSeconds:(NSInteger)seconds {
    if (!self.isViewLoaded) {
        self.pendingEntry = entry;
        self.pendingAutoStart = YES;
        self.pendingAutoStopSeconds = seconds;
        return;
    }
    if (self.emulating) [self toggleEmulation];
    [self applyTagEntry:entry];
    [self selectTimerSeconds:seconds];
    [self toggleEmulation];
}

- (void)copyShortcutURL {
    NSInteger secs = [self selectedTimerSeconds];
    NSString *urlStr = nil;
    if (self.loadedCardName.length > 0) {
        NSString *enc = [self.loadedCardName stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        urlStr = [NSString stringWithFormat:@"nfcforge://emulate?name=%@&seconds=%ld", enc, (long)(secs ?: 30)];
    } else {
        NSString *uid = self.field1.text.length ? self.field1.text : @"04112233445566";
        urlStr = [NSString stringWithFormat:@"nfcforge://emulate?uid=%@&seconds=%ld", uid, (long)(secs ?: 30)];
    }
    [UIPasteboard generalPasteboard].string = urlStr;
    [NFCForgeTheme hapticSuccess];
    [self appendLog:[NSString stringWithFormat:@"[已复制快捷指令链接] %@（可在 iOS 快捷指令用「打开 URL」一键触发）", urlStr]];
}

- (void)stopAutoTimer {
    [self.autoStopTimer invalidate];
    self.autoStopTimer = nil;
    self.remainingSeconds = 0;
}

- (void)startAutoTimerIfNeeded {
    [self stopAutoTimer];
    NSInteger secs = [self selectedTimerSeconds];
    if (secs <= 0) return;
    self.remainingSeconds = secs;
    self.liveCard.statusText = [NSString stringWithFormat:@"模拟中 · %lds", (long)self.remainingSeconds];
    __weak typeof(self) weakSelf = self;
    self.autoStopTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        if (!weakSelf || !weakSelf.emulating) { [t invalidate]; return; }
        weakSelf.remainingSeconds--;
        if (weakSelf.remainingSeconds <= 0) {
            [weakSelf appendLog:@"[倒计时结束，自动停止模拟并恢复 Apple 钱包]"];
            [weakSelf toggleEmulation];
        } else {
            weakSelf.liveCard.statusText = [NSString stringWithFormat:@"模拟中 · %lds", (long)weakSelf.remainingSeconds];
        }
    }];
}

- (void)applyTagEntry:(NFCForgeTagEntry *)e {
    if (!e) return;
    if (e.ndefRawHex.length > 0 && e.uidHex.length == 0) {
        self.modeSeg.selectedSegmentIndex = 0;
        [self modeChanged];
        self.field2.text = e.ndefRawHex;
    } else if (e.technology == 2 && e.pupiHex.length == 8) {
        self.modeSeg.selectedSegmentIndex = 3;
        self.modeSwitch.on = NO;
        [self modeChanged];
        self.field1.text = e.pupiHex;
        self.field2.text = e.appDataHex ?: @"";
    } else if (e.technology == 4 && e.idmHex.length == 16) {
        self.modeSeg.selectedSegmentIndex = 3;
        self.modeSwitch.on = YES;
        [self modeChanged];
        self.field1.text = e.idmHex;
        self.field2.text = e.systemCodeHex.length ? e.systemCodeHex : @"88B4";
        self.field3.text = e.pmmHex.length >= 12 ? [e.pmmHex substringFromIndex:e.pmmHex.length - 12] : @"";
    } else {
        self.modeSeg.selectedSegmentIndex = 2;
        [self modeChanged];
        self.field1.text = e.uidHex.length ? e.uidHex : @"04112233445566";
    }
    self.loadedCardName = e.name;
    self.liveCard.cardTitle = e.name.length ? [NSString stringWithFormat:@"模拟 · %@", e.name] : @"自定义卡模拟";
    [self updateLiveCardPreview];
    [NFCForgeTheme hapticLight];
}

- (void)modeChanged {
    NSInteger idx = self.modeSeg.selectedSegmentIndex;
    self.field2.hidden = NO;
    self.field3.hidden = YES;
    self.rulesCard.hidden = (idx == 0);

    switch (idx) {
        case 0: // NDEF Type 4
            self.field1.autocapitalizationType = UITextAutocapitalizationTypeNone;
            self.field1.placeholder = @"网址（如 https://example.com）或纯文本";
            self.field2.placeholder = @"或直接填原始 NDEF 十六进制（优先使用）";
            self.switchTitleLabel.text = @"允许外部读卡器写入";
            self.switchSubLabel.text = @"开启后，其他手机/读卡器可向该模拟标签写入 NDEF";
            self.modeSwitch.superview.hidden = NO;
            break;
        case 1: // ISO-DEP HCE
            self.field1.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
            self.field1.placeholder = @"默认响应的 AID（如 F0010203040506）";
            self.field2.placeholder = @"可选 ECP 广播帧（十六进制）";
            self.modeSwitch.superview.hidden = YES;
            break;
        case 2: // NCI Listen A
            self.field1.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
            self.field1.placeholder = @"ISO 14443-A UID（4 / 7 / 10 字节十六进制）";
            self.field2.hidden = YES;
            self.modeSwitch.superview.hidden = YES;
            break;
        case 3: // NCI Listen B / F
            self.field1.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
            self.modeSwitch.superview.hidden = NO;
            self.switchTitleLabel.text = @"切换为 FeliCa (Type F) 监听模式";
            self.switchSubLabel.text = @"关闭：ISO 14443-B (PUPI) · 开启：FeliCa (IDm + SysCode)";
            if (self.modeSwitch.isOn) {
                self.field1.placeholder = @"FeliCa IDm（8 字节，如 0102030405060708）";
                self.field2.placeholder = @"System Code（2 字节，如 88B4 或 FFFF）";
                self.field3.hidden = NO;
                self.field3.placeholder = @"PMm 尾部（可选 6 字节十六进制）";
            } else {
                self.field1.placeholder = @"Type B PUPI（4 字节，如 11223344）";
                self.field2.placeholder = @"Application Data（可选 4 字节）";
                self.field3.hidden = YES;
            }
            break;
        default: break;
    }
    [self updateLiveCardPreview];
}

- (void)updateLiveCardPreview {
    NSInteger idx = self.modeSeg.selectedSegmentIndex;
    NSString *v1 = self.field1.text.length ? self.field1.text : @"";
    self.liveCard.antennaBadge = @"顶部主天线";

    if (idx == 0) {
        [self.liveCard applyStyle:NFCForgeCardStyleISOA animated:YES];
        self.liveCard.cardTitle = @"Type 4 NDEF 模拟标签";
        self.liveCard.cardSubtitle = self.modeSwitch.isOn ? @"可读写模式 · ISO 7816-4 NDEF" : @"只读模式 · ISO 7816-4 NDEF";
        self.liveCard.primaryIDText = v1.length ? v1 : @"https://apple.com";
        self.liveCard.protocolBadge = @"Type 4 NDEF";
    } else if (idx == 1) {
        [self.liveCard applyStyle:NFCForgeCardStyleEmulate animated:YES];
        self.liveCard.cardTitle = @"ISO-DEP 主机卡模拟 (HCE)";
        self.liveCard.cardSubtitle = @"可编程 APDU 自动应答 · 支持自定义 ECP";
        self.liveCard.primaryIDText = v1.length ? [NFCForgeTheme formatSpacedHex:v1] : @"F0 01 02 03 04 05 06";
        self.liveCard.protocolBadge = @"ISO-DEP HCE";
    } else if (idx == 2) {
        [self.liveCard applyStyle:NFCForgeCardStyleMifare animated:YES];
        self.liveCard.cardTitle = @"NCI Listen-A 门禁/UID 模拟";
        self.liveCard.cardSubtitle = @"通过 NFCForgeNFCD 底层配置 Comet NFCID1";
        self.liveCard.primaryIDText = [NFCForgeTheme formatSpacedHex:(v1.length ? v1 : @"04112233445566")];
        self.liveCard.protocolBadge = @"NCI Listen A";
    } else if (self.modeSwitch.isOn) {
        [self.liveCard applyStyle:NFCForgeCardStyleFeliCa animated:YES];
        self.liveCard.cardTitle = @"NCI Listen-F (FeliCa) 模拟";
        NSString *sc = self.field2.text.length ? self.field2.text.uppercaseString : @"88B4";
        self.liveCard.cardSubtitle = [NSString stringWithFormat:@"System Code: %@ · NFCForgeNFCD 底层配置", sc];
        self.liveCard.primaryIDText = [NFCForgeTheme formatSpacedHex:(v1.length ? v1 : @"0102030405060708")];
        self.liveCard.protocolBadge = @"NCI Listen F";
    } else {
        [self.liveCard applyStyle:NFCForgeCardStyleISOB animated:YES];
        self.liveCard.cardTitle = @"NCI Listen-B (ISO 14443-B) 模拟";
        self.liveCard.cardSubtitle = @"通过 NFCForgeNFCD 底层配置 PUPI / AppData";
        self.liveCard.primaryIDText = [NFCForgeTheme formatSpacedHex:(v1.length ? v1 : @"11223344")];
        self.liveCard.protocolBadge = @"NCI Listen B";
    }
    self.liveCard.statusText = self.emulating ? @"正在发射模拟信号" : @"准备就绪";
    self.liveCard.activePulse = self.emulating;
}

- (void)fillRandomUID7 {
    [NFCForgeTheme hapticLight];
    self.modeSeg.selectedSegmentIndex = 2;
    [self modeChanged];
    uint8_t b[7];
    b[0] = 0x04;
    for (int i = 1; i < 7; i++) b[i] = (uint8_t)arc4random_uniform(256);
    self.field1.text = [NSString stringWithFormat:@"%02X%02X%02X%02X%02X%02X%02X", b[0], b[1], b[2], b[3], b[4], b[5], b[6]];
    [self updateLiveCardPreview];
}

- (void)fillRandomUID4 {
    [NFCForgeTheme hapticLight];
    self.modeSeg.selectedSegmentIndex = 2;
    [self modeChanged];
    uint8_t b[4];
    for (int i = 0; i < 4; i++) b[i] = (uint8_t)arc4random_uniform(256);
    if (b[0] == 0x08) b[0] = 0x18; // avoid random-UID marker
    self.field1.text = [NSString stringWithFormat:@"%02X%02X%02X%02X", b[0], b[1], b[2], b[3]];
    [self updateLiveCardPreview];
}

- (void)fillFeliCaPreset {
    [NFCForgeTheme hapticLight];
    self.modeSeg.selectedSegmentIndex = 3;
    self.modeSwitch.on = YES;
    [self modeChanged];
    self.field1.text = @"0102030405060708";
    self.field2.text = @"88B4";
    self.field3.text = @"";
    [self updateLiveCardPreview];
}

- (void)clearLogs {
    self.logView.text = @"";
    [NFCForgeTheme hapticLight];
}

- (void)appendLog:(NSString *)line {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.logView.text = [self.logView.text stringByAppendingFormat:@"%@\n", line];
        NSRange end = NSMakeRange(self.logView.text.length, 0);
        [self.logView scrollRangeToVisible:end];
    });
}

- (NSDictionary<NSString *, NSString *> *)parseRules {
    NSMutableDictionary<NSString *, NSString *> *rules = [NSMutableDictionary dictionary];
    for (NSString *ln in [self.rulesView.text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSArray *kv = [ln componentsSeparatedByString:@"="];
        if (kv.count == 2) {
            NSString *k = [kv[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *v = [kv[1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (k.length && v.length) rules[k] = v;
        }
    }
    return rules;
}

- (void)pickFromVault {
    NSArray<NFCForgeTagEntry *> *entries = [[NFCForgeVault sharedVault] allEntries];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"从卡包导入卡片参数"
                                                                   message:entries.count ? @"选择一张已保存的卡片自动填入 UID / PUPI / IDm" : @"卡包还是空的，请先去“卡包”页扫描并保存卡片"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NFCForgeTagEntry *e in entries) {
        NSString *idStr = e.uidHex.length ? e.uidHex : (e.idmHex.length ? e.idmHex : (e.pupiHex ?: @"-"));
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@  (%@)", e.name, idStr]
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) {
            [self applyTagEntry:e];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)updateButtonState {
    UIButtonConfiguration *cfg = self.startStopBtn.configuration;
    if (self.emulating) {
        cfg.baseBackgroundColor = [NFCForgeTheme accentCoral];
        cfg.image = [UIImage systemImageNamed:@"stop.circle.fill"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"停止卡模拟"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold]}];
    } else {
        cfg.baseBackgroundColor = [NFCForgeTheme accentAmber];
        cfg.image = [UIImage systemImageNamed:@"wave.3.forward.circle.fill"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"开始卡模拟"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold]}];
    }
    self.startStopBtn.configuration = cfg;
    [self updateLiveCardPreview];
}

- (void)toggleEmulation {
    [self.view endEditing:YES];
    if (self.emulating) {
        [self stopAutoTimer];
        [[NFCForgeClient sharedClient] stopEmulation];
        self.emulating = NO;
        [self updateButtonState];
        [NFCForgeTheme hapticLight];
        [self appendLog:@"[已停止卡模拟，系统钱包路由已自动恢复]"];
        return;
    }

    self.logView.text = @"";
    self.emulating = YES;
    [self updateButtonState];
    [NFCForgeTheme hapticMedium];

    __weak typeof(self) weakSelf = self;
    void (^onDone)(BOOL, NSError *) = ^(BOOL started, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (started) {
                [NFCForgeTheme hapticSuccess];
                [weakSelf startAutoTimerIfNeeded];
            } else {
                [weakSelf stopAutoTimer];
                weakSelf.emulating = NO;
                [weakSelf updateButtonState];
                [NFCForgeTheme hapticError];
                [weakSelf appendLog:[NSString stringWithFormat:@"[错误] %@", err.localizedDescription ?: @"模拟启动失败"]];
            }
        });
    };

    NSInteger mode = self.modeSeg.selectedSegmentIndex;
    if (mode == 0) {
        NSData *ndef = nil;
        if (self.field2.text.length > 0) {
            ndef = [NFCForgeClient dataFromHexString:self.field2.text];
        } else {
            NSString *txt = self.field1.text.length ? self.field1.text : @"https://apple.com";
            uint8_t buf[4096];
            int len = [txt containsString:@"://"] ? nfc_ndef_encode_uri(txt.UTF8String, buf, sizeof(buf))
                                                  : nfc_ndef_encode_text(txt.UTF8String, "zh", buf, sizeof(buf));
            if (len > 0) ndef = [NSData dataWithBytes:buf length:(NSUInteger)len];
        }
        if (!ndef.length) {
            onDone(NO, [NSError errorWithDomain:@"NFCForge" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无效的 NDEF 数据"}]);
            return;
        }
        [[NFCForgeClient sharedClient] startNDEFEmulationWithRawData:ndef
                                                            writable:self.modeSwitch.isOn
                                                               onLog:^(NSString *l) { [weakSelf appendLog:l]; }
                                                          completion:onDone];
    } else if (mode == 1) {
        NSData *ecp = self.field2.text.length ? [NFCForgeClient dataFromHexString:self.field2.text] : nil;
        [[NFCForgeClient sharedClient] startHCEEmulationWithRules:[self parseRules]
                                                       defaultAID:self.field1.text.length ? self.field1.text : nil
                                                        customECP:ecp
                                                            onLog:^(NSString *l) { [weakSelf appendLog:l]; }
                                                       completion:onDone];
    } else if (mode == 2) {
        NSString *rawUID = self.field1.text.length ? self.field1.text : @"04112233445566";
        NSString *cleanUID = [[[[rawUID stringByReplacingOccurrencesOfString:@" " withString:@""]
                                stringByReplacingOccurrencesOfString:@":" withString:@""]
                               stringByReplacingOccurrencesOfString:@"-" withString:@""] uppercaseString];
        NSData *uidBytes = [NFCForgeClient dataFromHexString:cleanUID];
        if (!uidBytes.length || (uidBytes.length != 4 && uidBytes.length != 7 && uidBytes.length != 10)) {
            self.emulating = NO;
            [self updateButtonState];
            [NFCForgeTheme hapticError];
            NSString *msg = [NSString stringWithFormat:
                             @"ISO 14443-A 硬件只支持 4、7 或 10 字节卡号（8/14/20 位十六进制）。\n当前输入为 %lu 字节：%@",
                             (unsigned long)uidBytes.length, cleanUID.length ? cleanUID : @"空"];
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Type A 卡号长度不符"
                                                                        message:msg
                                                                 preferredStyle:UIAlertControllerStyleActionSheet];
            if (uidBytes.length > 7 && cleanUID.length >= 14) {
                NSString *uid7 = [cleanUID substringToIndex:14];
                [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"取前 7 字节模拟 (%@)", uid7]
                                                       style:UIAlertActionStyleDefault
                                                     handler:^(UIAlertAction *a) {
                    self.field1.text = uid7;
                    [self updateLiveCardPreview];
                    [self toggleEmulation];
                }]];
            }
            if (uidBytes.length > 4 && cleanUID.length >= 8) {
                NSString *uid4 = [cleanUID substringToIndex:8];
                [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"取前 4 字节模拟 (%@)", uid4]
                                                       style:UIAlertActionStyleDefault
                                                     handler:^(UIAlertAction *a) {
                    self.field1.text = uid4;
                    [self updateLiveCardPreview];
                    [self toggleEmulation];
                }]];
            }
            [ac addAction:[UIAlertAction actionWithTitle:@"取消并手动修改" style:UIAlertActionStyleCancel handler:nil]];
            [self appendLog:[NSString stringWithFormat:@"[提示] %@", msg]];
            [self presentViewController:ac animated:YES completion:nil];
            return;
        }
        self.field1.text = cleanUID;
        NSDictionary *p = @{@"uid": cleanUID};
        [[NFCForgeClient sharedClient] startExtendedListenEmulationWithType:@"a"
                                                                     params:p
                                                                   hceRules:[self parseRules]
                                                                      onLog:^(NSString *l) { [weakSelf appendLog:l]; }
                                                                 completion:onDone];
    } else {
        BOOL isF = self.modeSwitch.isOn;
        NSMutableDictionary *p = [NSMutableDictionary dictionary];
        if (isF) {
            p[@"idm"] = self.field1.text.length ? self.field1.text : @"0102030405060708";
            if (self.field2.text.length) p[@"sysCode"] = self.field2.text;
            if (self.field3.text.length) p[@"pmmTail"] = self.field3.text;
        } else {
            p[@"pupi"] = self.field1.text.length ? self.field1.text : @"11223344";
            if (self.field2.text.length) p[@"appData"] = self.field2.text;
        }
        [[NFCForgeClient sharedClient] startExtendedListenEmulationWithType:(isF ? @"f" : @"b")
                                                                     params:p
                                                                   hceRules:[self parseRules]
                                                                      onLog:^(NSString *l) { [weakSelf appendLog:l]; }
                                                                 completion:onDone];
    }
}

@end
