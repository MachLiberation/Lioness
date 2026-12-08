#!/bin/sh
# Builds build/Lioness-<version>.pkg: appkitd, the renderer, the Ammonia tweak, and the page and script that fetch or unpack
# Mountain Lion on the user's machine. It holds none of Apple's files, and is unsigned. Building it needs the Xcode tools and
# an ml-root (Scripts/ExtractImage.sh); installing it needs neither.
#   Scripts/BuildPackage.sh [version]
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${1:-2.0.0}
BUILD="$ROOT/build"
STAGE="$BUILD/pkg-root"
HOME_STAGE="$STAGE/Library/Lioness"
PLUGINS="$BUILD/pkg-plugins"
BUNDLE="$PLUGINS/LionessImage.bundle"
PROGRESS_BUNDLE="$PLUGINS/LionessProgress.bundle"
COMPONENTS="$BUILD/pkg-components.plist"
OUT="$BUILD/Lioness-$VERSION.pkg"
UNINSTALL_OUT="$BUILD/Lioness-Uninstaller-$VERSION.pkg"
UNINSTALL_SCRIPTS="$BUILD/pkg-uninstall-scripts"
RENDERER="$ROOT/ml-root/usr/libexec/lioness/renderer"
cmake --build "$BUILD" --target \
    appkitd skylightaugmentord lionessmenud LionessSpotlight LionessMenuExtras LionessBunzip2 \
    LionessAqua LionessMenus DockFixes LionessRenderer
chmod -R u+w "$STAGE" 2>/dev/null || true
rm -rf "${BUILD:?}/pkg-root" "${BUILD:?}/pkg-plugins" "${BUILD:?}/pkg-uninstall-scripts" "${OUT:?}" "${UNINSTALL_OUT:?}"
mkdir -p "$HOME_STAGE/tweak" "$BUNDLE/Contents/MacOS" "$PROGRESS_BUNDLE/Contents/MacOS"

cp "$BUILD/appkitd" "$BUILD/skylightaugmentord" "$BUILD/lionessmenud" "$BUILD/LionessSpotlight" "$BUILD/LionessBunzip2" \
   "$RENDERER" "$HOME_STAGE/"
cp -R "$BUILD/LionessMenuExtras.app" "$HOME_STAGE/"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$HOME_STAGE/LionessMenuExtras.app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$HOME_STAGE/LionessMenuExtras.app/Contents/Info.plist"
cp "$BUILD/libLionessAqua.dylib" "$BUILD/libLionessMenus.dylib" "$BUILD/libDockFixes.dylib" "$HOME_STAGE/tweak/"
cp "$ROOT/Package/LionessSetup.sh" "$ROOT/Package/Uninstall.sh" \
   "$ROOT/Package/libLionessAqua.dylib.blacklist" "$ROOT/Package/libLionessMenus.dylib.blacklist" \
   "$ROOT/Package/libDockFixes.dylib.blacklist" \
   "$ROOT/Package/com.lioness.appkitd.plist" "$ROOT/Package/com.lioness.skylightaugmentord.plist" \
   "$ROOT/Package/com.lioness.menud.plist" "$ROOT/Package/com.lioness.menu-extras.plist" \
   "$ROOT/Package/com.lioness.setup.plist" "$HOME_STAGE/"
codesign -f -s - "$HOME_STAGE/appkitd" "$HOME_STAGE/skylightaugmentord" "$HOME_STAGE/lionessmenud" \
   "$HOME_STAGE/LionessSpotlight" "$HOME_STAGE/LionessBunzip2" "$HOME_STAGE/LionessMenuExtras.app" \
   "$HOME_STAGE/tweak/libLionessAqua.dylib" "$HOME_STAGE/tweak/libLionessMenus.dylib" "$HOME_STAGE/tweak/libDockFixes.dylib"
# The daemon runs as nobody, and everything it reads must be readable by it.
chmod -R a+rX,go-w "$HOME_STAGE"
chmod 755 "$HOME_STAGE/appkitd" "$HOME_STAGE/skylightaugmentord" "$HOME_STAGE/lionessmenud" \
   "$HOME_STAGE/LionessSpotlight" "$HOME_STAGE/LionessBunzip2" "$HOME_STAGE/LionessSetup.sh" "$HOME_STAGE/Uninstall.sh"
chmod 755 "$ROOT/Package/Scripts/preinstall" "$ROOT/Package/Scripts/postinstall"
find "$STAGE" -type f -exec xattr -c {} +   # or pkgbuild writes them out as ._ files
# The pages run in Installer's plugin service, which is arm64e or x86_64: the image choice before Install, and the
# setup's progress after it.
plugin() {   # source info bundle executable
    sed "s/VERSION/$VERSION/g" "$2" > "$3/Contents/Info.plist"
    clang -arch arm64e -arch x86_64 -mmacosx-version-min=11.0 -bundle -fobjc-arc -Wno-deprecated-declarations \
        -framework Cocoa -framework InstallerPlugins "$1" -o "$3/Contents/MacOS/$4"
    codesign -f -s - "$3"
}
plugin "$ROOT/Package/Plugin/LionessImage.m" "$ROOT/Package/Plugin/Info.plist" "$BUNDLE" LionessImage
plugin "$ROOT/Package/Plugin/LionessProgress.m" "$ROOT/Package/Plugin/ProgressInfo.plist" "$PROGRESS_BUNDLE" LionessProgress
cp "$ROOT/Package/Plugin/InstallerSections.plist" "$PLUGINS/"
sed "s/VERSION/$VERSION/g" "$ROOT/Package/Distribution.xml" > "$BUILD/Distribution.xml"
# Not relocatable: otherwise Installer puts LionessMenuExtras.app wherever another copy with its identifier is (a build
# folder, say), and /Library/Lioness goes without it.
pkgbuild --analyze --root "$STAGE" "$COMPONENTS"
plutil -replace 0.BundleIsRelocatable -bool NO "$COMPONENTS"
pkgbuild --root "$STAGE" --component-plist "$COMPONENTS" --identifier com.lioness.appkit --version "$VERSION" \
    --ownership recommended --scripts "$ROOT/Package/Scripts" --install-location / "$BUILD/Lioness-component.pkg"
rm -f "${COMPONENTS:?}"
productbuild --distribution "$BUILD/Distribution.xml" --plugins "$PLUGINS" --package-path "$BUILD" "$OUT"
rm -f "${BUILD:?}/Lioness-component.pkg"

mkdir -p "$UNINSTALL_SCRIPTS"
cp "$ROOT/Package/Uninstall.sh" "$UNINSTALL_SCRIPTS/postinstall"
chmod 755 "$UNINSTALL_SCRIPTS/postinstall"
xattr -c "$UNINSTALL_SCRIPTS/postinstall"
sed "s/VERSION/$VERSION/g" "$ROOT/Package/UninstallDistribution.xml" > "$BUILD/UninstallDistribution.xml"
pkgbuild --nopayload --identifier com.lioness.uninstaller --version "$VERSION" \
    --scripts "$UNINSTALL_SCRIPTS" "$BUILD/Lioness-uninstaller-component.pkg"
productbuild --distribution "$BUILD/UninstallDistribution.xml" --package-path "$BUILD" "$UNINSTALL_OUT"
rm -rf "${BUILD:?}/Lioness-uninstaller-component.pkg" "${BUILD:?}/pkg-uninstall-scripts"
ls -la "$OUT" "$UNINSTALL_OUT"
