// NFCForgeUI - Shared iOS 17 native Chinese UI design system (Aemulo Wallet Cards + NFCWriterXS Radar)
#pragma once

#import <UIKit/UIKit.h>
#import "NFCForgeVault.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NFCForgeCardStyle) {
    NFCForgeCardStyleISOA = 0,     // Deep Ocean Blue -> Cyan
    NFCForgeCardStyleMifare,       // Royal Purple -> Magenta
    NFCForgeCardStyleISOB,         // Emerald -> Teal
    NFCForgeCardStyleFeliCa,       // Sunset Orange -> Coral
    NFCForgeCardStyleISO15693,     // Slate Indigo -> Electric Blue
    NFCForgeCardStyleEmulate,      // Midnight Carbon -> Amber/Gold
    NFCForgeCardStylePassport,     // Diplomatic Deep Navy -> Royal Indigo -> Gold
    NFCForgeCardStyleCNID,         // Chinese Resident ID Crimson -> Gold
    NFCForgeCardStyleIdle,         // Deep Slate -> Steel
};

// Auto-sizing CAGradientLayer backing view (never 0x0 / never transparent in UITableViewCell)
@interface NFCForgeGradientView : UIView
@property (nonatomic, readonly) CAGradientLayer *gradientLayer;
- (void)setGradientColors:(NSArray<UIColor *> *)colors animated:(BOOL)animated;
@end

// ============================================================================
// Theme & Reusable UI Factories
// ============================================================================

@interface NFCForgeTheme : NSObject
+ (UIColor *)accentBlue;
+ (UIColor *)accentCyan;
+ (UIColor *)accentPurple;
+ (UIColor *)accentEmerald;
+ (UIColor *)accentAmber;
+ (UIColor *)accentCoral;
+ (UIColor *)accentNavy;
+ (UIColor *)accentCrimson;
+ (UIColor *)consoleBackground;
+ (UIColor *)consoleTextColor;

+ (NSArray<UIColor *> *)gradientColorsForStyle:(NFCForgeCardStyle)style;
+ (NFCForgeCardStyle)cardStyleForEntry:(nullable NFCForgeTagEntry *)entry;
+ (NSString *)chineseTechNameForEntry:(nullable NFCForgeTagEntry *)entry;
+ (NSString *)chineseCategoryBadgeForEntry:(nullable NFCForgeTagEntry *)entry;
+ (NSString *)symbolNameForEntry:(nullable NFCForgeTagEntry *)entry;
+ (NSString *)formatSpacedHex:(nullable NSString *)hex;

+ (void)hapticLight;
+ (void)hapticMedium;
+ (void)hapticSuccess;
+ (void)hapticError;

+ (UIView *)makeSectionCardWithTitle:(nullable NSString *)title
                            iconName:(nullable NSString *)sfSymbol
                               tint:(nullable UIColor *)tint
                         contentView:(UIView *)content;
+ (UITextField *)makeStyledTextField:(NSString *)placeholder monospace:(BOOL)mono;
+ (UIToolbar *)makeKeyboardDoneToolbarWithTarget:(nullable id)target action:(SEL)action;
+ (UITextView *)makeConsoleTextViewWithPlaceholder:(NSString *)placeholder height:(CGFloat)height;
+ (UIButton *)makePrimaryButtonWithTitle:(NSString *)title
                                iconName:(nullable NSString *)sfSymbol
                                   color:(UIColor *)color
                                  target:(id)target
                                  action:(SEL)action;
+ (UIButton *)makeChipButtonWithTitle:(NSString *)title
                                color:(UIColor *)color
                               target:(id)target
                               action:(SEL)action;
+ (UIStackView *)makeSwitchRowWithTitle:(NSString *)title
                               subtitle:(nullable NSString *)subtitle
                              switchOut:(UISwitch * __strong _Nonnull * _Nonnull)outSwitch;
+ (UILabel *)makeBadgeLabelWithText:(NSString *)text color:(UIColor *)color;
@end

// ============================================================================
// NFCWriterXS-style Animated Concentric Pulse Radar
// ============================================================================

@interface NFCForgePulseView : UIView
@property (nonatomic, strong) UIColor *pulseColor;
@property (nonatomic, readonly) BOOL pulsing;
- (void)startPulsing;
- (void)stopPulsing;
@end

// ============================================================================
// Aemulo-style Physical Gradient NFC Card Visual
// ============================================================================

@interface NFCForgeCardVisualView : UIView
@property (nonatomic) NFCForgeCardStyle cardStyle;
@property (nonatomic, copy) NSString *cardTitle;
@property (nonatomic, copy) NSString *cardSubtitle;
@property (nonatomic, copy) NSString *primaryIDText;   // Spaced UID / IDm / PUPI / AID
@property (nonatomic, copy) NSString *protocolBadge;   // e.g. "ISO 14443-A · NTAG"
@property (nonatomic, copy) NSString *antennaBadge;    // e.g. "顶部主天线"
@property (nonatomic, copy) NSString *statusText;      // e.g. "就绪" / "正在模拟" / "正在扫描"
@property (nonatomic) BOOL activePulse;

- (void)configureWithEntry:(nullable NFCForgeTagEntry *)entry;
- (void)applyStyle:(NFCForgeCardStyle)style animated:(BOOL)animated;
@end

// ============================================================================
// Hardware Metric Tile for RF Lab Dashboard
// ============================================================================

@interface NFCForgeMetricTile : UIView
- (instancetype)initWithTitle:(NSString *)title iconName:(NSString *)sfSymbol tint:(UIColor *)tint;
- (void)setValue:(NSString *)value detail:(nullable NSString *)detail tint:(nullable UIColor *)tint;
@end

NS_ASSUME_NONNULL_END
