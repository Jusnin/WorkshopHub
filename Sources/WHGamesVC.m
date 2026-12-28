#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "WHGameStore.h"
#import "WHWorkshopVC.h"
#import "WHAddGameVC.h"
#import "WHGameDetector.h"
#import "LCMHSteamWorkshopClient.h"
#import "LCMHSteamAuthVC.h"
#import "LCMHCommon.h"

@interface WHGamesVC : UITableViewController <UIDocumentPickerDelegate>
@property (nonatomic, strong, nullable) WHGame *pickingFor;
@end

@implementation WHGamesVC

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Workshop Hub";
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addGame)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle"]
                                                                            style:UIBarButtonItemStylePlain target:self action:@selector(showSteam)];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return s == 0 ? 1 : (NSInteger)WHGameStore.shared.games.count; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Steam" : @"Games"; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Workshop downloads need a Steam account that owns the game.";
    return @"Tap + and pick a game's folder. The game must show its folder in the Files app and be able to load mods.";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (ip.section == 0) {
        LCMHSteamAccountInfo *acc = [LCMHSteamWorkshopClient sharedClient].currentAccount;
        BOOL inn = [LCMHSteamWorkshopClient sharedClient].isLoggedIn;
        cell.textLabel.text = inn ? (acc.accountName.length ? acc.accountName : @"Signed in") : @"Sign in to Steam";
        cell.detailTextLabel.text = inn ? @"Signed in" : @"QR code, Steam app approval, or password + Steam Guard";
        cell.imageView.image = [UIImage systemImageNamed:inn ? @"checkmark.seal.fill" : @"person.crop.circle.badge.plus"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    WHGame *g = WHGameStore.shared.games[ip.row];
    cell.textLabel.text = g.name;
    NSString *folder = g.folderBookmark ? [NSString stringWithFormat:@"📁 %@ · Tap to browse Workshop", g.folderDisplayName ?: @"(folder)"] : @"⚠️ Tap to set the game folder";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"AppID %ld · %lu installed · %@", (long)g.steamAppId, (unsigned long)g.installed.count, folder];
    cell.detailTextLabel.numberOfLines = 2;
    cell.imageView.image = [UIImage systemImageNamed:@"gamecontroller.fill"];
    cell.accessoryType = UITableViewCellAccessoryDetailDisclosureButton;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) { [self showSteam]; return; }
    WHGame *g = WHGameStore.shared.games[ip.row];
    if (!g.folderBookmark) { [self pickFolderFor:g]; return; }
    [self.navigationController pushViewController:[[WHWorkshopVC alloc] initWithGame:g] animated:YES];
}

- (void)tableView:(UITableView *)tv accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)ip {
    WHGame *g = WHGameStore.shared.games[ip.row];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:g.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"Set Game Folder" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self pickFolderFor:g]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Edit Name / AppID / Mod Subfolder" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self edit:g]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Remove Game" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [WHGameStore.shared removeGame:g]; [self.tableView reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
    ac.popoverPresentationController.sourceView = cell ?: self.view;
    ac.popoverPresentationController.sourceRect = cell ? cell.bounds : self.view.bounds;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showSteam {
    LCMHSteamAuthVC *vc = [LCMHSteamAuthVC new];
    __weak typeof(self) ws = self;
    vc.onAuthStateChanged = ^(LCMHSteamAccountInfo *acc) { dispatch_async(dispatch_get_main_queue(), ^{ [ws.tableView reloadData]; }); };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)addGame { [self pickFolderFor:nil]; }

- (void)edit:(WHGame *)g {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Edit Game"
                                                                message:@"Steam AppID is the number in the game's Steam store link (store.steampowered.com/app/<AppID>). Mod subfolder is relative to the folder you pick."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Name"; tf.text = g.name; }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Steam AppID"; tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = g.steamAppId > 0 ? [NSString stringWithFormat:@"%ld", (long)g.steamAppId] : nil;
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Mod subfolder (e.g. mods)"; tf.text = g.modSubdir; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = [ac.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSInteger appId = ac.textFields[1].text.integerValue;
        NSString *sub = [ac.textFields[2].text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/ "]];
        if (appId <= 0 || [sub containsString:@".."]) return;
        g.name = name.length ? name : [NSString stringWithFormat:@"App %ld", (long)appId];
        g.steamAppId = appId;
        g.modSubdir = sub ?: @"";
        [WHGameStore.shared save];
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

/// g == nil adds a new game from the picked folder.
- (void)pickFolderFor:(nullable WHGame *)g {
    self.pickingFor = g;
    NSString *device = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? @"On My iPad" : @"On My iPhone";
    UIAlertController *hint = [UIAlertController alertControllerWithTitle:@"Pick the game's folder"
                                                                  message:[NSString stringWithFormat:@"Go to %@, select the game's folder, then tap Open.\n\nIf the game isn't listed there, iOS doesn't let other apps add files to it.", device]
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [hint addAction:[UIAlertAction actionWithTitle:@"Choose…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder]];
        p.delegate = self;
        p.allowsMultipleSelection = NO;
        [self presentViewController:p animated:YES completion:nil];
    }]];
    [hint addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:hint animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    WHGame *g = self.pickingFor; self.pickingFor = nil;
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL ok = [url startAccessingSecurityScopedResource];
    NSError *err = nil;
    NSData *bm = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&err];
    if (ok) [url stopAccessingSecurityScopedResource];
    if (!bm) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Couldn't save folder access" message:err.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    if (!g) {
        WHAddGameVC *add = [[WHAddGameVC alloc] initWithFolder:url bookmark:bm onDone:^(WHGame *game) {
            [WHGameStore.shared addGame:game];
            [self.tableView reloadData];
            [self.navigationController pushViewController:[[WHWorkshopVC alloc] initWithGame:game] animated:YES];
        }];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:add];
        nav.modalPresentationStyle = UIModalPresentationFormSheet;
        [self presentViewController:nav animated:YES completion:nil];
        return;
    }
    g.folderBookmark = bm;
    g.folderDisplayName = [WHGameDetector displayNameForFolder:url] ?: g.name;
    [WHGameStore.shared save];
    [self.tableView reloadData];
    LCMHLog(@"[WH] folder set for %@: %@", g.name, url.path);
    // Go straight to the Workshop once the folder is set.
    [self.navigationController pushViewController:[[WHWorkshopVC alloc] initWithGame:g] animated:YES];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker { self.pickingFor = nil; }
@end

#pragma mark - App delegate / entry

@interface WHAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation WHAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts { return YES; }
- (UISceneConfiguration *)application:(UIApplication *)app configurationForConnectingSceneSession:(UISceneSession *)session
                              options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role];
    c.delegateClass = NSClassFromString(@"WHSceneDelegate");
    return c;
}
@end

@interface WHSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation WHSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[WHGamesVC new]];
    [self.window makeKeyAndVisible];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(WHAppDelegate.class));
    }
}
