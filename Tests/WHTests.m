#import "WHGameDetector.h"
#import "WHGameStore.h"
#import "WHInstaller.h"

static int failures = 0;
#define CHECK(c) do { if (!(c)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static NSURL *Tmp(void) {
    NSURL *u = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:nil];
    return u.URLByResolvingSymlinksInPath;
}
static NSURL *Folder(NSString *name, NSArray<NSString *> *dirs) {
    NSURL *root = [Tmp() URLByAppendingPathComponent:name isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *d in dirs) [NSFileManager.defaultManager createDirectoryAtURL:[root URLByAppendingPathComponent:d] withIntermediateDirectories:YES attributes:nil error:nil];
    return root;
}
static void Put(NSURL *f, NSString *text) { [text writeToURL:f atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
static NSString *Get(NSURL *f) { return [NSString stringWithContentsOfURL:f encoding:NSUTF8StringEncoding error:nil]; }

int main(int argc, const char **argv) { @autoreleasepool {
    NSArray<WHKnownGame *> *games = [WHGameDetector knownGamesFromData:[NSData dataWithContentsOfFile:@(argv[1])]];
    CHECK(games.count >= 6);
    for (WHKnownGame *g in games) CHECK(g.appId > 0 && g.aliases.count && g.modPaths.count);
    CHECK([WHGameDetector knownGamesFromData:nil].count == 0);
    CHECK([WHGameDetector knownGamesFromData:[@"[1,2]" dataUsingEncoding:NSUTF8StringEncoding]].count == 0);

    NSInteger (^match)(NSURL *) = ^NSInteger(NSURL *u) { return [WHGameDetector gameForFolder:u displayName:[WHGameDetector displayNameForFolder:u] among:games].appId; };
    CHECK(match(Folder(@"杀戮尖塔2", @[])) == 2868840);
    CHECK(match(Folder(@"Slay the Spire 2", @[])) == 2868840);
    CHECK(match(Folder(@"Slay the Spire", @[])) == 0);
    CHECK(match(Folder(@"Documents", @[@"RimWorld"])) == 294100);
    CHECK(match(Folder(@"Documents", @[@"my brotato notes"])) == 0);
    CHECK(match(Folder(@"Some Other Game", @[@"saves"])) == 0);
    CHECK([WHGameDetector displayNameForFolder:Folder(@"Documents", @[])] == nil);
    CHECK([[WHGameDetector displayNameForFolder:Folder(@"Terraria", @[])] isEqual:@"Terraria"]);

    BOOL exists = NO;
    WHKnownGame *rim = nil; for (WHKnownGame *g in games) if (g.appId == 294100) rim = g;
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"X", @[@"game/Mods"]) game:rim exists:&exists] isEqual:@"game/Mods"] && exists);
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"X", @[@"MODS"]) game:rim exists:&exists] isEqual:@"MODS"] && exists);
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"X", @[@"game"]) game:rim exists:&exists] isEqual:@"game/Mods"] && !exists);
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"X", @[@"a/b/Mods", @"c/mods"]) game:nil exists:&exists] isEqual:@"c/mods"] && exists);
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"X", @[@"saves"]) game:nil exists:&exists] isEqual:@"mods"] && !exists);
    CHECK([[WHGameDetector bestModPathInFolder:Folder(@"Mods", @[]) game:nil exists:&exists] isEqual:@""] && exists);

    // Install, update, failed update, uninstall.
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *root = Folder(@"Game", @[@"Mods/Other"]);
    WHGame *g = [WHGame new]; g.modSubdir = @"mods";
    g.folderBookmark = [root bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
    NSError *err = nil;
    NSURL *access = [WHGameStore.shared beginAccessingFolderForGame:g error:&err];
    if (!access) { printf("SKIP install tests: %s\n", err.localizedDescription.UTF8String); failures++; }
    else {
        [WHGameStore.shared stopAccessing:access];
        NSURL *dl = Folder(@"dl", @[]); Put([dl URLByAppendingPathComponent:@"a.txt"], @"v1"); Put([dl URLByAppendingPathComponent:@"old.txt"], @"x");
        NSURL *file = [root URLByAppendingPathComponent:@"Mods/My Mod/a.txt"];
        CHECK([[WHInstaller installDownloadAtURL:dl publishedFileId:7 title:@"My Mod" timeUpdated:nil intoGame:g error:&err] isEqual:@"My Mod"]);
        CHECK([Get(file) isEqual:@"v1"]);
        NSURL *dl2 = Folder(@"dl", @[]); Put([dl2 URLByAppendingPathComponent:@"a.txt"], @"v2"); Put([dl2 URLByAppendingPathComponent:@"b.txt"], @"y");
        CHECK([WHInstaller installDownloadAtURL:dl2 publishedFileId:7 title:@"My Mod" timeUpdated:nil intoGame:g error:&err]);
        CHECK([Get(file) isEqual:@"v2"] && ![fm fileExistsAtPath:[root URLByAppendingPathComponent:@"Mods/My Mod/old.txt"].path]);
        NSURL *bad = Folder(@"dl", @[]); Put([bad URLByAppendingPathComponent:@"a.txt"], @"v3"); Put([bad URLByAppendingPathComponent:@"b.txt"], @"z");
        [fm setAttributes:@{NSFilePosixPermissions: @0} ofItemAtPath:[bad URLByAppendingPathComponent:@"b.txt"].path error:nil];
        CHECK(![WHInstaller installDownloadAtURL:bad publishedFileId:7 title:@"My Mod" timeUpdated:nil intoGame:g error:&err]);
        CHECK([Get(file) isEqual:@"v2"]);
        CHECK([[fm contentsOfDirectoryAtPath:[root URLByAppendingPathComponent:@"Mods"].path error:nil] count] == 2);
        CHECK([WHInstaller uninstallFileId:@"7" fromGame:g error:&err] && ![fm fileExistsAtPath:file.path]);
        CHECK([fm fileExistsAtPath:[root URLByAppendingPathComponent:@"Mods/Other"].path]);
    }
    printf(failures ? "%d FAILED\n" : "All tests passed\n", failures);
    return failures != 0;
} }
