#!/bin/sh
# Tek doğrulama kapısı: derleme (uyarı = hata), testler ve mimari kurallar.
# Commit'ten önce çalışır; yeşil değilse iş bitmemiştir.
set -eu
cd "$(dirname "$0")/.."

fail=0
ban() { # ban <açıklama> <regex> <yol...>
    msg=$1 re=$2; shift 2
    if hits=$(grep -rnE "$re" "$@"); then
        printf '\n✗ %s\n%s\n' "$msg" "$hits"
        fail=1
    fi
}

ban "TokenglassCore must not import UI frameworks: keep the logic UI-free and testable; move UI code to Sources/Tokenglass." \
    '^[[:space:]]*(@[a-zA-Z_]+[[:space:]]+)*import[[:space:]]+(AppKit|SwiftUI|Cocoa|Sparkle)' Sources/TokenglassCore
ban "No escape hatches in app code: handle the error or fix the isolation instead of try!, @unchecked or nonisolated(unsafe)." \
    'try!|@unchecked|nonisolated\(unsafe\)' Sources
[ "$fail" = 0 ] || exit 1

# The index store only serves editors; CI has none.
swift build --build-tests ${CI:+--disable-index-store}
swift test --skip-build --quiet
printf "\n✓ verify passed\n"
