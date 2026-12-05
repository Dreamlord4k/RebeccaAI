# Bundled UI fonts

These files are app-local resources; they are not installed system-wide and the
app does not download fonts. All three families are licensed under the SIL Open
Font License 1.1. License texts are kept next to the binaries.

| File | Family | Source | SHA-256 |
|---|---|---|---|
| `RussoOne-Regular.ttf` | Russo One | https://github.com/google/fonts/tree/main/ofl/russoone | `bc0abcc660bd8b7ad3000ecb2898a27c58a29a50f7ec81652fa12e75148d09df` |
| `Rubik[wght].ttf` | Rubik (variable, body at 400) | https://github.com/google/fonts/tree/main/ofl/rubik | `1b3a7437ba2af80e465e773ed60c5036d1ba6ace492d89046dbcf18fb31e4e88` |
| `RubikMonoOne-Regular.ttf` | Rubik Mono One | https://github.com/google/fonts/tree/main/ofl/rubikmonoone | `b22624b6a36e543e942106edfccd198c50b57b65b924bfe02a6f0a5699429e6b` |

Glitch Goblin is only a visual reference. Its author does not claim Russian
coverage, so it is not bundled or used as a fallback.

Verification: `scripts/check-ui.sh` runs `tests/FontCoverage` with CoreText and
checks the bundled files without system fallback. The U7.2 typography snapshots
are written to `.build/u7.2/typography-a.png` and `.build/u7.2/typography-b.png`.

## U10 handoff fonts (not selected by the legacy renderer yet)

Golos Text (`GolosText[wght].ttf`) and JetBrains Mono (`JetBrainsMono[wght].ttf`)
are bundled alongside their `OFL-GolosText.txt` / `OFL-JetBrainsMono.txt` licenses.
Pinned upstream revision, source URLs and SHA-256 hashes: [design/fonts.json](../../design/fonts.json).
The regular window title uses JetBrains Mono 10.5, so no synthetic Golos italic
is required. Registration and permanent FontCoverage integration belong to
U10.02/U10.07; this asset addition does not change the legacy typography.
