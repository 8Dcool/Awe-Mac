#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu
cd "$(dirname "$0")/.."
xcodegen generate -q
xcodebuild -project Awe.xcodeproj -scheme Awe -configuration Release \
  -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath build/mac \
  CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO -quiet build
app=build/mac/Build/Products/Release-maccatalyst/Awe.app
codesign --verify --strict "$app"
echo "$app"
