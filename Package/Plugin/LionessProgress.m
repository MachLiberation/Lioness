// The installer page after Install: follows the setup job (com.lioness.setup, LionessSetup.sh) while it downloads and unpacks
// Mountain Lion, so that work shows as part of the install rather than happening unseen after Installer says it is done.
// The job runs as root and goes on if Installer is quit; this page only reads what it leaves in /Library/Lioness.
// Runs as the user, in Installer's plugin service.
#import <Cocoa/Cocoa.h>
#import <InstallerPlugins/InstallerPlugins.h>
#include <sys/stat.h>

static NSString *const kHome = @"/Library/Lioness";
static NSString *const kJobPlist = @"/Library/LaunchDaemons/com.lioness.setup.plist";
static const double kImageBytes = 4449317520.0;   // SIZE in LionessSetup.sh
static const double kESDBytes = 4434015077.0;     // InstallESD.dmg inside it

static NSString *Read(NSString *name) {
    NSString *s = [NSString stringWithContentsOfFile:[kHome stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static double Bytes(NSString *name) {
    struct stat st;
    return stat([kHome stringByAppendingPathComponent:name].fileSystemRepresentation, &st) == 0 ? (double)st.st_size : 0;
}

static NSString *FailureReason(void) {
    NSString *log = Read(@"log/setup.log");
    NSString *reason = nil;
    for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
        NSRange r = [line rangeOfString:@"LionessSetup: failed: "];
        if (r.location != NSNotFound) reason = [line substringFromIndex:NSMaxRange(r)];
    }
    return reason ?: @"See /Library/Lioness/log/setup.log.";
}

static NSTextField *Label(NSRect frame, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:@""];
    t.frame = frame;
    t.font = font;
    t.textColor = color;
    t.selectable = NO;
    return t;
}

@interface LionessProgressPane : InstallerPane
@end

@implementation LionessProgressPane {
    NSView *_view;
    NSTextField *_headline, *_detail, *_note;
    NSProgressIndicator *_bar;
    NSTimer *_timer;
    BOOL _downloading;              // this setup includes the download, which then takes most of the bar
    NSString *_phase;
    double _phaseBytes0;
    NSTimeInterval _phaseTime0;
}

- (NSString *)title { return @"Setting Up Mountain Lion"; }

- (NSView *)contentView {
    if (_view) return _view;
    _view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 416, 328)];
    _headline = Label(NSMakeRect(16, 270, 384, 36), [NSFont boldSystemFontOfSize:13], NSColor.labelColor);
    _bar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(16, 244, 384, 20)];
    _bar.style = NSProgressIndicatorStyleBar;
    _bar.minValue = 0;
    _bar.maxValue = 1;
    _detail = Label(NSMakeRect(16, 190, 384, 48), [NSFont systemFontOfSize:11], NSColor.secondaryLabelColor);
    _note = Label(NSMakeRect(16, 16, 384, 48), [NSFont systemFontOfSize:11], NSColor.secondaryLabelColor);
    for (NSView *v in @[ _headline, _bar, _detail, _note ]) [_view addSubview:v];
    return _view;
}

- (void)didEnterPane:(InstallerSectionDirection)dir {
    [self contentView];
    self.previousEnabled = NO;
    _downloading = [Read(@"setup.source") isEqualToString:@"download"];
    [self refresh];
    if (!_timer) {
        _timer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)willExitPane:(InstallerSectionDirection)dir { [self stop]; }

- (void)stop {
    [_timer invalidate];
    _timer = nil;
}

- (void)finish:(NSString *)headline detail:(NSString *)detail note:(NSString *)note bar:(BOOL)full {
    [self stop];
    [_bar stopAnimation:nil];
    _bar.indeterminate = NO;
    _bar.doubleValue = full ? 1 : 0;
    _bar.hidden = !full;
    _headline.stringValue = headline;
    _detail.stringValue = detail;
    _note.stringValue = note ?: @"";
    self.nextEnabled = YES;
}

// How far along this phase is, 0 to 1, or -1 when there is no telling.
- (double)phaseFraction:(NSArray<NSString *> *)words bytes:(double *)bytes {
    NSString *phase = words.firstObject;
    *bytes = 0;
    if ([phase isEqualToString:@"download"]) {
        *bytes = Bytes(@"setup-work/InstallMacOSX.dmg");
        return MIN(*bytes / kImageBytes, 1);
    }
    if ([phase isEqualToString:@"unpack"]) {
        *bytes = Bytes(@"setup-work/InstallMacOSX.pkg/InstallESD.dmg");
        return MIN(*bytes / kESDBytes, 1);
    }
    if ([phase isEqualToString:@"copy"] && words.count == 3) {
        double total = words[2].doubleValue;
        return total > 0 ? MIN(words[1].doubleValue / total, 1) : -1;
    }
    return -1;
}

- (NSString *)timeLeft:(double)bytes total:(double)total {
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate, elapsed = now - _phaseTime0;
    double done = bytes - _phaseBytes0;
    if (elapsed < 4 || done <= 0) return nil;
    double seconds = (total - bytes) / (done / elapsed);
    if (seconds < 60) return @"less than a minute left";
    long minutes = lround(seconds / 60);
    return minutes == 1 ? @"about a minute left" : [NSString stringWithFormat:@"about %ld minutes left", minutes];
}

- (void)refresh {
    if (!self.section.installerState.installSucceeded) {
        [self finish:@"Lioness was not installed." detail:@"" note:nil bar:NO];
        return;
    }
    NSString *state = Read(@"setup.state");
    if ([state isEqualToString:@"done"]) {
        [self finish:@"Mountain Lion's look is ready."
              detail:@"Quit and reopen apps to see it."
                note:nil
                 bar:YES];
        return;
    }
    if ([state isEqualToString:@"failed"]) {
        [self finish:@"Lioness could not set up Mountain Lion."
              detail:FailureReason()
                note:@"To try again, in Terminal: sudo /Library/Lioness/LionessSetup.sh download"
                 bar:NO];
        return;
    }
    if (state.length == 0 && ![NSFileManager.defaultManager fileExistsAtPath:kJobPlist]) {
        [self finish:@"Lioness is installed, but stays off for now."
              detail:@"No Mountain Lion image was chosen."
                note:@"To set it up later, in Terminal: sudo /Library/Lioness/LionessSetup.sh download"
                 bar:NO];
        return;
    }

    self.nextEnabled = NO;
    _note.stringValue = @"You can quit Installer: setup carries on in the background and tells you when it is ready.";
    NSArray<NSString *> *words = [Read(@"setup.progress") componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *phase = words.firstObject.length ? words.firstObject : @"start";
    if ([phase isEqualToString:@"download"]) _downloading = YES;
    double bytes = 0, fraction = [self phaseFraction:words bytes:&bytes];
    if (![phase isEqualToString:_phase]) {
        _phase = phase;
        _phaseBytes0 = bytes;
        _phaseTime0 = NSDate.timeIntervalSinceReferenceDate;
    }

    // The whole bar: the download, when there is one, is the longest part.
    double from = 0, to = 0;
    NSString *headline = @"Getting ready…", *detail = @"";
    NSByteCountFormatter *fmt = [NSByteCountFormatter new];
    fmt.countStyle = NSByteCountFormatterCountStyleFile;
    if ([phase isEqualToString:@"download"]) {
        from = 0, to = 0.6;
        headline = @"Downloading Mountain Lion from Apple…";
        NSString *left = [self timeLeft:bytes total:kImageBytes];
        detail = [NSString stringWithFormat:@"%@ of %@%@%@", [fmt stringFromByteCount:(long long)bytes],
                  [fmt stringFromByteCount:(long long)kImageBytes], left ? @" — " : @"", left ?: @""];
    } else if ([phase isEqualToString:@"unpack"]) {
        from = _downloading ? 0.6 : 0, to = _downloading ? 0.85 : 0.5;
        headline = @"Unpacking the installer image…";
        NSString *left = [self timeLeft:bytes total:kESDBytes];
        detail = left ?: @"";
    } else if ([phase isEqualToString:@"copy"]) {
        from = _downloading ? 0.85 : 0.5, to = 1;
        headline = @"Copying Mountain Lion's artwork and frameworks…";
    } else if ([phase isEqualToString:@"activate"]) {
        from = to = 1;
        headline = @"Turning Lioness on…";
    }
    _headline.stringValue = headline;
    _detail.stringValue = detail;
    _bar.hidden = NO;
    if (fraction < 0 && from == to && ![phase isEqualToString:@"activate"]) {
        _bar.indeterminate = YES;
        [_bar startAnimation:nil];
    } else {
        _bar.indeterminate = NO;
        _bar.doubleValue = from + (to - from) * MAX(fraction, 0);
    }
}

@end

@interface LionessProgressSection : InstallerSection {
    LionessProgressPane *_pane;
}
@end

@implementation LionessProgressSection
- (InstallerPane *)firstPane {
    if (!_pane) _pane = [[LionessProgressPane alloc] initWithSection:self];
    return _pane;
}
@end
