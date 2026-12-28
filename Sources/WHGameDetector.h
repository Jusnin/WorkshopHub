#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One entry of Resources/games.json.
@interface WHKnownGame : NSObject
@property (nonatomic, assign) NSInteger appId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSArray<NSString *> *aliases;
@property (nonatomic, copy) NSArray<NSString *> *modPaths; // most common first, relative to the game's folder
@end

/// Works out which game a picked folder belongs to and where its mods go.
/// Foundation only, so it can be tested on a Mac (Tests/run.sh).
@interface WHGameDetector : NSObject
+ (NSArray<WHKnownGame *> *)knownGamesFromData:(nullable NSData *)json;
+ (NSArray<WHKnownGame *> *)bundledGames;

/// The game's name as far as the folder reveals it, or nil. iOS often reports an app's folder as just "Documents".
+ (nullable NSString *)displayNameForFolder:(NSURL *)root;

/// Matches the folder's name, then the names of the items directly inside it.
+ (nullable WHKnownGame *)gameForFolder:(NSURL *)root displayName:(nullable NSString *)name among:(NSArray<WHKnownGame *> *)games;

/// Existing "mods"/"mod" folders, as paths relative to root, shallowest first.
+ (NSArray<NSString *> *)existingModPathsInFolder:(NSURL *)root;

/// Best mods path. *exists is NO when it is only a guess. Returns "" when the picked folder is itself a mods folder.
+ (NSString *)bestModPathInFolder:(NSURL *)root game:(nullable WHKnownGame *)game exists:(nullable BOOL *)exists;

/// `path` with each component replaced by the existing item that differs only in case
/// (iPad storage is case-sensitive: "mods" and "Mods" are different folders).
+ (NSString *)path:(NSString *)path matchingCaseInFolder:(NSURL *)root;
@end

NS_ASSUME_NONNULL_END
