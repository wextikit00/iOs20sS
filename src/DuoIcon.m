#import "DuoIcon.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSString *const DuoPulseKey = @"com.meow.ios20ss.duo-pulse";

@interface I20DuoIconView ()
@property(nonatomic) CAShapeLayer *trackLayer;
@property(nonatomic) CAShapeLayer *ringLayer;
@property(nonatomic) UIImageView *symbolView;
@property(nonatomic) CAShapeLayer *vpnDot;
@property(nonatomic) UILabel *percentLabel;
@property(nonatomic) I20DuoConnection currentConnection;
@property(nonatomic) CGFloat currentScale;
@property(nonatomic) CGFloat lastCircleHeight;
@property(nonatomic) CGFloat lastFontScale;
@property(nonatomic) BOOL currentShowPercent;
@property(nonatomic) BOOL currentVpnActive;
@property(nonatomic) BOOL currentPulse;
@property(nonatomic) UIColor *lastAccent;
@end

@implementation I20DuoIconView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityIdentifier = @"iOs20sS.Duo3in1";
        self.accessibilityLabel = @"3-in-1 Status Indicator";

        _trackLayer = [CAShapeLayer layer];
        _trackLayer.fillColor = UIColor.clearColor.CGColor;
        _trackLayer.lineCap = kCALineCapRound;
        [self.layer addSublayer:_trackLayer];

        _ringLayer = [CAShapeLayer layer];
        _ringLayer.fillColor = UIColor.clearColor.CGColor;
        _ringLayer.lineCap = kCALineCapRound;
        [self.layer addSublayer:_ringLayer];

        _symbolView = [[UIImageView alloc] init];
        _symbolView.contentMode = UIViewContentModeScaleAspectFit;
        _symbolView.userInteractionEnabled = NO;
        [self addSubview:_symbolView];

        _vpnDot = [CAShapeLayer layer];
        _vpnDot.hidden = YES;
        [self.layer addSublayer:_vpnDot];

        _percentLabel = [[UILabel alloc] init];
        _percentLabel.textAlignment = NSTextAlignmentLeft;
        _percentLabel.userInteractionEnabled = NO;
        _percentLabel.hidden = YES;
        [self addSubview:_percentLabel];

        _currentScale = 1.0;
        _currentConnection = (I20DuoConnection)-1;
    }
    return self;
}

- (CGSize)preferredSizeForScale:(CGFloat)scale showPercent:(BOOL)showPercent {
    CGFloat diameter = 14.0 * scale;
    CGFloat percentWidth = showPercent ? 22.0 * scale : 0.0;
    return CGSizeMake(diameter + percentWidth, MAX(diameter, 14.0 * scale));
}

- (NSString *)symbolNameForConnection:(I20DuoConnection)connection {
    switch (connection) {
        case I20DuoConnectionAirplane: return @"airplane";
        case I20DuoConnectionWiFi: return @"wifi";
        case I20DuoConnectionCellular: return @"cellularbars";
        case I20DuoConnectionNone: return @"minus";
    }
}

- (UIColor *)semanticColorWithLevel:(CGFloat)level charging:(BOOL)charging lowPower:(BOOL)lowPower fallback:(UIColor *)fallback {
    if (charging) return UIColor.systemGreenColor;
    if (lowPower) return UIColor.systemYellowColor;
    if (level <= 0.20f) return UIColor.systemRedColor;
    return fallback ?: UIColor.labelColor;
}

- (void)updatePulse:(BOOL)active {
    if (active) {
        if (![_ringLayer animationForKey:DuoPulseKey]) {
            CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"opacity"];
            anim.fromValue = @1.0;
            anim.toValue = @0.42;
            anim.duration = 0.95;
            anim.autoreverses = YES;
            anim.repeatCount = HUGE_VALF;
            anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [_ringLayer addAnimation:anim forKey:DuoPulseKey];
        }
    } else {
        [_ringLayer removeAnimationForKey:DuoPulseKey];
        _ringLayer.opacity = 1.0f;
    }
}

- (void)applyAccentColor:(UIColor *)color {
    if (!color) return;
    _lastAccent = color;
    _ringLayer.strokeColor = color.CGColor;
    _trackLayer.strokeColor = [color colorWithAlphaComponent:0.24].CGColor;
    _symbolView.tintColor = color;
    _percentLabel.textColor = color;
    _vpnDot.fillColor = color.CGColor;
}

- (void)updateWithBatteryLevel:(CGFloat)level
                      charging:(BOOL)charging
                      lowPower:(BOOL)lowPower
                    connection:(I20DuoConnection)connection
                     vpnActive:(BOOL)vpnActive
                   showPercent:(BOOL)showPercent
                         pulse:(BOOL)pulse
                         scale:(CGFloat)scale
                         color:(UIColor *)overrideColor
                   systemColor:(UIColor *)systemColor {
    CGFloat clamped = fmin(1.0, fmax(0.0, isfinite(level) ? level : 1.0));
    CGFloat s = fmin(1.8, fmax(0.5, isfinite(scale) ? scale : 1.0));
    CGFloat diameter = 14.0 * s;
    CGFloat lineWidth = MAX(1.2, 1.8 * s);
    CGFloat radius = (diameter - lineWidth) / 2.0;
    CGPoint ringCenter = CGPointMake(diameter / 2.0, self.bounds.size.height / 2.0);
    if (ringCenter.y <= 0) ringCenter.y = diameter / 2.0;

    BOOL geomChanged = (_currentScale != s || _lastCircleHeight != ringCenter.y || !_trackLayer.path);
    if (geomChanged) {
        UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:ringCenter
                                                              radius:radius
                                                          startAngle:-M_PI_2
                                                            endAngle:M_PI_2 * 3.0
                                                           clockwise:YES];
        _trackLayer.path = circle.CGPath;
        _trackLayer.lineWidth = lineWidth;
        _ringLayer.path = circle.CGPath;
        _ringLayer.lineWidth = lineWidth;

        CGFloat dotSize = 3.4 * s;
        UIBezierPath *dotPath = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(diameter - dotSize * 0.85,
                                                                                  ringCenter.y + diameter / 2.0 - dotSize * 0.85,
                                                                                  dotSize, dotSize)];
        _vpnDot.path = dotPath.CGPath;

        CGFloat glyphSize = 7.6 * s;
        _symbolView.frame = CGRectMake(ringCenter.x - glyphSize / 2.0, ringCenter.y - glyphSize / 2.0, glyphSize, glyphSize);
        _lastCircleHeight = ringCenter.y;
    }

    _ringLayer.strokeStart = 0.0;
    _ringLayer.strokeEnd = MAX(0.04, clamped);

    if (_currentConnection != connection) {
        _currentConnection = connection;
        UIImage *img = [[UIImage systemImageNamed:[self symbolNameForConnection:connection]]
            imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        _symbolView.image = img;
    }

    if (_vpnDot.hidden != !vpnActive) _vpnDot.hidden = !vpnActive;
    _currentVpnActive = vpnActive;

    _currentShowPercent = showPercent;
    _currentScale = s;
    if (_percentLabel.hidden != !showPercent) _percentLabel.hidden = !showPercent;
    if (showPercent) {
        int pct = (int)llround(clamped * 100.0);
        NSString *pctText = [NSString stringWithFormat:@"%d", pct];
        if (![_percentLabel.text isEqualToString:pctText]) _percentLabel.text = pctText;
        if (_lastFontScale != s) {
            _lastFontScale = s;
            _percentLabel.font = [UIFont monospacedDigitSystemFontOfSize:9.5 * s weight:UIFontWeightSemibold];
        }
        CGRect pf = CGRectMake(diameter + 2.5 * s, 0, MAX(18.0 * s, self.bounds.size.width - diameter), self.bounds.size.height);
        if (!CGRectEqualToRect(_percentLabel.frame, pf)) _percentLabel.frame = pf;
    }

    UIColor *accent = overrideColor ?: [self semanticColorWithLevel:clamped charging:charging lowPower:lowPower fallback:systemColor];
    [self applyAccentColor:accent];
    [self updatePulse:(charging && pulse)];
}

@end
