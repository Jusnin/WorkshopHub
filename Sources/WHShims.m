// Minimal stand-ins for the LCModHub pieces the vendored Steam client touches,
// so the Steam / Workshop code can be built into a standalone app without the
// LiveContainer host integration (mod manager UI, LC app scanning, etc.).
#import "LCMHModManager.h"
#import "LCMHHostBridge.h"

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
@implementation LCMHModManager
+ (instancetype)sharedManager {
    static LCMHModManager *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [LCMHModManager new]; });
    return m;
}
- (NSUInteger)downloaderMaxConnections { return 6; }
- (void)setDownloaderMaxConnections:(NSUInteger)n {}
@end

@implementation LCMHGameEntry
@end
#pragma clang diagnostic pop
