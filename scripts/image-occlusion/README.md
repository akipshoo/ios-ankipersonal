# Image occlusion support

The app bundles the reviewer from the exact Anki commit pinned by the
anki-upstream submodule. Mask parsing, coordinates, rotations, shape classes,
colors, and drawing use upstream code.

From this directory:

    npm ci --ignore-scripts
    npm run build
    npx playwright-core install webkit
    IO_BROWSER=webkit npm test

On Windows, set the IO_BROWSER environment variable to webkit before npm test.
Without that variable, tests use Chrome on Windows or Playwright Chromium.

The checked-in files in AnkiApp/Resources let Xcode build without npm.
The check-occlusion workflow checks bundle reproducibility and runs tests in WebKit.

The build replaces the editor-only tools module with its own upstream constants,
and provides a minimal translation adapter for the missing-image message.
It adapts resize registration and resets toggle state for a persistent viewer.
The entry module registers anki.imageOcclusion before card scripts run and keeps
images hidden until their masks are drawn. Missing images, empty mask data, and
stale callbacks never mark a card ready.

This supports Anki's built-in image-occlusion templates. Other add-on templates
may use separate JavaScript and media resources.
