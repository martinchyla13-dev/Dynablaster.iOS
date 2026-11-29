// SPDX-License-Identifier: GPL-2.0-or-later
#import "DynaBombAppearance.h"
#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "../../dosbox/src/ios/dyna_bombs.h"

static const int PhotoSize = 256;
static NSMutableDictionary *Appearance;
static UIImage *Photo;
static NSString * const InvalidatedCalibrationKey = @"DynaBlaster.InvalidatedCalibration";

static NSURL *AppearanceURL(void)
{
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                         inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"DynaBombAppearance-v1.plist"];
}

static NSData *PhotoPixels(UIImage *image)
{
    if (!image.CGImage) return nil;
    NSMutableData *pixels = [NSMutableData dataWithLength:PhotoSize * PhotoSize * 4];
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, PhotoSize, PhotoSize, 8, PhotoSize * 4,
        color, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(color);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, PhotoSize, PhotoSize), image.CGImage);
    CGContextRelease(context);
    return pixels;
}

static DynaBombSample Descriptor(NSDictionary *sample)
{
    DynaBombSample item = {
        [sample[@"w"] intValue], [sample[@"h"] intValue], [sample[@"fw"] intValue],
        [sample[@"fh"] intValue], [sample[@"x"] intValue], [sample[@"y"] intValue], NULL, NULL
    };
    NSData *bomb = sample[@"bomb"], *empty = sample[@"empty"];
    if (item.w >= 8 && item.w <= 80 && item.h >= 8 && item.h <= 80 &&
        [bomb isKindOfClass:NSData.class] && [empty isKindOfClass:NSData.class] &&
        bomb.length == (NSUInteger)item.w * item.h * 4 && empty.length == bomb.length) {
        item.bomb = bomb.bytes;
        item.empty = empty.bytes;
    }
    return item;
}

static void PublishAppearance(void)
{
    DynaBombSample desc[8];
    NSUInteger count = 0;
    NSArray *samples = Appearance[@"samples"];
    for (id row in samples) {
        if (count == 8) break;
        if ([row isKindOfClass:NSDictionary.class]) desc[count++] = Descriptor(row);
    }
    NSData *pixels = [Appearance[@"game"] boolValue] && count ? PhotoPixels(Photo) : nil;
    dyna_bomb_configure(pixels.bytes, PhotoSize, desc, pixels ? count : 0);
}

void DynaLoadBombAppearance(void)
{
    if (!Appearance) {
        Appearance = [NSMutableDictionary dictionaryWithContentsOfURL:AppearanceURL()] ?:
            [@{@"button": @NO, @"game": @NO, @"samples": @[]} mutableCopy];
        if (![Appearance[@"samples"] isKindOfClass:NSArray.class] ||
            [NSUserDefaults.standardUserDefaults boolForKey:InvalidatedCalibrationKey])
            Appearance[@"samples"] = @[];
        NSData *data = Appearance[@"photo"];
        if ([data isKindOfClass:NSData.class]) Photo = [UIImage imageWithData:data];
        PublishAppearance();
    }
}

UIImage *DynaBombButtonPhoto(void)
{
    return [Appearance[@"button"] boolValue] ? Photo : nil;
}

static BOOL SaveAppearance(NSDictionary *next)
{
    NSError *error = nil;
    NSURL *url = AppearanceURL();
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:next
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (!data || ![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:&error] ||
        ![data writeToURL:url options:NSDataWritingAtomic error:&error]) return NO;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:InvalidatedCalibrationKey];
    Appearance = [next mutableCopy];
    Photo = Appearance[@"photo"] ? [UIImage imageWithData:Appearance[@"photo"]] : nil;
    PublishAppearance();
    return YES;
}

void DynaResetBombCalibration(void)
{
    DynaLoadBombAppearance();
    if (![Appearance[@"samples"] count]) return;
    NSMutableDictionary *next = Appearance.mutableCopy;
    next[@"samples"] = @[];
    if (!SaveAppearance(next)) {
        // Preserve the photo even if the appearance file cannot be rewritten.
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:InvalidatedCalibrationKey];
        Appearance = next;
        PublishAppearance();
    }
}

static UIImage *PixelImage(NSData *data, int width, int height)
{
    if (width < 1 || height < 1 || data.length != (NSUInteger)width*height*4) return nil;
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGImageRef image = CGImageCreate(width, height, 8, 32, width*4, color,
        kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, provider, nil, false, kCGRenderingIntentDefault);
    UIImage *result = image ? [UIImage imageWithCGImage:image] : nil;
    if (image) CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(color);
    return result;
}

static NSData *TileData(NSData *pixels, int stride, DynaBombRect tile)
{
    if (tile.w < 1 || tile.h < 1) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:tile.w*tile.h*4];
    const uint32_t *source = pixels.bytes;
    uint32_t *destination = data.mutableBytes;
    for (int y = 0; y < tile.h; ++y)
        memcpy(destination + y*tile.w, source + (tile.y+y)*stride+tile.x, tile.w*4);
    return data;
}

static UIButton *Action(NSString *title, id target, SEL action)
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static void Message(UIViewController *source, NSString *text)
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [source presentViewController:alert animated:YES completion:nil];
}

static UIImage *ReadPhoto(NSData *data)
{
    if (!data.length || data.length > 48 * 1024 * 1024) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @2048
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    UIImage *photo = image ? [UIImage imageWithCGImage:image] : nil;
    if (image) CGImageRelease(image);
    CFRelease(source);
    return photo;
}

@interface DynaPhotoCrop : UIViewController <UIScrollViewDelegate>
@property(nonatomic, strong) UIImage *source;
@property(nonatomic, copy) void (^completed)(UIImage *);
@end

@implementation DynaPhotoCrop {
    UIScrollView *_scroll;
    UIImageView *_image;
    UIView *_mask;
    CGFloat _side;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Kruhový ořez";
    self.view.backgroundColor = UIColor.blackColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Uložit"
        style:UIBarButtonItemStyleDone target:self action:@selector(saveCrop)];
    _scroll = [[UIScrollView alloc] init];
    _scroll.minimumZoomScale = 1;
    _scroll.maximumZoomScale = 6;
    _scroll.bounces = NO;
    _scroll.bouncesZoom = NO;
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.delegate = self;
    [self.view addSubview:_scroll];
    _image = [[UIImageView alloc] initWithImage:self.source];
    [_scroll addSubview:_image];
    _mask = [[UIView alloc] init];
    _mask.userInteractionEnabled = NO;
    [self.view addSubview:_mask];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scroll { return _image; }

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGRect area = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat side = floor(MIN(area.size.width, area.size.height) - 12);
    if (side < 1) return;
    _scroll.frame = CGRectMake(CGRectGetMidX(area) - side/2, CGRectGetMidY(area) - side/2, side, side);
    _mask.frame = _scroll.frame;
    if (side == _side) return;
    _side = side;
    [_scroll setZoomScale:1 animated:NO];
    CGFloat scale = MAX(side / self.source.size.width, side / self.source.size.height);
    CGSize size = CGSizeMake(self.source.size.width * scale, self.source.size.height * scale);
    _image.frame = (CGRect){CGPointZero, size};
    _scroll.contentSize = size;
    _scroll.contentOffset = CGPointMake((size.width-side)/2, (size.height-side)/2);
    CAShapeLayer *shade = [CAShapeLayer layer];
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:_mask.bounds];
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:_mask.bounds]];
    shade.path = path.CGPath;
    shade.fillRule = kCAFillRuleEvenOdd;
    shade.fillColor = [UIColor.blackColor colorWithAlphaComponent:0.72].CGColor;
    _mask.layer.sublayers = @[shade];
}

static UIImage *CircularCrop(UIImage *source, CGRect area, CGSize drawingSize)
{
    CGFloat scale = PhotoSize / area.size.width;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = NO;
    CGRect circle = CGRectMake(0, 0, PhotoSize, PhotoSize);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:circle.size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIBezierPath bezierPathWithOvalInRect:circle] addClip];
        [source drawInRect:CGRectMake(-area.origin.x*scale, -area.origin.y*scale,
            drawingSize.width*scale, drawingSize.height*scale)];
    }];
}

- (void)saveCrop
{
    if (_side <= 0) return;
    CGRect area = [_image convertRect:_scroll.bounds fromView:_scroll];
    self.completed(CircularCrop(self.source, area, _image.bounds.size));
}

@end

@interface DynaBombCalibration : UIViewController <UIScrollViewDelegate>
@property(nonatomic, strong) NSData *pixels;
@property(nonatomic) int width, height;
@property(nonatomic, strong) NSDictionary *existing;
@property(nonatomic, copy) BOOL (^completed)(NSDictionary *);
@end

@implementation DynaBombCalibration {
    UIScrollView *_scroll;
    UIImageView *_map;
    UIView *_bombMark;
    UIView *_emptyMark;
    UIStackView *_footer;
    UILabel *_instruction;
    UIButton *_tune;
    NSArray<UIImageView *> *_previews;
    int _tw, _th, _px, _py;
    CGPoint _bombTap, _emptyTap;
    BOOL _started, _hasBomb, _hasEmpty, _manualPhase;
    DynaBombRect _bomb, _empty;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Kalibrace bomb";
    self.view.backgroundColor = UIColor.blackColor;
    _tw = [self.existing[@"w"] intValue] ?: dyna_bomb_estimate(self.pixels.bytes, self.width, self.height, 1);
    _th = [self.existing[@"h"] intValue] ?: dyna_bomb_estimate(self.pixels.bytes, self.width, self.height, 0);
    if (!_tw) _tw = self.width >= 560 ? 32 : 16;
    if (!_th) _th = self.height >= 350 ? 32 : 16;
    if (self.existing) {
        _px = [self.existing[@"x"] intValue];
        _py = [self.existing[@"y"] intValue];
        _manualPhase = YES;
    }
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Uložit"
        style:UIBarButtonItemStyleDone target:self action:@selector(saveCalibration)];
    self.navigationItem.rightBarButtonItem.enabled = NO;
    _scroll = [[UIScrollView alloc] init];
    _scroll.delegate = self;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:_scroll];
    _map = [[UIImageView alloc] initWithImage:PixelImage(self.pixels, self.width, self.height)];
    _map.frame = CGRectMake(0, 0, self.width, self.height);
    _map.layer.magnificationFilter = kCAFilterNearest;
    _map.userInteractionEnabled = YES;
    [_map addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(selectTile:)]];
    [_scroll addSubview:_map];
    _bombMark = [self marker:UIColor.systemYellowColor];
    _emptyMark = [self marker:UIColor.systemCyanColor];

    _instruction = [[UILabel alloc] init];
    _instruction.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _instruction.numberOfLines = 2;
    _tune = Action(@"Mřížka", self, @selector(tuneGrid));
    NSMutableArray *previews = [NSMutableArray array];
    NSMutableArray *items = [NSMutableArray arrayWithObjects:_instruction, _tune, nil];
    for (NSString *label in @[@"Bomba", @"Podklad", @"Výsledek"]) {
        UIImageView *preview = [[UIImageView alloc] init];
        preview.layer.magnificationFilter = kCAFilterNearest;
        preview.contentMode = UIViewContentModeScaleAspectFit;
        preview.isAccessibilityElement = YES;
        preview.accessibilityLabel = label;
        [preview.widthAnchor constraintEqualToConstant:52].active = YES;
        [previews addObject:preview];
        [items addObject:preview];
    }
    _previews = previews;
    _footer = [[UIStackView alloc] initWithArrangedSubviews:items];
    _footer.spacing = 8;
    _footer.alignment = UIStackViewAlignmentFill;
    [self.view addSubview:_footer];
    [self updateSelection];
}

- (UIView *)marker:(UIColor *)color
{
    UIView *mark = [[UIView alloc] init];
    mark.userInteractionEnabled = NO;
    mark.layer.borderColor = color.CGColor;
    mark.hidden = YES;
    [_map addSubview:mark];
    return mark;
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scroll { return _map; }

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    _footer.frame = CGRectMake(safe.origin.x + 6, CGRectGetMaxY(safe) - 50, MAX(0, safe.size.width - 12), 50);
    CGRect frame = CGRectMake(safe.origin.x, safe.origin.y, safe.size.width, MAX(0, safe.size.height - 50));
    BOOL changed = !CGSizeEqualToSize(frame.size, _scroll.frame.size);
    _scroll.frame = frame;
    if (!_started || changed) {
        CGFloat minimum = MIN(frame.size.width/self.width, frame.size.height/self.height);
        if (minimum <= 0) return;
        _started = YES;
        _scroll.maximumZoomScale = MAX(8, minimum * 8);
        _scroll.minimumZoomScale = minimum;
        _scroll.contentSize = CGSizeMake(self.width, self.height);
        [_scroll setZoomScale:minimum animated:NO];
        [self scrollViewDidZoom:_scroll];
    }
}

- (void)scrollViewDidZoom:(UIScrollView *)scroll
{
    CGFloat dx = MAX(0, (scroll.bounds.size.width - _map.frame.size.width)/2);
    CGFloat dy = MAX(0, (scroll.bounds.size.height - _map.frame.size.height)/2);
    scroll.contentInset = UIEdgeInsetsMake(dy, dx, dy, dx);
    _bombMark.layer.borderWidth = _emptyMark.layer.borderWidth = 2.5 / MAX(scroll.zoomScale, .1);
}

- (void)selectTile:(UITapGestureRecognizer *)tap
{
    CGPoint point = [tap locationInView:_map];
    if (!_hasBomb || _hasEmpty) {
        _bombTap = point;
        _hasBomb = YES;
        _hasEmpty = NO;
        if (!_manualPhase) {
            _px = (int)point.x - _tw/2;
            _py = (int)point.y - _th/2;
        }
    } else {
        _emptyTap = point;
        _hasEmpty = YES;
    }
    [self updateSelection];
}

- (void)tuneGrid
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Velikost a posun mřížky"
        message:@"Rozměry políčka 8–80 px. Posun určuje začátek mřížky od levého horního rohu mapy."
        preferredStyle:UIAlertControllerStyleAlert];
    NSArray *values = @[@(_tw), @(_th), @(_px), @(_py)];
    NSArray *labels = @[@"Šířka", @"Výška", @"Posun X", @"Posun Y"];
    for (NSUInteger i = 0; i < values.count; ++i) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = labels[i];
            field.accessibilityLabel = labels[i];
            field.text = [values[i] stringValue];
            field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        }];
    }
    __weak UIAlertController *form = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Zrušit" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Použít" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSArray<UITextField *> *fields = form.textFields;
        self->_tw = MAX(8, MIN(80, fields[0].text.intValue));
        self->_th = MAX(8, MIN(80, fields[1].text.intValue));
        self->_px = fields[2].text.intValue % self->_tw;
        self->_py = fields[3].text.intValue % self->_th;
        self->_manualPhase = YES;
        [self updateSelection];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSDictionary *)selection
{
    if (!_bomb.w || !_empty.w || (_bomb.x == _empty.x && _bomb.y == _empty.y)) return nil;
    NSData *bomb = TileData(self.pixels, self.width, _bomb), *empty = TileData(self.pixels, self.width, _empty);
    NSDictionary *sample = @{@"w": @(_tw), @"h": @(_th), @"fw": @(self.width), @"fh": @(self.height),
        @"x": @(_bomb.x % _tw), @"y": @(_bomb.y % _th), @"bomb": bomb, @"empty": empty};
    DynaBombRect silhouette;
    return dyna_bomb_validate(Descriptor(sample), &silhouette) ? sample : nil;
}

- (void)updateSelection
{
    _bomb = (DynaBombRect){0}; _empty = (DynaBombRect){0};
    if (_hasBomb)
        dyna_bomb_snap(_bombTap.x, _bombTap.y, self.width, self.height, _tw, _th, _px, _py, &_bomb);
    if (_hasEmpty) {
        dyna_bomb_snap(_emptyTap.x, _emptyTap.y, self.width, self.height, _tw, _th, _px, _py, &_empty);
        if (!_manualPhase) dyna_bomb_fit(self.pixels.bytes, self.width, self.height, _tw, _th,
            _bombTap.x, _bombTap.y, _emptyTap.x, _emptyTap.y, &_bomb, &_empty);
    }
    _bombMark.hidden = !_bomb.w;
    _emptyMark.hidden = !_empty.w;
    _bombMark.frame = CGRectMake(_bomb.x, _bomb.y, _bomb.w, _bomb.h);
    _emptyMark.frame = CGRectMake(_empty.x, _empty.y, _empty.w, _empty.h);
    _previews[0].image = PixelImage(TileData(self.pixels, self.width, _bomb), _tw, _th);
    _previews[1].image = PixelImage(TileData(self.pixels, self.width, _empty), _tw, _th);
    NSDictionary *sample = [self selection];
    self.navigationItem.rightBarButtonItem.enabled = sample != nil;
    _previews[2].image = nil;
    if (sample) {
        DynaBombRect box;
        dyna_bomb_validate(Descriptor(sample), &box);
        UIImage *background = _previews[1].image;
        UIGraphicsImageRenderer *render = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(_tw*4, _th*4)];
        _previews[2].image = [render imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationNone);
            [background drawInRect:CGRectMake(0, 0, self->_tw*4, self->_th*4)];
            [Photo drawInRect:CGRectMake(box.x*4, box.y*4, box.w*4, box.h*4)];
        }];
    }
    _instruction.text = !_hasBomb ? @"Klepněte na položenou bombu." : !_hasEmpty ?
        @"Klepněte na prázdné políčko se stejným podkladem." : sample ?
        @"Zkontrolujte bombu, podklad a výsledek." : @"Podklad nesouhlasí. Zkuste jiná políčka nebo dolaďte mřížku.";
    [_tune setTitle:[NSString stringWithFormat:@"%d×%d", _tw, _th] forState:UIControlStateNormal];
}

- (void)saveCalibration
{
    NSDictionary *selection = [self selection];
    if (selection && self.completed(selection)) [self.navigationController popViewControllerAnimated:YES];
    else Message(self, @"Vzorek se nepodařilo uložit.");
}
@end

@interface DynaBombAppearanceController () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@end

@implementation DynaBombAppearanceController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Vlastní vzhled bomby";
    DynaLoadBombAppearance();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return section == 0 ? 4 : 2 + [Appearance[@"samples"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return section == 0 ? @"Fotografie" : @"Kalibrace herního obrazu";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    if (index.section == 0) {
        cell.textLabel.text = @[@"Vybrat fotografii", @"Použít jako tlačítko", @"Použít ve hře", @"Obnovit původní vzhled"][index.row];
        if (index.row == 0) {
            cell.imageView.image = Photo;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (index.row == 1 || index.row == 2) {
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.tag = index.row;
            toggle.on = [Appearance[index.row == 1 ? @"button" : @"game"] boolValue];
            toggle.enabled = Photo != nil;
            [toggle addTarget:self action:@selector(toggleAppearance:) forControlEvents:UIControlEventValueChanged];
            toggle.accessibilityLabel = cell.textLabel.text;
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
    } else {
        NSArray *samples = Appearance[@"samples"];
        if (index.row == 0) {
            cell.textLabel.text = @"Naučit stav bomby";
            cell.detailTextLabel.text = @"Položte bombu, ustupte a během hry otevřete nastavení.";
        } else if (index.row == 1) {
            cell.textLabel.text = @"Resetovat kalibraci";
        } else {
            cell.textLabel.text = [NSString stringWithFormat:@"Vzorek %ld", (long)index.row-1];
            NSDictionary *entry = samples[index.row-2];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ × %@ px · klepnutím upravit", entry[@"w"], entry[@"h"]];
            cell.imageView.image = PixelImage(entry[@"bomb"], [entry[@"w"] intValue], [entry[@"h"] intValue]);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    return cell;
}

- (BOOL)commit:(NSDictionary *)next
{
    if (!SaveAppearance(next)) return NO;
    [self.tableView reloadData];
    if (self.appearanceChanged) self.appearanceChanged();
    return YES;
}

- (void)toggleAppearance:(UISwitch *)sender
{
    NSMutableDictionary *next = Appearance.mutableCopy;
    next[sender.tag == 1 ? @"button" : @"game"] = @(sender.on);
    if (![self commit:next]) {
        [sender setOn:!sender.on animated:YES];
        Message(self, @"Změnu se nepodařilo uložit.");
    }
}

- (void)confirmReset:(BOOL)photo
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:photo ? @"Obnovit původní vzhled?" : @"Smazat všechny vzorky?"
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Zrušit" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Potvrdit" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSMutableDictionary *next = Appearance.mutableCopy;
        if (photo) {
            [next removeObjectForKey:@"photo"];
            next[@"button"] = next[@"game"] = @NO;
        } else next[@"samples"] = @[];
        if (![self commit:next]) Message(self, @"Změnu se nepodařilo uložit.");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path
{
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        if (path.row == 0) [self pickPhoto];
        if (path.row == 3) [self confirmReset:YES];
    } else {
        if (path.row == 1) [self confirmReset:NO];
        else [self calibrate:path.row == 0 ? NSNotFound : path.row - 2];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)index
{ return index.section == 1 && index.row >= 2; }

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)index
{
    if (style != UITableViewCellEditingStyleDelete || index.section != 1 || index.row < 2) return;
    NSMutableDictionary *next = Appearance.mutableCopy;
    NSMutableArray *samples = [next[@"samples"] mutableCopy];
    [samples removeObjectAtIndex:index.row - 2];
    next[@"samples"] = samples;
    if (![self commit:next]) Message(self, @"Vzorek se nepodařilo smazat.");
}

- (void)pickPhoto
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Vybrat fotografii" message:nil
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Fotky" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.filter = PHPickerFilter.imagesFilter;
        config.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Soubory (PNG nebo JPG)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypePNG, UTTypeJPEG] asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Zrušit" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results
{
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) return;
        [provider loadDataRepresentationForTypeIdentifier:UTTypeImage.identifier
            completionHandler:^(NSData *data, NSError *error) {
                UIImage *image = ReadPhoto(data);
                dispatch_async(dispatch_get_main_queue(), ^{ [self cropPhoto:image]; });
            }];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSURL *url = urls.firstObject;
    if (!url) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = ReadPhoto([NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil]);
        dispatch_async(dispatch_get_main_queue(), ^{ [self cropPhoto:image]; });
    });
}

- (void)cropPhoto:(UIImage *)photo
{
    if (!photo) { Message(self, @"Fotografii se nepodařilo otevřít."); return; }
    DynaPhotoCrop *crop = [[DynaPhotoCrop alloc] init];
    crop.source = photo;
    __weak DynaBombAppearanceController *weakSelf = self;
    crop.completed = ^(UIImage *image) {
        DynaBombAppearanceController *owner = weakSelf;
        NSData *png = UIImagePNGRepresentation(image);
        NSMutableDictionary *next = Appearance.mutableCopy;
        if (!next[@"photo"]) next[@"button"] = @YES;
        next[@"photo"] = png;
        if (png && [owner commit:next]) [owner.navigationController popViewControllerAnimated:YES];
        else Message(owner.navigationController.topViewController, @"Ořez se nepodařilo uložit.");
    };
    [self.navigationController pushViewController:crop animated:YES];
}

- (void)calibrate:(NSInteger)index
{
    if (!self.gameRunning) { Message(self, @"Kalibrace vyžaduje spuštěnou hru."); return; }
    NSArray *samples = Appearance[@"samples"];
    if (index == NSNotFound && samples.count >= 8) { Message(self, @"Lze uložit nejvýše osm stavů bomby."); return; }
    int w, h;
    size_t count = dyna_bomb_copy_frame(NULL, 0, &w, &h);
    if (!count) { Message(self, @"Snímek herní mapy není dostupný."); return; }
    NSMutableData *pixels = [NSMutableData dataWithLength:count*4];
    if (dyna_bomb_copy_frame(pixels.mutableBytes, count, &w, &h) != count) return;
    DynaBombCalibration *editor = [[DynaBombCalibration alloc] init];
    editor.pixels = pixels;
    editor.width = w;
    editor.height = h;
    if (index != NSNotFound) editor.existing = samples[index];
    else for (NSDictionary *sample in samples) {
        if ([sample[@"fw"] intValue] == w && [sample[@"fh"] intValue] == h) {
            editor.existing = sample;
            break;
        }
    }
    __weak DynaBombAppearanceController *weakSelf = self;
    editor.completed = ^BOOL(NSDictionary *sample) {
        NSMutableDictionary *next = Appearance.mutableCopy;
        NSMutableArray *list = [next[@"samples"] mutableCopy];
        if (index == NSNotFound) [list addObject:sample];
        else list[index] = sample;
        next[@"samples"] = list;
        return [weakSelf commit:next];
    };
    [self.navigationController pushViewController:editor animated:YES];
}
@end

#if TARGET_OS_SIMULATOR && defined(DYNA_IOS_SIMULATOR_SMOKE)
BOOL DynaBombPhotoSmoke(void)
{
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(96, 64)];
    UIImage *source = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.magentaColor setFill];
        [context fillRect:CGRectMake(0, 0, 96, 64)];
    }];
    UIImage *crop = CircularCrop(source, CGRectMake(16, 4, 56, 56), source.size);
    NSData *png = UIImagePNGRepresentation(crop);
    NSData *pixels = PhotoPixels(ReadPhoto(png));
    const uint32_t *rgba = pixels.bytes;
    if (!rgba || (rgba[0] >> 24) != 0 || (rgba[PhotoSize*(PhotoSize/2)+PhotoSize/2] >> 24) != 255)
        return NO;
    NSDictionary *saved = Appearance.copy;
    NSMutableData *empty = [NSMutableData dataWithLength:16 * 16 * 4];
    NSMutableData *bomb = empty.mutableCopy;
    for (int y = 4; y < 12; ++y)
        for (int x = 5; x < 11; ++x) ((uint32_t *)bomb.mutableBytes)[y*16+x] = 0xff8800ff;
    NSDictionary *sample = @{@"w":@16, @"h":@16, @"fw":@320, @"fh":@200,
                             @"x":@0, @"y":@0, @"bomb":bomb, @"empty":empty};
    if (!SaveAppearance(@{@"photo":png, @"button":@YES, @"game":@NO, @"samples":@[sample]})) return NO;
    Appearance = nil;
    Photo = nil;
    DynaLoadBombAppearance();
    BOOL restored = DynaBombButtonPhoto() && [Appearance[@"samples"] count] == 1 &&
                    [Appearance[@"samples"][0][@"bomb"] isEqual:bomb];
    return SaveAppearance(saved) && restored;
}
#endif
