#import <Foundation/Foundation.h>
#import "WHGameStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface WHInstaller : NSObject
/// Moves a finished Workshop download (a staging directory, or an archive/single file)
/// into <game folder>/<modSubdir>/<mod folder>, replacing an earlier install of the same item.
/// Runs synchronously; call off the main thread.
+ (nullable NSString *)installDownloadAtURL:(NSURL *)downloaded
                            publishedFileId:(uint64_t)fileId
                                      title:(NSString *)title
                                timeUpdated:(nullable NSString *)timeUpdated
                                     intoGame:(WHGame *)game
                                      error:(NSError **)error;

+ (BOOL)uninstallFileId:(NSString *)fileId fromGame:(WHGame *)game error:(NSError **)error;

/// Folder names currently present in the game's mods directory.
+ (nullable NSArray<NSString *> *)listModFoldersForGame:(WHGame *)game error:(NSError **)error;
+ (BOOL)deleteModFolder:(NSString *)folder fromGame:(WHGame *)game error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
