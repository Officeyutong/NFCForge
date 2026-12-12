#import "NFCForgeUI.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - NFCForgeGradientView

@implementation NFCForgeGradientView

+ (Class)layerClass {
    return [CAGradientLayer class];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.gradientLayer.startPoint = CGPointMake(0.0, 0.0);
        self.gradientLayer.endPoint = CGPointMake(1.0, 1.0);
        self.opaque = YES;
    }
    return self;
}

- (CAGradientLayer *)gradientLayer {
    return (CAGradientLayer *)self.layer;
}

- (void)setGradientColors:(NSArray<UIColor *> *)colors animated:(BOOL)animated {
    if (colors.count == 0) return;
    self.backgroundColor = colors.firstObject;
    NSMutableArray *cg = [NSMutableArray arrayWithCapacity:colors.count];
    for (UIColor *c in colors) [cg addObject:(id)c.CGColor];
    if (animated && self.gradientLayer.colors.count > 0) {
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"colors"];
        anim.fromValue = self.gradientLayer.colors;
        anim.toValue = cg;
        anim.duration = 0.32;
        [self.gradientLayer addAnimation:anim forKey:@"gradColors"];
    }
    self.gradientLayer.colors = cg;
}

@end

#pragma mark - NFCForgeTheme

@implementation NFCForgeTheme

+ (UIColor *)accentBlue    { return [UIColor colorWithRed:0.04 green:0.52 blue:1.00 alpha:1.0]; }
+ (UIColor *)accentCyan    { return [UIColor colorWithRed:0.12 green:0.78 blue:0.84 alpha:1.0]; }
+ (UIColor *)accentPurple  { return [UIColor colorWithRed:0.46 green:0.35 blue:0.96 alpha:1.0]; }
+ (UIColor *)accentEmerald { return [UIColor colorWithRed:0.10 green:0.74 blue:0.56 alpha:1.0]; }
+ (UIColor *)accentAmber   { return [UIColor colorWithRed:0.98 green:0.58 blue:0.12 alpha:1.0]; }
+ (UIColor *)accentCoral   { return [UIColor colorWithRed:0.96 green:0.28 blue:0.34 alpha:1.0]; }
+ (UIColor *)accentNavy    { return [UIColor colorWithRed:0.12 green:0.24 blue:0.54 alpha:1.0]; }
+ (UIColor *)accentCrimson { return [UIColor colorWithRed:0.68 green:0.14 blue:0.20 alpha:1.0]; }

+ (UIColor *)consoleBackground {
    return [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:1.0];
}

+ (UIColor *)consoleTextColor {
    return [UIColor colorWithRed:0.84 green:0.93 blue:0.96 alpha:1.0];
}

+ (NSArray<UIColor *> *)gradientColorsForStyle:(NFCForgeCardStyle)style {
    switch (style) {
        case NFCForgeCardStyleISOA:
            return @[
                [UIColor colorWithRed:0.05 green:0.28 blue:0.76 alpha:1.0],
                [UIColor colorWithRed:0.04 green:0.58 blue:0.86 alpha:1.0],
                [UIColor colorWithRed:0.10 green:0.78 blue:0.84 alpha:1.0]
            ];
        case NFCForgeCardStyleMifare:
            return @[
                [UIColor colorWithRed:0.24 green:0.10 blue:0.58 alpha:1.0],
                [UIColor colorWithRed:0.52 green:0.20 blue:0.82 alpha:1.0],
                [UIColor colorWithRed:0.84 green:0.26 blue:0.62 alpha:1.0]
            ];
        case NFCForgeCardStyleISOB:
            return @[
                [UIColor colorWithRed:0.04 green:0.36 blue:0.34 alpha:1.0],
                [UIColor colorWithRed:0.08 green:0.58 blue:0.50 alpha:1.0],
                [UIColor colorWithRed:0.16 green:0.78 blue:0.64 alpha:1.0]
            ];
        case NFCForgeCardStyleFeliCa:
            return @[
                [UIColor colorWithRed:0.68 green:0.16 blue:0.18 alpha:1.0],
                [UIColor colorWithRed:0.92 green:0.36 blue:0.16 alpha:1.0],
                [UIColor colorWithRed:0.98 green:0.62 blue:0.18 alpha:1.0]
            ];
        case NFCForgeCardStyleISO15693:
            return @[
                [UIColor colorWithRed:0.12 green:0.18 blue:0.42 alpha:1.0],
                [UIColor colorWithRed:0.22 green:0.38 blue:0.76 alpha:1.0],
                [UIColor colorWithRed:0.36 green:0.58 blue:0.94 alpha:1.0]
            ];
        case NFCForgeCardStyleEmulate:
            return @[
                [UIColor colorWithRed:0.11 green:0.12 blue:0.16 alpha:1.0],
                [UIColor colorWithRed:0.22 green:0.18 blue:0.28 alpha:1.0],
                [UIColor colorWithRed:0.78 green:0.44 blue:0.12 alpha:1.0]
            ];
        case NFCForgeCardStylePassport:
            return @[
                [UIColor colorWithRed:0.06 green:0.12 blue:0.28 alpha:1.0],
                [UIColor colorWithRed:0.12 green:0.22 blue:0.48 alpha:1.0],
                [UIColor colorWithRed:0.56 green:0.44 blue:0.18 alpha:1.0]
            ];
        case NFCForgeCardStyleCNID:
            return @[
                [UIColor colorWithRed:0.52 green:0.08 blue:0.14 alpha:1.0],
                [UIColor colorWithRed:0.72 green:0.16 blue:0.20 alpha:1.0],
                [UIColor colorWithRed:0.84 green:0.56 blue:0.22 alpha:1.0]
            ];
        case NFCForgeCardStyleIdle:
        default:
            return @[
                [UIColor colorWithRed:0.14 green:0.17 blue:0.24 alpha:1.0],
                [UIColor colorWithRed:0.20 green:0.26 blue:0.36 alpha:1.0],
                [UIColor colorWithRed:0.26 green:0.34 blue:0.48 alpha:1.0]
            ];
    }
}

+ (NFCForgeCardStyle)cardStyleForEntry:(nullable NFCForgeTagEntry *)entry {
    if (!entry) return NFCForgeCardStyleIdle;
    if ([entry.cardCategory isEqualToString:@"passport"]) return NFCForgeCardStylePassport;
    if ([entry.cardCategory isEqualToString:@"cnid"]) return NFCForgeCardStyleCNID;
    if ([entry.cardCategory isEqualToString:@"emv"]) return NFCForgeCardStyleEmulate;
    if ([entry.cardCategory isEqualToString:@"transit"]) return NFCForgeCardStyleISOB;
    if ([entry.cardCategory isEqualToString:@"felica"]) return NFCForgeCardStyleFeliCa;
    if (entry.tagType == 2) return NFCForgeCardStyleMifare;
    if (entry.technology == 2) return NFCForgeCardStyleISOB;
    if (entry.technology == 4) return NFCForgeCardStyleFeliCa;
    if (entry.technology == 8 || entry.technology == 16) return NFCForgeCardStyleISO15693;
    return NFCForgeCardStyleISOA;
}

+ (NSString *)chineseCategoryBadgeForEntry:(nullable NFCForgeTagEntry *)entry {
    if (!entry) return @"等待读卡";
    if ([entry.cardCategory isEqualToString:@"passport"]) {
        return entry.portraitData.length ? @"电子护照 · 已解锁" : @"电子护照 / eMRTD";
    }
    if ([entry.cardCategory isEqualToString:@"cnid"]) return @"中国二代身份证 · 3B";
    if ([entry.cardCategory isEqualToString:@"emv"]) return @"银联 / EMV 银行卡";
    if ([entry.cardCategory isEqualToString:@"transit"]) return @"交通联合 / 公交卡";
    if ([entry.cardCategory isEqualToString:@"felica"]) return @"FeliCa 交通卡";
    if ([entry.cardCategory isEqualToString:@"ntag"]) return @"NTAG / Ultralight";
    return [self chineseTechNameForEntry:entry];
}

+ (NSString *)symbolNameForEntry:(nullable NFCForgeTagEntry *)entry {
    if (!entry) return @"cpu.fill";
    if ([entry.cardCategory isEqualToString:@"passport"]) return @"person.text.rectangle.fill";
    if ([entry.cardCategory isEqualToString:@"cnid"]) return @"person.badge.shield.checkmark.fill";
    if ([entry.cardCategory isEqualToString:@"emv"]) return @"creditcard.fill";
    if ([entry.cardCategory isEqualToString:@"transit"] || [entry.cardCategory isEqualToString:@"felica"]) return @"tram.fill";
    return @"cpu.fill";
}

+ (NSString *)chineseTechNameForEntry:(nullable NFCForgeTagEntry *)entry {
    if (!entry) return @"等待读卡";
    NSMutableString *s = [NSMutableString string];
    if (entry.technology == 1) [s appendString:@"ISO 14443-A"];
    else if (entry.technology == 2) [s appendString:@"ISO 14443-B"];
    else if (entry.technology == 4) [s appendString:@"FeliCa (Type F)"];
    else if (entry.technology == 8 || entry.technology == 16) [s appendString:@"ISO 15693"];
    else [s appendString:entry.techName.length ? entry.techName : @"NFC 标签"];

    switch (entry.tagType) {
        case 1: [s appendString:@" · NTAG / Ultralight"]; break;
        case 2: [s appendString:@" · MIFARE Classic"]; break;
        case 3: [s appendString:@" · CPU 智能卡 (4A)"]; break;
        case 4: [s appendString:@" · NDEF 标签"]; break;
        case 5: [s appendString:@" · DESFire"]; break;
        case 6: [s appendString:@" · CPU 卡 (4B)"]; break;
        case 7: [s appendString:@" · FeliCa"]; break;
        case 8: [s appendString:@" · Vicinity"]; break;
        default: break;
    }
    return s;
}

+ (NSString *)formatSpacedHex:(nullable NSString *)hex {
    if (!hex.length) return @"-- -- -- --";
    NSString *clean = [[hex stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < clean.length; i += 2) {
        if (i > 0) [out appendString:@" "];
        NSUInteger len = MIN((NSUInteger)2, clean.length - i);
        [out appendString:[clean substringWithRange:NSMakeRange(i, len)]];
    }
    return out;
}

+ (void)hapticLight {
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [g impactOccurred];
}

+ (void)hapticMedium {
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [g impactOccurred];
}

+ (void)hapticSuccess {
    UINotificationFeedbackGenerator *g = [[UINotificationFeedbackGenerator alloc] init];
    [g notificationOccurred:UINotificationFeedbackTypeSuccess];
}

+ (void)hapticError {
    UINotificationFeedbackGenerator *g = [[UINotificationFeedbackGenerator alloc] init];
    [g notificationOccurred:UINotificationFeedbackTypeError];
}

+ (UIView *)makeSectionCardWithTitle:(nullable NSString *)title
                            iconName:(nullable NSString *)sfSymbol
                               tint:(nullable UIColor *)tint
                         contentView:(UIView *)content {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.35].CGColor;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];

    if (title.length > 0) {
        UIStackView *hdr = [[UIStackView alloc] init];
        hdr.axis = UILayoutConstraintAxisHorizontal;
        hdr.spacing = 8;
        hdr.alignment = UIStackViewAlignmentCenter;

        if (sfSymbol.length > 0) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:sfSymbol]];
            iv.tintColor = tint ?: [self accentBlue];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            [iv.widthAnchor constraintEqualToConstant:18].active = YES;
            [iv.heightAnchor constraintEqualToConstant:18].active = YES;
            [hdr addArrangedSubview:iv];
        }

        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = title;
        lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        lbl.textColor = [UIColor labelColor];
        [hdr addArrangedSubview:lbl];

        [stack addArrangedSubview:hdr];
    }

    [stack addArrangedSubview:content];
    return card;
}

+ (UIToolbar *)makeKeyboardDoneToolbarWithTarget:(nullable id)target action:(SEL)action {
    UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, [UIScreen mainScreen].bounds.size.width, 44)];
    bar.barStyle = UIBarStyleDefault;
    [bar sizeToFit];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                             style:UIBarButtonItemStyleDone
                                                            target:target
                                                            action:action];
    bar.items = @[flex, done];
    return bar;
}

+ (UITextField *)makeStyledTextField:(NSString *)placeholder monospace:(BOOL)mono {
    UITextField *tf = [[UITextField alloc] init];
    tf.backgroundColor = [UIColor tertiarySystemGroupedBackgroundColor];
    tf.layer.cornerRadius = 12;
    tf.layer.cornerCurve = kCACornerCurveContinuous;
    tf.layer.borderWidth = 0.5;
    tf.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4].CGColor;
    tf.placeholder = placeholder;
    tf.font = mono ? [UIFont monospacedSystemFontOfSize:13.5 weight:UIFontWeightMedium]
                   : [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    tf.textColor = [UIColor labelColor];
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = mono ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeNone;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.returnKeyType = UIReturnKeyDone;
    tf.inputAccessoryView = [self makeKeyboardDoneToolbarWithTarget:nil action:@selector(resignFirstResponder)];
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    tf.leftView = pad;
    tf.leftViewMode = UITextFieldViewModeAlways;
    [tf.heightAnchor constraintEqualToConstant:42].active = YES;
    return tf;
}

+ (UITextView *)makeConsoleTextViewWithPlaceholder:(NSString *)placeholder height:(CGFloat)height {
    UITextView *tv = [[UITextView alloc] init];
    tv.editable = NO;
    tv.backgroundColor = [self consoleBackground];
    tv.textColor = [self consoleTextColor];
    tv.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    tv.layer.cornerRadius = 14;
    tv.layer.cornerCurve = kCACornerCurveContinuous;
    tv.layer.borderWidth = 0.5;
    tv.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.12].CGColor;
    tv.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    tv.text = placeholder;
    [tv.heightAnchor constraintEqualToConstant:height].active = YES;
    return tv;
}

+ (UIButton *)makePrimaryButtonWithTitle:(NSString *)title
                                iconName:(nullable NSString *)sfSymbol
                                   color:(UIColor *)color
                                  target:(id)target
                                  action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
    cfg.baseBackgroundColor = color;
    cfg.baseForegroundColor = [UIColor whiteColor];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(12, 14, 12, 14);
    cfg.imagePadding = 7;
    if (sfSymbol.length > 0) {
        UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
        cfg.image = [UIImage systemImageNamed:sfSymbol withConfiguration:sym];
    }
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]};
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:attrs];
    btn.configuration = cfg;
    [btn.heightAnchor constraintGreaterThanOrEqualToConstant:46].active = YES;
    [btn addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

+ (UIButton *)makeChipButtonWithTitle:(NSString *)title
                                color:(UIColor *)color
                               target:(id)target
                               action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
    cfg.baseBackgroundColor = color;
    cfg.baseForegroundColor = color;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 12, 6, 12);
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold]};
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:attrs];
    btn.configuration = cfg;
    [btn addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

+ (UIStackView *)makeSwitchRowWithTitle:(NSString *)title
                               subtitle:(nullable NSString *)subtitle
                              switchOut:(UISwitch * __strong _Nonnull * _Nonnull)outSwitch {
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10;

    UIStackView *txt = [[UIStackView alloc] init];
    txt.axis = UILayoutConstraintAxisVertical;
    txt.spacing = 2;

    UILabel *tLbl = [[UILabel alloc] init];
    tLbl.text = title;
    tLbl.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
    tLbl.textColor = [UIColor labelColor];
    [txt addArrangedSubview:tLbl];

    if (subtitle.length > 0) {
        UILabel *sLbl = [[UILabel alloc] init];
        sLbl.text = subtitle;
        sLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        sLbl.textColor = [UIColor secondaryLabelColor];
        sLbl.numberOfLines = 0;
        [txt addArrangedSubview:sLbl];
    }

    UISwitch *sw = [[UISwitch alloc] init];
    sw.onTintColor = [self accentBlue];
    *outSwitch = sw;

    [row addArrangedSubview:txt];
    [row addArrangedSubview:sw];
    return row;
}

+ (UILabel *)makeBadgeLabelWithText:(NSString *)text color:(UIColor *)color {
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = [NSString stringWithFormat:@"  %@  ", text];
    lbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    lbl.textColor = color;
    lbl.backgroundColor = [color colorWithAlphaComponent:0.15];
    lbl.layer.cornerRadius = 9;
    lbl.layer.masksToBounds = YES;
    [lbl.heightAnchor constraintEqualToConstant:20].active = YES;
    return lbl;
}

@end

#pragma mark - NFCForgePulseView

@interface NFCForgePulseView ()
@property (nonatomic, strong) NSMutableArray<CAShapeLayer *> *rings;
@property (nonatomic, readwrite) BOOL pulsing;
@end

@implementation NFCForgePulseView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        _pulseColor = [UIColor whiteColor];
        _rings = [NSMutableArray array];
        for (int i = 0; i < 3; i++) {
            CAShapeLayer *ring = [CAShapeLayer layer];
            ring.fillColor = [UIColor clearColor].CGColor;
            ring.strokeColor = _pulseColor.CGColor;
            ring.lineWidth = 2.0;
            ring.opacity = 0.0;
            [self.layer addSublayer:ring];
            [_rings addObject:ring];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    CGFloat radius = MIN(self.bounds.size.width, self.bounds.size.height) * 0.45;
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:CGPointZero radius:radius startAngle:0 endAngle:(CGFloat)(M_PI * 2.0) clockwise:YES];
    for (CAShapeLayer *ring in self.rings) {
        ring.position = center;
        ring.path = path.CGPath;
        ring.strokeColor = self.pulseColor.CGColor;
    }
}

- (void)setPulseColor:(UIColor *)pulseColor {
    _pulseColor = pulseColor;
    for (CAShapeLayer *ring in self.rings) {
        ring.strokeColor = pulseColor.CGColor;
    }
}

- (void)startPulsing {
    if (self.pulsing) return;
    self.pulsing = YES;
    CFTimeInterval now = CACurrentMediaTime();
    for (NSUInteger i = 0; i < self.rings.count; i++) {
        CAShapeLayer *ring = self.rings[i];
        [ring removeAllAnimations];

        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue = @(0.25);
        scale.toValue = @(1.45);

        CABasicAnimation *opacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
        opacity.fromValue = @(0.85);
        opacity.toValue = @(0.0);

        CAAnimationGroup *grp = [CAAnimationGroup animation];
        grp.animations = @[scale, opacity];
        grp.duration = 1.9;
        grp.beginTime = now + (CFTimeInterval)i * 0.62;
        grp.repeatCount = HUGE_VALF;
        grp.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        grp.removedOnCompletion = NO;
        [ring addAnimation:grp forKey:@"nfcPulse"];
    }
}

- (void)stopPulsing {
    self.pulsing = NO;
    for (CAShapeLayer *ring in self.rings) {
        [ring removeAllAnimations];
        ring.opacity = 0.0;
    }
}

@end

#pragma mark - NFCForgeCardVisualView

@interface NFCForgeCardVisualView ()
@property (nonatomic, strong) NFCForgeGradientView *clipView;
@property (nonatomic, strong) CAShapeLayer *glossOverlay;
@property (nonatomic, strong) NFCForgePulseView *pulseView;
@property (nonatomic, strong) UIImageView *chipIconView;
@property (nonatomic, strong) UIImageView *waveIconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *idLabel;
@property (nonatomic, strong) UILabel *protocolPill;
@property (nonatomic, strong) UILabel *antennaPill;
@property (nonatomic, strong) UILabel *statusPill;
@end

@implementation NFCForgeCardVisualView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.cornerRadius = 22;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.22;
        self.layer.shadowRadius = 14;
        self.layer.shadowOffset = CGSizeMake(0, 8);

        _clipView = [[NFCForgeGradientView alloc] init];
        _clipView.translatesAutoresizingMaskIntoConstraints = NO;
        _clipView.layer.cornerRadius = 22;
        _clipView.layer.cornerCurve = kCACornerCurveContinuous;
        _clipView.layer.masksToBounds = YES;
        _clipView.layer.borderWidth = 0.8;
        _clipView.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.22].CGColor;
        [self addSubview:_clipView];
        [NSLayoutConstraint activateConstraints:@[
            [_clipView.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_clipView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_clipView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_clipView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];

        UIView *clip = _clipView;

        _glossOverlay = [CAShapeLayer layer];
        _glossOverlay.fillColor = [[UIColor whiteColor] colorWithAlphaComponent:0.08].CGColor;
        [clip.layer addSublayer:_glossOverlay];

        _pulseView = [[NFCForgePulseView alloc] init];
        _pulseView.translatesAutoresizingMaskIntoConstraints = NO;
        _pulseView.pulseColor = [[UIColor whiteColor] colorWithAlphaComponent:0.8];
        [clip addSubview:_pulseView];
        [NSLayoutConstraint activateConstraints:@[
            [_pulseView.centerXAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-42],
            [_pulseView.centerYAnchor constraintEqualToAnchor:clip.topAnchor constant:38],
            [_pulseView.widthAnchor constraintEqualToConstant:110],
            [_pulseView.heightAnchor constraintEqualToConstant:110],
        ]];

        // Top row: chip icon + status pill + contactless wave icon
        UIImageSymbolConfiguration *chipSym = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
        _chipIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"cpu.fill" withConfiguration:chipSym]];
        _chipIconView.tintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.9];
        _chipIconView.translatesAutoresizingMaskIntoConstraints = NO;

        UIImageSymbolConfiguration *waveSym = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
        _waveIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"wave.3.right" withConfiguration:waveSym]];
        _waveIconView.tintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.92];
        _waveIconView.translatesAutoresizingMaskIntoConstraints = NO;

        _statusPill = [[UILabel alloc] init];
        _statusPill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        _statusPill.textColor = [UIColor whiteColor];
        _statusPill.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.20];
        _statusPill.layer.cornerRadius = 10;
        _statusPill.layer.masksToBounds = YES;
        _statusPill.translatesAutoresizingMaskIntoConstraints = NO;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        _subtitleLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.78];
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _idLabel = [[UILabel alloc] init];
        _idLabel.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightSemibold];
        _idLabel.textColor = [UIColor whiteColor];
        _idLabel.adjustsFontSizeToFitWidth = YES;
        _idLabel.minimumScaleFactor = 0.72;
        _idLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _protocolPill = [self makeGlassPill];
        _antennaPill = [self makeGlassPill];

        UIStackView *bottomPills = [[UIStackView alloc] initWithArrangedSubviews:@[_protocolPill, _antennaPill, [UIView new]]];
        bottomPills.axis = UILayoutConstraintAxisHorizontal;
        bottomPills.spacing = 8;
        bottomPills.alignment = UIStackViewAlignmentCenter;
        bottomPills.translatesAutoresizingMaskIntoConstraints = NO;

        [clip addSubview:_chipIconView];
        [clip addSubview:_statusPill];
        [clip addSubview:_waveIconView];
        [clip addSubview:_titleLabel];
        [clip addSubview:_subtitleLabel];
        [clip addSubview:_idLabel];
        [clip addSubview:bottomPills];

        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintEqualToConstant:190],

            [_chipIconView.topAnchor constraintEqualToAnchor:clip.topAnchor constant:18],
            [_chipIconView.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor constant:18],

            [_statusPill.centerYAnchor constraintEqualToAnchor:_chipIconView.centerYAnchor],
            [_statusPill.leadingAnchor constraintEqualToAnchor:_chipIconView.trailingAnchor constant:10],
            [_statusPill.heightAnchor constraintEqualToConstant:22],

            [_waveIconView.centerYAnchor constraintEqualToAnchor:_chipIconView.centerYAnchor],
            [_waveIconView.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-20],

            [_titleLabel.topAnchor constraintEqualToAnchor:_chipIconView.bottomAnchor constant:14],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor constant:18],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-18],

            [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3],
            [_subtitleLabel.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor constant:18],
            [_subtitleLabel.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-18],

            [_idLabel.topAnchor constraintEqualToAnchor:_subtitleLabel.bottomAnchor constant:14],
            [_idLabel.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor constant:18],
            [_idLabel.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-18],

            [bottomPills.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor constant:18],
            [bottomPills.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor constant:-18],
            [bottomPills.bottomAnchor constraintEqualToAnchor:clip.bottomAnchor constant:-14],
        ]];

        [self applyStyle:NFCForgeCardStyleIdle animated:NO];
        self.cardTitle = @"NFCForge 智能卡包";
        self.cardSubtitle = @"点击下方按钮开始读卡，或从卡包选择卡片";
        self.primaryIDText = @"-- -- -- -- -- -- --";
        self.protocolBadge = @"双天线就绪";
        self.antennaBadge = @"顶部主天线";
        self.statusText = @"待机";
    }
    return self;
}

- (UILabel *)makeGlassPill {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.24];
    l.layer.cornerRadius = 10;
    l.layer.masksToBounds = YES;
    [l.heightAnchor constraintEqualToConstant:22].active = YES;
    return l;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIBezierPath *gloss = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-40, -90, self.bounds.size.width * 1.1, 180)];
    self.glossOverlay.path = gloss.CGPath;
}

- (void)applyStyle:(NFCForgeCardStyle)style animated:(BOOL)animated {
    _cardStyle = style;
    [self.clipView setGradientColors:[NFCForgeTheme gradientColorsForStyle:style] animated:animated];
}

- (void)setCardTitle:(NSString *)cardTitle { _cardTitle = [cardTitle copy]; self.titleLabel.text = cardTitle; }
- (void)setCardSubtitle:(NSString *)cardSubtitle { _cardSubtitle = [cardSubtitle copy]; self.subtitleLabel.text = cardSubtitle; }
- (void)setPrimaryIDText:(NSString *)primaryIDText { _primaryIDText = [primaryIDText copy]; self.idLabel.text = primaryIDText; }
- (void)setProtocolBadge:(NSString *)protocolBadge {
    _protocolBadge = [protocolBadge copy];
    self.protocolPill.text = [NSString stringWithFormat:@"  %@  ", protocolBadge ?: @""];
    self.protocolPill.hidden = (protocolBadge.length == 0);
}
- (void)setAntennaBadge:(NSString *)antennaBadge {
    _antennaBadge = [antennaBadge copy];
    self.antennaPill.text = [NSString stringWithFormat:@"  %@  ", antennaBadge ?: @""];
    self.antennaPill.hidden = (antennaBadge.length == 0);
}
- (void)setStatusText:(NSString *)statusText {
    _statusText = [statusText copy];
    self.statusPill.text = [NSString stringWithFormat:@"  %@  ", statusText ?: @""];
}

- (void)setActivePulse:(BOOL)activePulse {
    _activePulse = activePulse;
    if (activePulse) {
        [self.pulseView startPulsing];
        self.statusPill.backgroundColor = [[NFCForgeTheme accentCoral] colorWithAlphaComponent:0.88];
    } else {
        [self.pulseView stopPulsing];
        self.statusPill.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.20];
    }
}

- (void)configureWithEntry:(nullable NFCForgeTagEntry *)entry {
    UIImageSymbolConfiguration *chipSym = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
    self.chipIconView.image = [UIImage systemImageNamed:[NFCForgeTheme symbolNameForEntry:entry] withConfiguration:chipSym];

    if (!entry) {
        [self applyStyle:NFCForgeCardStyleIdle animated:YES];
        self.cardTitle = @"NFCForge 智能卡包";
        self.cardSubtitle = @"支持电子护照、银行卡、交通卡、MIFARE 与双天线读卡";
        self.primaryIDText = @"-- -- -- -- -- -- --";
        self.protocolBadge = @"双天线就绪";
        self.antennaBadge = @"顶部主天线";
        self.statusText = @"待机";
        return;
    }
    [self applyStyle:[NFCForgeTheme cardStyleForEntry:entry] animated:YES];
    self.cardTitle = entry.name.length ? entry.name : @"未命名卡片";
    if (entry.parsedHeadline.length > 0) {
        self.cardSubtitle = entry.parsedHeadline;
    } else {
        NSMutableArray *meta = [NSMutableArray array];
        if (entry.atqaHex.length) [meta addObject:[NSString stringWithFormat:@"ATQA %@", entry.atqaHex]];
        if (entry.sakHex.length)  [meta addObject:[NSString stringWithFormat:@"SAK %@", entry.sakHex]];
        if (entry.systemCodeHex.length) [meta addObject:[NSString stringWithFormat:@"SysCode %@", entry.systemCodeHex]];
        if (entry.memoryBlocks.count) [meta addObject:[NSString stringWithFormat:@"已读 %lu 块", (unsigned long)entry.memoryBlocks.count]];
        self.cardSubtitle = meta.count ? [meta componentsJoinedByString:@" · "] : [NFCForgeTheme chineseTechNameForEntry:entry];
    }

    NSString *rawId = entry.uidHex.length ? entry.uidHex : (entry.idmHex.length ? entry.idmHex : entry.pupiHex);
    self.primaryIDText = [NFCForgeTheme formatSpacedHex:rawId];
    self.protocolBadge = [NFCForgeTheme chineseCategoryBadgeForEntry:entry];
    self.antennaBadge = [entry.antenna isEqualToString:@"magsafe"] ? @"背部 MagSafe" : @"顶部主天线";
    if (entry.portraitData.length > 0) {
        self.statusText = @"已解锁人像";
    } else if (entry.parsedSummary.length > 0) {
        self.statusText = @"已智能解析";
    } else {
        self.statusText = @"已读取";
    }
}

@end

#pragma mark - NFCForgeMetricTile

@interface NFCForgeMetricTile ()
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@end

@implementation NFCForgeMetricTile

- (instancetype)initWithTitle:(NSString *)title iconName:(NSString *)sfSymbol tint:(UIColor *)tint {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.cornerRadius = 16;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.35].CGColor;

        UIStackView *top = [[UIStackView alloc] init];
        top.axis = UILayoutConstraintAxisHorizontal;
        top.spacing = 6;
        top.alignment = UIStackViewAlignmentCenter;

        _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:sfSymbol]];
        _iconView.tintColor = tint;
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        [_iconView.widthAnchor constraintEqualToConstant:15].active = YES;
        [_iconView.heightAnchor constraintEqualToConstant:15].active = YES;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        _titleLabel.textColor = [UIColor secondaryLabelColor];
        [top addArrangedSubview:_iconView];
        [top addArrangedSubview:_titleLabel];

        _valueLabel = [[UILabel alloc] init];
        _valueLabel.text = @"检测中…";
        _valueLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
        _valueLabel.textColor = [UIColor labelColor];
        _valueLabel.adjustsFontSizeToFitWidth = YES;
        _valueLabel.minimumScaleFactor = 0.75;

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.text = @" ";
        _detailLabel.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
        _detailLabel.textColor = [UIColor tertiaryLabelColor];
        _detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[top, _valueLabel, _detailLabel]];
        st.axis = UILayoutConstraintAxisVertical;
        st.spacing = 4;
        st.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:st];
        [NSLayoutConstraint activateConstraints:@[
            [st.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
            [st.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
            [st.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [st.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        ]];
    }
    return self;
}

- (void)setValue:(NSString *)value detail:(nullable NSString *)detail tint:(nullable UIColor *)tint {
    self.valueLabel.text = value ?: @"-";
    if (detail) self.detailLabel.text = detail;
    if (tint) {
        self.iconView.tintColor = tint;
        self.valueLabel.textColor = tint;
    } else {
        self.valueLabel.textColor = [UIColor labelColor];
    }
}

@end
