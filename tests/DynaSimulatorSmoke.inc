// Compiled only into the dedicated simulator smoke binary.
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
        [emulator sendKey:SDL_SCANCODE_LALT pressed:YES];
        [emulator sendKey:SDL_SCANCODE_LALT pressed:NO];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [emulator sendKey:SDL_SCANCODE_RIGHT pressed:NO];
        [emulator sendKey:SDL_SCANCODE_ESCAPE];
    });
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
        [@"PASS six native simulator sessions, VGA/input probe and 2/0 timers" writeToURL:self.resultURL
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
