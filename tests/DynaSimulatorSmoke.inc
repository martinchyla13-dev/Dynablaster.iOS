// Compiled only into the dedicated simulator smoke binary.
#include "../dosbox/src/ios/dyna_bombs.h"
extern BOOL DynaBombPhotoSmoke(void);
@interface DynaSimulatorSmoke : NSObject <DOSPadEmulatorDelegate>
@end

@implementation DynaSimulatorSmoke {
    NSUInteger _session;
    BOOL _sawFrame;
    BOOL _failed;
}

- (NSURL *)resultURL
{
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
        inDomains:NSUserDomainMask].firstObject;
    return [documents URLByAppendingPathComponent:@"DynaSmoke.txt"];
}

- (void)fail:(NSString *)message
{
    if (_failed) return;
    _failed = YES;
    [[@"FAIL " stringByAppendingString:message] writeToURL:self.resultURL
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)run
{
    ++_session;
    _sawFrame = NO;
    if (_session == 1 && !DynaBombPhotoSmoke()) {
        [self fail:@"circular PNG or persisted calibration"];
        return;
    }
    NSURL *game = [[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"DynaBlaster"];
    [NSFileManager.defaultManager removeItemAtURL:[game URLByAppendingPathComponent:@"PROBE.DAT"] error:nil];
    DOSPadEmulator *emulator = DOSPadEmulator.sharedInstance;
    emulator.workingDirectory = game;
    emulator.delegate = self;
    [emulator start];
    NSUInteger session = _session;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self->_session == session && emulator.started) {
            [self fail:[NSString stringWithFormat:@"session %lu timed out", (unsigned long)session]];
        }
    });
}

- (void)emulatorWillStart:(DOSPadEmulator *)emulator {}

- (void)emulatorDidDrawGameFrame
{
    if (_sawFrame || _failed) return;
    _sawFrame = YES;
    unsigned timers = dyna_ios_timer_count();
    if (timers != 2) {
        [self fail:[NSString stringWithFormat:@"active timers=%u", timers]];
        return;
    }

    DOSPadEmulator *emulator = DOSPadEmulator.sharedInstance;
    [emulator sendKey:SDL_SCANCODE_RIGHT pressed:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        for (unsigned i = 0; i < 40; ++i) {
            [emulator sendKey:SDL_SCANCODE_SPACE pressed:YES];
            [emulator sendKey:SDL_SCANCODE_SPACE pressed:NO];
        }
        dyna_ios_action_key(SDL_SCANCODE_LCTRL, 200, 1, "probe");
        dyna_ios_action_key(SDL_SCANCODE_LCTRL, 200, 0, "probe");
    });
    if (_session == 1) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            dospad_pause();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self configureProbeAppearance];
                dospad_resume();
            });
        });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (self->_session == 1 && !dyna_bomb_present_count())
            [self fail:@"calibrated replacement was not presented by SDL"];
        dyna_bomb_configure(NULL, 0, NULL, 0);
        [emulator sendKey:SDL_SCANCODE_RIGHT pressed:NO];
        [emulator sendKey:SDL_SCANCODE_ESCAPE];
    });
}

- (void)configureProbeAppearance
{
    int w, h;
    size_t count = dyna_bomb_copy_frame(NULL, 0, &w, &h);
    if (!count || w % 320 || h % 200) {
        [self fail:[NSString stringWithFormat:@"unexpected VGA snapshot %dx%d", w, h]];
        return;
    }
    NSMutableData *data = [NSMutableData dataWithLength:count*4];
    if (dyna_bomb_copy_frame(data.mutableBytes, count, &w, &h) != count) {
        [self fail:@"VGA snapshot changed during capture"];
        return;
    }
    int sx = w/320, sy = h/200, tw = 16*sx, th = 16*sy, y = 180*sy;
    NSMutableData *bomb = [NSMutableData dataWithLength:tw*th*4];
    NSMutableData *empty = [NSMutableData dataWithLength:tw*th*4];
    const uint32_t *source = data.bytes;
    for (int row = 0; row < th; ++row) {
        memcpy((uint32_t *)bomb.mutableBytes+row*tw, source+(y+row)*w+64*sx, tw*4);
        memcpy((uint32_t *)empty.mutableBytes+row*tw, source+(y+row)*w+80*sx, tw*4);
    }
    DynaBombSample sample = {tw, th, w, h, 0, y%th, bomb.bytes, empty.bytes};
    DynaBombRect box;
    if (!dyna_bomb_validate(sample, &box)) {
        [self fail:@"synthetic VGA tiles did not validate"];
        return;
    }
    uint32_t photo = 0xffae1795;
    dyna_bomb_configure(&photo, 1, &sample, 1);
}

- (void)emulatorDidStop
{
    if (_failed) return;
    DOSPadEmulator *emulator = DOSPadEmulator.sharedInstance;
    NSData *result = [NSData dataWithContentsOfURL:[emulator.workingDirectory URLByAppendingPathComponent:@"PROBE.DAT"]];
    const uint8_t *counts = result.bytes;
    unsigned timers = dyna_ios_timer_count();
    if (!_sawFrame || result.length != 3 || !counts[0] || !counts[1] || !counts[2] || timers != 0) {
        [self fail:[NSString stringWithFormat:@"session %lu frames=%d timers=%u guest bytes=%@",
            (unsigned long)_session, _sawFrame, timers, result]];
        return;
    }
    if (_session == 6) {
        [@"PASS six native simulator sessions, Ctrl/Space, 2/0 timers, circular PNG persistence and SDL VGA replacement" writeToURL:self.resultURL
            atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self run]; });
}

- (void)emulator:(DOSPadEmulator *)emulator saveScreenshot:(NSString *)path {}
- (void)emulator:(DOSPadEmulator *)emulator open:(NSString *)path {}
@end

static void DynaStartSimulatorSmoke(void)
{
    static DynaSimulatorSmoke *smoke;
    if (!smoke) {
        smoke = [[DynaSimulatorSmoke alloc] init];
        dispatch_async(dispatch_get_main_queue(), ^{ [smoke run]; });
    }
}
