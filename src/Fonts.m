#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>

@interface UIFont (I20FontCompat)
+ (UIFont *)fontWithNameWithoutAFont:(NSString *)name size:(CGFloat)size;
@end

static NSString *const FontFile = @"/var/jb/Library/iOs20sSFonts/font.plist";
static NSString *const FontBackupFile = @"/var/mobile/Library/Application Support/iOs20sS/font-backup.plist";
static NSString *const QuicksandFile = @"/var/jb/Library/iOs20sSFonts/Quicksand.ttf";
static NSString *const QuicksandFallbackFile = @"/var/jb/Library/iOs20sSFonts/Nunito.ttf";
static BOOL nunitoRegistered = NO;
static CFStringRef const FontChanged = CFSTR("com.meow.ios20ss.font-changed");

@interface I20FontChoice : NSObject
@property(nonatomic, copy) UIFontDescriptorSystemDesign design;
@property(nonatomic, assign) CGFontRef artwork;
@property(nonatomic, assign) BOOL variableWeight;
@property(nonatomic, copy) NSString *fallbackPostScriptName;
@property(nonatomic, assign) CTFontDescriptorRef regularDescriptor;
@property(nonatomic, assign) CTFontDescriptorRef boldDescriptor;
@property(nonatomic, strong) NSCache<NSNumber *, UIFont *> *cache;
@end
@implementation I20FontChoice
- (instancetype)init {
    if ((self = [super init])) {
        _cache = [[NSCache alloc] init];
        _cache.countLimit = 96;
    }
    return self;
}
- (void)dealloc {
    if (_artwork) CGFontRelease(_artwork);
    if (_regularDescriptor) CFRelease(_regularDescriptor);
    if (_boldDescriptor) CFRelease(_boldDescriptor);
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

static BOOL hasFontWithoutAFont;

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
    if ([design isEqualToString:UIFontDescriptorSystemDesignRounded]) {
        name = bold ? (italic ? @"AvenirNext-DemiBoldItalic" : @"AvenirNext-DemiBold")
            : (italic ? @"AvenirNext-Italic" : @"AvenirNext-Regular");
    } else if ([design isEqualToString:UIFontDescriptorSystemDesignSerif]) {
        name = bold ? (italic ? @"Georgia-BoldItalic" : @"Georgia-Bold")
            : (italic ? @"Georgia-Italic" : @"Georgia");
    } else if ([design isEqualToString:UIFontDescriptorSystemDesignMonospaced]) {
        name = bold ? (italic ? @"Menlo-BoldItalic" : @"Menlo-Bold")
            : (italic ? @"Menlo-Italic" : @"Menlo-Regular");
    }
    if (!name) return nil;
    CTFontRef source = CTFontCreateWithName((__bridge CFStringRef)name, size, NULL);
    UIFont *candidate = fontFromCTFont(source);
    if (source) CFRelease(source);
    return candidate;
}

static CTFontDescriptorRef variationDescriptor(BOOL variableWeight, NSString *fallbackName, BOOL bold) {
    NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
    if (variableWeight) {
        attrs[(id)kCTFontVariationAttribute] = @{@(0x77676874): @(bold ? 700.0 : 400.0)};
    }
    if (fallbackName.length) {
        NSDictionary *fbAttrs = @{
            (id)kCTFontNameAttribute: fallbackName,
            (id)kCTFontVariationAttribute: @{@(0x77676874): @(bold ? 700.0 : 400.0)}
        };
        CTFontDescriptorRef fbDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)fbAttrs);
        if (fbDesc) {
            attrs[(id)kCTFontCascadeListAttribute] = @[(__bridge id)fbDesc];
            CFRelease(fbDesc);
        }
    }
    return attrs.count ? CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs) : NULL;
}

static UIFont *styled(UIFont *font, I20FontChoice *choice, BOOL bold, BOOL italic) {
    if (!choice || !font || font.pointSize <= 0) return font;
    UIFontDescriptorSymbolicTraits traits = font.fontDescriptor.symbolicTraits;
    bold |= (traits & UIFontDescriptorTraitBold) != 0;
    italic |= (traits & UIFontDescriptorTraitItalic) != 0;
    if (choice.artwork) {
        NSNumber *cacheKey = @(((NSInteger)llround(font.pointSize * 2.0) << 2) | (bold ? 2 : 0) | (italic ? 1 : 0));
        UIFont *cached = [choice.cache objectForKey:cacheKey];
        if (cached) return cached;

        CTFontDescriptorRef varDescriptor = bold ? choice.boldDescriptor : choice.regularDescriptor;
        CTFontRef source = CTFontCreateWithGraphicsFont(choice.artwork, font.pointSize, NULL, varDescriptor);
        if (!source) return font;
        CTFontSymbolicTraits mask = (choice.variableWeight ? 0 : (bold ? kCTFontBoldTrait : 0)) | (italic ? kCTFontItalicTrait : 0);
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
    NSNumber *cacheKey = @(((NSInteger)llround(font.pointSize * 2.0) << 2) | (bold ? 2 : 0) | (italic ? 1 : 0));
    UIFont *cached = [choice.cache objectForKey:cacheKey];
    if (cached) return cached;
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithDesign:choice.design];
    if (!descriptor) {
        descriptor = [fallbackDescriptor(font.pointSize, bold) fontDescriptorWithDesign:choice.design];
    }
    if (italic && descriptor && !(descriptor.symbolicTraits & UIFontDescriptorTraitItalic)) {
        descriptor = [descriptor fontDescriptorWithSymbolicTraits:descriptor.symbolicTraits | UIFontDescriptorTraitItalic] ?: descriptor;
    }
    if (descriptor && hasFontWithoutAFont) {
        UIFont *preferred = namedPreset(choice.design, font.pointSize, bold, italic);
        if (preferred) {
            [choice.cache setObject:preferred forKey:cacheKey];
            return preferred;
        }
    }
    if (descriptor) {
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
    UIFont *result = styled(originalSystem(cls, selector, size), choice, NO, NO);
    depth--;
    return result;
}

static UIFont *weightedFont(id cls, SEL selector, CGFloat size, UIFontWeight weight) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalWeighted(cls, selector, size, weight);
    depth++;
    UIFont *result = styled(originalWeighted(cls, selector, size, weight), choice, weight >= UIFontWeightSemibold, NO);
    depth--;
    return result;
}

static UIFont *boldFont(id cls, SEL selector, CGFloat size) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalBold(cls, selector, size);
    depth++;
    UIFont *result = styled(originalBold(cls, selector, size), choice, YES, NO);
    depth--;
    return result;
}

static UIFont *italicFont(id cls, SEL selector, CGFloat size) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalItalic(cls, selector, size);
    depth++;
    UIFont *result = styled(originalItalic(cls, selector, size), choice, NO, YES);
    depth--;
    return result;
}

static UIFont *preferredFont(id cls, SEL selector, UIFontTextStyle style) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalPreferred(cls, selector, style);
    depth++;
    UIFont *result = styled(originalPreferred(cls, selector, style), choice, NO, NO);
    depth--;
    return result;
}

static UIFont *preferredWithTraits(id cls, SEL selector, UIFontTextStyle style, UITraitCollection *traits) {
    I20FontChoice *choice = depth ? nil : fontSettings.choice;
    if (!choice) return originalPreferredWithTraits(cls, selector, style, traits);
    depth++;
    UIFont *result = styled(originalPreferredWithTraits(cls, selector, style, traits), choice, NO, NO);
    depth--;
    return result;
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
    if ([preset isEqualToString:@"custom"]) {
        NSData *bytes = configuration[@"fontData"];
        if ([bytes isKindOfClass:NSData.class] && bytes.length > 0 && bytes.length <= 16 * 1024 * 1024) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
            if (provider) {
                choice.artwork = CGFontCreateWithDataProvider(provider);
                CGDataProviderRelease(provider);
            }
        }
    } else if ([preset isEqualToString:@"quicksand"]) {
        CGDataProviderRef provider = CGDataProviderCreateWithFilename(QuicksandFile.fileSystemRepresentation);
        if (provider) {
            choice.artwork = CGFontCreateWithDataProvider(provider);
            choice.variableWeight = YES;
            CGDataProviderRelease(provider);
        }
        CGDataProviderRef fbProvider = CGDataProviderCreateWithFilename(QuicksandFallbackFile.fileSystemRepresentation);
        if (fbProvider) {
            CGFontRef fbFont = CGFontCreateWithDataProvider(fbProvider);
            if (fbFont) {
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
                if (nunitoRegistered) {
                    choice.fallbackPostScriptName = CFBridgingRelease(CGFontCopyPostScriptName(fbFont));
                }
                CGFontRelease(fbFont);
            }
            CGDataProviderRelease(fbProvider);
        }
        if (choice.artwork) {
            choice.regularDescriptor = variationDescriptor(YES, choice.fallbackPostScriptName, NO);
            choice.boldDescriptor = variationDescriptor(YES, choice.fallbackPostScriptName, YES);
        }
    } else {
        NSDictionary *designs = @{
            @"rounded": UIFontDescriptorSystemDesignRounded,
            @"serif": UIFontDescriptorSystemDesignSerif,
            @"monospaced": UIFontDescriptorSystemDesignMonospaced
        };
        choice.design = designs[preset];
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
