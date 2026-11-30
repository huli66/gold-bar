#import <Foundation/Foundation.h>
#import <ServiceManagement/ServiceManagement.h>
#include <string.h>

// SMAppServiceStatus is exposed by the macOS 13 SDK and later.
int goldbarLoginStatus(void) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            if ([NSBundle.mainBundle.bundleURL.pathExtension isEqualToString:@"app"]) {
                return (int)SMAppService.mainAppService.status;
            }
        }
        return -1;
    }
}

char *goldbarSetLogin(int enabled) {
    @autoreleasepool {
        if (@available(macOS 13.0, *)) {
            NSError *error = nil;
            SMAppService *service = SMAppService.mainAppService;
            BOOL ok = enabled ? [service registerAndReturnError:&error]
                              : [service unregisterAndReturnError:&error];
            if (ok || (enabled && (service.status == SMAppServiceStatusEnabled ||
                                   service.status == SMAppServiceStatusRequiresApproval)) ||
                (!enabled && service.status == SMAppServiceStatusNotRegistered)) {
                return NULL;
            }
            return strdup((error.localizedDescription ?: @"系统未能更新登录项").UTF8String);
        }
        return strdup("需要 macOS 13 或更高版本");
    }
}

void goldbarOpenLoginSettings(void) {
    if (@available(macOS 13.0, *)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [SMAppService openSystemSettingsLoginItems];
        });
    }
}
