#import <UIKit/UIKit.h>

#define I20Domain @"com.meow.ios20ss"
#define I20Changed CFSTR("com.meow.ios20ss.settings-changed")
#define I20Preferences @"/var/mobile/Library/Preferences/com.meow.ios20ss.plist"
#define I20BackupDir @"/var/mobile/Library/Application Support/iOs20sS"
#define I20BackupPreferences @"/var/mobile/Library/Application Support/iOs20sS/settings-backup.plist"
#define I20FontBackup @"/var/mobile/Library/Application Support/iOs20sS/font-backup.plist"

static inline NSDictionary *I20LoadPreferences(void) {
    NSDictionary *primary = [NSDictionary dictionaryWithContentsOfFile:I20Preferences];
    if (primary.count > 0) return primary;
    NSDictionary *backup = [NSDictionary dictionaryWithContentsOfFile:I20BackupPreferences];
    if (backup.count > 0) return backup;
    return primary ?: @{};
}

static inline NSArray<NSArray<NSString *> *> *I20Icons(void) {
    return @[
        @[@"WiFi", @"Wi-Fi"], @[@"Cellular", @"Cellular"], @[@"VPN", @"VPN"],
        @[@"Battery", @"Battery"], @[@"Airplane", @"Airplane Mode"],
        @[@"Focus", @"Focus"], @[@"Carrier", @"Carrier"], @[@"Rotation", @"Rotation Lock"],
        @[@"Alarm", @"Alarm"], @[@"Location", @"Location"],
        @[@"Bluetooth", @"Bluetooth"], @[@"AirPlay", @"AirPlay"],
        @[@"Hotspot", @"Hotspot"], @[@"CarPlay", @"CarPlay"]
    ];
}

static inline id I20Default(NSString *key) {
    if ([key hasSuffix:@"Scale"]) return @100;
    if ([key hasSuffix:@"Color"] || [key hasSuffix:@"Text"]) return @"";
    if ([key isEqualToString:@"DuoHideNative"] || [key isEqualToString:@"DuoChargingPulse"]) return @1;
    if ([key isEqualToString:@"NotifIconRadius"]) return @-1;
    if ([key isEqualToString:@"RGBSpeed"]) return @0.12;
    if ([key isEqualToString:@"RGBPalette"]) return @"rainbow";
    return @0;
}

static inline BOOL I20SupportsRGB(NSString *key) {
    if ([key isEqualToString:@"Duo"]) return YES;
    for (NSArray<NSString *> *entry in I20Icons()) {
        if ([entry[0] isEqualToString:key ?: @""]) return YES;
    }
    return NO;
}

static inline NSString *I20CarrierText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    __block NSUInteger end = 0, count = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
        options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired
        usingBlock:^(__unused NSString *part, NSRange range, __unused NSRange enclosing, BOOL *stop) {
            end = NSMaxRange(range);
            if (++count == 24) *stop = YES;
        }];
    return [text substringToIndex:end];
}

static inline NSString *I20ImageKey(NSString *key) {
    return [key stringByAppendingString:@"ImageData"];
}

static inline UIImage *I20ReadImage(NSDictionary *settings, NSString *key) {
    id data = settings[I20ImageKey(key)];
    return [data isKindOfClass:NSData.class] ? [UIImage imageWithData:data] : nil;
}

static inline UIColor *I20Color(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *hex = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6 || [hex rangeOfCharacterFromSet:
        [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet]].location != NSNotFound) return nil;
    unsigned rgb = 0;
    [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
    return [UIColor colorWithRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
