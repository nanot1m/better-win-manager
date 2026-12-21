# Updater verification at 1925ad7

On macOS arm64, I compiled the bodies of `swap` and `run` from
`Sources/BetterWM/Updater.swift` in a temporary Swift executable with Foundation.
I replaced Bundle.main.bundleURL with a fixture URL. Each swap ran in a fresh
directory with plain directories named Current.app and New.app and an id file
to distinguish contents. No installed bundle was used.

| Initial state or fault | Observed result |
| --- | --- |
| Current and replacement present | New marker at Current.app, backup removed |
| Replacement missing | Error 4, old marker restored at Current.app, no backup left |
| Only .BetterWM-old.app present | Error 4 for missing Current.app, directory left empty |
| Empty Current.app recreated after moving original aside | Error 516 for New.app, empty Current.app and old marker in .BetterWM-old.app |

The last case used a separate harness with a directory creation inserted immediately
before the replacement move and no New.app. It simulates a collision. The restore
error is suppressed. A later swap deletes the previous backup before checking
whether the current bundle can be moved. The backup-only test demonstrates that
loss directly. Reachability through the running app was not established.

## Subprocess checks

Python children issued one os.write of repeated ASCII x bytes to fd 1 or 2,
then exited with status 0 or 7 respectively. A Python supervisor used
communicate with a 1.5-second deadline and killed timed-out harnesses.
Direct controls drained both streams and returned all requested bytes.

| Child | Through updater helper |
| --- | --- |
| 10 bytes stdout | Success |
| 10 bytes stderr | Error 7 with child diagnostic |
| 1 MiB stdout | Deadline exceeded |
| 1 MiB stderr | Deadline exceeded |
| Sleep 10 seconds | Deadline exceeded, child outlived harness and exited later |

The helper waits before reading stderr and never reads stdout. A full pipe can
block the writer while the parent waits for exit. There is no internal deadline.
The sleep case tests slow execution separately. The install callback clears busy
only after unpackAndVerify returns, so a blocked helper can prevent further checks.

## Coverage limits

These are single-run component probes. They do not measure the pipe threshold,
prove an infinite wait, or establish typical ditto, codesign or spctl output.
No downloads, real verification tools, UI, relaunch, cross-volume copies,
disk exhaustion, permission failures or crash recovery were exercised.
