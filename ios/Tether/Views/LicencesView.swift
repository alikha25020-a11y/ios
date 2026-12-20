import SwiftUI

/// Plain text page showing the full LICENSE and NOTICE texts.
struct LicencesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(verbatim: Self.licenseText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Divider()
                Text(verbatim: Self.noticeText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityIdentifier("licences.text")
        .navigationTitle("Open-source licences")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let licenseText = """
MIT License

Copyright (c) 2026 The Tether authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""

    private static let noticeText = """
Tether
Copyright (c) 2026 The Tether authors. Licensed under the MIT License (see LICENSE).

The file-transfer extension (`x.tether.files`: `android/core/src/main/java/app/tether/core/ext/FilesExtension.kt`,
its tests, `ExtensionRegistry.setEnabled`, protocol §7.10 and `protocol/fixtures/x.tether.files*.json`) is adapted
from Pol (https://github.com/eblis67/pol), Copyright (c) 2026 The Tether authors, licensed under the MIT License
(same licence text as `LICENSE`).

The Android apps are built with these libraries, fetched by
Gradle at build time and included in the APKs you build (the Android client, `android/client`, uses only Concentus,
ZXing core and the Kotlin standard library from this list):

| Library | Version | Licence | Used for |
| --- | --- | --- | --- |
| Concentus (io.github.jaredmdobson:concentus) | 1.0.2 | BSD 3-Clause (the Opus licence) | Opus encoding and decoding of call audio |
| libadb-android (com.github.MuntashirAkon) | 3.1.1 | Apache-2.0 (dual-licensed GPL-3.0-or-later or Apache-2.0; used under Apache-2.0) | Pairing with and talking to the phone's own Wireless debugging |
| spake2-android (com.github.MuntashirAkon.spake2-java), via libadb-android | 2.2.1 | LGPL-3.0 | The SPAKE2 exchange of Wireless debugging pairing |
| ZXing core (com.google.zxing:core) | 3.5.4 | Apache-2.0 | Drawing the pairing QR code; reading it in the Android client |
| Conscrypt (org.conscrypt:conscrypt-android) | 2.5.3 | Apache-2.0 | TLS for Wireless debugging |
| Bouncy Castle (bcprov, bcpkix, bcutil, jdk15to18) | 1.81 | Bouncy Castle Licence (MIT-style) | Certificates for Wireless debugging |
| Kotlin standard library, AndroidX annotations | | Apache-2.0 | |
| Gradle wrapper | | Apache-2.0 | Build |

The Android app's screen icons (`android/app/src/main/res/drawable/ic_ui_*.xml`) are Material Symbols Rounded by
Google (https://github.com/google/material-design-icons), Apache-2.0, converted to Android vector drawables.

The iPhone app uses Apple's frameworks, one vendored C library and Swift packages fetched by Swift Package Manager
at build time (versions pinned in `ios/Tether.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`):

| Library | Version | Licence | Used for |
| --- | --- | --- | --- |
| libopus (`ios/TetherCore/Sources/COpus`, unmodified sources, floating point, no assembly; licence in `COPYING` there) | 1.5.2 | BSD 3-Clause | Opus decoding with packet-loss concealment and encoding on the iPhone |
| swift-perception (Point-Free) | 2.0.12 | MIT | Observation on iOS 16 (native Observation on iOS 17 and later) |
| swift-issue-reporting (Point-Free) | 2.1.2 | MIT | Dependency of swift-perception |
| swift-syntax (Swift project) | 604.0.0 | Apache-2.0 with Runtime Library Exception | Build time only: swift-perception's macros |

The Swift SDK (the root `Package.swift`, the same TetherCore sources and libopus as above) adds these packages, fetched
by Swift Package Manager when another package depends on it:

| Library | Version | Licence | Used for |
| --- | --- | --- | --- |
| swift-crypto (Apple) | 3.x or 4.x | Apache-2.0 | P-256, HKDF, AES-GCM on Linux and other platforms without CryptoKit (Apple platforms use CryptoKit; it is not linked there) |
| swift-asn1 (Apple), via swift-crypto | | Apache-2.0 | Dependency of swift-crypto |
| swift-docc-plugin and swift-docc-symbolkit (Swift project) | 1.x | Apache-2.0 | Build time only: `swift package generate-documentation`; nothing of it is in a built product |

The interactive Persian install guide (`docs/fa/install.html`) inlines 26 icons from Lucide (lucide.dev, version 0.460.0,
ISC licence, Copyright (c) Lucide Contributors) and CSS generated with Tailwind CSS 3.4.17 (MIT); it loads nothing
from other sites.

LGPL note: spake2-android is used as an unmodified library. If you distribute an APK built from this project, the
LGPL-3.0 applies to that component: provide its source (https://github.com/MuntashirAkon/spake2-java) and allow it
to be replaced, for example by pointing to this repository's build instructions.
"""
}
