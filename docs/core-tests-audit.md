# CoreTests and release checks

At `1925ad7`, local `make test` exited 0 and printed **All 66 tests passed**.
The [Makefile](../Makefile) runs `swift run CoreTests`. Comparing the 66
`func test…` declarations with the 66 distinct `t.test…` references in the
[manual runner](../Tests/BetterWMCoreTests/main.swift) found no missing or
extra methods. New methods still need manual registration.

| Stage | Evidence | What it establishes |
| --- | --- | --- |
| Local | [Package.swift](../Package.swift) links CoreTests to BetterWMCore only. | Cases exercise layout, directional focus, drag rules, display parking, workspace moves and config migration. The count measures cases. No line or branch coverage was collected. |
| Release | [Release workflow](../.github/workflows/release.yml) runs on v* tags or manual dispatch on macos-15. | The same suite runs before the app bundle build. Signing, notarization, Gatekeeper and packaging checks add distribution assurance. No additional automated app behavior tests appear in the workflow. |
| Pull request | Neither Release nor [Pages](../.github/workflows/pages.yml) subscribes to pull requests. Pages handles selected master pushes and manual dispatch. | GitHub CLI returned empty statusCheckRollup arrays for PRs #13, #12 and #10 and reported master as unprotected. This sample showed no automated pre-merge test or build gate. |

Run `make test` and an unsigned BetterWM build on macOS for PRs to catch
core regressions and app compilation errors before tagging. Live Accessibility
permissions, real window movement and focus across displays still need app-level
verification. The [release guide](RELEASING.md) calls for a manual launch
and feature check on another Mac. This audit inspected release steps without
running them or changing installed apps.
