## Summary

<!-- Briefly describe what this pull request changes and why. -->

## Related issue

<!-- Link any related issue, e.g. Fixes #123 -->

## Checklist

- [ ] `scripts/test.sh` passes locally
- [ ] `scripts/build.sh Release` builds with zero warnings under Swift 6 strict concurrency
- [ ] `scripts/test-app-ui.sh .build/xcode Release --headless` passes
- [ ] Core logic in `Packages/DownloaderCore` remains free of SwiftUI/AppKit dependencies
- [ ] No browser-cookie/session features, private URLs, credentials, or third-party binaries were added
- [ ] Commits include a `Signed-off-by` line (`git commit -s`) agreeing to the DCO and license grant in [`CONTRIBUTING.md`](../CONTRIBUTING.md)
