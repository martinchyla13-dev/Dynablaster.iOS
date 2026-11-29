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

#import "DPAppDelegate.h"
#import "DPEmulatorViewController.h"
#import <AVFoundation/AVFoundation.h>
#include "../../dosbox/src/ios/dyna_ios.h"

#if TARGET_OS_SIMULATOR && defined(DYNA_IOS_SIMULATOR_SMOKE)
#import "../../tests/DynaSimulatorSmoke.inc"
#endif

@implementation DPAppDelegate {
    dispatch_source_t _healthTimer;
    NSTimer *_uiHeartbeat;
    BOOL _audioInterrupted;
    BOOL _inForeground;
    BOOL _audioRouteActive;
}

@synthesize cycles, frameskip, maxPercent;

- (DPEmulatorViewController *)emulatorController
{
    return (DPEmulatorViewController *)self.window.rootViewController;
}

- (UIWindow *)window
{
    if (_window == nil) {
        _window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    }
    return _window;
}

- (SDL_uikitopenglview *)screen
{
    return self.emulatorController.screenView;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options
{
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback error:nil];
    [center addObserver:self selector:@selector(audioInterrupted:) name:AVAudioSessionInterruptionNotification object:audio];
    [center addObserver:self selector:@selector(audioRouteChanged:) name:AVAudioSessionRouteChangeNotification object:audio];
    [center addObserver:self selector:@selector(audioServicesReset:) name:AVAudioSessionMediaServicesWereResetNotification object:audio];
    [super applicationDidFinishLaunching:application];
    return YES;
}

- (void)applicationWillResignActive:(UIApplication *)application
{
    _inForeground = NO;
    [_uiHeartbeat invalidate];
    _uiHeartbeat = nil;
    if (_healthTimer) {
        dispatch_source_cancel(_healthTimer);
        _healthTimer = nil;
    }
    _audioRouteActive = NO;
    dyna_ios_audio_route(0);
    [self.emulatorController setApplicationActive:NO];
}

- (void)applicationDidBecomeActive:(UIApplication *)application
{
    _inForeground = YES;
    _audioInterrupted = NO;
    [self activateAudioRoute];
    [self.emulatorController setApplicationActive:YES];
#if TARGET_OS_SIMULATOR && defined(DYNA_IOS_SIMULATOR_SMOKE)
    if ([NSProcessInfo.processInfo.environment[@"DYNA_SMOKE"] isEqualToString:@"1"]) {
        [self.emulatorController loadViewIfNeeded];
        self.emulatorController.screenView.hidden = NO;
        DynaStartSimulatorSmoke();
    }
#endif
    dyna_ios_ui_heartbeat();
    if (!_uiHeartbeat) {
        __weak DPAppDelegate *weakSelf = self;
        _uiHeartbeat = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
            dyna_ios_ui_heartbeat();
            [weakSelf retryAudioRoute];
        }];
        [NSRunLoop.mainRunLoop addTimer:_uiHeartbeat forMode:NSRunLoopCommonModes];
    }
    if (!_healthTimer) {
        _healthTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                              dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        dispatch_source_set_timer(_healthTimer, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC),
                                  10 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(_healthTimer, ^{ dyna_ios_log_health(); });
        dispatch_resume(_healthTimer);
    }
}

- (void)retryAudioRoute
{
    if (!_audioRouteActive) [self activateAudioRoute];
}

- (void)activateAudioRoute
{
    if (!_inForeground || _audioInterrupted) return;
    NSError *error = nil;
    BOOL active = [AVAudioSession.sharedInstance setActive:YES error:&error];
    _audioRouteActive = active;
    dyna_ios_audio_route(active);
    if (!active) NSLog(@"DynaHealth AVAudioSession activation: %@", error.localizedDescription);
}

- (void)audioInterrupted:(NSNotification *)notification
{
    NSUInteger type = [notification.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_audioInterrupted = type == AVAudioSessionInterruptionTypeBegan;
        if (self->_audioInterrupted) {
            self->_audioRouteActive = NO;
            dyna_ios_audio_route(0);
        } else {
            [self activateAudioRoute];
        }
    });
}

- (void)audioRouteChanged:(NSNotification *)notification
{
    NSUInteger reason = [notification.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
    if (reason == AVAudioSessionRouteChangeReasonNewDeviceAvailable ||
        reason == AVAudioSessionRouteChangeReasonOldDeviceUnavailable ||
        reason == AVAudioSessionRouteChangeReasonNoSuitableRouteForCategory) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self activateAudioRoute]; });
    }
}

- (void)audioServicesReset:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_audioInterrupted = NO;
        [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
        [self activateAudioRoute];
    });
}

@end
