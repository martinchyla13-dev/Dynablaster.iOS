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
    _home = [[UIStackView alloc] initWithArrangedSubviews:@[title, _status, _importButton, _playButton]];
    _home.axis = UILayoutConstraintAxisVertical;
    _home.spacing = 12;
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

    _pauseButton = [self buttonWithTitle:@"Pauza" action:@selector(togglePause)];
    [_directions addSubview:_pauseButton];
    _passwordButton = [self buttonWithTitle:@"Heslo" action:@selector(showPassword)];
    [_directions addSubview:_passwordButton];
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
    _controls.hidden = NO;
    self.screenView.hidden = NO;
    [self updatePause];
}

- (void)emulatorDidStop
{
    [self releaseKeys];
    _running = NO;
    _paused = NO;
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

- (void)keyDown:(UIButton *)button
{
    NSNumber *code = @(button.tag);
    if (_running && !_paused && _applicationActive && ![_heldKeys containsObject:code]) {
        [_heldKeys addObject:code];
        [DOSPadEmulator.sharedInstance sendKey:code.intValue pressed:YES];
    }
}

- (void)keyUp:(UIButton *)button
{
    NSNumber *code = @(button.tag);
    if ([_heldKeys containsObject:code]) {
        [DOSPadEmulator.sharedInstance sendKey:code.intValue pressed:NO];
        [_heldKeys removeObject:code];
    }
}

- (void)releaseKeys
{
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
    const CGFloat panelWidth = 140;
    const CGFloat keySize = 44;
    const CGFloat gap = 4;
    CGFloat height = CGRectGetHeight(safe);
    CGFloat width = CGRectGetWidth(safe);
    _controls.frame = safe;
    _directions.frame = CGRectMake(0, 0, panelWidth, height);
    _actions.frame = CGRectMake(width - panelWidth, 0, panelWidth, height);

    CGFloat directionTop = height - 2 * keySize - gap - 8;
    _dosButtons[0].frame = CGRectMake(keySize + gap, directionTop, keySize, keySize);
    for (NSInteger index = 1; index <= 3; index++) {
        _dosButtons[index].frame = CGRectMake((index - 1) * (keySize + gap), directionTop + keySize + gap, keySize, keySize);
    }
    _pauseButton.frame = CGRectMake(0, 8, panelWidth, keySize);
    _passwordButton.frame = CGRectMake(0, 8 + keySize + gap, panelWidth, keySize);
    _dosButtons[4].frame = CGRectMake(8, height - 72, panelWidth - 8, 64);
    _dosButtons[5].frame = CGRectMake(8, height - 72 - keySize - gap, panelWidth - 8, keySize);
    _dosButtons[6].frame = CGRectMake(8, 8, 62, keySize);
    _dosButtons[7].frame = CGRectMake(78, 8, 62, keySize);

    [self layoutScreen];
}

- (void)layoutScreen
{
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGRect viewport = CGRectInset(safe, 144, 0);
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
