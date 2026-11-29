#ifndef DYNA_CONTROL_PREFERENCES_H
#define DYNA_CONTROL_PREFERENCES_H

#import <Foundation/Foundation.h>
#import "DynaControlGeometry.h"

typedef NS_ENUM(NSInteger, DynaMovementMode) { DynaFloating, DynaFixed, DynaArrows };
static NSString * const MovementKey = @"DynaBlaster.Movement";
static NSString * const StretchKey = @"DynaBlaster.Stretch";
static NSString * const SizeKey = @"DynaBlaster.StickDiameter";
static NSString * const OpacityKey = @"DynaBlaster.StickOpacity";
static NSString * const SensitivityKey = @"DynaBlaster.StickGain";
static NSString * const DeadZoneKey = @"DynaBlaster.StickDeadZone";
static NSString * const TravelKey = @"DynaBlaster.StickTravel";
static NSString * const ZoneKey = @"DynaBlaster.FloatingZone";
static NSString * const BombSizeKey = @"DynaBlaster.BombSize";
static NSString * const DetonateSizeKey = @"DynaBlaster.DetonateSize";
static NSString * const BombOpacityKey = @"DynaBlaster.BombOpacity";
static NSString * const DetonateOpacityKey = @"DynaBlaster.DetonateOpacity";
static NSString * const ToolbarOpacityKey = @"DynaBlaster.ToolbarOpacity";
static NSString * const HapticsKey = @"DynaBlaster.Haptics";
static NSString * const HideTouchKey = @"DynaBlaster.HideTouchWithController";
static NSString * const VolumeKey = @"DynaBlaster.Volume";

static inline NSString *DynaPositionKey(NSInteger index)
{
    return [NSString stringWithFormat:@"DynaBlaster.ControlPosition.%ld", (long)index];
}

static inline void DynaStorePosition(NSUserDefaults *defaults, NSInteger index, DynaPoint position)
{
    [defaults setObject:@[@(position.x), @(position.y)] forKey:DynaPositionKey(index)];
}

static inline void DynaRegisterPreferences(NSUserDefaults *defaults, NSString *domain, BOOL hasGame)
{
    NSDictionary *old = [defaults persistentDomainForName:domain];
    if (!old[MovementKey]) {
        NSArray *legacy = @[@"DynaBlaster.UseArrows", @"DynaBlaster.JoystickSize",
                            @"DynaBlaster.JoystickOpacity", @"DynaBlaster.JoystickSensitivity"];
        BOOL updating = hasGame;
        for (NSString *key in legacy) updating |= old[key] != nil;
        if (updating) {
            [defaults setInteger:[old[legacy[0]] boolValue] ? DynaArrows : DynaFixed forKey:MovementKey];
            [defaults setBool:NO forKey:StretchKey];
            NSArray *keys = @[SizeKey, OpacityKey, SensitivityKey];
            NSArray *values = @[@[@88, @112, @136], @[@0.45, @0.72, @1], @[@0.68, @1, @1.73]];
            for (NSUInteger i = 0; i < keys.count; i++) {
                NSNumber *selected = old[legacy[i + 1]];
                if (selected) [defaults setObject:values[i][(NSUInteger)DynaClamp(selected.integerValue, 0, 2)]
                                           forKey:keys[i]];
            }
        } else {
            [defaults setInteger:DynaFloating forKey:MovementKey];
            [defaults setBool:YES forKey:StretchKey];
        }
    }
    [defaults registerDefaults:@{
        MovementKey: @(DynaFloating), StretchKey: @YES, SizeKey: @112, OpacityKey: @0.35,
        SensitivityKey: @1, DeadZoneKey: @12, TravelKey: @0.9, ZoneKey: @0.48,
        BombSizeKey: @68, DetonateSizeKey: @60, BombOpacityKey: @0.35, DetonateOpacityKey: @0.35,
        ToolbarOpacityKey: @0.35, HapticsKey: @0.35, HideTouchKey: @NO, VolumeKey: @1
    }];
}

#endif
