#import "../dospad/Main/DynaControlPreferences.h"
#include <assert.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        NSString *newDomain = NSUUID.UUID.UUIDString;
        NSUserDefaults *fresh = [[NSUserDefaults alloc] initWithSuiteName:newDomain];
        DynaRegisterPreferences(fresh, newDomain, NO);
        assert([fresh integerForKey:MovementKey] == DynaFloating);
        assert([fresh boolForKey:StretchKey]);
        assert([fresh doubleForKey:OpacityKey] == 0.35);
        [fresh setDouble:0 forKey:OpacityKey];
        [fresh setDouble:0.62 forKey:BombOpacityKey];
        [fresh setDouble:48 forKey:BombSizeKey];
        DynaStorePosition(fresh, 4, (DynaPoint){0.7, 0.4});

        NSUserDefaults *relaunched = [[NSUserDefaults alloc] initWithSuiteName:newDomain];
        DynaRegisterPreferences(relaunched, newDomain, YES);
        assert([relaunched integerForKey:MovementKey] == DynaFloating);
        assert([relaunched boolForKey:StretchKey]);
        assert([relaunched doubleForKey:OpacityKey] == 0);
        assert(fabs([relaunched doubleForKey:BombOpacityKey] - 0.62) < 0.00001);
        assert([relaunched doubleForKey:BombSizeKey] == 48);
        NSArray *location = [relaunched arrayForKey:DynaPositionKey(4)];
        assert(location.count == 2 && [location[0] doubleValue] == 0.7 && [location[1] doubleValue] == 0.4);
        [relaunched removePersistentDomainForName:newDomain];

        NSString *oldDomain = NSUUID.UUID.UUIDString;
        NSUserDefaults *upgrade = [[NSUserDefaults alloc] initWithSuiteName:oldDomain];
        [upgrade setBool:YES forKey:@"DynaBlaster.UseArrows"];
        [upgrade setInteger:2 forKey:@"DynaBlaster.JoystickSize"];
        [upgrade setInteger:0 forKey:@"DynaBlaster.JoystickOpacity"];
        [upgrade setInteger:2 forKey:@"DynaBlaster.JoystickSensitivity"];
        DynaRegisterPreferences(upgrade, oldDomain, YES);
        assert([upgrade integerForKey:MovementKey] == DynaArrows);
        assert(![upgrade boolForKey:StretchKey]);
        assert([upgrade doubleForKey:SizeKey] == 136);
        assert([upgrade doubleForKey:OpacityKey] == 0.45);
        assert([upgrade doubleForKey:SensitivityKey] == 1.73);
        [upgrade removePersistentDomainForName:oldDomain];
        puts("New defaults, persisted layout, zero opacity, and preference migration passed.");
    }
}
