#import "Hardware.h"
#import "Artwork.h"
#import "Menus.h"
#import "../../Shared/MountainLionFonts.h"
#import <AudioToolbox/AudioHardwareService.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <CoreWLAN/CoreWLAN.h>
#import <IOBluetooth/IOBluetooth.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>

NSNumber *controlCenterPreference(CFStringRef key) {
    return CFBridgingRelease(CFPreferencesCopyValue(key, CFSTR("com.apple.controlcenter"), kCFPreferencesCurrentUser, kCFPreferencesCurrentHost));
}

static NSDictionary *batteryDescription(void) {
    id snapshot = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
    if (!snapshot) return nil;

    NSArray *sources = CFBridgingRelease(IOPSCopyPowerSourcesList((__bridge CFTypeRef)snapshot));
    for (id source in sources) {
        NSDictionary *description = (__bridge NSDictionary *)IOPSGetPowerSourceDescription((__bridge CFTypeRef)snapshot, (__bridge CFTypeRef)source);
        if ([description[@kIOPSTypeKey] isEqual:@kIOPSInternalBatteryType]) return description;
    }
    return nil;
}

static NSNumber *batteryPercentage(NSDictionary *battery) {
    double capacity = [battery[@kIOPSMaxCapacityKey] doubleValue];
    if (capacity <= 0 || !battery[@kIOPSCurrentCapacityKey]) return nil;
    double fraction = [battery[@kIOPSCurrentCapacityKey] doubleValue] / capacity;
    return @(lround(fmax(0.0, fmin(1.0, fraction)) * 100.0));
}

static const AudioObjectPropertyAddress defaultOutputAddress = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal,
                                                                kAudioObjectPropertyElementMain};

static AudioDeviceID outputDevice(void) {
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &defaultOutputAddress, 0, NULL, &size, &device);
    return device;
}

static const AudioObjectPropertyAddress outputVolumeAddress = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput,
                                                               kAudioObjectPropertyElementMain};

static NSNumber *outputVolume(AudioDeviceID device) {
    Float32 value = 0;
    UInt32 size = sizeof(value);
    if (device == kAudioObjectUnknown || AudioHardwareServiceGetPropertyData(device, &outputVolumeAddress, 0, NULL, &size, &value) != noErr) return nil;
    return @(value);
}

static NSString *outputName(AudioDeviceID device) {
    if (device == kAudioObjectUnknown) return nil;
    AudioObjectPropertyAddress address = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    CFStringRef name = NULL;
    UInt32 size = sizeof(name);
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &name) != noErr) return nil;
    return CFBridgingRelease(name);
}

static void powerSourceChanged(void *context) {
    void (^refresh)(NSString *) = (__bridge id)context;
    refresh(@"battery");
}

@implementation MenuExtrasHardware {
    MenuExtrasArtwork *_artwork;
    NSFont *_batteryFont;
    void (^_refresh)(NSString *);
    CFRunLoopSourceRef _powerSource;
    AudioDeviceID _observedOutput;
    AudioObjectPropertyListenerBlock _outputListener;
    AudioObjectPropertyListenerBlock _volumeListener;
}

- (instancetype)initWithArtwork:(MenuExtrasArtwork *)artwork {
    self = [super init];
    if (self) {
        _artwork = artwork;
        _batteryFont = mountainLionFont(@"LucidaGrande", 12.0);
        _observedOutput = kAudioObjectUnknown;
    }
    return self;
}

- (void)observeChanges:(void (^)(NSString *))refresh {
    _refresh = [refresh copy];
    _powerSource = IOPSNotificationCreateRunLoopSource(powerSourceChanged, (__bridge void *)_refresh);
    if (_powerSource) CFRunLoopAddSource(CFRunLoopGetMain(), _powerSource, kCFRunLoopCommonModes);

    _volumeListener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        refresh(@"volume");
    };
    __weak MenuExtrasHardware *weakSelf = self;
    _outputListener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        [weakSelf observeOutputDevice];
        refresh(@"volume");
    };

    AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &defaultOutputAddress, dispatch_get_main_queue(), _outputListener);
    [self observeOutputDevice];
}

- (void)observeOutputDevice {
    AudioDeviceID device = outputDevice();
    if (device == _observedOutput) return;

    if (_observedOutput != kAudioObjectUnknown)
        AudioObjectRemovePropertyListenerBlock(_observedOutput, &outputVolumeAddress, dispatch_get_main_queue(), _volumeListener);
    _observedOutput = kAudioObjectUnknown;

    if (device != kAudioObjectUnknown && AudioObjectAddPropertyListenerBlock(device, &outputVolumeAddress, dispatch_get_main_queue(), _volumeListener) == noErr)
        _observedOutput = device;
}

- (void)dealloc {
    if (_powerSource) {
        CFRunLoopSourceInvalidate(_powerSource);
        CFRelease(_powerSource);
    }
    if (_outputListener) AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject, &defaultOutputAddress, dispatch_get_main_queue(), _outputListener);
    if (_observedOutput != kAudioObjectUnknown)
        AudioObjectRemovePropertyListenerBlock(_observedOutput, &outputVolumeAddress, dispatch_get_main_queue(), _volumeListener);
}

- (void)updateItem:(NSStatusItem *)item {
    if (!item) return;

    NSStatusBarButton *button = item.button;
    NSString *name = button.identifier;
    if ([name isEqualToString:@"battery"])
        [self updateBattery:button];
    else if ([name isEqualToString:@"volume"])
        [self updateVolume:button];
    else if ([name isEqualToString:@"wifi"])
        [self updateWiFi:button];
    else if ([name isEqualToString:@"bluetooth"])
        [self updateBluetooth:button];

    setMenuExtraLength(item, menuExtraLength(name, button));
}

- (BOOL)populateMenu:(NSMenu *)menu {
    NSString *name = menu.title;
    if ([name isEqualToString:@"battery"])
        [self addBatteryToMenu:menu];
    else if ([name isEqualToString:@"volume"])
        [self addVolumeToMenu:menu];
    else if ([name isEqualToString:@"wifi"])
        [self addWiFiToMenu:menu];
    else if ([name isEqualToString:@"bluetooth"])
        [self addBluetoothToMenu:menu];
    else
        return NO;
    return YES;
}

- (void)updateBattery:(NSStatusBarButton *)button {
    NSDictionary *battery = batteryDescription();
    NSNumber *percent = batteryPercentage(battery);
    BOOL charging = [battery[@kIOPSIsChargingKey] boolValue];
    BOOL charged = [battery[@kIOPSIsChargedKey] boolValue];

    NSString *asset = charging ? @"BatteryCharging.pdf" : (charged ? @"BatteryCharged.pdf" : @"BatteryNone.pdf");
    NSString *label = percent ? [NSString stringWithFormat:@"Battery %@%%", percent] : @"Battery";
    NSImage *image =
        percent && !charging && !charged ? [_artwork batteryImageWithPercent:percent.integerValue] : [_artwork imageForBundle:@"Battery.menu" asset:asset];

    NSString *text = image ? @"" : label;
    if (image && percent && [controlCenterPreference(CFSTR("BatteryShowPercentage")) boolValue])
        text = [NSNumberFormatter localizedStringFromNumber:@(percent.doubleValue / 100.0) numberStyle:NSNumberFormatterPercentStyle];

    if (![button.title isEqualToString:text]) {
        if (_batteryFont)
            button.attributedTitle = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName : _batteryFont}];
        else
            button.title = text;
    }
    button.imagePosition = text.length ? NSImageRight : NSImageOnly;
    if (button.image != image) button.image = image;
    button.toolTip = label;
    [button setAccessibilityLabel:label];
}

- (void)addBatteryToMenu:(NSMenu *)menu {
    NSDictionary *battery = batteryDescription();
    NSNumber *percent = batteryPercentage(battery);
    NSString *title = percent ? [NSString stringWithFormat:@"Charge Remaining: %@%%", percent] : @"No Battery Information";
    addExtraStatus(menu, title);
    BOOL ac = [battery[@kIOPSPowerSourceStateKey] isEqual:@kIOPSACPowerValue];
    if (battery) {
        addExtraStatus(menu, ac ? @"Power Source: Power Adapter" : @"Power Source: Battery");
        if ([battery[@kIOPSIsChargingKey] boolValue]) addExtraStatus(menu, @"Charging");
    }
    addExtraSettings(menu, @"Battery Settings…", @"com.apple.Battery-Settings.extension");
}

- (void)updateVolume:(NSStatusBarButton *)button {
    NSNumber *volume = outputVolume(outputDevice());
    NSInteger level = volume.doubleValue > 0 ? MIN(3, (NSInteger)ceil(volume.doubleValue * 3.0)) : 0;
    NSString *asset = [NSString stringWithFormat:@"Volume%ld.pdf", (long)(level + 1)];
    setMenuExtraImage(button, [_artwork imageForBundle:@"Volume.menu" asset:asset], @"Output Volume");
}

- (void)addVolumeToMenu:(NSMenu *)menu {
    AudioDeviceID device = outputDevice();
    NSString *deviceName = outputName(device) ?: @"No Audio Output";
    addExtraStatus(menu, deviceName);

    NSNumber *volume = outputVolume(device);
    Boolean settable = false;
    if (volume && AudioHardwareServiceIsPropertySettable(device, &outputVolumeAddress, &settable) == noErr && settable) {
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 206, 28)];
        NSSlider *slider = [NSSlider sliderWithValue:volume.doubleValue minValue:0.0 maxValue:1.0 target:self action:@selector(changeVolume:)];
        slider.tag = device;
        slider.frame = NSMakeRect(14, 4, 178, 20);
        [slider setAccessibilityLabel:@"Output Volume"];
        [container addSubview:slider];

        NSMenuItem *control = [NSMenuItem new];
        control.view = container;
        [menu addItem:control];
    } else {
        addExtraStatus(menu, @"Volume is controlled by the output device");
    }
    addExtraSettings(menu, @"Sound Settings…", @"com.apple.Sound-Settings.extension");
}

- (void)changeVolume:(NSSlider *)slider {
    Float32 value = slider.floatValue;
    AudioDeviceID device = outputDevice();
    if (device == kAudioObjectUnknown || device != (AudioDeviceID)slider.tag) return;

    if (AudioHardwareServiceSetPropertyData(device, &outputVolumeAddress, 0, NULL, sizeof(value), &value) != noErr) NSBeep();
    _refresh(@"volume");
}

- (void)updateWiFi:(NSStatusBarButton *)button {
    CWInterface *wifi = CWWiFiClient.sharedWiFiClient.interface;
    NSInteger rssi = wifi.rssiValue;
    const NSInteger thresholds[] = {-99, -89, -82, -70};
    NSUInteger bars = 0;
    while (rssi < 0 && bars < sizeof(thresholds) / sizeof(thresholds[0]) && rssi >= thresholds[bars]) bars++;

    NSString *asset = wifi.powerOn ? [NSString stringWithFormat:@"AirPort%lu.pdf", (unsigned long)bars] : @"AirPortOff.pdf";
    setMenuExtraImage(button, [_artwork imageForBundle:@"CoreWLANKit.framework" asset:asset], @"Wi-Fi");
}

- (void)addWiFiToMenu:(NSMenu *)menu {
    CWInterface *interface = CWWiFiClient.sharedWiFiClient.interface;
    NSString *state = !interface ? @"Wi-Fi unavailable" : (interface.powerOn ? @"Wi-Fi: On" : @"Wi-Fi: Off");
    addExtraStatus(menu, state);
    NSString *network = interface.ssid;
    if (network.length) addExtraStatus(menu, network);
    addExtraSettings(menu, @"Wi-Fi Settings…", @"com.apple.wifi-settings-extension");
}

- (void)updateBluetooth:(NSStatusBarButton *)button {
    BOOL authorized = CBManager.authorization == CBManagerAuthorizationAllowedAlways;
    BOOL on = authorized && IOBluetoothHostController.defaultController.powerState == kBluetoothHCIPowerStateON;
    NSString *asset = on || !authorized ? @"Bluetooth_Idle.pdf" : @"Bluetooth_Off.pdf";
    setMenuExtraImage(button, [_artwork imageForBundle:@"Bluetooth.menu" asset:asset], @"Bluetooth");
}

- (void)addBluetoothToMenu:(NSMenu *)menu {
    CBManagerAuthorization authorization = CBManager.authorization;
    if (authorization == CBManagerAuthorizationAllowedAlways) {
        IOBluetoothHostController *controller = IOBluetoothHostController.defaultController;
        BOOL on = controller.powerState == kBluetoothHCIPowerStateON;
        NSString *state = !controller ? @"Bluetooth unavailable" : (on ? @"Bluetooth: On" : @"Bluetooth: Off");
        addExtraStatus(menu, state);
    } else if (authorization == CBManagerAuthorizationNotDetermined) {
        addExtraAction(menu, @"Allow Bluetooth Access…", self, @selector(allowBluetooth:), nil);
    } else
        addExtraStatus(menu, @"Bluetooth access is off");
    addExtraSettings(menu, @"Bluetooth Settings…", @"com.apple.BluetoothSettings");
}

- (void)allowBluetooth:(NSMenuItem *)sender {
    (void)sender;
    [IOBluetoothHostController defaultController];
    _refresh(@"bluetooth");
}

@end
