import '../opentype/buffer.dart';
import 'joining.dart';
import 'script.dart';

/// BCP 47 language codes to OpenType language system tags.
const Map<String, String> languageTags = {
  'ar': 'ARA ',
  'fa': 'FAR ',
  'ur': 'URD ',
  'ku': 'KUR ',
  'ps': 'PAS ',
  'sd': 'SND ',
  'ug': 'UYG ',
};

/// Which features run, in which order, for a script (HarfBuzz's plan).
class ShapingPlan {
  const ShapingPlan._(this.script, this.gsubStages);

  /// The script this plan shapes.
  final Script script;

  /// GSUB feature groups; each group's lookups run in ascending index
  /// order before the next group starts.
  final List<List<String>> gsubStages;

  /// GPOS features, all applied in one pass sorted by lookup index.
  List<String> get gposFeatures =>
      const ['abvm', 'blwm', 'curs', 'dist', 'kern', 'mark', 'mkmk'];

  /// Positional features and the form whose glyphs they apply to.
  static const positional = {
    'isol': ArabicForm.isol,
    'fina': ArabicForm.fina,
    'fin2': ArabicForm.fin2,
    'fin3': ArabicForm.fin3,
    'medi': ArabicForm.medi,
    'med2': ArabicForm.med2,
    'init': ArabicForm.init,
  };

  /// Glyph mask a [feature]'s lookups apply to.
  static int maskFor(String feature) {
    final form = positional[feature];
    return form == null ? maskAll : 1 << form.index;
  }

  /// The plan for [script]; [hasRclt] says whether the font has an `rclt`
  /// feature, which changes how HarfBuzz groups the last Arabic stages.
  static ShapingPlan forScript(Script script, {bool hasRclt = false}) {
    if (script != Script.arabic) {
      return const ShapingPlan._(Script.other, [
        ['ccmp', 'locl', 'rlig', 'calt', 'clig', 'liga', 'rclt'],
      ]);
    }
    return ShapingPlan._(Script.arabic, [
      ['stch'],
      ['ccmp', 'locl'],
      ['isol'],
      ['fina'],
      ['fin2'],
      ['fin3'],
      ['medi'],
      ['med2'],
      ['init'],
      ['rlig'],
      if (hasRclt)
        ['calt', 'rclt', 'liga', 'clig', 'mset']
      else ...[
        ['calt'],
        ['liga', 'clig', 'mset'],
      ],
    ]);
  }
}
