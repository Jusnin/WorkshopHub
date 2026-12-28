#import "WHWorkshopVC.h"
#import "WHInstaller.h"
#import "LCMHCommon.h"
#import "LCMHSteamWorkshopClient.h"
#import "LCMHSteamAuthVC.h"

typedef NS_ENUM(NSInteger, WHTab) { WHTabBrowse = 0, WHTabInstalled = 1 };

@interface WHWorkshopVC () <UISearchBarDelegate>
@property (nonatomic, strong) WHGame *game;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UISegmentedControl *sortControl;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSMutableArray<LCMHNexusModItem *> *mods;
@property (nonatomic, copy) NSArray<NSString *> *folders;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) BOOL hasMore, loading;
@property (nonatomic, assign) NSUInteger requestToken;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *thumbs;
@property (nonatomic, strong) NSMutableSet<NSString *> *busy; // publishedfileids being downloaded
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *progressText;
@property (nonatomic, strong) NSMutableSet<NSString *> *quietKeys; // dependency installs: no success alert
@end

@implementation WHWorkshopVC

- (instancetype)initWithGame:(WHGame *)game {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _game = game;
        _mods = [NSMutableArray array];
        _folders = @[];
        _thumbs = [NSCache new];
        _busy = [NSMutableSet set];
        _progressText = [NSMutableDictionary dictionary];
        _quietKeys = [NSMutableSet set];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.game.name;
    self.tableView.rowHeight = 84;

    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Workshop", @"Installed"]];
    self.tabControl.selectedSegmentIndex = WHTabBrowse;
    [self.tabControl addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = self.tabControl;

    UIBarButtonItem *paste = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"link.badge.plus"]
                                                              style:UIBarButtonItemStylePlain target:self action:@selector(addById)];
    UIBarButtonItem *steam = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle"]
                                                              style:UIBarButtonItemStylePlain target:self action:@selector(showSteamAccount)];
    UIBarButtonItem *deps = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"wrench.and.screwdriver"]
                                                             style:UIBarButtonItemStylePlain target:self action:@selector(fixAllRequirements)];
    self.navigationItem.rightBarButtonItems = @[steam, paste, deps];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 96)];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 52)];
    self.searchBar.placeholder = @"Search Workshop";
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.sortControl = [[UISegmentedControl alloc] initWithItems:@[@"Most Popular", @"Most Subscribed", @"Recently Updated"]];
    self.sortControl.selectedSegmentIndex = 0;
    self.sortControl.frame = CGRectMake(12, 56, 296, 32);
    self.sortControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.sortControl addTarget:self action:@selector(reloadBrowse) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.searchBar];
    [header addSubview:self.sortControl];
    self.tableView.tableHeaderView = header;

    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];

    [self reloadBrowse];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.tabControl.selectedSegmentIndex == WHTabInstalled) [self reloadInstalled];
}

#pragma mark - Data

- (void)tabChanged {
    BOOL browse = self.tabControl.selectedSegmentIndex == WHTabBrowse;
    self.tableView.tableHeaderView.hidden = !browse;
    self.tableView.tableHeaderView.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, browse ? 96 : 0);
    self.tableView.tableHeaderView = self.tableView.tableHeaderView;
    if (browse) [self.tableView reloadData]; else [self reloadInstalled];
}

- (void)refresh {
    if (self.tabControl.selectedSegmentIndex == WHTabBrowse) [self reloadBrowse]; else [self reloadInstalled];
}

- (LCMHNexusSortMode)sortMode {
    switch (self.sortControl.selectedSegmentIndex) {
        case 1: return LCMHNexusSortDownloads;
        case 2: return LCMHNexusSortUpdated;
        default: return LCMHNexusSortEndorsements;
    }
}

- (void)reloadBrowse {
    [self.mods removeAllObjects];
    self.page = 1; self.hasMore = YES;
    [self.tableView reloadData];
    [self loadNextPage];
}

- (void)loadNextPage {
    if (self.loading || !self.hasMore) return;
    self.loading = YES;
    NSUInteger token = ++self.requestToken;
    NSString *kw = [self.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    __weak typeof(self) ws = self;
    [[LCMHSteamWorkshopClient sharedClient] fetchWorkshopModsForAppId:self.game.steamAppId
                                                              keyword:kw.length ? kw : nil
                                                             sortMode:[self sortMode]
                                                        targetAdapter:LCMHModAdapterModSubfolder
                                                                 page:self.page
                                                           completion:^(NSArray<LCMHNexusModItem *> *mods, BOOL hasMore, BOOL unavailable, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = ws; if (!s || token != s.requestToken) return;
            s.loading = NO;
            [s.refreshControl endRefreshing];
            LCMHLog(@"[WH] workshop page %ld: %lu items, more=%d, unavailable=%d, error=%@", (long)s.page, (unsigned long)mods.count, hasMore, unavailable, error.localizedDescription);
            if (error || unavailable) {
                s.hasMore = NO;
                if (s.mods.count == 0) [s alert:@"Workshop" message:unavailable ? @"This game has no Steam Workshop." : error.localizedDescription];
                return;
            }
            NSMutableSet *seen = [NSMutableSet set];
            for (LCMHNexusModItem *m in s.mods) [seen addObject:@(m.steamPublishedFileId)];
            for (LCMHNexusModItem *m in mods) if (![seen containsObject:@(m.steamPublishedFileId)]) [s.mods addObject:m];
            s.hasMore = hasMore && mods.count > 0;
            s.page += 1;
            [s.tableView reloadData];
        });
    }];
}

- (void)reloadInstalled {
    NSError *err = nil;
    NSArray *folders = [WHInstaller listModFoldersForGame:self.game error:&err];
    [self.refreshControl endRefreshing];
    if (!folders) {
        self.folders = @[];
        [self.tableView reloadData];
        [self alert:@"Can't open game folder" message:err.localizedDescription];
        return;
    }
    self.folders = folders;
    [self.tableView reloadData];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return self.tabControl.selectedSegmentIndex == WHTabBrowse ? (NSInteger)self.mods.count : (NSInteger)self.folders.count;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    if (self.tabControl.selectedSegmentIndex == WHTabInstalled)
        return self.folders.count ? @"Swipe left to delete a mod. Restart the game to apply changes." : @"No mods installed yet.";
    if (self.loading) return @"Loading…";
    return self.mods.count ? nil : @"No results.";
}

- (NSString *)installedKeyForFolder:(NSString *)folder {
    for (NSString *k in self.game.installed) if ([self.game.installed[k][@"folder"] isEqualToString:folder]) return k;
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"c"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    cell.textLabel.numberOfLines = 2;
    cell.detailTextLabel.numberOfLines = 2;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;

    if (self.tabControl.selectedSegmentIndex == WHTabInstalled) {
        NSString *folder = self.folders[ip.row];
        NSString *key = [self installedKeyForFolder:folder];
        cell.textLabel.text = folder;
        cell.detailTextLabel.text = key ? [NSString stringWithFormat:@"Workshop %@ · %@", key, self.game.installed[key][@"title"]] : @"Added outside Workshop Hub";
        cell.imageView.image = [UIImage systemImageNamed:@"puzzlepiece.extension"];
        return cell;
    }

    LCMHNexusModItem *m = self.mods[ip.row];
    NSString *key = [NSString stringWithFormat:@"%llu", m.steamPublishedFileId];
    cell.textLabel.text = m.name;
    NSMutableArray *bits = [NSMutableArray array];
    if (m.downloads > 0) [bits addObject:[NSString stringWithFormat:@"%ld subs", (long)m.downloads]];
    if (m.fileSizeBytes > 0) [bits addObject:LCMHFormatBytes(m.fileSizeBytes)];
    if (m.categoryName.length) [bits addObject:m.categoryName];
    NSString *status = self.progressText[key];
    if (status) [bits insertObject:status atIndex:0];
    else if (self.game.installed[key]) [bits insertObject:@"✅ Installed" atIndex:0];
    cell.detailTextLabel.text = [bits componentsJoinedByString:@" · "];
    if ([self.busy containsObject:key]) {
        UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spin startAnimating];
        cell.accessoryView = spin;
    } else {
        UIButtonConfiguration *cfg = self.game.installed[key] ? [UIButtonConfiguration grayButtonConfiguration] : [UIButtonConfiguration filledButtonConfiguration];
        cfg.title = self.game.installed[key] ? @"Installed" : @"Install";
        cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
        b.tag = ip.row;
        [b addTarget:self action:@selector(installTapped:) forControlEvents:UIControlEventTouchUpInside];
        [b sizeToFit];
        cell.accessoryView = b;
    }

    UIImage *img = m.pictureUrl ? [self.thumbs objectForKey:m.pictureUrl] : nil;
    cell.imageView.image = img ?: [self placeholder];
    if (!img && m.pictureUrl) [self loadThumb:m.pictureUrl];

    if (ip.row >= (NSInteger)self.mods.count - 5) [self loadNextPage];
    return cell;
}

- (UIImage *)placeholder {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.tertiarySystemFillColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 64, 64) cornerRadius:10] fill];
    }];
}

- (void)loadThumb:(NSString *)urlString {
    NSURL *u = [NSURL URLWithString:urlString];
    if (!u) return;
    __weak typeof(self) ws = self;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *raw = data ? [UIImage imageWithData:data] : nil;
        if (!raw) return;
        UIGraphicsImageRenderer *rr = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)];
        UIImage *thumb = [rr imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 64, 64) cornerRadius:10] addClip];
            CGFloat s = MAX(64 / raw.size.width, 64 / raw.size.height);
            CGSize sz = CGSizeMake(raw.size.width * s, raw.size.height * s);
            [raw drawInRect:CGRectMake((64 - sz.width) / 2, (64 - sz.height) / 2, sz.width, sz.height)];
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = ws; if (!s) return;
            [s.thumbs setObject:thumb forKey:urlString];
            for (NSIndexPath *ip in s.tableView.indexPathsForVisibleRows) {
                if (s.tabControl.selectedSegmentIndex == WHTabBrowse && ip.row < (NSInteger)s.mods.count &&
                    [s.mods[ip.row].pictureUrl isEqualToString:urlString]) {
                    [s.tableView cellForRowAtIndexPath:ip].imageView.image = thumb;
                }
            }
        });
    }] resume];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (self.tabControl.selectedSegmentIndex != WHTabBrowse) return;
    [self showActionsForMod:self.mods[ip.row] sourceView:[tv cellForRowAtIndexPath:ip]];
}

- (void)installTapped:(UIButton *)b {
    if (b.tag >= (NSInteger)self.mods.count) return;
    LCMHNexusModItem *m = self.mods[b.tag];
    NSString *key = [NSString stringWithFormat:@"%llu", m.steamPublishedFileId];
    if (self.game.installed[key]) [self showActionsForMod:m sourceView:b]; else [self install:m];
}

- (void)showDescription:(LCMHNexusModItem *)m {
    NSString *desc = m.summary.length ? m.summary : @"No description.";
    if (desc.length > 1500) desc = [[desc substringToIndex:1500] stringByAppendingString:@"…"];
    [self alert:m.name message:desc];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    if (self.tabControl.selectedSegmentIndex != WHTabInstalled) return nil;
    NSString *folder = self.folders[ip.row];
    __weak typeof(self) ws = self;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete"
                                                                    handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        NSError *err = nil;
        BOOL ok = [WHInstaller deleteModFolder:folder fromGame:ws.game error:&err];
        if (!ok) [ws alert:@"Delete failed" message:err.localizedDescription];
        [ws reloadInstalled];
        done(ok);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

#pragma mark - Actions

- (void)showActionsForMod:(LCMHNexusModItem *)m sourceView:(UIView *)src {
    NSString *key = [NSString stringWithFormat:@"%llu", m.steamPublishedFileId];
    if ([self.busy containsObject:key]) return;
    BOOL installed = self.game.installed[key] != nil;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:m.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:installed ? @"Reinstall / Update" : @"Download & Install" style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *a) { [self install:m]; }]];
    if (installed) {
        [ac addAction:[UIAlertAction actionWithTitle:@"Uninstall" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            NSError *err = nil;
            if (![WHInstaller uninstallFileId:key fromGame:self.game error:&err]) [self alert:@"Uninstall failed" message:err.localizedDescription];
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Details" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self showDescription:m]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Open on Steam" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://steamcommunity.com/sharedfiles/filedetails/?id=%@", key]];
        [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = src ?: self.view;
    ac.popoverPresentationController.sourceRect = src ? src.bounds : self.view.bounds;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)install:(LCMHNexusModItem *)m {
    NSString *key = [NSString stringWithFormat:@"%llu", m.steamPublishedFileId];
    if (!self.game.folderBookmark) {
        [self alert:@"Set the game folder first" message:@"Go back, tap ⓘ next to the game, choose \"Set Game Folder\" and pick the game's folder."];
        return;
    }
    if (m.directDownloadUrl.length == 0 && ![LCMHSteamWorkshopClient sharedClient].isLoggedIn) {
        [self alert:@"Steam login required" message:@"Workshop files for this game come from Steam's content servers, which only send them to an account that owns the game. Tap the person icon to sign in."];
        return;
    }
    LCMHLog(@"[WH] install %@ (%@)", key, m.name);
    [self.busy addObject:key];
    self.progressText[key] = @"Starting…";
    [self.tableView reloadData];
    [UIApplication.sharedApplication setIdleTimerDisabled:YES];

    __weak typeof(self) ws = self;
    [[LCMHSteamWorkshopClient sharedClient] downloadWorkshopItem:m allowAnonymousFallback:YES progress:^(NSString *status, double frac) {
        typeof(self) s = ws; if (!s) return;
        s.progressText[key] = [NSString stringWithFormat:@"%.0f%% %@", frac * 100, status];
        [s refreshRowForKey:key];
    } completion:^(NSURL *url, NSError *error) {
        typeof(self) s = ws;
        if (!url) { [s finishKey:key error:error ?: [NSError errorWithDomain:@"WorkshopHub" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Download failed."}] folder:nil]; return; }
        if (s) { s.progressText[key] = @"Installing…"; [s refreshRowForKey:key]; }
        WHGame *game = s.game;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *err = nil;
            NSString *folder = [WHInstaller installDownloadAtURL:url publishedFileId:m.steamPublishedFileId title:m.name
                                                     timeUpdated:m.updatedAt intoGame:game error:&err];
            dispatch_async(dispatch_get_main_queue(), ^{ [ws finishKey:key error:folder ? nil : err folder:folder]; });
        });
    }];
}

- (void)finishKey:(NSString *)key error:(NSError *)error folder:(NSString *)folder {
    [self.busy removeObject:key];
    [self.progressText removeObjectForKey:key];
    if (self.busy.count == 0) [UIApplication.sharedApplication setIdleTimerDisabled:NO];
    [self.tableView reloadData];
    LCMHLog(@"[WH] finished %@ folder=%@ error=%@", key, folder, error.localizedDescription);
    BOOL quiet = [self.quietKeys containsObject:key];
    [self.quietKeys removeObject:key];
    if (error) { [self alert:quiet ? @"Required mod failed to install" : @"Install failed" message:error.localizedDescription]; return; }
    // Steam installs a mod's "Required items" automatically; do the same.
    __weak typeof(self) ws = self;
    [self fetchRequiredIdsFor:key completion:^(NSArray<NSString *> *req) {
        typeof(self) s = ws; if (!s) return;
        NSArray *missing = [s installMissing:req];
        if (quiet) return;
        NSString *msg = [NSString stringWithFormat:@"Saved to %@.", [s.game.modSubdir stringByAppendingPathComponent:folder]];
        if (missing.count) msg = [msg stringByAppendingFormat:@"\n\nAlso installing %lu required mod(s) it depends on.", (unsigned long)missing.count];
        msg = [msg stringByAppendingString:@"\n\nFully close and reopen the game to load it."];
        [s alert:@"Installed" message:msg];
    }];
}

/// Reads the "Required items" list from the item's Steam Community page.
- (void)fetchRequiredIdsFor:(NSString *)key completion:(void (^)(NSArray<NSString *> *ids))completion {
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://steamcommunity.com/sharedfiles/filedetails/?id=%@", key]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:@"Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        NSMutableArray *ids = [NSMutableArray array];
        NSString *html = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSRange start = html ? [html rangeOfString:@"requiredItemsContainer"] : NSMakeRange(NSNotFound, 0);
        if (start.location != NSNotFound) {
            NSString *seg = [html substringWithRange:NSMakeRange(start.location, MIN((NSUInteger)8000, html.length - start.location))];
            NSRange stop = [seg rangeOfString:@"workshopItemDescription"];
            if (stop.location != NSNotFound) seg = [seg substringToIndex:stop.location];
            NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"filedetails/\\?id=(\\d+)" options:0 error:nil];
            for (NSTextCheckingResult *m in [rx matchesInString:seg options:0 range:NSMakeRange(0, seg.length)]) {
                NSString *rid = [seg substringWithRange:[m rangeAtIndex:1]];
                if (![rid isEqualToString:key] && ![ids containsObject:rid]) [ids addObject:rid];
            }
        }
        LCMHLog(@"[WH] requirements of %@: %@", key, [ids componentsJoinedByString:@","]);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ids); });
    }] resume];
}

/// Starts installing any of `ids` that are not installed or in progress. Returns the ones started.
- (NSArray<NSString *> *)installMissing:(NSArray<NSString *> *)ids {
    NSMutableArray *started = [NSMutableArray array];
    for (NSString *rid in ids) {
        if (self.game.installed[rid] || [self.busy containsObject:rid]) continue;
        [started addObject:rid];
        [self.quietKeys addObject:rid];
        [self.busy addObject:rid];
        __weak typeof(self) ws = self;
        [[LCMHSteamWorkshopClient sharedClient] fetchWorkshopItemDetailsById:(uint64_t)rid.longLongValue targetAdapter:LCMHModAdapterModSubfolder
                                                                  completion:^(LCMHNexusModItem *item, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) s = ws; if (!s) return;
                [s.busy removeObject:rid];
                if (!item) { [s.quietKeys removeObject:rid]; [s alert:@"Required mod not found" message:[NSString stringWithFormat:@"Workshop item %@: %@", rid, error.localizedDescription ?: @"unknown error"]]; return; }
                [s install:item];
            });
        }];
    }
    return started;
}

/// Checks every installed Workshop item and installs whatever it requires.
- (void)fixAllRequirements {
    NSArray *keys = self.game.installed.allKeys;
    if (keys.count == 0) { [self alert:@"Nothing installed" message:nil]; return; }
    __block NSUInteger pending = keys.count;
    NSMutableSet *missing = [NSMutableSet set];
    __weak typeof(self) ws = self;
    for (NSString *k in keys) {
        [self fetchRequiredIdsFor:k completion:^(NSArray<NSString *> *req) {
            typeof(self) s = ws; if (!s) return;
            for (NSString *rid in req) if (!s.game.installed[rid]) [missing addObject:rid];
            if (--pending) return;
            NSArray *started = [s installMissing:missing.allObjects];
            [s alert:@"Requirements" message:started.count
                ? [NSString stringWithFormat:@"Installing %lu missing required mod(s). Restart the game when they finish.", (unsigned long)started.count]
                : @"All installed mods already have their required mods."];
        }];
    }
}

- (void)refreshRowForKey:(NSString *)key {
    for (NSIndexPath *ip in self.tableView.indexPathsForVisibleRows) {
        if (ip.row < (NSInteger)self.mods.count && [[NSString stringWithFormat:@"%llu", self.mods[ip.row].steamPublishedFileId] isEqualToString:key]) {
            [self.tableView cellForRowAtIndexPath:ip].detailTextLabel.text = self.progressText[key];
        }
    }
}

- (void)addById {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Add by ID or link" message:@"Paste a Steam Workshop link or item ID."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"https://steamcommunity.com/sharedfiles/filedetails/?id=…";
        tf.text = UIPasteboard.generalPasteboard.hasURLs ? UIPasteboard.generalPasteboard.URL.absoluteString : nil;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Find" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        uint64_t fid = LCMHSteamExtractPublishedFileIdFromInput(ac.textFields.firstObject.text);
        if (fid == 0) { [self alert:@"Not a Workshop link" message:nil]; return; }
        [[LCMHSteamWorkshopClient sharedClient] fetchWorkshopItemDetailsById:fid targetAdapter:LCMHModAdapterModSubfolder
                                                                  completion:^(LCMHNexusModItem *item, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!item) { [self alert:@"Not found" message:error.localizedDescription]; return; }
                if (item.gameId > 0 && item.gameId != self.game.steamAppId) {
                    [self alert:@"Different game" message:[NSString stringWithFormat:@"That item belongs to Steam app %ld, not %ld.", (long)item.gameId, (long)self.game.steamAppId]];
                    return;
                }
                [self showActionsForMod:item sourceView:nil];
            });
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showSteamAccount {
    LCMHSteamAuthVC *vc = [LCMHSteamAuthVC new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)sb { [sb resignFirstResponder]; [self reloadBrowse]; }
- (void)searchBarTextDidEndEditing:(UISearchBar *)sb { if (sb.text.length == 0) [self reloadBrowse]; }

- (void)alert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.presentedViewController ?: self;
    if (top.isBeingDismissed) top = self;
    [top presentViewController:ac animated:YES completion:nil];
}
@end
