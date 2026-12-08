#!/bin/sh
# Builds the Mountain Lion root appkitd runs, from Apple's installer image, then turns Lioness on.
# Needs nothing beyond macOS itself: no Xcode tools. Nothing from the image is run natively; the disk images are
# mounted read-only and their contents only copied as data.
#
#   sudo /Library/Lioness/LionessSetup.sh download        fetch Apple's image and use it
#   sudo /Library/Lioness/LionessSetup.sh /path/to.dmg    use this image
#   sudo /Library/Lioness/LionessSetup.sh keep            use the root that is already there
#   LionessSetup.sh --extract image.dmg outdir            only copy the files out (for development)
#
# Accepts InstallMacOSX.dmg as Apple serves it, InstallESD.dmg, or an image holding the Install app.
# The work folder needs about 7 GB with an image, 11 GB when downloading, and is deleted afterwards.
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

HOME_DIR=${LIONESS_HOME:-/Library/Lioness}
URL=https://updates.cdn-apple.com/2021/macos/031-0627-20210614-90D11F33-1A65-42DD-BBEA-E1D9F43A6B3F/InstallMacOSX.dmg
SIZE=4449317520
# The renderer patches into this exact build of CoreUI, so this is what decides whether an image is usable.
COREUI_MD5=321891e887e4c674a4d1667fad9427f8
COREUI=System/Library/PrivateFrameworks/CoreUI.framework/Versions/A/CoreUI
WORK=${LIONESS_WORK:-$HOME_DIR/setup-work}
ROOT_DIR=$HOME_DIR/ml-root
STATE=$HOME_DIR/setup.state
# What the installer's progress page shows: a phase word, and for copy, the step and the number of steps.
PROGRESS=$HOME_DIR/setup.progress
# Decompresses on every core; without it (a development copy), plain bzip2 does the same in several times as long.
BUNZIP=${LIONESS_BUNZIP:-$(dirname "$0")/LionessBunzip2}
SOURCE_FILE=$HOME_DIR/setup.source
SETUP_PLIST=/Library/LaunchDaemons/com.lioness.setup.plist
IN_JOB=0
MOUNTS=""

say() { echo "LionessSetup: $*"; }
progress() { [ -n "$PROGRESS" ] && echo "$*" > "$PROGRESS" 2>/dev/null; return 0; }

console_uid() {
    u=$(stat -f%u /dev/console 2>/dev/null) || u=0
    [ "${u:-0}" != 0 ] && echo "$u"
}
tell_user() {   # kind(notification|alert) text
    [ "$(id -u)" = 0 ] || return 0
    u=$(console_uid) || return 0
    if [ "$1" = alert ]; then
        launchctl asuser "$u" osascript -e "display alert \"Lioness\" message \"$2\"" >/dev/null 2>&1 &
    else
        launchctl asuser "$u" osascript -e "display notification \"$2\" with title \"Lioness\"" >/dev/null 2>&1 &
    fi
}
detach_all() {
    for m in $MOUNTS; do hdiutil detach -quiet "$m" 2>/dev/null || hdiutil detach -quiet -force "$m" 2>/dev/null || true; done
    MOUNTS=""
}
end_job() {   # The job is finished either way, and must not run again at the next boot.
    [ "$IN_JOB" = 1 ] || return 0
    rm -f "$SETUP_PLIST"
    launchctl bootout system/com.lioness.setup 2>/dev/null   # ends this script
}
fail() {
    say "failed: $*" >&2
    detach_all
    rm -rf "${HOME_DIR:?}/ml-root.new"
    [ -d "$HOME_DIR" ] && echo failed > "$STATE" 2>/dev/null
    tell_user alert "Lioness could not set up Mountain Lion: $*

To try again: sudo /Library/Lioness/LionessSetup.sh download
or: sudo /Library/Lioness/LionessSetup.sh /path/to/InstallMacOSX.dmg"
    sleep 1
    end_job
    exit 1
}

need_space() {   # gigabytes, on the volume holding the work folder
    free=$(df -k "$HOME_DIR" | awk 'NR==2 {print $4}')
    [ "${free:-0}" -ge $(($1 * 1024 * 1024)) ] || fail "needs $1 GB free on the startup disk, and $((${free:-0} / 1024 / 1024)) GB is free."
}

attach() {   # image -> prints the mount point
    mkdir -p "$WORK/mnt"
    plist=$(hdiutil attach -readonly -nobrowse -noverify -noautoopen -mountrandom "$WORK/mnt" -plist "$1" </dev/null 2>/dev/null) || return 1
    printf '%s' "$plist" | plutil -extract system-entities xml1 -o - - |
        grep -A1 '<key>mount-point</key>' | grep '<string>' | sed 's/.*<string>\(.*\)<\/string>.*/\1/' | head -1
}

coreui_good() { [ -f "$1/$COREUI" ] && [ "$(md5 -q "$1/$COREUI")" = "$COREUI_MD5" ]; }
root_good() {
    coreui_good "$1" && [ -f "$1/usr/lib/dyld" ] && [ -f "$1/usr/lib/libSystem.B.dylib" ] &&
        [ -f "$1/System/Library/CoreServices/SystemVersion.plist" ]
}

# Mountain Lion's menu bar artwork, as LionessMenuExtras and LionessSpotlight load it. BaseSystem.dmg has the Wi-Fi bars and
# the font; the rest is only in Essentials.pkg.
menu_asset_files() {
    cat <<'EOF'
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryEmpty.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryLevelCapB-L.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryLevelCapB-M.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryLevelCapB-R.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryCharging.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryCharged.pdf
System/Library/CoreServices/Menu Extras/Battery.menu/Contents/Resources/BatteryNone.pdf
System/Library/CoreServices/Menu Extras/Bluetooth.menu/Contents/Resources/Bluetooth_Idle.pdf
System/Library/CoreServices/Menu Extras/Bluetooth.menu/Contents/Resources/Bluetooth_Off.pdf
System/Library/CoreServices/Menu Extras/Clock.menu/Contents/Resources/Clock.pdf
System/Library/CoreServices/Menu Extras/Displays.menu/Contents/Resources/display.pdf
System/Library/CoreServices/Menu Extras/Eject.menu/Contents/Resources/Eject.pdf
System/Library/CoreServices/Menu Extras/TimeMachine.menu/Contents/Resources/TMRotatingArrow.pdf
System/Library/CoreServices/Menu Extras/Volume.menu/Contents/Resources/Volume1.pdf
System/Library/CoreServices/Menu Extras/Volume.menu/Contents/Resources/Volume2.pdf
System/Library/CoreServices/Menu Extras/Volume.menu/Contents/Resources/Volume3.pdf
System/Library/CoreServices/Menu Extras/Volume.menu/Contents/Resources/Volume4.pdf
System/Library/CoreServices/NotificationCenter.app/Contents/Resources/menuitemNormal.tiff
System/Library/CoreServices/NotificationCenter.app/Contents/Resources/menuitemPressed.tiff
System/Library/CoreServices/Search.bundle/Contents/Resources/MDSearchMenuIcon.pdf
System/Library/PrivateFrameworks/CoreWLANKit.framework/Resources/AirPortOff.pdf
System/Library/PrivateFrameworks/CoreWLANKit.framework/Resources/AirPort0.pdf
System/Library/PrivateFrameworks/CoreWLANKit.framework/Resources/AirPort1.pdf
System/Library/PrivateFrameworks/CoreWLANKit.framework/Resources/AirPort2.pdf
System/Library/PrivateFrameworks/CoreWLANKit.framework/Resources/AirPort3.pdf
System/Library/Fonts/Base/LucidaGrande.ttc
EOF
}

menu_assets_good() {
    menu_asset_files | while IFS= read -r f; do [ -f "$1/$f" ] || exit 1; done
}

installed_root_good() {
    root_good "$1" && [ -f "$1/.lioness-menu-extras-complete" ] && menu_assets_good "$1"
}

# The artwork BaseSystem lacks, from Essentials.pkg. Its Payload is 2.6 GB of bzip2, which one core takes a minute and a half
# to read as far as these files. LionessBunzip2 uses every core, and tar -q stops once the last of them is out.
extract_menu_assets() {   # Essentials.pkg out
    package=$1 out=$2
    [ -f "$package" ] || return 1
    stage=$(mktemp -d "$WORK/menu-assets.XXXXXX") || return 1
    mkdir "${stage:?}/root" || return 1
    set --
    while IFS= read -r f; do
        case $f in System/Library/CoreServices/*) set -- "$@" "./$f" ;; esac
    done <<EOF
$(menu_asset_files)
EOF
    result=1
    if xar -xf "$package" -C "$stage" Payload; then
        if [ -x "$BUNZIP" ] && "$BUNZIP" "$stage/Payload" | tar -xqf - -C "$stage/root" "$@"; then
            result=0
        else
            [ -x "$BUNZIP" ] && say "the fast unpacker failed: reading the menu artwork with plain bzip2"
            rm -rf "${stage:?}/root" && mkdir "${stage:?}/root" && tar -xqf "$stage/Payload" -C "$stage/root" "$@" && result=0
        fi
        [ "$result" = 0 ] && { ditto --norsrc "$stage/root" "$out" || result=1; }
    fi
    rm -rf "${stage:?}"
    return "$result"
}

extract() {   # image out
    image=$1; out=$2
    [ -r "$image" ] || fail "cannot read $image. If it is in Downloads, Desktop or Documents, macOS may be keeping this job out: move it to /Users/Shared and try again."
    mkdir -p "$WORK"
    rm -f "${WORK:?}/InstallESD.dmg"; rm -rf "${WORK:?}/InstallMacOSX.pkg"

    say "mounting $image"
    top=$(attach "$image") && [ -n "$top" ] || fail "$image is not a disk image macOS can open."
    MOUNTS="$top $MOUNTS"
    # The image may be any layer of Apple's nesting.
    if [ -f "$top/BaseSystem.dmg" ]; then
        esd=$top
    else
        inner=""
        if [ -f "$top/InstallMacOSX.pkg" ]; then
            say "unpacking InstallESD.dmg"
            progress unpack
            xar -xf "$top/InstallMacOSX.pkg" -C "$WORK" InstallMacOSX.pkg/InstallESD.dmg || fail "could not unpack the installer in $image."
            mv "$WORK/InstallMacOSX.pkg/InstallESD.dmg" "$WORK/InstallESD.dmg"
            inner=$WORK/InstallESD.dmg
        else
            for f in "$top"/*.app/Contents/SharedSupport/InstallESD.dmg "$top"/InstallESD.dmg; do [ -f "$f" ] && inner=$f; done
        fi
        [ -n "$inner" ] || fail "$image is not an OS X installer image."
        esd=$(attach "$inner") && [ -n "$esd" ] || fail "could not open InstallESD.dmg from $image."
        MOUNTS="$esd $MOUNTS"
    fi
    [ -f "$esd/BaseSystem.dmg" ] || fail "$image has no BaseSystem.dmg."
    base=$(attach "$esd/BaseSystem.dmg") && [ -n "$base" ] || fail "could not open BaseSystem.dmg from $image."
    MOUNTS="$base $MOUNTS"
    coreui_good "$base" || fail "$image is not the OS X 10.8.5 Mountain Lion image from Apple's download page (https://support.apple.com/en-us/106387)."

    say "copying the system files"
    mkdir -p "$out"
    # Steps for the progress page: the menu artwork counts for about two thirds of the time, the rest a step each.
    step=0 steps=19
    progress copy $step $steps

    extras="System/Library/CoreServices/Menu Extras"
    ditto --norsrc "$base/$extras" "$out/$extras" || fail "could not copy the BaseSystem Menu Extras."
    extract_menu_assets "$esd/Packages/Essentials.pkg" "$out" || fail "could not extract Mountain Lion Menu Extras and menu artwork."
    step=8; progress copy $step $steps

    for d in usr/lib usr/share/icu bin sbin System/Library/Frameworks System/Library/PrivateFrameworks \
             System/Library/CoreServices/SystemVersion.plist System/Library/Fonts "System/Library/Keyboard Layouts" \
             System/Library/ColorSync System/Library/CoreServices/CoreTypes.bundle; do
        step=$((step + 1)); progress copy $step $steps
        [ -e "$base/$d" ] || continue
        mkdir -p "$out/$(dirname "$d")"
        ditto --norsrc "$base/$d" "$out/$d" || fail "could not copy $d. Is the disk full?"
    done
    detach_all
    root_good "$out" || fail "the copied files are incomplete."
    menu_assets_good "$out" || fail "the copied Mountain Lion menu files are incomplete."
    touch "$out/.lioness-menu-extras-complete" || fail "could not mark the Mountain Lion files as complete."
}

prepare_root() {   # What appkitd expects beyond Apple's files.
    r=$1
    if [ -f "$HOME_DIR/renderer" ]; then
        mkdir -p "$r/usr/libexec/lioness"
        cp -f "$HOME_DIR/renderer" "$r/usr/libexec/lioness/renderer" || fail "could not install the renderer."
    fi
    chmod -R a+rX,go-w "$r"
    # The daemon runs as nobody: these are all it may write.
    for d in tmp var/tmp var/run var/log var/db var/folders; do mkdir -p "$r/$d"; chmod 1777 "$r/$d"; done
    mkdir -p "$r/etc"
    printf 'nobody:*:-2:-2::0:0:Nobody:/var/empty:/usr/bin/false\nroot:*:0:0::0:0:System Administrator:/var/root:/bin/sh\n' > "$r/etc/master.passwd"
    printf 'nobody:*:-2:-2:Nobody:/var/empty:/usr/bin/false\nroot:*:0:0:System Administrator:/var/root:/bin/sh\n' > "$r/etc/passwd"
    printf 'nobody:*:-2:\nwheel:*:0:root\n' > "$r/etc/group"
    chmod 644 "$r/etc/master.passwd" "$r/etc/passwd" "$r/etc/group"
}

install_atomically() {   # src dst mode
    cp -f "$1" "$2.new" && chown root:wheel "$2.new" && chmod "$3" "$2.new" && mv -f "$2.new" "$2"
}

activate() {   # The tweak and the daemon go on only now, so no app is ever injected ahead of a working root.
    if [ "$HOME_DIR" != /Library/Lioness ] || [ "$(id -u)" != 0 ]; then
        say "not the installed copy or not root: leaving the tweak and daemon alone"
        return 0
    fi
    tweaks=/private/var/ammonia/core/tweaks
    [ -d "$tweaks" ] || fail "Ammonia is not installed: $tweaks does not exist."
    launchctl bootout system/com.lioness.appkitd 2>/dev/null
    launchctl bootout system/com.lioness.skylightaugmentord 2>/dev/null
    u=$(console_uid) || u=""
    if [ -n "$u" ]; then
        for service in com.lioness.menud com.lioness.menu-extras; do
            launchctl bootout "gui/$u/$service" 2>/dev/null || true
        done
    fi
    rm -f /private/var/ammonia/core/tweaks/.com.lioness.appkitd.token /private/var/ammonia/core/tweaks/libLionessAqua.dylib.whitelist /private/var/ammonia/core/tweaks/libLionessAqua.whitelist
    # Pre-create writable sandbox token file for the user-session lionessmenud LaunchAgent.
    : > "$tweaks/.com.lioness.menud.token" && chmod 666 "$tweaks/.com.lioness.menud.token"
    # New inodes, as running processes may have the old ones mapped.
    install_atomically "$HOME_DIR/tweak/libLionessAqua.dylib" "$tweaks/libLionessAqua.dylib" 755 || fail "could not install the tweak."
    install_atomically "$HOME_DIR/libLionessAqua.dylib.blacklist" "$tweaks/libLionessAqua.dylib.blacklist" 644 || fail "could not install the blacklist."
    install_atomically "$HOME_DIR/tweak/libLionessMenus.dylib" "$tweaks/libLionessMenus.dylib" 755 || fail "could not install the menu tweak."
    install_atomically "$HOME_DIR/libLionessMenus.dylib.blacklist" "$tweaks/libLionessMenus.dylib.blacklist" 644 || fail "could not install the menu blacklist."
    install_atomically "$HOME_DIR/libDockFixes.dylib.blacklist" "$tweaks/libDockFixes.dylib.blacklist" 644 || fail "could not install the Dock blacklist."
    install_atomically "$HOME_DIR/tweak/libDockFixes.dylib" "$tweaks/libDockFixes.dylib" 755 || fail "could not install the Dock tweak."
    install_atomically "$HOME_DIR/com.lioness.appkitd.plist" /Library/LaunchDaemons/com.lioness.appkitd.plist 644 || fail "could not install the daemon."
    install_atomically "$HOME_DIR/com.lioness.skylightaugmentord.plist" /Library/LaunchDaemons/com.lioness.skylightaugmentord.plist 644 || fail "could not install skylightaugmentord."
    for service in com.lioness.menud com.lioness.menu-extras; do
        install_atomically "$HOME_DIR/$service.plist" "/Library/LaunchAgents/$service.plist" 644 ||
            fail "could not install $service."
    done
    launchctl enable system/com.lioness.appkitd 2>/dev/null || true
    launchctl enable system/com.lioness.skylightaugmentord 2>/dev/null || true
    launchctl bootstrap system /Library/LaunchDaemons/com.lioness.appkitd.plist || fail "could not start com.lioness.appkitd."
    launchctl bootstrap system /Library/LaunchDaemons/com.lioness.skylightaugmentord.plist || fail "could not start com.lioness.skylightaugmentord."
    if [ -n "$u" ]; then
        launchctl enable "gui/$u/com.lioness.menud" 2>/dev/null || true
        launchctl bootstrap "gui/$u" /Library/LaunchAgents/com.lioness.menud.plist || say "note: com.lioness.menud will start at next login"
        launchctl bootstrap "gui/$u" /Library/LaunchAgents/com.lioness.menu-extras.plist || say "note: Menu Extras will start at next login"
    fi
    # The menu bar's own agents come back on their own, now with the menu tweak and Lioness's menu extras in their place.
    for agent in MenuBarAgent ControlCenter NotificationCenter DockHelper "Siri AI" Spotlight; do
        pkill -x "$agent" >/dev/null 2>&1 || true
    done
}

setup() {   # download | keep | image path
    what=$1
    echo running > "$STATE"
    progress start
    image=""
    case "$what" in
    keep)
        installed_root_good "$ROOT_DIR" || fail "the existing Mountain Lion files need to be refreshed from the installer image."
        ;;
    download)
        need_space 11
        mkdir -p "$WORK"
        image=$WORK/InstallMacOSX.dmg
        have=$(stat -f%z "$image" 2>/dev/null || echo 0)
        [ "$have" -gt "$SIZE" ] && { rm -f "${image:?}"; have=0; }
        if [ "$have" != "$SIZE" ]; then
            say "downloading $URL (resuming from $have bytes)"
            progress download
            # Quiet: the installer's progress page follows the file's size, and curl's meter would fill the log.
            /usr/bin/curl -fsSL --retry 10 --retry-delay 15 --retry-all-errors -C - -o "$image" "$URL" || fail "the download from Apple did not finish. It resumes from where it stopped when you try again."
        fi
        [ "$(stat -f%z "$image")" = "$SIZE" ] || { rm -f "${image:?}"; fail "the download from Apple came back the wrong size."; }
        ;;
    *)
        need_space 7
        image=$what
        ;;
    esac
    if [ -n "$image" ]; then
        chmod -R u+w "$HOME_DIR/ml-root.new" 2>/dev/null; rm -rf "${HOME_DIR:?}/ml-root.new"
        extract "$image" "$HOME_DIR/ml-root.new"
        prepare_root "$HOME_DIR/ml-root.new"
        chmod -R u+w "$ROOT_DIR" 2>/dev/null; rm -rf "${HOME_DIR:?}/ml-root"
        mv "$HOME_DIR/ml-root.new" "$ROOT_DIR" || fail "could not put the root in place."
    else
        prepare_root "$ROOT_DIR"
    fi
    progress activate
    activate
    rm -rf "${HOME_DIR:?}/setup-work"
    echo done > "$STATE"
    say "ready: $(du -sh "$ROOT_DIR" | cut -f1) in $ROOT_DIR"
    tell_user notification "Mountain Lion's look is ready. Quit and reopen apps to see it."
    sleep 1
}

trap detach_all EXIT

case "${1:-}" in
--extract)
    [ $# = 3 ] || { echo "usage: $0 --extract image.dmg outdir" >&2; exit 2; }
    HOME_DIR=$3; STATE=/dev/null; PROGRESS=""; WORK=${LIONESS_WORK:-${TMPDIR:-/tmp}/lioness-extract}
    mkdir -p "$3"
    extract "$2" "$3"
    say "done: $(du -sh "$3" | cut -f1) in $3"
    ;;
--check)
    installed_root_good "$ROOT_DIR"
    ;;
--job)
    IN_JOB=1
    mkdir -p "$HOME_DIR/log"
    exec >> "$HOME_DIR/log/setup.log" 2>&1
    say "started $(date)"
    [ -f "$SOURCE_FILE" ] || fail "nothing says which image to use."
    setup "$(cat "$SOURCE_FILE")"
    rm -f "${HOME_DIR:?}/setup.source"
    end_job
    ;;
"" | -h | --help)
    sed -n '6,9p' "$0"
    exit 2
    ;;
*)
    if [ "$HOME_DIR" = /Library/Lioness ] && [ "$(id -u)" != 0 ]; then echo "run with sudo" >&2; exit 1; fi
    mkdir -p "$HOME_DIR/log"
    setup "$1"
    ;;
esac
exit 0
