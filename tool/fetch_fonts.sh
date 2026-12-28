#!/bin/sh
# Downloads the OFL-licensed fonts used by the test suite into test/fonts/.
set -e
cd "$(dirname "$0")/../test/fonts"
GF=https://raw.githubusercontent.com/google/fonts/main/ofl
get() { [ -f "$2" ] || curl -sfL "$1" -o "$2"; echo "$2"; }
get "$GF/notonaskharabic/NotoNaskhArabic%5Bwght%5D.ttf" NotoNaskhArabic-VF.ttf
get "$GF/notosansarabic/NotoSansArabic%5Bwdth,wght%5D.ttf" NotoSansArabic-VF.ttf
get "$GF/notokufiarabic/NotoKufiArabic%5Bwght%5D.ttf" NotoKufiArabic-VF.ttf
get "$GF/amiri/Amiri-Regular.ttf" Amiri-Regular.ttf
get "$GF/amiri/OFL.txt" Amiri-OFL.txt
get "$GF/cairo/Cairo%5Bslnt,wght%5D.ttf" Cairo-VF.ttf
get "$GF/tajawal/Tajawal-Regular.ttf" Tajawal-Regular.ttf
get "$GF/tajawal/OFL.txt" Tajawal-OFL.txt
get "$GF/ibmplexsansarabic/IBMPlexSansArabic-Regular.ttf" IBMPlexSansArabic-Regular.ttf
get "$GF/ibmplexsansarabic/OFL.txt" IBMPlexSansArabic-OFL.txt
