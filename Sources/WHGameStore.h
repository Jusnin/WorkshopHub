#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One standalone game that mods can be installed into.
/// The game's Documents folder is reached through a security-scoped bookmark the
/// user grants once with the Files folder picker (the game must have
/// UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace).
@interface WHGame : NSObject
@property (nonatomic, copy) NSString *gameId;          // local UUID
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) NSInteger steamAppId;
@property (nonatomic, copy) NSString *modSubdir;       // relative to the picked folder, e.g. "mods"
@property (nonatomic, copy, nullable) NSData *folderBookmark;
@property (nonatomic, copy, nullable) NSString *folderDisplayName;
/// publishedfileid (string) -> @{ folder, title, timeUpdated }
@property (nonatomic, copy) NSDictionary<NSString *, NSDictionary *> *installed;
@end

@interface WHGameStore : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray<WHGame *> *games;
- (void)addGame:(WHGame *)game;
- (void)removeGame:(WHGame *)game;
- (void)save;

/// Resolves the bookmark and starts security-scoped access. Call -stopAccessing: on the returned URL when done.
- (nullable NSURL *)beginAccessingFolderForGame:(WHGame *)game error:(NSError **)error;
- (void)stopAccessing:(NSURL *)url;

/// Resolves (and creates if needed) <folder>/<modSubdir>. Caller must already hold access to `root`.
- (NSURL *)modsDirectoryInRoot:(NSURL *)root game:(WHGame *)game;
@end

NS_ASSUME_NONNULL_END
