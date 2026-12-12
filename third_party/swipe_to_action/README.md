# swipe_to_action local patch

Source: `swipe_to_action` 0.3.0 from pub.dev.
Upstream: https://inex.dev/inex/swipe_to_action

This directory retains the upstream library and MIT license. The only library
change is a `mounted` guard before the post-frame `setState` in `Swipeable.build`,
preventing updates after a message widget has been disposed.

The application uses this package through a path dependency so the fix is
reproducible without modifying the global pub cache. Once an upstream release
includes this lifecycle guard, restore the hosted dependency in the root
`pubspec.yaml`, regenerate `pubspec.lock`, and remove this directory.
