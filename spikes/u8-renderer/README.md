# U8 renderer probes

The Foundation baseline runs with `xcrun swiftc spikes/u8-renderer/main.swift -o .build/ui-checks/renderer-probe && .build/ui-checks/renderer-probe`. The Gallery's “Сравнить форматирование” shows the same limitations visually, including an unfinished stream. Links are disabled in that prototype.

For the isolated SwiftMath probe, check out tag `1.7.3` (commit `fa8244ed032f4a1ade4cb0571bf87d2f1a9fd2d7`) at `.build/u8-swiftmath`, then run `xcrun swift run --package-path spikes/u8-renderer --scratch-path .build/u8-renderer-swiftpm --disable-sandbox MathProbe`. The package is only linked into this probe. The user approved testing it and subsequently approved use in the application.

On the local machine: Foundation parsed a 172 KB Russian sample in about 268 ms; its attributed runs contain list structure, but a single SwiftUI `Text` concatenated paragraphs, list items and table cells visually and in the accessibility tree. Unclosed inline markup remained visible. Raw script markup remained literal; the native prototype has no web view, remote images, or active links.

SwiftMath 1.7.3 (MIT; bundled fonts have separate GUST/OFL notices) produced images for inline math, a fraction, and Cyrillic text; malformed and unsupported commands returned errors. A 250-term expression produced an image over 10,000 pt wide. The probe output needs an accessible source label and source-copy action in the app, plus size limits, scrolling, and a literal fallback for errors and streaming. Source inspection found local bundle font reads and no WebView or network implementation; this is not a full security audit. Image-only math is not automatically a useful VoiceOver representation.
