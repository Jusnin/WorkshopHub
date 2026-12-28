#import "WHGameStore.h"
#import "WHGameDetector.h"

static NSString * const kWHGamesKey = @"WHGames.v1";

@implementation WHGame
- (instancetype)init {
    if ((self = [super init])) {
        _gameId = NSUUID.UUID.UUIDString;
        _name = @"";
        _modSubdir = @"mods";
        _installed = @{};
    }
    return self;
}

- (NSDictionary *)plist {
    NSMutableDictionary *d = [@{ @"id": self.gameId, @"name": self.name, @"appId": @(self.steamAppId),
                                 @"modSubdir": self.modSubdir, @"installed": self.installed } mutableCopy];
    if (self.folderBookmark) d[@"bookmark"] = self.folderBookmark;
    if (self.folderDisplayName) d[@"folderName"] = self.folderDisplayName;
    return d;
}

+ (instancetype)gameWithPlist:(NSDictionary *)d {
    WHGame *g = [WHGame new];
    if ([d[@"id"] isKindOfClass:NSString.class]) g.gameId = d[@"id"];
    if ([d[@"name"] isKindOfClass:NSString.class]) g.name = d[@"name"];
    g.steamAppId = [d[@"appId"] integerValue];
    if ([d[@"modSubdir"] isKindOfClass:NSString.class]) g.modSubdir = d[@"modSubdir"];
    if ([d[@"bookmark"] isKindOfClass:NSData.class]) g.folderBookmark = d[@"bookmark"];
    if ([d[@"folderName"] isKindOfClass:NSString.class]) g.folderDisplayName = d[@"folderName"];
    if ([d[@"installed"] isKindOfClass:NSDictionary.class]) g.installed = d[@"installed"];
    return g;
}
@end

@implementation WHGameStore {
    NSMutableArray<WHGame *> *_games;
}

+ (instancetype)shared {
    static WHGameStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [WHGameStore new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _games = [NSMutableArray array];
        NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:kWHGamesKey];
        for (NSDictionary *d in raw) if ([d isKindOfClass:NSDictionary.class]) [_games addObject:[WHGame gameWithPlist:d]];
    }
    return self;
}

- (NSArray<WHGame *> *)games { return [_games copy]; }
- (void)addGame:(WHGame *)game { [_games addObject:game]; [self save]; }
- (void)removeGame:(WHGame *)game { [_games removeObject:game]; [self save]; }

- (void)save {
    NSMutableArray *raw = [NSMutableArray array];
    for (WHGame *g in _games) [raw addObject:[g plist]];
    [NSUserDefaults.standardUserDefaults setObject:raw forKey:kWHGamesKey];
}

- (NSURL *)beginAccessingFolderForGame:(WHGame *)game error:(NSError **)error {
    if (!game.folderBookmark) {
        if (error) *error = [NSError errorWithDomain:@"WorkshopHub" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: @"No game folder selected yet. Tap the game's ⓘ button and choose \"Set Game Folder\"."}];
        return nil;
    }
    BOOL stale = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:game.folderBookmark options:0 relativeToURL:nil
                               bookmarkDataIsStale:&stale error:error];
    if (!url) return nil;
    if (![url startAccessingSecurityScopedResource]) {
        if (error) *error = [NSError errorWithDomain:@"WorkshopHub" code:2
                                            userInfo:@{NSLocalizedDescriptionKey: @"Lost permission to the game folder (the game may have been reinstalled). Set the game folder again."}];
        return nil;
    }
    if (stale) {
        NSData *fresh = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
        if (fresh) { game.folderBookmark = fresh; [self save]; }
    }
    return url;
}

- (void)stopAccessing:(NSURL *)url { [url stopAccessingSecurityScopedResource]; }

- (NSURL *)modsDirectoryInRoot:(NSURL *)root game:(WHGame *)game {
    // If the user picked the mod folder itself (e.g. ".../杀戮尖塔2/mods"), use it as-is.
    NSString *last = game.modSubdir.lastPathComponent;
    BOOL pickedModDir = last.length && [root.lastPathComponent caseInsensitiveCompare:last] == NSOrderedSame;
    NSURL *dir = (game.modSubdir.length && !pickedModDir) ? [root URLByAppendingPathComponent:[WHGameDetector path:game.modSubdir matchingCaseInFolder:root] isDirectory:YES] : root;
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}
@end
