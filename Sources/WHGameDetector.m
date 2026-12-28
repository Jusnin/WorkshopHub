#import "WHGameDetector.h"

@implementation WHKnownGame
@end

static NSString *WHNormalize(NSString *s) {
    NSArray *parts = [s.lowercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet];
    return [parts componentsJoinedByString:@""];
}

static NSArray<NSString *> *WHStrings(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    return [value filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id o, id _) { return [o isKindOfClass:NSString.class]; }]];
}

static BOOL WHIsModFolderName(NSString *n) {
    return [n caseInsensitiveCompare:@"mods"] == NSOrderedSame || [n caseInsensitiveCompare:@"mod"] == NSOrderedSame;
}

/// Visible real subfolders of dir, sorted. Symlinks are skipped so a scan can't leave the picked folder.
static NSArray<NSString *> *WHSubfolders(NSURL *dir) {
    NSArray<NSURL *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    NSMutableArray *out = [NSMutableArray array];
    for (NSURL *u in items) {
        NSNumber *isDir = nil;
        if ([u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil] && isDir.boolValue) [out addObject:u.lastPathComponent];
    }
    return [out sortedArrayUsingSelector:@selector(compare:)];
}

@implementation WHGameDetector

+ (NSArray<WHKnownGame *> *)knownGamesFromData:(NSData *)json {
    id root = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    id list = [root isKindOfClass:NSDictionary.class] ? root[@"games"] : nil;
    NSMutableArray *out = [NSMutableArray array];
    if (![list isKindOfClass:NSArray.class]) return out;
    for (id d in list) {
        if (![d isKindOfClass:NSDictionary.class] || ![d[@"name"] isKindOfClass:NSString.class] || ![d[@"appId"] isKindOfClass:NSNumber.class]) continue;
        WHKnownGame *g = [WHKnownGame new];
        g.appId = [d[@"appId"] integerValue];
        g.name = d[@"name"];
        g.aliases = WHStrings(d[@"aliases"]);
        g.modPaths = WHStrings(d[@"modPaths"]);
        [out addObject:g];
    }
    return out;
}

+ (NSArray<WHKnownGame *> *)bundledGames {
    static NSArray *games; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *u = [NSBundle.mainBundle URLForResource:@"games" withExtension:@"json"];
        games = [self knownGamesFromData:u ? [NSData dataWithContentsOfURL:u] : nil];
    });
    return games;
}

+ (NSString *)displayNameForFolder:(NSURL *)root {
    NSString *localized = nil;
    [root getResourceValue:&localized forKey:NSURLLocalizedNameKey error:nil];
    for (NSString *n in @[localized ?: @"", root.lastPathComponent ?: @""]) {
        if (n.length == 0 || WHIsModFolderName(n) || [n caseInsensitiveCompare:@"Documents"] == NSOrderedSame) continue;
        if ([[NSUUID alloc] initWithUUIDString:n]) continue;
        return n;
    }
    return nil;
}

+ (WHKnownGame *)gameForFolder:(NSURL *)root displayName:(NSString *)name among:(NSArray<WHKnownGame *> *)games {
    // The longest matching alias wins, so a more specific title beats a shorter one.
    NSString *folder = WHNormalize(name ?: @"");
    WHKnownGame *best = nil; NSUInteger bestLen = 0;
    for (WHKnownGame *g in games) for (NSString *alias in g.aliases) {
        NSString *a = WHNormalize(alias);
        if (a.length > bestLen && [folder containsString:a]) { best = g; bestLen = a.length; }
    }
    if (best) return best;
    // Items inside must match exactly: a save called "my brotato notes" says nothing.
    NSMutableSet *inside = [NSMutableSet set];
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil]) {
        [inside addObject:WHNormalize(n)];
        [inside addObject:WHNormalize(n.stringByDeletingPathExtension)];
    }
    for (WHKnownGame *g in games) for (NSString *alias in g.aliases) if ([inside containsObject:WHNormalize(alias)]) return g;
    return nil;
}

+ (NSArray<NSString *> *)existingModPathsInFolder:(NSURL *)root {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    NSArray<NSString *> *level = @[@""];
    NSUInteger visited = 0;
    for (int depth = 0; depth < 3; depth++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *rel in level) {
            if (++visited > 400) return found; // keep big game folders quick
            for (NSString *n in WHSubfolders(rel.length ? [root URLByAppendingPathComponent:rel] : root)) {
                NSString *p = rel.length ? [rel stringByAppendingPathComponent:n] : n;
                if (WHIsModFolderName(n)) [found addObject:p]; else [next addObject:p];
            }
        }
        level = next;
    }
    return found;
}

+ (NSString *)bestModPathInFolder:(NSURL *)root game:(WHKnownGame *)game exists:(BOOL *)exists {
    if (exists) *exists = YES;
    if (WHIsModFolderName(root.lastPathComponent)) return @"";
    for (NSString *p in game.modPaths) {
        NSString *real = [self path:p matchingCaseInFolder:root];
        BOOL dir = NO;
        if ([NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:real].path isDirectory:&dir] && dir) return real;
    }
    NSString *found = [self existingModPathsInFolder:root].firstObject;
    if (found) return found;
    if (exists) *exists = NO;
    // Nothing there yet: prefer a known path whose parent folder is present.
    for (NSString *p in game.modPaths) {
        NSString *real = [self path:p matchingCaseInFolder:root], *parent = real.stringByDeletingLastPathComponent;
        if (parent.length && [NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:parent].path]) return real;
    }
    return game.modPaths.firstObject ?: @"mods";
}

+ (NSString *)path:(NSString *)path matchingCaseInFolder:(NSURL *)root {
    NSString *out = @"";
    for (NSString *c in path.pathComponents) {
        NSURL *dir = out.length ? [root URLByAppendingPathComponent:out] : root;
        NSArray<NSString *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil];
        NSString *pick = c;
        if (![items containsObject:c]) for (NSString *n in items) if ([n caseInsensitiveCompare:c] == NSOrderedSame) { pick = n; break; }
        out = [out stringByAppendingPathComponent:pick];
    }
    return out;
}
@end
