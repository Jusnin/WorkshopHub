#import "WHAddGameVC.h"
#import "WHGameDetector.h"
#import "LCMHSteamWorkshopClient.h"

typedef NS_ENUM(NSInteger, WHWorkshopState) { WHWorkshopChecking, WHWorkshopFound, WHWorkshopNone, WHWorkshopUnknown };
typedef NS_ENUM(NSInteger, WHAddSection) { WHAddGameSection, WHAddResultsSection, WHAddFolderSection, WHAddSectionCount };

@interface WHAddGameVC () <UISearchBarDelegate>
@property (nonatomic, strong) NSURL *folder;
@property (nonatomic, assign) BOOL accessing;
@property (nonatomic, copy) NSData *bookmark;
@property (nonatomic, copy) void (^onDone)(WHGame *);
@property (nonatomic, copy, nullable) NSString *folderName;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, copy) NSArray<NSDictionary *> *results; // @{ id, name }
@property (nonatomic, copy, nullable) NSString *searchStatus;
@property (nonatomic, assign) NSUInteger searchToken;
@property (nonatomic, assign) NSInteger appId; // 0 = nothing chosen
@property (nonatomic, copy, nullable) NSString *gameName;
@property (nonatomic, assign) WHWorkshopState workshop;
@property (nonatomic, copy) NSArray<NSString *> *paths;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) BOOL pathIsCustom;
@end

@implementation WHAddGameVC

- (instancetype)initWithFolder:(NSURL *)folder bookmark:(NSData *)bookmark onDone:(void (^)(WHGame *))onDone {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _folder = folder; _bookmark = [bookmark copy]; _onDone = [onDone copy];
        _results = @[]; _paths = @[]; _path = @"";
        _accessing = [folder startAccessingSecurityScopedResource];
    }
    return self;
}

- (void)dealloc { if (_accessing) [_folder stopAccessingSecurityScopedResource]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Add Game";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Add" style:UIBarButtonItemStyleDone target:self action:@selector(done)];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 56)];
    self.searchBar.placeholder = @"Game name, AppID or Steam store link";
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchBar.delegate = self;
    self.tableView.tableHeaderView = self.searchBar;

    self.folderName = [WHGameDetector displayNameForFolder:self.folder];
    WHKnownGame *known = [WHGameDetector gameForFolder:self.folder displayName:self.folderName among:WHGameDetector.bundledGames];
    if (known) {
        [self chooseAppId:known.appId name:known.name];
    } else {
        [self detectPaths];
        [self reload];
        self.searchBar.text = self.folderName;
        if (self.folderName) [self search];
    }
}

- (void)detectPaths {
    if (self.pathIsCustom) return;
    WHKnownGame *known = nil;
    for (WHKnownGame *g in WHGameDetector.bundledGames) if (g.appId == self.appId) known = g;
    NSString *best = [WHGameDetector bestModPathInFolder:self.folder game:known exists:nil];
    NSMutableOrderedSet *all = [NSMutableOrderedSet orderedSetWithObject:best];
    if (best.length) [all addObjectsFromArray:[WHGameDetector existingModPathsInFolder:self.folder]];
    self.paths = all.array;
    self.path = best;
}

- (void)chooseAppId:(NSInteger)appId name:(NSString *)name {
    self.appId = appId; self.gameName = name;
    self.results = @[]; self.searchStatus = nil; self.searchToken++;
    self.workshop = WHWorkshopChecking;
    [self detectPaths];
    [self reload];
    // Ask the Workshop itself. The store's "Steam Workshop" category is missing on games that have one.
    __weak typeof(self) ws = self;
    [[LCMHSteamWorkshopClient sharedClient] fetchWorkshopModsForAppId:appId keyword:nil sortMode:LCMHNexusSortEndorsements
                                                        targetAdapter:LCMHModAdapterModSubfolder page:1
                                                           completion:^(NSArray<LCMHNexusModItem *> *mods, BOOL more, BOOL unavailable, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = ws; if (!s || s.appId != appId) return;
            s.workshop = mods.count ? WHWorkshopFound : unavailable ? WHWorkshopNone : WHWorkshopUnknown;
            [s reload];
        });
    }];
}

- (void)reload {
    self.navigationItem.rightBarButtonItem.enabled = self.appId > 0 && self.workshop != WHWorkshopNone;
    [self.tableView reloadData];
}

#pragma mark - Steam search

- (void)searchBarSearchButtonClicked:(UISearchBar *)sb { [sb resignFirstResponder]; [self search]; }

- (void)search {
    NSString *q = [self.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (q.length == 0) return;
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"^(?:.*/app/)?(\\d{2,9})(?:[/?].*)?$" options:0 error:nil];
    NSTextCheckingResult *m = [rx firstMatchInString:q options:0 range:NSMakeRange(0, q.length)];
    if (m) {
        NSString *num = [q substringWithRange:[m rangeAtIndex:1]];
        [self chooseAppId:num.integerValue name:self.folderName ?: [@"App " stringByAppendingString:num]];
        return;
    }
    NSUInteger token = ++self.searchToken;
    self.results = @[]; self.searchStatus = @"Searching Steam…";
    [self reload];
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://store.steampowered.com/api/storesearch/"];
    c.queryItems = @[[NSURLQueryItem queryItemWithName:@"term" value:q], [NSURLQueryItem queryItemWithName:@"l" value:@"english"], [NSURLQueryItem queryItemWithName:@"cc" value:@"US"]];
    __weak typeof(self) ws = self;
    [[NSURLSession.sharedSession dataTaskWithURL:c.URL completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        id j = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id items = [j isKindOfClass:NSDictionary.class] ? j[@"items"] : nil;
        NSMutableArray *found = [NSMutableArray array];
        if ([items isKindOfClass:NSArray.class]) for (id it in items) {
            if (![it isKindOfClass:NSDictionary.class] || ![it[@"name"] isKindOfClass:NSString.class] || ![it[@"id"] isKindOfClass:NSNumber.class]) continue;
            [found addObject:@{ @"id": it[@"id"], @"name": it[@"name"] }];
        }
        BOOL failed = ![items isKindOfClass:NSArray.class];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = ws; if (!s || token != s.searchToken) return;
            // The folder is named exactly like a Steam game: no need to ask. A search the user typed always shows its results.
            if ([q isEqualToString:s.folderName] && s.appId == 0) for (NSDictionary *g in found) {
                if ([g[@"name"] localizedCaseInsensitiveCompare:q] != NSOrderedSame) continue;
                [s chooseAppId:[g[@"id"] integerValue] name:g[@"name"]];
                return;
            }
            s.results = found;
            s.searchStatus = failed ? (e.localizedDescription ?: @"Steam search failed. Try again.")
                           : found.count ? nil : @"No match. Try the English name, or paste the game's Steam store link.";
            [s reload];
        });
    }] resume];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return WHAddSectionCount; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (s == WHAddGameSection) return 1;
    if (s == WHAddResultsSection) return (NSInteger)self.results.count;
    return self.appId > 0 ? (NSInteger)self.paths.count + 1 : 0;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    if (s == WHAddGameSection) return @"Game";
    if (s == WHAddResultsSection) return self.results.count ? @"Steam results" : nil;
    return self.appId > 0 ? @"Mods folder" : nil;
}

- (BOOL)pathExists {
    BOOL dir = NO;
    NSURL *u = self.path.length ? [self.folder URLByAppendingPathComponent:self.path] : self.folder;
    return [NSFileManager.defaultManager fileExistsAtPath:u.path isDirectory:&dir] && dir;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == WHAddGameSection) return self.appId > 0 ? @"Wrong game? Search for it above." : nil;
    if (s == WHAddResultsSection) return self.searchStatus;
    if (self.appId == 0) return nil;
    return [self pathExists] ? @"Each mod gets its own folder in here."
        : @"This folder doesn't exist yet and will be created. The game only loads mods if its iPad version supports them; check its instructions for the right folder.";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (ip.section == WHAddGameSection) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (self.appId == 0) {
            cell.textLabel.text = @"Which game is this?";
            cell.detailTextLabel.text = @"The folder doesn't say. Search for the game above.";
            cell.imageView.image = [UIImage systemImageNamed:@"questionmark.circle"];
            return cell;
        }
        NSString *state = @"Checking Workshop…";
        if (self.workshop == WHWorkshopFound) state = @"Workshop available";
        if (self.workshop == WHWorkshopNone) state = @"No Steam Workshop for this game";
        if (self.workshop == WHWorkshopUnknown) state = @"Couldn't confirm a Workshop";
        cell.textLabel.text = self.gameName;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"AppID %ld · %@", (long)self.appId, state];
        cell.imageView.image = [UIImage systemImageNamed:self.workshop == WHWorkshopNone ? @"xmark.circle" : @"gamecontroller.fill"];
    } else if (ip.section == WHAddResultsSection) {
        cell.textLabel.text = self.results[ip.row][@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"AppID %@", self.results[ip.row][@"id"]];
    } else if (ip.row < (NSInteger)self.paths.count) {
        NSString *p = self.paths[ip.row];
        cell.textLabel.text = p.length ? p : @"The folder you picked";
        cell.accessoryType = [p isEqualToString:self.path] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        cell.textLabel.text = @"Other folder…";
        cell.textLabel.textColor = self.view.tintColor;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == WHAddResultsSection) {
        NSDictionary *r = self.results[ip.row];
        [self.searchBar resignFirstResponder];
        [self chooseAppId:[r[@"id"] integerValue] name:r[@"name"]];
    } else if (ip.section == WHAddFolderSection) {
        if (ip.row < (NSInteger)self.paths.count) { self.path = self.paths[ip.row]; [self reload]; }
        else [self askForPath];
    }
}

- (void)askForPath {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Mods folder" message:@"Path inside the folder you picked, for example game/Mods. Leave empty to use the picked folder itself."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = self.path; tf.autocapitalizationType = UITextAutocapitalizationTypeNone; tf.autocorrectionType = UITextAutocorrectionTypeNo; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *wac = ac;
    [ac addAction:[UIAlertAction actionWithTitle:@"Use" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *p = [wac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/ "]];
        if ([p.pathComponents containsObject:@".."]) return;
        p = [WHGameDetector path:p matchingCaseInFolder:self.folder];
        self.pathIsCustom = YES;
        self.path = p;
        if (![self.paths containsObject:p]) self.paths = [self.paths arrayByAddingObject:p];
        [self reload];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Finish

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)done {
    WHGame *g = [WHGame new];
    g.name = self.gameName;
    g.steamAppId = self.appId;
    g.modSubdir = self.path;
    g.folderBookmark = self.bookmark;
    g.folderDisplayName = self.folderName ?: self.gameName;
    void (^cb)(WHGame *) = self.onDone;
    [self dismissViewControllerAnimated:YES completion:^{ cb(g); }];
}
@end
