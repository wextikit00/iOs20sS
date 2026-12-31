#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <math.h>

@interface UIFont (I20FontCompat)
+ (UIFont *)fontWithNameWithoutAFont:(NSString *)name size:(CGFloat)size;
@end

static NSString *const FontFile = @"/var/jb/Library/iOs20sSFonts/font.plist";
static NSString *const FontBackupFile = @"/var/mobile/Library/Application Support/iOs20sS/font-backup.plist";
static NSString *const QuicksandFile = @"/var/jb/Library/iOs20sSFonts/Quicksand.ttf";
static NSString *const QuicksandFallbackFile = @"/var/jb/Library/iOs20sSFonts/Nunito.ttf";
static NSString *const SystemRoundedFile = @"/System/Library/Fonts/CoreUI/SFUIRounded.ttf";
static NSString *const SystemSerifFile = @"/System/Library/Fonts/Core/NewYork.ttf";
static NSString *const SystemSerifItalicFile = @"/System/Library/Fonts/Core/NewYorkItalic.ttf";
static NSString *const SystemMonoFile = @"/System/Library/Fonts/Core/SFUIMono.ttf";
static NSString *const SystemMonoItalicFile = @"/System/Library/Fonts/Core/SFUIMonoItalic.ttf";

static BOOL nunitoRegistered = NO;
static CFStringRef const FontChanged = CFSTR("com.meow.ios20ss.font-changed");

static const uint32_t kTagWght = 0x77676874; // 'wght'
static const uint32_t kTagOpsz = 0x6F70737A; // 'opsz'

@interface I20FontChoice : NSObject
@property(nonatomic, copy) NSString *preset;
@property(nonatomic, copy) UIFontDescriptorSystemDesign design;
@property(nonatomic, assign) CGFontRef artwork;
@property(nonatomic, assign) CGFontRef italicArtwork;
@property(nonatomic, assign) BOOL variableWeight;
@property(nonatomic, assign) BOOL supportsOpsz;
@property(nonatomic, assign) CGFloat minWeight;
@property(nonatomic, assign) CGFloat maxWeight;
@property(nonatomic, copy) NSString *fallbackPostScriptName;
@property(nonatomic, assign) CGFontRef fallbackArtwork;
@property(nonatomic, strong) NSCache<NSNumber *, UIFont *> *cache;
@end

@implementation I20FontChoice
- (instancetype)init {
    if ((self = [super init])) {
        _minWeight = 400.0;
        _maxWeight = 700.0;
        _cache = [[NSCache alloc] init];
        _cache.countLimit = 128;
    }
    return self;
}
- (void)dealloc {
    if (_artwork) CGFontRelease(_artwork);
    if (_italicArtwork) CGFontRelease(_italicArtwork);
    if (_fallbackArtwork) CGFontRelease(_fallbackArtwork);
}
@end

@interface I20FontSettings : NSObject
@property(atomic, strong) I20FontChoice *choice;
@end
@implementation I20FontSettings
@end

static I20FontSettings *fontSettings;
static _Thread_local NSUInteger depth;

static UIFont *(*originalSystem)(id, SEL, CGFloat);
static UIFont *(*originalWeighted)(id, SEL, CGFloat, UIFontWeight);
static UIFont *(*originalBold)(id, SEL, CGFloat);
static UIFont *(*originalItalic)(id, SEL, CGFloat);
static UIFont *(*originalPreferred)(id, SEL, UIFontTextStyle);
static UIFont *(*originalPreferredWithTraits)(id, SEL, UIFontTextStyle, UITraitCollection *);

static BOOL hasFontWithoutAFont;

static CGFontRef loadCGFont(NSString *path) {
    if (!path.length) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithFilename(path.fileSystemRepresentation);
    if (!provider) return NULL;
    CGFontRef font = CGFontCreateWithDataProvider(provider);
    CGDataProviderRelease(provider);
    return font;
}

static CGFloat cssWeightFromUIFontWeight(UIFontWeight w) {
    if (w <= -0.7) return 200.0;
    if (w <= -0.3) return 300.0;
    if (w < 0.15) return 400.0;
    if (w < 0.27) return 500.0;
    if (w < 0.36) return 600.0;
    if (w < 0.5) return 700.0;
    if (w < 0.65) return 800.0;
    return 900.0;
}

static CGFloat extractWeight(UIFont *font, BOOL bold, NSNumber *explicitWeight) {
    if (explicitWeight) return cssWeightFromUIFontWeight((UIFontWeight)explicitWeight.doubleValue);
    NSDictionary *traits = [font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute];
    if ([traits isKindOfClass:NSDictionary.class]) {
        id weightNum = traits[UIFontWeightTrait];
        if ([weightNum respondsToSelector:@selector(doubleValue)]) {
            CGFloat css = cssWeightFromUIFontWeight((UIFontWeight)[weightNum doubleValue]);
            return bold ? MAX(css, 700.0) : css;
        }
    }
    return bold ? 700.0 : 400.0;
}

static NSInteger weightBucket(CGFloat cssWeight) {
    if (cssWeight <= 250.0) return 200;
    if (cssWeight <= 350.0) return 300;
    if (cssWeight <= 450.0) return 400;
    if (cssWeight <= 550.0) return 500;
    if (cssWeight <= 650.0) return 600;
    if (cssWeight <= 750.0) return 700;
    if (cssWeight <= 850.0) return 800;
    return 900;
}

static UIFont *fontFromCTFont(CTFontRef source) {
    if (!source) return nil;
    id candidate = (__bridge id)source;
    if ([candidate respondsToSelector:@selector(fontDescriptor)]) return candidate;
    NSString *name = CFBridgingRelease(CTFontCopyPostScriptName(source));
    CGFloat size = CTFontGetSize(source);
    if (hasFontWithoutAFont) {
        return [UIFont fontWithNameWithoutAFont:name size:size];
    }
    return [UIFont fontWithName:name size:size];
}

static UIFont *namedPreset(UIFontDescriptorSystemDesign design, CGFloat size, BOOL bold, BOOL italic) {
    NSString *name = nil;
    if ([design isEqualToString:UIFontDescriptorSystemDesignSerif]) {
        name = bold ? (italic ? @"Georgia-BoldItalic" : @"Georgia-Bold")
            : (italic ? @"Georgia-Italic" : @"Georgia");
    } else if ([design isEqualToString:UIFontDescriptorSystemDesignMonospaced]) {
        name = bold ? (italic ? @"Menlo-BoldItalic" : @"Menlo-Bold")
            : (italic ? @"Menlo-Italic" : @"Menlo-Regular");
    } else if ([design isEqualToString:UIFontDescriptorSystemDesignRounded]) {
        name = bold ? @"ArialRoundedMTBold" : nil;
    }
    if (!name) return nil;
    CTFontRef source = CTFontCreateWithName((__bridge CFStringRef)name, size, NULL);
    UIFont *candidate = fontFromCTFont(source);
    if (source) CFRelease(source);
    return candidate;
}

static CTFontDescriptorRef makeVariableDescriptor(I20FontChoice *choice, CGFloat size, CGFloat targetWeight) {
    NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
    if (choice.variableWeight) {
        CGFloat clamped = fmin(choice.maxWeight, fmax(choice.minWeight, targetWeight));
        NSMutableDictionary *vars = [NSMutableDictionary dictionaryWithObject:@(clamped) forKey:@(kTagWght)];
        if (choice.supportsOpsz) {
            vars[@(kTagOpsz)] = @(fmin(256.0, fmax(12.0, size)));
        }
        attrs[(id)kCTFontVariationAttribute] = vars;
    }
    if (choice.fallbackPostScriptName.length) {
        CGFloat fbWeight = fmin(900.0, fmax(200.0, targetWeight));
        NSMutableDictionary *fbAttrs = [NSMutableDictionary dictionary];
        fbAttrs[(id)kCTFontNameAttribute] = choice.fallbackPostScriptName;
        fbAttrs[(id)kCTFontURLAttribute] = [NSURL fileURLWithPath:QuicksandFallbackFile];
        fbAttrs[(id)kCTFontVariationAttribute] = @{@(kTagWght): @(fbWeight)};
        CTFontDescriptorRef fbDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)fbAttrs);
        if (fbDesc) {
            attrs[(id)kCTFontCascadeListAttribute] = @[(__bridge id)fbDesc];
            CFRelease(fbDesc);
        }
    }
    return attrs.count ? CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs) : NULL;
}

static UIFontDescriptor *fallbackDescriptor(CGFloat size, BOOL bold) {
    CTFontRef native = CTFontCreateUIFontForLanguage(bold ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem,
        size, NULL);
    if (!native) return nil;
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(native);
    CFRelease(native);
    NSDictionary *attributes = CFBridgingRelease(CTFontDescriptorCopyAttributes(descriptor));
    CFRelease(descriptor);
    return [UIFontDescriptor fontDescriptorWithFontAttributes:attributes];
}

static UIFont *styled(UIFont *font, I20FontChoice *choice, BOOL bold, BOOL italic, NSNumber *explicitWeight) {
    if (!choice || !font || font.pointSize <= 0) return font;
    UIFontDescriptorSymbolicTraits traits = font.fontDescriptor.symbolicTraits;
    bold |= (traits & UIFontDescriptorTraitBold) != 0;
    italic |= (traits & UIFontDescriptorTraitItalic) != 0;
    CGFloat cssWeight = extractWeight(font, bold, explicitWeight);
    NSInteger wBucket = weightBucket(cssWeight);
    NSNumber *cacheKey = @(((NSInteger)llround(font.pointSize * 2.0) << 5) | ((wBucket / 100) << 1) | (italic ? 1 : 0));
    UIFont *cached = [choice.cache objectForKey:cacheKey];
    if (cached) return cached;

    if (choice.artwork) {
        CGFontRef baseCG = (italic && choice.italicArtwork) ? choice.italicArtwork : choice.artwork;
        CTFontDescriptorRef varDescriptor = makeVariableDescriptor(choice, font.pointSize, (CGFloat)wBucket);
        CTFontRef source = CTFontCreateWithGraphicsFont(baseCG, font.pointSize, NULL, varDescriptor);
        if (varDescriptor) CFRelease(varDescriptor);
        if (!source) return font;
        BOOL needSynthItalic = italic && !choice.italicArtwork;
        CTFontSymbolicTraits mask = (choice.variableWeight ? 0 : (bold ? kCTFontBoldTrait : 0))
            | (needSynthItalic ? kCTFontItalicTrait : 0);
        CTFontRef variant = mask ? CTFontCreateCopyWithSymbolicTraits(source, 0, NULL, mask, mask) : NULL;
        UIFont *candidate = fontFromCTFont(variant ?: source);
        if (variant) CFRelease(variant);
        CFRelease(source);
        if (candidate) {
            [choice.cache setObject:candidate forKey:cacheKey];
            return candidate;
        }
        return font;
    }

    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithDesign:choice.design];
    if (!descriptor) {
        descriptor = [fallbackDescriptor(font.pointSize, bold) fontDescriptorWithDesign:choice.design];
    }
    if (italic && descriptor && !(descriptor.symbolicTraits & UIFontDescriptorTraitItalic)) {
        descriptor = [descriptor fontDescriptorWithSymbolicTraits:descriptor.symbolicTraits | UIFontDescriptorTraitItalic] ?: descriptor;
    }
    if (descriptor && !hasFontWithoutAFont) {
        CTFontDescriptorRef description = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)descriptor.fontAttributes);
        CTFontRef source = description ? CTFontCreateWithFontDescriptor(description, font.pointSize, NULL) : NULL;
        UIFont *preferred = fontFromCTFont(source);
        if (source) CFRelease(source);
        if (description) CFRelease(description);
        if (preferred) {
            [choice.cache setObject:preferred forKey:cacheKey];
            return preferred;
        }
    }
    UIFont *fallback = namedPreset(choice.design, font.pointSize, bold, italic);
    if (fallback) [choice.cache setObject:fallback forKey:cacheKey];
    return fallback ?: font;
}

static UIFont *systemFont(id cls, SEL selector, CGFloat size) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalSystem(cls, selector, size);
    depth++;
    UIFont *result = styled(originalSystem(cls, selector, size), choice, NO, NO, @(UIFontWeightRegular));
    depth--;
    return result;
}

static UIFont *weightedFont(id cls, SEL selector, CGFloat size, UIFontWeight weight) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalWeighted(cls, selector, size, weight);
    depth++;
    UIFont *result = styled(originalWeighted(cls, selector, size, weight), choice, weight >= UIFontWeightSemibold, NO, @(weight));
    depth--;
    return result;
}

static UIFont *boldFont(id cls, SEL selector, CGFloat size) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalBold(cls, selector, size);
    depth++;
    UIFont *result = styled(originalBold(cls, selector, size), choice, YES, NO, @(UIFontWeightBold));
    depth--;
    return result;
}

static UIFont *italicFont(id cls, SEL selector, CGFloat size) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalItalic(cls, selector, size);
    depth++;
    UIFont *result = styled(originalItalic(cls, selector, size), choice, NO, YES, @(UIFontWeightRegular));
    depth--;
    return result;
}

static UIFont *preferredFont(id cls, SEL selector, UIFontTextStyle style) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalPreferred(cls, selector, style);
    depth++;
    UIFont *result = styled(originalPreferred(cls, selector, style), choice, NO, NO, nil);
    depth--;
    return result;
}

static UIFont *preferredWithTraits(id cls, SEL selector, UIFontTextStyle style, UITraitCollection *traits) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalPreferredWithTraits(cls, selector, style, traits);
    depth++;
    UIFont *result = styled(originalPreferredWithTraits(cls, selector, style, traits), choice, NO, NO, nil);
    depth--;
    return result;
}

static BOOL ensureNunitoRegistered(I20FontChoice *choice) {
    CGFontRef fbFont = loadCGFont(QuicksandFallbackFile);
    if (!fbFont) return NO;
    if (!nunitoRegistered) {
        CFErrorRef error = NULL;
        BOOL ok = CTFontManagerRegisterFontsForURL(
            (__bridge CFURLRef)[NSURL fileURLWithPath:QuicksandFallbackFile],
            kCTFontManagerScopeProcess, &error);
        if (ok || (error && CFErrorGetCode(error) == kCTFontManagerErrorAlreadyRegistered)) {
            nunitoRegistered = YES;
        }
        if (error) CFRelease(error);
    }
    choice.fallbackArtwork = fbFont;
    if (nunitoRegistered) {
        choice.fallbackPostScriptName = CFBridgingRelease(CGFontCopyPostScriptName(fbFont));
    }
    return nunitoRegistered;
}

static void reloadFont(void) {
    NSDictionary *configuration = [NSDictionary dictionaryWithContentsOfFile:FontFile];
    if (!configuration.count) configuration = [NSDictionary dictionaryWithContentsOfFile:FontBackupFile];
    NSString *preset = configuration[@"preset"];
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    id appPresets = configuration[@"appPresets"];
    if ([appPresets isKindOfClass:NSDictionary.class] && bundleID.length) {
        id appPreset = appPresets[bundleID];
        if ([appPreset isKindOfClass:NSString.class] && [appPreset length] > 0) {
            preset = appPreset;
        }
    }
    if (![preset isKindOfClass:NSString.class] || [preset isEqualToString:@"system"]) {
        fontSettings.choice = nil;
        return;
    }

    I20FontChoice *choice = [[I20FontChoice alloc] init];
    choice.preset = preset;

    if ([preset isEqualToString:@"custom"]) {
        NSData *bytes = configuration[@"fontData"];
        if ([bytes isKindOfClass:NSData.class] && bytes.length > 0 && bytes.length <= 16 * 1024 * 1024) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
            if (provider) {
                choice.artwork = CGFontCreateWithDataProvider(provider);
                CGDataProviderRelease(provider);
            }
        }
    } else if ([preset isEqualToString:@"rounded"]) {
        // Load Apple's SF Pro Rounded directly (full 66/66 Cyrillic + punctuation), bypassing AFont's AvenirNext swap.
        choice.design = UIFontDescriptorSystemDesignRounded;
        choice.artwork = loadCGFont(SystemRoundedFile);
        if (choice.artwork) {
            choice.variableWeight = YES;
            choice.minWeight = 200.0;
            choice.maxWeight = 900.0;
        }
    } else if ([preset isEqualToString:@"serif"]) {
        // Load Apple's New York directly (full 66/66 Cyrillic + italic + optical sizing).
        choice.design = UIFontDescriptorSystemDesignSerif;
        choice.artwork = loadCGFont(SystemSerifFile);
        choice.italicArtwork = loadCGFont(SystemSerifItalicFile);
        if (choice.artwork) {
            choice.variableWeight = YES;
            choice.supportsOpsz = YES;
            choice.minWeight = 400.0;
            choice.maxWeight = 900.0;
        }
    } else if ([preset isEqualToString:@"monospaced"]) {
        // Load Apple's SF Mono directly (full 66/66 Cyrillic + italic).
        choice.design = UIFontDescriptorSystemDesignMonospaced;
        choice.artwork = loadCGFont(SystemMonoFile);
        choice.italicArtwork = loadCGFont(SystemMonoItalicFile);
        if (choice.artwork) {
            choice.variableWeight = YES;
            choice.minWeight = 300.0;
            choice.maxWeight = 900.0;
        }
    } else if ([preset isEqualToString:@"quicksand"]) {
        // Quicksand has 0/66 Cyrillic; pair it with Nunito (66/66 Cyrillic + PL/DE/FR + matching rounded geometry).
        choice.artwork = loadCGFont(QuicksandFile);
        if (choice.artwork) {
            choice.variableWeight = YES;
            choice.minWeight = 300.0;
            choice.maxWeight = 700.0;
            ensureNunitoRegistered(choice);
        } else {
            // Fall back straight to Nunito if Quicksand is missing.
            choice.artwork = loadCGFont(QuicksandFallbackFile);
            if (choice.artwork) {
                choice.variableWeight = YES;
                choice.minWeight = 200.0;
                choice.maxWeight = 900.0;
            }
        }
    }
    fontSettings.choice = choice.design || choice.artwork ? choice : nil;
}

static void fontChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{ reloadFont(); });
}

static IMP hook(Class meta, SEL selector, IMP implementation) {
    Method method = class_getInstanceMethod(meta, selector);
    if (!method) return NULL;
    IMP previous = method_getImplementation(method);
    return class_replaceMethod(meta, selector, implementation, method_getTypeEncoding(method)) ?: previous;
}

__attribute__((constructor)) static void installFonts(void) {
    if (![[NSBundle.mainBundle.bundlePath pathExtension] isEqualToString:@"app"]) return;
    hasFontWithoutAFont = [UIFont respondsToSelector:@selector(fontWithNameWithoutAFont:size:)];
    fontSettings = [[I20FontSettings alloc] init];
    reloadFont();
    Class meta = object_getClass(UIFont.class);
    originalSystem = (void *)hook(meta, @selector(systemFontOfSize:), (IMP)systemFont);
    originalWeighted = (void *)hook(meta, @selector(systemFontOfSize:weight:), (IMP)weightedFont);
    originalBold = (void *)hook(meta, @selector(boldSystemFontOfSize:), (IMP)boldFont);
    originalItalic = (void *)hook(meta, @selector(italicSystemFontOfSize:), (IMP)italicFont);
    originalPreferred = (void *)hook(meta, @selector(preferredFontForTextStyle:), (IMP)preferredFont);
    originalPreferredWithTraits = (void *)hook(meta, @selector(preferredFontForTextStyle:compatibleWithTraitCollection:),
        (IMP)preferredWithTraits);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, fontChanged,
        FontChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
