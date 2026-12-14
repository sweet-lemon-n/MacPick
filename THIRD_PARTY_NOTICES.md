# Third-party notices

MacPick is an independent, from-scratch implementation inspired by
[MacPacker](https://github.com/MacPacker/MacPacker), which is licensed under
GPL-3.0. No MacPacker source code is included in this repository.

## 7-Zip

The main application bundles the macOS `7zz` command-line program from
[7-Zip 25.01](https://www.7-zip.org), by Igor Pavlov. 7-Zip is licensed under
the GNU LGPL; the unRAR code is subject to the unRAR restriction. The complete
license text is included in the app at
`Contents/Resources/7-Zip-License.txt` and in `tools/License.txt`.

## libarchive

The Quick Look extension links against the libarchive system library provided by
macOS (`/usr/lib/libarchive.2.dylib`) for in-process, read-only preview. It is
not bundled with the app and remains subject to Apple's system-library terms.
libarchive itself is BSD-licensed.

## Apple frameworks

AppKit, SwiftUI, Quick Look, Foundation, CoreGraphics and UniformTypeIdentifiers
are provided by macOS.
