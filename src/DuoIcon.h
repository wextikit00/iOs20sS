#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, I20DuoConnection) {
    I20DuoConnectionNone = 0,
    I20DuoConnectionCellular,
    I20DuoConnectionWiFi,
    I20DuoConnectionAirplane
};

@interface I20DuoIconView : UIView
- (void)updateWithBatteryLevel:(CGFloat)level
                      charging:(BOOL)charging
                      lowPower:(BOOL)lowPower
                    connection:(I20DuoConnection)connection
                     vpnActive:(BOOL)vpnActive
                   showPercent:(BOOL)showPercent
                         pulse:(BOOL)pulse
                         scale:(CGFloat)scale
                         color:(UIColor *)overrideColor
                   systemColor:(UIColor *)systemColor;
- (void)applyAccentColor:(UIColor *)color;
@end
