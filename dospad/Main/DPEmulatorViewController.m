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

static NSString * const ProgressPasswordKey = @"DynaBlaster.ProgressPassword";

static NSString * const JoystickArrowsKey = @"DynaBlaster.UseArrows";
static NSString * const JoystickSizeKey = @"DynaBlaster.JoystickSize";
static NSString * const JoystickOpacityKey = @"DynaBlaster.JoystickOpacity";
static NSString * const JoystickSensitivityKey = @"DynaBlaster.JoystickSensitivity";

@interface DynaJoystick : UIView
@property (nonatomic, copy) void (^directionChanged)(SDL_scancode direction);
@property (nonatomic) CGFloat deadZone;
- (void)reset;
@end

@implementation DynaJoystick {
    UIView *_knob;
    CGPoint _offset;
    SDL_scancode _direction;
    UITouch *_activeTouch;
}

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = YES;
        self.exclusiveTouch = NO;
        self.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.46].CGColor;
        self.layer.borderWidth = 1;
        _knob = [[UIView alloc] init];
        _knob.backgroundColor = [UIColor colorWithRed:0.33 green:0.76 blue:0.74 alpha:1];
        _knob.userInteractionEnabled = NO;
        [self addSubview:_knob];
        self.accessibilityLabel = @"Směrový joystick";
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGFloat diameter = CGRectGetWidth(self.bounds);
    CGFloat knobSize = diameter * 0.44;
    self.layer.cornerRadius = diameter / 2;
    _knob.bounds = CGRectMake(0, 0, knobSize, knobSize);
    _knob.layer.cornerRadius = knobSize / 2;
    [self positionKnob];
}

- (void)positionKnob
{
    _knob.center = CGPointMake(CGRectGetMidX(self.bounds) + _offset.x,
                               CGRectGetMidY(self.bounds) + _offset.y);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event
{
    CGFloat radius = CGRectGetWidth(self.bounds) / 2;
    return hypot(point.x - radius, point.y - radius) <= radius;
}

- (void)updateFromTouch:(UITouch *)touch
{
    CGFloat radius = CGRectGetWidth(self.bounds) / 2;
    CGPoint point = [touch locationInView:self];
    CGFloat dx = point.x - radius;
    CGFloat dy = point.y - radius;
    CGFloat distance = hypot(dx, dy);
    CGFloat travel = radius * 0.51;
    CGFloat scale = distance > travel ? travel / distance : 1;
    _offset = CGPointMake(dx * scale, dy * scale);

    SDL_scancode direction = SDL_SCANCODE_UNKNOWN;
    CGFloat threshold = self.deadZone * radius;
    if (_direction != SDL_SCANCODE_UNKNOWN) {
        threshold *= 0.76;
    }
    if (distance > threshold) {
        // A small bias toward the held axis avoids chatter near a diagonal.
        BOOL horizontal = _direction == SDL_SCANCODE_LEFT || _direction == SDL_SCANCODE_RIGHT;
        BOOL vertical = _direction == SDL_SCANCODE_UP || _direction == SDL_SCANCODE_DOWN;
        horizontal = fabs(dx) * (horizontal ? 1.15 : 1) >= fabs(dy) * (vertical ? 1.15 : 1);
        direction = horizontal ? (dx < 0 ? SDL_SCANCODE_LEFT : SDL_SCANCODE_RIGHT)
                               : (dy < 0 ? SDL_SCANCODE_UP : SDL_SCANCODE_DOWN);
    }
    [self positionKnob];
    [self updateDirection:direction];
}

- (void)updateDirection:(SDL_scancode)direction
{
    if (direction != _direction) {
        _direction = direction;
        if (self.directionChanged) {
            self.directionChanged(direction);
        }
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (!_activeTouch) {
        _activeTouch = touches.anyObject;
        [self updateFromTouch:_activeTouch];
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (_activeTouch && [touches containsObject:_activeTouch]) {
        [self updateFromTouch:_activeTouch];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (_activeTouch && [touches containsObject:_activeTouch]) {
        [self reset];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    if (_activeTouch && [touches containsObject:_activeTouch]) {
        [self reset];
    }
}

- (void)reset
{
    _activeTouch = nil;
    _offset = CGPointZero;
    [self positionKnob];
    [self updateDirection:SDL_SCANCODE_UNKNOWN];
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
    UIView *_directions;
    UIView *_actions;
    UIButton *_pauseButton;
    UIButton *_passwordButton;
    UIButton *_settingsButton;
    UIButton *_homeSettingsButton;
    DynaJoystick *_joystick;
    SDL_scancode _joystickKey;
    UIImpactFeedbackGenerator *_bombFeedback;
    UIStackView *_loading;
    BOOL _waitingForGameFrame;
    NSUInteger _launchAttempt;
    NSArray<UIButton *> *_dosButtons;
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
    [self configureHome];
    [self configureControls];
    [self configureLoading];
    [self refreshControlPreferences];
    [self refreshHome];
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
    UIButton *button = [self buttonWithTitle:title action:NULL];
    button.accessibilityLabel = label;
    button.tag = scancode;
    [button addTarget:self action:@selector(keyDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [button addTarget:self action:@selector(keyUp:) forControlEvents:UIControlEventTouchUpInside |
        UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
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

    _importButton = [self buttonWithTitle:@"Importovat složku hry" action:@selector(pickGameFolder)];
    _playButton = [self buttonWithTitle:@"Hrát" action:@selector(play)];
    _homeSettingsButton = [self buttonWithTitle:@"Nastavení ovládání" action:NULL];
    _homeSettingsButton.showsMenuAsPrimaryAction = YES;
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
    _controls = [[UIView alloc] init];
    _controls.hidden = YES;
    [self.view addSubview:_controls];
    _directions = [[UIView alloc] init];
    [_controls addSubview:_directions];
    _actions = [[UIView alloc] init];
    [_controls addSubview:_actions];

    UIButton *up = [self keyButton:@"↑" label:@"Nahoru" scancode:SDL_SCANCODE_UP inView:_directions];
    UIButton *left = [self keyButton:@"←" label:@"Doleva" scancode:SDL_SCANCODE_LEFT inView:_directions];
    UIButton *down = [self keyButton:@"↓" label:@"Dolů" scancode:SDL_SCANCODE_DOWN inView:_directions];
    UIButton *right = [self keyButton:@"→" label:@"Doprava" scancode:SDL_SCANCODE_RIGHT inView:_directions];
    UIButton *bomb = [self keyButton:@"Bomba" label:@"Položit bombu" scancode:SDL_SCANCODE_SPACE inView:_actions];
    UIButton *detonate = [self keyButton:@"Odpálit" label:@"Odpálit bombu" scancode:SDL_SCANCODE_LALT inView:_actions];
    UIButton *enter = [self keyButton:@"↵" label:@"Enter" scancode:SDL_SCANCODE_RETURN inView:_actions];
    UIButton *escape = [self keyButton:@"Esc" label:@"Escape" scancode:SDL_SCANCODE_ESCAPE inView:_actions];
    _dosButtons = @[up, left, down, right, bomb, detonate, enter, escape];
    [self styleRoundButton:bomb symbol:@"flame.fill" color:[UIColor colorWithRed:0.65 green:0.23 blue:0.13 alpha:1]];
    [self styleRoundButton:detonate symbol:@"bolt.fill" color:[UIColor colorWithRed:0.18 green:0.32 blue:0.42 alpha:1]];
    _bombFeedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];
    _joystick = [[DynaJoystick alloc] initWithFrame:CGRectZero];
    __weak DPEmulatorViewController *weakSelf = self;
    _joystick.directionChanged = ^(SDL_scancode direction) {
        [weakSelf joystickChangedDirection:direction];
    };

    _pauseButton = [self buttonWithTitle:@"Pauza" action:@selector(togglePause)];
    [_directions addSubview:_pauseButton];
    _passwordButton = [self buttonWithTitle:@"Heslo" action:@selector(showPassword)];
    [_directions addSubview:_passwordButton];
    [_directions addSubview:_joystick];
    _settingsButton = [self buttonWithTitle:@"⚙" action:NULL];
    _settingsButton.accessibilityLabel = @"Nastavení ovládání";
    _settingsButton.showsMenuAsPrimaryAction = YES;
    [_actions addSubview:_settingsButton];
    [_settingsButton addTarget:self action:@selector(releaseKeys) forControlEvents:UIControlEventMenuActionTriggered];
}

- (void)styleRoundButton:(UIButton *)button symbol:(NSString *)symbol color:(UIColor *)color
{
    UIButtonConfiguration *configuration = button.configuration;
    configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    configuration.baseBackgroundColor = color;
    configuration.image = [UIImage systemImageNamed:symbol];
    configuration.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    configuration.imagePlacement = NSDirectionalRectEdgeTop;
    configuration.imagePadding = 3;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 0, 0);
    configuration.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        return styled;
    };
    button.configuration = configuration;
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

- (UIMenu *)controlOptions:(NSString *)title key:(NSString *)key titles:(NSArray<NSString *> *)titles
{
    NSInteger selected = [NSUserDefaults.standardUserDefaults integerForKey:key];
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    __weak DPEmulatorViewController *weakSelf = self;
    [titles enumerateObjectsUsingBlock:^(NSString *option, NSUInteger index, BOOL *stop) {
        UIAction *action = [UIAction actionWithTitle:option image:nil identifier:nil handler:^(UIAction *action) {
            [weakSelf releaseKeys];
            [NSUserDefaults.standardUserDefaults setInteger:index forKey:key];
            [weakSelf refreshControlPreferences];
        }];
        action.state = selected == (NSInteger)index ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }];
    return [UIMenu menuWithTitle:title children:actions];
}

- (NSInteger)controlPreference:(NSString *)key
{
    return MAX(0, MIN(2, [NSUserDefaults.standardUserDefaults integerForKey:key]));
}

- (void)refreshControlPreferences
{
    [NSUserDefaults.standardUserDefaults registerDefaults:@{
        JoystickSizeKey: @1, JoystickOpacityKey: @1, JoystickSensitivityKey: @1
    }];
    BOOL arrows = [NSUserDefaults.standardUserDefaults boolForKey:JoystickArrowsKey];
    _joystick.hidden = arrows;
    for (NSUInteger index = 0; index < 4; index++) {
        _dosButtons[index].hidden = !arrows;
    }
    const CGFloat opacity[] = {0.45, 0.72, 1};
    const CGFloat deadZone[] = {0.38, 0.26, 0.15};
    _joystick.alpha = opacity[[self controlPreference:JoystickOpacityKey]];
    _joystick.deadZone = deadZone[[self controlPreference:JoystickSensitivityKey]];
    UIMenu *menu = [UIMenu menuWithTitle:@"Ovládání" children:@[
        [self controlOptions:@"Pohyb" key:JoystickArrowsKey titles:@[@"Joystick", @"Šipky"]],
        [self controlOptions:@"Velikost joysticku" key:JoystickSizeKey titles:@[@"Malá", @"Střední", @"Velká"]],
        [self controlOptions:@"Neprůhlednost joysticku" key:JoystickOpacityKey titles:@[@"45 %", @"72 %", @"100 %"]],
        [self controlOptions:@"Citlivost joysticku" key:JoystickSensitivityKey titles:@[@"Nízká", @"Střední", @"Vysoká"]]
    ]];
    _homeSettingsButton.menu = menu;
    _settingsButton.menu = menu;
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
        (imported ? @"Hra je připravena ke spuštění." : @"Vyberte složku s původními DOS soubory a DYNA.EXE.");
    _playButton.hidden = !imported;
    _playButton.enabled = !_importing;
    UIButtonConfiguration *configuration = _importButton.configuration;
    configuration.title = imported ? @"Nahradit složku hry" : @"Importovat složku hry";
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
        [alert addAction:[UIAlertAction actionWithTitle:@"Vybrat složku" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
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
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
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
                if (![manager copyItemAtURL:folder toURL:staging error:&copyError]) {
                    failure = copyError.localizedDescription;
                } else if (![self containsGameExecutable:staging]) {
                    failure = @"Ve vybrané složce chybí DYNA.EXE. Otevřete složku, která soubor přímo obsahuje.";
                } else {
                    BOOL installed;
                    if ([manager fileExistsAtPath:destination.path]) {
                        installed = [manager replaceItemAtURL:destination withItemAtURL:staging
                            backupItemName:nil options:0 resultingItemURL:nil error:&copyError];
                    } else {
                        installed = [manager moveItemAtURL:staging toURL:destination error:&copyError];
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
    _paused = NO;
    _waitingForGameFrame = NO;
    _loading.hidden = YES;
    _home.hidden = NO;
    _controls.hidden = YES;
    self.screenView.hidden = YES;
    [self refreshHome];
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
    if (!_running || _waitingForGameFrame || _paused || _editingPassword ||
        !_applicationActive || [_heldKeys containsObject:code]) {
        return NO;
    }
    [_heldKeys addObject:code];
    [DOSPadEmulator.sharedInstance sendKey:scancode pressed:YES];
    return YES;
}

- (void)releaseKey:(SDL_scancode)scancode
{
    NSNumber *code = @(scancode);
    if ([_heldKeys containsObject:code]) {
        [DOSPadEmulator.sharedInstance sendKey:scancode pressed:NO];
        [_heldKeys removeObject:code];
    }
}

- (void)keyDown:(UIButton *)button
{
    SDL_scancode scancode = (SDL_scancode)button.tag;
    if ([self pressKey:scancode] && scancode == SDL_SCANCODE_SPACE) {
        [_bombFeedback impactOccurred];
        [_bombFeedback prepare];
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
            [self releaseKey:(SDL_scancode)_dosButtons[index].tag];
        }
    } else if ([self pressKey:direction]) {
        _joystickKey = direction;
    }
}

- (void)releaseKeys
{
    [_joystick reset];
    for (NSNumber *code in _heldKeys) {
        [DOSPadEmulator.sharedInstance sendKey:code.intValue pressed:NO];
    }
    [_heldKeys removeAllObjects];
}

- (void)setApplicationActive:(BOOL)active
{
    _applicationActive = active;
    [self updatePause];
}

- (void)togglePause
{
    _paused = !_paused;
    [self updatePause];
}

- (void)updatePause
{
    BOOL suspended = _paused || _editingPassword || !_applicationActive;
    if (suspended) {
        [self releaseKeys];
        dospad_pause();
    } else {
        dospad_resume();
    }
    _joystick.userInteractionEnabled = !suspended;
    for (UIButton *button in _dosButtons) {
        button.enabled = !suspended;
    }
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

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    const CGFloat panelWidth = 136;
    const CGFloat keySize = 44;
    const CGFloat gap = 2;
    CGFloat height = CGRectGetHeight(safe);
    CGFloat width = CGRectGetWidth(safe);
    _controls.frame = safe;
    _directions.frame = CGRectMake(0, 0, panelWidth, height);
    _actions.frame = CGRectMake(width - panelWidth, 0, panelWidth, height);

    CGFloat directionTop = height - 2 * keySize - gap;
    _dosButtons[0].frame = CGRectMake(keySize + gap, directionTop, keySize, keySize);
    for (NSInteger index = 1; index <= 3; index++) {
        _dosButtons[index].frame = CGRectMake((index - 1) * (keySize + gap), directionTop + keySize + gap, keySize, keySize);
    }
    const CGFloat joystickSizes[] = {88, 112, 136};
    CGFloat stickSize = joystickSizes[[self controlPreference:JoystickSizeKey]];
    _joystick.frame = CGRectMake(0, height - stickSize - 8, stickSize, stickSize);
    _pauseButton.frame = CGRectMake(0, 0, 106, keySize);
    _passwordButton.frame = CGRectMake(0, keySize + gap, 74, keySize);
    _dosButtons[4].frame = CGRectMake(panelWidth - 68, height - 68, 68, 68);
    _dosButtons[5].frame = CGRectMake(panelWidth - 60, height - 68 - 60 - 8, 60, 60);
    _dosButtons[6].frame = CGRectMake(panelWidth - 92, 0, keySize, keySize);
    _dosButtons[7].frame = CGRectMake(panelWidth - keySize, 0, keySize, keySize);
    _settingsButton.frame = CGRectMake(panelWidth - keySize, keySize + gap, keySize, keySize);

    [self layoutScreen];
}

- (void)layoutScreen
{
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGRect viewport = safe;
    CGSize pixels = self.screenView.bounds.size;
    if (CGRectIsEmpty(viewport) || pixels.width <= 0 || pixels.height <= 0) {
        return;
    }

    CGFloat width = MIN(CGRectGetWidth(viewport), CGRectGetHeight(viewport) * 4.0 / 3.0);
    CGFloat height = width * 3.0 / 4.0;
    self.screenView.center = CGPointMake(CGRectGetMidX(viewport), CGRectGetMidY(viewport));
    self.screenView.transform = CGAffineTransformMakeScale(width / pixels.width, height / pixels.height);
    self.screenView.layer.magnificationFilter = kCAFilterNearest;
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
