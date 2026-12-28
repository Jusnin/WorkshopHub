#import "WHInstaller.h"
#import "LCMHCommon.h"
#import "LCMHZipArchive.h"

static NSError *WHErr(NSString *msg) {
    return [NSError errorWithDomain:@"WorkshopHub" code:10 userInfo:@{NSLocalizedDescriptionKey: msg}];
}

static BOOL WHIsJunk(NSString *name) {
    return [name hasPrefix:@"."] || [name isEqualToString:@"__MACOSX"];
}

@implementation WHInstaller

/// Turns the download into a local directory whose contents are the mod's files.
+ (NSURL *)contentDirectoryFor:(NSURL *)downloaded tempRoot:(NSURL *)tempRoot error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:downloaded.path isDirectory:&isDir]) { if (error) *error = WHErr(@"Downloaded files are missing."); return nil; }
    NSURL *content = downloaded;
    if (!isDir) {
        [fm createDirectoryAtURL:tempRoot withIntermediateDirectories:YES attributes:nil error:nil];
        LCMHArchiveFormat fmt = LCMHDetectArchiveFormatAtURL(downloaded);
        if (fmt == LCMHArchiveFormatZIP || fmt == LCMHArchiveFormatRAR || fmt == LCMHArchiveFormat7Z || fmt == LCMHArchiveFormatTAR) {
            if (![LCMHZipArchive extractArchiveAtURL:downloaded toDirectoryURL:tempRoot limits:nil progress:nil error:error]) return nil;
        } else {
            NSURL *dst = [tempRoot URLByAppendingPathComponent:downloaded.lastPathComponent];
            if (![fm copyItemAtURL:downloaded toURL:dst error:error]) return nil;
        }
        content = tempRoot;
    }
    // Unwrap a single top-level folder (common for zips and Workshop uploads).
    for (int depth = 0; depth < 3; depth++) {
        NSArray<NSString *> *items = [[fm contentsOfDirectoryAtPath:content.path error:nil]
                                      filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *n, id _) { return !WHIsJunk(n); }]];
        if (items.count != 1) break;
        NSURL *only = [content URLByAppendingPathComponent:items.firstObject];
        BOOL d = NO;
        if (![fm fileExistsAtPath:only.path isDirectory:&d] || !d) break;
        content = only;
    }
    return content;
}

+ (NSString *)installDownloadAtURL:(NSURL *)downloaded publishedFileId:(uint64_t)fileId title:(NSString *)title
                       timeUpdated:(NSString *)timeUpdated intoGame:(WHGame *)game error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *tempRoot = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    NSString *key = [NSString stringWithFormat:@"%llu", fileId];
    NSString *result = nil;

    NSURL *root = [WHGameStore.shared beginAccessingFolderForGame:game error:error];
    if (!root) goto cleanup;
    {
        NSURL *content = [self contentDirectoryFor:downloaded tempRoot:tempRoot error:error];
        if (content) {
            NSURL *modsDir = [WHGameStore.shared modsDirectoryInRoot:root game:game];
            NSString *folder = game.installed[key][@"folder"];
            if (folder.length == 0) {
                NSString *base = LCMHSanitizeModFolderName(title.length ? title : key);
                if (base.length == 0) base = key;
                folder = base;
                if ([fm fileExistsAtPath:[modsDir URLByAppendingPathComponent:folder].path]) folder = [NSString stringWithFormat:@"%@_%@", base, key];
            }
            NSURL *dest = [modsDir URLByAppendingPathComponent:folder isDirectory:YES];
            // Copy next to the old version first, so a failed copy (e.g. disk full) leaves it untouched.
            NSURL *incoming = [modsDir URLByAppendingPathComponent:[@".workshophub-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
            BOOL ok = [fm copyItemAtURL:content toURL:incoming error:error];
            if (ok && [fm fileExistsAtPath:dest.path]) ok = [fm removeItemAtURL:dest error:error];
            if (ok) ok = [fm moveItemAtURL:incoming toURL:dest error:error];
            if (!ok) [fm removeItemAtURL:incoming error:nil];
            if (ok) {
                NSMutableDictionary *inst = [game.installed mutableCopy];
                inst[key] = @{ @"folder": folder, @"title": title ?: key, @"timeUpdated": timeUpdated ?: @"" };
                game.installed = inst;
                [WHGameStore.shared save];
                result = folder;
            }
        }
        [WHGameStore.shared stopAccessing:root];
    }
cleanup:
    [fm removeItemAtURL:tempRoot error:nil];
    // Staging copies live in our own container; remove them once installed (or failed).
    if ([downloaded.path hasPrefix:LCMHSupportDirectoryURL().path]) [fm removeItemAtURL:downloaded error:nil];
    return result;
}

+ (BOOL)uninstallFileId:(NSString *)fileId fromGame:(WHGame *)game error:(NSError **)error {
    NSString *folder = game.installed[fileId][@"folder"];
    if (folder.length && ![self deleteModFolder:folder fromGame:game error:error]) return NO;
    NSMutableDictionary *inst = [game.installed mutableCopy];
    [inst removeObjectForKey:fileId];
    game.installed = inst;
    [WHGameStore.shared save];
    return YES;
}

+ (NSArray<NSString *> *)listModFoldersForGame:(WHGame *)game error:(NSError **)error {
    NSURL *root = [WHGameStore.shared beginAccessingFolderForGame:game error:error];
    if (!root) return nil;
    NSURL *modsDir = [WHGameStore.shared modsDirectoryInRoot:root game:game];
    NSArray *items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:modsDir.path error:error];
    [WHGameStore.shared stopAccessing:root];
    if (!items) return nil;
    return [[items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *n, id _) { return !WHIsJunk(n); }]]
            sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

+ (BOOL)deleteModFolder:(NSString *)folder fromGame:(WHGame *)game error:(NSError **)error {
    if (!LCMHIsSafeRelativePath(folder) || [folder containsString:@"/"]) { if (error) *error = WHErr(@"Invalid folder name."); return NO; }
    NSURL *root = [WHGameStore.shared beginAccessingFolderForGame:game error:error];
    if (!root) return NO;
    NSURL *target = [[WHGameStore.shared modsDirectoryInRoot:root game:game] URLByAppendingPathComponent:folder];
    BOOL ok = YES;
    if ([NSFileManager.defaultManager fileExistsAtPath:target.path]) ok = [NSFileManager.defaultManager removeItemAtURL:target error:error];
    [WHGameStore.shared stopAccessing:root];
    if (ok) {
        NSMutableDictionary *inst = [game.installed mutableCopy];
        for (NSString *k in game.installed) if ([game.installed[k][@"folder"] isEqualToString:folder]) [inst removeObjectForKey:k];
        game.installed = inst;
        [WHGameStore.shared save];
    }
    return ok;
}
@end
