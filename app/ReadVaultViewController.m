#import "ReadVaultViewController.h"
#import "EmulateViewController.h"
#import "MRZScannerViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgeClient.h"
#import "NFCForgeVault.h"
#import "NFCForgeInterop.h"
#import "NFCForgePassportCore.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Custom Aemulo-style Mini Card Cell

@interface NFCForgeVaultCardCell : UITableViewCell
@property (nonatomic, strong) NFCForgeGradientView *cardContainer;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *uidLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *antBadge;
- (void)configureWithEntry:(NFCForgeTagEntry *)entry;
@end

@implementation NFCForgeVaultCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _cardContainer = [[NFCForgeGradientView alloc] init];
        _cardContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _cardContainer.layer.cornerRadius = 16;
        _cardContainer.layer.cornerCurve = kCACornerCurveContinuous;
        _cardContainer.layer.masksToBounds = YES;
        _cardContainer.layer.borderWidth = 0.6;
        _cardContainer.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.18].CGColor;
        [self.contentView addSubview:_cardContainer];

        UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
        _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"creditcard.fill" withConfiguration:sym]];
        _iconView.tintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.92];
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _uidLabel = [[UILabel alloc] init];
        _uidLabel.font = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightSemibold];
        _uidLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.90];
        _uidLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _metaLabel = [[UILabel alloc] init];
        _metaLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
        _metaLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.75];
        _metaLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _antBadge = [[UILabel alloc] init];
        _antBadge.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        _antBadge.textColor = [UIColor whiteColor];
        _antBadge.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.25];
        _antBadge.layer.cornerRadius = 8;
        _antBadge.layer.masksToBounds = YES;
        _antBadge.translatesAutoresizingMaskIntoConstraints = NO;

        [_cardContainer addSubview:_iconView];
        [_cardContainer addSubview:_nameLabel];
        [_cardContainer addSubview:_uidLabel];
        [_cardContainer addSubview:_metaLabel];
        [_cardContainer addSubview:_antBadge];

        [NSLayoutConstraint activateConstraints:@[
            [_cardContainer.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:5],
            [_cardContainer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_cardContainer.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_cardContainer.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-5],
            [_cardContainer.heightAnchor constraintEqualToConstant:78],

            [_iconView.leadingAnchor constraintEqualToAnchor:_cardContainer.leadingAnchor constant:14],
            [_iconView.centerYAnchor constraintEqualToAnchor:_cardContainer.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:28],

            [_nameLabel.topAnchor constraintEqualToAnchor:_cardContainer.topAnchor constant:12],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:12],
            [_nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_antBadge.leadingAnchor constant:-8],

            [_antBadge.centerYAnchor constraintEqualToAnchor:_nameLabel.centerYAnchor],
            [_antBadge.trailingAnchor constraintEqualToAnchor:_cardContainer.trailingAnchor constant:-12],
            [_antBadge.heightAnchor constraintEqualToConstant:19],

            [_uidLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:4],
            [_uidLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_uidLabel.trailingAnchor constraintEqualToAnchor:_cardContainer.trailingAnchor constant:-12],

            [_metaLabel.topAnchor constraintEqualToAnchor:_uidLabel.bottomAnchor constant:2],
            [_metaLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_metaLabel.trailingAnchor constraintEqualToAnchor:_cardContainer.trailingAnchor constant:-12],
        ]];
    }
    return self;
}

- (void)configureWithEntry:(NFCForgeTagEntry *)entry {
    NFCForgeCardStyle st = [NFCForgeTheme cardStyleForEntry:entry];
    [self.cardContainer setGradientColors:[NFCForgeTheme gradientColorsForStyle:st] animated:NO];

    UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
    self.iconView.image = [UIImage systemImageNamed:[NFCForgeTheme symbolNameForEntry:entry] withConfiguration:sym];

    self.nameLabel.text = entry.name.length ? entry.name : @"未命名卡片";
    NSString *rawId = entry.uidHex.length ? entry.uidHex : (entry.idmHex.length ? entry.idmHex : entry.pupiHex);
    self.uidLabel.text = [NFCForgeTheme formatSpacedHex:rawId];
    self.metaLabel.text = entry.parsedHeadline.length ? entry.parsedHeadline : [NFCForgeTheme chineseCategoryBadgeForEntry:entry];
    self.antBadge.text = [entry.antenna isEqualToString:@"magsafe"] ? @"  MagSafe  " : @"  主天线  ";
}

@end

#pragma mark - Native MRZ Input Sheet (ICAO 9303 BAC)

@interface NFCForgeMRZSheetController : UIViewController <UITextFieldDelegate>
@property (nonatomic, copy) void (^onSubmit)(NSString *docNo, NSString *dob, NSString *exp);
@property (nonatomic, strong) UITextView *mrzPasteView;
@property (nonatomic, strong) UITextField *docField;
@property (nonatomic, strong) UITextField *dobField;
@property (nonatomic, strong) UITextField *expField;
@property (nonatomic, strong) UILabel *hintLabel;
@end

@implementation NFCForgeMRZSheetController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"电子护照 / 通行证 MRZ 解锁";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(cancelTap)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    dismissTap.cancelsTouchesInView = NO;
    [scroll addGestureRecognizer:dismissTap];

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
        [root.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:14],
        [root.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [root.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [root.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32],
    ]];

    // Section 0: Camera OCR MRZ Scanner (AVFoundation + Vision)
    UIButton *camBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"相机实时扫描机读码 (MRZ OCR)"
                                                        iconName:@"camera.viewfinder"
                                                           color:[NFCForgeTheme accentBlue]
                                                          target:self
                                                          action:@selector(openCameraMRZ)];
    [root addArrangedSubview:camBtn];

    // Section 1: Manual 3-tuple fields
    UIStackView *fStack = [[UIStackView alloc] init];
    fStack.axis = UILayoutConstraintAxisVertical;
    fStack.spacing = 10;

    self.docField = [NFCForgeTheme makeStyledTextField:@"证件号码（如 E12345678 / C12345678）" monospace:YES];
    self.docField.delegate = self;
    self.docField.returnKeyType = UIReturnKeyNext;
    self.docField.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:self action:@selector(dismissKeyboard)];
    self.dobField = [NFCForgeTheme makeStyledTextField:@"出生日期 YYMMDD（如 950101）" monospace:YES];
    self.dobField.delegate = self;
    self.dobField.keyboardType = UIKeyboardTypeNumberPad;
    self.dobField.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:self action:@selector(dismissKeyboard)];
    self.expField = [NFCForgeTheme makeStyledTextField:@"有效期至 YYMMDD（如 320520）" monospace:YES];
    self.expField.delegate = self;
    self.expField.keyboardType = UIKeyboardTypeNumberPad;
    self.expField.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:self action:@selector(dismissKeyboard)];

    [fStack addArrangedSubview:self.docField];
    [fStack addArrangedSubview:self.dobField];
    [fStack addArrangedSubview:self.expField];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"方式一：输入证件三要素（BAC 密钥）"
                                                           iconName:@"person.text.rectangle.fill"
                                                               tint:[NFCForgeTheme accentNavy]
                                                        contentView:fStack]];

    // Section 2: Quick MRZ paste parser
    UIStackView *mStack = [[UIStackView alloc] init];
    mStack.axis = UILayoutConstraintAxisVertical;
    mStack.spacing = 8;

    self.mrzPasteView = [[UITextView alloc] init];
    self.mrzPasteView.backgroundColor = [UIColor tertiarySystemGroupedBackgroundColor];
    self.mrzPasteView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightMedium];
    self.mrzPasteView.textColor = [UIColor labelColor];
    self.mrzPasteView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.mrzPasteView.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.mrzPasteView.layer.cornerRadius = 12;
    self.mrzPasteView.layer.cornerCurve = kCACornerCurveContinuous;
    self.mrzPasteView.layer.borderWidth = 0.5;
    self.mrzPasteView.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4].CGColor;
    self.mrzPasteView.textContainerInset = UIEdgeInsetsMake(8, 10, 8, 10);
    self.mrzPasteView.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:self action:@selector(dismissKeyboard)];
    [self.mrzPasteView.heightAnchor constraintEqualToConstant:72].active = YES;

    UIStackView *mBtns = [[UIStackView alloc] init];
    mBtns.axis = UILayoutConstraintAxisHorizontal;
    mBtns.spacing = 8;
    mBtns.distribution = UIStackViewDistributionFillEqually;
    [mBtns addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"从剪贴板解析 MRZ" color:[NFCForgeTheme accentBlue] target:self action:@selector(parseClipboardMRZ)]];
    [mBtns addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"解析上方机读码" color:[NFCForgeTheme accentEmerald] target:self action:@selector(parseTextViewMRZ)]];

    [mStack addArrangedSubview:self.mrzPasteView];
    [mStack addArrangedSubview:mBtns];
    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"方式二：粘贴护照 / 通行证底部机读码 (TD3 / TD1)"
                                                           iconName:@"doc.text.viewfinder"
                                                               tint:[NFCForgeTheme accentBlue]
                                                        contentView:mStack]];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.hintLabel.textColor = [UIColor secondaryLabelColor];
    self.hintLabel.numberOfLines = 0;
    self.hintLabel.text = @"说明：电子护照 / 电子往来港澳通行证芯片受 ICAO 9303 BAC 加密保护，仅在本地派生会话密钥读取 DG1 身份信息、DG2 证件照及 DG11/DG12，不会上传任何数据。读卡时请将证件封底或资料页紧贴手机天线保持 2~4 秒。";
    [root addArrangedSubview:self.hintLabel];

    UIButton *goBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"开始 BAC 认证并读取"
                                                       iconName:@"lock.open.fill"
                                                          color:[NFCForgeTheme accentNavy]
                                                         target:self
                                                         action:@selector(submitTap)];
    [root addArrangedSubview:goBtn];
}

- (void)openCameraMRZ {
    [self.view endEditing:YES];
    MRZScannerViewController *cam = [[MRZScannerViewController alloc] init];
    __weak typeof(self) weakSelf = self;
    cam.onMRZRecognized = ^(NSString *docNo, NSString *dob, NSString *exp, NSString *rawLines) {
        weakSelf.docField.text = docNo;
        weakSelf.dobField.text = dob;
        weakSelf.expField.text = exp;
        weakSelf.mrzPasteView.text = rawLines;
        weakSelf.hintLabel.textColor = [NFCForgeTheme accentEmerald];
        weakSelf.hintLabel.text = [NSString stringWithFormat:@"相机已识别 MRZ：证件号 %@ · 出生 %@ · 有效 %@（点下方按钮立即读取）", docNo, dob, exp];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cam];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.docField) {
        [self.dobField becomeFirstResponder];
    } else if (textField == self.dobField) {
        [self.expField becomeFirstResponder];
    } else {
        [textField resignFirstResponder];
    }
    return YES;
}

- (void)cancelTap {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (BOOL)applyMRZString:(NSString *)raw {
    if (!raw.length) return NO;
    char d[32] = {0}, b[16] = {0}, e[16] = {0};
    if (nfc_icao_parse_mrz_input(raw.UTF8String, d, sizeof(d), b, sizeof(b), e, sizeof(e))) {
        self.docField.text = @(d);
        self.dobField.text = @(b);
        self.expField.text = @(e);
        self.hintLabel.textColor = [NFCForgeTheme accentEmerald];
        self.hintLabel.text = [NSString stringWithFormat:@"已解析 MRZ：证件号 %s · 出生 %s · 有效期 %s", d, b, e];
        [NFCForgeTheme hapticSuccess];
        return YES;
    }
    self.hintLabel.textColor = [NFCForgeTheme accentCoral];
    self.hintLabel.text = @"未能从文本中识别有效的 TD3/TD1 机读码，请确认粘贴了包含证件号与日期的机读行，或直接手动填写三要素。";
    [NFCForgeTheme hapticError];
    return NO;
}

- (void)parseClipboardMRZ {
    [self.view endEditing:YES];
    NSString *clip = [UIPasteboard generalPasteboard].string ?: @"";
    self.mrzPasteView.text = clip;
    [self applyMRZString:clip];
}

- (void)parseTextViewMRZ {
    [self.view endEditing:YES];
    [self applyMRZString:self.mrzPasteView.text ?: @""];
}

- (void)submitTap {
    [self.view endEditing:YES];
    NSString *doc = [[self.docField.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    NSString *dob = [self.dobField.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *exp = [self.expField.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ((!doc.length || dob.length != 6 || exp.length != 6) && self.mrzPasteView.text.length > 0) {
        if ([self applyMRZString:self.mrzPasteView.text]) {
            doc = self.docField.text;
            dob = self.dobField.text;
            exp = self.expField.text;
        }
    }
    if (!doc.length || dob.length != 6 || exp.length != 6) {
        self.hintLabel.textColor = [NFCForgeTheme accentCoral];
        self.hintLabel.text = @"请完整输入：证件号码、6 位出生日期 (YYMMDD) 和 6 位有效期 (YYMMDD)。";
        [NFCForgeTheme hapticError];
        return;
    }
    void (^cb)(NSString *, NSString *, NSString *) = self.onSubmit;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(doc, dob, exp);
    }];
}

@end

#pragma mark - Native Card Cloner Sheet (CUID/FUID MIFARE, NTAG/Ultralight, ISO 15693)

@interface NFCForgeCloneSheetController : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) NFCForgeTagEntry *sourceEntry;
@property (nonatomic) NFCForgeAntenna initialAntenna;
@property (nonatomic, strong) UISegmentedControl *modeSeg;
@property (nonatomic, strong) UITextField *uidOverrideField;
@property (nonatomic, strong) UISwitch *writeUIDSwitch;
@property (nonatomic, strong) UISwitch *writeDataSwitch;
@property (nonatomic, strong) UISwitch *writeTrailersSwitch;
@property (nonatomic, strong) UIButton *cloneBtn;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic) BOOL cloning;
@end

@implementation NFCForgeCloneSheetController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"复制卡 / 写入白卡";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTap)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    [scroll addGestureRecognizer:tap];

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
        [root.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:14],
        [root.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [root.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [root.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32],
    ]];

    // 1. Source card summary
    NFCForgeTagEntry *src = self.sourceEntry;
    NSString *srcInfo = [NSString stringWithFormat:
                         @"源卡名称：%@\n协议：%@\nUID：%@  |  ATQA：%@  SAK：%@\n已转储数据：%lu 块/页%@",
                         src.name ?: @"未命名",
                         [NFCForgeTheme chineseTechNameForEntry:src],
                         [NFCForgeTheme formatSpacedHex:src.uidHex],
                         src.atqaHex ?: @"-", src.sakHex ?: @"-",
                         (unsigned long)src.memoryBlocks.count,
                         src.memoryBlocks.count == 0 ? @"（当前仅克隆 UID；如需克隆全扇区数据，请先用「MIFARE 读取」或开启「读取存储页」扫描源卡）" : @""];
    UILabel *srcLbl = [[UILabel alloc] init];
    srcLbl.text = srcInfo;
    srcLbl.font = [UIFont systemFontOfSize:13];
    srcLbl.textColor = [UIColor labelColor];
    srcLbl.numberOfLines = 0;
    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"源卡片信息"
                                                           iconName:@"doc.on.doc.fill"
                                                               tint:[NFCForgeTheme accentBlue]
                                                        contentView:srcLbl]];

    // 2. Target blank card options
    UIStackView *optStack = [[UIStackView alloc] init];
    optStack.axis = UILayoutConstraintAxisVertical;
    optStack.spacing = 11;

    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"CUID/FUID (M1)", @"NTAG / UL", @"ISO 15693"]];
    if (src.technology == 8 || src.technology == 16) self.modeSeg.selectedSegmentIndex = 2;
    else if (src.tagType == 1 || src.tagType == 14) self.modeSeg.selectedSegmentIndex = 1;
    else self.modeSeg.selectedSegmentIndex = 0;
    [self.modeSeg addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [optStack addArrangedSubview:self.modeSeg];

    self.uidOverrideField = [NFCForgeTheme makeStyledTextField:@"目标 UID（CUID 为 8 位十六进制 / NTAG 为 14 位）" monospace:YES];
    self.uidOverrideField.delegate = self;
    self.uidOverrideField.text = src.uidHex ?: @"";
    [optStack addArrangedSubview:self.uidOverrideField];

    [optStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"写入 Block 0 / UID 改卡号"
                                                              subtitle:@"CUID/FUID 自动重算 BCC0 防变砖；普通标准白卡 UID 只读会跳过"
                                                             switchOut:&_writeUIDSwitch]];
    [optStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"写入全部已转储数据块 / 页面"
                                                              subtitle:@"同步写入所有已读取的扇区数据块或 NTAG 用户页 (Page 4+)"
                                                             switchOut:&_writeDataSwitch]];
    [optStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"同步写入扇区密钥与控制块 (MIFARE)"
                                                              subtitle:@"默认关闭以防覆盖白卡密钥；开启后会强校验 Access Bits 防止锁死"
                                                             switchOut:&_writeTrailersSwitch]];

    self.writeDataSwitch.on = (src.memoryBlocks.count > 0);
    self.writeTrailersSwitch.on = NO;
    [self modeChanged];

    self.cloneBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"开始写入目标白卡"
                                                     iconName:@"square.and.arrow.down.on.square.fill"
                                                        color:[NFCForgeTheme accentEmerald]
                                                       target:self
                                                       action:@selector(toggleClone)];
    [optStack addArrangedSubview:self.cloneBtn];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"目标白卡与防变砖设置"
                                                           iconName:@"shield.checkered"
                                                               tint:[NFCForgeTheme accentEmerald]
                                                        contentView:optStack]];

    // 3. Live clone log
    self.logView = [NFCForgeTheme makeConsoleTextViewWithPlaceholder:@"提示：\n• iPhone 克隆 MIFARE Classic 门禁卡请使用 CUID (Gen2) / FUID / UFUID 白卡（Gen1A 后门卡使用 7-bit 短帧，iPhone 芯片硬件不支持）。\n• 写入顺序：先写数据扇区，最后写 Block 0 并回读校验，最大限度保护白卡不变砖。\n\n点击上方按钮后，将空白卡贴紧手机天线保持 2 秒…" height:200];
    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"写卡实时日志"
                                                           iconName:@"terminal.fill"
                                                               tint:[NFCForgeTheme accentCyan]
                                                        contentView:self.logView]];
}

- (void)dismissKeyboard { [self.view endEditing:YES]; }
- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }

- (void)modeChanged {
    NSInteger idx = self.modeSeg.selectedSegmentIndex;
    self.writeUIDSwitch.on = (idx == 0); // Default ON for CUID/FUID, OFF for standard NTAG/15693
    self.writeTrailersSwitch.enabled = (idx == 0);
}

- (void)appendLog:(NSString *)line {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.logView.text = [self.logView.text stringByAppendingFormat:@"%@\n", line];
        [self.logView scrollRangeToVisible:NSMakeRange(self.logView.text.length, 0)];
    });
}

- (void)updateCloneButtonUI {
    UIButtonConfiguration *cfg = self.cloneBtn.configuration;
    if (self.cloning) {
        cfg.baseBackgroundColor = [NFCForgeTheme accentCoral];
        cfg.image = [UIImage systemImageNamed:@"stop.fill"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"取消等待白卡"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
    } else {
        cfg.baseBackgroundColor = [NFCForgeTheme accentEmerald];
        cfg.image = [UIImage systemImageNamed:@"square.and.arrow.down.on.square.fill"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"开始写入目标白卡"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
    }
    self.cloneBtn.configuration = cfg;
}

- (void)toggleClone {
    [self.view endEditing:YES];
    if (self.cloning) {
        [[NFCForgeClient sharedClient] stopReading];
        self.cloning = NO;
        [self updateCloneButtonUI];
        [self appendLog:@"[已取消写卡]"];
        return;
    }

    // Build a shallow copy of sourceEntry with any UID override applied
    NFCForgeTagEntry *srcCopy = [NFCForgeTagEntry fromDictionary:[self.sourceEntry toDictionary]] ?: self.sourceEntry;
    NSString *overrideUID = [[[[self.uidOverrideField.text ?: @"" stringByReplacingOccurrencesOfString:@" " withString:@""]
                               stringByReplacingOccurrencesOfString:@":" withString:@""]
                              stringByReplacingOccurrencesOfString:@"-" withString:@""] uppercaseString];
    if (overrideUID.length > 0) srcCopy.uidHex = overrideUID;

    NFCForgeCloneOptions *opts = [[NFCForgeCloneOptions alloc] init];
    opts.antenna = self.initialAntenna;
    NSInteger idx = self.modeSeg.selectedSegmentIndex;
    opts.mode = (idx == 0) ? NFCForgeCloneModeMifareCUID : ((idx == 1) ? NFCForgeCloneModeNTAGPages : NFCForgeCloneModeISO15693);
    opts.writeBlock0UID = self.writeUIDSwitch.isOn;
    opts.writeDataBlocks = self.writeDataSwitch.isOn;
    opts.writeSectorTrailers = self.writeTrailersSwitch.isOn;

    self.cloning = YES;
    [self updateCloneButtonUI];
    [NFCForgeTheme hapticMedium];
    self.logView.text = @"[等待贴靠目标白卡，请紧贴天线不要移动…]\n";

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] cloneTagEntry:srcCopy
                                         options:opts
                                        progress:^(NSString *line) {
        [weakSelf appendLog:[NSString stringWithFormat:@"• %@", line]];
    } completion:^(BOOL ok, NSString *summary, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.cloning = NO;
            [weakSelf updateCloneButtonUI];
            if (summary.length) [weakSelf appendLog:[NSString stringWithFormat:@"\n%@", summary]];
            if (ok) {
                [NFCForgeTheme hapticSuccess];
            } else {
                [NFCForgeTheme hapticError];
                if (err) [weakSelf appendLog:[NSString stringWithFormat:@"[错误] %@", err.localizedDescription]];
            }
        });
    }];
}

- (void)closeTap {
    if (self.cloning) [[NFCForgeClient sharedClient] stopReading];
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - ReadVaultViewController

@interface ReadVaultViewController () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) NFCForgeCardVisualView *heroCard;
@property (nonatomic, strong) UIButton *quickEmulateBtn;
@property (nonatomic, strong) UIButton *quickCloneBtn;
@property (nonatomic, strong) UIButton *quickInspectBtn;
@property (nonatomic, strong) UIButton *quickSaveBtn;

@property (nonatomic, strong) UISegmentedControl *antennaSeg;
@property (nonatomic, strong) UISwitch *smartParseSwitch;
@property (nonatomic, strong) UISwitch *continuousSwitch;
@property (nonatomic, strong) UISwitch *dumpMemSwitch;
@property (nonatomic, strong) UISwitch *extendedSwitch;
@property (nonatomic, strong) UISwitch *frameRFSwitch;
@property (nonatomic, strong) UIButton *scanButton;
@property (nonatomic, strong) UIButton *mifareButton;
@property (nonatomic, strong) UIButton *passportButton;
@property (nonatomic, strong) UIButton *chinaIDButton;
@property (nonatomic, strong) UILabel *statusHintLabel;

@property (nonatomic, strong) UILabel *vaultCountLabel;
@property (nonatomic, strong) UITableView *vaultTable;
@property (nonatomic, strong) NSLayoutConstraint *vaultHeightConstraint;
@property (nonatomic, strong) UILabel *emptyVaultLabel;

@property (nonatomic, strong) NSArray<NFCForgeTagEntry *> *vaultEntries;
@property (nonatomic, strong, nullable) NFCForgeTagEntry *lastEntry;
@property (nonatomic, copy) NSString *lastRawInspectorText;
@property (nonatomic) BOOL scanning;
@end

@implementation ReadVaultViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"卡包";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.lastRawInspectorText = @"";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"wave.3.right.circle.fill"]
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(toggleScan)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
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

    // 1. Aemulo-style Hero Card Visual
    self.heroCard = [[NFCForgeCardVisualView alloc] init];
    UITapGestureRecognizer *tapHero = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showInspectorSheet)];
    [self.heroCard addGestureRecognizer:tapHero];
    [root addArrangedSubview:self.heroCard];

    // 2. Quick Action Strip below Hero Card
    UIStackView *quickRow = [[UIStackView alloc] init];
    quickRow.axis = UILayoutConstraintAxisHorizontal;
    quickRow.distribution = UIStackViewDistributionFillEqually;
    quickRow.spacing = 8;

    self.quickEmulateBtn = [NFCForgeTheme makeChipButtonWithTitle:@"一键模拟" color:[NFCForgeTheme accentAmber] target:self action:@selector(emulateSelectedCard)];
    self.quickCloneBtn   = [NFCForgeTheme makeChipButtonWithTitle:@"复制写卡" color:[NFCForgeTheme accentPurple] target:self action:@selector(presentCloneSheet)];
    self.quickInspectBtn = [NFCForgeTheme makeChipButtonWithTitle:@"卡片详情" color:[NFCForgeTheme accentBlue] target:self action:@selector(showInspectorSheet)];
    self.quickSaveBtn    = [NFCForgeTheme makeChipButtonWithTitle:@"存入卡包" color:[NFCForgeTheme accentEmerald] target:self action:@selector(saveLastTag)];
    [quickRow addArrangedSubview:self.quickEmulateBtn];
    [quickRow addArrangedSubview:self.quickCloneBtn];
    [quickRow addArrangedSubview:self.quickInspectBtn];
    [quickRow addArrangedSubview:self.quickSaveBtn];
    [root addArrangedSubview:quickRow];

    // 3. Scan Controls Card (NFCWriterXS-inspired)
    UIStackView *ctrlStack = [[UIStackView alloc] init];
    ctrlStack.axis = UILayoutConstraintAxisVertical;
    ctrlStack.spacing = 11;

    self.antennaSeg = [[UISegmentedControl alloc] initWithItems:@[@"顶部主天线 (Stockholm)", @"背部 MagSafe 线圈"]];
    self.antennaSeg.selectedSegmentIndex = 0;
    [self.antennaSeg addTarget:self action:@selector(antennaChanged) forControlEvents:UIControlEventValueChanged];
    [ctrlStack addArrangedSubview:self.antennaSeg];

    UIStackView *btnRow = [[UIStackView alloc] init];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10;
    btnRow.distribution = UIStackViewDistributionFillEqually;

    self.scanButton = [NFCForgeTheme makePrimaryButtonWithTitle:@"开始读卡"
                                                       iconName:@"wave.3.right"
                                                          color:[NFCForgeTheme accentBlue]
                                                         target:self
                                                         action:@selector(toggleScan)];
    self.mifareButton = [NFCForgeTheme makePrimaryButtonWithTitle:@"MIFARE 读取"
                                                         iconName:@"key.fill"
                                                            color:[NFCForgeTheme accentPurple]
                                                           target:self
                                                           action:@selector(runMifareDump)];
    [btnRow addArrangedSubview:self.scanButton];
    [btnRow addArrangedSubview:self.mifareButton];
    [ctrlStack addArrangedSubview:btnRow];

    UIStackView *idRow = [[UIStackView alloc] init];
    idRow.axis = UILayoutConstraintAxisHorizontal;
    idRow.spacing = 10;
    idRow.distribution = UIStackViewDistributionFillEqually;

    self.passportButton = [NFCForgeTheme makePrimaryButtonWithTitle:@"电子护照 (BAC)"
                                                           iconName:@"person.text.rectangle.fill"
                                                              color:[NFCForgeTheme accentNavy]
                                                             target:self
                                                             action:@selector(presentPassportMRZPrompt)];
    self.chinaIDButton = [NFCForgeTheme makePrimaryButtonWithTitle:@"二代身份证 (DN)"
                                                          iconName:@"person.badge.shield.checkmark.fill"
                                                             color:[NFCForgeTheme accentCrimson]
                                                            target:self
                                                            action:@selector(runChinaIDRead)];
    [idRow addArrangedSubview:self.passportButton];
    [idRow addArrangedSubview:self.chinaIDButton];
    [ctrlStack addArrangedSubview:idRow];

    self.statusHintLabel = [[UILabel alloc] init];
    self.statusHintLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    self.statusHintLabel.textColor = [UIColor secondaryLabelColor];
    self.statusHintLabel.numberOfLines = 0;
    self.statusHintLabel.text = @"支持自动识别电子护照、二代身份证 DN (Type 3B)、银联/EMV 银行卡、交通联合、Suica/八达通及 MIFARE Classic。";
    [ctrlStack addArrangedSubview:self.statusHintLabel];

    UIView *div = [[UIView alloc] init];
    div.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
    [div.heightAnchor constraintEqualToConstant:0.5].active = YES;
    [ctrlStack addArrangedSubview:div];

    [ctrlStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"智能卡自动解析"
                                                               subtitle:@"贴卡时自动探测护照 eMRTD、银行卡、交通联合余额与 Suica 交易记录"
                                                              switchOut:&_smartParseSwitch]];
    self.smartParseSwitch.on = YES;
    [ctrlStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"连续扫描模式"
                                                               subtitle:@"识别一张卡片后不停止，继续等待下一张"
                                                              switchOut:&_continuousSwitch]];
    [ctrlStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"读取存储页 / 内存块"
                                                               subtitle:@"自动转储 NTAG/Ultralight 全部页面或 ISO 15693 数据块"
                                                              switchOut:&_dumpMemSwitch]];
    [ctrlStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"扩展标签发现 (NFCForgeNFCD)"
                                                               subtitle:@"解锁 MIFARE Classic / Jewel / Kovio / 3B / NFCIP"
                                                              switchOut:&_extendedSwitch]];
    [ctrlStack addArrangedSubview:[NFCForgeTheme makeSwitchRowWithTitle:@"Frame RF 原始帧接口"
                                                               subtitle:@"启用底层 ISO 14443-3 原始帧轮询（高级调试）"
                                                              switchOut:&_frameRFSwitch]];

    [root addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"双天线读卡控制"
                                                           iconName:@"dot.radiowaves.left.and.right"
                                                               tint:[NFCForgeTheme accentBlue]
                                                        contentView:ctrlStack]];

    // 4. Saved Card Wallet Section
    UIStackView *vaultHdr = [[UIStackView alloc] init];
    vaultHdr.axis = UILayoutConstraintAxisHorizontal;
    vaultHdr.alignment = UIStackViewAlignmentCenter;
    vaultHdr.spacing = 6;
    UILabel *vh = [[UILabel alloc] init];
    vh.text = @"已保存卡包";
    vh.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    self.vaultCountLabel = [NFCForgeTheme makeBadgeLabelWithText:@"0 张卡片" color:[NFCForgeTheme accentBlue]];
    UIButton *importBtn = [NFCForgeTheme makeChipButtonWithTitle:@"导入 .nfc/.mfd" color:[NFCForgeTheme accentBlue] target:self action:@selector(importExternalDump)];
    UIButton *keysBtn   = [NFCForgeTheme makeChipButtonWithTitle:@"密钥本" color:[NFCForgeTheme accentPurple] target:self action:@selector(editMifareKeys)];
    [vaultHdr addArrangedSubview:vh];
    [vaultHdr addArrangedSubview:self.vaultCountLabel];
    [vaultHdr addArrangedSubview:[UIView new]];
    [vaultHdr addArrangedSubview:importBtn];
    [vaultHdr addArrangedSubview:keysBtn];
    [root addArrangedSubview:vaultHdr];

    self.emptyVaultLabel = [[UILabel alloc] init];
    self.emptyVaultLabel.text = @"卡包暂无卡片\n点击上方“开始读卡”贴靠任意 NFC 卡片后即可存入卡包";
    self.emptyVaultLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyVaultLabel.numberOfLines = 0;
    self.emptyVaultLabel.font = [UIFont systemFontOfSize:13.5];
    self.emptyVaultLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyVaultLabel.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.emptyVaultLabel.layer.cornerRadius = 16;
    self.emptyVaultLabel.layer.masksToBounds = YES;
    [self.emptyVaultLabel.heightAnchor constraintEqualToConstant:92].active = YES;
    [root addArrangedSubview:self.emptyVaultLabel];

    self.vaultTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.vaultTable.dataSource = self;
    self.vaultTable.delegate = self;
    self.vaultTable.backgroundColor = [UIColor clearColor];
    self.vaultTable.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.vaultTable.scrollEnabled = NO;
    [self.vaultTable registerClass:[NFCForgeVaultCardCell class] forCellReuseIdentifier:@"NFCForgeVaultCardCell"];
    self.vaultHeightConstraint = [self.vaultTable.heightAnchor constraintEqualToConstant:0];
    self.vaultHeightConstraint.active = YES;
    [root addArrangedSubview:self.vaultTable];

    [self reloadVault];
    [self updateQuickButtons];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadVault];
}

- (void)antennaChanged {
    [NFCForgeTheme hapticLight];
    if (!self.lastEntry) {
        self.heroCard.antennaBadge = (self.antennaSeg.selectedSegmentIndex == 1) ? @"背部 MagSafe" : @"顶部主天线";
    }
}

- (void)updateQuickButtons {
    BOOL hasCard = (self.lastEntry != nil);
    self.quickEmulateBtn.enabled = hasCard;
    self.quickCloneBtn.enabled = hasCard;
    self.quickInspectBtn.enabled = (hasCard || self.lastRawInspectorText.length > 0);
    self.quickSaveBtn.enabled = hasCard;
    self.quickEmulateBtn.alpha = hasCard ? 1.0 : 0.45;
    self.quickCloneBtn.alpha = hasCard ? 1.0 : 0.45;
    self.quickInspectBtn.alpha = self.quickInspectBtn.enabled ? 1.0 : 0.45;
    self.quickSaveBtn.alpha = hasCard ? 1.0 : 0.45;
}

- (void)reloadVault {
    self.vaultEntries = [[NFCForgeVault sharedVault] allEntries];
    self.vaultCountLabel.text = [NSString stringWithFormat:@"  %lu 张卡片  ", (unsigned long)self.vaultEntries.count];
    self.emptyVaultLabel.hidden = (self.vaultEntries.count > 0);
    self.vaultTable.hidden = (self.vaultEntries.count == 0);
    self.vaultHeightConstraint.constant = (CGFloat)self.vaultEntries.count * 88.0;
    [self.vaultTable reloadData];
    if (!self.lastEntry && self.vaultEntries.count > 0) {
        self.lastEntry = self.vaultEntries.firstObject;
        [self.heroCard configureWithEntry:self.lastEntry];
        self.lastRawInspectorText = [self formatTagEntry:self.lastEntry];
        [self updateQuickButtons];
    }
}

- (NSString *)formatTagEntry:(NFCForgeTagEntry *)e {
    NSMutableString *s = [NSMutableString string];
    if (e.parsedSummary.length > 0) {
        [s appendFormat:@"=== 智能卡 / 证件解析 ===\n%@\n\n", e.parsedSummary];
    }
    [s appendString:@"=== 底层芯片与协议参数 ===\n"];
    [s appendFormat:@"名称：%@\n", e.name ?: @"未命名卡片"];
    [s appendFormat:@"天线：%@  |  协议：%@\n",
     [e.antenna isEqualToString:@"magsafe"] ? @"背部 MagSafe" : @"顶部主天线",
     [NFCForgeTheme chineseTechNameForEntry:e]];
    if (e.uidHex.length) [s appendFormat:@"UID：%@\n", [NFCForgeTheme formatSpacedHex:e.uidHex]];
    if (e.atqaHex.length || e.sakHex.length) [s appendFormat:@"ATQA：%@  |  SAK：%@\n", e.atqaHex ?: @"-", e.sakHex ?: @"-"];
    if (e.atsHex.length) [s appendFormat:@"ATS / 历史字节：%@\n", [NFCForgeTheme formatSpacedHex:e.atsHex]];
    if (e.pupiHex.length) [s appendFormat:@"PUPI：%@  |  AppData：%@\n", [NFCForgeTheme formatSpacedHex:e.pupiHex], e.appDataHex ?: @"-"];
    if (e.idmHex.length) [s appendFormat:@"IDm：%@\nPMm：%@  |  SysCode：%@\n", [NFCForgeTheme formatSpacedHex:e.idmHex], e.pmmHex ?: @"-", e.systemCodeHex ?: @"-"];
    if (e.portraitData.length > 0) {
        [s appendFormat:@"DG2 证件人像：已提取（%lu 字节）\n", (unsigned long)e.portraitData.length];
    }
    if (e.ndefSummary.length) [s appendFormat:@"\n--- NDEF 内容 ---\n%@\n", e.ndefSummary];
    if (e.memoryBlocks.count > 0) {
        [s appendFormat:@"\n--- 存储转储（共 %lu 块）---\n", (unsigned long)e.memoryBlocks.count];
        NSArray *keys = [e.memoryBlocks.allKeys sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *k in keys) {
            [s appendFormat:@"  %@: %@\n", k, e.memoryBlocks[k]];
        }
    }
    return s;
}

- (void)updateScanButtonUI {
    UIButtonConfiguration *cfg = self.scanButton.configuration;
    if (self.scanning) {
        cfg.baseBackgroundColor = [NFCForgeTheme accentCoral];
        cfg.image = [UIImage systemImageNamed:@"stop.fill"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"停止扫描"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
        self.heroCard.statusText = @"正在扫描 · 请贴卡";
        self.heroCard.activePulse = YES;
    } else {
        cfg.baseBackgroundColor = [NFCForgeTheme accentBlue];
        cfg.image = [UIImage systemImageNamed:@"wave.3.right"];
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:@"开始读卡"
                                                              attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
        self.heroCard.activePulse = NO;
        self.heroCard.statusText = self.lastEntry ? @"已读取" : @"待机";
    }
    self.scanButton.configuration = cfg;
}

- (void)toggleScan {
    if (self.scanning) {
        [[NFCForgeClient sharedClient] stopReading];
        self.scanning = NO;
        [self updateScanButtonUI];
        [NFCForgeTheme hapticLight];
        self.statusHintLabel.text = @"已停止读卡。";
        return;
    }
    NFCForgeReadOptions *opts = [[NFCForgeReadOptions alloc] init];
    opts.antenna = (self.antennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    opts.continuous = self.continuousSwitch.isOn;
    opts.autoParseSmartCard = self.smartParseSwitch.isOn;
    opts.dumpMemory = self.dumpMemSwitch.isOn;
    opts.enableExtendedPolling = self.extendedSwitch.isOn || self.frameRFSwitch.isOn;
    opts.enableFrameRF = self.frameRFSwitch.isOn;

    self.scanning = YES;
    self.heroCard.antennaBadge = (opts.antenna == NFCForgeAntennaMagSafe) ? @"背部 MagSafe" : @"顶部主天线";
    [self updateScanButtonUI];
    [NFCForgeTheme hapticMedium];
    self.statusHintLabel.text = (opts.antenna == NFCForgeAntennaMagSafe)
        ? @"正在通过背部 MagSafe 线圈轮询，请将卡片贴在手机背面中央…"
        : @"正在通过顶部主天线轮询，请将卡片贴在手机顶部摄像头旁…";

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] startReadingWithOptions:opts onTag:^(NFCForgeTagEntry *entry, id rawTag, id session) {
        (void)rawTag; (void)session;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NFCForgeTheme hapticSuccess];
            weakSelf.lastEntry = entry;
            weakSelf.lastRawInspectorText = [weakSelf formatTagEntry:entry];
            [weakSelf.heroCard configureWithEntry:entry];
            if ([entry.cardCategory isEqualToString:@"passport"] && ![entry.parsedFields[@"unlocked"] boolValue]) {
                weakSelf.statusHintLabel.text = @"检测到电子护照 / 通行证 (eMRTD)！点下方“电子护照读取”或卡片详情输入 MRZ 解锁资料与人像。";
            } else if (entry.parsedHeadline.length > 0) {
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"%@ · 点上方卡片或“卡片详情”查看完整记录", entry.parsedHeadline];
            } else {
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"读卡成功：%@（点上方卡片或“卡片详情”查看完整数据）", entry.name ?: @"NFC 卡片"];
            }
            if (!opts.continuous) {
                weakSelf.scanning = NO;
                [weakSelf updateScanButtonUI];
            }
            [weakSelf updateQuickButtons];
        });
    } onError:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NFCForgeTheme hapticError];
            weakSelf.scanning = NO;
            [weakSelf updateScanButtonUI];
            weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"读卡出错：%@", error.localizedDescription];
        });
    }];
}

- (void)runMifareDump {
    [NFCForgeTheme hapticMedium];
    self.heroCard.statusText = @"MIFARE 认证读取中";
    self.heroCard.activePulse = YES;
    self.statusHintLabel.text = @"请将 MIFARE Classic 1K / 4K 卡片紧贴顶部主天线不要移动…";
    self.lastRawInspectorText = @"[MIFARE Classic 扇区认证与读取日志]\n";
    [self updateQuickButtons];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] dumpMifareClassicWithKeys:@[] progress:^(NSString *line) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"%@\n", line];
            weakSelf.statusHintLabel.text = line;
        });
    } completion:^(NFCForgeTagEntry *entry, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.heroCard.activePulse = NO;
            if (error) {
                [NFCForgeTheme hapticError];
                weakSelf.heroCard.statusText = @"读取失败";
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"MIFARE 读取失败：%@", error.localizedDescription];
                weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"\n错误：%@\n", error.localizedDescription];
            } else if (entry) {
                [NFCForgeTheme hapticSuccess];
                weakSelf.lastEntry = entry;
                weakSelf.lastRawInspectorText = [weakSelf formatTagEntry:entry];
                [weakSelf.heroCard configureWithEntry:entry];
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"MIFARE Classic 读取完成，共转储 %lu 块。", (unsigned long)entry.memoryBlocks.count];
            }
            [weakSelf updateQuickButtons];
        });
    }];
}

- (void)presentCloneSheet {
    if (!self.lastEntry) return;
    if (self.scanning) {
        [[NFCForgeClient sharedClient] stopReading];
        self.scanning = NO;
        [self updateScanButtonUI];
    }
    [NFCForgeTheme hapticLight];
    NFCForgeCloneSheetController *vc = [[NFCForgeCloneSheetController alloc] init];
    vc.sourceEntry = self.lastEntry;
    vc.initialAntenna = (self.antennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)emulateSelectedCard {
    if (!self.lastEntry) return;
    [NFCForgeTheme hapticMedium];
    UITabBarController *tabs = self.tabBarController;
    if (tabs.viewControllers.count >= 3) {
        UINavigationController *emuNav = tabs.viewControllers[2];
        EmulateViewController *emuVC = (EmulateViewController *)emuNav.viewControllers.firstObject;
        if ([emuVC isKindOfClass:[EmulateViewController class]]) {
            [emuVC preloadTagEntryForEmulation:self.lastEntry];
            tabs.selectedIndex = 2;
        }
    }
}

- (void)runChinaIDRead {
    if (self.scanning) {
        [[NFCForgeClient sharedClient] stopReading];
        self.scanning = NO;
        [self updateScanButtonUI];
    }
    NFCForgeAntenna ant = (self.antennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    BOOL useFrameRF = self.frameRFSwitch.isOn;
    [NFCForgeTheme hapticMedium];
    [self.heroCard applyStyle:NFCForgeCardStyleCNID animated:YES];
    self.heroCard.cardTitle = @"中国二代身份证读取 (Type 3B)";
    self.heroCard.cardSubtitle = @"将身份证贴紧天线，自动通过 NFCForgeNFCD 启用 Type 3B 读取芯片 DN";
    self.heroCard.antennaBadge = (ant == NFCForgeAntennaMagSafe) ? @"背部 MagSafe" : @"顶部主天线";
    self.heroCard.statusText = @"等待贴靠身份证";
    self.heroCard.activePulse = YES;
    self.statusHintLabel.text = @"正在轮询 ISO 14443-3B 二代身份证（离线可读取 8 字节芯片 DN 码与 Type B 底层参数）…";
    self.lastRawInspectorText = [NSString stringWithFormat:@"[中国二代身份证读取日志]\n模式: Type 3B (NFCForgeNFCD) | FrameRF=%d\n", useFrameRF];
    [self updateQuickButtons];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] readChinaIDWithAntenna:ant
                                                  frameRF:useFrameRF
                                                 progress:^(NSString *step) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.heroCard.statusText = @"正在读取 DN";
            weakSelf.statusHintLabel.text = step;
            weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"• %@\n", step];
        });
    } completion:^(NFCForgeTagEntry *entry, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.heroCard.activePulse = NO;
            if (error) {
                [NFCForgeTheme hapticError];
                weakSelf.heroCard.statusText = @"读取失败";
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"二代身份证读取失败：%@", error.localizedDescription];
                weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"\n错误：%@\n", error.localizedDescription];
                [weakSelf updateQuickButtons];
            } else if (entry) {
                [NFCForgeTheme hapticSuccess];
                weakSelf.lastEntry = entry;
                weakSelf.lastRawInspectorText = [weakSelf formatTagEntry:entry];
                [weakSelf.heroCard configureWithEntry:entry];
                weakSelf.statusHintLabel.text = entry.parsedHeadline.length
                    ? [NSString stringWithFormat:@"二代身份证读取完成：%@", entry.parsedHeadline]
                    : @"二代身份证读取完成！";
                [weakSelf updateQuickButtons];
                [weakSelf showInspectorSheet];
            }
        });
    }];
}

- (void)presentPassportMRZPrompt {
    [NFCForgeTheme hapticLight];
    NFCForgeMRZSheetController *mrzVC = [[NFCForgeMRZSheetController alloc] init];
    __weak typeof(self) weakSelf = self;
    mrzVC.onSubmit = ^(NSString *docNo, NSString *dob, NSString *exp) {
        [weakSelf startPassportReadWithDoc:docNo dob:dob exp:exp];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:mrzVC];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)startPassportReadWithDoc:(NSString *)docNo dob:(NSString *)dob exp:(NSString *)exp {
    if (self.scanning) {
        [[NFCForgeClient sharedClient] stopReading];
        self.scanning = NO;
        [self updateScanButtonUI];
    }
    NFCForgeAntenna ant = (self.antennaSeg.selectedSegmentIndex == 1) ? NFCForgeAntennaMagSafe : NFCForgeAntennaPrimary;
    [NFCForgeTheme hapticMedium];
    [self.heroCard applyStyle:NFCForgeCardStylePassport animated:YES];
    self.heroCard.cardTitle = @"电子护照 / 通行证 BAC 读取";
    self.heroCard.cardSubtitle = [NSString stringWithFormat:@"证件号 %@ · 请将证件芯片区域紧贴天线保持不动", docNo];
    self.heroCard.antennaBadge = (ant == NFCForgeAntennaMagSafe) ? @"背部 MagSafe" : @"顶部主天线";
    self.heroCard.statusText = @"等待贴靠证件";
    self.heroCard.activePulse = YES;
    self.statusHintLabel.text = @"正在等待电子护照 / 通行证贴靠（读取人像需保持贴合 2~4 秒）…";
    self.lastRawInspectorText = [NSString stringWithFormat:@"[ICAO 9303 电子护照 BAC 读取日志]\n证件号: %@ | 出生: %@ | 有效期: %@\n", docNo, dob, exp];
    [self updateQuickButtons];

    __weak typeof(self) weakSelf = self;
    [[NFCForgeClient sharedClient] readPassportWithDocNumber:docNo
                                                         dob:dob
                                                      expiry:exp
                                                     antenna:ant
                                                    progress:^(NSString *step) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.heroCard.statusText = @"BAC 读取中";
            weakSelf.statusHintLabel.text = step;
            weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"• %@\n", step];
        });
    } completion:^(NFCForgeTagEntry *entry, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.heroCard.activePulse = NO;
            if (error) {
                [NFCForgeTheme hapticError];
                weakSelf.heroCard.statusText = @"读取失败";
                weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"护照读取失败：%@", error.localizedDescription];
                weakSelf.lastRawInspectorText = [weakSelf.lastRawInspectorText stringByAppendingFormat:@"\n错误：%@\n", error.localizedDescription];
                [weakSelf updateQuickButtons];
            } else if (entry) {
                [NFCForgeTheme hapticSuccess];
                weakSelf.lastEntry = entry;
                weakSelf.lastRawInspectorText = [weakSelf formatTagEntry:entry];
                [weakSelf.heroCard configureWithEntry:entry];
                weakSelf.statusHintLabel.text = entry.parsedHeadline.length
                    ? [NSString stringWithFormat:@"护照读取完成：%@", entry.parsedHeadline]
                    : @"电子护照读取完成！";
                [weakSelf updateQuickButtons];
                [weakSelf showInspectorSheet];
            }
        });
    }];
}

- (void)showInspectorSheet {
    NFCForgeTagEntry *entry = self.lastEntry;
    NSString *body = self.lastRawInspectorText.length ? self.lastRawInspectorText : (entry ? [self formatTagEntry:entry] : @"暂无卡片数据。");

    UIViewController *sheet = [[UIViewController alloc] init];
    sheet.title = entry.name.length ? entry.name : @"卡片详细数据";
    sheet.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [sheet.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    UILayoutGuide *s = sheet.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:s.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:s.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:s.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:s.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:12],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-14],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-28],
    ]];

    // 1. Passport Portrait Photo & Identity Header Card (if DG2 extracted)
    if (entry.portraitData.length > 0) {
        UIImage *photo = [UIImage imageWithData:entry.portraitData];
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.spacing = 14;
        row.alignment = UIStackViewAlignmentTop;

        UIImageView *iv = [[UIImageView alloc] initWithImage:photo ?: [UIImage systemImageNamed:@"person.crop.rectangle.fill"]];
        iv.contentMode = photo ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
        iv.backgroundColor = [UIColor tertiarySystemGroupedBackgroundColor];
        iv.layer.cornerRadius = 12;
        iv.layer.cornerCurve = kCACornerCurveContinuous;
        iv.layer.masksToBounds = YES;
        iv.layer.borderWidth = 0.6;
        iv.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.5].CGColor;
        [iv.widthAnchor constraintEqualToConstant:104].active = YES;
        [iv.heightAnchor constraintEqualToConstant:134].active = YES;

        UIStackView *info = [[UIStackView alloc] init];
        info.axis = UILayoutConstraintAxisVertical;
        info.spacing = 5;

        NSDictionary *pf = entry.parsedFields ?: @{};
        NSString *loc = [pf[@"localName"] length] ? pf[@"localName"] : nil;
        NSString *mrzName = [pf[@"fullName"] length] ? pf[@"fullName"] : (entry.name ?: @"持证人");
        NSString *holder = loc ? [NSString stringWithFormat:@"%@ (%@)", loc, mrzName] : mrzName;
        UILabel *nameLbl = [[UILabel alloc] init];
        nameLbl.text = holder;
        nameLbl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
        nameLbl.textColor = [UIColor labelColor];
        nameLbl.numberOfLines = 2;
        [info addArrangedSubview:nameLbl];

        NSMutableArray *lines = [NSMutableArray array];
        if ([pf[@"docNumber"] length]) [lines addObject:[NSString stringWithFormat:@"证件号：%@", pf[@"docNumber"]]];
        if ([pf[@"nationality"] length]) [lines addObject:[NSString stringWithFormat:@"国籍：%@  性别：%@", pf[@"nationality"], pf[@"sex"] ?: @"-"]];
        if ([pf[@"birthDate"] length]) [lines addObject:[NSString stringWithFormat:@"出生：%@", pf[@"birthDate"]]];
        if ([pf[@"expiryDate"] length]) [lines addObject:[NSString stringWithFormat:@"有效期：%@", pf[@"expiryDate"]]];
        if ([pf[@"portraitFormat"] length]) {
            [lines addObject:[NSString stringWithFormat:@"人像：%@", pf[@"portraitFormat"]]];
        }

        UILabel *metaLbl = [[UILabel alloc] init];
        metaLbl.text = [lines componentsJoinedByString:@"\n"];
        metaLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        metaLbl.textColor = [UIColor secondaryLabelColor];
        metaLbl.numberOfLines = 0;
        [info addArrangedSubview:metaLbl];

        UIButton *shareBtn = [NFCForgeTheme makeChipButtonWithTitle:@"导出 / 保存人像"
                                                              color:[NFCForgeTheme accentNavy]
                                                             target:self
                                                             action:@selector(sharePortraitPhoto)];
        [info addArrangedSubview:shareBtn];

        [row addArrangedSubview:iv];
        [row addArrangedSubview:info];
        [stack addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"DG2 芯片证件人像与身份信息"
                                                                iconName:@"person.text.rectangle.fill"
                                                                    tint:[NFCForgeTheme accentNavy]
                                                             contentView:row]];
    }

    // 2. Unauthenticated eMRTD prompt -> Unlock with MRZ
    if ([entry.cardCategory isEqualToString:@"passport"] && ![entry.parsedFields[@"unlocked"] boolValue]) {
        UIStackView *pBox = [[UIStackView alloc] init];
        pBox.axis = UILayoutConstraintAxisVertical;
        pBox.spacing = 10;
        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = @"已识别为标准 ICAO 9303 电子护照 / 通行证。当前仅读取了免密信息（EF.CardAccess），输入底部 MRZ 机读码即可执行 BAC 双向认证并读取完整身份资料与 DG2 证件照。";
        lbl.font = [UIFont systemFontOfSize:13];
        lbl.textColor = [UIColor secondaryLabelColor];
        lbl.numberOfLines = 0;
        UIButton *unlockBtn = [NFCForgeTheme makePrimaryButtonWithTitle:@"输入 MRZ 解锁完整资料与人像"
                                                               iconName:@"lock.open.fill"
                                                                  color:[NFCForgeTheme accentNavy]
                                                                 target:self
                                                                 action:@selector(unlockPassportFromInspector)];
        [pBox addArrangedSubview:lbl];
        [pBox addArrangedSubview:unlockBtn];
        [stack addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"护照 BAC 加密保护"
                                                                iconName:@"shield.lefthalf.filled"
                                                                    tint:[NFCForgeTheme accentNavy]
                                                             contentView:pBox]];
    }

    // 3. Structured Smartcard Summary Card
    if (entry.parsedSummary.length > 0) {
        UILabel *sumLbl = [[UILabel alloc] init];
        sumLbl.text = entry.parsedSummary;
        sumLbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        sumLbl.textColor = [UIColor labelColor];
        sumLbl.numberOfLines = 0;
        [stack addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"智能卡解析结果"
                                                                iconName:@"sparkles"
                                                                    tint:[NFCForgeTheme accentBlue]
                                                             contentView:sumLbl]];
    }

    // 4. Raw Technical Console Dump + Flipper / PM3 Export strip
    if (entry) {
        UIStackView *expRow = [[UIStackView alloc] init];
        expRow.axis = UILayoutConstraintAxisHorizontal;
        expRow.distribution = UIStackViewDistributionFillEqually;
        expRow.spacing = 8;
        [expRow addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"导出 Flipper .nfc" color:[NFCForgeTheme accentAmber] target:self action:@selector(exportFlipperNFC)]];
        [expRow addArrangedSubview:[NFCForgeTheme makeChipButtonWithTitle:@"导出 PM3 .mfd/.bin" color:[NFCForgeTheme accentPurple] target:self action:@selector(exportRawMFD)]];
        [stack addArrangedSubview:expRow];
    }

    UITextView *tv = [NFCForgeTheme makeConsoleTextViewWithPlaceholder:body height:320];
    [stack addArrangedSubview:[NFCForgeTheme makeSectionCardWithTitle:@"完整原始数据与芯片参数"
                                                            iconName:@"terminal.fill"
                                                                tint:[NFCForgeTheme accentCyan]
                                                         contentView:tv]];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    sheet.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"复制全部" style:UIBarButtonItemStylePlain target:self action:@selector(copyInspectorText)];
    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(dismissModal)];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)unlockPassportFromInspector {
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        [weakSelf presentPassportMRZPrompt];
    }];
}

- (void)sharePortraitPhoto {
    if (!self.lastEntry.portraitData.length) return;
    UIImage *img = [UIImage imageWithData:self.lastEntry.portraitData];
    NSArray *items = img ? @[img] : @[self.lastEntry.portraitData];
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    UIViewController *top = self.presentedViewController ?: self;
    [top presentViewController:avc animated:YES completion:nil];
}

- (void)exportFlipperNFC {
    if (!self.lastEntry) return;
    NSString *nfcText = [NFCForgeInterop exportFlipperNFCString:self.lastEntry];
    NSString *safeName = [[self.lastEntry.name ?: @"card" componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    if (!safeName.length) safeName = @"card";
    NSURL *tmp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.nfc", safeName]]];
    [nfcText writeToURL:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[tmp] applicationActivities:nil];
    [(self.presentedViewController ?: self) presentViewController:avc animated:YES completion:nil];
}

- (void)exportRawMFD {
    if (!self.lastEntry) return;
    NSError *err = nil;
    NSData *raw = [NFCForgeInterop exportRawDumpData:self.lastEntry error:&err];
    if (!raw.length) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"无法导出 .mfd"
                                                                    message:err.localizedDescription ?: @"请先使用 MIFARE 读取或开启存储页转储。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [(self.presentedViewController ?: self) presentViewController:ac animated:YES completion:nil];
        return;
    }
    NSString *ext = (raw.length == 1024 || raw.length == 4096) ? @"mfd" : @"bin";
    NSURL *tmp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"NFCForge_%@.%@", self.lastEntry.uidHex ?: @"dump", ext]]];
    [raw writeToURL:tmp atomically:YES];
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[tmp] applicationActivities:nil];
    [(self.presentedViewController ?: self) presentViewController:avc animated:YES completion:nil];
}

- (void)importExternalDump {
    [NFCForgeTheme hapticLight];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSString *base = [[url.lastPathComponent stringByDeletingPathExtension] copy];
    NSString *ext = url.pathExtension.lowercaseString;
    NSError *err = nil;
    NFCForgeTagEntry *imported = nil;
    if ([ext isEqualToString:@"nfc"] || [ext isEqualToString:@"txt"]) {
        NSString *txt = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&err];
        if (txt.length) imported = [NFCForgeInterop importFlipperNFCString:txt defaultName:base error:&err];
    } else {
        NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&err];
        if (data.length) imported = [NFCForgeInterop importRawDumpData:data defaultName:base error:&err];
    }
    if (imported) {
        [[NFCForgeVault sharedVault] saveEntry:imported error:nil];
        self.lastEntry = imported;
        self.lastRawInspectorText = [self formatTagEntry:imported];
        [self.heroCard configureWithEntry:imported];
        [self reloadVault];
        [self updateQuickButtons];
        [NFCForgeTheme hapticSuccess];
        self.statusHintLabel.text = [NSString stringWithFormat:@"导入成功：%@（可直接模拟或复制写白卡）", imported.name];
    } else {
        [NFCForgeTheme hapticError];
        self.statusHintLabel.text = [NSString stringWithFormat:@"导入失败：%@", err.localizedDescription ?: @"文件格式不支持"];
    }
}

- (void)editMifareKeys {
    [NFCForgeTheme hapticLight];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.title = @"MIFARE 自定义密钥本";
    vc.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UITextView *tv = [[UITextView alloc] init];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.font = [UIFont monospacedSystemFontOfSize:13.5 weight:UIFontWeightMedium];
    tv.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    tv.textColor = [UIColor labelColor];
    tv.layer.cornerRadius = 14;
    tv.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    tv.autocorrectionType = UITextAutocorrectionTypeNo;
    tv.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    tv.text = [[NFCForgeVault sharedVault] customMifareKeysRawText];
    tv.inputAccessoryView = [NFCForgeTheme makeKeyboardDoneToolbarWithTarget:nil action:@selector(resignFirstResponder)];
    [vc.view addSubview:tv];

    UILayoutGuide *s = vc.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:s.topAnchor constant:12],
        [tv.leadingAnchor constraintEqualToAnchor:s.leadingAnchor constant:14],
        [tv.trailingAnchor constraintEqualToAnchor:s.trailingAnchor constant:-14],
        [tv.bottomAnchor constraintEqualToAnchor:s.bottomAnchor constant:-14],
    ]];

    vc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(dismissModal)];
    __weak typeof(self) weakSelf = self;
    UIBarButtonItem *saveItem = [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:@"保存" image:nil identifier:nil handler:^(__kindof UIAction *action) {
        (void)action;
        [[NFCForgeVault sharedVault] saveCustomMifareKeysRawText:tv.text ?: @"" error:nil];
        NSUInteger cnt = [[NFCForgeVault sharedVault] customMifareKeys].count;
        weakSelf.statusHintLabel.text = [NSString stringWithFormat:@"已保存自定义 MIFARE 密钥本（共 %lu 个有效 6 字节密钥）", (unsigned long)cnt];
        [NFCForgeTheme hapticSuccess];
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    }]];
    vc.navigationItem.rightBarButtonItem = saveItem;

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)copyInspectorText {
    [UIPasteboard generalPasteboard].string = self.lastRawInspectorText ?: @"";
    [NFCForgeTheme hapticSuccess];
}

- (void)dismissModal {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)saveLastTag {
    if (!self.lastEntry) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"存入卡包"
                                                                message:@"为这张卡片起一个好记的名字："
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = self.lastEntry.name;
        tf.placeholder = @"例如：小区门禁卡 / 公司工牌";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *nm = ac.textFields.firstObject.text;
        if (nm.length > 0) self.lastEntry.name = nm;
        [[NFCForgeVault sharedVault] saveEntry:self.lastEntry error:nil];
        [self.heroCard configureWithEntry:self.lastEntry];
        [self reloadVault];
        [NFCForgeTheme hapticSuccess];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.vaultEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NFCForgeVaultCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"NFCForgeVaultCardCell" forIndexPath:indexPath];
    [cell configureWithEntry:self.vaultEntries[(NSUInteger)indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [NFCForgeTheme hapticLight];
    NFCForgeTagEntry *e = self.vaultEntries[(NSUInteger)indexPath.row];
    self.lastEntry = e;
    self.lastRawInspectorText = [self formatTagEntry:e];
    [self.heroCard configureWithEntry:e];
    [self updateQuickButtons];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    NFCForgeTagEntry *e = self.vaultEntries[(NSUInteger)indexPath.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [[NFCForgeVault sharedVault] deleteEntryWithID:e.entryID error:nil];
        if ([self.lastEntry.entryID isEqualToString:e.entryID]) {
            self.lastEntry = nil;
            [self.heroCard configureWithEntry:nil];
            [self updateQuickButtons];
        }
        [self reloadVault];
        done(YES);
    }];
    UIContextualAction *emu = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"模拟" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        self.lastEntry = e;
        [self emulateSelectedCard];
        done(YES);
    }];
    emu.backgroundColor = [NFCForgeTheme accentAmber];
    UIContextualAction *cln = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"复制" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        self.lastEntry = e;
        [self presentCloneSheet];
        done(YES);
    }];
    cln.backgroundColor = [NFCForgeTheme accentPurple];
    return [UISwipeActionsConfiguration configurationWithActions:@[del, emu, cln]];
}

@end
