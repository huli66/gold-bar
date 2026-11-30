#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>

static NSString *const loginTitle = @"登录时启动";

int goldbarLoginStatus(void) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            if ([NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"]) {
                return SMAppService.mainAppService.status;
            }
        }
        return -1;
    }
}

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

- (void)menuOpening:(NSNotification *)notification {
    NSMenu *menu = notification.object;
    NSMenuItem *item = [menu itemWithTitle:loginTitle];
    if (!item) return;
    if (item != toggle) {
        toggle = item;
        toggle.target = self;
        toggle.action = @selector(toggleLogin:);
        NSInteger next = [menu indexOfItem:item] + 1;
        settings = [menu insertItemWithTitle:@"登录项待批准，前往系统设置…" action:@selector(openSettings:) keyEquivalent:@"" atIndex:next];
        settings.target = self;
        failure = [menu insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:next + 1];
        failure.enabled = NO;
        failure.hidden = YES;
    }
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

void goldbarObserveLoginMenu(void) {
    if (@available(macOS 13.0, *)) {
        // NSMenu posts this on the AppKit thread for each opening, before tracking user input.
        static GoldBarLoginMenu *observer;
        observer = [GoldBarLoginMenu new];
        [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(menuOpening:)
                                                  name:NSMenuDidBeginTrackingNotification object:nil];
    }
}
