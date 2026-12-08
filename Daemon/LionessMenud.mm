// lionessmenud: Aqua LaunchAgent that draws and tracks Mountain Lion menus for every app
// (context menus, menu bar menus, pop-up menus, the Dock's dark bubble menus). Apps reach it
// through libLionessMenus.dylib; LionessSpotlight uses it for its contextual menu.
//
// Every metric and colour here is measured from the Mountain Lion screenshots in MenuRefs
// (all 2x): image-1/2/3 for light menus, image.webp for the Dock bubble.

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "../Shared/WindowBlur.h"
#import "../Shared/MenuProtocol.h"
#import "../Shared/StatusMenuPlacement.h"
#import "../Shared/MountainLionArtwork.h"
#import "../Shared/MountainLionFonts.h"

#include <bootstrap.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <servers/bootstrap.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern "C" char *sandbox_extension_issue_mach(const char *extension_class, const char *name, uint32_t flags);
extern char **environ;

// ---------------------------------------------------------------------------
// 1. Fonts, colours, metrics
// ---------------------------------------------------------------------------

#include "../Shared/MenuRenderer.inc"

// ---------------------------------------------------------------------------
// 4. LionessSpotlight, the sandbox token, and the Mach server
// ---------------------------------------------------------------------------

static const char *kSpotlightPath = "/Library/Lioness/LionessSpotlight";
static pid_t gSpotlightPid = 0;
static CFAbsoluteTime gSpotlightLastSpawn = 0;
static void SpawnSpotlight(const char *mode);

static BOOL SpotlightRunning(void) {
    if (gSpotlightPid > 0 && kill(gSpotlightPid, 0) == 0) return YES;
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if ([app.executableURL.lastPathComponent isEqualToString:@"LionessSpotlight"]) return YES;
    }
    return NO;
}

// LionessSpotlight lives as long as menud, so Spotlight opens with no launch delay.
static void WatchSpotlight(pid_t pid) {
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        dispatch_source_cancel(src);
        int status = 0;
        waitpid(pid, &status, WNOHANG);
        if (gSpotlightPid == pid) gSpotlightPid = 0;
        double wait = (CFAbsoluteTimeGetCurrent() - gSpotlightLastSpawn) < 10.0 ? 10.0 : 1.0;   // don't spin on a crash loop
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!SpotlightRunning()) SpawnSpotlight("--daemon");
        });
    });
    dispatch_resume(src);
}

static void SpawnSpotlight(const char *mode) {
    if (access(kSpotlightPath, X_OK) != 0) return;
    pid_t pid = 0;
    char *argv[] = { (char *)kSpotlightPath, (char *)mode, NULL };
    if (posix_spawn(&pid, kSpotlightPath, NULL, NULL, argv, environ) == 0) {
        gSpotlightPid = pid;
        gSpotlightLastSpawn = CFAbsoluteTimeGetCurrent();
        WatchSpotlight(pid);
    }
}

static void TriggerSpotlight(uint32_t action) {
    BOOL running = SpotlightRunning();
    if (action == 3) {   // ensure running: the caller already posted the toggle itself
        if (!running) SpawnSpotlight("--show");
        return;
    }
    if (!running) {
        if (action != 2) SpawnSpotlight("--show");
        return;
    }
    NSString *name = action == 1 ? @LIONESS_SPOTLIGHT_SHOW_NOTE : action == 2 ? @LIONESS_SPOTLIGHT_DISMISS_NOTE : @LIONESS_SPOTLIGHT_TOGGLE_NOTE;
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:name object:nil userInfo:nil deliverImmediately:YES];
}

static void PublishMenuSandboxToken(void) {
    char *token = sandbox_extension_issue_mach(LIONESS_MENU_TOKEN_CLASS, LIONESS_MENU_SERVICE, 0);
    if (!token) { fprintf(stderr, "lionessmenud: failed to issue sandbox token\n"); return; }
    char tmp[256];
    snprintf(tmp, sizeof(tmp), "%s.new", LIONESS_MENU_TOKEN_PATH);
    FILE *f = fopen(tmp, "w");
    if (f) {
        fputs(token, f);
        fclose(f);
        chmod(tmp, 0644);
        if (rename(tmp, LIONESS_MENU_TOKEN_PATH) != 0) {
            unlink(tmp);
            if ((f = fopen(LIONESS_MENU_TOKEN_PATH, "w"))) { fputs(token, f); fclose(f); }
        }
    } else if ((f = fopen(LIONESS_MENU_TOKEN_PATH, "w"))) {
        fputs(token, f);
        fclose(f);
    }
    free(token);
}

static void HandleIncomingMachPort(mach_port_t port) {
    for (;;) {
        struct {
            union {
                LionessMenuMachMessage present;
                LionessMenuSimpleMessage simple;
                LionessMenuKeyMessage key;
            } m;
            mach_msg_trailer_t trailer;
        } buf;
        memset(&buf, 0, sizeof(buf));
        if (mach_msg(&buf.m.present.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(buf), port, 0, MACH_PORT_NULL) != KERN_SUCCESS) break;

        mach_msg_header_t *hdr = &buf.m.present.header;
        mach_port_t replyPort = hdr->msgh_remote_port;
        switch (hdr->msgh_id) {
            case LIONESS_MENU_MSG_PING: {
                LionessMenuSimpleMessage rep = {};
                rep.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0);
                rep.header.msgh_size = sizeof(rep);
                rep.header.msgh_remote_port = replyPort;
                rep.header.msgh_id = LIONESS_MENU_MSG_PING + 100;
                if (mach_msg(&rep.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(rep), 0, MACH_PORT_NULL, 250, MACH_PORT_NULL) != KERN_SUCCESS)
                    mach_msg_destroy(hdr);
                break;
            }
            case LIONESS_MENU_MSG_DISMISS:
                [gActiveSession cancelAndCloseImmediately];
                mach_msg_destroy(hdr);
                break;
            case LIONESS_MENU_MSG_KEY:
                [gActiveSession handleKeyCode:(unsigned short)buf.m.key.keyCode character:(unichar)buf.m.key.character
                                    modifiers:(NSEventModifierFlags)buf.m.key.modifiers];
                mach_msg_destroy(hdr);
                break;
            case LIONESS_MENU_MSG_SPOTLIGHT: {
                uint32_t action = buf.m.simple.flags;
                if (action != 3) [gActiveSession cancelAndCloseImmediately];
                TriggerSpotlight(action);
                mach_msg_destroy(hdr);
                break;
            }
            case LIONESS_MENU_MSG_PRESENT: {
                NSDictionary *req = nil;
                if ((hdr->msgh_bits & MACH_MSGH_BITS_COMPLEX) && buf.m.present.payload.address && buf.m.present.payload.size > 0) {
                    NSData *data = [NSData dataWithBytes:buf.m.present.payload.address length:buf.m.present.payload.size];
                    vm_deallocate(mach_task_self(), (vm_address_t)buf.m.present.payload.address, buf.m.present.payload.size);
                    id obj = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil];
                    if ([obj isKindOfClass:NSDictionary.class]) req = obj;
                }
                if (!req) { SendMachReply(replyPort, nil); break; }
                // A new menu replaces any open one; a scrubbed-from menu bar menu lingers until it's drawn.
                LionessMenuSession *old = gActiveSession;
                if (old) {
                    if ([req[@"style"] isEqualToString:@"menubar"]) [old finishWithReply:@{ @"result": @(LIONESS_MENU_RESULT_SWITCH_BAR), @"switchMenuBarIndex": @(kNoTitle) }];
                    else [old cancelAndCloseImmediately];
                }
                gActiveSession = [[LionessMenuSession alloc] initWithRequest:req replyPort:replyPort];
                [gActiveSession start];
                break;
            }
            default:
                mach_msg_destroy(hdr);
                break;
        }
    }
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc >= 2 && argv[1] && argv[1][0] == '/') gMLRoot = [NSString stringWithUTF8String:argv[1]];
        signal(SIGPIPE, SIG_IGN);

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        RegisterMountainLionFonts();

        mach_port_t servicePort = MACH_PORT_NULL;
        kern_return_t kr = bootstrap_check_in(bootstrap_port, LIONESS_MENU_SERVICE, &servicePort);
        if (kr != KERN_SUCCESS) {
            mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &servicePort);
            mach_port_insert_right(mach_task_self(), servicePort, servicePort, MACH_MSG_TYPE_MAKE_SEND);
            kr = bootstrap_register(bootstrap_port, (char *)LIONESS_MENU_SERVICE, servicePort);
            if (kr != KERN_SUCCESS) {
                fprintf(stderr, "lionessmenud: cannot check in/register %s: %s\n", LIONESS_MENU_SERVICE, bootstrap_strerror(kr));
                return 1;
            }
        }
        PublishMenuSandboxToken();

        dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV, servicePort, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(src, ^{ @autoreleasepool { HandleIncomingMachPort(servicePort); } });
        dispatch_resume(src);

        if (!SpotlightRunning()) SpawnSpotlight("--daemon");

        fprintf(stderr, "lionessmenud: serving %s\n", LIONESS_MENU_SERVICE);
        [app run];
    }
    return 0;
}
