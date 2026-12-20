# House

A native, view-only Markdown reader for macOS 14 and later. House uses Swift Markdown for parsing and AppKit for display, selection, and search.

## Reading

Drop a document into the window or press **⌘O**. Use **Contents** to jump to a heading. House shows one document at a time.

| Shortcut | Action |
| --- | --- |
| ⌘F | Find |
| ⌘G | Next match |
| ⇧⌘G | Previous match |
| ⌘+ | Larger text |
| ⌘− | Smaller text |
| ⌘0 | Reset size |
| ⌘R | Reload from disk |

## Build and run

Use a Mac with the Swift 6 toolchain and Xcode command line tools. The first build downloads Swift Markdown and its cmark dependency.

```sh
./build.sh
open House.app
swift test -c release
```

The script builds a locally signed app for the current architecture. You can move it to Applications or open a document directly from this directory.

```sh
open -a "$PWD/House.app" README.md
```

## Make House the default app for .md files

1. Copy `House.app` to `/Applications`.
2. In Finder, select any `.md` file and press **⌘I** to open **Get Info**.
3. Expand **Open with** and select **House**. If it’s missing, choose **Other…** and select `/Applications/House.app`.
4. Click **Change All…** and confirm.

To check the default, double-click another `.md` file in Finder or run `open README.md` from the project directory. The file should open in House.

## Rendering

House reads UTF-8 files and formats them off the main thread. The text view lays out visible regions on demand. House keeps the source file untouched.

- Images appear as alt text. House fetches no remote assets.
- Tables use tab stops. Long cells may wrap or misalign.
- HTML blocks appear as source. Inline HTML styling is ignored.
- Links to Markdown files open in the current window. Web links open in your browser.
