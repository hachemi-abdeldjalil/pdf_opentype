import 'dart:math' as math;

import '../opentype/buffer.dart';
import '../opentype/font.dart';
import '../opentype/gpos.dart';
import 'mirror.dart';
import 'fallback.dart';
import 'joining.dart';
import 'normalize.dart';
import 'plan.dart';
import 'script.dart';
import 'shaped_glyph.dart';
import 'unicode_data.dart';

bool _isDefaultIgnorable(int cp) =>
    cp == 0x00AD ||
    cp == 0x034F ||
    cp == 0x061C ||
    (cp >= 0x200B && cp <= 0x200F) ||
    (cp >= 0x202A && cp <= 0x202E) ||
    (cp >= 0x2060 && cp <= 0x206F) ||
    (cp >= 0xFE00 && cp <= 0xFE0F) ||
    cp == 0xFEFF;

/// Shapes [codePoints] with [font]. [script] defaults to the first
/// non-common script in the text; [language] is a BCP 47 code (see
/// [languageTags]) or `dflt`. Arabic is returned in visual order.
ShapeResult shapeCodePoints(OpenTypeFont font, List<int> codePoints,
    {Script? script, String language = 'dflt'}) {
  if (codePoints.isEmpty) return const ShapeResult([], false);
  script ??= codePoints
      .map(scriptOf)
      .firstWhere((s) => s != Script.common, orElse: () => Script.other);
  final rtl = script == Script.arabic;
  final cps = normalizeArabic(
      rtl ? codePoints.map(mirrorOf).toList() : codePoints, font.cmap);
  final forms =
      rtl ? arabicForms(cps) : List.filled(cps.length, ArabicForm.none);

  final buf = GlyphBuffer(font, [
    for (var i = 0; i < cps.length; i++)
      GlyphInfo(font.cmap.glyphFor(cps[i]), i, mask: 1 << forms[i].index)
        ..ignorable = _isDefaultIgnorable(cps[i]),
  ])
    // HarfBuzz's HB_BUFFER_MAX_LEN: a damaged font cannot grow the buffer
    // without bound.
    ..maxLen = math.max(cps.length * 64, 16384);
  if (font.gdef == null) {
    // No GDEF: classify marks from Unicode like HarfBuzz does.
    for (final g in buf.glyphs) {
      g.glyphClass = joiningTypeTable[cps[g.cluster]] == 5 ? 3 : 1;
    }
  }

  final scriptTag = rtl ? 'arab' : 'latn';
  final languageTag = languageTags[language] ?? 'dflt';
  final gsub = font.gsub;
  if (rtl && !(gsub?.hasScript('arab') ?? false)) {
    applyArabicFallback(font, buf, forms, cps);
  } else if (gsub != null) {
    final plan = ShapingPlan.forScript(script,
        hasRclt: gsub
            .lookupIndices(
                script: scriptTag, language: languageTag, feature: 'rclt')
            .isNotEmpty);
    for (final stage in plan.gsubStages) {
      final masks = <int, int>{};
      for (final feature in stage) {
        for (final i in gsub.lookupIndices(
            script: scriptTag, language: languageTag, feature: feature)) {
          masks[i] = (masks[i] ?? 0) | ShapingPlan.maskFor(feature);
        }
      }
      for (final i in masks.keys.toList()..sort()) {
        try {
          gsub.applyLookup(i, buf, mask: masks[i]!);
        } on RangeError {
          // Damaged lookup: skip it, as HarfBuzz's sanitizer would.
        }
        if (buf.glyphs.length > buf.maxLen) break;
      }
    }
  }

  // Advances come from the substituted glyphs, as in hb_ot_position_default.
  for (final g in buf.glyphs) {
    g.xAdvance = font.hmtx.advance(g.gid);
  }
  final gpos = font.gpos;
  if (gpos != null) {
    buf.skipIgnorables = true;
    final lookups = <int>{};
    for (final feature in ShapingPlan.forScript(script).gposFeatures) {
      lookups.addAll(gpos.lookupIndices(
          script: scriptTag, language: languageTag, feature: feature));
    }
    for (final i in lookups.toList()..sort()) {
      try {
        gpos.applyLookup(i, buf);
      } on RangeError {
        // Damaged lookup: skip it.
      }
    }
    buf.skipIgnorables = false;
  }
  for (final g in buf.glyphs) {
    if (g.glyphClass == 3 || g.ignorable) {
      g.xAdvance = 0;
      g.yAdvance = 0;
    }
  }
  Gpos.finishOffsets(buf, rtl: rtl);

  final space = font.cmap.glyphFor(0x20);
  final glyphs = buf.glyphs.where((g) => !g.ignorable || space != 0).toList();
  for (final g in glyphs) {
    if (g.ignorable) {
      g
        ..gid = space
        ..xOffset = 0
        ..yOffset = 0;
    }
  }

  final clusters = glyphs.map((g) => g.cluster).toSet().toList()..sort();
  final nextStart = <int, int>{
    for (var k = 0; k < clusters.length; k++)
      clusters[k]: k + 1 < clusters.length ? clusters[k + 1] : cps.length,
  };
  final seen = <int>{};
  final out = <ShapedGlyph>[
    for (final g in glyphs)
      ShapedGlyph(
        gid: g.gid,
        cluster: g.cluster,
        xAdvance: g.xAdvance,
        yAdvance: g.yAdvance,
        xOffset: g.xOffset,
        yOffset: g.yOffset,
        sourceChars: seen.add(g.cluster)
            ? cps.sublist(g.cluster, nextStart[g.cluster])
            : const [],
        form: ArabicForm.values[g.mask == 0 ? 0 : g.mask.bitLength - 1],
      ),
  ];
  return ShapeResult(rtl ? out.reversed.toList() : out, rtl);
}
