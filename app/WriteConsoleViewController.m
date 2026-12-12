#import "WriteConsoleViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgeClient.h"
#import "NFCForgeCore.h"
#import "NFCForgeVault.h"

@interface WriteConsoleViewController ()
@property (nonatomic, strong) UISegmentedControl *ndefTypeSeg;
@property (nonatomic, strong) UITextField *ndefInput1;
@property (nonatomic, strong) UITextField *ndefInput2;
@property (nonatomic, strong) UISwitch *formatSwitch;
@property (nonatomic, strong) UISegmentedControl *apduAntennaSeg;
@property (nonatomic, strong) UISwitch *apduFrameRFSwitch;
@property (nonatomic, strong) UITextView *apduInputView;
@property (nonatomic, strong) UITextField *ntagPwdField;
@property (nonatomic, strong) UITextField *ntagCurPwdField;
@property (nonatomic, strong) UITextField *ntagPackField;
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

    [presets addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"📜 脚本库" color:[NFCForgeTheme accentPurple] target:self action:@selector(pickAPDUScript)]];
    [presets addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"保存脚本" color:[NFCForgeTheme accentEmerald] target:self action:@selector(saveCurrentScript)]];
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
    self.apduInputView.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:nil action:@selector(resignFirstResponder)];
    [self.apduInputView.heightAnchor constraintEqualToConstant:78].active = YES;

    UIStackView *apduBtns = [[UIStackView alloc] init];
    apduBtns.axis = UILayoutConstraintAxisHorizontal;
    apduBtns.spacing = 10;
    apduBtns.distribution = UIStackViewDistributionFillEqually;

    UIButton *txBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"收发指令"
                                                       iconName:@"paperplane.fill"
                                                          color:[NFCForgeTheme accentBlue]
                                                         target:self
                                                         action:@selector(runTransceive)];
    UIButton *aidBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"AID 枚举扫描"
                                                        iconName:@"magnifyingglass.circle.fill"
                                                           color:[NFCForgeTheme accentPurple]
                                                          target:self
                                                          action:@selector(runAIDEnumeration)];
    [apduBtns addArrangedSubview:txBtn];
    [apduBtns addArrangedSubview:aidBtn];

    [apduStack addArrangedSubview:self.apduAntennaSeg];
    [apduStack addArrangedSubview:rfRow];
    [apduStack addArrangedSubview:chipScroll];
    [apduStack addArrangedSubview:self.apduInputView];
    [apduStack addArrangedSubview:apduBtns];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"无过滤 APDU 终端与 AID 全量枚举"
                                                           iconName:@"bolt.horizontal.circle.fill"
                                                               tint:[NFCForgeTheme accentBlue]
                                                        contentView:apduStack]];

    // Card 2.5: NTAG21x Password Tool (PWD_AUTH / Set / Clear)
    UIStackView *pwdStack = [[UIStackView alloc] init];
    pwdStack.axis = UILayoutConstraintAxisVertical;
    pwdStack.spacing = 9;
    self.ntagPwdField = [NFCForgeTheme makeStyledTextField:@"目标 4 字节密码（8 位 Hex，如 12345678）" monospace:YES];
    self.ntagCurPwdField = [NFCForgeTheme makeStyledTextField:@"当前密码（若卡片已设密则填写，否则留空）" monospace:YES];
    self.ntagPackField = [NFCForgeTheme makeStyledTextField:@"2 字节 PACK（可选，默认 0000，如 AB12）" monospace:YES];
    UIStackView *pwdBtns = [[UIStackView alloc] init];
    pwdBtns.axis = UILayoutConstraintAxisHorizontal;
    pwdBtns.distribution = UIStackViewDistributionFillEqually;
    pwdBtns.spacing = 8;
    [pwdBtns addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"验证密码" color:[NFCForgeTheme accentBlue] target:self action:@selector(runNTAGAuth)]];
    [pwdBtns addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"设置加密" color:[NFCForgeTheme accentAmber] target:self action:@selector(runNTAGSetPwd)]];
    [pwdBtns addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"清除密码" color:[NFCForgeTheme accentCoral] target:self action:@selector(runNTAGClearPwd)]];
    [pwdStack addArrangedSubview:self.ntagPwdField];
    [pwdStack addArrangedSubview:self.ntagCurPwdField];
    [pwdStack addArrangedSubview:self.ntagPackField];
    [pwdStack addArrangedSubview:pwdBtns];
    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"NTAG213 / 215 / 216 密码工具"
                                                           iconName:@"lock.shield.fill"
                                                               tint:[NFCForgeTheme accentAmber]
                                                        contentView:pwdStack]];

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

- (void)pickAPDUScript {
    [self.view endEditing:YES];
    NSArray<NSDictionary<NSString *, NSString *> *> *scripts = [[NFCForgeVault sharedVault] allAPDUScripts];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"APDU 常用脚本库"
                                                                message:@"选择一个脚本自动填入终端"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *item in scripts) {
        NSString *nm = item[@"name"] ?: @"未命名";
        NSString *cmds = item[@"commands"] ?: @"";
        [ac addAction:[UIAlertAction actionWithTitle:nm style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self.apduInputView.text = cmds;
            [NFCForgeTheme hapticLight];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)saveCurrentScript {
    [self.view endEditing:YES];
    NSString *cmds = [self.apduInputView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!cmds.length) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"保存为常用 APDU 脚本"
                                                                message:@"输入脚本名称："
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"例如：公司校园卡查余额"; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *nm = ac.textFields.firstObject.text;
        if (nm.length > 0) {
            [[NFCForgeVault sharedVault] saveAPDUScriptWithName:nm commands:cmds error:nil];
            self.outputView.text = [NSString stringWithFormat:@"[已保存脚本] %@\n", nm];
            [NFCForgeTheme hapticSuccess];
        }
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runAIDEnumeration {
    [self.view endEditing:YES];
    NFCForgeAntenna ant = (self.apduAntennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    [NFCForgeTheme hapticMedium];
    self.outputView.text = @"[AID 枚举扫描] 请贴靠任意 ISO 7816-4 智能卡（将依次探测 35+ 常见支付/交通/证件/FIDO/GP AID）…\n";
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] enumerateAIDsWithAntenna:ant progress:^(NSString *step) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.outputView.text = [weakSelf.outputView.text stringByAppendingFormat:@"• %@\n", step];
        });
    } completion:^(NFCForgeTagEntry *tag, NSArray<NSDictionary<NSString *, NSString *> *> *hits, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) {
                [NFCForgeTheme hapticError];
                weakSelf.outputView.text = [weakSelf.outputView.text stringByAppendingFormat:@"\n[失败] %@\n", err.localizedDescription];
            } else {
                [NFCForgeTheme hapticSuccess];
                weakSelf.outputView.text = [weakSelf.outputView.text stringByAppendingFormat:@"\n=== 扫描完成：UID=%@，共命中 %lu 个应用 ===\n",
                                            tag.uidHex ?: @"-", (unsigned long)hits.count];
            }
        });
    }];
}

- (void)runNTAGPwdActionAuthOnly:(BOOL)authOnly isClear:(BOOL)isClear {
    [self.view endEditing:YES];
    NSData *pwd = [NFCForgeClient dataFromHexString:self.ntagPwdField.text ?: @""];
    NSData *cur = [NFCForgeClient dataFromHexString:self.ntagCurPwdField.text ?: @""];
    NSData *pack = [NFCForgeClient dataFromHexString:self.ntagPackField.text ?: @""];
    if (!isClear && pwd.length != 4) {
        [NFCForgeTheme hapticError];
        self.outputView.text = @"[错误] 请在目标密码框输入 4 字节（8 位十六进制，例如 12345678）。";
        return;
    }
    NFCForgeAntenna ant = (self.apduAntennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    [NFCForgeTheme hapticMedium];
    self.outputView.text = authOnly ? @"[NTAG 密码验证] 请贴靠 NTAG213/215/216 标签…"
                                    : (isClear ? @"[清除 NTAG 密码保护] 请贴靠目标标签…" : @"[设置 NTAG 密码保护] 请贴靠目标标签…");
    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] ntagPasswordWithPassword:pwd
                                                       pack:(pack.length == 2 ? pack : nil)
                                                  auth0Page:0x04
                                            currentPassword:(cur.length == 4 ? cur : nil)
                                                 isAuthOnly:authOnly
                                                    isClear:isClear
                                                    antenna:ant
                                                 completion:^(BOOL ok, NSString *summary, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [NFCForgeTheme hapticSuccess];
                weakSelf.outputView.text = summary;
            } else {
                [NFCForgeTheme hapticError];
                weakSelf.outputView.text = [NSString stringWithFormat:@"[失败] %@", err.localizedDescription ?: summary];
            }
        });
    }];
}

- (void)runNTAGAuth     { [self runNTAGPwdActionAuthOnly:YES isClear:NO]; }
- (void)runNTAGSetPwd   { [self runNTAGPwdActionAuthOnly:NO isClear:NO]; }
- (void)runNTAGClearPwd { [self runNTAGPwdActionAuthOnly:NO isClear:YES]; }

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
