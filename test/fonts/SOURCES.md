# Test fonts

All fonts are licensed under the SIL Open Font License 1.1; the licence text
sits next to each family. They are used by the test suite only and are
excluded from the published package (`.pubignore`).

| File | Source | Licence |
|---|---|---|
| NotoNaskhArabic-VF.ttf | google/fonts `ofl/notonaskharabic` (variable, default instance = Regular) | Noto-OFL.txt |
| NotoSansArabic-VF.ttf | google/fonts `ofl/notosansarabic` (variable) | Noto-OFL.txt |
| NotoKufiArabic-VF.ttf | google/fonts `ofl/notokufiarabic` (variable) | Noto-OFL.txt |
| Amiri-Regular.ttf | google/fonts `ofl/amiri` | Amiri-OFL.txt |
| Cairo-VF.ttf | google/fonts `ofl/cairo` (variable) | Cairo-OFL.txt |
| Tajawal-Regular.ttf | google/fonts `ofl/tajawal` | Tajawal-OFL.txt |
| IBMPlexSansArabic-Regular.ttf | google/fonts `ofl/ibmplexsansarabic` | IBMPlexSansArabic-OFL.txt |

Variable fonts are shaped at their default instance, both by `hb-shape` when
run without `--variations` and by this package, which ignores variation data.
Regenerate with `sh tool/fetch_fonts.sh`.
