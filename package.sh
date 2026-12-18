#!/bin/zsh
# Builds a Release Tangens.app that runs on another Mac, and zips it to build/package/Tangens.zip to send to a tester.
#
# macOS keeps the Screen Recording and Accessibility permissions from one build to the next while the bundle
# identifier (com.tangens.appTangens) and the signing team stay the same, so send every build signed the same way.
#
# Signed with a "Developer ID Application" certificate, the app is also notarized: the tester opens it with a
# double-click. This needs, once, an app-specific password (from account.apple.com) saved with:
#   xcrun notarytool store-credentials tangens-notary --apple-id <you@tangensinc.com> --team-id QAF5L3778J
# Signed with an "Apple Development" certificate (the default when there is no Developer ID), it isn't notarized, and
# the tester runs this once per build before opening it:
#   xattr -dr com.apple.quarantine /Applications/appTangens.app
#
# Pick the certificate with TANGENS_SIGN_IDENTITY (its name or hash from `security find-identity -v -p codesigning`).
set -euo pipefail

src=${0:A:h}
qt=${QT_DIR:-$HOME/Qt/6.12.0/macos}
out=$src/build/package
path=($HOME/Qt/Tools/CMake/CMake.app/Contents/bin $path)
app=$out/build/appTangens.app

identities=$(security find-identity -v -p codesigning)
identity=${TANGENS_SIGN_IDENTITY:-}
if [[ -z $identity ]]; then
    identity=$(echo $identities | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)
fi
if [[ -z $identity ]]; then
    identity=$(echo $identities | grep -o '"Apple Development: [^"]*2N72K99W65)"' | head -1 | tr -d '"' || true)
fi
if [[ -z $identity ]]; then
    echo "No signing certificate found" >&2
    exit 1
fi
echo "Signing with $identity"

# Build
cmake -S $src -B $out/build -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=$qt -DTANGENS_SIGN_IDENTITY=$identity
cmake --build $out/build --parallel
rm -rf $out/Tangens.zip

# Copy Qt into the app
$qt/bin/macdeployqt $app -qmldir=$src
# Plugins Tangens doesn't use, that need libraries a tester's Mac doesn't have (databases, a serial port GPS)
rm -f $app/Contents/PlugIns/sqldrivers/libqsql{mimer,odbc,psql}.dylib $app/Contents/PlugIns/position/libqtposition_nmea.dylib

# Sign everything inside with the hardened runtime notarization needs, then the web page helper again with the
# entitlements Qt gave it (it runs JavaScript), then the app around them with its
# own (Tangens.entitlements), without which the hardened runtime blocks the camera, microphone and location
codesign --force --deep --options runtime --timestamp --sign $identity $app
codesign -d --entitlements $out/webengine.entitlements --xml \
    $qt/lib/QtWebEngineCore.framework/Helpers/QtWebEngineProcess.app
codesign --force --options runtime --timestamp --entitlements $out/webengine.entitlements --sign $identity \
    $app/Contents/Frameworks/QtWebEngineCore.framework/Helpers/QtWebEngineProcess.app
codesign --force --options runtime --timestamp --entitlements $src/Tangens.entitlements --sign $identity $app
codesign --verify --deep --strict $app

ditto -c -k --keepParent $app $out/Tangens.zip

if [[ $identity == "Developer ID Application:"* ]]; then
    xcrun notarytool submit $out/Tangens.zip --keychain-profile tangens-notary --wait
    xcrun stapler staple $app
    rm $out/Tangens.zip
    ditto -c -k --keepParent $app $out/Tangens.zip
    echo "Notarized: the tester can open it directly"
else
    echo "Not notarized (no Developer ID certificate): the tester runs once per build"
    echo "  xattr -dr com.apple.quarantine /Applications/appTangens.app"
fi
echo "Ready: $out/Tangens.zip"
