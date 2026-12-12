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

@end
