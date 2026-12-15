# Open Bot Avatar

The app bundles the official [Open Bot Avatar](https://github.com/DominikScholz/open-bot-avatar)
0.5.2 renderer with Flat, Fluffy and Glass finishes. `avatar-catalog.json` contains all
seven package examples and the sixteen community shapes from the upstream `gallery/`
at commit `e10afe49d46da8ffcc6545f5d6e8ba1de4ea8c5d`. The transparent WebKit views use
local files and receive pointer positions from the floating panel.

To update the bridge, edit `Tools/open-bot-avatar-live.js` and run
`bash Tools/build-open-bot-avatar-live.sh`. The generated bundle is checked in so
the app can build without npm.

Copyright (c) 2026 Dominik Scholz. See `LICENSE` for the MIT license.
