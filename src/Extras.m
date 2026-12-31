#import "Extras.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <limits.h>
#import <math.h>
#import <spawn.h>
#import <stdlib.h>
#import <sys/stat.h>

extern char **environ;

@interface NSObject (I20Applications)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
+ (id)sharedInstance;
- (id)applicationWithBundleIdentifier:(NSString *)identifier;
- (NSURL *)dataContainerURL;
- (BOOL)isDeletable;
- (BOOL)isPlaceholder;
- (NSString *)displayName;
- (NSNumber *)badgeValue;
- (void)setBadgeValue:(NSNumber *)value;
- (id)icon;
- (NSString *)applicationBundleID;
- (NSString *)leafIdentifier;
- (void)_updateLabel;
- (UIViewController *)_viewControllerForAncestor;
- (UIView *)stackDimmingOverlayView;
- (UIView *)viewForPreview;
- (void)turnOnScreenFullyWithBacklightSource:(NSInteger)source;
- (void)resetIdleTimer;
- (void)setBackNavigationEntry:(id)entry;
+ (id)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
+ (BOOL)demoteAppToPlaceholderWithBundleID:(NSString *)identifier forReason:(NSUInteger)reason
    waitForDeletion:(BOOL)wait error:(NSError **)error;
+ (BOOL)demoteAppToPlaceholderWithBundleID:(NSString *)identifier forReason:(NSUInteger)reason error:(NSError **)error;
@end

@interface SBSApplicationShortcutItem : NSObject
@property(nonatomic, copy) NSString *type;
@property(nonatomic, copy) NSString *localizedTitle;
@end

static BOOL noDimming;
static BOOL notifHideBlur;
static BOOL notifHideIcon;
static BOOL notifCircleIcon;
static CGFloat notifIconRadius = -1;
static double notifAutoHideSeconds;
static BOOL notifAutoClearRead;
static BOOL notifHideTextLocked;
static NSDictionary<NSString *, NSDictionary *> *notifAppOverrides;
static NSString *lastAutoClearBundle;
static char autoHideTokenKey;
static BOOL appActions;
static BOOL hideHomeBar;
static BOOL hideBreadcrumbs;
static BOOL transparentFolders;
static BOOL doubleTapWake;
static BOOL disableTodayView;
static BOOL disableAppLibrary;
static BOOL hideAppLabels;
static BOOL hidePageDots;
static BOOL hideDockBg;
static BOOL hideDock;
static BOOL hideBadges;
static BOOL disableSpotlight;
static BOOL hideUnlockPrompt;
static NSDictionary<NSString *, NSString *> *appNames;
static NSHashTable<UIView *> *trackedIconViews;
static NSMapTable<UIView *, NSNumber *> *savedLabelHidden;
static NSHashTable<UIView *> *trackedFolderViews;
static NSMapTable<UIView *, NSNumber *> *savedPageControlHidden;
static NSHashTable<UIView *> *trackedRootFolderViews;
static NSMapTable<UIView *, NSNumber *> *savedSearchHidden;
static NSHashTable<UIView *> *callToActionViews;
static NSMapTable<UIView *, NSNumber *> *savedCallToActionHidden;
static NSHashTable<UIView *> *dockViews;
static NSMapTable<UIView *, NSNumber *> *savedDockAlpha;
static NSMapTable<UIView *, NSNumber *> *savedDockViewAlpha;
static NSHashTable<UIView *> *badgeViews;
static NSMapTable<UIView *, NSNumber *> *savedBadgeHidden;
static NSMapTable<UIView *, NSNumber *> *dimmingViews;
static NSHashTable<UIView *> *notifications;
static NSHashTable<UIView *> *notifContentViews;
static NSHashTable *notifListControllers;
static NSMapTable<UIView *, NSArray *> *savedMaterialState;
static NSMapTable<UIView *, NSDictionary *> *savedIconState;
static NSMapTable<UIView *, NSNumber *> *savedBadgedCornerRadius;
static NSMapTable<UIView *, NSArray<NSNumber *> *> *savedBadgedState;
static NSMapTable<UIView *, NSString *> *savedPrivacyText;
static NSMapTable<UIView *, NSAttributedString *> *savedPrivacyAttr;
static NSHashTable<UIView *> *homeBarViews;
static NSMapTable<UIView *, NSNumber *> *savedHomeBarAlpha;
static NSHashTable<UIView *> *folderViews;
static NSMapTable<UIView *, NSNumber *> *savedFolderHidden;
static NSMapTable<UIView *, UIColor *> *savedFolderBgColors;
static NSHashTable<UITapGestureRecognizer *> *wakeRecognizers;
static NSString *const manageShortcut = @"com.meow.ios20ss.manage-storage";
static NSString *const managementErrorDomain = @"com.meow.ios20ss.app-management";
static NSString *const appDataParent = @"/private/var/mobile/Containers/Data/Application";

static NSError *operationError(NSString *message) {
    return [NSError errorWithDomain:managementErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}

static id appProxy(NSString *identifier) {
    if (!identifier.length) return nil;
    return [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:identifier];
}

static id sbApplication(NSString *identifier) {
    id controller = [NSClassFromString(@"SBApplicationController") sharedInstance];
    return [controller applicationWithBundleIdentifier:identifier];
}

static NSString *canonicalPath(NSURL *url) {
    if (!url.isFileURL) return nil;
    char resolved[PATH_MAX];
    if (!realpath(url.fileSystemRepresentation, resolved)) return nil;
    return [NSFileManager.defaultManager stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
}

static Class folderBgClassCached;
static Class folderIconClassCached;
static Ivar ivarIconBg;
static Ivar ivarFolderBlur;
static Ivar ivarFolderBg;
static Ivar ivarFolderVignette;
static Ivar ivarDockBg;
static Ivar ivarDockBgImage;
static Ivar ivarNotifSecondary;
static Ivar ivarNotifBadged;
static Ivar ivarBadgedIconView;
static Ivar ivarNotifPrimary;
static Ivar ivarNotifFooter;

static NSURL *privateContainer(id proxy) {
    if (![proxy respondsToSelector:@selector(dataContainerURL)]) return nil;
    NSURL *url = [proxy dataContainerURL];
    if (!url.isFileURL) return nil;
    NSString *path = canonicalPath(url);
    NSString *parent = path.stringByDeletingLastPathComponent;
    NSString *leaf = path.lastPathComponent;
    if (![parent isEqualToString:appDataParent] || leaf.length != 36 || ![[NSUUID alloc] initWithUUIDString:leaf]) return nil;
    struct stat status;
    if (lstat(path.fileSystemRepresentation, &status) || !S_ISDIR(status.st_mode)) return nil;
    return [NSURL fileURLWithPath:path isDirectory:YES];
}

static BOOL deletable(id proxy) {
    return [proxy respondsToSelector:@selector(isDeletable)] && [proxy isDeletable];
}

static BOOL canOffload(id proxy) {
    Class installer = NSClassFromString(@"IXAppInstallCoordinator");
    BOOL supported = [installer respondsToSelector:@selector(demoteAppToPlaceholderWithBundleID:forReason:waitForDeletion:error:)] ||
        [installer respondsToSelector:@selector(demoteAppToPlaceholderWithBundleID:forReason:error:)];
    return supported && deletable(proxy) &&
        (![proxy respondsToSelector:@selector(isPlaceholder)] || ![proxy isPlaceholder]);
}

static NSArray<NSString *> *managedPaths(BOOL cacheOnly) {
    return cacheOnly ? @[@"Library/Caches", @"tmp"] : @[@"Documents", @"Library", @"tmp"];
}

static BOOL isSafeDirectory(NSURL *url) {
    NSString *path = url.path;
    if (![canonicalPath(url) isEqualToString:path]) return NO;
    struct stat status;
    return lstat(path.fileSystemRepresentation, &status) == 0 && S_ISDIR(status.st_mode);
}

static NSDictionary *storageSizes(NSURL *root) {
    if (!root) return nil;
    unsigned long long dataBytes = 0, cacheBytes = 0;
    BOOL complete = YES;
    NSString *base = [root.path stringByAppendingString:@"/"];
    NSArray *keys = @[NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey, NSURLTotalFileAllocatedSizeKey, NSURLFileAllocatedSizeKey];
    for (NSString *name in managedPaths(NO)) {
        NSURL *directory = [root URLByAppendingPathComponent:name isDirectory:YES];
        if (!isSafeDirectory(directory)) continue;
        __block BOOL readable = YES;
        NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:directory
            includingPropertiesForKeys:keys options:0 errorHandler:^BOOL(__unused NSURL *url, __unused NSError *error) {
                readable = NO;
                return YES;
            }];
        for (NSURL *entry in entries) {
            NSDictionary *resources = [entry resourceValuesForKeys:keys error:nil];
            if ([resources[NSURLIsSymbolicLinkKey] boolValue]) {
                [entries skipDescendants];
                continue;
            }
            if (!resources) { readable = NO; continue; }
            if (![resources[NSURLIsRegularFileKey] boolValue]) continue;
            NSNumber *size = resources[NSURLTotalFileAllocatedSizeKey] ?: resources[NSURLFileAllocatedSizeKey];
            if (!size) { readable = NO; continue; }
            NSString *path = entry.path;
            if ([path hasPrefix:[base stringByAppendingString:@"Library/Caches/"]] ||
                [path hasPrefix:[base stringByAppendingString:@"tmp/"]]) cacheBytes += size.unsignedLongLongValue;
            else dataBytes += size.unsignedLongLongValue;
        }
        complete &= readable && entries != nil;
    }
    return @{@"Data":@(dataBytes), @"Cache":@(cacheBytes), @"Complete":@(complete)};
}

typedef void *(*TerminateFn)(CFAllocatorRef, CFStringRef, uint64_t, CFErrorRef *);
typedef void (*ReleaseTerminationFn)(void *);
typedef int (*LaunchAppFn)(CFStringRef, BOOL);
static TerminateFn terminateApplication;
static ReleaseTerminationFn releaseTermination;
static LaunchAppFn launchApplication;

static NSError *wipe(NSString *identifier, NSURL *expectedRoot, BOOL cacheOnly) {
    if (!terminateApplication || !releaseTermination) return operationError(@"iOS cannot safely stop this app.");
    id proxy = appProxy(identifier);
    if (!deletable(proxy) || ![privateContainer(proxy) isEqual:expectedRoot]) {
        return operationError(@"The app container changed. Please reopen this menu.");
    }
    CFErrorRef underlying = NULL;
    void *assertion = terminateApplication(NULL, (__bridge CFStringRef)identifier, 1, &underlying);
    NSError *terminationError = CFBridgingRelease(underlying);
    if (!assertion) return terminationError ?: operationError(@"Failed to stop the app.");
    NSError *failure = nil;
    NSFileManager *files = NSFileManager.defaultManager;
    if (![privateContainer(appProxy(identifier)) isEqual:expectedRoot]) {
        failure = operationError(@"The app container changed.");
    }
    for (NSString *path in failure ? @[] : managedPaths(cacheOnly)) {
        NSURL *directory = [expectedRoot URLByAppendingPathComponent:path isDirectory:YES];
        if (!isSafeDirectory(directory)) continue;
        NSError *readingError = nil;
        NSArray<NSURL *> *children = [files contentsOfDirectoryAtURL:directory includingPropertiesForKeys:nil options:0 error:&readingError];
        if (!failure && readingError) failure = readingError;
        for (NSURL *child in children) {
            BOOL library = [path isEqualToString:@"Library"];
            BOOL keepDirectory = library && [@[@"Caches", @"Preferences"] containsObject:child.lastPathComponent] && isSafeDirectory(child);
            NSError *error = nil;
            if (keepDirectory) {
                NSArray<NSURL *> *contents = [files contentsOfDirectoryAtURL:child includingPropertiesForKeys:nil options:0 error:&error];
                if (!failure && error) failure = error;
                for (NSURL *file in contents) {
                    error = nil;
                    if (![files removeItemAtURL:file error:&error] && !failure) failure = error;
                }
            } else if (![files removeItemAtURL:child error:&error] && !failure) {
                failure = error;
            }
        }
    }
    releaseTermination(assertion);
    return failure;
}

static BOOL relaunchApp(NSString *identifier) {
    if (!identifier.length || [identifier isEqualToString:@"com.apple.springboard"]) return NO;
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    SEL defaultSel = @selector(defaultWorkspace);
    SEL openSel = @selector(openApplicationWithBundleID:);
    if (wsClass && [wsClass respondsToSelector:defaultSel]) {
        id ws = ((id (*)(id, SEL))objc_msgSend)(wsClass, defaultSel);
        if (ws && [ws respondsToSelector:openSel]) {
            if (((BOOL (*)(id, SEL, NSString *))objc_msgSend)(ws, openSel, identifier)) return YES;
        }
    }
    if (launchApplication) {
        return launchApplication((__bridge CFStringRef)identifier, NO) == 0;
    }
    return NO;
}

static void coldStart(NSString *identifier, NSURL *expectedRoot, void (^completion)(NSError *error)) {
    if (!identifier.length || [identifier isEqualToString:@"com.apple.springboard"]) {
        if (completion) completion(operationError(@"Cannot cold-start SpringBoard."));
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSError *error = wipe(identifier, expectedRoot, YES);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (!error) relaunchApp(identifier);
            if (completion) completion(error);
        });
    });
}

static void coldStartRequested(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *reqPath = @"/var/mobile/Library/Application Support/iOs20sS/coldstart.txt";
        NSString *bid = [[NSString stringWithContentsOfFile:reqPath encoding:NSUTF8StringEncoding error:nil]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [NSFileManager.defaultManager removeItemAtPath:reqPath error:nil];
        if (!bid.length || [bid isEqualToString:@"com.apple.springboard"]) return;
        id proxy = appProxy(bid);
        NSURL *root = privateContainer(proxy);
        if (!root || !deletable(proxy)) return;
        coldStart(bid, root, nil);
    });
}

static NSError *offload(NSString *identifier, NSURL *root) {
    id proxy = appProxy(identifier);
    if (!canOffload(proxy) || ![privateContainer(proxy) isEqual:root]) return operationError(@"iOS cannot offload this app.");
    Class cls = NSClassFromString(@"IXAppInstallCoordinator");
    NSError *error = nil;
    BOOL accepted = NO;
    if ([cls respondsToSelector:@selector(demoteAppToPlaceholderWithBundleID:forReason:waitForDeletion:error:)]) {
        accepted = [cls demoteAppToPlaceholderWithBundleID:identifier forReason:1 waitForDeletion:YES error:&error];
    } else if ([cls respondsToSelector:@selector(demoteAppToPlaceholderWithBundleID:forReason:error:)]) {
        accepted = [cls demoteAppToPlaceholderWithBundleID:identifier forReason:1 error:&error];
    }
    return accepted ? nil : error ?: operationError(@"System app offloading is unavailable.");
}

@interface I20AppStorageController : UITableViewController
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic) NSURL *container;
@property(nonatomic) NSDictionary *sizes;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL sizeLoading;
@end

@implementation I20AppStorageController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(closePanel)];
    self.title = [sbApplication(self.identifier) displayName] ?: self.identifier;
    [self reloadStorage];
}

- (void)closePanel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)reloadStorage {
    NSURL *root = self.container;
    if (!root) return;
    self.sizeLoading = YES;
    [self.tableView reloadData];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSDictionary *sizes = storageSizes(root);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.sizes = sizes;
            self.sizeLoading = NO;
            [self.tableView reloadData];
        });
    });
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return 3; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 2 ? 5 : 2;
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"Badge", @"Storage", @"Manage"][section];
}

- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return @"File sizes inside the app's private container.";
    if (section == 2) return @"Offloading keeps the app's documents and data.";
    return nil;
}

- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    BOOL available = NO;
    if (path.section == 0) {
        id app = sbApplication(self.identifier);
        available = [app respondsToSelector:@selector(setBadgeValue:)];
        cell.textLabel.text = path.row == 0 ? @"Set Number" : @"Clear Badge";
        if (path.row == 0 && available) {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld", (long)[[app badgeValue] integerValue]];
        }
    } else if (path.section == 1) {
        cell.textLabel.text = path.row == 0 ? @"Data" : @"Cache & Temp Files";
        NSNumber *bytes = self.sizes[path.row == 0 ? @"Data" : @"Cache"];
        cell.detailTextLabel.text = self.sizeLoading ? @"…" : bytes
            ? [NSByteCountFormatter stringFromByteCount:bytes.longLongValue countStyle:NSByteCountFormatterCountStyleFile] : @"Unavailable";
        if (bytes && ![self.sizes[@"Complete"] boolValue] && !self.sizeLoading) {
            cell.detailTextLabel.text = [@"≥ " stringByAppendingString:cell.detailTextLabel.text];
        }
    } else {
        cell.textLabel.text = @[@"Cold Start", @"Rename Icon", @"Clear Cache", @"Clear Data", @"Offload App"][path.row];
        if (path.row == 0) {
            available = self.container && !self.sizeLoading && terminateApplication && releaseTermination &&
                ![self.identifier isEqualToString:@"com.apple.springboard"];
            cell.textLabel.textColor = available ? self.view.tintColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.text = @"Kill · Cache · Launch";
        } else if (path.row == 1) {
            available = self.identifier.length > 0;
            cell.textLabel.textColor = available ? self.view.tintColor : UIColor.secondaryLabelColor;
            NSString *custom = appNames[self.identifier];
            cell.detailTextLabel.text = custom.length ? custom : @"Default";
        } else {
            NSInteger op = path.row - 2;
            available = self.container && !self.sizeLoading && (op < 2
                ? terminateApplication && releaseTermination : canOffload(appProxy(self.identifier)));
            cell.textLabel.textColor = available ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
        }
    }
    if (available && !self.busy) cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    else if (path.section != 1) cell.textLabel.enabled = NO;
    return cell;
}

- (void)showError:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"iOs20sS" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setBadge:(NSInteger)value {
    id application = sbApplication(self.identifier);
    if (![application respondsToSelector:@selector(setBadgeValue:)]) return;
    [application setBadgeValue:@(value)];
    [self.tableView reloadData];
}

- (void)promptBadge {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Badge" message:@"Enter a number from 0 to 99999."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.text = [NSString stringWithFormat:@"%ld", (long)[[sbApplication(self.identifier) badgeValue] integerValue]];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSScanner *scanner = [NSScanner scannerWithString:weakAlert.textFields.firstObject.text ?: @""];
        NSInteger count;
        if ([scanner scanInteger:&count] && scanner.isAtEnd && count >= 0 && count <= 99999) [self setBadge:count];
        else dispatch_async(dispatch_get_main_queue(), ^{ [self showError:@"Enter a number from 0 to 99999."]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmOperation:(NSInteger)row {
    NSArray *titles = @[@"Clear Cache?", @"Clear Data?", @"Offload App?"];
    NSArray *messages = @[@"Cached and temporary files will be deleted.", @"Local documents, preferences, and cache will be deleted. This cannot be undone.",
        @"iOS will remove the app binary while keeping its documents and data. You can reinstall it from the App Store or original IPA."];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:titles[row] message:messages[row]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:row == 2 ? @"Offload" : @"Clear" style:UIAlertActionStyleDestructive
        handler:^(__unused UIAlertAction *action) {
            self.busy = YES;
            self.modalInPresentation = YES;
            self.navigationItem.rightBarButtonItem.enabled = NO;
            [self.tableView reloadData];
            NSString *identifier = self.identifier;
            NSURL *root = self.container;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSError *error = row == 2 ? offload(identifier, root) : wipe(identifier, root, row == 0);
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.busy = NO;
                    self.modalInPresentation = NO;
                    self.navigationItem.rightBarButtonItem.enabled = YES;
                    [self reloadStorage];
                    if (error) [self showError:error.localizedDescription];
                    else if (row == 2) [self closePanel];
                });
            });
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptRename {
    NSString *identifier = self.identifier;
    if (!identifier.length) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Rename Icon"
        message:@"Enter a custom Home Screen name, or leave empty to restore the default."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = appNames[identifier] ?: @"";
        field.placeholder = @"Default Name";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *path = @"/var/mobile/Library/Preferences/com.meow.ios20ss.plist";
        NSMutableDictionary *prefs = [[NSDictionary dictionaryWithContentsOfFile:path] mutableCopy] ?: [NSMutableDictionary dictionary];
        NSMutableDictionary *names = [prefs[@"AppNames"] isKindOfClass:NSDictionary.class]
            ? [prefs[@"AppNames"] mutableCopy] : [NSMutableDictionary dictionary];
        NSString *raw = [weakAlert.textFields.firstObject.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (raw.length) names[identifier] = raw;
        else [names removeObjectForKey:identifier];
        if (names.count) prefs[@"AppNames"] = names;
        else [prefs removeObjectForKey:@"AppNames"];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        if (data && [data writeToFile:path atomically:YES]) {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                CFSTR("com.meow.ios20ss.settings-changed"), NULL, NULL, true);
            [self.tableView reloadData];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)runColdStart {
    self.busy = YES;
    self.modalInPresentation = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    [self.tableView reloadData];
    coldStart(self.identifier, self.container, ^(NSError *error) {
        self.busy = NO;
        self.modalInPresentation = NO;
        self.navigationItem.rightBarButtonItem.enabled = YES;
        if (error) {
            [self reloadStorage];
            [self showError:error.localizedDescription];
        } else {
            [self closePanel];
        }
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    BOOL active = [tableView cellForRowAtIndexPath:path].selectionStyle != UITableViewCellSelectionStyleNone;
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (!active || self.busy) return;
    if (path.section == 0) {
        if (path.row == 0) [self promptBadge];
        else [self setBadge:0];
    } else if (path.section == 2) {
        if (path.row == 0) [self runColdStart];
        else if (path.row == 1) [self promptRename];
        else [self confirmOperation:path.row - 2];
    }
}

@end

static void (*originalSetShortcuts)(UIView *, SEL, NSArray *);
static void (*originalActivate)(Class, SEL, SBSApplicationShortcutItem *, NSString *, UIView *);
static NSUInteger (*originalSection)(SBSApplicationShortcutItem *, SEL);

static Class shortcutItemClass;
static SEL selBackgroundMaterial;
static SEL selNotificationContentView;

static void setShortcuts(UIView *view, SEL selector, NSArray *items) {
    [trackedIconViews addObject:view];
    if (appActions && [view respondsToSelector:@selector(icon)]) {
        id icon = [view icon];
        NSString *identifier = [icon respondsToSelector:@selector(applicationBundleID)] ? [icon applicationBundleID] : nil;
        id proxy = appProxy(identifier);
        if (identifier.length && shortcutItemClass && deletable(proxy) && privateContainer(proxy)) {
            NSMutableArray *actions = items ? [items mutableCopy] : [NSMutableArray array];
            for (SBSApplicationShortcutItem *item in actions) {
                if ([[item type] isEqualToString:manageShortcut]) {
                    originalSetShortcuts(view, selector, items);
                    return;
                }
            }
            SBSApplicationShortcutItem *action = [[shortcutItemClass alloc] init];
            [action setType:manageShortcut];
            [action setLocalizedTitle:@"iOs20sS · Storage"];
            [actions insertObject:action atIndex:0];
            items = actions;
        }
    }
    originalSetShortcuts(view, selector, items);
}

static NSUInteger shortcutSection(SBSApplicationShortcutItem *item, SEL selector) {
    return [[item type] isEqualToString:manageShortcut] ? 2 : originalSection(item, selector);
}

static void activateShortcut(Class cls, SEL selector, SBSApplicationShortcutItem *item, NSString *identifier, UIView *iconView) {
    if (![[item type] isEqualToString:manageShortcut]) {
        originalActivate(cls, selector, item, identifier, iconView);
        return;
    }
    id proxy = appProxy(identifier);
    NSURL *root = privateContainer(proxy);
    if (!appActions || !root || !deletable(proxy)) return;
    UIViewController *presenter = [iconView respondsToSelector:@selector(_viewControllerForAncestor)]
        ? [iconView _viewControllerForAncestor] : iconView.window.rootViewController;
    if (!presenter) presenter = iconView.window.rootViewController;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!presenter.viewIfLoaded.window || presenter.presentedViewController) return;
        I20AppStorageController *panel = [[I20AppStorageController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        panel.identifier = identifier;
        panel.container = root;
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:panel];
        [presenter presentViewController:navigation animated:YES completion:nil];
    });
}

static void (*originalNotificationLayout)(UIViewController *, SEL);
static void (*originalContentLayout)(UIView *, SEL);

static id valueForKeyOrIvar(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    if ([obj respondsToSelector:NSSelectorFromString(key)]) {
        return [obj valueForKey:key];
    }
    char ivarName[96];
    ivarName[0] = '_';
    if (![key getCString:ivarName + 1 maxLength:sizeof(ivarName) - 1 encoding:NSUTF8StringEncoding]) return nil;
    Ivar ivar = class_getInstanceVariable([obj class], ivarName);
    if (!ivar) ivar = class_getInstanceVariable([obj class], ivarName + 1);
    return ivar ? object_getIvar(obj, ivar) : nil;
}

static UIView *dimmingOverlay(UIView *view) {
    if ([view respondsToSelector:@selector(stackDimmingOverlayView)]) return [view stackDimmingOverlayView];
    Ivar ivar = class_getInstanceVariable(view.class, "_stackDimmingOverlayView");
    id overlay = ivar ? object_getIvar(view, ivar) : nil;
    return [overlay isKindOfClass:UIView.class] ? overlay : nil;
}

static void hideDimming(UIView *view) {
    UIView *overlay = dimmingOverlay(view);
    if (!overlay) return;
    if (![dimmingViews objectForKey:overlay]) [dimmingViews setObject:@(overlay.hidden) forKey:overlay];
    overlay.hidden = YES;
}

static void applyNotifBlur(UIView *view) {
    id matObj = (selBackgroundMaterial && [view respondsToSelector:selBackgroundMaterial])
        ? ((id (*)(id, SEL))objc_msgSend)(view, selBackgroundMaterial)
        : valueForKeyOrIvar(view, @"backgroundMaterialView");
    if (![matObj isKindOfClass:UIView.class]) return;
    UIView *material = (UIView *)matObj;
    if (notifHideBlur) {
        if (![savedMaterialState objectForKey:material]) {
            [savedMaterialState setObject:@[@(material.hidden), @(material.alpha)] forKey:material];
        }
        material.hidden = YES;
        material.alpha = 0.0;
    } else {
        NSArray *saved = [savedMaterialState objectForKey:material];
        if (saved.count == 2) {
            material.hidden = [saved[0] boolValue];
            material.alpha = [saved[1] doubleValue];
            [savedMaterialState removeObjectForKey:material];
        }
    }
}

static void applyNotifIconShape(UIView *iconView) {
    if (!iconView) return;
    BOOL customShape = notifCircleIcon || notifIconRadius >= 0;
    if (customShape) {
        if (![savedIconState objectForKey:iconView]) {
            NSMutableDictionary *orig = [NSMutableDictionary dictionary];
            orig[@"radius"] = @(iconView.layer.cornerRadius);
            orig[@"clips"] = @(iconView.clipsToBounds);
            if (iconView.layer.cornerCurve) orig[@"curve"] = iconView.layer.cornerCurve;
            if (iconView.layer.mask) orig[@"mask"] = iconView.layer.mask;
            [savedIconState setObject:orig forKey:iconView];
        }
        iconView.clipsToBounds = YES;
        iconView.layer.mask = nil;
        if (notifCircleIcon) {
            CGFloat side = MIN(iconView.bounds.size.width, iconView.bounds.size.height);
            iconView.layer.cornerCurve = kCACornerCurveCircular;
            iconView.layer.cornerRadius = side > 0 ? side / 2.0 : 0.0;
        } else {
            iconView.layer.cornerCurve = kCACornerCurveContinuous;
            iconView.layer.cornerRadius = notifIconRadius;
        }
    } else {
        NSDictionary *orig = [savedIconState objectForKey:iconView];
        if (orig) {
            iconView.layer.cornerRadius = [orig[@"radius"] doubleValue];
            iconView.clipsToBounds = [orig[@"clips"] boolValue];
            if (orig[@"curve"]) iconView.layer.cornerCurve = orig[@"curve"];
            iconView.layer.mask = orig[@"mask"];
            [savedIconState removeObjectForKey:iconView];
        }
    }
}

static BOOL isDeviceLocked(void) {
    static Class aggClass;
    static SEL hasSel;
    static Class mgrClass;
    static SEL uiLockedSel;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        aggClass = NSClassFromString(@"SBLockStateAggregator");
        hasSel = NSSelectorFromString(@"hasAnyLockState");
        mgrClass = NSClassFromString(@"SBLockScreenManager");
        uiLockedSel = NSSelectorFromString(@"isUILocked");
    });
    if (aggClass && [aggClass respondsToSelector:@selector(sharedInstance)]) {
        id agg = ((id (*)(id, SEL))objc_msgSend)(aggClass, @selector(sharedInstance));
        if (agg && [agg respondsToSelector:hasSel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(agg, hasSel);
        }
    }
    if (mgrClass && [mgrClass respondsToSelector:@selector(sharedInstance)]) {
        id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrClass, @selector(sharedInstance));
        if (mgr && [mgr respondsToSelector:uiLockedSel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(mgr, uiLockedSel);
        }
    }
    return NO;
}

static BOOL isDigitsOnly(NSString *part) {
    if (!part.length || part.length > 2) return NO;
    for (NSUInteger i = 0; i < part.length; i++) {
        unichar c = [part characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

static NSInteger minutesFromHHMM(NSString *str, NSInteger fallback) {
    if (![str isKindOfClass:NSString.class]) return fallback;
    NSArray<NSString *> *parts = [str componentsSeparatedByString:@":"];
    if (parts.count != 2 || !isDigitsOnly(parts[0]) || !isDigitsOnly(parts[1])) return fallback;
    NSInteger h = parts[0].integerValue;
    NSInteger m = parts[1].integerValue;
    if (h < 0 || h > 23 || m < 0 || m > 59) return fallback;
    return h * 60 + m;
}

static BOOL isNowInRange(NSInteger startMin, NSInteger endMin) {
    NSDateComponents *comps = [NSCalendar.currentCalendar components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:NSDate.date];
    NSInteger nowMin = comps.hour * 60 + comps.minute;
    if (startMin == endMin) return YES;
    if (startMin < endMin) return nowMin >= startMin && nowMin < endMin;
    return nowMin >= startMin || nowMin < endMin;
}

static NSDictionary<NSString *, NSDictionary *> *parsedNotifRules;

static void rebuildNotifRules(NSDictionary *overrides) {
    if (![overrides isKindOfClass:NSDictionary.class] || overrides.count == 0) {
        parsedNotifRules = @{};
        return;
    }
    NSMutableDictionary<NSString *, NSDictionary *> *rules = [NSMutableDictionary dictionaryWithCapacity:overrides.count];
    for (NSString *bid in overrides) {
        NSDictionary *raw = overrides[bid];
        if (![raw isKindOfClass:NSDictionary.class]) continue;
        BOOL dnd = [raw[@"DNDEnabled"] boolValue];
        BOOL quiet = [raw[@"QuietHoursEnabled"] boolValue];
        if (!dnd && !quiet) continue;
        NSMutableArray<NSString *> *needles = [NSMutableArray array];
        if (quiet && [raw[@"QuietThreadFilter"] isKindOfClass:NSString.class]) {
            for (NSString *part in [raw[@"QuietThreadFilter"] componentsSeparatedByString:@","]) {
                NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (trimmed.length) [needles addObject:trimmed];
            }
        }
        rules[bid] = @{
            @"dnd": @(dnd),
            @"quiet": @(quiet),
            @"start": @(minutesFromHHMM(raw[@"QuietStart"], 23 * 60)),
            @"end": @(minutesFromHHMM(raw[@"QuietEnd"], 8 * 60)),
            @"needles": needles
        };
    }
    parsedNotifRules = rules;
}

static BOOL shouldSuppressNotification(id request) {
    if (!request || !parsedNotifRules.count) return NO;
    id section = valueForKeyOrIvar(request, @"sectionIdentifier");
    if (![section isKindOfClass:NSString.class] || ![section length]) return NO;
    NSDictionary *rule = parsedNotifRules[section];
    if (!rule) return NO;
    if ([rule[@"dnd"] boolValue]) return YES;
    if (![rule[@"quiet"] boolValue]) return NO;
    if (!isNowInRange([rule[@"start"] integerValue], [rule[@"end"] integerValue])) return NO;
    NSArray<NSString *> *needles = rule[@"needles"];
    if (!needles.count) return YES;

    id content = valueForKeyOrIvar(request, @"content");
    NSMutableString *haystack = [NSMutableString string];
    id tid = valueForKeyOrIvar(request, @"threadIdentifier");
    if ([tid isKindOfClass:NSString.class]) [haystack appendFormat:@"%@ ", tid];
    if (content) {
        for (NSString *k in @[@"title", @"subtitle", @"message", @"header"]) {
            id v = valueForKeyOrIvar(content, k);
            if ([v isKindOfClass:NSString.class]) [haystack appendFormat:@"%@ ", v];
        }
    }
    for (NSString *needle in needles) {
        if ([haystack rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

static void applyPrivacyToLabel(UIView *labelView, NSString *placeholder, BOOL shouldRedact) {
    if (!labelView) return;
    SEL textSel = @selector(text);
    SEL setTextSel = @selector(setText:);
    if (![labelView respondsToSelector:textSel] || ![labelView respondsToSelector:setTextSel]) return;
    BOOL supportsAttr = [labelView respondsToSelector:@selector(attributedText)] &&
                        [labelView respondsToSelector:@selector(setAttributedText:)];
    NSString *currentText = ((id (*)(id, SEL))objc_msgSend)(labelView, textSel);
    if (shouldRedact) {
        BOOL hasNewContent = currentText.length > 0 && ![currentText isEqualToString:placeholder];
        if (hasNewContent || (![savedPrivacyText objectForKey:labelView] && ![savedPrivacyAttr objectForKey:labelView])) {
            NSAttributedString *currentAttr = supportsAttr ? ((id (*)(id, SEL))objc_msgSend)(labelView, @selector(attributedText)) : nil;
            if (currentAttr.length) {
                [savedPrivacyAttr setObject:[currentAttr copy] forKey:labelView];
                [savedPrivacyText removeObjectForKey:labelView];
            } else if (currentText.length) {
                [savedPrivacyText setObject:[currentText copy] forKey:labelView];
                [savedPrivacyAttr removeObjectForKey:labelView];
            }
        }
        if (![currentText isEqualToString:placeholder]) {
            ((void (*)(id, SEL, NSString *))objc_msgSend)(labelView, setTextSel, placeholder);
        }
    } else {
        NSAttributedString *attr = [savedPrivacyAttr objectForKey:labelView];
        NSString *txt = [savedPrivacyText objectForKey:labelView];
        if (attr && supportsAttr) {
            ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(labelView, @selector(setAttributedText:), attr);
            [savedPrivacyAttr removeObjectForKey:labelView];
        } else if (txt) {
            ((void (*)(id, SEL, NSString *))objc_msgSend)(labelView, setTextSel, txt);
            [savedPrivacyText removeObjectForKey:labelView];
        }
    }
}

static void applyBadgedCornerRadius(UIView *badged, UIView *iconView) {
    SEL getRadiusSel = NSSelectorFromString(@"iconViewCornerRadius");
    SEL setRadiusSel = NSSelectorFromString(@"setIconViewCornerRadius:");
    if (![badged respondsToSelector:getRadiusSel] || ![badged respondsToSelector:setRadiusSel]) return;
    BOOL customShape = notifCircleIcon || notifIconRadius >= 0;
    if (!customShape) {
        NSNumber *orig = [savedBadgedCornerRadius objectForKey:badged];
        if (!orig) return;
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(badged, setRadiusSel, orig.doubleValue);
        [savedBadgedCornerRadius removeObjectForKey:badged];
        return;
    }
    if (![savedBadgedCornerRadius objectForKey:badged]) {
        CGFloat origRadius = ((CGFloat (*)(id, SEL))objc_msgSend)(badged, getRadiusSel);
        [savedBadgedCornerRadius setObject:@(origRadius) forKey:badged];
    }
    CGFloat side = MIN(iconView.bounds.size.width, iconView.bounds.size.height);
    CGFloat targetRadius = notifCircleIcon ? (side > 0 ? side / 2.0 : 0.0) : notifIconRadius;
    ((void (*)(id, SEL, CGFloat))objc_msgSend)(badged, setRadiusSel, targetRadius);
}

static void applyNotifContent(UIView *contentView) {
    if (!contentView) return;
    [notifContentViews addObject:contentView];

    BOOL redact = notifHideTextLocked && isDeviceLocked();
    id secondaryObj = ivarNotifSecondary ? object_getIvar(contentView, ivarNotifSecondary) : valueForKeyOrIvar(contentView, @"secondaryTextElement");
    if ([secondaryObj isKindOfClass:UIView.class]) {
        applyPrivacyToLabel((UIView *)secondaryObj, @"Unlock to view", redact);
    }

    id badgedObj = ivarNotifBadged ? object_getIvar(contentView, ivarNotifBadged) : valueForKeyOrIvar(contentView, @"badgedIconView");
    if (![badgedObj isKindOfClass:UIView.class]) return;
    UIView *badged = (UIView *)badgedObj;
    id iconObj = ivarBadgedIconView ? object_getIvar(badged, ivarBadgedIconView) : valueForKeyOrIvar(badged, @"iconView");
    if ([iconObj isKindOfClass:UIView.class]) {
        UIView *iconView = (UIView *)iconObj;
        applyNotifIconShape(iconView);
        applyBadgedCornerRadius(badged, iconView);
    }

    if (notifHideIcon) {
        if (![savedBadgedState objectForKey:badged]) {
            [savedBadgedState setObject:@[@(badged.hidden), @(badged.alpha)] forKey:badged];
        }
        CGFloat iconWidth = badged.frame.size.width;
        CGFloat shift = iconWidth > 0 ? (iconWidth + 8.0) : 0.0;
        badged.hidden = YES;
        badged.alpha = 0.0;
        if (shift > 0) {
            Ivar labelIvars[3] = {ivarNotifPrimary, ivarNotifSecondary, ivarNotifFooter};
            for (int i = 0; i < 3; i++) {
                id lblObj = labelIvars[i] ? object_getIvar(contentView, labelIvars[i]) : nil;
                if (![lblObj isKindOfClass:UIView.class]) continue;
                UIView *lbl = (UIView *)lblObj;
                CGRect f = lbl.frame;
                if (f.origin.x > badged.frame.origin.x + 8.0) {
                    f.origin.x -= shift;
                    f.size.width += shift;
                    lbl.frame = f;
                }
            }
        }
    } else {
        NSArray<NSNumber *> *saved = [savedBadgedState objectForKey:badged];
        if (saved.count == 2) {
            badged.hidden = [saved[0] boolValue];
            badged.alpha = [saved[1] doubleValue];
            [savedBadgedState removeObjectForKey:badged];
            [contentView setNeedsLayout];
        }
    }
}

static void layoutNotifContent(UIView *self, SEL selector) {
    originalContentLayout(self, selector);
    applyNotifContent(self);
}

static void scheduleAutoHide(UIViewController *controller, UIView *view) {
    if (notifAutoHideSeconds <= 0.0 || !controller || !view) return;
    NSString *winCls = NSStringFromClass(view.window.class).lowercaseString;
    BOOL looksLikeBanner = [winCls containsString:@"banner"] || [winCls containsString:@"notification"];
    if (!looksLikeBanner) return;
    NSUUID *token = [NSUUID UUID];
    objc_setAssociatedObject(controller, &autoHideTokenKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakCtrl = controller;
    __weak UIView *weakView = view;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(notifAutoHideSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *c = weakCtrl;
        UIView *v = weakView;
        if (!c || !v) return;
        NSUUID *current = objc_getAssociatedObject(c, &autoHideTokenKey);
        if (![current isEqual:token]) return;
        id req = valueForKeyOrIvar(c, @"notificationRequest");
        SEL dismissSel = NSSelectorFromString(@"dismissBannerWithReason:");
        if (req && [c.parentViewController respondsToSelector:dismissSel]) {
            ((void (*)(id, SEL, NSString *))objc_msgSend)(c.parentViewController, dismissSel, @"iOs20sSAutoHide");
            return;
        }
        [UIView animateWithDuration:0.25 animations:^{
            v.alpha = 0.0;
        }];
    });
}

static void layoutNotification(UIViewController *controller, SEL selector) {
    originalNotificationLayout(controller, selector);
    UIView *view = [controller respondsToSelector:@selector(viewForPreview)]
        ? [controller viewForPreview] : controller.viewIfLoaded;
    if (!view) return;
    [notifications addObject:view];
    if (noDimming) hideDimming(view);
    applyNotifBlur(view);
    id contentObj = (selNotificationContentView && [view respondsToSelector:selNotificationContentView])
        ? ((id (*)(id, SEL))objc_msgSend)(view, selNotificationContentView)
        : valueForKeyOrIvar(view, @"notificationContentView");
    if ([contentObj isKindOfClass:UIView.class]) {
        applyNotifContent((UIView *)contentObj);
    }
    if (notifAutoHideSeconds > 0.0 && view.window && !objc_getAssociatedObject(controller, &autoHideTokenKey)) {
        scheduleAutoHide(controller, view);
    }
}

static void (*originalListViewDidLoad)(UIViewController *, SEL);
static void listViewDidLoad(UIViewController *self, SEL sel) {
    originalListViewDidLoad(self, sel);
    [notifListControllers addObject:self];
}

static void (*originalDispatcherPost)(id, SEL, id);
static void hookedDispatcherPost(id self, SEL sel, id request) {
    if (shouldSuppressNotification(request)) return;
    originalDispatcherPost(self, sel, request);
}

static void (*originalBannerPost)(id, SEL, id);
static void hookedBannerPost(id self, SEL sel, id request) {
    if (shouldSuppressNotification(request)) return;
    originalBannerPost(self, sel, request);
}

static void lockStateChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIView *content in notifContentViews.allObjects) {
            applyNotifContent(content);
        }
    });
}

void I20ClearNotificationsForApp(NSString *bundleID) {
    if (!notifAutoClearRead || !bundleID.length || [bundleID isEqualToString:@"com.apple.springboard"]) return;
    if ([lastAutoClearBundle isEqualToString:bundleID]) return;
    lastAutoClearBundle = [bundleID copy];
    for (id controller in notifListControllers.allObjects) {
        SEL clearSectionSel = NSSelectorFromString(@"notificationOptionsMenu:requestsClearingSectionWithIdentifier:");
        SEL clearSectionsSel = NSSelectorFromString(@"notificationListComponent:requestsClearingNotificationRequestsInSections:");
        if ([controller respondsToSelector:clearSectionSel]) {
            ((void (*)(id, SEL, id, NSString *))objc_msgSend)(controller, clearSectionSel, nil, bundleID);
        } else if ([controller respondsToSelector:clearSectionsSel]) {
            ((void (*)(id, SEL, id, NSSet *))objc_msgSend)(controller, clearSectionsSel, nil, [NSSet setWithObject:bundleID]);
        }
    }
}

@interface I20WakeTarget : NSObject <UIGestureRecognizerDelegate>
@end
@implementation I20WakeTarget
- (void)handleDoubleTap:(UITapGestureRecognizer *)gesture {
    if (!doubleTapWake || gesture.state != UIGestureRecognizerStateEnded) return;
    Class cls = NSClassFromString(@"SBBacklightController");
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return;
    id controller = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance));
    if (!controller) return;
    SEL turnOn = @selector(turnOnScreenFullyWithBacklightSource:);
    if ([controller respondsToSelector:turnOn]) [controller turnOnScreenFullyWithBacklightSource:1];
    SEL resetIdle = @selector(resetIdleTimer);
    if ([controller respondsToSelector:resetIdle]) [controller resetIdleTimer];
}

- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}
@end

static I20WakeTarget *wakeTarget;

static void (*originalGrabberLayout)(UIView *, SEL);
static void (*originalGrabberMove)(UIView *, SEL);
static void (*originalGrabberSetAlpha)(UIView *, SEL, CGFloat);
static void (*originalPillLayout)(UIView *, SEL);
static void (*originalPillMove)(UIView *, SEL);
static void (*originalPillSetAlpha)(UIView *, SEL, CGFloat);

static void applyHomeBar(UIView *view, void (*setAlpha)(UIView *, SEL, CGFloat)) {
    if (!view || !setAlpha) return;
    [homeBarViews addObject:view];
    if (hideHomeBar) {
        if (![savedHomeBarAlpha objectForKey:view] && view.alpha > 0.01) {
            [savedHomeBarAlpha setObject:@(view.alpha) forKey:view];
        }
        if (view.alpha != 0.0) setAlpha(view, @selector(setAlpha:), 0.0);
    }
}

static void grabberLayout(UIView *self, SEL sel) {
    originalGrabberLayout(self, sel);
    applyHomeBar(self, originalGrabberSetAlpha);
}
static void grabberMove(UIView *self, SEL sel) {
    originalGrabberMove(self, sel);
    applyHomeBar(self, originalGrabberSetAlpha);
}
static void grabberSetAlpha(UIView *self, SEL sel, CGFloat alpha) {
    [homeBarViews addObject:self];
    if (hideHomeBar) {
        if (![savedHomeBarAlpha objectForKey:self] && alpha > 0.01) {
            [savedHomeBarAlpha setObject:@(alpha) forKey:self];
        }
        alpha = 0.0;
    }
    originalGrabberSetAlpha(self, sel, alpha);
}

static void pillLayout(UIView *self, SEL sel) {
    originalPillLayout(self, sel);
    applyHomeBar(self, originalPillSetAlpha);
}
static void pillMove(UIView *self, SEL sel) {
    originalPillMove(self, sel);
    applyHomeBar(self, originalPillSetAlpha);
}
static void pillSetAlpha(UIView *self, SEL sel, CGFloat alpha) {
    [homeBarViews addObject:self];
    if (hideHomeBar) {
        if (![savedHomeBarAlpha objectForKey:self] && alpha > 0.01) {
            [savedHomeBarAlpha setObject:@(alpha) forKey:self];
        }
        alpha = 0.0;
    }
    originalPillSetAlpha(self, sel, alpha);
}

static void (*originalSetBackNav)(id, SEL, id);
static NSString *(*originalBreadcrumbTitle)(id, SEL);

static void hookedSetBackNav(id self, SEL sel, id entry) {
    originalSetBackNav(self, sel, hideBreadcrumbs ? nil : entry);
}

static NSString *hookedBreadcrumbTitle(id self, SEL sel) {
    return hideBreadcrumbs ? nil : originalBreadcrumbTitle(self, sel);
}

static void hideViewSaved(UIView *view) {
    if (!view) return;
    [folderViews addObject:view];
    if (![savedFolderHidden objectForKey:view]) {
        [savedFolderHidden setObject:@(view.hidden) forKey:view];
    }
    if (!view.hidden) view.hidden = YES;
}

static void applyFolderTransparency(UIView *view) {
    if (!view) return;
    [folderViews addObject:view];
    if (!transparentFolders) return;

    if (folderIconClassCached && [view isKindOfClass:folderIconClassCached]) {
        id bg = ivarIconBg ? object_getIvar(view, ivarIconBg) : nil;
        if ([bg isKindOfClass:UIView.class]) hideViewSaved((UIView *)bg);
        return;
    }
    if (folderBgClassCached && [view isKindOfClass:folderBgClassCached]) {
        if (![savedFolderBgColors objectForKey:view]) {
            [savedFolderBgColors setObject:view.backgroundColor ?: (id)NSNull.null forKey:view];
        }
        if (![view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
        Ivar ivars[3] = {ivarFolderBlur, ivarFolderBg, ivarFolderVignette};
        for (int i = 0; i < 3; i++) {
            id sub = ivars[i] ? object_getIvar(view, ivars[i]) : nil;
            if ([sub isKindOfClass:UIView.class]) hideViewSaved((UIView *)sub);
        }
        for (UIView *sub in view.subviews) {
            if ([sub isKindOfClass:UIVisualEffectView.class]) {
                hideViewSaved(sub);
                continue;
            }
            NSString *subCls = NSStringFromClass(sub.class);
            if ([subCls rangeOfString:@"MaterialView"].location != NSNotFound ||
                [subCls rangeOfString:@"Backdrop"].location != NSNotFound) {
                hideViewSaved(sub);
            }
        }
    }
}

static void (*originalFolderBgLayout)(UIView *, SEL);
static void (*originalFolderBgMove)(UIView *, SEL);
static void (*originalFolderIconLayout)(UIView *, SEL);
static void (*originalFolderIconMove)(UIView *, SEL);

static void folderBgLayout(UIView *self, SEL sel) { originalFolderBgLayout(self, sel); applyFolderTransparency(self); }
static void folderBgMove(UIView *self, SEL sel) { originalFolderBgMove(self, sel); applyFolderTransparency(self); }
static void folderIconLayout(UIView *self, SEL sel) { originalFolderIconLayout(self, sel); applyFolderTransparency(self); }
static void folderIconMove(UIView *self, SEL sel) { originalFolderIconMove(self, sel); applyFolderTransparency(self); }

static void (*originalCoverSheetDidLoad)(UIViewController *, SEL);

static void attachWakeGesture(UIViewController *controller) {
    UIView *view = controller.viewIfLoaded;
    if (!view) return;
    for (UIGestureRecognizer *existing in view.gestureRecognizers) {
        if (existing.delegate == wakeTarget) {
            existing.enabled = doubleTapWake;
            return;
        }
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:wakeTarget action:@selector(handleDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = wakeTarget;
    tap.enabled = doubleTapWake;
    [view addGestureRecognizer:tap];
    [wakeRecognizers addObject:tap];
}

static void coverSheetDidLoad(UIViewController *self, SEL sel) {
    originalCoverSheetDidLoad(self, sel);
    attachWakeGesture(self);
}

static NSString *(*originalAppIconDisplayNameForLocation)(id, SEL, id);
static NSString *(*originalAppIconDisplayName)(id, SEL);
static BOOL (*originalTodayAllowed)(id, SEL);
static BOOL (*originalLeadingHidden)(id, SEL);
static void (*originalSetLeadingHidden)(id, SEL, BOOL);
static NSUInteger (*originalLeadingCount)(id, SEL);
static void (*originalPresentToday)(id, SEL);
static BOOL (*originalAppLibSupported)(id, SEL);
static BOOL (*originalAppLibAllowed)(id, SEL);
static NSUInteger (*originalTrailingCount)(id, SEL);
static BOOL (*originalTrailingIndicated)(id, SEL);

static NSString *customNameForIcon(id icon) {
    if (!appNames.count || !icon) return nil;
    NSString *bid = nil;
    if ([icon respondsToSelector:@selector(applicationBundleID)]) bid = [icon applicationBundleID];
    if (!bid.length && [icon respondsToSelector:@selector(leafIdentifier)]) bid = [icon leafIdentifier];
    id name = bid.length ? appNames[bid] : nil;
    return ([name isKindOfClass:NSString.class] && [name length] > 0) ? name : nil;
}

static NSString *hookedIconNameForLoc(id self, SEL sel, id loc) {
    return customNameForIcon(self) ?: originalAppIconDisplayNameForLocation(self, sel, loc);
}

static NSString *hookedIconName(id self, SEL sel) {
    return customNameForIcon(self) ?: originalAppIconDisplayName(self, sel);
}

static BOOL hookedTodayAllowed(id self, SEL sel) { return disableTodayView ? NO : originalTodayAllowed(self, sel); }
static BOOL hookedLeadingHidden(id self, SEL sel) { return disableTodayView ? YES : originalLeadingHidden(self, sel); }
static void hookedSetLeadingHidden(id self, SEL sel, BOOL hidden) { originalSetLeadingHidden(self, sel, disableTodayView ? YES : hidden); }
static NSUInteger hookedLeadingCount(id self, SEL sel) { return disableTodayView ? 0 : originalLeadingCount(self, sel); }
static void hookedPresentToday(id self, SEL sel) { if (!disableTodayView) originalPresentToday(self, sel); }
static BOOL hookedAppLibSupported(id self, SEL sel) { return disableAppLibrary ? NO : originalAppLibSupported(self, sel); }
static BOOL hookedAppLibAllowed(id self, SEL sel) { return disableAppLibrary ? NO : originalAppLibAllowed(self, sel); }
static NSUInteger hookedTrailingCount(id self, SEL sel) { return disableAppLibrary ? 0 : originalTrailingCount(self, sel); }
static BOOL hookedTrailingIndicated(id self, SEL sel) { return disableAppLibrary ? NO : originalTrailingIndicated(self, sel); }

static BOOL (*originalShouldShowLabel)(UIView *, SEL);
static void (*originalSetLabelHidden)(UIView *, SEL, BOOL);
static void (*originalIconMoveToWindow)(UIView *, SEL);
static BOOL (*originalIsPageControlHidden)(UIView *, SEL);
static void (*originalSetPageControlHidden)(UIView *, SEL, BOOL);
static void (*originalSetDockAlpha)(UIView *, SEL, CGFloat);
static void (*originalDockLayout)(UIView *, SEL);
static void (*originalBadgeLayout)(UIView *, SEL);
static void (*originalSetSearchHidden)(UIView *, SEL, BOOL);
static BOOL (*originalPresentSpotlight)(id, SEL, NSUInteger, BOOL, id);
static void (*originalCTALayout)(UIView *, SEL);

static void respringRequested(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef info) {
    pid_t pid = 0;
    const char *path = "/var/jb/usr/bin/sbreload";
    char *const argv[] = {(char *)path, NULL};
    posix_spawnattr_t attr;
    if (posix_spawnattr_init(&attr) == 0) {
        posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETSID);
        posix_spawn(&pid, path, NULL, &attr, argv, environ);
        posix_spawnattr_destroy(&attr);
    } else {
        posix_spawn(&pid, path, NULL, NULL, argv, environ);
    }
}

static void hookedSetSearchHidden(UIView *self, SEL sel, BOOL hidden) {
    [trackedRootFolderViews addObject:self];
    [savedSearchHidden setObject:@(hidden) forKey:self];
    originalSetSearchHidden(self, sel, disableSpotlight ? YES : hidden);
}

static BOOL hookedPresentSpotlight(id self, SEL sel, NSUInteger source, BOOL animated, id completion) {
    if (disableSpotlight) return NO;
    return originalPresentSpotlight(self, sel, source, animated, completion);
}

static void hookedCTALayout(UIView *self, SEL sel) {
    originalCTALayout(self, sel);
    [callToActionViews addObject:self];
    if (!hideUnlockPrompt) return;
    if (![savedCallToActionHidden objectForKey:self]) [savedCallToActionHidden setObject:@(self.hidden) forKey:self];
    if (!self.hidden) self.hidden = YES;
}

static BOOL hookedShouldShowLabel(UIView *self, SEL sel) {
    [trackedIconViews addObject:self];
    return hideAppLabels ? NO : originalShouldShowLabel(self, sel);
}

static void hookedSetLabelHidden(UIView *self, SEL sel, BOOL hidden) {
    [trackedIconViews addObject:self];
    [savedLabelHidden setObject:@(hidden) forKey:self];
    originalSetLabelHidden(self, sel, hideAppLabels ? YES : hidden);
}

static void hookedIconMoveToWindow(UIView *self, SEL sel) {
    originalIconMoveToWindow(self, sel);
    [trackedIconViews addObject:self];
    if (hideAppLabels && originalSetLabelHidden) {
        originalSetLabelHidden(self, @selector(setLabelHidden:), YES);
    }
}

static BOOL hookedIsPageControlHidden(UIView *self, SEL sel) {
    [trackedFolderViews addObject:self];
    return hidePageDots ? YES : originalIsPageControlHidden(self, sel);
}

static void hookedSetPageControlHidden(UIView *self, SEL sel, BOOL hidden) {
    [trackedFolderViews addObject:self];
    [savedPageControlHidden setObject:@(hidden) forKey:self];
    originalSetPageControlHidden(self, sel, hidePageDots ? YES : hidden);
}

static void setDockSubviewsHidden(UIView *dock, BOOL hidden) {
    Ivar ivars[2] = {ivarDockBg, ivarDockBgImage};
    for (int i = 0; i < 2; i++) {
        id bg = ivars[i] ? object_getIvar(dock, ivars[i]) : nil;
        if ([bg isKindOfClass:UIView.class] && ((UIView *)bg).hidden != hidden) {
            ((UIView *)bg).hidden = hidden;
        }
    }
}

static void applyDockBg(UIView *dock) {
    if (!dock) return;
    [dockViews addObject:dock];
    if (hideDock) {
        if (![savedDockViewAlpha objectForKey:dock]) [savedDockViewAlpha setObject:@(dock.alpha) forKey:dock];
        if (dock.alpha != 0.0) dock.alpha = 0.0;
    }
    if (!hideDockBg) return;
    if (originalSetDockAlpha) originalSetDockAlpha(dock, @selector(setBackgroundAlpha:), 0.0);
    setDockSubviewsHidden(dock, YES);
}

static void hookedSetDockAlpha(UIView *self, SEL sel, CGFloat alpha) {
    [dockViews addObject:self];
    [savedDockAlpha setObject:@(alpha) forKey:self];
    originalSetDockAlpha(self, sel, hideDockBg ? 0.0 : alpha);
}

static void hookedDockLayout(UIView *self, SEL sel) {
    originalDockLayout(self, sel);
    applyDockBg(self);
}

static void hookedBadgeLayout(UIView *self, SEL sel) {
    originalBadgeLayout(self, sel);
    [badgeViews addObject:self];
    if (hideBadges) {
        if (![savedBadgeHidden objectForKey:self]) [savedBadgeHidden setObject:@(self.hidden) forKey:self];
        if (!self.hidden) self.hidden = YES;
    }
}

#pragma mark - Control Center styling

static BOOL ccEnabled;
static BOOL ccRGBEnabled;
static BOOL ccShimmerEnabled;
static BOOL ccColoredIcons;
static CGFloat ccShimmerSpeedValue = 2.0;
static CGFloat ccShimmerStrengthValue = 0.35;
static CGFloat ccTintOpacityValue = 0.18;
static UIColor *ccStaticColor;
static NSDictionary *ccPrefs;
static NSHashTable<UIView *> *ccContainers;
static NSHashTable<UIView *> *ccButtons;
static NSHashTable<UIView *> *ccRoundButtons;
static NSHashTable<UIView *> *ccSliders;
static CADisplayLink *ccLink;
static double ccPhase;
static CFTimeInterval ccLastTick;
static const NSInteger ccTintTag = 0x43435449;
static const NSInteger ccShimmerTag = 0x43435348;
static const NSInteger ccFillTag = 0x43434649;
static char ccOrigGlyphKey;
static char ccOrigRoundSelKey;
static char ccOrigRoundAltKey;
static char ccOrigRoundNormalKey;
static char ccOrigGlyphImageKey;
static char ccOrigGlyphContainerImageKey;
static char ccOrigGlyphTintKey;
static char ccOrigGlyphContainerTintKey;
static Ivar ivarCCClip;
static Ivar ivarCCRoundSel;
static Ivar ivarCCRoundAlt;
static Ivar ivarCCRoundNormal;
static Ivar ivarCCRoundGlyph;
static Ivar ivarCCRoundSelGlyph;

static void (*originalCCButtonLayout)(UIView *, SEL);
static void (*originalCCRoundLayout)(UIView *, SEL);
static void (*originalCCSliderLayout)(UIView *, SEL);
static void (*originalCCMRUSliderLayout)(UIView *, SEL);
static void (*originalCCContentLayout)(UIView *, SEL);
static BOOL ccAnyContainerVisible(void);

static void ccApplyGlyphImageView(UIImageView *iv, UIColor *color, BOOL on, const void *imageKey, const void *tintKey);

static double ccDoubleValue(id value, double fallback) {
    return [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : fallback;
}

static double ccClampedDouble(id value, double fallback, double lo, double hi) {
    double v = ccDoubleValue(value, fallback);
    if (!isfinite(v)) v = fallback;
    return fmin(hi, fmax(lo, v));
}

static UIColor *ccHexColor(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *hex = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6) return nil;
    unsigned rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    if (![scanner scanHexInt:&rgb]) return nil;
    return [UIColor colorWithRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1.0];
}

static UIColor *ccColorForPhase(double phase) {
    NSString *palette = [ccPrefs[@"RGBPalette"] isKindOfClass:NSString.class] ? ccPrefs[@"RGBPalette"] : @"rainbow";
    if ([palette isEqualToString:@"pastel"]) {
        return [UIColor colorWithHue:phase saturation:0.42 brightness:1.0 alpha:1.0];
    }
    if ([palette isEqualToString:@"warm"]) {
        double t = 0.5 - 0.5 * cos(phase * 2.0 * M_PI);
        double hue = fmod(-0.08 + 0.22 * t + 1.0, 1.0);
        return [UIColor colorWithHue:hue saturation:0.85 brightness:1.0 alpha:1.0];
    }
    return [UIColor colorWithHue:phase saturation:0.84 brightness:1.0 alpha:1.0];
}

static UIColor *ccCurrentColor(void) {
    if (ccRGBEnabled) return ccColorForPhase(ccPhase);
    return ccStaticColor ?: [UIColor systemBlueColor];
}

static UIView *ccIvarView(id obj, Ivar iv) {
    if (!obj || !iv) return nil;
    id value = object_getIvar(obj, iv);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static BOOL ccReadBoolIvar(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable([obj class], name);
    if (!iv) return NO;
    return *(BOOL *)((char *)(__bridge void *)obj + ivar_getOffset(iv));
}

static CGFloat ccReadFloatIvar(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable([obj class], name);
    if (!iv) return 0.0;
    return *(CGFloat *)((char *)(__bridge void *)obj + ivar_getOffset(iv));
}

static void ccRestoreBackground(UIView *view, const void *key) {
    if (!view) return;
    id saved = objc_getAssociatedObject(view, key);
    if (!saved) return;
    view.backgroundColor = saved == NSNull.null ? nil : (UIColor *)saved;
    objc_setAssociatedObject(view, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void ccSetBackground(UIView *view, const void *key, UIColor *color) {
    if (!view) return;
    if (!objc_getAssociatedObject(view, key)) {
        objc_setAssociatedObject(view, key, view.backgroundColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    view.backgroundColor = color;
}

static UIColor *ccNormalRoundColor(void) {
    static UIColor *color;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithWhite:1.0 alpha:0.24];
            }
            return [UIColor colorWithWhite:0.0 alpha:0.12];
        }];
    });
    return color;
}

static void ccApplyButton(UIView *button) {
    SEL setSel = NSSelectorFromString(@"setGlyphColor:");
    SEL getSel = NSSelectorFromString(@"glyphColor");
    if (![button respondsToSelector:setSel]) return;
    if (!ccEnabled) {
        id saved = objc_getAssociatedObject(button, &ccOrigGlyphKey);
        if (saved) {
            ((void (*)(id, SEL, id))objc_msgSend)(button, setSel, saved == NSNull.null ? nil : saved);
            objc_setAssociatedObject(button, &ccOrigGlyphKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!objc_getAssociatedObject(button, &ccOrigGlyphKey)) {
        id current = [button respondsToSelector:getSel] ? ((id (*)(id, SEL))objc_msgSend)(button, getSel) : nil;
        objc_setAssociatedObject(button, &ccOrigGlyphKey, current ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *glyphColor = ccColoredIcons ? ccCurrentColor() : [UIColor whiteColor];
    id current = [button respondsToSelector:getSel] ? ((id (*)(id, SEL))objc_msgSend)(button, getSel) : nil;
    if (![current isEqual:glyphColor]) {
        ((void (*)(id, SEL, id))objc_msgSend)(button, setSel, glyphColor);
    }
}

static void ccApplyGlyphImageView(UIImageView *iv, UIColor *color, BOOL on, const void *imageKey, const void *tintKey) {
    if (!iv) return;
    if (!on) {
        id savedImg = objc_getAssociatedObject(iv, imageKey);
        if (savedImg) {
            iv.image = savedImg == NSNull.null ? nil : (UIImage *)savedImg;
            objc_setAssociatedObject(iv, imageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        id savedTint = objc_getAssociatedObject(iv, tintKey);
        if (savedTint) {
            iv.tintColor = savedTint == NSNull.null ? nil : (UIColor *)savedTint;
            objc_setAssociatedObject(iv, tintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    UIImage *img = iv.image;
    if (!objc_getAssociatedObject(iv, imageKey)) {
        objc_setAssociatedObject(iv, imageKey, img ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(iv, tintKey, iv.tintColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (img && img.renderingMode != UIImageRenderingModeAlwaysTemplate) {
        iv.image = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    if (![iv.tintColor isEqual:color]) iv.tintColor = color;
}

static void ccApplyRoundGlyphs(UIView *button, UIColor *color) {
    UIView *glyph = ccIvarView(button, ivarCCRoundGlyph);
    UIView *selGlyph = ccIvarView(button, ivarCCRoundSelGlyph);
    BOOL on = ccEnabled && ccColoredIcons;
    if ([glyph isKindOfClass:UIImageView.class]) {
        ccApplyGlyphImageView((UIImageView *)glyph, color, on, &ccOrigGlyphImageKey, &ccOrigGlyphTintKey);
    }
    if ([selGlyph isKindOfClass:UIImageView.class]) {
        ccApplyGlyphImageView((UIImageView *)selGlyph, color, on, &ccOrigGlyphContainerImageKey, &ccOrigGlyphContainerTintKey);
    }
}

static void ccApplyRoundButton(UIView *button) {
    UIView *selView = ccIvarView(button, ivarCCRoundSel);
    UIView *altView = ccIvarView(button, ivarCCRoundAlt);
    UIView *normalView = ccIvarView(button, ivarCCRoundNormal);
    if (!ccEnabled) {
        ccRestoreBackground(selView, &ccOrigRoundSelKey);
        ccRestoreBackground(altView, &ccOrigRoundAltKey);
        ccRestoreBackground(normalView, &ccOrigRoundNormalKey);
        ccApplyRoundGlyphs(button, nil);
        return;
    }
    UIColor *color = ccCurrentColor();
    ccSetBackground(selView, &ccOrigRoundSelKey, color);
    ccSetBackground(altView, &ccOrigRoundAltKey, color);
    ccSetBackground(normalView, &ccOrigRoundNormalKey, ccNormalRoundColor());
    ccApplyRoundGlyphs(button, color);
}

static UIView *ccSliderFillHost(UIView *clip) {
    for (UIView *sub in clip.subviews) {
        if (sub.layer.cornerRadius > 0.0) return sub;
    }
    return clip.subviews.firstObject ?: clip;
}

static void ccApplySlider(UIView *slider) {
    UIView *clip = ccIvarView(slider, ivarCCClip);
    if (!clip) return;
    UIView *host = ccSliderFillHost(clip);
    UIView *fill = [clip viewWithTag:ccFillTag];
    if (fill && fill.superview != host) {
        [fill removeFromSuperview];
        fill = nil;
    }
    if (!ccEnabled) {
        fill.hidden = YES;
        return;
    }
    if (!fill) {
        fill = [[UIView alloc] initWithFrame:host.bounds];
        fill.tag = ccFillTag;
        fill.userInteractionEnabled = NO;
        fill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        fill.clipsToBounds = YES;
        [host addSubview:fill];
    }
    fill.frame = host.bounds;
    fill.hidden = NO;
    fill.backgroundColor = [ccCurrentColor() colorWithAlphaComponent:0.45];
    CGFloat radius = host != clip && host.layer.cornerRadius > 0.0 ? host.layer.cornerRadius : 0.0;
    if (radius <= 0.0) {
        CGFloat w = host.bounds.size.width;
        radius = w > 0.0 ? w * 0.27 : 19.0;
    }
    fill.layer.cornerRadius = radius;
    fill.layer.cornerRadius = MIN(radius, MIN(host.bounds.size.width, host.bounds.size.height) * 0.5);
    fill.layer.cornerCurve = kCACornerCurveContinuous;
    fill.layer.masksToBounds = YES;
}

static UIView *ccMaterialView(UIView *container) {
    if (!container) return nil;
    Ivar iv = class_getInstanceVariable([container class], "_moduleMaterialView");
    if (iv) {
        id value = object_getIvar(container, iv);
        if ([value isKindOfClass:UIView.class] && ((UIView *)value).superview == container) return value;
    }
    for (UIView *sub in container.subviews) {
        if ([NSStringFromClass([sub class]) containsString:@"MTMaterialView"]) return sub;
    }
    return container.subviews.firstObject;
}

static void ccApplyContainer(UIView *container) {
    UIView *tint = [container viewWithTag:ccTintTag];
    UIView *shimmer = [container viewWithTag:ccShimmerTag];
    if (!ccEnabled) {
        tint.hidden = YES;
        shimmer.hidden = YES;
        for (CALayer *layer in shimmer.layer.sublayers) {
            if ([layer.name isEqualToString:@"ccShimmerLayer"]) {
                layer.hidden = YES;
                [layer removeAnimationForKey:@"ccShimmerSweep"];
            }
        }
        return;
    }
    BOOL expanded = ccReadBoolIvar(container, "_expanded");
    CGFloat compactRadius = ccReadFloatIvar(container, "_compactContinuousCornerRadius");
    CGFloat expandedRadius = ccReadFloatIvar(container, "_expandedContinuousCornerRadius");
    CGFloat radius = expanded && expandedRadius > 0.0 ? expandedRadius : compactRadius;
    if (!(radius > 0.0) || radius > 80.0) radius = compactRadius > 0.0 ? compactRadius : 18.0;

    if (!tint) {
        tint = [[UIView alloc] initWithFrame:container.bounds];
        tint.tag = ccTintTag;
        tint.userInteractionEnabled = NO;
        tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        tint.clipsToBounds = YES;
        UIView *material = ccMaterialView(container);
        if (material && material.superview == container) {
            [container insertSubview:tint aboveSubview:material];
        } else {
            [container insertSubview:tint atIndex:0];
        }
    }
    if (!shimmer) {
        shimmer = [[UIView alloc] initWithFrame:container.bounds];
        shimmer.tag = ccShimmerTag;
        shimmer.userInteractionEnabled = NO;
        shimmer.backgroundColor = UIColor.clearColor;
        shimmer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        shimmer.clipsToBounds = YES;
        if (tint.superview == container) {
            [container insertSubview:shimmer aboveSubview:tint];
        } else {
            [container addSubview:shimmer];
        }
    }
    for (UIView *overlay in @[tint, shimmer]) {
        overlay.frame = container.bounds;
        overlay.layer.cornerRadius = radius;
        overlay.layer.cornerCurve = kCACornerCurveContinuous;
    }
    tint.backgroundColor = [ccCurrentColor() colorWithAlphaComponent:ccTintOpacityValue];
    tint.hidden = ccTintOpacityValue <= 0.0;

    CAGradientLayer *gradient = nil;
    for (CALayer *layer in shimmer.layer.sublayers) {
        if ([layer.name isEqualToString:@"ccShimmerLayer"]) { gradient = (CAGradientLayer *)layer; break; }
    }
    if (!gradient) {
        gradient = [CAGradientLayer layer];
        gradient.name = @"ccShimmerLayer";
        gradient.startPoint = CGPointMake(0.0, 0.0);
        gradient.endPoint = CGPointMake(1.0, 1.0);
        [shimmer.layer addSublayer:gradient];
    }
    gradient.frame = shimmer.bounds;
    gradient.hidden = !ccShimmerEnabled;
    if (ccShimmerEnabled) {
        UIColor *color = ccCurrentColor();
        gradient.colors = @[
            (id)[color colorWithAlphaComponent:0.0].CGColor,
            (id)[color colorWithAlphaComponent:ccShimmerStrengthValue].CGColor,
            (id)[color colorWithAlphaComponent:0.0].CGColor
        ];
        CGFloat speed = MAX(0.5, ccShimmerSpeedValue);
        CABasicAnimation *existing = (CABasicAnimation *)[gradient animationForKey:@"ccShimmerSweep"];
        if (!existing || fabs(existing.duration - speed) > 0.01) {
            [gradient removeAnimationForKey:@"ccShimmerSweep"];
            CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"locations"];
            anim.fromValue = @[@(-1.0), @(-0.5), @(0.0)];
            anim.toValue = @[@(1.0), @(1.5), @(2.0)];
            anim.duration = speed;
            anim.repeatCount = HUGE_VALF;
            anim.removedOnCompletion = NO;
            anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
            [gradient addAnimation:anim forKey:@"ccShimmerSweep"];
        }
    } else {
        [gradient removeAnimationForKey:@"ccShimmerSweep"];
    }
}

static void ccApplyAllStyles(void) {
    if (!ccButtons) return;
    if (ccEnabled && ccRGBEnabled && ccLink && ccLink.paused && ccAnyContainerVisible()) {
        ccLink.paused = NO;
    }
    for (UIView *button in ccButtons.allObjects) ccApplyButton(button);
    for (UIView *button in ccRoundButtons.allObjects) ccApplyRoundButton(button);
    for (UIView *slider in ccSliders.allObjects) ccApplySlider(slider);
    for (UIView *container in ccContainers.allObjects) ccApplyContainer(container);
}

static void ccUpdateColorsOnly(void) {
    UIColor *color = ccCurrentColor();
    for (UIView *button in ccButtons.allObjects) ccApplyButton(button);
    for (UIView *button in ccRoundButtons.allObjects) {
        UIView *selView = ccIvarView(button, ivarCCRoundSel);
        if (selView) selView.backgroundColor = color;
        UIView *altView = ccIvarView(button, ivarCCRoundAlt);
        if (altView) altView.backgroundColor = color;
        if (ccColoredIcons) ccApplyRoundGlyphs(button, color);
    }
    for (UIView *slider in ccSliders.allObjects) {
        UIView *clip = ccIvarView(slider, ivarCCClip);
        UIView *fill = [clip viewWithTag:ccFillTag];
        if (fill) fill.backgroundColor = [color colorWithAlphaComponent:0.45];
    }
    for (UIView *container in ccContainers.allObjects) {
        UIView *tint = [container viewWithTag:ccTintTag];
        if (tint) tint.backgroundColor = [color colorWithAlphaComponent:ccTintOpacityValue];
        UIView *shimmer = [container viewWithTag:ccShimmerTag];
        for (CALayer *layer in shimmer.layer.sublayers) {
            if ([layer.name isEqualToString:@"ccShimmerLayer"]) {
                CAGradientLayer *gradient = (CAGradientLayer *)layer;
                gradient.colors = @[
                    (id)[color colorWithAlphaComponent:0.0].CGColor,
                    (id)[color colorWithAlphaComponent:ccShimmerStrengthValue].CGColor,
                    (id)[color colorWithAlphaComponent:0.0].CGColor
                ];
                break;
            }
        }
    }
}

static BOOL ccAnyContainerVisible(void) {
    if (!ccContainers) return NO;
    for (UIView *container in ccContainers.allObjects) {
        UIWindow *window = container.window;
        if (window && !window.hidden && window.alpha > 0.01 && window.windowLevel > 1000) return YES;
    }
    return NO;
}

static void ccAdvanceColor(void) {
    if (!ccAnyContainerVisible()) {
        if (ccLink && !ccLink.paused) ccLink.paused = YES;
        return;
    }
    double interval = ccClampedDouble(ccPrefs[@"RGBSpeed"], 0.12, 0.04, 0.30);
    CFTimeInterval now = CACurrentMediaTime();
    if (ccLastTick <= 0.0) {
        ccPhase = fmod(now, 4.5) / 4.5;
    } else {
        double dt = fmin(0.25, fmax(0.0, now - ccLastTick));
        ccPhase = fmod(ccPhase + dt / (4.5 * (interval / 0.12)), 1.0);
    }
    ccLastTick = now;
    ccUpdateColorsOnly();
}

@interface I20CCDisplayDriver : NSObject
- (void)tick:(CADisplayLink *)link;
@end
@implementation I20CCDisplayDriver
- (void)tick:(__unused CADisplayLink *)link {
    ccAdvanceColor();
}
@end
static I20CCDisplayDriver *ccDriver;

static void ccUpdateTimer(void) {
    BOOL needed = ccEnabled && ccRGBEnabled;
    if (!needed) {
        if (ccLink) {
            [ccLink invalidate];
            ccLink = nil;
        }
        ccLastTick = 0.0;
        return;
    }
    if (ccLink) return;
    ccPhase = fmod(CACurrentMediaTime(), 4.5) / 4.5;
    ccLastTick = CACurrentMediaTime();
    ccDriver = ccDriver ?: [[I20CCDisplayDriver alloc] init];
    ccLink = [CADisplayLink displayLinkWithTarget:ccDriver selector:@selector(tick:)];
    ccLink.preferredFramesPerSecond = 60;
    ccLink.paused = !ccAnyContainerVisible();
    [ccLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void hookedCCButtonLayout(UIView *self, SEL sel) {
    if (originalCCButtonLayout) originalCCButtonLayout(self, sel);
    if (ccButtons) {
        [ccButtons addObject:self];
        ccApplyButton(self);
    }
}

static void hookedCCRoundLayout(UIView *self, SEL sel) {
    if (originalCCRoundLayout) originalCCRoundLayout(self, sel);
    if (ccRoundButtons) {
        [ccRoundButtons addObject:self];
        ccApplyRoundButton(self);
    }
}

static void hookedCCSliderLayout(UIView *self, SEL sel) {
    if (originalCCSliderLayout) originalCCSliderLayout(self, sel);
    if (ccSliders) {
        [ccSliders addObject:self];
        ccApplySlider(self);
    }
}

static void hookedCCMRUSliderLayout(UIView *self, SEL sel) {
    if (originalCCMRUSliderLayout) originalCCMRUSliderLayout(self, sel);
    if (ccSliders) {
        [ccSliders addObject:self];
        ccApplySlider(self);
    }
}

static void hookedCCContentLayout(UIView *self, SEL sel) {
    if (originalCCContentLayout) originalCCContentLayout(self, sel);
    if (ccContainers) {
        [ccContainers addObject:self];
        ccApplyContainer(self);
        if (ccEnabled && ccRGBEnabled && ccLink && ccLink.paused && ccAnyContainerVisible()) {
            ccLink.paused = NO;
        }
    }
}

static IMP replace(Class cls, SEL selector, IMP replacement) {
    if (!cls) return NULL;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NULL;
    IMP old = method_getImplementation(method);
    return class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)) ?: old;
}

void I20InstallExtras(void) {
    dimmingViews = [NSMapTable weakToStrongObjectsMapTable];
    notifications = [NSHashTable weakObjectsHashTable];
    notifContentViews = [NSHashTable weakObjectsHashTable];
    notifListControllers = [NSHashTable weakObjectsHashTable];
    savedMaterialState = [NSMapTable weakToStrongObjectsMapTable];
    savedIconState = [NSMapTable weakToStrongObjectsMapTable];
    savedBadgedCornerRadius = [NSMapTable weakToStrongObjectsMapTable];
    savedBadgedState = [NSMapTable weakToStrongObjectsMapTable];
    savedPrivacyText = [NSMapTable weakToStrongObjectsMapTable];
    savedPrivacyAttr = [NSMapTable weakToStrongObjectsMapTable];
    homeBarViews = [NSHashTable weakObjectsHashTable];
    savedHomeBarAlpha = [NSMapTable weakToStrongObjectsMapTable];
    folderViews = [NSHashTable weakObjectsHashTable];
    savedFolderHidden = [NSMapTable weakToStrongObjectsMapTable];
    savedFolderBgColors = [NSMapTable weakToStrongObjectsMapTable];
    wakeRecognizers = [NSHashTable weakObjectsHashTable];
    trackedIconViews = [NSHashTable weakObjectsHashTable];
    savedLabelHidden = [NSMapTable weakToStrongObjectsMapTable];
    trackedFolderViews = [NSHashTable weakObjectsHashTable];
    savedPageControlHidden = [NSMapTable weakToStrongObjectsMapTable];
    trackedRootFolderViews = [NSHashTable weakObjectsHashTable];
    savedSearchHidden = [NSMapTable weakToStrongObjectsMapTable];
    callToActionViews = [NSHashTable weakObjectsHashTable];
    savedCallToActionHidden = [NSMapTable weakToStrongObjectsMapTable];
    dockViews = [NSHashTable weakObjectsHashTable];
    savedDockAlpha = [NSMapTable weakToStrongObjectsMapTable];
    savedDockViewAlpha = [NSMapTable weakToStrongObjectsMapTable];
    badgeViews = [NSHashTable weakObjectsHashTable];
    savedBadgeHidden = [NSMapTable weakToStrongObjectsMapTable];
    wakeTarget = [[I20WakeTarget alloc] init];
    ccStaticColor = [UIColor systemBlueColor];
    ccContainers = [NSHashTable weakObjectsHashTable];
    ccButtons = [NSHashTable weakObjectsHashTable];
    ccRoundButtons = [NSHashTable weakObjectsHashTable];
    ccSliders = [NSHashTable weakObjectsHashTable];

    shortcutItemClass = NSClassFromString(@"SBSApplicationShortcutItem");
    selBackgroundMaterial = NSSelectorFromString(@"backgroundMaterialView");
    selNotificationContentView = NSSelectorFromString(@"notificationContentView");
    Class iconClass = NSClassFromString(@"SBIconView");
    originalSetShortcuts = (void *)replace(iconClass, NSSelectorFromString(@"setApplicationShortcutItems:"), (IMP)setShortcuts);
    originalActivate = (void *)replace(object_getClass(iconClass), NSSelectorFromString(@"activateShortcut:withBundleIdentifier:forIconView:"), (IMP)activateShortcut);
    originalSection = (void *)replace(NSClassFromString(@"SBSApplicationShortcutItem"), NSSelectorFromString(@"sbh_shortcutSection"), (IMP)shortcutSection);
    originalNotificationLayout = (void *)replace(NSClassFromString(@"NCNotificationShortLookViewController"),
        @selector(viewDidLayoutSubviews), (IMP)layoutNotification);
    Class contentClass = NSClassFromString(@"NCNotificationSeamlessContentView");
    ivarNotifSecondary = contentClass ? class_getInstanceVariable(contentClass, "_secondaryTextElement") : NULL;
    ivarNotifBadged = contentClass ? class_getInstanceVariable(contentClass, "_badgedIconView") : NULL;
    ivarNotifPrimary = contentClass ? class_getInstanceVariable(contentClass, "_primaryTextLabel") : NULL;
    ivarNotifFooter = contentClass ? class_getInstanceVariable(contentClass, "_footerTextLabel") : NULL;
    Class badgedClass = NSClassFromString(@"NCBadgedIconView");
    ivarBadgedIconView = badgedClass ? class_getInstanceVariable(badgedClass, "_iconView") : NULL;
    originalContentLayout = (void *)replace(contentClass,
        @selector(layoutSubviews), (IMP)layoutNotifContent);
    originalListViewDidLoad = (void *)replace(NSClassFromString(@"NCNotificationStructuredListViewController"),
        @selector(viewDidLoad), (IMP)listViewDidLoad);
    originalDispatcherPost = (void *)replace(NSClassFromString(@"NCNotificationDispatcher"),
        NSSelectorFromString(@"postNotificationWithRequest:"), (IMP)hookedDispatcherPost);
    originalBannerPost = (void *)replace(NSClassFromString(@"SBNotificationBannerDestination"),
        NSSelectorFromString(@"postNotificationRequest:"), (IMP)hookedBannerPost);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, lockStateChanged,
        CFSTR("com.apple.springboard.lockstate"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

    Class grabberClass = NSClassFromString(@"SBHomeGrabberView");
    originalGrabberLayout = (void *)replace(grabberClass, @selector(layoutSubviews), (IMP)grabberLayout);
    originalGrabberMove = (void *)replace(grabberClass, @selector(didMoveToWindow), (IMP)grabberMove);
    originalGrabberSetAlpha = (void *)replace(grabberClass, @selector(setAlpha:), (IMP)grabberSetAlpha);

    Class pillClass = NSClassFromString(@"MTLumaDodgePillView");
    originalPillLayout = (void *)replace(pillClass, @selector(layoutSubviews), (IMP)pillLayout);
    originalPillMove = (void *)replace(pillClass, @selector(didMoveToWindow), (IMP)pillMove);
    originalPillSetAlpha = (void *)replace(pillClass, @selector(setAlpha:), (IMP)pillSetAlpha);

    originalSetBackNav = (void *)replace(NSClassFromString(@"_UIStatusBarData"),
        @selector(setBackNavigationEntry:), (IMP)hookedSetBackNav);
    originalBreadcrumbTitle = (void *)replace(NSClassFromString(@"SBDeviceApplicationSceneStatusBarBreadcrumbProvider"),
        NSSelectorFromString(@"breadcrumbTitle"), (IMP)hookedBreadcrumbTitle);

    Class folderBgClass = NSClassFromString(@"SBFolderBackgroundView");
    folderBgClassCached = folderBgClass;
    ivarFolderBlur = folderBgClass ? class_getInstanceVariable(folderBgClass, "_blurView") : NULL;
    ivarFolderBg = folderBgClass ? class_getInstanceVariable(folderBgClass, "_backgroundView") : NULL;
    ivarFolderVignette = folderBgClass ? class_getInstanceVariable(folderBgClass, "_vignetteView") : NULL;
    originalFolderBgLayout = (void *)replace(folderBgClass, @selector(layoutSubviews), (IMP)folderBgLayout);
    originalFolderBgMove = (void *)replace(folderBgClass, @selector(didMoveToWindow), (IMP)folderBgMove);

    Class folderIconClass = NSClassFromString(@"SBFolderIconImageView");
    folderIconClassCached = folderIconClass;
    ivarIconBg = folderIconClass ? class_getInstanceVariable(folderIconClass, "_backgroundView") : NULL;
    originalFolderIconLayout = (void *)replace(folderIconClass, @selector(layoutSubviews), (IMP)folderIconLayout);
    originalFolderIconMove = (void *)replace(folderIconClass, @selector(didMoveToWindow), (IMP)folderIconMove);

    Class coverSheetClass = NSClassFromString(@"CSCoverSheetViewController") ?: NSClassFromString(@"SBDashBoardViewController");
    originalCoverSheetDidLoad = (void *)replace(coverSheetClass, @selector(viewDidLoad), (IMP)coverSheetDidLoad);

    Class appIconClass = NSClassFromString(@"SBApplicationIcon");
    originalAppIconDisplayNameForLocation = (void *)replace(appIconClass, NSSelectorFromString(@"displayNameForLocation:"), (IMP)hookedIconNameForLoc);
    originalAppIconDisplayName = (void *)replace(appIconClass, NSSelectorFromString(@"displayName"), (IMP)hookedIconName);

    Class iconCtrlClass = NSClassFromString(@"SBIconController");
    originalTodayAllowed = (void *)replace(iconCtrlClass, NSSelectorFromString(@"isTodayViewAllowed"), (IMP)hookedTodayAllowed);
    originalAppLibSupported = (void *)replace(iconCtrlClass, NSSelectorFromString(@"isAppLibrarySupported"), (IMP)hookedAppLibSupported);
    originalAppLibAllowed = (void *)replace(iconCtrlClass, NSSelectorFromString(@"isAppLibraryAllowed"), (IMP)hookedAppLibAllowed);
    originalPresentToday = (void *)replace(NSClassFromString(@"SBHIconManager"), NSSelectorFromString(@"presentTodayOverlay"), (IMP)hookedPresentToday);

    Class rootFolderClass = NSClassFromString(@"SBRootFolderView");
    originalLeadingHidden = (void *)replace(rootFolderClass, NSSelectorFromString(@"isLeadingCustomViewPageHidden"), (IMP)hookedLeadingHidden);
    originalSetLeadingHidden = (void *)replace(rootFolderClass, NSSelectorFromString(@"setLeadingCustomViewPageHidden:"), (IMP)hookedSetLeadingHidden);
    originalLeadingCount = (void *)replace(rootFolderClass, NSSelectorFromString(@"_leadingCustomPageCount"), (IMP)hookedLeadingCount);
    originalTrailingCount = (void *)replace(rootFolderClass, NSSelectorFromString(@"_trailingCustomPageCount"), (IMP)hookedTrailingCount);
    originalTrailingIndicated = (void *)replace(rootFolderClass, NSSelectorFromString(@"_trailingCustomViewShouldBeIndicatedInPageControl"), (IMP)hookedTrailingIndicated);

    originalShouldShowLabel = (void *)replace(iconClass, NSSelectorFromString(@"_shouldShowLabel"), (IMP)hookedShouldShowLabel);
    originalSetLabelHidden = (void *)replace(iconClass, NSSelectorFromString(@"setLabelHidden:"), (IMP)hookedSetLabelHidden);
    originalIconMoveToWindow = (void *)replace(iconClass, @selector(didMoveToWindow), (IMP)hookedIconMoveToWindow);

    Class folderViewClass = NSClassFromString(@"SBFolderView");
    originalIsPageControlHidden = (void *)replace(folderViewClass, NSSelectorFromString(@"isPageControlHidden"), (IMP)hookedIsPageControlHidden);
    originalSetPageControlHidden = (void *)replace(folderViewClass, NSSelectorFromString(@"setPageControlHidden:"), (IMP)hookedSetPageControlHidden);

    Class dockClass = NSClassFromString(@"SBDockView");
    ivarDockBg = dockClass ? class_getInstanceVariable(dockClass, "_backgroundView") : NULL;
    ivarDockBgImage = dockClass ? class_getInstanceVariable(dockClass, "_backgroundImageView") : NULL;
    originalSetDockAlpha = (void *)replace(dockClass, NSSelectorFromString(@"setBackgroundAlpha:"), (IMP)hookedSetDockAlpha);
    originalDockLayout = (void *)replace(dockClass, @selector(layoutSubviews), (IMP)hookedDockLayout);

    originalBadgeLayout = (void *)replace(NSClassFromString(@"SBIconBadgeView"), @selector(layoutSubviews), (IMP)hookedBadgeLayout);
    originalSetSearchHidden = (void *)replace(rootFolderClass, NSSelectorFromString(@"setSearchHidden:"), (IMP)hookedSetSearchHidden);
    originalPresentSpotlight = (void *)replace(NSClassFromString(@"SBHIconManager"),
        NSSelectorFromString(@"presentSpotlightFromSource:animated:completionHandler:"), (IMP)hookedPresentSpotlight);
    originalCTALayout = (void *)replace(NSClassFromString(@"SBUICallToActionLabel"), @selector(layoutSubviews), (IMP)hookedCTALayout);

    Class ccButtonClass = NSClassFromString(@"CCUIButtonModuleView");
    originalCCButtonLayout = (void *)replace(ccButtonClass, @selector(layoutSubviews), (IMP)hookedCCButtonLayout);
    Class ccRoundClass = NSClassFromString(@"CCUIRoundButton");
    ivarCCRoundSel = ccRoundClass ? class_getInstanceVariable(ccRoundClass, "_selectedStateBackgroundView") : NULL;
    ivarCCRoundAlt = ccRoundClass ? class_getInstanceVariable(ccRoundClass, "_alternateSelectedStateBackgroundView") : NULL;
    ivarCCRoundNormal = ccRoundClass ? class_getInstanceVariable(ccRoundClass, "_normalStateBackgroundView") : NULL;
    ivarCCRoundGlyph = ccRoundClass ? class_getInstanceVariable(ccRoundClass, "_glyphImageView") : NULL;
    ivarCCRoundSelGlyph = ccRoundClass ? class_getInstanceVariable(ccRoundClass, "_selectedGlyphView") : NULL;
    originalCCRoundLayout = (void *)replace(ccRoundClass, @selector(layoutSubviews), (IMP)hookedCCRoundLayout);
    Class ccSliderClass = NSClassFromString(@"CCUIContinuousSliderView");
    ivarCCClip = ccSliderClass ? class_getInstanceVariable(ccSliderClass, "_valueIndicatorClippingView") : NULL;
    originalCCSliderLayout = (void *)replace(ccSliderClass, @selector(layoutSubviews), (IMP)hookedCCSliderLayout);
    originalCCMRUSliderLayout = (void *)replace(NSClassFromString(@"MRUContinuousSliderView"), @selector(layoutSubviews), (IMP)hookedCCMRUSliderLayout);
    originalCCContentLayout = (void *)replace(NSClassFromString(@"CCUIContentModuleContentContainerView"), @selector(layoutSubviews), (IMP)hookedCCContentLayout);

    void *services = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    if (services) {
        terminateApplication = (TerminateFn)dlsym(services, "SBSApplicationTerminationAssertionCreateWithError");
        releaseTermination = (ReleaseTerminationFn)dlsym(services, "SBSApplicationTerminationAssertionInvalidate");
        launchApplication = (LaunchAppFn)dlsym(services, "SBSLaunchApplicationWithIdentifier");
    }
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, coldStartRequested,
        CFSTR("com.meow.ios20ss.coldstart"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, respringRequested,
        CFSTR("com.meow.ios20ss.respring"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}

void I20UpdateExtras(NSDictionary *preferences) {
    BOOL newNoDim = [preferences[@"NoStackDimming"] boolValue];
    if (noDimming && !newNoDim) {
        for (UIView *overlay in dimmingViews.keyEnumerator.allObjects) {
            overlay.hidden = [[dimmingViews objectForKey:overlay] boolValue];
        }
        [dimmingViews removeAllObjects];
    }
    if (newNoDim && !noDimming) {
        for (UIView *view in notifications.allObjects) hideDimming(view);
    }
    noDimming = newNoDim;

    BOOL newBlur = [preferences[@"NotifHideBlur"] boolValue];
    BOOL newHideIcon = [preferences[@"NotifHideIcon"] boolValue];
    BOOL newCircle = [preferences[@"NotifCircleIcon"] boolValue];
    id radiusVal = preferences[@"NotifIconRadius"];
    double rawRadius = [radiusVal respondsToSelector:@selector(doubleValue)] ? [radiusVal doubleValue] : -1.0;
    CGFloat newRadius = (isfinite(rawRadius) && rawRadius >= 0.0) ? fmin(24.0, rawRadius) : -1.0;
    id autoHideVal = preferences[@"NotifAutoHideSeconds"];
    double rawHide = [autoHideVal respondsToSelector:@selector(doubleValue)] ? [autoHideVal doubleValue] : 0.0;
    double newAutoHide = (isfinite(rawHide) && rawHide > 0.0) ? fmin(30.0, fmax(1.0, rawHide)) : 0.0;
    BOOL newAutoClear = [preferences[@"NotifAutoClearRead"] boolValue];
    BOOL newHideLocked = [preferences[@"NotifHideTextLocked"] boolValue];
    BOOL blurChanged = (newBlur != notifHideBlur);
    BOOL contentChanged = (newHideIcon != notifHideIcon) || (newCircle != notifCircleIcon) ||
        (newRadius != notifIconRadius) || (newHideLocked != notifHideTextLocked);

    notifHideBlur = newBlur;
    notifHideIcon = newHideIcon;
    notifCircleIcon = newCircle;
    notifIconRadius = newRadius;
    notifAutoHideSeconds = newAutoHide;
    notifAutoClearRead = newAutoClear;
    notifHideTextLocked = newHideLocked;
    id overridesObj = preferences[@"AppOverrides"];
    notifAppOverrides = [overridesObj isKindOfClass:NSDictionary.class] ? overridesObj : @{};
    rebuildNotifRules(notifAppOverrides);
    if (blurChanged) {
        for (UIView *view in notifications.allObjects) applyNotifBlur(view);
    }
    if (contentChanged) {
        for (UIView *content in notifContentViews.allObjects) applyNotifContent(content);
    }

    BOOL newHideHome = [preferences[@"HideHomeBar"] boolValue];
    if (hideHomeBar && !newHideHome) {
        hideHomeBar = NO;
        for (UIView *view in savedHomeBarAlpha.keyEnumerator.allObjects) {
            view.alpha = [[savedHomeBarAlpha objectForKey:view] doubleValue];
        }
        [savedHomeBarAlpha removeAllObjects];
    } else if (newHideHome && !hideHomeBar) {
        hideHomeBar = YES;
        for (UIView *view in homeBarViews.allObjects) {
            if (![savedHomeBarAlpha objectForKey:view] && view.alpha > 0.01) {
                [savedHomeBarAlpha setObject:@(view.alpha) forKey:view];
            }
            view.alpha = 0.0;
        }
    } else {
        hideHomeBar = newHideHome;
    }

    hideBreadcrumbs = [preferences[@"HideBreadcrumbs"] boolValue];

    BOOL newFolders = [preferences[@"TransparentFolders"] boolValue];
    if (transparentFolders && !newFolders) {
        transparentFolders = NO;
        for (UIView *view in savedFolderHidden.keyEnumerator.allObjects) {
            view.hidden = [[savedFolderHidden objectForKey:view] boolValue];
        }
        [savedFolderHidden removeAllObjects];
        for (UIView *view in savedFolderBgColors.keyEnumerator.allObjects) {
            id orig = [savedFolderBgColors objectForKey:view];
            view.backgroundColor = orig == NSNull.null ? nil : orig;
        }
        [savedFolderBgColors removeAllObjects];
    } else if (newFolders && !transparentFolders) {
        transparentFolders = YES;
        for (UIView *view in folderViews.allObjects) applyFolderTransparency(view);
    } else {
        transparentFolders = newFolders;
    }

    doubleTapWake = [preferences[@"DoubleTapToWake"] boolValue];
    for (UITapGestureRecognizer *tap in wakeRecognizers.allObjects) {
        tap.enabled = doubleTapWake;
    }

    disableTodayView = [preferences[@"DisableTodayView"] boolValue];
    disableAppLibrary = [preferences[@"DisableAppLibrary"] boolValue];

    BOOL newHideLabels = [preferences[@"HideAppLabels"] boolValue];
    if (newHideLabels != hideAppLabels) {
        hideAppLabels = newHideLabels;
        if (originalSetLabelHidden) {
            for (UIView *iconView in trackedIconViews.allObjects) {
                BOOL target = hideAppLabels ? YES : [[savedLabelHidden objectForKey:iconView] boolValue];
                originalSetLabelHidden(iconView, @selector(setLabelHidden:), target);
                if ([iconView respondsToSelector:@selector(_updateLabel)]) [iconView _updateLabel];
            }
        }
    }

    BOOL newHideDots = [preferences[@"HidePageDots"] boolValue];
    if (newHideDots != hidePageDots) {
        hidePageDots = newHideDots;
        if (originalSetPageControlHidden) {
            for (UIView *fv in trackedFolderViews.allObjects) {
                BOOL target = hidePageDots ? YES : [[savedPageControlHidden objectForKey:fv] boolValue];
                originalSetPageControlHidden(fv, @selector(setPageControlHidden:), target);
            }
        }
    }

    BOOL newHideDock = [preferences[@"HideDockBackground"] boolValue];
    if (newHideDock != hideDockBg) {
        hideDockBg = newHideDock;
        for (UIView *dock in dockViews.allObjects) {
            if (hideDockBg) {
                applyDockBg(dock);
            } else {
                NSNumber *orig = [savedDockAlpha objectForKey:dock];
                if (originalSetDockAlpha) originalSetDockAlpha(dock, @selector(setBackgroundAlpha:), orig ? orig.doubleValue : 1.0);
                setDockSubviewsHidden(dock, NO);
            }
        }
    }

    BOOL newHideDockView = [preferences[@"HideDock"] boolValue];
    if (newHideDockView != hideDock) {
        hideDock = newHideDockView;
        for (UIView *dock in dockViews.allObjects) {
            if (hideDock) {
                if (![savedDockViewAlpha objectForKey:dock]) [savedDockViewAlpha setObject:@(dock.alpha) forKey:dock];
                dock.alpha = 0.0;
            } else {
                NSNumber *orig = [savedDockViewAlpha objectForKey:dock];
                dock.alpha = orig ? orig.doubleValue : 1.0;
                [savedDockViewAlpha removeObjectForKey:dock];
            }
        }
        if (!hideDock) [savedDockViewAlpha removeAllObjects];
    }

    BOOL newDisableSpotlight = [preferences[@"DisableSpotlight"] boolValue];
    if (newDisableSpotlight != disableSpotlight) {
        disableSpotlight = newDisableSpotlight;
        if (originalSetSearchHidden) {
            for (UIView *rv in trackedRootFolderViews.allObjects) {
                BOOL target = disableSpotlight ? YES : [[savedSearchHidden objectForKey:rv] boolValue];
                originalSetSearchHidden(rv, @selector(setSearchHidden:), target);
            }
        }
    }

    BOOL newHideUnlockPrompt = [preferences[@"HideUnlockPrompt"] boolValue];
    if (newHideUnlockPrompt != hideUnlockPrompt) {
        hideUnlockPrompt = newHideUnlockPrompt;
        for (UIView *cta in callToActionViews.allObjects) {
            if (hideUnlockPrompt) {
                if (![savedCallToActionHidden objectForKey:cta]) [savedCallToActionHidden setObject:@(cta.hidden) forKey:cta];
                cta.hidden = YES;
            } else {
                NSNumber *orig = [savedCallToActionHidden objectForKey:cta];
                cta.hidden = orig ? orig.boolValue : NO;
            }
        }
        if (!hideUnlockPrompt) [savedCallToActionHidden removeAllObjects];
    }

    BOOL newHideBadges = [preferences[@"HideBadges"] boolValue];
    if (newHideBadges != hideBadges) {
        hideBadges = newHideBadges;
        for (UIView *badge in badgeViews.allObjects) {
            if (hideBadges) {
                if (![savedBadgeHidden objectForKey:badge]) [savedBadgeHidden setObject:@(badge.hidden) forKey:badge];
                badge.hidden = YES;
            } else {
                NSNumber *orig = [savedBadgeHidden objectForKey:badge];
                badge.hidden = orig ? orig.boolValue : NO;
            }
        }
        if (!hideBadges) [savedBadgeHidden removeAllObjects];
    }

    id namesObj = preferences[@"AppNames"];
    NSDictionary *newNames = [namesObj isKindOfClass:NSDictionary.class] ? namesObj : @{};
    if (![newNames isEqualToDictionary:appNames ?: @{}]) {
        appNames = [newNames copy];
        for (UIView *iconView in trackedIconViews.allObjects) {
            if ([iconView respondsToSelector:@selector(_updateLabel)]) [iconView _updateLabel];
        }
    }

    appActions = originalActivate && [preferences[@"AppActionsEnabled"] boolValue];

    ccPrefs = preferences;
    ccEnabled = [preferences[@"CCEnabled"] boolValue];
    ccRGBEnabled = ccEnabled && [preferences[@"CCRGB"] boolValue];
    ccShimmerEnabled = ccEnabled && [preferences[@"CCShimmer"] boolValue];
    id coloredIconsPref = preferences[@"CCColoredIcons"];
    ccColoredIcons = coloredIconsPref ? [coloredIconsPref boolValue] : YES;
    ccStaticColor = ccHexColor(preferences[@"CCColor"]) ?: [UIColor systemBlueColor];
    ccShimmerSpeedValue = ccClampedDouble(preferences[@"CCShimmerSpeed"], 2.0, 0.5, 5.0);
    ccShimmerStrengthValue = ccClampedDouble(preferences[@"CCShimmerStrength"], 0.35, 0.05, 0.8);
    ccTintOpacityValue = ccClampedDouble(preferences[@"CCTintOpacity"], 0.18, 0.0, 0.5);
    if (ccRGBEnabled) {
        ccUpdateTimer();
        ccApplyAllStyles();
    } else {
        ccUpdateTimer();
        ccApplyAllStyles();
    }
}
