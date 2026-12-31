#import "Settings.h"
#import "Extras.h"
#import "DuoIcon.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#import <ifaddrs.h>
#import <net/if.h>

@interface NSObject (I20StatusBarRuntime)
- (UIView *)foregroundView;
- (NSDictionary *)displayItemStates;
- (id)displayItem;
- (UIView *)view;
- (id)currentAggregatedData;
- (id)currentData;
- (id)vpnEntry;
- (id)wifiEntry;
- (id)cellularEntry;
- (id)secondaryCellularEntry;
- (id)airplaneModeEntry;
- (id)mainBatteryEntry;
- (double)capacity;
- (NSInteger)state;
- (BOOL)saverModeActive;
- (void)_colorsDidChange;
- (BOOL)isEnabled;
- (UIColor *)foregroundColor;
+ (id)sharedInstance;
- (NSString *)currentNetworkName;
- (UIColor *)activeColor;
- (void)setActiveColor:(UIColor *)color;
- (UIColor *)inactiveColor;
- (void)setInactiveColor:(UIColor *)color;
- (UIColor *)fillColor;
- (void)setFillColor:(UIColor *)color;
- (UIColor *)bodyColor;
- (void)setBodyColor:(UIColor *)color;
- (UIColor *)pinColor;
- (void)setPinColor:(UIColor *)color;
- (UIColor *)boltColor;
- (void)setBoltColor:(UIColor *)color;
- (void)_updateBatteryFillColor;
- (void)_updateFillColor;
- (void)_updateBodyColors;
- (void)_updateFillLayer;
- (void)_updatePercentage;
@end

@interface I20IconState : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, copy) NSString *key;
@property(nonatomic) UIImageView *replacement;
@property(nonatomic) CALayer *oldMask;
@property(nonatomic) CALayer *emptyMask;
@property(nonatomic) NSDictionary<NSString *, id> *originalColors;
@property(nonatomic) NSDictionary<NSString *, UIColor *> *appliedColors;
@property(nonatomic) CGAffineTransform originalTransform;
@property(nonatomic) CGAffineTransform appliedTransform;
@property(nonatomic) BOOL transformed;
@end
@implementation I20IconState
- (void)dealloc { [_replacement removeFromSuperview]; }
@end

@interface I20BarState : NSObject
@property(nonatomic) NSMapTable<UIView *, I20IconState *> *icons;
@property(nonatomic) UILabel *vpn;
@property(nonatomic) UIImageView *vpnImage;
@property(nonatomic) UIImageView *wifiImage;
@property(nonatomic) UIImageView *cellularImage;
@property(nonatomic) I20DuoIconView *duoView;
@property(nonatomic) UILabel *speedLabel;
@property(nonatomic) NSMapTable<UILabel *, id> *batteryLabels;
@property(nonatomic) NSMapTable<UILabel *, UIColor *> *appliedBatteryLabelColors;
@property(nonatomic) NSMapTable<UIView *, NSNumber *> *hiddenBreadcrumbViews;
@property(nonatomic) NSMapTable<UIView *, NSNumber *> *hiddenDuoNativeViews;
@property(nonatomic, weak) UILabel *carrier;
@property(nonatomic, copy) NSString *originalCarrierText;
@property(nonatomic, copy) NSAttributedString *originalCarrierAttributedText;
@property(nonatomic) UIColor *originalCarrierTextColor;
@property(nonatomic) BOOL carrierRGB;
@property(nonatomic, copy) NSAttributedString *appliedCarrierText;
@property(nonatomic, copy) NSString *carrierName;
@property(nonatomic) UIImage *carrierLogo;
@end
@implementation I20BarState
- (instancetype)init {
    if ((self = [super init])) {
        _icons = [NSMapTable weakToStrongObjectsMapTable];
        _batteryLabels = [NSMapTable weakToStrongObjectsMapTable];
        _appliedBatteryLabelColors = [NSMapTable weakToStrongObjectsMapTable];
        _hiddenBreadcrumbViews = [NSMapTable weakToStrongObjectsMapTable];
        _hiddenDuoNativeViews = [NSMapTable weakToStrongObjectsMapTable];
    }
    return self;
}
@end

static NSDictionary *globalPreferences;
static NSDictionary<NSString *, UIImage *> *globalImages;
static NSDictionary<NSString *, UIColor *> *globalColors;
static NSDictionary<NSString *, NSDictionary *> *appOverrides;
static NSMutableDictionary<NSString *, NSDictionary *> *mergedPrefsCache;
static NSMutableDictionary<NSString *, NSDictionary<NSString *, UIImage *> *> *mergedImagesCache;
static NSMutableDictionary<NSString *, NSDictionary<NSString *, UIColor *> *> *mergedColorsCache;
static NSString *activeBundleID;
static NSDictionary *preferences;
static NSDictionary<NSString *, UIImage *> *images;
static NSDictionary<NSString *, UIColor *> *iconColors;
static NSHashTable<UIView *> *bars;
static NSTimer *rgbTimer;
static NSTimer *netTimer;
static uint64_t lastNetBytes;
static CFTimeInterval lastNetSampleTime;
static double currentNetBPS;
static NSString *currentSpeedText = @"";
static UIColor *currentRainbowColor;
static BOOL inDecorate;
static char barStateKey;
static NSString *const NetPulseKey = @"com.meow.ios20ss.net-pulse";
static void (*originalLayout)(UIView *, SEL);
static void (*originalMoveToWindow)(UIView *, SEL);
static void (*originalUpdateData)(UIView *, SEL, id);

static id setting(NSString *key) {
    return preferences[key] ?: I20Default(key);
}

static double number(NSString *key, double min, double max) {
    double value = [setting(key) doubleValue];
    return isfinite(value) ? fmin(max, fmax(min, value)) : [I20Default(key) doubleValue];
}

static BOOL rgbEnabled(NSString *key) {
    return I20SupportsRGB(key) && [setting([key stringByAppendingString:@"RGB"]) boolValue];
}

static UIColor *rainbowColor(void) {
    if (!currentRainbowColor) {
        currentRainbowColor = [UIColor colorWithHue:fmod(CACurrentMediaTime(), 4.5) / 4.5 saturation:0.84 brightness:1 alpha:1];
    }
    return currentRainbowColor;
}

static UIColor *iconColor(NSString *key) {
    return rgbEnabled(key) ? rainbowColor() : iconColors[key];
}

static BOOL hasIconStyle(NSString *key) {
    return images[key] || iconColors[key] || rgbEnabled(key) ||
        number([key stringByAppendingString:@"Scale"], 50, 180) != 100 ||
        number([key stringByAppendingString:@"X"], -35, 35) != 0 ||
        number([key stringByAppendingString:@"Y"], -12, 12) != 0;
}

static NSString *iconKey(NSString *identifier, UIView *view) {
    NSString *clsLower = NSStringFromClass(view.class).lowercaseString;
    NSString *idLower = identifier.lowercaseString;
    BOOL isLabel = [view isKindOfClass:UILabel.class];
    if ([clsLower containsString:@"wifisignal"] ||
        ([idLower hasPrefix:@"_uistatusbarwifiitem"] && !isLabel &&
         ([idLower containsString:@"signal"] || [idLower containsString:@"icon"] || [idLower isEqualToString:@"_uistatusbarwifiitem"]))) {
        return @"WiFi";
    }
    if (([clsLower containsString:@"cellular"] && [clsLower containsString:@"signal"]) ||
        ([idLower hasPrefix:@"_uistatusbarcellular"] && !isLabel &&
         ([idLower containsString:@"signal"] || [idLower containsString:@"bars"]))) {
        return @"Cellular";
    }
    if ([clsLower containsString:@"batteryview"] ||
        ([idLower hasPrefix:@"_uistatusbarbatteryitem"] && !isLabel)) {
        return @"Battery";
    }
    static NSDictionary *keys;
    if (!keys) keys = @{
        @"VPNItem": @"VPN", @"AirplaneModeItem": @"Airplane", @"QuietModeItem": @"Focus",
        @"RotationLockItem": @"Rotation", @"AlarmItem": @"Alarm", @"LocationItem": @"Location",
        @"AirPlayItem": @"AirPlay", @"CarPlayItem": @"CarPlay", @"TetheringItem": @"Hotspot"
    };
    if ([identifier hasPrefix:@"_UIStatusBarBluetoothItem"]) return @"Bluetooth";
    if ([identifier hasPrefix:@"_UIStatusBarTetheringItem"]) return @"Hotspot";
    NSString *item = [identifier componentsSeparatedByString:@"."].firstObject;
    NSString *prefix = @"_UIStatusBarIndicator";
    return [item hasPrefix:prefix] ? keys[[item substringFromIndex:prefix.length]] : nil;
}

static SEL setterForProperty(NSString *property) {
    if ([property isEqualToString:@"activeColor"]) return @selector(setActiveColor:);
    if ([property isEqualToString:@"inactiveColor"]) return @selector(setInactiveColor:);
    if ([property isEqualToString:@"fillColor"]) return @selector(setFillColor:);
    if ([property isEqualToString:@"bodyColor"]) return @selector(setBodyColor:);
    if ([property isEqualToString:@"pinColor"]) return @selector(setPinColor:);
    if ([property isEqualToString:@"boltColor"]) return @selector(setBoltColor:);
    if ([property isEqualToString:@"tintColor"]) return @selector(setTintColor:);
    return NULL;
}

static void recolor(I20IconState *state, UIColor *color) {
    UIView *view = state.view;
    NSArray *properties = @[@"activeColor", @"inactiveColor", @"fillColor", @"bodyColor", @"pinColor", @"boltColor", @"tintColor"];
    NSMutableDictionary *originals = [state.originalColors mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *applied = [NSMutableDictionary dictionary];
    BOOL isBatteryView = [NSStringFromClass(view.class).lowercaseString containsString:@"batteryview"];
    BOOL changed = NO;
    for (NSString *property in properties) {
        if ([property isEqualToString:@"tintColor"] && ![view isKindOfClass:UIImageView.class] && !isBatteryView) continue;
        SEL getter = NSSelectorFromString(property);
        SEL setter = setterForProperty(property);
        if (!setter || ![view respondsToSelector:getter] || ![view respondsToSelector:setter]) continue;
        UIColor *current = [view valueForKey:property];
        if (!current) {
            BOOL nullableColorProp = [property isEqualToString:@"activeColor"] ||
                                     [property isEqualToString:@"inactiveColor"] ||
                                     [property isEqualToString:@"fillColor"] ||
                                     [property isEqualToString:@"bodyColor"] ||
                                     [property isEqualToString:@"pinColor"] ||
                                     [property isEqualToString:@"boltColor"];
            if (!color || !nullableColorProp) continue;
        }
        if (color) {
            if (!originals[property] || (current && ![current isEqual:state.appliedColors[property]])) {
                originals[property] = current ?: (id)NSNull.null;
            }
            UIColor *target = [property isEqualToString:@"inactiveColor"] ? [color colorWithAlphaComponent:0.27] : color;
            if (![current isEqual:target]) {
                [view setValue:target forKey:property];
                changed = YES;
            }
            applied[property] = target;
        } else if ([current isEqual:state.appliedColors[property]] && originals[property]) {
            id original = originals[property];
            [view setValue:original == NSNull.null ? nil : original forKey:property];
            changed = YES;
        }
    }
    if (changed) {
        if (isBatteryView) {
            if ([view respondsToSelector:@selector(_updateBatteryFillColor)]) [view _updateBatteryFillColor];
            if ([view respondsToSelector:@selector(_updateBodyColors)]) [view _updateBodyColors];
        } else {
            if ([view respondsToSelector:@selector(_colorsDidChange)]) [view _colorsDidChange];
        }
    }
    state.originalColors = color ? originals : nil;
    state.appliedColors = color ? applied : nil;
}

static void updateIcon(I20IconState *state, NSString *key, UIView *foreground) {
    UIView *view = state.view;
    UIImage *image = key ? images[key] : nil;
    UIColor *color = key ? iconColor(key) : nil;
    state.key = key;
    CGFloat scale = key ? number([key stringByAppendingString:@"Scale"], 50, 180) / 100 : 1;
    CGFloat x = key ? number([key stringByAppendingString:@"X"], -35, 35) : 0;
    CGFloat y = key ? number([key stringByAppendingString:@"Y"], -12, 12) : 0;

    // Template artwork keeps the system's alpha and layout, including transition animations.
    UIImage *nativeImage = [view isKindOfClass:UIImageView.class] ? ((UIImageView *)view).image : nil;
    if (!image && color && nativeImage) image = nativeImage;
    if (image && foreground && view.superview && !CGRectIsEmpty(view.bounds)) {
        if (state.transformed && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) {
            view.transform = state.originalTransform;
        }
        state.transformed = NO;
        if (!state.replacement) {
            state.replacement = [[UIImageView alloc] init];
            state.replacement.contentMode = UIViewContentModeScaleAspectFit;
            state.replacement.userInteractionEnabled = NO;
            state.replacement.isAccessibilityElement = NO;
            state.emptyMask = [CALayer layer];
        }
        if (state.replacement.superview != foreground) [foreground addSubview:state.replacement];
        if (view.layer.mask != state.emptyMask) {
            state.oldMask = view.layer.mask;
            view.layer.mask = state.emptyMask;
        }
        UIImage *art = color
            ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
            : [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        if (state.replacement.image != art) state.replacement.image = art;
        state.replacement.tintColor = color;
        CGRect rect = [view convertRect:view.bounds toView:foreground];
        state.replacement.bounds = CGRectMake(0, 0, MAX(12, rect.size.width) * scale, MAX(11, rect.size.height) * scale);
        state.replacement.center = CGPointMake(CGRectGetMidX(rect) + x, CGRectGetMidY(rect) + y);
        state.replacement.alpha = view.alpha;
        state.replacement.hidden = view.hidden;
        recolor(state, nil);
        return;
    }

    [state.replacement removeFromSuperview];
    if (state.emptyMask && view.layer.mask == state.emptyMask) view.layer.mask = state.oldMask;
    state.oldMask = nil;
    recolor(state, color);
    if (state.transformed && CGAffineTransformEqualToTransform(view.transform, state.appliedTransform)) {
        if (scale == 1 && x == 0 && y == 0) view.transform = state.originalTransform;
    } else {
        state.originalTransform = view.transform;
    }
    state.transformed = scale != 1 || x != 0 || y != 0;
    if (state.transformed) {
        CGAffineTransform transform = CGAffineTransformScale(state.originalTransform, scale, scale);
        transform.tx += x;
        transform.ty += y;
        state.appliedTransform = transform;
        if (!CGAffineTransformEqualToTransform(view.transform, transform)) view.transform = transform;
    }
}

static UILabel *makeLabel(NSString *identifier) {
    UILabel *label = [[UILabel alloc] init];
    label.textAlignment = NSTextAlignmentCenter;
    label.userInteractionEnabled = NO;
    label.isAccessibilityElement = YES;
    label.accessibilityIdentifier = identifier;
    return label;
}

static BOOL visible(UIView *view, UIView *foreground) {
    if (!view || CGRectIsEmpty(view.bounds) || ![view isDescendantOfView:foreground]) return NO;
    for (; view && view != foreground; view = view.superview) {
        if (view.hidden || view.alpha < 0.02) return NO;
    }
    return YES;
}

static BOOL isBatteryLabel(NSString *identifier, UIView *view) {
    return [view isKindOfClass:UILabel.class] &&
        [identifier.lowercaseString hasPrefix:@"_uistatusbarbatteryitem"];
}

static void updateBatteryLabels(I20BarState *state, NSSet<UILabel *> *labels, UIColor *color) {
    for (UILabel *label in state.batteryLabels.keyEnumerator.allObjects) {
        if (![labels containsObject:label] || !color) {
            UIColor *applied = [state.appliedBatteryLabelColors objectForKey:label];
            id original = [state.batteryLabels objectForKey:label];
            if (applied && [label.textColor isEqual:applied]) {
                label.textColor = original == NSNull.null ? nil : original;
            }
            [state.batteryLabels removeObjectForKey:label];
            [state.appliedBatteryLabelColors removeObjectForKey:label];
        }
    }
    if (!color) return;
    for (UILabel *label in labels) {
        UIColor *applied = [state.appliedBatteryLabelColors objectForKey:label];
        if (![state.batteryLabels objectForKey:label] || (label.textColor && ![label.textColor isEqual:applied])) {
            [state.batteryLabels setObject:label.textColor ?: (id)NSNull.null forKey:label];
        }
        if (![label.textColor isEqual:color]) label.textColor = color;
        [state.appliedBatteryLabelColors setObject:color forKey:label];
    }
}

static BOOL isCarrierLabel(NSString *identifier, UIView *view) {
    if (![view isKindOfClass:UILabel.class] || ![identifier hasPrefix:@"_UIStatusBarCellular"]) return NO;
    return [identifier hasSuffix:@".nameDisplayIdentifier"] ||
        [identifier hasSuffix:@".dualSingleLineNameDisplayIdentifier"] ||
        [identifier hasSuffix:@".dualSingleLineNameAndTypeDisplayIdentifier"];
}

static void restoreCarrier(I20BarState *state) {
    UILabel *label = state.carrier;
    if (label && state.appliedCarrierText && [label.attributedText isEqualToAttributedString:state.appliedCarrierText]) {
        if (state.originalCarrierAttributedText) label.attributedText = state.originalCarrierAttributedText;
        else label.text = state.originalCarrierText;
        if (state.originalCarrierTextColor) label.textColor = state.originalCarrierTextColor;
    }
    state.carrier = nil;
    state.originalCarrierText = nil;
    state.originalCarrierAttributedText = nil;
    state.originalCarrierTextColor = nil;
    state.appliedCarrierText = nil;
    state.carrierName = nil;
    state.carrierLogo = nil;
    state.carrierRGB = NO;
}

static void applyFadeTransition(UIView *view) {
    if (!view || ![setting(@"StatusBarAnimations") boolValue]) return;
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.22;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [view.layer addAnimation:fade forKey:@"com.meow.ios20ss.fade"];
}

static uint64_t interfaceBytes(void) {
    struct ifaddrs *ifaddr = NULL;
    if (getifaddrs(&ifaddr) != 0) return 0;
    uint64_t total = 0;
    for (struct ifaddrs *ifa = ifaddr; ifa != NULL; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_data || ifa->ifa_addr == NULL || ifa->ifa_addr->sa_family != AF_LINK) continue;
        if (strcmp(ifa->ifa_name, "en0") == 0 || strncmp(ifa->ifa_name, "pdp_ip", 6) == 0) {
            struct if_data *data = (struct if_data *)ifa->ifa_data;
            total += (uint64_t)data->ifi_ibytes + (uint64_t)data->ifi_obytes;
        }
    }
    freeifaddrs(ifaddr);
    return total;
}

static NSString *formatSpeed(double bps) {
    if (bps < 1024.0) return @"";
    if (bps < 1024.0 * 1024.0) return [NSString stringWithFormat:@"%.0fK", bps / 1024.0];
    return [NSString stringWithFormat:@"%.1fM", bps / (1024.0 * 1024.0)];
}

static void setLayerPulsing(CALayer *layer, BOOL active) {
    if (!layer) return;
    if (active) {
        if (![layer animationForKey:NetPulseKey]) {
            CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"opacity"];
            anim.fromValue = @1.0;
            anim.toValue = @0.42;
            anim.duration = 0.65;
            anim.autoreverses = YES;
            anim.repeatCount = HUGE_VALF;
            anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [layer addAnimation:anim forKey:NetPulseKey];
        }
    } else if ([layer animationForKey:NetPulseKey]) {
        [layer removeAnimationForKey:NetPulseKey];
    }
}

static void updateNetworkVisuals(void) {
    BOOL pulseEnabled = [globalPreferences[@"NetworkPulse"] boolValue];
    BOOL speedEnabled = [globalPreferences[@"ShowNetworkSpeed"] boolValue];
    BOOL activeTraffic = pulseEnabled && currentNetBPS >= 1024.0;
    for (UIView *bar in bars.allObjects) {
        if (!bar.window) continue;
        I20BarState *state = objc_getAssociatedObject(bar, &barStateKey);
        if (!state) continue;
        for (UIView *view in state.icons.keyEnumerator.allObjects) {
            I20IconState *icon = [state.icons objectForKey:view];
            if ([icon.key isEqualToString:@"WiFi"] || [icon.key isEqualToString:@"Cellular"]) {
                CALayer *target = icon.replacement.superview ? icon.replacement.layer : view.layer;
                setLayerPulsing(target, activeTraffic);
            }
        }
        if (state.wifiImage && !state.wifiImage.hidden) setLayerPulsing(state.wifiImage.layer, activeTraffic);
        if (state.cellularImage && !state.cellularImage.hidden) setLayerPulsing(state.cellularImage.layer, activeTraffic);
        if (state.duoView && !state.duoView.hidden) setLayerPulsing(state.duoView.layer, activeTraffic);
        if (speedEnabled && state.speedLabel) {
            BOOL show = currentSpeedText.length > 0;
            if (show && ![state.speedLabel.text isEqualToString:currentSpeedText]) {
                applyFadeTransition(state.speedLabel);
                state.speedLabel.text = currentSpeedText;
            }
            if (state.speedLabel.hidden == show) state.speedLabel.hidden = !show;
        } else if (state.speedLabel && !state.speedLabel.hidden) {
            state.speedLabel.hidden = YES;
        }
    }
}

static void updateNetworkTimer(void) {
    BOOL needed = [globalPreferences[@"NetworkPulse"] boolValue] || [globalPreferences[@"ShowNetworkSpeed"] boolValue];
    if (!needed) {
        if (netTimer) {
            [netTimer invalidate];
            netTimer = nil;
        }
        currentNetBPS = 0.0;
        currentSpeedText = @"";
        lastNetBytes = 0;
        lastNetSampleTime = 0;
        updateNetworkVisuals();
        return;
    }
    if (netTimer) return;
    lastNetBytes = interfaceBytes();
    lastNetSampleTime = CACurrentMediaTime();
    netTimer = [NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(__unused NSTimer *timer) {
        CFTimeInterval now = CACurrentMediaTime();
        uint64_t bytes = interfaceBytes();
        CFTimeInterval dt = now - lastNetSampleTime;
        if (dt > 0.2 && bytes >= lastNetBytes) {
            currentNetBPS = (double)(bytes - lastNetBytes) / dt;
        } else {
            currentNetBPS = 0.0;
        }
        lastNetBytes = bytes;
        lastNetSampleTime = now;
        currentSpeedText = formatSpeed(currentNetBPS);
        updateNetworkVisuals();
    }];
    netTimer.tolerance = 0.25;
    [NSRunLoop.mainRunLoop addTimer:netTimer forMode:NSRunLoopCommonModes];
}

static void applyCarrierColor(I20BarState *state, UIColor *color) {
    UILabel *label = state.carrier;
    if (!label || !color || !state.appliedCarrierText) return;
    if (![label.attributedText isEqualToAttributedString:state.appliedCarrierText]) return;
    NSMutableAttributedString *text = [label.attributedText mutableCopy];
    if (!text.length) return;
    [text addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(0, text.length)];
    label.attributedText = text;
    label.textColor = color;
    state.appliedCarrierText = label.attributedText;
}

static void updateCarrier(I20BarState *state, UILabel *label) {
    NSString *name = I20CarrierText(setting(@"CarrierText"));
    UIImage *logo = images[@"Carrier"];
    BOOL rgb = rgbEnabled(@"Carrier");
    if (state.carrier != label || (!name.length && !logo && !rgb)) restoreCarrier(state);
    if (!label || (!name.length && !logo && !rgb)) return;
    BOOL stillApplied = state.appliedCarrierText && [label.attributedText isEqualToAttributedString:state.appliedCarrierText];
    if (stillApplied && [state.carrierName isEqualToString:name] && state.carrierLogo == logo && state.carrierRGB == rgb) return;
    if (!stillApplied) {
        state.originalCarrierText = label.text;
        state.originalCarrierAttributedText = label.attributedText;
        state.originalCarrierTextColor = label.textColor;
    }
    state.carrier = label;
    state.carrierName = name;
    state.carrierLogo = logo;
    state.carrierRGB = rgb;
    NSMutableDictionary *attributes = state.originalCarrierAttributedText.length
        ? [[state.originalCarrierAttributedText attributesAtIndex:0 effectiveRange:NULL] mutableCopy]
        : [NSMutableDictionary dictionary];
    UIFont *font = attributes[NSFontAttributeName] ?: label.font ?: [UIFont systemFontOfSize:12];
    attributes[NSFontAttributeName] = font;
    UIColor *baseColor = attributes[NSForegroundColorAttributeName] ?: state.originalCarrierTextColor ?: label.textColor;
    if (rgb) attributes[NSForegroundColorAttributeName] = rainbowColor();
    else if (baseColor) attributes[NSForegroundColorAttributeName] = baseColor;
    NSMutableAttributedString *text;
    if (logo.size.height > 0) {
        CGFloat width = MIN(42, 12 * logo.size.width / logo.size.height);
        CGFloat height = MIN(12, 42 * logo.size.height / logo.size.width);
        NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
        UIImageRenderingMode mode = rgb ? UIImageRenderingModeAlwaysTemplate : UIImageRenderingModeAlwaysOriginal;
        attachment.image = [logo imageWithRenderingMode:mode];
        attachment.bounds = CGRectMake(0, (font.capHeight - height) / 2, width, height);
        text = [[NSAttributedString attributedStringWithAttachment:attachment] mutableCopy];
        [text addAttributes:attributes range:NSMakeRange(0, text.length)];
    } else if (name.length) {
        text = [[NSMutableAttributedString alloc] initWithString:name attributes:attributes];
    } else {
        NSString *fallback = state.originalCarrierText ?: state.originalCarrierAttributedText.string ?: @"";
        text = state.originalCarrierAttributedText.length
            ? [state.originalCarrierAttributedText mutableCopy]
            : [[NSMutableAttributedString alloc] initWithString:fallback attributes:attributes];
        if (text.length && attributes[NSForegroundColorAttributeName]) {
            [text addAttribute:NSForegroundColorAttributeName value:attributes[NSForegroundColorAttributeName] range:NSMakeRange(0, text.length)];
        }
    }
    label.attributedText = text;
    applyFadeTransition(label);
    if (rgb && attributes[NSForegroundColorAttributeName]) label.textColor = attributes[NSForegroundColorAttributeName];
    else if (state.originalCarrierTextColor) label.textColor = state.originalCarrierTextColor;
    state.appliedCarrierText = label.attributedText;
}

static void applyVPNColor(I20BarState *state, UIColor *color) {
    if (!state.vpnImage.hidden) state.vpnImage.tintColor = color;
    if (state.vpn && !state.vpn.hidden) {
        state.vpn.textColor = color;
        state.vpn.layer.borderColor = color.CGColor;
    }
}

static NSString *activeBundleIdentifier(void) {
    id app = UIApplication.sharedApplication;
    SEL frontSel = NSSelectorFromString(@"_accessibilityFrontMostApplication");
    if ([app respondsToSelector:frontSel]) {
        id frontApp = ((id (*)(id, SEL))objc_msgSend)(app, frontSel);
        SEL bundleSel = NSSelectorFromString(@"bundleIdentifier");
        if (frontApp && [frontApp respondsToSelector:bundleSel]) {
            id bid = ((id (*)(id, SEL))objc_msgSend)(frontApp, bundleSel);
            if ([bid isKindOfClass:NSString.class] && [bid length] > 0) return bid;
        }
    }
    return @"com.apple.springboard";
}

static void activateBundle(NSString *bundleID) {
    NSString *bid = bundleID.length ? bundleID : @"com.apple.springboard";
    if (activeBundleID && [activeBundleID isEqualToString:bid]) return;
    activeBundleID = [bid copy];
    I20ClearNotificationsForApp(activeBundleID);
    NSDictionary *override = [appOverrides isKindOfClass:NSDictionary.class] ? appOverrides[bid] : nil;
    if (![override isKindOfClass:NSDictionary.class] || override.count == 0) {
        preferences = globalPreferences;
        images = globalImages;
        iconColors = globalColors;
        return;
    }
    NSDictionary *cachedPrefs = mergedPrefsCache[bid];
    if (!cachedPrefs) {
        NSMutableDictionary *mp = [globalPreferences mutableCopy] ?: [NSMutableDictionary dictionary];
        NSMutableDictionary *mi = [globalImages mutableCopy] ?: [NSMutableDictionary dictionary];
        NSMutableDictionary *mc = [globalColors mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *k in override) {
            mp[k] = override[k];
        }
        for (NSArray *entry in I20Icons()) {
            NSString *icon = entry[0];
            NSString *imgKey = I20ImageKey(icon);
            if (override[imgKey] != nil) {
                UIImage *img = I20ReadImage(override, icon);
                if (img) mi[icon] = img;
                else [mi removeObjectForKey:icon];
            }
            NSString *colKey = [icon stringByAppendingString:@"Color"];
            if (override[colKey] != nil) {
                UIColor *col = I20Color(override[colKey]);
                if (col) mc[icon] = col;
                else [mc removeObjectForKey:icon];
            }
        }
        if (override[@"DuoColor"] != nil) {
            UIColor *col = I20Color(override[@"DuoColor"]);
            if (col) mc[@"Duo"] = col;
            else [mc removeObjectForKey:@"Duo"];
        }
        mergedPrefsCache[bid] = cachedPrefs = mp;
        mergedImagesCache[bid] = mi;
        mergedColorsCache[bid] = mc;
    }
    preferences = cachedPrefs;
    images = mergedImagesCache[bid];
    iconColors = mergedColorsCache[bid];
}

static void startRGB(void) {
    if (rgbTimer) return;
    currentRainbowColor = [UIColor colorWithHue:fmod(CACurrentMediaTime(), 4.5) / 4.5 saturation:0.84 brightness:1 alpha:1];
    rgbTimer = [NSTimer timerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *timer) {
        BOOL active = NO;
        currentRainbowColor = [UIColor colorWithHue:fmod(CACurrentMediaTime(), 4.5) / 4.5 saturation:0.84 brightness:1 alpha:1];
        UIColor *color = currentRainbowColor;
        activateBundle(activeBundleIdentifier());
        if ([setting(@"Enabled") boolValue] || [setting(@"DuoEnabled") boolValue]) {
            for (UIView *bar in bars.allObjects) {
                if (!bar.window || bar.window.hidden || bar.hidden || bar.alpha < 0.02) continue;
                I20BarState *state = objc_getAssociatedObject(bar, &barStateKey);
                UIView *foreground = [bar foregroundView];
                for (UIView *view in state.icons.keyEnumerator.allObjects) {
                    I20IconState *icon = [state.icons objectForKey:view];
                    if (!rgbEnabled(icon.key) || !visible(view, foreground)) continue;
                    if (icon.replacement.superview) icon.replacement.tintColor = color;
                    else recolor(icon, color);
                    active = YES;
                }
                if (rgbEnabled(@"Battery")) {
                    for (UILabel *label in state.batteryLabels.keyEnumerator.allObjects) {
                        if (!visible(label, foreground)) continue;
                        label.textColor = color;
                        [state.appliedBatteryLabelColors setObject:color forKey:label];
                        active = YES;
                    }
                }
                if (rgbEnabled(@"Carrier") && state.carrier && visible(state.carrier, foreground)) {
                    applyCarrierColor(state, color);
                    active = YES;
                }
                if (state.wifiImage && !state.wifiImage.hidden && rgbEnabled(@"WiFi")) {
                    state.wifiImage.tintColor = color;
                    active = YES;
                }
                if (state.cellularImage && !state.cellularImage.hidden && rgbEnabled(@"Cellular")) {
                    state.cellularImage.tintColor = color;
                    active = YES;
                }
                if (rgbEnabled(@"Duo") && state.duoView && !state.duoView.hidden) {
                    [state.duoView applyAccentColor:color];
                    active = YES;
                }
                if (rgbEnabled(@"VPN") && ((state.vpn && !state.vpn.hidden) ||
                    (state.vpnImage && !state.vpnImage.hidden))) {
                    applyVPNColor(state, color);
                    active = YES;
                }
            }
        }
        if (!active) {
            [timer invalidate];
            rgbTimer = nil;
            currentRainbowColor = nil;
        }
    }];
    rgbTimer.tolerance = 0.02;
    [NSRunLoop.mainRunLoop addTimer:rgbTimer forMode:NSRunLoopCommonModes];
}

static CGRect freeSpace(UIView *foreground, I20BarState *state) {
    NSMutableArray<NSValue *> *occupied = [NSMutableArray array];
    for (UIView *child in foreground.subviews) {
        if (child == state.vpn || child == state.vpnImage || child == state.wifiImage ||
            child == state.cellularImage || child == state.duoView || child == state.speedLabel ||
            child.hidden || child.alpha < 0.02 || CGRectIsEmpty(child.frame)) continue;
        [occupied addObject:[NSValue valueWithCGRect:child.frame]];
    }
    [occupied sortUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        CGFloat first = CGRectGetMinX(a.CGRectValue), second = CGRectGetMinX(b.CGRectValue);
        return first < second ? NSOrderedAscending : first > second ? NSOrderedDescending : NSOrderedSame;
    }];
    CGFloat left = CGRectGetMinX(foreground.bounds) + 6;
    CGFloat right = CGRectGetMaxX(foreground.bounds) - 6;
    [occupied addObject:[NSValue valueWithCGRect:CGRectMake(right, 0, 0, 0)]];
    CGRect best = CGRectZero;
    for (NSValue *value in occupied) {
        CGRect item = value.CGRectValue;
        CGFloat end = MIN(right, CGRectGetMinX(item) - 4);
        CGFloat width = end - left;
        if (width >= best.size.width) best = CGRectMake(left, CGRectGetMinY(foreground.bounds), width, foreground.bounds.size.height);
        left = MAX(left, CGRectGetMaxX(item) + 4);
    }
    return best;
}

static BOOL wifiActive(id data) {
    id entry = [data respondsToSelector:@selector(wifiEntry)] ? [data wifiEntry] : nil;
    if ([entry respondsToSelector:@selector(isEnabled)] && [entry isEnabled]) return YES;
    // The iPhone 8 can omit the Wi-Fi item from the current status-bar layout.
    Class managerClass = NSClassFromString(@"SBWiFiManager");
    id manager = [managerClass respondsToSelector:@selector(sharedInstance)] ? [managerClass sharedInstance] : nil;
    return [manager respondsToSelector:@selector(currentNetworkName)] && [manager currentNetworkName].length > 0;
}

static BOOL cellularActive(id data) {
    if ([data respondsToSelector:@selector(cellularEntry)]) {
        id entry = [data cellularEntry];
        if ([entry respondsToSelector:@selector(isEnabled)] && [entry isEnabled]) return YES;
    }
    if ([data respondsToSelector:@selector(secondaryCellularEntry)]) {
        id entry = [data secondaryCellularEntry];
        if ([entry respondsToSelector:@selector(isEnabled)] && [entry isEnabled]) return YES;
    }
    return NO;
}

static BOOL isBreadcrumb(NSString *identifier) {
    NSString *lower = identifier.lowercaseString;
    return [lower containsString:@"breadcrumb"] ||
        [lower hasPrefix:@"_uistatusbarnavigationitem"] ||
        [lower hasPrefix:@"_uistatusbarbacknavigationitem"];
}

static void restoreHiddenMap(NSMapTable<UIView *, NSNumber *> *map) {
    if (!map.count) return;
    for (UIView *view in map.keyEnumerator.allObjects) {
        view.hidden = [[map objectForKey:view] boolValue];
    }
    [map removeAllObjects];
}

static void saveAndHide(NSMapTable<UIView *, NSNumber *> *map, UIView *view) {
    if (!view) return;
    if (![map objectForKey:view]) [map setObject:@(view.hidden) forKey:view];
    view.hidden = YES;
}

static void readDuoMetrics(id data, CGFloat *outLevel, BOOL *outCharging, BOOL *outLowPower, I20DuoConnection *outConn, BOOL *outVPN) {
    CGFloat level = 1.0;
    BOOL charging = NO;
    BOOL lowPower = NSProcessInfo.processInfo.isLowPowerModeEnabled;
    if (data && [data respondsToSelector:@selector(mainBatteryEntry)]) {
        id entry = [data mainBatteryEntry];
        if (entry) {
            if ([entry respondsToSelector:@selector(capacity)]) level = (CGFloat)[entry capacity] / 100.0;
            if ([entry respondsToSelector:@selector(state)]) {
                NSInteger st = [entry state];
                charging = (st == 1 || st == 2);
            }
            if ([entry respondsToSelector:@selector(saverModeActive)]) lowPower |= [entry saverModeActive];
        }
    } else {
        UIDevice *dev = UIDevice.currentDevice;
        dev.batteryMonitoringEnabled = YES;
        if (dev.batteryLevel >= 0.0f) level = dev.batteryLevel;
        charging = (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull);
    }
    I20DuoConnection conn = I20DuoConnectionNone;
    id air = (data && [data respondsToSelector:@selector(airplaneModeEntry)]) ? [data airplaneModeEntry] : nil;
    if (air && [air respondsToSelector:@selector(isEnabled)] && [air isEnabled]) {
        conn = I20DuoConnectionAirplane;
    } else if (wifiActive(data)) {
        conn = I20DuoConnectionWiFi;
    } else if (cellularActive(data)) {
        conn = I20DuoConnectionCellular;
    }
    id vpnEntry = (data && [data respondsToSelector:@selector(vpnEntry)]) ? [data vpnEntry] : nil;
    BOOL vpn = vpnEntry && [vpnEntry respondsToSelector:@selector(isEnabled)] && [vpnEntry isEnabled];
    if (outLevel) *outLevel = level;
    if (outCharging) *outCharging = charging;
    if (outLowPower) *outLowPower = lowPower;
    if (outConn) *outConn = conn;
    if (outVPN) *outVPN = vpn;
}

static void decorateBody(UIView *bar);

static void decorate(UIView *bar) {
    if (inDecorate) return;
    inDecorate = YES;
    decorateBody(bar);
    inDecorate = NO;
}

static void decorateBody(UIView *bar) {
    if (![bar respondsToSelector:@selector(foregroundView)] || ![bar respondsToSelector:@selector(displayItemStates)]) return;
    UIView *foreground = [bar foregroundView];
    if (!foreground || !bar.window) return;
    activateBundle(activeBundleIdentifier());
    I20BarState *state = objc_getAssociatedObject(bar, &barStateKey);
    BOOL enabled = [setting(@"Enabled") boolValue];
    BOOL duoEnabled = [setting(@"DuoEnabled") boolValue];
    BOOL speedEnabled = [globalPreferences[@"ShowNetworkSpeed"] boolValue];
    BOOL duoHideNative = duoEnabled && [setting(@"DuoHideNative") boolValue];
    BOOL hideCrumbs = [globalPreferences[@"HideBreadcrumbs"] boolValue];
    if (!state && !enabled && !hideCrumbs && !duoEnabled && !speedEnabled) return;
    if (!state) {
        state = [[I20BarState alloc] init];
        objc_setAssociatedObject(bar, &barStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (!hideCrumbs) restoreHiddenMap(state.hiddenBreadcrumbViews);
    if (!duoHideNative) restoreHiddenMap(state.hiddenDuoNativeViews);

    NSMutableSet<UIView *> *updated = [NSMutableSet set];
    NSMutableSet<UILabel *> *batteryLabels = [NSMutableSet set];
    BOOL nativeVPN = NO;
    BOOL nativeWiFi = NO;
    BOOL nativeCellular = NO;
    UILabel *carrier = nil;
    if (enabled || hideCrumbs || duoHideNative) {
        NSDictionary *items = [bar displayItemStates];
        for (id itemID in items) {
            id displayState = items[itemID];
            id item = [displayState respondsToSelector:@selector(displayItem)] ? [displayState displayItem] : nil;
            UIView *view = [item respondsToSelector:@selector(view)] ? [item view] : nil;
            NSString *identifier = [itemID description];
            if (hideCrumbs && view && isBreadcrumb(identifier)) {
                saveAndHide(state.hiddenBreadcrumbViews, view);
                continue;
            }
            if (duoHideNative && view) {
                NSString *keyCheck = iconKey(identifier, view);
                if (isBatteryLabel(identifier, view) ||
                    [keyCheck isEqualToString:@"WiFi"] ||
                    [keyCheck isEqualToString:@"Cellular"] ||
                    [keyCheck isEqualToString:@"Battery"]) {
                    saveAndHide(state.hiddenDuoNativeViews, view);
                    continue;
                }
            }
            if (!enabled || !visible(view, foreground) || [updated containsObject:view]) continue;
            if (isCarrierLabel(identifier, view)) carrier = (UILabel *)view;
            if (isBatteryLabel(identifier, view)) {
                [batteryLabels addObject:(UILabel *)view];
                continue;
            }
            NSString *key = iconKey(identifier, view);
            if (!key) continue;
            if ([key isEqualToString:@"WiFi"]) nativeWiFi = YES;
            if ([key isEqualToString:@"Cellular"]) nativeCellular = YES;
            if ([key isEqualToString:@"VPN"]) {
                nativeVPN = YES;
                if (![setting(@"VPNEnabled") boolValue]) continue;
            }
            if (!hasIconStyle(key)) continue;
            I20IconState *icon = [state.icons objectForKey:view];
            if (!icon) {
                icon = [[I20IconState alloc] init];
                icon.view = view;
                [state.icons setObject:icon forKey:view];
            }
            updateIcon(icon, key, foreground);
            if (rgbEnabled(key)) startRGB();
            [updated addObject:view];
        }
    }
    updateBatteryLabels(state, batteryLabels, enabled ? iconColor(@"Battery") : nil);
    if (rgbEnabled(@"Battery") && state.batteryLabels.count) startRGB();
    updateCarrier(state, carrier);
    if (rgbEnabled(@"Carrier") && state.carrier) startRGB();
    for (UIView *view in state.icons.keyEnumerator.allObjects) {
        if ([updated containsObject:view]) continue;
        updateIcon([state.icons objectForKey:view], nil, nil);
        [state.icons removeObjectForKey:view];
    }

    id data = [bar respondsToSelector:@selector(currentAggregatedData)] ? [bar currentAggregatedData] : nil;
    if (!data && [bar respondsToSelector:@selector(currentData)]) data = [bar currentData];
    id entry = [data respondsToSelector:@selector(vpnEntry)] ? [data vpnEntry] : nil;
    BOOL showVPN = enabled && [setting(@"VPNEnabled") boolValue] && !nativeVPN &&
        [entry respondsToSelector:@selector(isEnabled)] && [entry isEnabled];
    state.vpn.hidden = YES;
    state.vpnImage.hidden = YES;
    state.wifiImage.hidden = YES;
    state.cellularImage.hidden = YES;
    state.duoView.hidden = YES;
    if (!speedEnabled && state.speedLabel) state.speedLabel.hidden = YES;
    BOOL showWiFi = enabled && !duoHideNative && !nativeWiFi && hasIconStyle(@"WiFi") && wifiActive(data);
    BOOL showCellular = enabled && !duoHideNative && !nativeCellular && hasIconStyle(@"Cellular") && cellularActive(data);
    if (!showVPN && !showWiFi && !showCellular && !duoEnabled && !speedEnabled) return;

    CGRect gap = freeSpace(foreground, state);
    UIColor *systemColor = [bar respondsToSelector:@selector(foregroundColor)] ? [bar foregroundColor] : nil;
    CGFloat cursor = CGRectGetMaxX(gap);
    CGFloat baseline = CGRectGetMidY(gap) - 0.5;
    if (speedEnabled && gap.size.width >= 34.0) {
        if (!state.speedLabel) {
            state.speedLabel = makeLabel(@"iOs20sS.Speed");
            state.speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:9.0 weight:UIFontWeightSemibold];
            state.speedLabel.textAlignment = NSTextAlignmentRight;
            state.speedLabel.adjustsFontSizeToFitWidth = YES;
            state.speedLabel.minimumScaleFactor = 0.72;
        }
        if (state.speedLabel.superview != foreground) [foreground addSubview:state.speedLabel];
        state.speedLabel.textColor = systemColor ?: UIColor.labelColor;
        CGFloat sWidth = 36.0;
        CGFloat sHeight = 12.0;
        CGRect sf = CGRectMake(cursor - sWidth, baseline - sHeight / 2.0, sWidth, sHeight);
        if (!CGRectEqualToRect(state.speedLabel.frame, sf)) state.speedLabel.frame = sf;
        BOOL showSpd = currentSpeedText.length > 0;
        if (showSpd && ![state.speedLabel.text isEqualToString:currentSpeedText]) {
            state.speedLabel.text = currentSpeedText;
        }
        if (state.speedLabel.hidden == showSpd) state.speedLabel.hidden = !showSpd;
        if (showSpd) cursor -= sWidth + 3.0;
    }
    if (duoEnabled) {
        CGFloat dScale = number(@"DuoScale", 50, 180) / 100.0;
        BOOL dShowPct = [setting(@"DuoShowPercent") boolValue];
        BOOL dPulse = [setting(@"DuoChargingPulse") boolValue];
        CGFloat dWidth = (14.0 + (dShowPct ? 22.0 : 0.0)) * dScale;
        CGFloat dHeight = 14.0 * dScale;
        if (gap.size.width >= dWidth * 0.6) {
            if (!state.duoView) {
                state.duoView = [[I20DuoIconView alloc] initWithFrame:CGRectMake(0, 0, dWidth, dHeight)];
            }
            if (state.duoView.superview != foreground) [foreground addSubview:state.duoView];
            CGFloat level = 1.0;
            BOOL charging = NO, lowPower = NO, vpn = NO;
            I20DuoConnection conn = I20DuoConnectionNone;
            readDuoMetrics(data, &level, &charging, &lowPower, &conn, &vpn);
            state.duoView.frame = CGRectMake(cursor - dWidth + number(@"DuoX", -35, 35),
                baseline - dHeight / 2.0 + number(@"DuoY", -12, 12), dWidth, dHeight);
            [state.duoView updateWithBatteryLevel:level
                                         charging:charging
                                         lowPower:lowPower
                                       connection:conn
                                        vpnActive:vpn
                                      showPercent:dShowPct
                                            pulse:dPulse
                                            scale:dScale
                                            color:iconColor(@"Duo")
                                      systemColor:systemColor];
            state.duoView.hidden = NO;
            if (rgbEnabled(@"Duo")) startRGB();
            cursor -= dWidth + 4;
        }
    }
    CGFloat vpnScale = number(@"VPNScale", 50, 180) / 100;
    CGFloat vpnWidth = 25 * vpnScale;
    if (showVPN && gap.size.width >= vpnWidth) {
        UIColor *color = iconColor(@"VPN");
        if (images[@"VPN"]) {
            if (!state.vpnImage) {
                state.vpnImage = [[UIImageView alloc] init];
                state.vpnImage.contentMode = UIViewContentModeScaleAspectFit;
                state.vpnImage.accessibilityIdentifier = @"iOs20sS.VPNImage";
                state.vpnImage.accessibilityLabel = @"VPN";
                state.vpnImage.isAccessibilityElement = YES;
            }
            if (state.vpnImage.superview != foreground) [foreground addSubview:state.vpnImage];
            state.vpnImage.tintColor = color;
            state.vpnImage.image = color ? [images[@"VPN"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : images[@"VPN"];
            state.vpnImage.frame = CGRectMake(cursor - vpnWidth + number(@"VPNX", -35, 35),
                baseline - 5 * vpnScale + number(@"VPNY", -12, 12), vpnWidth, 10 * vpnScale);
            state.vpnImage.hidden = NO;
        } else {
            if (!state.vpn) state.vpn = makeLabel(@"iOs20sS.VPN");
            if (state.vpn.superview != foreground) [foreground addSubview:state.vpn];
            state.vpn.text = @"VPN";
            state.vpn.font = [UIFont systemFontOfSize:8 * vpnScale weight:UIFontWeightBold];
            state.vpn.textColor = color ?: systemColor ?: UIColor.labelColor;
            state.vpn.layer.borderColor = state.vpn.textColor.CGColor;
            state.vpn.layer.borderWidth = 1.0 / MAX(2, bar.window.screen.scale);
            state.vpn.layer.cornerRadius = 2;
            CGFloat height = 11 * vpnScale;
            state.vpn.frame = CGRectMake(cursor - vpnWidth + number(@"VPNX", -35, 35),
                baseline - height / 2 + number(@"VPNY", -12, 12), vpnWidth, height);
            state.vpn.hidden = NO;
        }
        if (rgbEnabled(@"VPN")) startRGB();
        cursor -= vpnWidth + 4;
    }
    if (showWiFi) {
        CGFloat scale = number(@"WiFiScale", 50, 180) / 100;
        CGFloat width = 15 * scale;
        CGFloat height = 11 * scale;
        if (cursor - CGRectGetMinX(gap) >= width) {
            if (!state.wifiImage) {
                state.wifiImage = [[UIImageView alloc] init];
                state.wifiImage.contentMode = UIViewContentModeScaleAspectFit;
                state.wifiImage.accessibilityIdentifier = @"iOs20sS.WiFi";
                state.wifiImage.accessibilityLabel = @"Wi-Fi";
                state.wifiImage.isAccessibilityElement = YES;
            }
            if (state.wifiImage.superview != foreground) [foreground addSubview:state.wifiImage];
            UIImage *image = images[@"WiFi"];
            UIColor *color = iconColor(@"WiFi");
            if (!image) {
                image = [UIImage systemImageNamed:@"wifi"];
                color = color ?: systemColor ?: UIColor.labelColor;
            }
            state.wifiImage.image = color
                ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
                : [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
            state.wifiImage.tintColor = color;
            CGRect wf = CGRectMake(cursor - width + number(@"WiFiX", -35, 35),
                baseline - height / 2 + number(@"WiFiY", -12, 12), width, height);
            if (!CGRectEqualToRect(state.wifiImage.frame, wf)) state.wifiImage.frame = wf;
            state.wifiImage.hidden = NO;
            if (rgbEnabled(@"WiFi")) startRGB();
            cursor -= width + 4;
        }
    }
    if (showCellular) {
        CGFloat scale = number(@"CellularScale", 50, 180) / 100;
        CGFloat width = 17 * scale;
        CGFloat height = 11 * scale;
        if (cursor - CGRectGetMinX(gap) >= width) {
            if (!state.cellularImage) {
                state.cellularImage = [[UIImageView alloc] init];
                state.cellularImage.contentMode = UIViewContentModeScaleAspectFit;
                state.cellularImage.accessibilityIdentifier = @"iOs20sS.Cellular";
                state.cellularImage.accessibilityLabel = @"Cellular";
                state.cellularImage.isAccessibilityElement = YES;
            }
            if (state.cellularImage.superview != foreground) [foreground addSubview:state.cellularImage];
            UIImage *image = images[@"Cellular"];
            UIColor *color = iconColor(@"Cellular");
            if (!image) {
                image = [UIImage systemImageNamed:@"cellularbars"];
                color = color ?: systemColor ?: UIColor.labelColor;
            }
            state.cellularImage.image = color
                ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
                : [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
            state.cellularImage.tintColor = color;
            CGRect cf = CGRectMake(cursor - width + number(@"CellularX", -35, 35),
                baseline - height / 2 + number(@"CellularY", -12, 12), width, height);
            if (!CGRectEqualToRect(state.cellularImage.frame, cf)) state.cellularImage.frame = cf;
            state.cellularImage.hidden = NO;
            if (rgbEnabled(@"Cellular")) startRGB();
        }
    }
}

static void reload(void) {
    globalPreferences = I20LoadPreferences();
    I20UpdateExtras(globalPreferences);
    id overrides = globalPreferences[@"AppOverrides"];
    appOverrides = [overrides isKindOfClass:NSDictionary.class] ? overrides : @{};
    mergedPrefsCache = [NSMutableDictionary dictionary];
    mergedImagesCache = [NSMutableDictionary dictionary];
    mergedColorsCache = [NSMutableDictionary dictionary];
    NSMutableDictionary *newImages = [NSMutableDictionary dictionary];
    NSMutableDictionary *newColors = [NSMutableDictionary dictionary];
    for (NSArray *entry in I20Icons()) {
        NSString *key = entry[0];
        UIImage *image = I20ReadImage(globalPreferences, key);
        if (image) newImages[key] = image;
        id colorVal = globalPreferences[[key stringByAppendingString:@"Color"]] ?: I20Default([key stringByAppendingString:@"Color"]);
        UIColor *color = I20Color(colorVal);
        if (color) newColors[key] = color;
    }
    UIColor *duoColor = I20Color(globalPreferences[@"DuoColor"] ?: @"");
    if (duoColor) newColors[@"Duo"] = duoColor;
    globalImages = newImages;
    globalColors = newColors;
    activeBundleID = nil;
    activateBundle(activeBundleIdentifier());
    updateNetworkTimer();
    for (UIView *bar in bars.allObjects) decorate(bar);
}

static void settingsChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{ reload(); });
}

static void trackedLayout(UIView *bar, SEL selector) {
    originalLayout(bar, selector);
    if (!bar.window) return;
    [bars addObject:bar];
    decorate(bar);
}

static void trackedMoveToWindow(UIView *bar, SEL selector) {
    originalMoveToWindow(bar, selector);
    if (bar.window) {
        [bars addObject:bar];
        decorate(bar);
    } else {
        [bars removeObject:bar];
    }
}

static void trackedData(UIView *bar, SEL selector, id data) {
    originalUpdateData(bar, selector, data);
    activateBundle(activeBundleIdentifier());
    if (bar.window && (([setting(@"Enabled") boolValue] &&
        ([setting(@"VPNEnabled") boolValue] || hasIconStyle(@"WiFi") || hasIconStyle(@"Cellular"))) ||
        [setting(@"DuoEnabled") boolValue])) [bar setNeedsLayout];
}

__attribute__((constructor)) static void install(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"_UIStatusBar");
        Method layout = class_getInstanceMethod(cls, @selector(layoutSubviews));
        Method move = class_getInstanceMethod(cls, @selector(didMoveToWindow));
        if (!layout || !move) return;
        bars = [NSHashTable weakObjectsHashTable];
        I20InstallExtras();
        reload();
        if (globalPreferences.count == 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                if (globalPreferences.count == 0) reload();
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                if (globalPreferences.count == 0) reload();
            });
        }
        IMP previousLayout = method_getImplementation(layout);
        originalLayout = (void *)class_replaceMethod(cls, @selector(layoutSubviews), (IMP)trackedLayout, method_getTypeEncoding(layout));
        if (!originalLayout) originalLayout = (void *)previousLayout;
        IMP previousMove = method_getImplementation(move);
        originalMoveToWindow = (void *)class_replaceMethod(cls, @selector(didMoveToWindow), (IMP)trackedMoveToWindow, method_getTypeEncoding(move));
        if (!originalMoveToWindow) originalMoveToWindow = (void *)previousMove;
        SEL update = NSSelectorFromString(@"_updateWithAggregatedData:");
        Method data = class_getInstanceMethod(cls, update);
        if (data && method_getNumberOfArguments(data) == 3) {
            char result[8] = {0};
            method_getReturnType(data, result, sizeof(result));
            if (result[0] == 'v') {
                IMP previousData = method_getImplementation(data);
                originalUpdateData = (void *)class_replaceMethod(cls, update, (IMP)trackedData, method_getTypeEncoding(data));
                if (!originalUpdateData) originalUpdateData = (void *)previousData;
            }
        }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, settingsChanged,
            I20Changed, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    });
}
