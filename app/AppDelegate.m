#import "AppDelegate.h"
#import "NFCForgeUI.h"
#import "ReadVaultViewController.h"
#import "WriteConsoleViewController.h"
#import "EmulateViewController.h"
#import "RFLabViewController.h"

@implementation AppDelegate

- (UINavigationController *)wrapController:(UIViewController *)vc
                                     title:(NSString *)title
                                     image:(NSString *)sfImage
                             selectedImage:(NSString *)sfSelected
                                       tag:(NSInteger)tag {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.navigationBar.prefersLargeTitles = YES;
    UINavigationBarAppearance *navApp = [[UINavigationBarAppearance alloc] init];
    [navApp configureWithDefaultBackground];
    nav.navigationBar.standardAppearance = navApp;
    nav.navigationBar.scrollEdgeAppearance = navApp;
    nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:title
                                                   image:[UIImage systemImageNamed:sfImage]
                                           selectedImage:[UIImage systemImageNamed:sfSelected]];
    nav.tabBarItem.tag = tag;
    return nav;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.window.tintColor = [NFCForgeTheme accentBlue];

    ReadVaultViewController *readVC = [[ReadVaultViewController alloc] init];
    UINavigationController *readNav = [self wrapController:readVC
                                                     title:@"卡包"
                                                     image:@"wallet.pass"
                                             selectedImage:@"wallet.pass.fill"
                                                       tag:0];

    WriteConsoleViewController *writeVC = [[WriteConsoleViewController alloc] init];
    UINavigationController *writeNav = [self wrapController:writeVC
                                                      title:@"写入与指令"
                                                      image:@"square.and.pencil"
                                              selectedImage:@"square.and.pencil"
                                                        tag:1];

    EmulateViewController *emuVC = [[EmulateViewController alloc] init];
    UINavigationController *emuNav = [self wrapController:emuVC
                                                    title:@"卡模拟"
                                                    image:@"wave.3.right.circle"
                                            selectedImage:@"wave.3.right.circle.fill"
                                                      tag:2];

    RFLabViewController *labVC = [[RFLabViewController alloc] init];
    UINavigationController *labNav = [self wrapController:labVC
                                                    title:@"射频实验室"
                                                    image:@"antenna.radiowaves.left.and.right"
                                            selectedImage:@"antenna.radiowaves.left.and.right"
                                                      tag:3];

    UITabBarController *tabs = [[UITabBarController alloc] init];
    UITabBarAppearance *tabApp = [[UITabBarAppearance alloc] init];
    [tabApp configureWithDefaultBackground];
    tabs.tabBar.standardAppearance = tabApp;
    if (@available(iOS 15.0, *)) {
        tabs.tabBar.scrollEdgeAppearance = tabApp;
    }
    tabs.tabBar.tintColor = [NFCForgeTheme accentBlue];
    tabs.viewControllers = @[readNav, writeNav, emuNav, labNav];

    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    return YES;
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    (void)app; (void)options;
    if (![[url.scheme lowercaseString] isEqualToString:@"nfcforge"]) return NO;
    UITabBarController *tabs = (UITabBarController *)self.window.rootViewController;
    if (![tabs isKindOfClass:[UITabBarController class]]) return NO;

    NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary<NSString *, NSString *> *q = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in comps.queryItems) {
        if (item.name && item.value) q[item.name.lowercaseString] = item.value;
    }

    NSString *host = url.host.lowercaseString ?: @"";
    if ([host isEqualToString:@"emulate"] && tabs.viewControllers.count >= 3) {
        UINavigationController *emuNav = tabs.viewControllers[2];
        EmulateViewController *emuVC = (EmulateViewController *)emuNav.viewControllers.firstObject;
        if ([emuVC isKindOfClass:[EmulateViewController class]]) {
            tabs.selectedIndex = 2;
            NFCForgeVault *v = [NFCForgeVault sharedVault];
            NFCForgeTagEntry *entry = nil;
            if (q[@"id"].length) entry = [v entryWithID:q[@"id"]];
            else if (q[@"name"].length) entry = [v entryWithName:q[@"name"]];
            else if (q[@"uid"].length) {
                entry = [[NFCForgeTagEntry alloc] init];
                entry.name = [NSString stringWithFormat:@"快捷模拟 [%@]", q[@"uid"]];
                entry.technology = 1;
                entry.uidHex = q[@"uid"];
            }
            NSInteger secs = q[@"seconds"].length ? [q[@"seconds"] integerValue] : 30;
            if (entry) {
                [emuVC preloadAndStartEmulationForEntry:entry autoStopSeconds:secs];
            }
            return YES;
        }
    } else if ([host isEqualToString:@"read"] && tabs.viewControllers.count >= 1) {
        tabs.selectedIndex = 0;
        return YES;
    }
    return NO;
}

@end
