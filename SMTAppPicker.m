#import "SMTAppPicker.h"
#import "SMTSpringBoard.h"

static UIWindow *gPickerWindow;
static __weak UIWindow *gPreviousKeyWindow;
static __weak SMTAppPicker *gCurrentPicker;

static void SMTTearDownPickerWindow(void) {
    [gPickerWindow endEditing:YES];
    gPickerWindow.hidden = YES;
    gPickerWindow = nil;
    [gPreviousKeyWindow makeKeyWindow];
}

// Holds a row's place until its icon has loaded. Same size as the icons, so rows don't shift.
static UIImage *SMTPlaceholderIcon(void) {
    static UIImage *placeholder;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGRect bounds = CGRectMake(0, 0, 29, 29);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:bounds];
        placeholder = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:0.5 alpha:0.25] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:6.5] fill];
        }];
    });
    return placeholder;
}

@interface SMTAppEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *bundleID;
@end

@implementation SMTAppEntry
@end

@interface SMTAppPicker () <UISearchResultsUpdating, UIAdaptivePresentationControllerDelegate>
@end

@implementation SMTAppPicker {
    NSSet<NSString *> *_excluded;
    void (^_completion)(NSString *);
    NSArray<SMTAppEntry *> *_apps;
    NSArray<SMTAppEntry *> *_filtered;
    dispatch_queue_t _iconQueue;
    NSMutableSet<NSString *> *_loadingIcons;
    BOOL _finished;
}

+ (void)presentFromView:(UIView *)view excluding:(NSSet<NSString *> *)excluded completion:(void (^)(NSString *))completion {
    UIWindowScene *scene = view.window.windowScene;
    if (gPickerWindow || !scene) return;

    gPreviousKeyWindow = view.window;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = UIWindowLevelAlert + 1;
    window.backgroundColor = [UIColor clearColor];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    window.rootViewController = root;
    gPickerWindow = window;
    [window makeKeyAndVisible];

    SMTAppPicker *picker = [[SMTAppPicker alloc] initWithExcluded:excluded completion:completion];
    gCurrentPicker = picker;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.presentationController.delegate = picker;
    [root presentViewController:nav animated:YES completion:nil];
}

+ (BOOL)dismissCurrentAnimated:(BOOL)animated {
    SMTAppPicker *picker = gCurrentPicker;
    if (!gPickerWindow || !picker) return NO;
    [picker finishWithBundleID:nil animated:animated];
    return YES;
}

- (instancetype)initWithExcluded:(NSSet<NSString *> *)excluded completion:(void (^)(NSString *))completion {
    if (!(self = [super initWithStyle:UITableViewStylePlain])) return nil;
    _excluded = [excluded copy];
    _completion = [completion copy];
    _apps = @[];
    _filtered = @[];
    _iconQueue = dispatch_queue_create("com.adarsh.summit.icons", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    _loadingIcons = [NSMutableSet set];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Add to Stack";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self
                                                                                          action:@selector(cancel)];
    self.tableView.rowHeight = 56;

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"Search Apps";
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    [self loadApps];
}

- (void)loadApps {
    NSSet *excluded = _excluded;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<SMTAppEntry *> *apps = [NSMutableArray array];
        for (LSApplicationProxy *proxy in [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] allInstalledApplications]) {
            NSString *bundleID = proxy.applicationIdentifier;
            NSString *type = proxy.applicationType;
            if (!bundleID.length || [excluded containsObject:bundleID]) continue;
            if (![type isEqualToString:@"User"] && ![type isEqualToString:@"System"]) continue;
            if ([proxy.appTags containsObject:@"hidden"]) continue;

            SMTAppEntry *entry = [[SMTAppEntry alloc] init];
            entry.bundleID = bundleID;
            entry.name = proxy.localizedName.length ? proxy.localizedName : bundleID;
            [apps addObject:entry];
        }
        [apps sortUsingComparator:^NSComparisonResult(SMTAppEntry *a, SMTAppEntry *b) {
            return [a.name localizedCaseInsensitiveCompare:b.name];
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            [self showApps:apps];
        });
    });
}

- (void)showApps:(NSArray<SMTAppEntry *> *)apps {
    // Leave out internal apps, which have no icon on the Home Screen or in the App Library.
    NSPredicate *hasIcon = [NSPredicate predicateWithBlock:^BOOL(SMTAppEntry *entry, NSDictionary *bindings) {
        return SMTIconForBundleID(entry.bundleID) != nil;
    }];
    NSArray<SMTAppEntry *> *usable = [apps filteredArrayUsingPredicate:hasIcon];
    _apps = usable.count ? usable : apps;
    [self updateSearchResultsForSearchController:self.navigationItem.searchController];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = [searchController.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!query.length) {
        _filtered = _apps;
    } else {
        NSPredicate *predicate = [NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR bundleID CONTAINS[cd] %@", query, query];
        _filtered = [_apps filteredArrayUsingPredicate:predicate];
    }
    [self.tableView reloadData];
}

#pragma mark Icons

- (void)loadIconForBundleID:(NSString *)bundleID {
    if ([_loadingIcons containsObject:bundleID]) return;
    [_loadingIcons addObject:bundleID];

    __weak SMTAppPicker *weakSelf = self;
    dispatch_async(_iconQueue, ^{
        if (!weakSelf) return; // the picker has been closed
        UIImage *icon = SMTLoadRowIcon(bundleID);
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf didLoadIcon:icon forBundleID:bundleID];
        });
    });
}

- (void)didLoadIcon:(UIImage *)icon forBundleID:(NSString *)bundleID {
    [_loadingIcons removeObject:bundleID];
    if (!icon) return;

    for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
        if (indexPath.row >= (NSInteger)_filtered.count) continue;
        if (![_filtered[indexPath.row].bundleID isEqualToString:bundleID]) continue;
        [self.tableView cellForRowAtIndexPath:indexPath].imageView.image = icon;
    }
}

#pragma mark Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _filtered.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuseID = @"SMTAppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseID];

    SMTAppEntry *entry = _filtered[indexPath.row];
    UIImage *icon = SMTCachedRowIcon(entry.bundleID);
    if (!icon) [self loadIconForBundleID:entry.bundleID];
    cell.imageView.image = icon ?: SMTPlaceholderIcon();
    cell.textLabel.text = entry.name;
    cell.detailTextLabel.text = entry.bundleID;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self finishWithBundleID:_filtered[indexPath.row].bundleID animated:YES];
}

#pragma mark Finishing

- (void)cancel {
    [self finishWithBundleID:nil animated:YES];
}

- (void)finishWithBundleID:(NSString *)bundleID animated:(BOOL)animated {
    if (_finished) return;
    _finished = YES;

    void (^completion)(NSString *) = _completion;
    void (^finish)(void) = ^{
        SMTTearDownPickerWindow();
        if (completion) completion(bundleID);
    };
    if (animated) {
        [self.navigationController dismissViewControllerAnimated:YES completion:finish];
    } else {
        [self.navigationController dismissViewControllerAnimated:NO completion:nil];
        finish();
    }
}

// Swipe-down dismissal of the sheet.
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (_finished) return;
    _finished = YES;
    SMTTearDownPickerWindow();
    if (_completion) _completion(nil);
}

@end
