#!/bin/bash
# Type-checks the app code without a Mac, using small stand-ins for Apple's frameworks.
# It catches syntax, isolation, Sendable and typed-throws errors before a Mac build is paid for.
# It does NOT prove Apple's own signatures, SwiftUI views, or anything at run time. Only CI does.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/app" "$WORK/out" "$WORK/tests"
cp App/AppContainer.swift Core/*/*.swift Features/*/*Model.swift DesignSystem/*.swift TestSupport/*.swift "$WORK/app/"
cp Scripts/typecheck/LinuxStandIns.swift "$WORK/app/"
cp iMusicTests/*.swift "$WORK/tests/"
rm -f "$WORK/app/ArtworkStore.swift"            # ImageIO has no stand-in
cp Scripts/typecheck/AnalysisStandIns.swift "$WORK/app/"   # for these three: AVAssetReader, UIDevice, MediaPlayer
rm -f "$WORK/app/AudioAnalyzer.swift" "$WORK/app/AnalysisConditions.swift" "$WORK/app/MediaLibraryMusicApp.swift" "$WORK/tests/AnalysisDecodingTests.swift"
perl -pi -e 's/^\@ModelActor$//; s/^actor LibraryDatabase \{$/actor LibraryDatabase { let modelContext: ModelContext; init(modelContext: sending ModelContext){self.modelContext=modelContext}/' "$WORK/app/LibraryDatabase.swift"
perl -0pi -e 's/\@Model final class (\w+) \{/final class $1: PersistentModel {/g; s/#Unique<[^\n]*\n/\n/g; s/#Index<\w+>\(.*?\)\n/\n/gs; s/\@Relationship\(.*?\) var/var/g' "$WORK/app/LibrarySchema.swift"
perl -pi -e 's/import CoreGraphics/import Foundation/' "$WORK/app/LibraryGrid.swift"

SWIFT6=(swiftc -swift-version 6 -parse-as-library -I "$WORK/out")
for stub in Scripts/typecheck/stubs/*.swift; do
  name="$(basename "$stub" .swift)"
  "${SWIFT6[@]}" -emit-module -module-name "$name" "$stub" -o "$WORK/out/$name.swiftmodule"
done
find Packages/iMusicCore/Sources -name '*.swift' -print0 |
  xargs -0 "${SWIFT6[@]}" -emit-module -module-name iMusicCore -o "$WORK/out/iMusicCore.swiftmodule"
"${SWIFT6[@]}" -emit-module -enable-testing -D DEBUG -module-name iMusic "$WORK"/app/*.swift -o "$WORK/out/iMusic.swiftmodule"
"${SWIFT6[@]}" -typecheck -module-name iMusicTests "$WORK"/tests/*.swift
swiftc -frontend -parse -swift-version 6 App/*.swift Core/*/*.swift Features/*/*.swift iMusicUITests/*.swift
echo "Type check passed. A Mac build must still prove it."
