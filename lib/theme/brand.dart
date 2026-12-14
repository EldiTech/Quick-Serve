import 'package:material_ui/material_ui.dart';

/// QuickServe brand constants, sampled from the logo (Quickserve.png):
/// navy script lettering on white, royal-blue sparkles and swooshes, soft
/// sky-blue shadows, with the burger's golden bun as the one warm accent.
abstract final class Brand {
  // Paper.
  /// The app's base background: white with the faintest blue cast.
  static const paper = Color(0xFFF4F8FF);

  /// Pure white for cards, sheets and input fields.
  static const paperLight = Color(0xFFFFFFFF);

  /// Deeper paper for wells, tracks and pressed states.
  static const paperDeep = Color(0xFFE3ECFB);

  /// Hairlines and outlines on paper.
  static const mist = Color(0xFFC6D6F2);

  // Ink.
  /// The lettering colour of "QuickServe"; primary brand colour.
  static const navy = Color(0xFF052965);

  /// Pressed / emphasised navy.
  static const navyDark = Color(0xFF031A45);

  /// Body text: navy taken almost to black.
  static const ink = Color(0xFF0B1A36);

  /// Secondary text.
  static const slate = Color(0xFF4A5B7C);

  // Accents.
  /// Sparkles, speed lines and underline swooshes. Dark enough for text.
  static const royal = Color(0xFF1D4FA3);

  /// The light-blue shadow and ring behind the lettering.
  static const sky = Color(0xFF8DB3EE);

  /// The chef's-hat tint; selected chips and indicators.
  static const skyLight = Color(0xFFD6E5FC);

  /// "Open" badges. The logo has no green, but a store being open is the one
  /// thing that must read at a glance; white text on it is 5.4:1.
  static const open = Color(0xFF1E7B45);

  /// The burger bun; the one warm accent, used sparingly.
  static const bun = Color(0xFFE99A4F);

  /// Bundled UI face (Nunito, SIL OFL 1.1). Rounded terminals sit well
  /// beside the script logo.
  static const fontFamily = 'Nunito';

  static const logoAsset = 'assets/images/quickserve_logo.png';
  static const markAsset = 'assets/images/quickserve_mark.png';

  /// Hero tag shared by the splash logo and the Home-screen logo, so the
  /// logo glides from one to the other.
  static const logoHeroTag = 'quickserve-logo';

  /// A Nunito style. Nunito is a variable font, so the weight is applied
  /// through the `wght` axis as well as [FontWeight].
  static TextStyle text(
    double size, {
    int weight = 700,
    Color color = ink,
    double? height,
    double? letterSpacing,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: height,
    letterSpacing: letterSpacing,
    color: color,
    fontWeight: FontWeight.values[((weight ~/ 100) - 1).clamp(0, 8)],
    fontVariations: [FontVariation('wght', weight.toDouble())],
  );
}
