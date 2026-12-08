#import "Menus.h"

@interface MenuExtraSettings : NSObject
- (void)open:(NSMenuItem *)item;
@end

@implementation MenuExtraSettings
- (void)open:(NSMenuItem *)item {
    NSString *address = [@"x-apple.systempreferences:" stringByAppendingString:item.representedObject];
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:address]];
}
@end

NSMenuItem *addExtraAction(NSMenu *menu, NSString *title, id target, SEL action, id object) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target = target;
    item.representedObject = object;
    item.enabled = action != NULL;
    [menu addItem:item];
    return item;
}

NSMenuItem *addExtraStatus(NSMenu *menu, NSString *title) { return addExtraAction(menu, title, nil, NULL, nil); }

void addExtraSettings(NSMenu *menu, NSString *title, NSString *pane) {
    static MenuExtraSettings *settings;
    if (!settings) settings = [MenuExtraSettings new];
    if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    addExtraAction(menu, title, settings, @selector(open:), pane);
}

NSArray<NSURL *> *ejectableVolumes(void) {
    NSArray *keys = @[ NSURLVolumeIsEjectableKey, NSURLVolumeIsLocalKey ];
    NSArray *volumes = [NSFileManager.defaultManager mountedVolumeURLsIncludingResourceValuesForKeys:keys options:NSVolumeEnumerationSkipHiddenVolumes];
    NSMutableArray *result = [NSMutableArray array];
    for (NSURL *volume in volumes) {
        NSDictionary *values = [volume resourceValuesForKeys:keys error:NULL];
        if ([values[NSURLVolumeIsEjectableKey] boolValue] && [values[NSURLVolumeIsLocalKey] boolValue]) [result addObject:volume];
    }
    return result;
}

@implementation MenuExtrasMenus {
    NSString *_backupStatus;
    NSTask *_backupTask;
    __weak NSMenuItem *_backupStatusItem;
}

- (void)addDisplaysToMenu:(NSMenu *)menu {
    for (NSScreen *screen in NSScreen.screens) {
        NSSize size = screen.frame.size;
        NSString *title = [NSString stringWithFormat:@"%@ (%g × %g)", screen.localizedName, size.width, size.height];
        addExtraStatus(menu, title);
    }
    addExtraSettings(menu, @"Display Settings…", @"com.apple.Displays-Settings.extension");
}

- (void)refreshTimeMachineMenu:(NSMenuItem *)status {
    _backupStatusItem = status;
    if (_backupTask) return;

    NSTask *task = [NSTask new];
    NSPipe *output = [NSPipe pipe];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/tmutil"];
    task.arguments = @[ @"status" ];
    task.standardOutput = output;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;

    __weak MenuExtrasMenus *weakSelf = self;
    task.terminationHandler = ^(NSTask *finished) {
        NSData *data = [output.fileHandleForReading readDataToEndOfFile];
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSRange opening = [text rangeOfString:@"{"];

        NSDictionary *result = nil;
        if (finished.terminationStatus == 0 && text.length && opening.location != NSNotFound) {
            NSData *plist = [[text substringFromIndex:opening.location] dataUsingEncoding:NSUTF8StringEncoding];
            id parsed = [NSPropertyListSerialization propertyListWithData:plist options:NSPropertyListImmutable format:NULL error:NULL];
            if ([parsed isKindOfClass:NSDictionary.class]) result = parsed;
        }
        NSString *title = !result ? @"Backup status unavailable" : ([result[@"Running"] boolValue] ? @"Backup in progress" : @"No backup in progress");
        dispatch_async(dispatch_get_main_queue(), ^{
            MenuExtrasMenus *owner = weakSelf;
            if (!owner) return;

            owner->_backupTask = nil;
            owner->_backupStatus = title;
            owner->_backupStatusItem.title = title;
        });
    };

    if ([task launchAndReturnError:NULL])
        _backupTask = task;
    else {
        _backupStatus = @"Backup status unavailable";
        status.title = _backupStatus;
    }
}

- (void)addEjectToMenu:(NSMenu *)menu {
    NSArray<NSURL *> *volumes = ejectableVolumes();
    for (NSURL *url in volumes) {
        NSString *name = nil;
        [url getResourceValue:&name forKey:NSURLVolumeNameKey error:NULL];
        NSString *title = [NSString stringWithFormat:@"Eject %@", name ?: url.lastPathComponent];
        addExtraAction(menu, title, self, @selector(ejectVolume:), url);
    }
    if (!volumes.count) addExtraStatus(menu, @"No Ejectable Volumes");
}

- (void)ejectVolume:(NSMenuItem *)sender {
    NSError *error = nil;
    if ([NSWorkspace.sharedWorkspace unmountAndEjectDeviceAtURL:sender.representedObject error:&error]) return;
    if (error) [[NSAlert alertWithError:error] runModal];
}

- (void)populateMenu:(NSMenu *)menu {
    NSString *name = menu.title;
    if ([name isEqualToString:@"clock"]) {
        NSString *date = [NSDateFormatter localizedStringFromDate:[NSDate date] dateStyle:NSDateFormatterFullStyle timeStyle:NSDateFormatterNoStyle];
        addExtraStatus(menu, date);
        addExtraSettings(menu, @"Date & Time Settings…", @"com.apple.Date-Time-Settings.extension");
    } else if ([name isEqualToString:@"displays"])
        [self addDisplaysToMenu:menu];
    else if ([name isEqualToString:@"timemachine"]) {
        NSMenuItem *status = addExtraStatus(menu, _backupStatus ?: @"Checking backup status…");
        [self refreshTimeMachineMenu:status];
        addExtraSettings(menu, @"Time Machine Settings…", @"com.apple.Time-Machine-Settings.extension");
    } else if ([name isEqualToString:@"eject"])
        [self addEjectToMenu:menu];
}

@end
