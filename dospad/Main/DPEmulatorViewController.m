/*
 *  Copyright (C) 2010-2024 Chaoji Li
 *
 *  DOSPAD is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
 */
#import "DPEmulatorViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <GameController/GameController.h>
#import "DynaControlPreferences.h"
#import "DynaBombAppearance.h"
#import "DynaGameZIP.h"
#include "../../dosbox/src/ios/dyna_ios.h"

static NSString * const BombPulseKey = @"DynaBlaster.BombPulse";
static NSString * const DetonatePulseKey = @"DynaBlaster.DetonatePulse";
static NSString * const DetonationKey = @"DynaBlaster.DetonationKey";

static NSString * const ProgressPasswordKey = @"DynaBlaster.ProgressPassword";

@interface DynaOverlay : UIView
@end
@implementation DynaOverlay
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface DynaActionButton : UIButton
@end
@implementation DynaActionButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event
{
    CGFloat radius = MAX(28, CGRectGetWidth(self.bounds) / 2);
    return hypot(point.x - CGRectGetMidX(self.bounds), point.y - CGRectGetMidY(self.bounds)) <= radius;
}
@end

@interface DynaJoystick : UIView
@property (nonatomic, copy) void (^directionChanged)(SDL_scancode direction);
@property (nonatomic) BOOL floating;
@property (nonatomic) CGFloat diameter;
@property (nonatomic) CGFloat opacity;
@property (nonatomic) CGFloat sensitivity;
@property (nonatomic) CGFloat deadZone;
@property (nonatomic) CGFloat travel;
@property (nonatomic) CGRect startingArea;
@property (nonatomic) CGPoint fixedCenter;
- (void)refresh;
- (void)reset;
@end

@implementation DynaJoystick {
    UIView *_base;
    UIView *_knob;
    DynaStickState _stick;
    UITouch *_activeTouch;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        self.multipleTouchEnabled = YES;
        _base = [[UIView alloc] init];
        _base.userInteractionEnabled = NO;
        _base.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        _base.layer.borderColor = UIColor.whiteColor.CGColor;
        _base.layer.borderWidth = 1;
        [self addSubview:_base];
        _knob = [[UIView alloc] init];
        _knob.userInteractionEnabled = NO;
        _knob.backgroundColor = [UIColor colorWithRed:0.33 green:0.76 blue:0.74 alpha:1];
        [_base addSubview:_knob];
    }
    return self;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event
{
    if (_floating) return CGRectContainsPoint(_startingArea, point);
    return hypot(point.x - _fixedCenter.x, point.y - _fixedCenter.y) <= _diameter / 2;
}

- (void)refresh
{
    _base.hidden = _floating && !_stick.touch;
    _base.alpha = _opacity;
    _base.bounds = CGRectMake(0, 0, _diameter, _diameter);
    _base.layer.cornerRadius = _diameter / 2;
    _base.center = _stick.touch ? CGPointMake(_stick.origin.x, _stick.origin.y) : _fixedCenter;
    CGFloat knob = _diameter * 0.42;
    _knob.bounds = CGRectMake(0, 0, knob, knob);
    _knob.layer.cornerRadius = knob / 2;
    if (!_activeTouch) [self showOffset:(DynaPoint){0, 0}];
}

- (void)showOffset:(DynaPoint)offset
{
    double radius = (_diameter - CGRectGetWidth(_knob.bounds)) / 2 * _travel;
    DynaPoint visible = DynaLimitOffset(offset, radius);
    _knob.center = CGPointMake(_diameter / 2 + visible.x, _diameter / 2 + visible.y);
}

- (void)updateDirection:(DynaDirection)direction
{
    const SDL_scancode codes[] = {SDL_SCANCODE_UNKNOWN, SDL_SCANCODE_LEFT, SDL_SCANCODE_RIGHT,
                                  SDL_SCANCODE_UP, SDL_SCANCODE_DOWN};
    if (self.directionChanged) self.directionChanged(codes[direction]);
}

- (void)updateFromTouch
{
    CGPoint point = [_activeTouch locationInView:self];
    DynaDirection previous = _stick.direction;
    DynaPoint offset = DynaStickMove(&_stick, (DynaPoint){point.x, point.y}, _deadZone, _sensitivity);
    [self showOffset:offset];
    if (_stick.direction != previous) [self updateDirection:_stick.direction];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    UITouch *touch = touches.anyObject;
    CGPoint origin = _floating ? [touch locationInView:self] : _fixedCenter;
    if (DynaStickBegin(&_stick, (uintptr_t)(__bridge const void *)touch, (DynaPoint){origin.x, origin.y})) {
        _activeTouch = touch;
        [self refresh];
        [self updateFromTouch];
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (_activeTouch && [touches containsObject:_activeTouch]) [self updateFromTouch];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (_activeTouch && [touches containsObject:_activeTouch]) [self reset];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [self touchesEnded:touches withEvent:event];
}

- (void)reset
{
    if (DynaStickEnd(&_stick, (uintptr_t)(__bridge const void *)_activeTouch)) {
        _activeTouch = nil;
        [self refresh];
        [self updateDirection:DynaNeutral];
    }
}

@end

@interface DPEmulatorViewController () <UIDocumentPickerDelegate, DOSPadEmulatorDelegate,
    SDL_uikitopenglview_delegate>
@end

@implementation DPEmulatorViewController {
    UIStackView *_home;
    UILabel *_status;
    UIButton *_importButton;
    UIButton *_playButton;
    UIView *_controls;
    UIView *_movement;
    UIStackView *_toolbar;
    UIButton *_handle;
    BOOL _toolbarExpanded;
    UIView *_layoutEditor;
    NSArray<UIButton *> *_editHandles;
    CGPoint _dragStart;
    BOOL _editingLayout;
    BOOL _showingSettings;
    GCController *_controller;
    NSMutableSet<NSNumber *> *_controllerKeys;
    DynaDirection _controllerDirection;
    BOOL _controllerMenuDown;
    BOOL _controllerCancelDown;
    UIButton *_pauseButton;
    UIButton *_bomb;
    UIStackView *_dosKeyboard;
    BOOL _restartGame;
    UIButton *_detonate;
    UIButton *_homeSettingsButton;
    DynaJoystick *_joystick;
    SDL_scancode _joystickKey;
    UIImpactFeedbackGenerator *_bombFeedback;
    UIStackView *_loading;
    BOOL _waitingForGameFrame;
    NSUInteger _launchAttempt;
    NSArray<UIButton *> *_movementButtons;
    NSMutableSet<NSNumber *> *_heldKeys;
    BOOL _running;
    BOOL _importing;
    BOOL _paused;
    BOOL _editingPassword;
    BOOL _applicationActive;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.screenView = [[DPScreenView alloc] initWithDefaultSize];
    self.screenView.delegate = self;
    self.screenView.userInteractionEnabled = NO;
    self.screenView.hidden = YES;
    [self.view addSubview:self.screenView];

    _applicationActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    _heldKeys = [NSMutableSet set];
    _controllerKeys = [NSMutableSet set];
    [self registerControlPreferences];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:DetonationKey])
        [defaults setInteger:[self containsGameExecutable:self.gameFolder] ? 1 : 0 forKey:DetonationKey];
    [defaults registerDefaults:@{BombPulseKey: @1, DetonatePulseKey: @2}];
    DynaLoadBombAppearance();
    [self configureHome];
    [self configureControls];
    [self configureLoading];
    [self refreshControlPreferences];
    [self refreshHome];
    [self observeControllers];
}

- (UIButton *)buttonWithTitle:(NSString *)title action:(SEL)action
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *configuration = [UIButtonConfiguration filledButtonConfiguration];
    configuration.title = title;
    configuration.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    configuration.baseBackgroundColor = [UIColor colorWithRed:0.16 green:0.22 blue:0.30 alpha:1];
    configuration.baseForegroundColor = UIColor.whiteColor;
    button.configuration = configuration;
    if (action) {
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    }
    return button;
}

- (UIButton *)keyButton:(NSString *)title label:(NSString *)label
    scancode:(SDL_scancode)scancode inView:(UIView *)parent
{
    BOOL action = scancode == SDL_SCANCODE_SPACE || scancode == SDL_SCANCODE_LALT;
    UIButton *button = action ? [[DynaActionButton alloc] initWithFrame:CGRectZero]
                              : [self buttonWithTitle:title action:NULL];
    if (action) button.configuration = [UIButtonConfiguration filledButtonConfiguration];
    button.accessibilityLabel = label;
    button.exclusiveTouch = NO;
    button.tag = scancode;
    [button addTarget:self action:@selector(keyDown:) forControlEvents:UIControlEventTouchDown | (action ? 0 : UIControlEventTouchDragEnter)];
    [button addTarget:self action:@selector(keyUp:) forControlEvents:UIControlEventTouchUpInside |
        UIControlEventTouchUpOutside | UIControlEventTouchCancel | (action ? 0 : UIControlEventTouchDragExit)];
    [parent addSubview:button];
    return button;
}

- (void)configureHome
{
    UILabel *title = [[UILabel alloc] init];
    title.text = @"Dyna Blaster";
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle];
    title.textAlignment = NSTextAlignmentCenter;

    _status = [[UILabel alloc] init];
    _status.textColor = UIColor.secondaryLabelColor;
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 0;

    _importButton = [self buttonWithTitle:@"Importovat hru (složka nebo ZIP)" action:@selector(pickGameFolder)];
    _playButton = [self buttonWithTitle:@"Hrát" action:@selector(play)];
    _homeSettingsButton = [self buttonWithTitle:@"Nastavení" action:@selector(showSettings)];
    _home = [[UIStackView alloc] initWithArrangedSubviews:@[title, _status, _importButton, _playButton, _homeSettingsButton]];
    _home.axis = UILayoutConstraintAxisVertical;
    _home.spacing = 8;
    _home.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_home];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_home.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_home.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [_home.widthAnchor constraintEqualToConstant:320],
        [_importButton.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [_playButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

- (void)configureControls
{
    _controls = [[DynaOverlay alloc] init];
    _controls.hidden = YES;
    [self.view addSubview:_controls];
    _movement = [[DynaOverlay alloc] init];
    _movement.clipsToBounds = YES;
    [_controls addSubview:_movement];

    _joystick = [[DynaJoystick alloc] initWithFrame:CGRectZero];
    __weak DPEmulatorViewController *weakSelf = self;
    _joystick.directionChanged = ^(SDL_scancode direction) {
        [weakSelf joystickChangedDirection:direction];
    };
    [_movement addSubview:_joystick];

    UIButton *up = [self keyButton:@"↑" label:@"Nahoru" scancode:SDL_SCANCODE_UP inView:_movement];
    UIButton *left = [self keyButton:@"←" label:@"Doleva" scancode:SDL_SCANCODE_LEFT inView:_movement];
    UIButton *down = [self keyButton:@"↓" label:@"Dolů" scancode:SDL_SCANCODE_DOWN inView:_movement];
    UIButton *right = [self keyButton:@"→" label:@"Doprava" scancode:SDL_SCANCODE_RIGHT inView:_movement];
    _bomb = [self keyButton:@"Bomba" label:@"Položit bombu" scancode:SDL_SCANCODE_SPACE inView:_movement];
    _detonate = [self keyButton:@"Odpálit" label:@"Odpálit bombu" scancode:SDL_SCANCODE_LALT inView:_movement];
    _movementButtons = @[up, left, down, right, _bomb, _detonate];
    _bombFeedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];

    _pauseButton = [self buttonWithTitle:@"Pauza" action:@selector(togglePause)];
    UIButton *password = [self buttonWithTitle:@"Heslo" action:@selector(showPassword)];
    UIButton *enter = [self buttonWithTitle:@"Enter" action:@selector(toolbarKey:)];
    enter.tag = SDL_SCANCODE_RETURN;
    UIButton *escape = [self buttonWithTitle:@"Esc" action:@selector(toolbarKey:)];
    escape.tag = SDL_SCANCODE_ESCAPE;
    UIButton *settings = [self buttonWithTitle:@"Nastavení" action:@selector(showSettings)];
    _toolbar = [[UIStackView alloc] initWithArrangedSubviews:@[_pauseButton, password, enter, escape, settings]];
    _toolbar.spacing = 4;
    _toolbar.distribution = UIStackViewDistributionFillEqually;
    _toolbar.hidden = YES;
    [_controls addSubview:_toolbar];

    _handle = [self buttonWithTitle:@"⌄" action:@selector(toggleToolbar)];
    UIButtonConfiguration *handleStyle = [UIButtonConfiguration plainButtonConfiguration];
    handleStyle.title = @"⌄";
    handleStyle.baseForegroundColor = UIColor.whiteColor;
    handleStyle.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 0, 0);
    _handle.configuration = handleStyle;
    _handle.accessibilityLabel = @"Herní nabídka";
    [_controls addSubview:_handle];
    for (NSNumber *value in @[@(UISwipeGestureRecognizerDirectionDown), @(UISwipeGestureRecognizerDirectionUp)]) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipeToolbar:)];
        swipe.direction = value.unsignedIntegerValue;
        [_handle addGestureRecognizer:swipe];
        if (swipe.direction == UISwipeGestureRecognizerDirectionUp) {
            UISwipeGestureRecognizer *barSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipeToolbar:)];
            barSwipe.direction = swipe.direction;
            [_toolbar addGestureRecognizer:barSwipe];
        }
    }
}

- (void)styleRoundButton:(UIButton *)button title:(NSString *)title symbol:(NSString *)symbol
                   color:(UIColor *)color opacity:(CGFloat)opacity
{
    UIButtonConfiguration *configuration = button.configuration;
    configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    configuration.baseBackgroundColor = [color colorWithAlphaComponent:opacity];
    configuration.baseForegroundColor = [UIColor.whiteColor colorWithAlphaComponent:opacity];
    configuration.title = opacity > 0 ? title : nil;
    configuration.image = opacity > 0 ? [UIImage systemImageNamed:symbol] : nil;
    configuration.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    configuration.imagePlacement = NSDirectionalRectEdgeTop;
    configuration.imagePadding = 2;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 0, 0);
    configuration.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        styled[NSForegroundColorAttributeName] = [UIColor.whiteColor colorWithAlphaComponent:opacity];
        return styled;
    };
    button.configuration = configuration;
}

- (void)toggleToolbar
{
    [self setToolbarExpanded:!_toolbarExpanded animated:YES];
}

- (void)swipeToolbar:(UISwipeGestureRecognizer *)gesture
{
    [self setToolbarExpanded:gesture.direction == UISwipeGestureRecognizerDirectionDown animated:YES];
}

- (void)setToolbarExpanded:(BOOL)expanded animated:(BOOL)animated
{
    if (_toolbarExpanded == expanded) return;
    [self releaseKeys];
    _toolbarExpanded = expanded;
    _movement.userInteractionEnabled = !expanded && ![self emulationSuspended];
    _toolbar.userInteractionEnabled = expanded;
    if (expanded) {
        _toolbar.hidden = NO;
        _toolbar.alpha = 0;
        _toolbar.transform = CGAffineTransformMakeTranslation(0, -10);
    }
    UIButtonConfiguration *configuration = _handle.configuration;
    configuration.title = expanded ? @"⌃" : @"⌄";
    _handle.configuration = configuration;
    _handle.accessibilityValue = expanded ? @"Rozbalená" : @"Skrytá";
    [UIView animateWithDuration:animated && !UIAccessibilityIsReduceMotionEnabled() ? 0.18 : 0
                          delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_toolbar.alpha = expanded ? MAX(0.02, [self preference:ToolbarOpacityKey]) : 0;
        self->_toolbar.transform = expanded ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -10);
    } completion:^(BOOL finished) {
        if (!self->_toolbarExpanded) self->_toolbar.hidden = YES;
    }];
}

- (void)toolbarKey:(UIButton *)button
{
    [self setToolbarExpanded:NO animated:YES];
    if (![self emulationSuspended] && _running && !_waitingForGameFrame) {
        [DOSPadEmulator.sharedInstance sendKey:(int)button.tag];
    }
}

- (void)configureLoading
{
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    UILabel *label = [[UILabel alloc] init];
    label.text = @"Spouštím hru…";
    label.textColor = UIColor.whiteColor;
    _loading = [[UIStackView alloc] initWithArrangedSubviews:@[spinner, label]];
    _loading.axis = UILayoutConstraintAxisVertical;
    _loading.spacing = 12;
    _loading.hidden = YES;
    _loading.userInteractionEnabled = NO;
    _loading.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_loading];
    [NSLayoutConstraint activateConstraints:@[
        [_loading.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [_loading.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor]
    ]];
}

- (void)registerControlPreferences
{
    DynaRegisterPreferences(NSUserDefaults.standardUserDefaults, NSBundle.mainBundle.bundleIdentifier,
                            [self containsGameExecutable:self.gameFolder]);
}

- (CGFloat)preference:(NSString *)key
{
    return [NSUserDefaults.standardUserDefaults doubleForKey:key];
}

- (void)refreshControlPreferences
{
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:MovementKey];
    _joystick.floating = mode == DynaFloating;
    _joystick.hidden = mode == DynaArrows;
    for (NSUInteger i = 0; i < 4; i++) {
        UIButton *arrow = _movementButtons[i];
        arrow.hidden = mode != DynaArrows;
        arrow.alpha = 0.35;
    }
    _joystick.diameter = [self preference:SizeKey];
    _joystick.opacity = [self preference:OpacityKey];
    _joystick.sensitivity = [self preference:SensitivityKey];
    _joystick.deadZone = [self preference:DeadZoneKey];
    _joystick.travel = [self preference:TravelKey];
    [self styleRoundButton:_bomb title:@"Bomba" symbol:@"flame.fill"
                     color:[UIColor colorWithRed:0.65 green:0.23 blue:0.13 alpha:1]
                   opacity:[self preference:BombOpacityKey]];
    UIImage *customPhoto = DynaBombButtonPhoto();
    if (customPhoto && [self preference:BombOpacityKey] > 0) {
        UIButtonConfiguration *configuration = _bomb.configuration;
        UIBackgroundConfiguration *background = configuration.background;
        background.image = customPhoto;
        background.imageContentMode = UIViewContentModeScaleAspectFit;
        configuration.background = background;
        configuration.image = nil;
        configuration.title = nil;
        _bomb.configuration = configuration;
        _bomb.alpha = MAX(0.02, [self preference:BombOpacityKey]);
    } else {
        _bomb.alpha = 1;
    }
    [self styleRoundButton:_detonate title:@"Odpálit" symbol:@"bolt.fill"
                     color:[UIColor colorWithRed:0.18 green:0.32 blue:0.42 alpha:1]
                   opacity:[self preference:DetonateOpacityKey]];
    _toolbar.alpha = _toolbarExpanded ? MAX(0.02, [self preference:ToolbarOpacityKey]) : 0;
    _handle.alpha = 0.35;
    _movement.hidden = [self preference:HideTouchKey] && _controller != nil;
    dospad_set_volume((int)lround([self preference:VolumeKey] * 100));
    [self.view setNeedsLayout];
}

- (void)addSliderTo:(UIStackView *)form title:(NSString *)title key:(NSString *)key
                min:(float)minimum max:(float)maximum unit:(NSString *)unit
{
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.numberOfLines = 0;
    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = minimum;
    slider.maximumValue = maximum;
    slider.value = [self preference:key];
    slider.accessibilityLabel = title;
    UILabel *value = [[UILabel alloc] init];
    value.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
    value.textAlignment = NSTextAlignmentRight;
    value.textColor = UIColor.secondaryLabelColor;
    BOOL percentage = [unit isEqualToString:@"%"];
    NSString *(^format)(float) = ^NSString *(float v) {
        return percentage ? [NSString stringWithFormat:@"%.0f %%", v * 100] :
                            [NSString stringWithFormat:@"%.0f %@", v, unit];
    };
    value.text = format(slider.value);
    slider.accessibilityValue = value.text;
    __weak DPEmulatorViewController *weakSelf = self;
    __weak UISlider *weakSlider = slider;
    [slider addAction:[UIAction actionWithHandler:^(UIAction *action) {
        float v = weakSlider.value;
        [NSUserDefaults.standardUserDefaults setFloat:v forKey:key];
        value.text = format(v);
        weakSlider.accessibilityValue = value.text;
        [weakSelf refreshControlPreferences];
    }] forControlEvents:UIControlEventValueChanged];
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[label, value]];
    heading.spacing = 10;
    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [form addArrangedSubview:heading];
    [form addArrangedSubview:slider];
}

- (void)addOptionsTo:(UIStackView *)form title:(NSString *)title key:(NSString *)key
             options:(NSArray<NSString *> *)options
{
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    UISegmentedControl *control = [[UISegmentedControl alloc] initWithItems:options];
    control.selectedSegmentIndex = [NSUserDefaults.standardUserDefaults integerForKey:key];
    control.accessibilityLabel = title;
    __weak DPEmulatorViewController *weakSelf = self;
    __weak UISegmentedControl *weakControl = control;
    [control addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [NSUserDefaults.standardUserDefaults setInteger:weakControl.selectedSegmentIndex forKey:key];
        [weakSelf refreshControlPreferences];
    }] forControlEvents:UIControlEventValueChanged];
    [form addArrangedSubview:label];
    [form addArrangedSubview:control];
}

- (void)showSettings
{
    _showingSettings = YES;
    [self updatePause];
    UIViewController *page = [[UIViewController alloc] init];
    page.title = @"Nastavení";
    page.view.backgroundColor = UIColor.systemBackgroundColor;
    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Hotovo"
        style:UIBarButtonItemStyleDone target:self action:@selector(closeSettings)];
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [page.view addSubview:scroll];
    UIStackView *form = [[UIStackView alloc] init];
    form.axis = UILayoutConstraintAxisVertical;
    form.spacing = 9;
    form.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:form];
    UILayoutGuide *safe = page.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [form.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [form.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [form.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],
        [form.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36],
        [form.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:18],
        [form.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-18]
    ]];
    [self addOptionsTo:form title:@"Herní obraz" key:StretchKey options:@[@"Původní poměr 4:3", @"Celá bezpečná plocha"]];
    [self addOptionsTo:form title:@"Pohyb" key:MovementKey options:@[@"Plovoucí", @"Pevný", @"Šipky"]];
    [self addSliderTo:form title:@"Velikost joysticku" key:SizeKey min:72 max:160 unit:@"bodů"];
    [self addSliderTo:form title:@"Neprůhlednost joysticku" key:OpacityKey min:0 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Citlivost joysticku" key:SensitivityKey min:0.5 max:2 unit:@"%"];
    [self addSliderTo:form title:@"Mrtvá zóna" key:DeadZoneKey min:0 max:50 unit:@"bodů"];
    [self addSliderTo:form title:@"Maximální výchylka páčky" key:TravelKey min:0.2 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Šířka levé aktivní oblasti" key:ZoneKey min:0.2 max:0.65 unit:@"%"];
    [self addSliderTo:form title:@"Velikost tlačítka Bomba" key:BombSizeKey min:44 max:112 unit:@"bodů"];
    [self addSliderTo:form title:@"Neprůhlednost tlačítka Bomba" key:BombOpacityKey min:0 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Velikost tlačítka Odpálit" key:DetonateSizeKey min:44 max:112 unit:@"bodů"];
    [self addSliderTo:form title:@"Neprůhlednost tlačítka Odpálit" key:DetonateOpacityKey min:0 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Neprůhlednost horní lišty" key:ToolbarOpacityKey min:0.2 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Haptika při položení bomby (0 % vypne)" key:HapticsKey min:0 max:1 unit:@"%"];
    [self addSliderTo:form title:@"Hlasitost hry" key:VolumeKey min:0 max:1 unit:@"%"];
    [self addOptionsTo:form title:@"Dotyková tlačítka s připojeným ovladačem" key:HideTouchKey
               options:@[@"Zobrazit", @"Skrýt"]];
    NSArray *pulses = @[@"50 ms", @"100 ms", @"200 ms", @"500 ms"];
    [self addOptionsTo:form title:@"Délka stisku Bomba" key:BombPulseKey options:pulses];
    [self addOptionsTo:form title:@"Délka stisku Odpálit" key:DetonatePulseKey options:pulses];
    [self addOptionsTo:form title:@"Klávesa tlačítka Odpálit" key:DetonationKey
               options:@[@"Levý Ctrl", @"Levý Alt", @"Pravý Alt", @"Mezerník", @"Enter"]];
    [form addArrangedSubview:[self buttonWithTitle:@"Vlastní vzhled bomby" action:@selector(showBombAppearance)]];
    [form addArrangedSubview:[self buttonWithTitle:@"Exportovat diagnostiku" action:@selector(shareDiagnostics:)]];
    if (_running && !_waitingForGameFrame) {
        [form addArrangedSubview:[self buttonWithTitle:@"Otevřít DOS klávesnici" action:@selector(showDOSKeyboard)]];
        [form addArrangedSubview:[self buttonWithTitle:@"Restartovat hru" action:@selector(requestGameRestart)]];
    }
    [form addArrangedSubview:[self buttonWithTitle:@"Upravit rozložení" action:@selector(editFromSettings)]];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)closeSettings
{
    [self dismissViewControllerAnimated:YES completion:^{
        self->_showingSettings = NO;
        [self setToolbarExpanded:NO animated:YES];
        [self updatePause];
    }];
}

- (SDL_scancode)detonationKey
{
    const SDL_scancode keys[] = {SDL_SCANCODE_LCTRL, SDL_SCANCODE_LALT, SDL_SCANCODE_RALT,
                                 SDL_SCANCODE_SPACE, SDL_SCANCODE_RETURN};
    NSInteger selected = [NSUserDefaults.standardUserDefaults integerForKey:DetonationKey];
    return keys[MAX(0, MIN(4, selected))];
}

- (unsigned)pulseFor:(NSString *)key
{
    const unsigned durations[] = {50, 100, 200, 500};
    return durations[MAX(0, MIN(3, [NSUserDefaults.standardUserDefaults integerForKey:key]))];
}

- (void)sendControlKey:(SDL_scancode)key down:(BOOL)down source:(const char *)source
{
    if (key == SDL_SCANCODE_LALT || key == SDL_SCANCODE_SPACE) {
        BOOL bomb = key == SDL_SCANCODE_SPACE;
        dyna_ios_action_key(bomb ? key : [self detonationKey],
            [self pulseFor:bomb ? BombPulseKey : DetonatePulseKey], down, source);
    } else {
        [DOSPadEmulator.sharedInstance sendKey:key pressed:down];
    }
}

- (void)showBombAppearance
{
    UINavigationController *navigation = (UINavigationController *)self.presentedViewController;
    if (![navigation isKindOfClass:UINavigationController.class]) return;
    DynaBombAppearanceController *page = [[DynaBombAppearanceController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.gameRunning = _running && !_waitingForGameFrame;
    __weak DPEmulatorViewController *weakSelf = self;
    page.appearanceChanged = ^{ [weakSelf refreshControlPreferences]; };
    [navigation pushViewController:page animated:YES];
}

- (void)shareDiagnostics:(UIButton *)sender
{
    NSMutableData *data = [NSMutableData dataWithLength:1024*640];
    data.length = dyna_ios_copy_diagnostics(data.mutableBytes, data.length);
    NSString *trace = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    NSString *summary = [NSString stringWithFormat:@"Dyna Blaster %@ / iOS %@\nBomba: %u ms · Odpálit: %u ms · kód %d\n\n%@",
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
        UIDevice.currentDevice.systemVersion, [self pulseFor:BombPulseKey],
        [self pulseFor:DetonatePulseKey], (int)[self detonationKey], trace];
    NSURL *temporary = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    NSURL *url = [temporary URLByAppendingPathComponent:[NSString stringWithFormat:@"DynaBlaster-%@.txt", NSUUID.UUID.UUIDString]];
    if (![summary writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]) return;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView = sender;
    share.popoverPresentationController.sourceRect = sender.bounds;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    };
    UIViewController *source = self.presentedViewController ?: self;
    [source presentViewController:share animated:YES completion:nil];
}

- (void)showDOSKeyboard
{
    [self dismissViewControllerAnimated:YES completion:^{
        self->_showingSettings = NO;
        self->_paused = NO;
        [self setToolbarExpanded:NO animated:NO];
        [self releaseKeys];
        [self updatePause];
        [self->_dosKeyboard removeFromSuperview];
        NSMutableArray *keys = [NSMutableArray array];
        NSArray *names = @[@"Levý Alt", @"Pravý Alt", @"Levý Ctrl", @"Mezerník", @"Enter"];
        const SDL_scancode codes[] = {SDL_SCANCODE_LALT, SDL_SCANCODE_RALT, SDL_SCANCODE_LCTRL,
                                      SDL_SCANCODE_SPACE, SDL_SCANCODE_RETURN};
        for (NSUInteger i = 0; i < names.count; ++i) {
            UIButton *button = [self buttonWithTitle:names[i] action:NULL];
            button.tag = codes[i];
            [button addTarget:self action:@selector(dosKeyDown:) forControlEvents:UIControlEventTouchDown];
            [button addTarget:self action:@selector(dosKeyUp:) forControlEvents:UIControlEventTouchUpInside |
                UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            [keys addObject:button];
        }
        [keys addObject:[self buttonWithTitle:@"Zavřít" action:@selector(closeDOSKeyboard)]];
        self->_dosKeyboard = [[UIStackView alloc] initWithArrangedSubviews:keys];
        self->_dosKeyboard.distribution = UIStackViewDistributionFillEqually;
        self->_dosKeyboard.spacing = 4;
        [self->_controls addSubview:self->_dosKeyboard];
        [self.view setNeedsLayout];
    }];
}

- (void)dosKeyDown:(UIButton *)sender
{
    if (_running && ![self emulationSuspended])
        dyna_ios_action_key((int)sender.tag, [self pulseFor:sender.tag == SDL_SCANCODE_SPACE ? BombPulseKey : DetonatePulseKey], 1, "DOS keyboard");
}

- (void)dosKeyUp:(UIButton *)sender
{
    dyna_ios_action_key((int)sender.tag, [self pulseFor:sender.tag == SDL_SCANCODE_SPACE ? BombPulseKey : DetonatePulseKey], 0, "DOS keyboard");
}

- (void)closeDOSKeyboard
{
    [_dosKeyboard removeFromSuperview];
    _dosKeyboard = nil;
    [self releaseKeys];
}

- (void)requestGameRestart
{
    UIViewController *source = self.presentedViewController ?: self;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Restartovat hru?"
        message:@"Rozehraná relace skončí. Importované soubory a uložené heslo zůstanou dostupné."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Zrušit" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Restartovat" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [self dismissViewControllerAnimated:YES completion:^{
            self->_showingSettings = NO;
            self->_restartGame = YES;
            [self releaseKeys];
            dyna_ios_request_stop();
            dospad_resume();
        }];
    }]];
    [source presentViewController:alert animated:YES completion:nil];
}

- (void)editFromSettings
{
    [self dismissViewControllerAnimated:YES completion:^{
        self->_showingSettings = NO;
        [self setToolbarExpanded:NO animated:NO];
        [self startLayoutEditor];
    }];
}

- (void)startLayoutEditor
{
    _editingLayout = YES;
    [self updatePause];
    UIView *editor = [[UIView alloc] init];
    editor.backgroundColor = [UIColor colorWithWhite:0.08 alpha:_running ? 0.42 : 1];
    _layoutEditor = editor;
    [self.view addSubview:editor];

    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:MovementKey];
    NSArray *titles = @[@"↑", @"←", @"↓", @"→", @"Bomba", @"Odpálit", @"Páčka"];
    NSMutableArray<UIButton *> *handles = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        if ((i < 4 && mode != DynaArrows) || (i == 6 && mode == DynaArrows)) continue;
        UIButton *handle = [self buttonWithTitle:titles[i] action:NULL];
        if (i == 4 && DynaBombButtonPhoto()) {
            handle.configuration = _bomb.configuration;
            handle.accessibilityLabel = @"Poloha tlačítka Bomba";
        }
        if (i == 6 && mode == DynaFloating) {
            UIButtonConfiguration *configuration = handle.configuration;
            configuration.title = @"Pevná páčka";
            handle.configuration = configuration;
        }
        handle.tag = i;
        handle.exclusiveTouch = YES;
        [handle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveLayoutControl:)]];
        [editor addSubview:handle];
        [handles addObject:handle];
    }
    _editHandles = handles;
    UIButton *done = [self buttonWithTitle:@"Hotovo" action:@selector(stopLayoutEditor)];
    UIButton *reset = [self buttonWithTitle:@"Výchozí rozložení" action:@selector(resetLayout)];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[reset, done]];
    bar.spacing = 8;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [editor addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.centerXAnchor constraintEqualToAnchor:editor.centerXAnchor],
        [bar.topAnchor constraintEqualToAnchor:editor.topAnchor],
        [bar.heightAnchor constraintEqualToConstant:44]
    ]];
    [self.view setNeedsLayout];
}

- (void)stopLayoutEditor
{
    [_layoutEditor removeFromSuperview];
    _layoutEditor = nil;
    _editHandles = nil;
    _editingLayout = NO;
    [self updatePause];
}

- (void)resetLayout
{
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSUInteger i = 0; i < 7; i++) {
        [defaults removeObjectForKey:DynaPositionKey(i)];
    }
    for (NSString *key in @[SizeKey, BombSizeKey, DetonateSizeKey]) {
        [defaults removeObjectForKey:key];
    }
    [self refreshControlPreferences];
}

- (CGFloat)controlSize:(NSInteger)index
{
    if (index == 4) return [self preference:BombSizeKey];
    if (index == 5) return [self preference:DetonateSizeKey];
    if (index == 6) return [self preference:SizeKey];
    return 44;
}

- (CGRect)controlFrame:(NSInteger)index inSize:(CGSize)area
{
    CGFloat size = [self controlSize:index];
    CGFloat inset = MAX(index == 4 || index == 5 ? 28 : 22, size / 2) + 4;
    const DynaPoint defaults[] = {{0.08, 0.83}, {0, 1}, {0.08, 1}, {0.16, 1},
                                  {1, 1}, {1, 0.77}, {0, 1}};
    NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:DynaPositionKey(index)];
    DynaPoint normalized = stored.count == 2 ? (DynaPoint){[stored[0] doubleValue], [stored[1] doubleValue]}
                                            : defaults[index];
    DynaPoint center = DynaControlCenter(normalized, area.width, area.height, inset);
    return CGRectMake(center.x - size / 2, center.y - size / 2, size, size);
}

- (void)moveLayoutControl:(UIPanGestureRecognizer *)gesture
{
    UIView *handle = gesture.view;
    if (gesture.state == UIGestureRecognizerStateBegan) _dragStart = handle.center;
    CGPoint translation = [gesture translationInView:_layoutEditor];
    CGFloat size = [self controlSize:handle.tag];
    CGFloat inset = MAX(handle.tag == 4 || handle.tag == 5 ? 28 : 22, size / 2) + 4;
    CGFloat w = CGRectGetWidth(_layoutEditor.bounds);
    CGFloat h = CGRectGetHeight(_layoutEditor.bounds);
    CGFloat x = DynaClamp((_dragStart.x + translation.x - inset) / MAX(1, w - 2 * inset), 0, 1);
    CGFloat y = DynaClamp((_dragStart.y + translation.y - inset) / MAX(1, h - 2 * inset), 0, 1);
    DynaStorePosition(NSUserDefaults.standardUserDefaults, handle.tag, (DynaPoint){x, y});
    [self.view setNeedsLayout];
}

- (NSURL *)gameFolder
{
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"DynaBlaster" isDirectory:YES];
}

- (BOOL)containsGameExecutable:(NSURL *)folder
{
    NSArray<NSURL *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder
        includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:0 error:nil];
    for (NSURL *item in items) {
        if ([item.lastPathComponent caseInsensitiveCompare:@"DYNA.EXE"] != NSOrderedSame) {
            continue;
        }
        NSNumber *regularFile = nil;
        [item getResourceValue:&regularFile forKey:NSURLIsRegularFileKey error:nil];
        if (regularFile.boolValue) {
            return YES;
        }
    }
    return NO;
}

- (void)refreshHome
{
    BOOL imported = [self containsGameExecutable:self.gameFolder];
    _status.text = _importing ? @"Kopíruji soubory…" :
        (imported ? @"Hra je připravena ke spuštění." : @"Vyberte složku nebo ZIP s původními DOS soubory a DYNA.EXE.");
    _playButton.hidden = !imported;
    _playButton.enabled = !_importing;
    UIButtonConfiguration *configuration = _importButton.configuration;
    configuration.title = imported ? @"Nahradit složku hry" : @"Importovat hru (složka nebo ZIP)";
    _importButton.configuration = configuration;
    _importButton.enabled = !_importing;
}

- (void)pickGameFolder
{
    if ([self containsGameExecutable:self.gameFolder]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Nahradit složku hry?"
            message:@"Nový import nahradí dosavadní soubory a nastavení DOS hry. Uložené heslo úrovně zůstane dostupné."
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Zrušit" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Vybrat složku nebo ZIP" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self presentFolderPicker];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self presentFolderPicker];
}

- (void)presentFolderPicker
{
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder, UTTypeZIP] asCopy:NO];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSURL *source = urls.firstObject;
    if (!source || _importing || _running) {
        return;
    }
    _importing = YES;
    [self refreshHome];

    NSURL *destination = self.gameFolder;
    NSURL *parent = [destination URLByDeletingLastPathComponent];
    NSURL *staging = [parent URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *manager = [[NSFileManager alloc] init];
        BOOL scoped = [source startAccessingSecurityScopedResource];
        NSError *error = nil;
        __block NSString *failure = nil;

        if ([manager createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:&error]) {
            NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
            [coordinator coordinateReadingItemAtURL:source options:0 error:&error byAccessor:^(NSURL *folder) {
                NSError *copyError = nil;
                NSURL *candidate = staging;
                NSNumber *isDirectory = nil;
                [folder getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:nil];
                if (!isDirectory.boolValue && [folder.pathExtension.lowercaseString isEqualToString:@"zip"]) {
                    candidate = DynaExtractGameZIP(folder, staging);
                    if (!candidate) failure = @"ZIP se nepodařilo rozbalit nebo v něm nelze jednoznačně najít DYNA.EXE.";
                } else if (![manager copyItemAtURL:folder toURL:staging error:&copyError]) {
                    failure = copyError.localizedDescription;
                }
                if (!failure && ![self containsGameExecutable:candidate]) {
                    failure = @"Chybí DYNA.EXE. Vyberte složku, která ho přímo obsahuje, nebo ZIP.";
                }
                if (!failure) {
                    BOOL installed;
                    if ([manager fileExistsAtPath:destination.path]) {
                        installed = [manager replaceItemAtURL:destination withItemAtURL:candidate
                            backupItemName:nil options:0 resultingItemURL:nil error:&copyError];
                    } else {
                        installed = [manager moveItemAtURL:candidate toURL:destination error:&copyError];
                    }
                    if (!installed) {
                        failure = copyError.localizedDescription;
                    }
                }
            }];
            [manager removeItemAtURL:staging error:nil];
        }
        if (scoped) {
            [source stopAccessingSecurityScopedResource];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self->_importing = NO;
            [self refreshHome];
            if (!failure && !error) DynaResetBombCalibration();
            if (failure || error) {
                [self showMessage:@"Import se nezdařil" body:failure ?: error.localizedDescription];
            }
        });
    });
}

- (void)showMessage:(NSString *)title body:(NSString *)body
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:body preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)play
{
    if (_running || _importing || ![self containsGameExecutable:self.gameFolder]) {
        return;
    }
    DOSPadEmulator *emulator = DOSPadEmulator.sharedInstance;
    emulator.workingDirectory = self.gameFolder;
    emulator.delegate = self;
    [emulator start];
}

- (void)emulatorWillStart:(DOSPadEmulator *)emulator
{
    _running = YES;
    _home.hidden = YES;
    _waitingForGameFrame = YES;
    _loading.hidden = NO;
    [self updatePause];
    NSUInteger attempt = ++_launchAttempt;
    // Keep text-mode prompts reachable if this copy needs user input before it draws graphics.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (attempt == self->_launchAttempt) {
            [self emulatorDidDrawGameFrame];
        }
    });
}

- (void)emulatorDidDrawGameFrame
{
    if (!_running || !_waitingForGameFrame) {
        return;
    }
    _waitingForGameFrame = NO;
    _loading.hidden = YES;
    [self.view bringSubviewToFront:_controls];
    _controls.hidden = NO;
    self.screenView.hidden = NO;
    [_bombFeedback prepare];
}

- (void)emulatorDidStop
{
    [self releaseKeys];
    _running = NO;
    [self closeDOSKeyboard];
    _paused = NO;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    _waitingForGameFrame = NO;
    _loading.hidden = YES;
    _home.hidden = NO;
    _controls.hidden = YES;
    self.screenView.hidden = YES;
    [self setToolbarExpanded:NO animated:NO];
    [self refreshHome];
    if (_restartGame) {
        _restartGame = NO;
        [self play];
    }
}

- (void)emulator:(DOSPadEmulator *)emulator saveScreenshot:(NSString *)path
{
    UIImage *image = [self.screenView capture];
    if (image) {
        [UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
    }
}

- (void)emulator:(DOSPadEmulator *)emulator open:(NSString *)path
{
    // A running DOS session retains its own local game directory.
}

- (BOOL)pressKey:(SDL_scancode)scancode
{
    NSNumber *code = @(scancode);
    if (!_running || _waitingForGameFrame || [self emulationSuspended] || _toolbarExpanded || [_heldKeys containsObject:code]) {
        return NO;
    }
    [_heldKeys addObject:code];
    if (![_controllerKeys containsObject:code])
        [self sendControlKey:scancode down:YES source:"touch"];
    return YES;
}

- (void)releaseKey:(SDL_scancode)scancode
{
    NSNumber *code = @(scancode);
    if ([_heldKeys containsObject:code]) {
        if (![_controllerKeys containsObject:code])
            [self sendControlKey:scancode down:NO source:"touch"];
        [_heldKeys removeObject:code];
    }
}

- (void)keyDown:(UIButton *)button
{
    SDL_scancode scancode = (SDL_scancode)button.tag;
    if ([self pressKey:scancode] && scancode == SDL_SCANCODE_SPACE) {
        CGFloat intensity = [self preference:HapticsKey];
        if (intensity > 0) {
            [_bombFeedback impactOccurredWithIntensity:intensity];
            [_bombFeedback prepare];
        }
    }
}

- (void)keyUp:(UIButton *)button
{
    [self releaseKey:(SDL_scancode)button.tag];
}

- (void)joystickChangedDirection:(SDL_scancode)direction
{
    [self releaseKey:_joystickKey];
    _joystickKey = SDL_SCANCODE_UNKNOWN;
    if (direction == SDL_SCANCODE_UNKNOWN) {
        for (NSUInteger index = 0; index < 4; index++) {
            [self releaseKey:(SDL_scancode)_movementButtons[index].tag];
        }
    } else if ([self pressKey:direction]) {
        _joystickKey = direction;
    }
}

- (void)releaseKeys
{
    [_joystick reset];
    NSMutableSet<NSNumber *> *keys = [_heldKeys mutableCopy];
    [keys unionSet:_controllerKeys];
    for (NSNumber *code in keys) {
        [self sendControlKey:(SDL_scancode)code.intValue down:NO source:"cancel"];
    }
    [_heldKeys removeAllObjects];
    [_controllerKeys removeAllObjects];
    _controllerDirection = DynaNeutral;
    dospad_release_game_keys();
}

- (void)observeControllers
{
    NSNotificationCenter *notifications = NSNotificationCenter.defaultCenter;
    [notifications addObserver:self selector:@selector(controllersChanged:)
                          name:GCControllerDidConnectNotification object:nil];
    [notifications addObserver:self selector:@selector(controllersChanged:)
                          name:GCControllerDidDisconnectNotification object:nil];
    [self controllersChanged:nil];
}

- (void)controllersChanged:(NSNotification *)notification
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self controllersChanged:notification]; });
        return;
    }
    GCController *available = nil;
    for (GCController *controller in GCController.controllers) {
        if (controller.extendedGamepad) {
            available = controller;
            if (controller == _controller) break;
        }
    }
    if (available == _controller) return;
    [self releaseKeys];
    _controller.extendedGamepad.valueChangedHandler = nil;
    _controller = available;
    _controllerMenuDown = NO;
    _controllerCancelDown = NO;
    available.handlerQueue = dispatch_get_main_queue();
    __weak DPEmulatorViewController *weakSelf = self;
    available.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *pad, GCControllerElement *element) {
        [weakSelf updateGamepad:pad];
    };
    [self refreshControlPreferences];
}

- (void)updateGamepad:(GCExtendedGamepad *)pad
{
    if (pad != _controller.extendedGamepad || !_running || _waitingForGameFrame) return;

    BOOL menu = pad.buttonMenu.isPressed;
    BOOL cancel = pad.buttonY.isPressed;
    BOOL menuPressed = menu && !_controllerMenuDown;
    BOOL cancelPressed = cancel && !_controllerCancelDown;
    _controllerMenuDown = menu;
    _controllerCancelDown = cancel;
    if (!_applicationActive || _showingSettings || _editingLayout || _editingPassword) return;
    if (menuPressed) {
        [self togglePause];
        return;
    }
    if (_paused || _toolbarExpanded) return;
    if (cancelPressed) [DOSPadEmulator.sharedInstance sendKey:SDL_SCANCODE_ESCAPE];

    DynaPoint offset = {pad.dpad.xAxis.value, -pad.dpad.yAxis.value};
    if (offset.x == 0 && offset.y == 0) {
        offset = (DynaPoint){pad.leftThumbstick.xAxis.value, -pad.leftThumbstick.yAxis.value};
    }
    _controllerDirection = DynaDirectionForOffset(offset, 0.23, 1, _controllerDirection);
    const SDL_scancode directions[] = {SDL_SCANCODE_UNKNOWN, SDL_SCANCODE_LEFT, SDL_SCANCODE_RIGHT,
                                       SDL_SCANCODE_UP, SDL_SCANCODE_DOWN};
    NSMutableSet<NSNumber *> *next = [NSMutableSet set];
    if (_controllerDirection != DynaNeutral) [next addObject:@(directions[_controllerDirection])];
    if (pad.buttonA.isPressed) [next addObject:@(SDL_SCANCODE_SPACE)];
    if (pad.buttonB.isPressed) [next addObject:@(SDL_SCANCODE_LALT)];
    if (pad.buttonX.isPressed) [next addObject:@(SDL_SCANCODE_RETURN)];
    for (NSNumber *key in _controllerKeys) {
        if (![next containsObject:key] && ![_heldKeys containsObject:key])
            [self sendControlKey:(SDL_scancode)key.intValue down:NO source:"controller"];
    }
    for (NSNumber *key in next) {
        if (![_controllerKeys containsObject:key] && ![_heldKeys containsObject:key])
            [self sendControlKey:(SDL_scancode)key.intValue down:YES source:"controller"];
    }
    [_controllerKeys setSet:next];
}

- (void)setApplicationActive:(BOOL)active
{
    _applicationActive = active;
    [self updatePause];
}

- (void)togglePause
{
    _paused = !_paused;
    [self setToolbarExpanded:NO animated:YES];
    [self updatePause];
}

- (BOOL)emulationSuspended
{
    return _paused || _editingPassword || _showingSettings || _editingLayout || !_applicationActive;
}

- (void)updatePause
{
    BOOL suspended = [self emulationSuspended];
    UIApplication.sharedApplication.idleTimerDisabled = _running && !suspended;
    if (suspended) {
        [self releaseKeys];
        dospad_pause();
    } else {
        dospad_resume();
    }
    _movement.userInteractionEnabled = !suspended && !_toolbarExpanded;
    UIButtonConfiguration *configuration = _pauseButton.configuration;
    configuration.title = _paused ? @"Pokračovat" : @"Pauza";
    _pauseButton.configuration = configuration;
}

- (void)showPassword
{
    _editingPassword = YES;
    [self updatePause];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Heslo úrovně"
        message:@"Kód z obrazovky hry si uložte. Pro obnovení nejprve otevřete ve hře nabídku PASSWORD."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"8 písmen";
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.text = [NSUserDefaults.standardUserDefaults stringForKey:ProgressPasswordKey];
    }];
    __weak UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:@"Zavřít" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        self->_editingPassword = NO;
        [self setToolbarExpanded:NO animated:YES];
        [self updatePause];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Uložit" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self handlePassword:field.text sendToGame:NO];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Zadat do hry" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self handlePassword:field.text sendToGame:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)handlePassword:(NSString *)text sendToGame:(BOOL)send
{
    NSString *password = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString;
    NSCharacterSet *nonLetters = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZ"].invertedSet;
    _editingPassword = NO;
    [self setToolbarExpanded:NO animated:YES];
    if (password.length != 8 || [password rangeOfCharacterFromSet:nonLetters].location != NSNotFound) {
        [self updatePause];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showMessage:@"Neplatné heslo" body:@"Heslo musí obsahovat osm písmen A–Z."];
        });
        return;
    }
    if (send) {
        _paused = NO;
        [self updatePause];
        [DOSPadEmulator.sharedInstance sendText:password.lowercaseString];
    } else {
        [NSUserDefaults.standardUserDefaults setObject:password forKey:ProgressPasswordKey];
        [self updatePause];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [self releaseKeys];
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGSize area = safe.size;
    _controls.frame = safe;
    _movement.frame = _controls.bounds;
    _joystick.frame = _movement.bounds;
    DynaRect game = DynaGameRect(area.width, area.height, [self preference:StretchKey] != 0);
    DynaRect zone = DynaFloatingZone(game, [self preference:ZoneKey]);
    _joystick.startingArea = CGRectMake(zone.x, zone.y, zone.width, zone.height);
    CGRect fixed = [self controlFrame:6 inSize:area];
    _joystick.fixedCenter = CGPointMake(CGRectGetMidX(fixed), CGRectGetMidY(fixed));
    [_joystick refresh];
    for (NSUInteger i = 0; i < _movementButtons.count; i++) {
        _movementButtons[i].frame = [self controlFrame:i inSize:area];
    }
    CGFloat barWidth = MIN(540, area.width - 16);
    _toolbar.bounds = CGRectMake(0, 0, MAX(0, barWidth), 44);
    _toolbar.center = CGPointMake(area.width / 2, 54);
    _handle.frame = CGRectMake((area.width - 48) / 2, 0, 48, 32);
    CGFloat keyboardWidth = MIN(650, area.width - 12);
    _dosKeyboard.frame = CGRectMake((area.width-keyboardWidth)/2, area.height-52, keyboardWidth, 44);
    _layoutEditor.frame = safe;
    for (UIButton *handle in _editHandles) {
        handle.frame = [self controlFrame:handle.tag inSize:area];
    }
    [self layoutScreen];
}

- (void)layoutScreen
{
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGSize pixels = self.screenView.bounds.size;
    if (CGRectIsEmpty(safe) || pixels.width <= 0 || pixels.height <= 0) return;
    DynaRect fit = DynaGameRect(safe.size.width, safe.size.height, [self preference:StretchKey] != 0);
    self.screenView.center = CGPointMake(safe.origin.x + fit.x + fit.width / 2,
                                         safe.origin.y + fit.y + fit.height / 2);
    self.screenView.transform = CGAffineTransformMakeScale(fit.width / pixels.width, fit.height / pixels.height);
    self.screenView.layer.magnificationFilter = kCAFilterNearest;
    self.screenView.layer.minificationFilter = kCAFilterNearest;
}

- (void)onResize:(CGSize)size
{
    self.screenView.bounds = (CGRect){CGPointZero, size};
    [self layoutScreen];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
    return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden
{
    return YES;
}

@end
