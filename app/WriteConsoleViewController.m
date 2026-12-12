#import "WriteConsoleViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgeClient.h"
#import "NFCForgeCore.h"

@interface WriteConsoleViewController ()
@property (nonatomic, strong) UISegmentedControl *ndefTypeSeg;
@property (nonatomic, strong) UITextField *ndefInput1;
@property (nonatomic, strong) UITextField *ndefInput2;
@property (nonatomic, strong) UISwitch *formatSwitch;
@property (nonatomic, strong) UISegmentedControl *apduAntennaSeg;
@property (nonatomic, strong) UISwitch *apduFrameRFSwitch;
@property (nonatomic, strong) UITextView *apduInputView;
@property (nonatomic, strong) UITextView *outputView;
@end

@implementation WriteConsoleViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"写入与指令";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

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

    // Card 1: NDEF Tag Writer
    UIStackView *ndefStack = [[UIStackView alloc] init];
    ndefStack.axis = UILayoutConstraintAxisVertical;
    ndefStack.spacing = 10;

    self.ndefTypeSeg = [[UISegmentedControl alloc] initWithItems:@[@"网址 URI", @"纯文本", @"Wi-Fi 配网", @"原始 Hex"]];
    self.ndefTypeSeg.selectedSegmentIndex = 0;
    [self.ndefTypeSeg addTarget:self action:@selector(ndefTypeChanged) forControlEvents:UIControlEventValueChanged];

    self.ndefInput1 = [NFCForgeTheme makeStyledTextField:@"https://example.com" monospace:NO];
    self.ndefInput2 = [NFCForgeTheme makeStyledTextField:@"可选参数（文本语言码或 Wi-Fi 密码）" monospace:NO];
    self.ndefInput2.hidden = YES;

    UIStackView *fmtRow = [NFCForgeTheme makeSwitchRowWithTitle:@"写入前先格式化 NDEF"
                                                       subtitle:@"空白 NTAG / Type 2 / Type 4 标签建议开启"
                                                      switchOut:&_formatSwitch];
    UIButton *writeBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"贴卡写入 NDEF"
                                                          iconName:@"arrow.down.doc.fill"
                                                             color:[NFCForgeTheme accentEmerald]
                                                            target:self
                                                            action:@selector(writeNDEF)];

    [ndefStack addArrangedSubview:self.ndefTypeSeg];
    [ndefStack addArrangedSubview:self.ndefInput1];
    [ndefStack addArrangedSubview:self.ndefInput2];
    [ndefStack addArrangedSubview:fmtRow];
    [ndefStack addArrangedSubview:writeBtn];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"NDEF 标签写入"
                                                           iconName:@"square.and.pencil"
                                                               tint:[NFCForgeTheme accentEmerald]
                                                        contentView:ndefStack]];

    // Card 2: Unfiltered Raw APDU / FrameRF Console
    UIStackView *apduStack = [[UIStackView alloc] init];
    apduStack.axis = UILayoutConstraintAxisVertical;
    apduStack.spacing = 10;

    self.apduAntennaSeg = [[UISegmentedControl alloc] initWithItems:@[@"顶部主天线 (Stockholm)", @"背部 MagSafe 线圈"]];
    self.apduAntennaSeg.selectedSegmentIndex = 0;

    UIStackView *rfRow = [NFCForgeTheme makeSwitchRowWithTitle:@"启用 Frame RF 原始帧"
                                                      subtitle:@"绕过 ISO-DEP 分层，直接收发底层 ISO 14443-3 帧"
                                                     switchOut:&_apduFrameRFSwitch];

    UIScrollView *chipScroll = [[UIScrollView alloc] init];
    chipScroll.showsHorizontalScrollIndicator = NO;
    UIStackView *presets = [[UIStackView alloc] init];
    presets.axis = UILayoutConstraintAxisHorizontal;
    presets.spacing = 8;
    presets.translatesAutoresizingMaskIntoConstraints = NO;
    [chipScroll addSubview:presets];
    [NSLayoutConstraint activateConstraints:@[
        [presets.topAnchor constraintEqualToAnchor:chipScroll.topAnchor],
        [presets.leadingAnchor constraintEqualToAnchor:chipScroll.leadingAnchor],
        [presets.trailingAnchor constraintEqualToAnchor:chipScroll.trailingAnchor],
        [presets.bottomAnchor constraintEqualToAnchor:chipScroll.bottomAnchor],
        [presets.heightAnchor constraintEqualToAnchor:chipScroll.heightAnchor],
        [chipScroll.heightAnchor constraintEqualToConstant:34],
    ]];

    [presets addArrangedSubview:[self makePresetChip:@"PPSE 支付目录" cmd:@"00A404000E325041592E5359532E444446303100"]];
    [presets addArrangedSubview:[self makePresetChip:@"NDEF 应用" cmd:@"00A4040007D276000085010100"]];
    [presets addArrangedSubview:[self makePresetChip:@"NTAG 版本" cmd:@"60"]];
    [presets addArrangedSubview:[self makePresetChip:@"ISO15693 信息" cmd:@"022B"]];
    [presets addArrangedSubview:[self makePresetChip:@"FeliCa 轮询" cmd:@"0600FFFF0100"]];

    self.apduInputView = [[UITextView alloc] init];
    self.apduInputView.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
    self.apduInputView.backgroundColor = [UIColor tertiarySystemGroupedBackgroundColor];
    self.apduInputView.textColor = [UIColor labelColor];
    self.apduInputView.layer.cornerRadius = 12;
    self.apduInputView.layer.cornerCurve = kCACornerCurveContinuous;
    self.apduInputView.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.apduInputView.text = @"00A4040007D276000085010100";
    self.apduInputView.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.apduInputView.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.apduInputView.heightAnchor constraintEqualToConstant:78].active = YES;

    UIButton *txBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"贴卡收发无过滤指令（每行一条）"
                                                       iconName:@"paperplane.fill"
                                                          color:[NFCForgeTheme accentBlue]
                                                         target:self
                                                         action:@selector(runTransceive)];

    [apduStack addArrangedSubview:self.apduAntennaSeg];
    [apduStack addArrangedSubview:rfRow];
    [apduStack addArrangedSubview:chipScroll];
    [apduStack addArrangedSubview:self.apduInputView];
    [apduStack addArrangedSubview:txBtn];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"无过滤 APDU / 原始帧终端"
                                                           iconName:@"bolt.horizontal.circle.fill"
                                                               tint:[NFCForgeTheme accentBlue]
                                                        contentView:apduStack]];

    // Card 3: Output Console
    UIStackView *outStack = [[UIStackView alloc] init];
    outStack.axis = UILayoutConstraintAxisVertical;
    outStack.spacing = 8;

    self.outputView = [NFCForgeTheme makeConsoleTextViewWithPlaceholder:@"收发结果、SW 状态字与写入回执将显示在这里。" height:210];
    UIButton *copyBtn = [NFCForgeTheme makeChipButtonWithTitle:@"复制输出" color:[NFCForgeTheme accentCyan] target:self action:@selector(copyOutput)];
    UIButton *clrBtn  = [NFCForgeTheme makeChipButtonWithTitle:@"清空" color:[UIColor systemGrayColor] target:self action:@selector(clearOutput)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[[UIView new], copyBtn, clrBtn]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.spacing = 8;

    [outStack addArrangedSubview:self.outputView];
    [outStack addArrangedSubview:bar];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"交互终端输出"
                                                           iconName:@"terminal.fill"
                                                               tint:[NFCForgeTheme accentCyan]
                                                        contentView:outStack]];
}

- (UIButton *)makePresetChip:(NSString *)title cmd:(NSString *)hex {
    UIButton *b = [NFCForgeTheme makeChipButtonWithTitle:title color:[NFCForgeTheme accentBlue] target:self action:@selector(presetTapped:)];
    b.accessibilityHint = hex;
    return b;
}

- (void)presetTapped:(UIButton *)sender {
    [NFCForgeTheme hapticLight];
    if (sender.accessibilityHint.length > 0) {
        self.apduInputView.text = sender.accessibilityHint;
    }
}

- (void)copyOutput {
    [UIPasteboard generalPasteboard].string = self.outputView.text ?: @"";
    [NFCForgeTheme hapticSuccess];
}

- (void)clearOutput {
    self.outputView.text = @"";
    [NFCForgeTheme hapticLight];
}

- (void)ndefTypeChanged {
    [NFCForgeTheme hapticLight];
    switch (self.ndefTypeSeg.selectedSegmentIndex) {
        case 0:
            self.ndefInput1.placeholder = @"https://example.com";
            self.ndefInput1.autocapitalizationType = UITextAutocapitalizationTypeNone;
            self.ndefInput2.hidden = YES;
            break;
        case 1:
            self.ndefInput1.placeholder = @"输入要写入的纯文本内容";
            self.ndefInput1.autocapitalizationType = UITextAutocapitalizationTypeNone;
            self.ndefInput2.placeholder = @"语言码（默认 zh）";
            self.ndefInput2.hidden = NO;
            break;
        case 2:
            self.ndefInput1.placeholder = @"Wi-Fi 名称 (SSID)";
            self.ndefInput1.autocapitalizationType = UITextAutocapitalizationTypeNone;
            self.ndefInput2.placeholder = @"Wi-Fi 密码（留空表示开放网络）";
            self.ndefInput2.hidden = NO;
            break;
        case 3:
            self.ndefInput1.placeholder = @"原始 NDEF 十六进制（如 D101055504...）";
            self.ndefInput1.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
            self.ndefInput2.hidden = YES;
            break;
        default: break;
    }
}

- (void)writeNDEF {
    [self.view endEditing:YES];
    NSString *v1 = self.ndefInput1.text ?: @"";
    NSString *v2 = self.ndefInput2.text ?: @"";
    uint8_t buf[4096];
    int len = -1;
    NSData *payload = nil;

    switch (self.ndefTypeSeg.selectedSegmentIndex) {
        case 0: len = nfc_ndef_encode_uri(v1.UTF8String, buf, sizeof(buf)); break;
        case 1: len = nfc_ndef_encode_text(v1.UTF8String, v2.length ? v2.UTF8String : "zh", buf, sizeof(buf)); break;
        case 2: len = nfc_ndef_encode_wifi(v1.UTF8String, v2.UTF8String, v2.length ? 0x0020 : 0x0001, v2.length ? 0x0008 : 0x0001, buf, sizeof(buf)); break;
        case 3: payload = [NFCForgeClient dataFromHexString:v1]; break;
        default: break;
    }
    if (!payload && len > 0) payload = [NSData dataWithBytes:buf length:(NSUInteger)len];
    if (!payload.length) {
        [NFCForgeTheme hapticError];
        self.outputView.text = @"[错误] NDEF 输入无效，请检查内容或十六进制格式。";
        return;
    }

    [NFCForgeTheme hapticMedium];
    self.outputView.text = [NSString stringWithFormat:@"[就绪] 已编码 %lu 字节 NDEF：\n%@\n\n请将可写 NFC 标签贴靠手机顶部主天线…",
                            (unsigned long)payload.length, [NFCForgeClient hexStringFromData:payload spaced:YES]];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] writeNDEFData:payload
                                     formatFirst:self.formatSwitch.isOn
                                        lockCard:NO
                                      completion:^(BOOL ok, NFCForgeTagEntry *tag, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [NFCForgeTheme hapticSuccess];
                weakSelf.outputView.text = [NSString stringWithFormat:@"[写入成功]\nUID：%@\n协议：%@",
                                            [NFCForgeTheme formatSpacedHex:tag.uidHex],
                                            [NFCForgeTheme chineseTechNameForEntry:tag]];
            } else {
                [NFCForgeTheme hapticError];
                weakSelf.outputView.text = [NSString stringWithFormat:@"[写入失败] %@", err.localizedDescription ?: @"未知错误"];
            }
        });
    }];
}

- (void)runTransceive {
    [self.view endEditing:YES];
    NSArray<NSString *> *lines = [self.apduInputView.text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray<NSData *> *cmds = [NSMutableArray array];
    for (NSString *ln in lines) {
        NSString *t = [ln stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length == 0) continue;
        NSData *d = [NFCForgeClient dataFromHexString:t];
        if (!d.length) {
            [NFCForgeTheme hapticError];
            self.outputView.text = [NSString stringWithFormat:@"[错误] 非法十六进制指令：%@", t];
            return;
        }
        [cmds addObject:d];
    }
    if (cmds.count == 0) return;

    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = (self.apduAntennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    opts.enableFrameRF = self.apduFrameRFSwitch.isOn;
    opts.enableExtendedPolling = self.apduFrameRFSwitch.isOn;

    [NFCForgeTheme hapticMedium];
    self.outputView.text = [NSString stringWithFormat:@"[等待贴卡] 已装填 %lu 条指令，请将卡片贴靠%@…",
                            (unsigned long)cmds.count,
                            opts.antenna == NFCForgeAntennaMagSafe ? @"背部 MagSafe 线圈" : @"顶部主天线"];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] transceiveCommands:cmds options:opts completion:^(NFCForgeTagEntry *tag, NSArray<NSDictionary *> *exchanges, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) {
                [NFCForgeTheme hapticError];
                weakSelf.outputView.text = [NSString stringWithFormat:@"[收发失败] %@", err.localizedDescription];
                return;
            }
            [NFCForgeTheme hapticSuccess];
            NSMutableString *out = [NSMutableString stringWithFormat:@"[连接成功] %@ | UID: %@\n\n",
                                    [NFCForgeTheme chineseTechNameForEntry:tag],
                                    [NFCForgeTheme formatSpacedHex:tag.uidHex]];
            for (NSDictionary *ex in exchanges) {
                [out appendFormat:@">> TX: %@\n", ex[@"tx"]];
                if (ex[@"rx"]) {
                    [out appendFormat:@"<< RX: %@\n", ex[@"rx"]];
                    if (ex[@"sw"]) [out appendFormat:@"   SW = %@ (%@)\n", ex[@"sw"], ex[@"swDesc"]];
                } else {
                    [out appendFormat:@"!! 错误: %@\n", ex[@"error"]];
                }
                [out appendString:@"\n"];
            }
            weakSelf.outputView.text = out;
        });
    }];
}

@end
