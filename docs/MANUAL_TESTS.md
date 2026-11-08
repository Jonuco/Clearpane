# Manual acceptance tests

Run on macOS 15.8 Intel with the affected OpenCore GPU, and on Apple Silicon.
Record OS, architecture, GPU, application build and outcomes in VALIDATION.md.

1. `make universal`, `make verify`, launch `dist/Binoculars.app`.
2. Open each fixture with Cmd+O: JPEG, PNG, AVIF, WebP. Confirm four quadrants:
   red/green on the top row, blue/white below. No blank, striped, or corrupt frame.
3. Open a real photo in a mixed-format folder via Finder Open With. Confirm the
   selected file is shown, counter is correct, numeric order is natural, and both
   arrow buttons/keys work. At boundaries the buttons disable, with no wrapping.
4. Drop a photo from a different folder. Confirm navigation changes folders.
5. Resize, enter full screen with Ctrl+Cmd+F and double click, then exit with Esc.
   Confirm aspect ratio and fit, including portrait and transparent images.
6. Toggle fade with Cmd+D. Confirm it persists after quitting. Enable Reduce Motion
   in macOS Accessibility; confirm transition becomes immediate. Confirm no redraw
   timer persists while idle (Instruments / Activity Monitor).
7. Navigate rapidly through large images, including corrupt and deleted files.
   Final filename, counter and pixels must agree; UI must remain responsive.
   Check memory settles after decode/fade rather than growing with each photo.
8. Open invalid data named .avif; error should appear, and arrows should continue
   to other supported files. Check inaccessible folders show a useful error.
9. Quit, double-click a file already associated with Binoculars; verify cold-start
   Finder delivery. Verify file-open events work when app is already running.
10. Test GPU artifacts with fade both on and off. Record separately from decoder
    tests. CPU decoding does not remove the WindowServer compositor dependency.

## Detail inspection

11. Open a photo wider than 4096 px with visible small text/details. Click an
    off-center detail: it stays under the pointer at 100%. The loading-detail
    status must disappear after native-resolution pixels replace the preview.
12. Drag while zoomed: image follows the pointer without jumping. Drag past each
    edge: it clamps; dimensions smaller than the viewport stay centered.
    Releasing after a drag must not toggle back to fit; a plain click must.
13. In full screen, zoom then press Esc: return to fit while remaining full screen.
    Press Esc again to exit full screen. Check double click and toolbar still work.
14. Resize or move between Retina/non-Retina screens while zoomed: preserve the
    inspected center with one image pixel per backing pixel. Pan after resizing.
15. Zoom, immediately return to fit, navigate or open another folder while detail
    is loading. No stale detail may replace the new photo or restore zoom.
    Repeat across photos; full-resolution bitmaps should be released on fit.

No claims of passing are implied by this checklist.
