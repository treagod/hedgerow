# Self-hosted Fonts (ADR-0015)

All fonts are licensed under the **SIL Open Font License 1.1** (`OFL.txt` sits beside each font's files) and subsetted to `latin` + `latin-ext` variable WOFF2 files with all OpenType layout features preserved (including `tnum` for tabular counts).

## Sources & Versions

| Font | Version | Source | License |
| --- | --- | --- | --- |
| Inter | `4.1` (`Version 4.001;git-9221beed3`) | `https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip` | SIL OFL 1.1 (`inter/OFL.txt`) |
| Fraunces | `1.000` (`Version 1.000;[b76b70a41]`) | `https://raw.githubusercontent.com/google/fonts/main/ofl/fraunces/` (`Fraunces[SOFT,WONK,opsz,wght].ttf`, `Fraunces-Italic[SOFT,WONK,opsz,wght].ttf`) | SIL OFL 1.1 (`fraunces/OFL.txt`) |
| Source Serif 4 | `4.005R` (`Version 4.005;hotconv 1.1.0;makeotfexe 2.6.0`) | `https://github.com/adobe-fonts/source-serif/releases/download/4.005R/source-serif-4.005_Desktop.zip` | SIL OFL 1.1 (`source-serif-4/OFL.txt`) |

## Subsetting Command

Generated with `fonttools 4.68.0` and `brotli 1.2.1` via `uvx`:

```bash
UNICODES="U+0000-00FF,U+0100-024F,U+0259,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+1E00-1EFF,U+2000-206F,U+20A0-20CF,U+2113,U+2122,U+2190-21FF,U+2212,U+2215,U+FEFF,U+FFFD"

uvx --from fonttools --with brotli pyftsubset InterVariable.ttf \
  --output-file=src/assets/fonts/inter/InterVariable.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"

uvx --from fonttools --with brotli pyftsubset InterVariable-Italic.ttf \
  --output-file=src/assets/fonts/inter/InterVariable-Italic.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"

uvx --from fonttools --with brotli pyftsubset Fraunces-Variable.ttf \
  --output-file=src/assets/fonts/fraunces/Fraunces-Variable.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"

uvx --from fonttools --with brotli pyftsubset Fraunces-Italic-Variable.ttf \
  --output-file=src/assets/fonts/fraunces/Fraunces-Italic-Variable.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"

uvx --from fonttools --with brotli pyftsubset SourceSerif4Variable-Roman.ttf \
  --output-file=src/assets/fonts/source-serif-4/SourceSerif4Variable.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"

uvx --from fonttools --with brotli pyftsubset SourceSerif4Variable-Italic.ttf \
  --output-file=src/assets/fonts/source-serif-4/SourceSerif4Variable-Italic.woff2 \
  --flavor=woff2 --layout-features='*' --unicodes="$UNICODES"
```
