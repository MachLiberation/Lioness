#import <AppKit/AppKit.h>
#import "MenuExtras/Artwork.h"
#import "MenuExtras/Hardware.h"
#import "MenuExtras/Menus.h"
#import "MenuExtras/Presentation.h"
#import "../Shared/MenuExtrasNotifications.h"
#import "../Shared/StatusItemMetrics.h"

@interface LionessMenuExtras : NSObject <NSApplicationDelegate>
@end

@implementation LionessMenuExtras {
    NSMutableDictionary<NSString *, NSStatusItem *> *_items;
    MenuExtrasArtwork *_artwork;
    MenuExtrasHardware *_hardware;
    MenuExtrasMenus *_menus;
    NSSet<NSString *> *_controlCenterExtras;
    NSStatusItem *_notificationCenterItem;
    NSStatusItem *_notificationCenterSpacer;
    BOOL _timeMachineVisible;
    BOOL _ejectVisible;
    BOOL _trackingMenu;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _items = [NSMutableDictionary dictionary];
        _artwork = [MenuExtrasArtwork new];
        _hardware = [[MenuExtrasHardware alloc] initWithArtwork:_artwork];
        _menus = [MenuExtrasMenus new];
    }
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    installCompactStatusItemPadding();
    [self addNotificationCenter];

    [NSDistributedNotificationCenter.defaultCenter addObserver:self
                                                      selector:@selector(extraVisibilityChanged:)
                                                          name:menuExtrasVisibilityChanged
                                                        object:nil
                                            suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];

    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    [workspace addObserver:self selector:@selector(volumesChanged:) name:NSWorkspaceDidMountNotification object:nil];
    [workspace addObserver:self selector:@selector(volumesChanged:) name:NSWorkspaceDidUnmountNotification object:nil];

    __weak LionessMenuExtras *weakSelf = self;
    [_hardware observeChanges:^(NSString *name) {
        [weakSelf updateHardwareItem:name];
    }];

    [self volumesChanged:nil];
    [self refreshPreferencesAndRadios];

    NSTimer *clock = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(clockTick:) userInfo:nil repeats:YES];
    NSTimer *preferences = [NSTimer timerWithTimeInterval:5.0 target:self selector:@selector(preferencesTick:) userInfo:nil repeats:YES];

    [NSRunLoop.mainRunLoop addTimer:clock forMode:NSRunLoopCommonModes];
    [NSRunLoop.mainRunLoop addTimer:preferences forMode:NSRunLoopCommonModes];
}

- (void)addNotificationCenter {
    NSImage *glyph = notificationCenterImage(@"menuitemNormal.tiff");
    if (!glyph) return;

    _notificationCenterSpacer = [NSStatusBar.systemStatusBar statusItemWithLength:16.0];
    _notificationCenterSpacer.autosaveName = @"Lioness.notificationCenterSpacer";
    _notificationCenterSpacer.button.enabled = NO;

    _notificationCenterItem = [NSStatusBar.systemStatusBar statusItemWithLength:30.0];
    _notificationCenterItem.autosaveName = @"Lioness.notificationCenter";

    NSStatusBarButton *button = _notificationCenterItem.button;
    button.imageScaling = NSImageScaleNone;
    setMenuExtraImage(button, glyph, @"Notification Center");
    button.alternateImage = notificationCenterImage(@"menuitemPressed.tiff");
    button.target = self;
    button.action = @selector(toggleNotificationCenter:);
}

- (void)toggleNotificationCenter:(id)sender {
    [NSDistributedNotificationCenter.defaultCenter postNotificationName:notificationCenterToggle object:nil userInfo:nil deliverImmediately:YES];
}

- (void)extraVisibilityChanged:(NSNotification *)notification {
    NSString *names = notification.object;
    if (![names isKindOfClass:NSString.class]) return;

    _controlCenterExtras = [NSSet setWithArray:[names componentsSeparatedByString:@","]];
    [self syncExtraVisibility];
}

- (void)volumesChanged:(NSNotification *)notification {
    BOOL visible = ejectableVolumes().count > 0;
    if (_ejectVisible == visible) return;

    _ejectVisible = visible;
    [self syncExtraVisibility];
}

- (void)syncExtraVisibility {
    NSMutableSet<NSString *> *visible = [NSMutableSet setWithSet:_controlCenterExtras ?: [NSSet set]];
    if (_timeMachineVisible) [visible addObject:@"timemachine"];
    if (_ejectVisible) [visible addObject:@"eject"];

    NSStatusBar *bar = NSStatusBar.systemStatusBar;
    for (NSString *name in menuExtraNames()) {
        NSStatusItem *item = _items[name];

        if (![visible containsObject:name]) {
            if (item) {
                [bar removeStatusItem:item];
                [_items removeObjectForKey:name];
            }
            continue;
        }

        if (item) continue;

        item = [bar statusItemWithLength:NSVariableStatusItemLength];
        item.autosaveName = [@"Lioness." stringByAppendingString:name];
        styleMenuExtraButton(item.button);
        item.button.identifier = name;
        item.button.target = self;
        item.button.action = @selector(showExtraMenu:);

        _items[name] = item;
        [self configureItem:item name:name];
    }
}

- (void)configureItem:(NSStatusItem *)item name:(NSString *)name {
    if ([name isEqualToString:@"clock"]) {
        [_artwork refreshClock:item];
        return;
    }

    NSDictionary<NSString *, NSArray<NSString *> *> *fixedIcons = @{
        @"displays" : @[ @"Displays.menu", @"display.pdf", @"Displays" ],
        @"timemachine" : @[ @"TimeMachine.menu", @"TMRotatingArrow.pdf", @"Time Machine" ],
        @"eject" : @[ @"Eject.menu", @"Eject.pdf", @"Eject Volumes" ],
    };
    NSArray<NSString *> *icon = fixedIcons[name];
    if (icon) {
        setMenuExtraImage(item.button, [_artwork imageForBundle:icon[0] asset:icon[1]], icon[2]);
        setMenuExtraLength(item, menuExtraLength(name, item.button));
        return;
    }

    [_hardware updateItem:item];
}

- (void)clockTick:(NSTimer *)timer {
    [_artwork refreshClock:_items[@"clock"]];
}

- (void)preferencesTick:(NSTimer *)timer {
    [self refreshPreferencesAndRadios];
}

- (void)refreshPreferencesAndRadios {
    if (!_controlCenterExtras)
        [NSDistributedNotificationCenter.defaultCenter postNotificationName:menuExtrasVisibilityRequest object:nil userInfo:nil deliverImmediately:YES];

    CFPreferencesSynchronize(CFSTR("com.apple.controlcenter"), kCFPreferencesCurrentUser, kCFPreferencesCurrentHost);
    BOOL visible = controlCenterPreference(CFSTR("TimeMachine")).integerValue == 2;
    if (_timeMachineVisible != visible) {
        _timeMachineVisible = visible;
        [self syncExtraVisibility];
    }

    for (NSString *name in @[ @"battery", @"volume", @"wifi", @"bluetooth" ]) [self updateHardwareItem:name];
}

- (void)updateHardwareItem:(NSString *)name {
    [_hardware updateItem:_items[name]];
}

- (void)showExtraMenu:(NSStatusBarButton *)button {
    if (_trackingMenu) return;

    NSString *name = button.identifier;
    _trackingMenu = YES;

    @try {
        NSMenu *menu = [[NSMenu alloc] initWithTitle:name];
        menu.autoenablesItems = NO;
        if (![_hardware populateMenu:menu]) [_menus populateMenu:menu];
        presentMenuExtra(menu, button);
    } @finally {
        _trackingMenu = NO;
    }
}

@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) LionessMenuExtras *controller = [LionessMenuExtras new];
        app.delegate = controller;
        [app run];
    }
    return 0;
}
