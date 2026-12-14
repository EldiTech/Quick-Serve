import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/brand_shapes.dart';
import 'account.dart';

/// A QuickServe account drawn as an order ticket: a flat navy card with a
/// tear-off stub, the person's name set large, and three things borrowed
/// from the logo: a sparkle, the brush swoosh under "Serve", and the
/// sky-blue echo that sits under the lettering.
///
/// The Profile shows it as a header. Create account shows it filling in as
/// the name and email are typed, then flies it into the Profile ([heroTag]).
class MemberTicket extends StatelessWidget {
  const MemberTicket({
    super.key,
    required this.name,
    required this.email,
    this.memberNumber,
    this.memberSince,
  });

  MemberTicket.of(AppUser user, {Key? key})
    : this(
        key: key,
        name: user.name,
        email: user.email,
        memberNumber: user.memberNumber,
        memberSince: user.memberSince,
      );

  static const heroTag = 'member-ticket';

  /// Flies the destination ticket as one rigid card, scaled to the width of
  /// the moving box and clipped to its height, instead of re-flowing its text
  /// on every frame of the flight (or stretching it when the two tickets
  /// differ in height, as the sign-up form ticket and the Profile ticket do).
  static Widget flightShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    final hero = toContext.widget as Hero;
    final box = toContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return hero.child;
    return FittedBox(
      fit: BoxFit.fitWidth,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: SizedBox.fromSize(size: box.size, child: hero.child),
    );
  }

  /// Blank shows a faded placeholder, for a ticket still being filled in.
  final String name;
  final String email;

  /// Null until the account exists.
  final String? memberNumber;

  /// Null means today.
  final DateTime? memberSince;

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String monthYear(DateTime date) =>
      '${_months[date.month - 1]} ${date.year}';

  @override
  Widget build(BuildContext context) {
    final since = monthYear(memberSince ?? DateTime.now());
    final body = _TicketBody(
      name: name,
      email: email,
      memberNumber: memberNumber,
      since: since,
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        'QuickServe member ticket',
        if (name.isNotEmpty) name,
        if (email.isNotEmpty) email,
        'member since $since',
        if (memberNumber != null) 'member number $memberNumber',
      ].join(', '),
      child: Padding(
        padding: const EdgeInsets.only(bottom: _echo),
        child: _Echo(
          offset: const Offset(0, _echo),
          color: Brand.sky.withValues(alpha: 0.6),
          child: body,
        ),
      ),
    );
  }

  static const _echo = 8.0;
}

class _TicketBody extends StatelessWidget {
  const _TicketBody({
    required this.name,
    required this.email,
    required this.memberNumber,
    required this.since,
  });

  final String name;
  final String email;
  final String? memberNumber;
  final String since;

  @override
  Widget build(BuildContext context) {
    final blankName = name.trim().isEmpty;
    final blankEmail = email.trim().isEmpty;
    // Transparent Material: plain text styles even while flying as a hero.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            painter: const _TopPainter(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Seal(),
                  const SizedBox(height: 18),
                  Text(
                    blankName ? 'Your name' : name.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Brand.text(
                      30,
                      weight: 900,
                      height: 1.08,
                      letterSpacing: -0.6,
                      color: Brand.paperLight.withValues(
                        alpha: blankName ? 0.45 : 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    blankEmail ? 'you@example.com' : email.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Brand.text(
                      15.5,
                      weight: 600,
                      color: Brand.skyLight.withValues(
                        alpha: blankEmail ? 0.5 : 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(
            height: 28,
            child: CustomPaint(painter: _PerforationPainter()),
          ),
          _Stub(since: since, memberNumber: memberNumber),
        ],
      ),
    );
  }
}

/// The tear-off stub at the bottom of a ticket: member since, member number.
class _Stub extends StatelessWidget {
  const _Stub({required this.since, required this.memberNumber});

  final String since;
  final String? memberNumber;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Brand.navy,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _StubField(label: 'Member since', value: since),
            ),
            const SizedBox(width: 12),
            _StubField(
              label: 'Member no.',
              value: memberNumber ?? 'QS-······',
              faded: memberNumber == null,
              end: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// A new member's ticket with the sign-up form inside it: the stamp and a
/// title across the top, [child] (the fields and the button) on the navy
/// body, then the tear line and the "Member since" stub. When the account
/// exists it flies into the Profile's [MemberTicket].
class FormTicket extends StatelessWidget {
  const FormTicket({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The fields sit on navy, so they are drawn as see-through outlines with
    // light text; a white field would hide its own floating label.
    OutlineInputBorder outline(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: c, width: w),
    );
    final edge = Brand.sky.withValues(alpha: 0.55);
    final onNavy = theme.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: Brand.paperLight.withValues(alpha: 0.08),
      border: outline(edge, 1.5),
      enabledBorder: outline(edge, 1.5),
      focusedBorder: outline(Brand.paperLight, 2),
      errorBorder: outline(const Color(0xFFFFB4AB), 1.5),
      focusedErrorBorder: outline(const Color(0xFFFFB4AB), 2),
      labelStyle: Brand.text(16, weight: 700, color: Brand.skyLight),
      floatingLabelStyle: Brand.text(16, weight: 800, color: Brand.paperLight),
      helperStyle: Brand.text(13.5, weight: 600, color: Brand.skyLight),
      errorStyle: Brand.text(13.5, weight: 700, color: const Color(0xFFFFB4AB)),
      prefixIconColor: Brand.skyLight,
      suffixIconColor: Brand.skyLight,
    );
    final dark = theme.copyWith(
      inputDecorationTheme: onNavy,
      textTheme: theme.textTheme.apply(bodyColor: Brand.paperLight),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Brand.paperLight,
        selectionColor: Color(0x663E78CC),
        selectionHandleColor: Brand.paperLight,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: MemberTicket._echo),
      child: _Echo(
        offset: const Offset(0, MemberTicket._echo),
        color: Brand.sky.withValues(alpha: 0.6),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                painter: const _TopPainter(sparkles: false),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const _Seal(),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: Brand.text(
                                    24,
                                    weight: 900,
                                    height: 1.1,
                                    letterSpacing: -0.3,
                                    color: Brand.paperLight,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  style: Brand.text(
                                    14.5,
                                    weight: 600,
                                    height: 1.25,
                                    color: Brand.skyLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Theme(data: dark, child: child),
                    ],
                  ),
                ),
              ),
              const SizedBox(
                height: 28,
                child: CustomPaint(painter: _PerforationPainter()),
              ),
              _Stub(
                since: MemberTicket.monthYear(DateTime.now()),
                memberNumber: null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Q" mark in a white disc, like a stamp on the ticket.
class _Seal extends StatelessWidget {
  const _Seal();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      padding: const EdgeInsets.all(6),
      decoration: const BoxDecoration(
        color: Brand.paperLight,
        shape: BoxShape.circle,
      ),
      child: Image.asset(Brand.markAsset, fit: BoxFit.contain),
    );
  }
}

class _StubField extends StatelessWidget {
  const _StubField({
    required this.label,
    required this.value,
    this.faded = false,
    this.end = false,
  });

  final String label;
  final String value;
  final bool faded;
  final bool end;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Brand.text(13, weight: 700, color: Brand.sky)),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Brand.text(
            17,
            weight: 800,
            color: Brand.paperLight.withValues(alpha: faded ? 0.45 : 1),
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    );
  }
}

/// The ticket's main part: navy, rounded at the top, with the logo's
/// swoosh sweeping up behind the name and two sparkles.
class _TopPainter extends CustomPainter {
  const _TopPainter({this.sparkles = true});

  /// Off when text runs across the top corner (the sign-up ticket).
  final bool sparkles;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndCorners(
      Offset.zero & size,
      topLeft: const Radius.circular(24),
      topRight: const Radius.circular(24),
    );
    canvas.drawRRect(shape, Paint()..color = Brand.navy);
    canvas.save();
    canvas.clipRRect(shape);
    final w = size.width, h = size.height;
    canvas.drawPath(
      brushStroke(
        Offset(w * 0.42, h * 1.04),
        Offset(w * 0.80, h * 0.78),
        Offset(w * 1.06, h * 0.26),
        15,
      ),
      Paint()..color = Brand.royal.withValues(alpha: 0.6),
    );
    if (sparkles) {
      paintSparkle(canvas, Offset(w - 36, 36), 12, Brand.sky);
      paintSparkle(
        canvas,
        Offset(w - 66, 62),
        5.5,
        Brand.skyLight.withValues(alpha: 0.75),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TopPainter old) => old.sparkles != sparkles;
}

/// The tear line: a navy band with a half-circle bitten out of each side
/// and a row of punched holes between them.
class _PerforationPainter extends CustomPainter {
  const _PerforationPainter();

  static const _notch = 12.0;
  static const _gap = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, mid = h / 2;
    final band = Path()..addRect(Offset.zero & size);
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, mid), radius: _notch))
      ..addOval(Rect.fromCircle(center: Offset(w, mid), radius: _notch));
    canvas.drawPath(
      Path.combine(PathOperation.difference, band, bites),
      Paint()..color = Brand.navy,
    );

    final start = _notch + 14, end = w - _notch - 14;
    if (end <= start) return;
    final count = ((end - start) / _gap).floor();
    final inset = start + ((end - start) - count * _gap) / 2;
    final hole = Paint()..color = Brand.royal;
    for (var i = 0; i <= count; i++) {
      canvas.drawCircle(Offset(inset + i * _gap, mid), 2.4, hole);
    }
  }

  @override
  bool shouldRepaint(_PerforationPainter old) => false;
}

/// Paints its child twice: first as a flat [color] silhouette shifted by
/// [offset] (the logo's sky-blue echo), then normally on top. One child in
/// the tree, so its text is read out once.
class _Echo extends SingleChildRenderObjectWidget {
  const _Echo({
    required this.offset,
    required this.color,
    required super.child,
  });

  final Offset offset;
  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEcho(offset, color);

  @override
  void updateRenderObject(BuildContext context, _RenderEcho renderObject) {
    renderObject
      ..echoOffset = offset
      ..color = color;
  }
}

class _RenderEcho extends RenderProxyBox {
  _RenderEcho(this._echoOffset, this._color);

  Offset _echoOffset;
  set echoOffset(Offset value) {
    if (value == _echoOffset) return;
    _echoOffset = value;
    markNeedsPaint();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    layer = context.pushColorFilter(
      offset,
      ColorFilter.mode(_color, BlendMode.srcIn),
      (context, offset) => context.paintChild(child, offset + _echoOffset),
      oldLayer: layer as ColorFilterLayer?,
    );
    context.paintChild(child, offset);
  }
}
