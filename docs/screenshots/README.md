The gallery uses original demo content from CI's UI tours. New captures come
from `master`; existing iPhone and extra iPad images from #26 are retained.
Only image size, color mode and PNG compression are adjusted for the README.

| Files | CI source | Artifact and frames | Output width |
| --- | --- | --- | --- |
| `iphone-{light,dark}-*.png` (retained) | [Original capture commit](https://github.com/vpetersson/swift-multica/commit/5a642f10717e88da9c316a0e7d07e3573ecc21f1), recorded run `46185714115` | `screenshots-iphone`, `iphone-pro/readme-{light,dark}-*.png` | 500px |
| `ipad-{inbox,work,project}.png` | [46373570844](https://github.com/vpetersson/swift-multica/actions/runs/46373570844) | `screenshots-ipad`, `ipad-pro-13/readme-ipad-{1-inbox,3-work,4-project}.png` | 1000px |
| `ipad-issue.png` | [46373570844](https://github.com/vpetersson/swift-multica/actions/runs/46373570844) | `screenshots-ipad`, `ipad-pro-11/02-issue-detail.png` | 1000px |
| Other `ipad-*.png` (retained) | [Original capture commit](https://github.com/vpetersson/swift-multica/commit/3638fe6558a07b0cd8b7334502727f5bc392a801), recorded run `46185714115` | `screenshots-ipad`, `ipad-pro-13/readme-ipad-*.png` | 1000px |
| `mac-{inbox,issue,work,project,sign-in}.png` | [46694435842](https://github.com/vpetersson/swift-multica/actions/runs/46694435842) | `screenshots-macos`, `mac-{01-inbox,02-issue-detail,03-all-issues,06-project,12-sign-in}.png` | 1024px |

The iPad issue frame is taken at the top of the issue so its title, active run
and properties are visible. The main gallery shows four views per platform;
the existing extra iPhone and iPad images remain in expandable galleries.

`scripts/update-screenshots.sh <run-id>` refreshes the original iPhone/iPad
sets on macOS using `sips`. For the selected frames above, scale proportionally
without upscaling and save as optimized RGB PNGs. Do not crop, redraw, or alter
the app content. Review each image before committing it.
