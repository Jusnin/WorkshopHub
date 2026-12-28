#import <UIKit/UIKit.h>
#import "WHGameStore.h"

NS_ASSUME_NONNULL_BEGIN

/// Browse / search a game's Steam Workshop and install items into the game's mods folder.
/// Second tab lists what is in the mods folder now.
@interface WHWorkshopVC : UITableViewController
- (instancetype)initWithGame:(WHGame *)game;
@end

NS_ASSUME_NONNULL_END
