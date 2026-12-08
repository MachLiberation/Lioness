#pragma once

static NSString *const menuExtrasVisibilityRequest = @"com.lioness.menu-extras.request-visibility";
static NSString *const menuExtrasVisibilityChanged = @"com.lioness.menu-extras.visibility-changed";
static NSString *const notificationCenterToggle = @"com.lioness.menu-extras.notification-center";

static inline NSArray<NSString *> *menuExtraNames(void) {
    return @[ @"clock", @"battery", @"volume", @"wifi", @"bluetooth", @"displays", @"timemachine", @"eject" ];
}
