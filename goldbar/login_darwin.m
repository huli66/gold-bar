#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>

static NSString *const loginTitle = @"登录时启动";

API_AVAILABLE(macos(13.0))
@interface GoldBarLoginMenu : NSObject {
    NSMenuItem *toggle;
    NSMenuItem *settings;
    NSMenuItem *failure;
}
@end

@implementation GoldBarLoginMenu
- (void)refresh {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-v"]) NSLog(@"GoldBar login status %ld", (long)status);
    BOOL pending = status == SMAppServiceStatusRequiresApproval;
    toggle.state = pending ? NSControlStateValueMixed :
        (status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff);
    toggle.toolTip = pending ? @"点击取消待批准的登录项" : @"登录 Mac 时打开 GoldBar";
    settings.hidden = !pending;
}

// The tray creates Quit immediately after the platform-specific menu section.
// Attach targets while building the menu, before AppKit begins tracking it.
- (void)menuItemAdded:(NSNotification *)notification {
    NSMenu *menu = notification.object;
    NSInteger index = [notification.userInfo[@"NSMenuItemIndex"] integerValue];
    if (![[menu itemAtIndex:index].title isEqualToString:@"退出"]) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSMenuDidAddItemNotification object:nil];
    toggle = [menu insertItemWithTitle:loginTitle action:@selector(toggleLogin:) keyEquivalent:@"" atIndex:index];
    toggle.target = self;
    settings = [menu insertItemWithTitle:@"登录项待批准，前往系统设置…" action:@selector(openSettings:) keyEquivalent:@"" atIndex:index + 1];
    settings.target = self;
    failure = [menu insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:index + 2];
    failure.enabled = NO;
    failure.hidden = YES;
    [self refresh];
    [center addObserver:self selector:@selector(menuOpening:) name:NSMenuDidBeginTrackingNotification object:nil];
}

- (void)menuOpening:(NSNotification *)notification {
    [self refresh];
}

- (void)toggleLogin:(id)sender {
    SMAppService *service = SMAppService.mainAppService;
    SMAppServiceStatus before = service.status;
    BOOL removing = before == SMAppServiceStatusEnabled || before == SMAppServiceStatusRequiresApproval;
    NSError *error = nil;
    BOOL ok = removing ? [service unregisterAndReturnError:&error] : [service registerAndReturnError:&error];
    SMAppServiceStatus after = service.status;
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-v"])
        NSLog(@"GoldBar login change %ld -> %ld, success=%d, error=%@", (long)before, (long)after, ok, error);
    BOOL reached = removing ? after == SMAppServiceStatusNotRegistered :
        (after == SMAppServiceStatusEnabled || after == SMAppServiceStatusRequiresApproval);
    if (!ok && !reached) {
        failure.title = [@"登录项设置失败：" stringByAppendingString:error.localizedDescription ?: @"系统未能更新登录项"];
    }
    failure.hidden = ok || reached;
    [self refresh];
}

- (void)openSettings:(id)sender {
    [SMAppService openSystemSettingsLoginItems];
}
@end

void goldbarAddLoginBeforeQuit(void) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            if (![NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"]) return;
            static GoldBarLoginMenu *observer;
            observer = [GoldBarLoginMenu new];
            [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(menuItemAdded:)
                                                      name:NSMenuDidAddItemNotification object:nil];
        }
    }
}
