#!/bin/bash
# Builds and tests the SharedModels package on Linux (CI's swift:6.0 container, or any machine with
# Swift 6). SharedModels is plain Foundation apart from two Apple-only calls, so this copies it to a
# scratch package and stands in for them:
#   - WidgetSnapshot's App Group container (FileManager.containerURL) is nil, as with no App Group;
#   - String(localized:) returns its key (Linux Foundation has no String Catalogs).
# Usage: scripts/linux-shared-models-tests.sh [test filter]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${LINUX_TESTS_DIR:-$(mktemp -d)}
rm -rf "$WORK/Sources" "$WORK/Tests"
mkdir -p "$WORK/Sources/SharedModels" "$WORK/Tests/SharedModelsTests"
cp -R "$REPO/Packages/DayLedgerKit/Sources/SharedModels/." "$WORK/Sources/SharedModels/"
cp -R "$REPO/Packages/DayLedgerKit/Tests/SharedModelsTests/." "$WORK/Tests/SharedModelsTests/"

SNAPSHOT="$WORK/Sources/SharedModels/WidgetSnapshot.swift"
APPLE_ONLY='let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)'
if ! grep -qF "$APPLE_ONLY" "$SNAPSHOT"; then
    echo "error: WidgetSnapshot.swift no longer has the App Group line this script stubs out; update the script." >&2
    exit 1
fi
sed -i "s/$APPLE_ONLY/let container = Optional<URL>.none/" "$SNAPSHOT"

cat > "$WORK/Sources/SharedModels/LinuxShim.swift" <<'SWIFT'
#if os(Linux)
import Foundation
extension String {
    init(localized key: String, table: String? = nil, bundle: Bundle? = nil, locale: Locale = .current,
         comment: StaticString? = nil) {
        self = key
    }
}
#endif
SWIFT

cat > "$WORK/Package.swift" <<'SWIFT'
// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SharedModelsLinux",
    targets: [
        .target(name: "SharedModels"),
        .testTarget(name: "SharedModelsTests", dependencies: ["SharedModels"]),
    ]
)
SWIFT

cd "$WORK"
swift build --build-tests
if [ -n "${1:-}" ]; then
    swift test --skip-build --filter "$1"
else
    swift test --skip-build
fi
