#import <UIKit/UIKit.h>
#import "WHGameStore.h"

NS_ASSUME_NONNULL_BEGIN

/// Shown after the user picks a folder: says which game it looks like, lets them
/// search Steam for any other, and confirms where mods go.
@interface WHAddGameVC : UITableViewController
/// `folder` is the URL from the folder picker. `onDone` gets the finished, not yet stored, game.
- (instancetype)initWithFolder:(NSURL *)folder bookmark:(NSData *)bookmark onDone:(void (^)(WHGame *game))onDone;
@end

NS_ASSUME_NONNULL_END
