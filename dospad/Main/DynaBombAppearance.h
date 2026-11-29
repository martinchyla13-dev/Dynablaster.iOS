// SPDX-License-Identifier: GPL-2.0-or-later
#import <UIKit/UIKit.h>

void DynaLoadBombAppearance(void);
UIImage *DynaBombButtonPhoto(void);
void DynaResetBombCalibration(void);

@interface DynaBombAppearanceController : UITableViewController
@property(nonatomic, copy) void (^appearanceChanged)(void);
@property(nonatomic) BOOL gameRunning;
@end
