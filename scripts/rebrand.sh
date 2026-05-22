#!/usr/bin/env bash
# Rebrand Refrigate onto your own bundle identifier so you can run your own
# copy under your own Apple Developer account. See FORKING.md.
#
# Usage:  scripts/rebrand.sh com.yourname.refrigate
set -euo pipefail

OLD="dev.finklea.refrigate"
NEW="${1:-}"

if [ -z "$NEW" ]; then
    echo "usage: scripts/rebrand.sh <your.bundle.id>    e.g. com.yourname.refrigate" >&2
    exit 2
fi

cd "$(dirname "$0")/.."

# Every file where the bundle identifier is functionally significant: the
# Xcode bundle IDs, the App Group, the Keychain service names, the OSLog
# subsystem, and the notifier's APNs topic.
files=(
    ios/project.yml
    ios/Refrigate/Refrigate.entitlements
    ios/RefrigateNotificationService/RefrigateNotificationService.entitlements
    ios/Refrigate/Push/NotifierSettings.swift
    ios/Refrigate/Storage/KeychainStore.swift
    ios/Refrigate/Storage/ServerProfile.swift
    ios/Refrigate/Features/Events/EventClipPlayer.swift
    ios/Refrigate/Streaming/WebRTCPlayer.swift
    ios/RefrigateTests/KeychainStoreTests.swift
    notifier/config.yaml
    notifier/internal/config/config_test.go
    notifier/DOCS.md
    notifier/README.md
    README.md
)

old_re="${OLD//./\\.}"
changed=0
for f in "${files[@]}"; do
    if grep -q "$old_re" "$f"; then
        tmp="$(mktemp)"
        sed "s/$old_re/$NEW/g" "$f" > "$tmp"
        mv "$tmp" "$f"
        echo "  rebranded  $f"
        changed=$((changed + 1))
    fi
done

echo
echo "Rewrote $OLD -> $NEW across $changed files."
echo "Next:"
echo "  1. Review the changes with 'git diff'."
echo "  2. export DEVELOPMENT_TEAM=<your Apple Team ID>"
echo "  3. make generate && make test"
