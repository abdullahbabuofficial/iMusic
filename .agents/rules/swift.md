---
trigger: glob
globs: "*.swift"
description: "Swift rules for iMusic."
---

# Swift rules

- Swift 6 language mode. Fix data races, do not silence them.
- SwiftData objects stay inside the actor that fetched them.
- Logic that can be pure goes in Packages/iMusicCore, with tests.
