#!/bin/zsh
set -euo pipefail

SCRIPT_DIR=${0:A:h}
REPO_ROOT=${SCRIPT_DIR:h}
SDK_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk
BUILD_DIR=$(mktemp -d /private/tmp/dayflow-preview.XXXXXX)
APP_PATH="$BUILD_DIR/DayflowResearchPreview.app"
CONTENTS_PATH="$APP_PATH/Contents"
MODULE_CACHE=/private/tmp/dayflow-research-preview-module-cache

mkdir -p "$CONTENTS_PATH/MacOS" "$MODULE_CACHE"
cp "$SCRIPT_DIR/Info.plist" "$CONTENTS_PATH/Info.plist"

env \
  CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" \
  SWIFT_MODULECACHE_PATH="$MODULE_CACHE" \
  swiftc \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macosx15.4 \
    -parse-as-library \
    "$REPO_ROOT/Dayflow/Dayflow/Core/FocusOrb/FocusOrbModels.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Core/HourlyReview/HourlyReviewModels.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Core/HourlyReview/HourlyTaskJournal.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Views/FocusOrb/HourlyTaskJournalView.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Views/FocusOrb/SaveCelebration.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Views/FocusOrb/FocusOrbPasteableField.swift" \
    "$REPO_ROOT/Dayflow/Dayflow/Views/FocusOrb/FocusOrbSurface.swift" \
    "$SCRIPT_DIR/PreviewApp.swift" \
    -o "$CONTENTS_PATH/MacOS/DayflowResearchPreview"

codesign --force --sign - "$APP_PATH"
echo "$APP_PATH"
