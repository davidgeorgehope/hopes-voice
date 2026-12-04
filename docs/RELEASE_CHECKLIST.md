# iOS release checklist

Do every step before an App Store submission. App Review installs the exact uploaded build on
a clean device running the newest iOS or iPadOS and opens it cold. Our everyday dev builds
are Debug builds, installed over an existing board, on devices that sit in Guided Access. Those
runs prove nothing about a first launch. (iOS 1.0 build 2 was rejected under 2.1 for crashing
after the initial launch; see the GitHub issue "iOS: app crashes after first launch (App Review 2.1)".)

1. **Bump the build number** (`CURRENT_PROJECT_VERSION` on the BestWishes target, both configs).
2. **Archive Release** from a clean `main` (`git status` empty). Note the commit in the PR or issue.
3. **Simulators, newest runtimes** (`xcrun simctl list runtimes`), on one iPhone and one iPad:
   build Release for the simulator from the same commit, then run
   `ios/scripts/first-launch-check.sh <sim> <BestWishes.app> <out> 30` on each. Look at each screenshot.
4. **Reviewer session**: on a freshly uninstalled simulator, run
   `xcodebuild test -configuration Release ENABLE_TESTABILITY=YES -only-testing:BestWishesUITests/FirstLaunchUITests`
   on an iPhone and on an iPad on the newest runtimes.
5. **Physical devices**: install the Release build fresh (delete the app first) on an iPhone and on an
   iPad running the newest OS, with Guided Access off. Then:
   - launch cold and tap words
   - pull to refresh
   - hold to edit
   - rotate
   - resize or split the window on iPadOS 26+
   - with a hardware keyboard attached if possible
   - relaunch at least three times
   Then check Settings → Privacy & Security → Analytics Data, or
   `xcrun devicectl device info files --domain-type systemCrashLogs`, for `BestWishes-*.ips`.
6. Run the full test suite (PerformanceTests.testTapToFeedbackLatency may flake under load; rerun it alone).
7. Only then upload, and only with the owner's OK.
