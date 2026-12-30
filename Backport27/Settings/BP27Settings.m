// BP27Settings.m - Native Settings.app (com.apple.Preferences) integration for Backport27.
// Replaces the generic text radio list with a native Apple-style 3-card VISUAL preview picker
// directly inside Settings -> Home Screen & Dock -> Multitasking:
//   - Full Screen Apps (0): chamois=NO,  medusa=NO
//   - Windowed Apps    (1): chamois=YES, medusa=YES, hideStrips=YES, hideDock=YES (live free-form stage + traffic lights)
//   - Stage Manager    (2): chamois=YES, medusa=YES, restores Stage Manager strip/dock prefs
//
// Also bypasses 16.0's SBChamoisWindowingEverEnabled first-run education gate, exposes the real
// 27.3.1 SBAppSwitcherDefaults option switches, and updates the Home Screen & Dock summary cell.
//
// Kill switches (checked at call time, cached 1 s, no respring needed):
//   <jbroot>/tmp/Backport27.off.all
//   <jbroot>/tmp/Backport27.off.smtoggle
//   <jbroot>/tmp/Backport27.off.native_settings

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <rootless.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <notify.h>
#include <os/log.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

static NSString *const kTargetBuild = @"20A8372";
static CFStringRef const kSBDomain = CFSTR("com.apple.springboard");
static NSString *const kEnablementChangedNotif = @"DBSMultitaskingContinuousExposeEnablementChanged";
static const char *const kModeChangedDarwin = "com.infernowolf19.backport27.windowing_mode_changed";

static CFStringRef const kKeyLiveMode = CFSTR("BP27WindowingMode");
static CFStringRef const kKeyChamoisEnabled = CFSTR("SBChamoisWindowingEnabled");
static CFStringRef const kKeyMedusaEnabled = CFSTR("SBMedusaMultitaskingEnabled");
static CFStringRef const kKeyHideStrips = CFSTR("SBChamoisHideStrips");
static CFStringRef const kKeyHideDock = CFSTR("SBChamoisHideDock");
static CFStringRef const kKeyStageHideStrips = CFSTR("BP27StageManagerHideStrips");
static CFStringRef const kKeyStageHideDock = CFSTR("BP27StageManagerHideDock");
static CFStringRef const kKeyPrevNonStage = CFSTR("BP27PreviousNonStageWindowingMode");

static NSString *const kKeyDoubleTapZoom = @"SBFlexibleWindowingDoubleTapTopOfWindowToZoomEnabled";

typedef NS_ENUM(NSInteger, BP27WindowingMode) {
    BP27WindowingModeOff = 0,
    BP27WindowingModeWindowed = 1,
    BP27WindowingModeStageManager = 2,
};

static os_log_t gLog;
static BOOL gHookedDBS;
static char gTmpDir[900];
static Class gPickerCellClass;

static IMP gOrigSetCEEnabled;
static IMP gOrigSpecifiers;
static IMP gOrigCellForRow;
static IMP gOrigHeightForRow;
static IMP gOrigCEState;
static IMP gOrigPrefsListSpecs;
static IMP gOrigSetPrefVal;
static IMP gOrigHSPadSpecs;
static BOOL gHookedPrefsRoot;

static bool bp27s_flag_off(const char *name, uint64_t *next, bool *last) {
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (now < *next) return *last;
    *next = now + 1000000000ull;
    char p[1024];
    snprintf(p, sizeof(p), "%s/Backport27.off.%s", gTmpDir, name);
    *last = gTmpDir[0] && access(p, F_OK) == 0;
    return *last;
}

static bool bp27s_on(const char *name) {
    static uint64_t nAll; static bool lAll;
    if (bp27s_flag_off("all", &nAll, &lAll)) return false;
    if (strcmp(name, "smtoggle") == 0) {
        static uint64_t n; static bool l;
        return !bp27s_flag_off("smtoggle", &n, &l);
    }
    if (strcmp(name, "native_settings") == 0) {
        static uint64_t n; static bool l;
        return !bp27s_flag_off("native_settings", &n, &l);
    }
    return true;
}

static BOOL bp27s_pref_bool(CFStringRef key, BOOL defaultValue) {
    Boolean exists = false;
    Boolean val = CFPreferencesGetAppBooleanValue(key, kSBDomain, &exists);
    return exists ? (val ? YES : NO) : defaultValue;
}

static void bp27s_set_pref_bool(CFStringRef key, BOOL value) {
    CFPreferencesSetAppValue(key, value ? kCFBooleanTrue : kCFBooleanFalse, kSBDomain);
    CFPreferencesAppSynchronize(kSBDomain);
}

static BP27WindowingMode bp27s_current_mode(void) {
    Boolean exists = false;
    CFIndex val = CFPreferencesGetAppIntegerValue(kKeyLiveMode, kSBDomain, &exists);
    if (exists) {
        if (val == BP27WindowingModeWindowed) return BP27WindowingModeWindowed;
        if (val == BP27WindowingModeStageManager) return BP27WindowingModeStageManager;
        return BP27WindowingModeOff;
    }
    BOOL chamois = bp27s_pref_bool(kKeyChamoisEnabled, NO);
    return chamois ? BP27WindowingModeStageManager : BP27WindowingModeOff;
}

static void bp27s_apply_mode(BP27WindowingMode mode) {
    BP27WindowingMode prev = bp27s_current_mode();
    // Save user's Stage Manager strip/dock preferences when leaving Stage Manager.
    if (prev == BP27WindowingModeStageManager && mode != BP27WindowingModeStageManager) {
        bp27s_set_pref_bool(kKeyStageHideStrips, bp27s_pref_bool(kKeyHideStrips, NO));
        bp27s_set_pref_bool(kKeyStageHideDock, bp27s_pref_bool(kKeyHideDock, NO));
    }
    if (mode != BP27WindowingModeStageManager) {
        CFPreferencesSetAppValue(kKeyPrevNonStage, (__bridge CFNumberRef)@(mode), kSBDomain);
    } else if (prev != BP27WindowingModeStageManager) {
        CFPreferencesSetAppValue(kKeyPrevNonStage, (__bridge CFNumberRef)@(prev), kSBDomain);
    }

    CFPreferencesSetAppValue(kKeyLiveMode, (__bridge CFNumberRef)@(mode), kSBDomain);
    if (mode == BP27WindowingModeOff) {
        bp27s_set_pref_bool(kKeyMedusaEnabled, NO);
        bp27s_set_pref_bool(kKeyChamoisEnabled, NO);
    } else if (mode == BP27WindowingModeWindowed) {
        // LIVE free-form windowing: keep 16.0 multi-window host ON with strip & dock hidden.
        bp27s_set_pref_bool(kKeyMedusaEnabled, YES);
        bp27s_set_pref_bool(kKeyHideStrips, YES);
        bp27s_set_pref_bool(kKeyHideDock, YES);
        bp27s_set_pref_bool(kKeyChamoisEnabled, YES);
    } else {
        // Stage Manager: multi-window host ON with saved strip/dock visibility restored.
        bp27s_set_pref_bool(kKeyMedusaEnabled, YES);
        bp27s_set_pref_bool(kKeyHideStrips, bp27s_pref_bool(kKeyStageHideStrips, NO));
        bp27s_set_pref_bool(kKeyHideDock, bp27s_pref_bool(kKeyStageHideDock, NO));
        bp27s_set_pref_bool(kKeyChamoisEnabled, YES);
    }
    CFPreferencesAppSynchronize(kSBDomain);

    [[NSNotificationCenter defaultCenter] postNotificationName:kEnablementChangedNotif object:nil];
    notify_post(kModeChangedDarwin);
    os_log(gLog, "Backport27Settings: applied live visual mode %ld", (long)mode);
}

// ------------------------------------------------------------------ Visual 3-card preview picker

@interface BP27MultitaskingOptionCard : UIControl
@property (nonatomic) BP27WindowingMode mode;
@property (nonatomic, strong) UIView *screenView;
@property (nonatomic, strong) UIView *checkBadge;
@property (nonatomic, strong) UIImageView *checkIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) NSArray<UIView *> *animatedPieces;
- (instancetype)initWithMode:(BP27WindowingMode)mode title:(NSString *)title;
- (void)updateSelected:(BOOL)selected animated:(BOOL)animated;
@end

@implementation BP27MultitaskingOptionCard

- (UIView *)_miniWindow:(CGRect)f color:(UIColor *)c dots:(BOOL)dots {
    UIView *w = [[UIView alloc] initWithFrame:f];
    w.backgroundColor = c;
    w.layer.cornerRadius = 3.5;
    w.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.55].CGColor;
    w.layer.borderWidth = 0.5;
    w.layer.shadowColor = [UIColor blackColor].CGColor;
    w.layer.shadowOpacity = 0.22f;
    w.layer.shadowRadius = 2.0;
    w.layer.shadowOffset = CGSizeMake(0, 1);
    if (dots) {
        NSArray<UIColor *> *cols = @[
            [UIColor systemRedColor],
            [UIColor systemYellowColor],
            [UIColor systemGreenColor],
        ];
        for (NSUInteger i = 0; i < 3; i++) {
            UIView *d = [[UIView alloc] initWithFrame:CGRectMake(3.0 + i * 4.2, 2.8, 2.6, 2.6)];
            d.backgroundColor = cols[i];
            d.layer.cornerRadius = 1.3;
            [w addSubview:d];
        }
    }
    return w;
}

- (void)_buildPreviewForMode:(BP27WindowingMode)mode {
    CAGradientLayer *bg = [CAGradientLayer layer];
    bg.frame = CGRectMake(0, 0, 86, 62);
    bg.cornerRadius = 7.0;
    if (mode == BP27WindowingModeOff) {
        bg.colors = @[(id)[UIColor colorWithRed:0.18 green:0.46 blue:0.88 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:0.42 green:0.24 blue:0.78 alpha:1].CGColor];
    } else if (mode == BP27WindowingModeWindowed) {
        bg.colors = @[(id)[UIColor colorWithRed:0.12 green:0.58 blue:0.78 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:0.20 green:0.32 blue:0.72 alpha:1].CGColor];
    } else {
        bg.colors = @[(id)[UIColor colorWithRed:0.26 green:0.34 blue:0.74 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:0.58 green:0.26 blue:0.66 alpha:1].CGColor];
    }
    bg.zPosition = -10.0;
    [self.screenView.layer addSublayer:bg];

    NSMutableArray<UIView *> *pieces = [NSMutableArray array];
    if (mode == BP27WindowingModeOff) {
        UIView *full = [self _miniWindow:CGRectMake(4, 4, 78, 54) color:[UIColor systemBackgroundColor] dots:NO];
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(28, 53, 30, 2)];
        bar.backgroundColor = [UIColor tertiaryLabelColor];
        bar.layer.cornerRadius = 1.0;
        [full addSubview:bar];
        [self.screenView addSubview:full];
        [pieces addObject:full];
    } else if (mode == BP27WindowingModeWindowed) {
        UIView *w1 = [self _miniWindow:CGRectMake(6, 7, 46, 36) color:[[UIColor systemBackgroundColor] colorWithAlphaComponent:0.94] dots:YES];
        UIView *w2 = [self _miniWindow:CGRectMake(32, 13, 48, 38) color:[UIColor systemBackgroundColor] dots:YES];
        UIView *w3 = [self _miniWindow:CGRectMake(14, 24, 38, 28) color:[UIColor secondarySystemBackgroundColor] dots:YES];
        [self.screenView addSubview:w1];
        [self.screenView addSubview:w2];
        [self.screenView addSubview:w3];
        [pieces addObjectsFromArray:@[w1, w2, w3]];
    } else {
        // Stage Manager: 3 stacked recent apps on left strip + main stage window + dock.
        // Use explicit zPosition + 2D affine skew so CoreAnimation never depth-occludes siblings.
        for (NSInteger i = 0; i < 3; i++) {
            UIView *st = [self _miniWindow:CGRectMake(4, 9 + i * 14, 15, 11) color:[[UIColor systemBackgroundColor] colorWithAlphaComponent:0.90] dots:NO];
            st.transform = CGAffineTransformMake(0.92, 0.12, 0.0, 1.0, 0.0, 0.0);
            st.layer.zPosition = 2.0;
            [self.screenView addSubview:st];
            [pieces addObject:st];
        }
        UIView *mainW = [self _miniWindow:CGRectMake(24, 8, 56, 38) color:[UIColor systemBackgroundColor] dots:YES];
        mainW.layer.zPosition = 10.0;
        [self.screenView addSubview:mainW];
        [pieces addObject:mainW];
        UIView *dock = [[UIView alloc] initWithFrame:CGRectMake(22, 51, 44, 6)];
        dock.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.65];
        dock.layer.cornerRadius = 3.0;
        dock.layer.zPosition = 5.0;
        [self.screenView addSubview:dock];
    }
    self.animatedPieces = pieces;
}

- (instancetype)initWithMode:(BP27WindowingMode)mode title:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _mode = mode;

    _screenView = [[UIView alloc] initWithFrame:CGRectZero];
    _screenView.userInteractionEnabled = NO;
    _screenView.layer.cornerRadius = 9.0;
    _screenView.layer.borderWidth = 2.0;
    _screenView.layer.borderColor = [UIColor separatorColor].CGColor;
    _screenView.clipsToBounds = YES;
    _screenView.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_screenView];
    [self _buildPreviewForMode:mode];

    _titleLabel = [UILabel new];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    _titleLabel.textColor = [UIColor labelColor];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.numberOfLines = 2;
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_titleLabel];

    _checkBadge = [UIView new];
    _checkBadge.userInteractionEnabled = NO;
    _checkBadge.layer.cornerRadius = 11.0;
    _checkBadge.layer.borderWidth = 1.5;
    _checkBadge.layer.borderColor = [UIColor tertiaryLabelColor].CGColor;
    _checkBadge.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_checkBadge];

    _checkIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"]];
    _checkIcon.tintColor = [UIColor whiteColor];
    _checkIcon.contentMode = UIViewContentModeScaleAspectFit;
    _checkIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [_checkBadge addSubview:_checkIcon];

    [NSLayoutConstraint activateConstraints:@[
        [_screenView.topAnchor constraintEqualToAnchor:self.topAnchor constant:12.0],
        [_screenView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_screenView.widthAnchor constraintEqualToConstant:86.0],
        [_screenView.heightAnchor constraintEqualToConstant:62.0],

        [_titleLabel.topAnchor constraintEqualToAnchor:_screenView.bottomAnchor constant:10.0],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:2.0],
        [_titleLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-2.0],
        [_titleLabel.heightAnchor constraintGreaterThanOrEqualToConstant:30.0],

        [_checkBadge.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:8.0],
        [_checkBadge.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_checkBadge.widthAnchor constraintEqualToConstant:22.0],
        [_checkBadge.heightAnchor constraintEqualToConstant:22.0],
        [_checkBadge.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12.0],

        [_checkIcon.centerXAnchor constraintEqualToAnchor:_checkBadge.centerXAnchor],
        [_checkIcon.centerYAnchor constraintEqualToAnchor:_checkBadge.centerYAnchor],
        [_checkIcon.widthAnchor constraintEqualToConstant:12.0],
        [_checkIcon.heightAnchor constraintEqualToConstant:12.0],
    ]];
    return self;
}

- (void)updateSelected:(BOOL)selected animated:(BOOL)animated {
    self.selected = selected;
    UIColor *accent = [UIColor systemBlueColor];
    self.screenView.layer.borderColor = (selected ? accent : [UIColor separatorColor]).CGColor;
    self.screenView.layer.borderWidth = selected ? 2.5 : 1.0;
    self.checkBadge.backgroundColor = selected ? accent : [UIColor clearColor];
    self.checkBadge.layer.borderColor = (selected ? accent : [UIColor tertiaryLabelColor]).CGColor;
    self.checkIcon.hidden = !selected;
    self.titleLabel.textColor = selected ? [UIColor labelColor] : [UIColor secondaryLabelColor];

    if (animated && selected && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            for (UIView *v in self.animatedPieces) {
                v.transform = CGAffineTransformMakeScale(1.04, 1.04);
            }
        } completion:^(BOOL finished) {
            (void)finished;
            [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.3 options:0 animations:^{
                for (UIView *v in self.animatedPieces) {
                    v.transform = CGAffineTransformIdentity;
                }
            } completion:nil];
        }];
    }
    [self _syncLoopingPreviewAnimation:selected];
}

- (void)_syncLoopingPreviewAnimation:(BOOL)active {
    for (UIView *v in self.animatedPieces) {
        [v.layer removeAnimationForKey:@"bp27_preview_loop"];
    }
    if (!active || UIAccessibilityIsReduceMotionEnabled()) return;
    if (self.mode == BP27WindowingModeOff && self.animatedPieces.count >= 1) {
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        pulse.fromValue = @(1.0);
        pulse.toValue = @(0.97);
        pulse.duration = 1.6;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.animatedPieces[0].layer addAnimation:pulse forKey:@"bp27_preview_loop"];
    } else if (self.mode == BP27WindowingModeWindowed && self.animatedPieces.count >= 3) {
        CABasicAnimation *glideA = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        glideA.fromValue = @(0.0);
        glideA.toValue = @(3.5);
        glideA.duration = 1.8;
        glideA.autoreverses = YES;
        glideA.repeatCount = HUGE_VALF;
        glideA.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.animatedPieces[1].layer addAnimation:glideA forKey:@"bp27_preview_loop"];

        CABasicAnimation *glideB = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        glideB.fromValue = @(0.0);
        glideB.toValue = @(-2.5);
        glideB.duration = 2.1;
        glideB.autoreverses = YES;
        glideB.repeatCount = HUGE_VALF;
        glideB.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.animatedPieces[2].layer addAnimation:glideB forKey:@"bp27_preview_loop"];
    } else if (self.mode == BP27WindowingModeStageManager && self.animatedPieces.count >= 4) {
        CABasicAnimation *strip = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        strip.fromValue = @(0.0);
        strip.toValue = @(2.5);
        strip.duration = 1.5;
        strip.autoreverses = YES;
        strip.repeatCount = HUGE_VALF;
        strip.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.animatedPieces[1].layer addAnimation:strip forKey:@"bp27_preview_loop"];

        CABasicAnimation *stage = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        stage.fromValue = @(1.0);
        stage.toValue = @(1.03);
        stage.duration = 2.0;
        stage.autoreverses = YES;
        stage.repeatCount = HUGE_VALF;
        stage.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.animatedPieces[3].layer addAnimation:stage forKey:@"bp27_preview_loop"];
    }
}

@end

@interface BP27MultitaskingCardPickerCell : UITableViewCell
@property (nonatomic, strong) NSArray<BP27MultitaskingOptionCard *> *cards;
@property (nonatomic, weak) id settingsController;
@end

@implementation BP27MultitaskingCardPickerCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];

    BP27MultitaskingOptionCard *cOff = [[BP27MultitaskingOptionCard alloc] initWithMode:BP27WindowingModeOff title:@"Full Screen\nApps"];
    BP27MultitaskingOptionCard *cWin = [[BP27MultitaskingOptionCard alloc] initWithMode:BP27WindowingModeWindowed title:@"Windowed\nApps"];
    BP27MultitaskingOptionCard *cSM  = [[BP27MultitaskingOptionCard alloc] initWithMode:BP27WindowingModeStageManager title:@"Stage\nManager"];
    _cards = @[cOff, cWin, cSM];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:_cards];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.alignment = UIStackViewAlignmentTop;
    stack.spacing = 6.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4.0],
        [stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4.0],
        [stack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10.0],
        [stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10.0],
    ]];

    for (BP27MultitaskingOptionCard *card in _cards) {
        [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self refreshAnimated:NO];
    return self;
}

- (void)refreshAnimated:(BOOL)animated {
    BP27WindowingMode cur = bp27s_current_mode();
    for (BP27MultitaskingOptionCard *card in _cards) {
        [card updateSelected:(card.mode == cur) animated:(animated && card.mode == cur)];
    }
}

- (void)cardTapped:(BP27MultitaskingOptionCard *)sender {
    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [h impactOccurred];
    bp27s_apply_mode(sender.mode);
    [self refreshAnimated:YES];
    id ctrl = self.settingsController;
    if (ctrl && [ctrl respondsToSelector:@selector(reloadSpecifiers)]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ((void (*)(id, SEL))objc_msgSend)(ctrl, @selector(reloadSpecifiers));
        });
    }
}

@end

// ------------------------------------------------------------------ Dynamic PSSpecifier builders

static NSString *bp27s_spec_id(id spec) {
    if (!spec || ![spec respondsToSelector:@selector(propertyForKey:)]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(spec, @selector(propertyForKey:), @"id");
}

static id bp27s_group_specifier(NSString *name, NSString *specId, NSString *footer) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    id spec = ((id (*)(id, SEL, id, id))objc_msgSend)(PSSpec, @selector(groupSpecifierWithID:name:), specId, name);
    if (spec && footer.length) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), footer, @"footerText");
    }
    return spec;
}

static id bp27s_picker_specifier(id target) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    // PSStaticTextCell = 4, replaced in tableView:cellForRowAtIndexPath: with BP27MultitaskingCardPickerCell
    id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        @"", target, NULL, NULL, Nil, 4, Nil, NO);
    if (spec) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), @"BP27_VISUAL_PICKER", @"id");
        ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), @(166.0), @"height");
    }
    return spec;
}

static id bp27s_switch_specifier(NSString *title, NSString *key, BOOL defaultVal, id target) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        title, target, @selector(setPreferenceValue:specifier:), @selector(readPreferenceValue:), Nil, 6, Nil, NO);
    if (!spec) return nil;
    ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), @"com.apple.springboard", @"defaults");
    ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), key, @"key");
    ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), @(defaultVal), @"default");
    ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), [@"BP27_OPT_" stringByAppendingString:key], @"id");
    return spec;
}

// ------------------------------------------------------------------ DisplayAndBrightnessSettings hooks

static void bp27s_setContinuousExposeEnabled(id self, SEL _cmd, id value, id specifier) {
    if (!bp27s_on("smtoggle")) {
        ((void (*)(id, SEL, id, id))gOrigSetCEEnabled)(self, _cmd, value, specifier);
        return;
    }
    (void)specifier;
    BOOL enabled = [value boolValue];
    bp27s_apply_mode(enabled ? BP27WindowingModeStageManager : BP27WindowingModeOff);
    if ([self respondsToSelector:@selector(reloadSpecifiers)]) {
        ((void (*)(id, SEL))objc_msgSend)(self, @selector(reloadSpecifiers));
    }
}

static id bp27s_custom_switch_specifier(NSString *title, NSString *specId, SEL setter, SEL getter, id target) {
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!PSSpec) return nil;
    id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        title, target, setter, getter, Nil, 6, Nil, NO);
    if (spec) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(spec, @selector(setProperty:forKey:), specId, @"id");
    }
    return spec;
}

// Inverted-polarity fix: UI toggle is "Show Recent Apps" / "Show Dock" (ON = visible, OFF = hidden).
static id bp27s_getShowRecentApps(id self, SEL _cmd, id specifier) {
    (void)self; (void)_cmd; (void)specifier;
    return @(!bp27s_pref_bool(kKeyHideStrips, NO));
}
static void bp27s_setShowRecentApps(id self, SEL _cmd, id value, id specifier) {
    (void)_cmd; (void)specifier;
    BOOL hide = ![value boolValue];
    bp27s_set_pref_bool(kKeyStageHideStrips, hide);
    bp27s_set_pref_bool(kKeyHideStrips, hide);
    notify_post(kModeChangedDarwin);
    if ([self respondsToSelector:@selector(reloadSpecifiers)]) {
        ((void (*)(id, SEL))objc_msgSend)(self, @selector(reloadSpecifiers));
    }
}
static id bp27s_getShowDock(id self, SEL _cmd, id specifier) {
    (void)self; (void)_cmd; (void)specifier;
    return @(!bp27s_pref_bool(kKeyHideDock, NO));
}
static void bp27s_setShowDock(id self, SEL _cmd, id value, id specifier) {
    (void)_cmd; (void)specifier;
    BOOL hide = ![value boolValue];
    bp27s_set_pref_bool(kKeyStageHideDock, hide);
    bp27s_set_pref_bool(kKeyHideDock, hide);
    notify_post(kModeChangedDarwin);
    if ([self respondsToSelector:@selector(reloadSpecifiers)]) {
        ((void (*)(id, SEL))objc_msgSend)(self, @selector(reloadSpecifiers));
    }
}

static id bp27s_specifiers(id self, SEL _cmd) {
    id origSpecs = ((id (*)(id, SEL))gOrigSpecifiers)(self, _cmd);
    if ([self isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)self;
        vc.title = @"Multitasking & Gestures";
        vc.navigationItem.title = @"Multitasking & Gestures";
    }
    if (!bp27s_on("native_settings") || ![origSpecs isKindOfClass:[NSArray class]]) {
        return origSpecs;
    }
    NSArray *arr = (NSArray *)origSpecs;
    for (id spec in arr) {
        if ([bp27s_spec_id(spec) isEqualToString:@"BP27_VISUAL_PICKER"]) {
            return origSpecs;
        }
    }

    NSMutableArray *combined = [NSMutableArray array];
    id modeGroup = bp27s_group_specifier(
        @"Multitasking",
        @"BP27_VISUAL_GROUP",
        @"Full Screen Apps shows one app at a time. Windowed Apps enables overlapping windows with traffic-light controls. Stage Manager adds the Recent Apps strip.");
    id picker = bp27s_picker_specifier(self);
    if (modeGroup && picker) {
        [combined addObject:modeGroup];
        [combined addObject:picker];
    }

    // Keep Apple's stock Stage Manager layout preview cell (Recent Apps / Dock) ONLY when in Stage Manager mode.
    BP27WindowingMode mode = bp27s_current_mode();
    BOOL inStageManager = (mode == BP27WindowingModeStageManager);
    for (id spec in arr) {
        NSString *sid = bp27s_spec_id(spec);
        if ([sid isEqualToString:@"CONTINUOUS-EXPOSE-ENABLED-ON-IPAD"] || [sid isEqualToString:@"CONTINUOUS-EXPOSE-"]) {
            continue;
        }
        if (!inStageManager && ([sid isEqualToString:@"CONTINUOUS-EXPOSE-LAYOUT"] || [sid isEqualToString:@"CONTINUOUS-EXPOSE-LAYOUT-CHOOSER"])) {
            continue;
        }
        [combined addObject:spec];
    }

    // Only expose switches that are genuinely wired to live SpringBoard hooks (zero dead toggles).
    id optGroup = bp27s_group_specifier(
        @"Options",
        @"BP27_OPT_GROUP",
        @"Every toggle here drives a live SpringBoard hook immediately. Additional 27.3.1 toggles will appear as their live hooks are lifted.");
    if (optGroup) {
        NSMutableArray *opts = [NSMutableArray array];
        if (inStageManager) {
            id showStrip = bp27s_custom_switch_specifier(@"Show Recent Apps", @"BP27_OPT_SHOW_STRIP", @selector(bp27s_setShowRecentApps:specifier:), @selector(bp27s_getShowRecentApps:), self);
            id showDock = bp27s_custom_switch_specifier(@"Show Dock", @"BP27_OPT_SHOW_DOCK", @selector(bp27s_setShowDock:specifier:), @selector(bp27s_getShowDock:), self);
            if (showStrip) [opts addObject:showStrip];
            if (showDock) [opts addObject:showDock];
        }
        if (mode != BP27WindowingModeOff) {
            id dt = bp27s_switch_specifier(@"Double-Tap Window Top to Zoom", kKeyDoubleTapZoom, NO, self);
            if (dt) [opts addObject:dt];
        }
        if (opts.count > 0) {
            [combined addObject:optGroup];
            [combined addObjectsFromArray:opts];
        }
    }

    Ivar iv = class_getInstanceVariable([self class], "_specifiers");
    if (!iv) iv = class_getInstanceVariable(class_getSuperclass([self class]), "_specifiers");
    if (iv) object_setIvar(self, iv, combined);
    if ([self isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)self;
        vc.title = @"Multitasking & Gestures";
        vc.navigationItem.title = @"Multitasking & Gestures";
    }
    return combined;
}

static id bp27s_hsPadSpecifiers(id self, SEL _cmd) {
    id orig = ((id (*)(id, SEL))gOrigHSPadSpecs)(self, _cmd);
    if (!bp27s_on("native_settings") || ![orig isKindOfClass:[NSArray class]]) return orig;
    NSMutableArray *filtered = [NSMutableArray array];
    for (id spec in (NSArray *)orig) {
        NSString *sid = bp27s_spec_id(spec);
        if ([sid isEqualToString:@"MULTITASKING"] || [sid isEqualToString:@"MULTITASKING_GROUP"] ||
            [sid isEqualToString:@"CONTINUOUS_EXPOSE"] || [sid containsString:@"CONTINUOUS_EXPOSE"] ||
            [sid containsString:@"CONTINUOUS-EXPOSE"]) {
            continue;
        }
        NSString *name = [spec respondsToSelector:@selector(name)] ? ((id (*)(id, SEL))objc_msgSend)(spec, @selector(name)) : nil;
        if ([name isKindOfClass:[NSString class]] &&
            ([name isEqualToString:@"Stage Manager"] || [name caseInsensitiveCompare:@"Multitasking"] == NSOrderedSame)) {
            continue;
        }
        if ([spec respondsToSelector:@selector(propertyForKey:)]) {
            NSString *footer = ((id (*)(id, SEL, id))objc_msgSend)(spec, @selector(propertyForKey:), @"footerText");
            if ([footer isKindOfClass:[NSString class]] && [footer containsString:@"Stage Manager"]) {
                continue;
            }
        }
        [filtered addObject:spec];
    }
    Ivar iv = class_getInstanceVariable([self class], "_specifiers");
    if (!iv) iv = class_getInstanceVariable(class_getSuperclass([self class]), "_specifiers");
    if (iv) object_setIvar(self, iv, filtered);
    return filtered;
}

static void bp27s_sync_layout_cell(UITableViewCell *cell) {
    if (!cell || ![NSStringFromClass(cell.class) isEqualToString:@"DBSContinuousExposeLayoutTableViewCell"]) return;
    SEL animViewSel = NSSelectorFromString(@"animationView");
    SEL stateForSel = NSSelectorFromString(@"animationViewStateShowStrip:showDock:");
    SEL animateSel  = NSSelectorFromString(@"animateToState:animated:");
    if (![cell respondsToSelector:animViewSel] || ![cell respondsToSelector:stateForSel]) return;
    id animView = ((id (*)(id, SEL))objc_msgSend)(cell, animViewSel);
    if (!animView || ![animView respondsToSelector:animateSel]) return;
    Method mState = class_getInstanceMethod(cell.class, stateForSel);
    Method mAnim  = class_getInstanceMethod([animView class], animateSel);
    if (!mState || !mAnim) return;
    const char *retState = method_copyReturnType(mState);
    BOOL retIsObj = (retState && retState[0] == '@');
    BOOL retIsInt = (retState && (retState[0] == 'q' || retState[0] == 'Q' || retState[0] == 'i' || retState[0] == 'I'));
    if (retState) free((void *)retState);
    char argAnim[16] = {0};
    method_getArgumentType(mAnim, 2, argAnim, sizeof(argAnim) - 1);
    BOOL showStrip = !bp27s_pref_bool(kKeyHideStrips, NO);
    BOOL showDock  = !bp27s_pref_bool(kKeyHideDock, NO);
    if (retIsObj && argAnim[0] == '@') {
        id st = ((id (*)(id, SEL, BOOL, BOOL))objc_msgSend)(cell, stateForSel, showStrip, showDock);
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(animView, animateSel, st, NO);
    } else if (retIsInt && (argAnim[0] == 'q' || argAnim[0] == 'Q' || argAnim[0] == 'i' || argAnim[0] == 'I')) {
        long long st = ((long long (*)(id, SEL, BOOL, BOOL))objc_msgSend)(cell, stateForSel, showStrip, showDock);
        ((void (*)(id, SEL, long long, BOOL))objc_msgSend)(animView, animateSel, st, NO);
    }
}

static UITableViewCell *bp27s_cellForRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *indexPath) {
    if (bp27s_on("native_settings") && [self respondsToSelector:@selector(specifierAtIndexPath:)]) {
        id spec = ((id (*)(id, SEL, id))objc_msgSend)(self, @selector(specifierAtIndexPath:), indexPath);
        if ([bp27s_spec_id(spec) isEqualToString:@"BP27_VISUAL_PICKER"]) {
            static NSString *const reuse = @"BP27MultitaskingCardPickerCell";
            BP27MultitaskingCardPickerCell *cell = [tv dequeueReusableCellWithIdentifier:reuse];
            if (!cell) {
                cell = [[BP27MultitaskingCardPickerCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
            }
            cell.settingsController = self;
            [cell refreshAnimated:NO];
            return cell;
        }
    }
    UITableViewCell *cell = ((id (*)(id, SEL, id, id))gOrigCellForRow)(self, _cmd, tv, indexPath);
    if (bp27s_on("native_settings")) {
        bp27s_sync_layout_cell(cell);
    }
    return cell;
}

static CGFloat bp27s_heightForRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *indexPath) {
    if (bp27s_on("native_settings") && [self respondsToSelector:@selector(specifierAtIndexPath:)]) {
        id spec = ((id (*)(id, SEL, id))objc_msgSend)(self, @selector(specifierAtIndexPath:), indexPath);
        if ([bp27s_spec_id(spec) isEqualToString:@"BP27_VISUAL_PICKER"]) {
            return 166.0;
        }
    }
    return gOrigHeightForRow ? ((CGFloat (*)(id, SEL, id, id))gOrigHeightForRow)(self, _cmd, tv, indexPath) : UITableViewAutomaticDimension;
}

static id bp27s_continuousExposeState(id self, SEL _cmd, id specifier) {
    if (!bp27s_on("native_settings")) {
        return ((id (*)(id, SEL, id))gOrigCEState)(self, _cmd, specifier);
    }
    switch (bp27s_current_mode()) {
        case BP27WindowingModeStageManager: return @"Stage Manager";
        case BP27WindowingModeWindowed:     return @"Windowed Apps";
        case BP27WindowingModeOff:
        default:                            return @"Full Screen Apps";
    }
}

static void bp27s_replace(Class cls, SEL sel, IMP imp, const char *types, IMP *outOrig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (m) {
        if (outOrig) *outOrig = method_getImplementation(m);
        if (!class_addMethod(cls, sel, imp, method_getTypeEncoding(m) ?: types)) {
            method_setImplementation(m, imp);
        }
    } else if (types) {
        class_addMethod(cls, sel, imp, types);
    }
}

static void bp27s_setPreferenceValue(id self, SEL _cmd, id value, id specifier) {
    if (gOrigSetPrefVal) {
        ((void (*)(id, SEL, id, id))gOrigSetPrefVal)(self, _cmd, value, specifier);
    }
    NSString *sid = bp27s_spec_id(specifier);
    if (sid && [sid hasPrefix:@"BP27_OPT_"]) {
        CFPreferencesAppSynchronize(kSBDomain);
        notify_post(kModeChangedDarwin);
    }
}

static UIImage *bp27s_multitasking_icon(void) {
    CGSize sz = CGSizeMake(29, 29);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    UIBezierPath *bg = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 29, 29) cornerRadius:6.5];
    [[UIColor systemIndigoColor] setFill];
    [bg fill];
    UIImage *sym = [UIImage systemImageNamed:@"squares.below.rectangle"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]];
    if (sym) {
        [[UIColor whiteColor] setFill];
        sym = [sym imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
        [sym drawInRect:CGRectMake(5.5, 5.5, 18, 18)];
    }
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

static id bp27s_prefsListSpecifiers(id self, SEL _cmd) {
    id orig = ((id (*)(id, SEL))gOrigPrefsListSpecs)(self, _cmd);
    if (!bp27s_on("native_settings") || ![orig isKindOfClass:[NSArray class]]) return orig;
    NSArray *arr = (NSArray *)orig;
    for (id sp in arr) {
        if ([bp27s_spec_id(sp) isEqualToString:@"BP27_MULTITASKING_TOP_LEVEL"]) return orig;
    }
    Class dbsCtrl = objc_getClass("DBSMultitaskingContinuousExposeController");
    Class PSSpec = NSClassFromString(@"PSSpecifier");
    if (!dbsCtrl || !PSSpec) return orig;

    // PSLinkCell = 2: standalone top-level Multitasking & Gestures pane (no subtitle so sidebar never truncates).
    id row = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class, BOOL))objc_msgSend)(
        PSSpec,
        @selector(preferenceSpecifierNamed:target:set:get:detail:cell:edit:),
        @"Multitasking & Gestures", self, NULL, NULL, dbsCtrl, 2, Nil, NO);
    if (!row) return orig;
    ((void (*)(id, SEL, id, id))objc_msgSend)(row, @selector(setProperty:forKey:), @"BP27_MULTITASKING_TOP_LEVEL", @"id");
    UIImage *icon = bp27s_multitasking_icon();
    if (icon) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(row, @selector(setProperty:forKey:), icon, @"iconImage");
    }

    NSMutableArray *mut = [arr mutableCopy];
    NSUInteger insertIdx = mut.count;
    for (NSUInteger i = 0; i < mut.count; i++) {
        NSString *sid = bp27s_spec_id(mut[i]);
        if ([sid isEqualToString:@"HOME_SCREEN_AND_DOCK"] || [sid isEqualToString:@"DISPLAY"]) {
            insertIdx = i + 1;
            break;
        }
    }
    [mut insertObject:row atIndex:MIN(insertIdx, mut.count)];
    Ivar iv = class_getInstanceVariable([self class], "_specifiers");
    if (!iv) iv = class_getInstanceVariable(class_getSuperclass([self class]), "_specifiers");
    if (iv) object_setIvar(self, iv, mut);
    return mut;
}

static IMP gOrigViewWillAppear;

static void bp27s_viewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigViewWillAppear) {
        ((void (*)(id, SEL, BOOL))gOrigViewWillAppear)(self, _cmd, animated);
    }
    if (bp27s_on("native_settings") && [self isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)self;
        vc.title = @"Multitasking & Gestures";
        vc.navigationItem.title = @"Multitasking & Gestures";
    }
}

static void bp27s_install_if_ready(void) {
    @synchronized ([NSObject class]) {
        if (!gHookedPrefsRoot) {
            Class prefsRoot = objc_getClass("PSUIPrefsListController");
            if (prefsRoot) {
                gHookedPrefsRoot = YES;
                bp27s_replace(prefsRoot, @selector(specifiers), (IMP)bp27s_prefsListSpecifiers, "@@:", &gOrigPrefsListSpecs);
                os_log(gLog, "Backport27Settings: added top-level Multitasking & Gestures pane");
            }
        }
        if (gHookedDBS) return;
        Class dbsCtrl = objc_getClass("DBSMultitaskingContinuousExposeController");
        if (!dbsCtrl) return;
        gHookedDBS = YES;
        gPickerCellClass = [BP27MultitaskingCardPickerCell class];
        (void)gPickerCellClass;

        class_addMethod(dbsCtrl, @selector(bp27s_getShowRecentApps:), (IMP)bp27s_getShowRecentApps, "@@:@");
        class_addMethod(dbsCtrl, @selector(bp27s_setShowRecentApps:specifier:), (IMP)bp27s_setShowRecentApps, "v@:@@");
        class_addMethod(dbsCtrl, @selector(bp27s_getShowDock:), (IMP)bp27s_getShowDock, "@@:@");
        class_addMethod(dbsCtrl, @selector(bp27s_setShowDock:specifier:), (IMP)bp27s_setShowDock, "v@:@@");

        bp27s_replace(dbsCtrl, @selector(setContinuousExposeEnabled:specifier:),
                      (IMP)bp27s_setContinuousExposeEnabled, "v@:@@", &gOrigSetCEEnabled);
        bp27s_replace(dbsCtrl, @selector(setPreferenceValue:specifier:),
                      (IMP)bp27s_setPreferenceValue, "v@:@@", &gOrigSetPrefVal);
        bp27s_replace(dbsCtrl, @selector(specifiers),
                      (IMP)bp27s_specifiers, "@@:", &gOrigSpecifiers);
        bp27s_replace(dbsCtrl, @selector(viewWillAppear:),
                      (IMP)bp27s_viewWillAppear, "v@:B", &gOrigViewWillAppear);
        bp27s_replace(dbsCtrl, @selector(tableView:cellForRowAtIndexPath:),
                      (IMP)bp27s_cellForRow, "@@:@@", &gOrigCellForRow);
        bp27s_replace(dbsCtrl, @selector(tableView:heightForRowAtIndexPath:),
                      (IMP)bp27s_heightForRow, "d@:@@", &gOrigHeightForRow);

        Class hsPadCtrl = objc_getClass("DBSHomeScreenPadListController");
        if (hsPadCtrl) {
            if (class_getInstanceMethod(hsPadCtrl, @selector(continuousExposeState:))) {
                bp27s_replace(hsPadCtrl, @selector(continuousExposeState:),
                              (IMP)bp27s_continuousExposeState, "@@:@", &gOrigCEState);
            }
            if (class_getInstanceMethod(hsPadCtrl, @selector(specifiers))) {
                bp27s_replace(hsPadCtrl, @selector(specifiers),
                              (IMP)bp27s_hsPadSpecifiers, "@@:", &gOrigHSPadSpecs);
            }
        }
        os_log(gLog, "Backport27Settings: installed Milestone A clean Multitasking & Gestures pane (zero dead toggles, fixed polarity)");
    }
}

static void bp27s_image_added(const struct mach_header *mh, intptr_t slide) {
    (void)slide;
    if (gHookedDBS) return;
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname) return;
    if (strstr(info.dli_fname, "DisplayAndBrightnessSettings")) {
        dispatch_async(dispatch_get_main_queue(), ^{ bp27s_install_if_ready(); });
    }
}

__attribute__((constructor)) static void bp27_settings_init(void) {
    @autoreleasepool {
        gLog = os_log_create("com.infernowolf19.backport27", "settings");
        NSString *tmp = ROOT_PATH_NS(@"/tmp");
        snprintf(gTmpDir, sizeof(gTmpDir), "%s", tmp.fileSystemRepresentation ?: "/var/jb/tmp");

        char build[64] = {0};
        size_t len = sizeof(build) - 1;
        (void)sysctlbyname("kern.osversion", build, &len, NULL, 0);
        if (![kTargetBuild isEqualToString:[NSString stringWithUTF8String:build]]) return;
        if (!bp27s_on("all")) return;

        bp27s_install_if_ready();
        if (gHookedDBS) return;

        [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            (void)note;
            bp27s_install_if_ready();
        }];
        _dyld_register_func_for_add_image(bp27s_image_added);
    }
}
