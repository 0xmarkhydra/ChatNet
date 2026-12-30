import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart' show UserAvatar;
import '../../data/country_stamps.dart';
import '../../data/travel_passport_themes.dart';
import '../../models/passport_book.dart';
import '../widgets/passport_book_3d.dart';
import '../widgets/passport_desk.dart';
import '../widgets/travel_passport_theme_sheet.dart';

/// The owner's passport as a book on a desk. It shows [book], which the
/// passport summary already loaded, and sends no request.
class TravelPassportBookScreen extends StatelessWidget {
  const TravelPassportBookScreen({
    super.key,
    required this.api,
    required this.book,
    required this.travelHubBuilder,
  });

  final Api api;
  final PassportBook book;
  final WidgetBuilder travelHubBuilder;

  static const _perPage = 6;

  @override
  Widget build(BuildContext context) {
    final username = api.user['username']?.toString().trim() ?? '';
    final shown = api.user['displayName']?.toString().trim() ?? '';
    final name = shown.isEmpty ? username : shown;
    return Scaffold(
      key: const ValueKey('travel-passport-book'),
      backgroundColor: SovoHues.emerald900,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: SovoHues.white,
        elevation: 0,
        title: Text(
          tr(context, 'profile.travelPassport'),
          style: const TextStyle(
            color: SovoHues.white,
            fontSize: SocoTokens.section,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: tr(context, 'travel.passportTheme'),
            onPressed: () => showTravelPassportThemeSheet(context, api),
            icon: const AppIcon(LucideIcons.palette, color: SovoHues.white),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PassportMat(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: kToolbarHeight),
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  passportThemeNotifier,
                  passportMaterialNotifier,
                ]),
                builder: (context, _) {
                  final theme = findTravelPassportTheme(
                    passportThemeNotifier.value,
                  );
                  final material = passportMaterialNotifier.value;
                  return PassportBook3D(
                    color: theme.coverColor,
                    gloss: material.gloss,
                    tab: (
                      front: _NameTab(name: name),
                      back: _NameTab(name: name, back: true),
                    ),
                    pages: _pages(context, name, username),
                    cover: _Cover(theme: theme, material: material, name: name),
                    back: _BackCover(theme: theme, material: material),
                    lining: _Paper(
                      color: Color.lerp(
                        theme.coverColor,
                        SovoHues.nightInk,
                        .35,
                      )!,
                      child: const SizedBox.expand(),
                    ),
                    blank: const _Paper(
                      child: Center(
                        child: SizedBox(
                          width: 110,
                          child: PassportMark(color: SovoHues.line),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const PassportFoliage(),
        ],
      ),
    );
  }

  List<Widget> _pages(BuildContext context, String name, String username) {
    final note = !book.available
        ? tr(context, 'travel.geographyUnavailable')
        : book.partial
        ? tr(context, 'travel.summaryPartial')
        : null;
    final themes = {for (final theme in kTravelPassportThemes) theme.id: theme};
    List<Widget> stamps(
      String title,
      List<PassportVisit> visits,
      String Function(String code) label, [
      String? Function(String code)? stamp,
    ]) => [
      for (
        var start = 0;
        start == 0 || start < visits.length;
        start += _perPage
      )
        _StampPage(
          title: title,
          start: start,
          visits: visits.skip(start).take(_perPage).toList(),
          label: label,
          stamp: stamp,
          note: start == 0 ? note : null,
        ),
    ];

    return [
      _IdentityPage(name: name, username: username, book: book),
      ...stamps(
        tr(context, 'travel.vietnam'),
        book.provinces,
        (code) => themes[code]?.name ?? code,
        (code) => themes[code]?.stampPath,
      ),
      if (book.provincesVisited case final count?)
        _NumberPage(
          color: SovoHues.rose400,
          value: count,
          caption: tr(context, 'travel.provinces'),
        ),
      if (book.countriesCount case final count?)
        _NumberPage(
          color: SovoHues.amber400,
          value: count,
          caption: tr(context, 'travel.countries'),
        ),
      ...stamps(
        tr(context, 'travel.countries'),
        book.countries,
        (code) => code == 'VN' ? tr(context, 'travel.vietnam') : code,
        countryStampPath,
      ),
      _NextPage(
        onOpen: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: travelHubBuilder),
        ),
      ),
    ];
  }
}

BorderRadius _corners(BuildContext context, double radius) {
  final corner = Radius.circular(radius);
  return PassportSide.isLeft(context)
      ? BorderRadius.horizontal(left: corner)
      : BorderRadius.horizontal(right: corner);
}

/// Paper with a fold at the spine.
class _Paper extends StatelessWidget {
  const _Paper({required this.child, this.color = SovoHues.surfaceMuted});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final left = PassportSide.isLeft(context);
    return ClipRRect(
      borderRadius: _corners(context, SocoTokens.radiusMd),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: left ? Alignment.centerRight : Alignment.centerLeft,
            end: Alignment.center,
            stops: const [0, .22],
            colors: [
              SovoHues.nightInk.withValues(alpha: .22),
              SovoHues.nightInk.withValues(alpha: 0),
            ],
          ),
        ),
        child: Material(
          color: color,
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space5 + 3),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// What both covers share: the design, its colour, the material and the fold.
class _CoverBase extends StatelessWidget {
  const _CoverBase({
    required this.theme,
    required this.material,
    required this.child,
  });

  final TravelPassportTheme theme;
  final PassportMaterial material;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final left = PassportSide.isLeft(context);
    final asset = theme.assetPath;
    final color = theme.coverColor;
    return ClipRRect(
      borderRadius: _corners(context, SocoTokens.radiusMd),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: color),
          if (asset != null) ...[
            // The picture runs around the spine, so the back mirrors it.
            Transform.flip(
              flipX: left,
              child: Image.asset(
                asset,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    for (final alpha in [.88, .4, .88])
                      color.withValues(alpha: alpha),
                  ],
                ),
              ),
            ),
          ],
          CoverSurface(material: material),
          Positioned(
            left: left ? null : 16,
            right: left ? 16 : null,
            top: 0,
            bottom: 0,
            width: 1,
            child: const ColoredBox(color: SovoHues.nightScrimA66),
          ),
          child,
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.theme,
    required this.material,
    required this.name,
  });

  final TravelPassportTheme theme;
  final PassportMaterial material;
  final String name;

  @override
  Widget build(BuildContext context) => _CoverBase(
    theme: theme,
    material: material,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(32, 32, 16, 28),
      child: Column(
        children: [
          Text(
            tr(context, 'profile.passportBrand'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SovoHues.white,
              fontSize: SocoTokens.titleMd,
              height: 1.15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          const SizedBox(
            width: 156,
            child: PassportMark(color: SovoHues.white, foil: true),
          ),
          const Spacer(),
          Text(
            name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SovoHues.whiteAE6,
              fontSize: SocoTokens.caption,
              letterSpacing: 1,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _BackCover extends StatelessWidget {
  const _BackCover({required this.theme, required this.material});

  final TravelPassportTheme theme;
  final PassportMaterial material;

  @override
  Widget build(BuildContext context) => _CoverBase(
    theme: theme,
    material: material,
    child: Center(
      child: SizedBox(
        width: 60,
        child: PassportMark(
          color: theme.assetPath == null
              ? SovoHues.nightScrimA66
              : SovoHues.whiteA66,
        ),
      ),
    ),
  );
}

const _ink = TextStyle(
  color: SovoHues.navy,
  fontSize: SocoTokens.section,
  height: 1.25,
  fontWeight: FontWeight.w700,
);
const _small = TextStyle(
  color: SovoHues.inkMuted,
  fontSize: SocoTokens.caption,
  height: 1.3,
);

class _IdentityPage extends StatelessWidget {
  const _IdentityPage({
    required this.name,
    required this.username,
    required this.book,
  });

  final String name;
  final String username;
  final PassportBook book;

  @override
  Widget build(BuildContext context) {
    final code = username.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '<');
    final facts = [
      (
        'travel.provinces',
        book.provincesVisited == null
            ? '—'
            : '${book.provincesVisited} / ${book.provincesTotal ?? '—'}',
      ),
      ('travel.countries', '${book.countriesCount ?? '—'}'),
    ];
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        _Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 116,
                    height: 146,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: SovoHues.accentWash,
                      border: Border.all(color: SovoHues.threadLine),
                      boxShadow: const [
                        BoxShadow(
                          color: SovoHues.rose400,
                          offset: Offset(4, 4),
                        ),
                      ],
                    ),
                    child: UserAvatar(name: name, username: username, size: 84),
                  ),
                  const SizedBox(width: SocoTokens.space5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (label, value) in facts) ...[
                          Text(tr(context, label), style: _small),
                          Text(value, style: _ink),
                          const SizedBox(height: SocoTokens.space3),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SocoTokens.space6),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _ink.copyWith(
                  color: SovoHues.blue700,
                  fontSize: SocoTokens.titleLg,
                ),
              ),
              Text(
                '@$username',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _small,
              ),
              const Spacer(),
              // Decorative machine-readable lines, not information.
              ExcludeSemantics(
                child: Text(
                  '${'P<SOVO<<$code'.padRight(44, '<')}\n${code.padRight(44, '<')}',
                  maxLines: 2,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: _small.copyWith(letterSpacing: 1),
                ),
              ),
            ],
          ),
        ),
        _NameTab(name: name),
      ],
    );
  }
}

class _NumberPage extends StatelessWidget {
  const _NumberPage({
    required this.color,
    required this.value,
    required this.caption,
  });

  final Color color;
  final int value;
  final String caption;

  @override
  Widget build(BuildContext context) => _Paper(
    color: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 170,
          child: FittedBox(
            alignment: Alignment.centerLeft,
            child: Text('$value', style: _ink.copyWith(height: 1)),
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        Text(caption, style: _ink.copyWith(fontSize: SocoTokens.titleSm)),
      ],
    ),
  );
}

class _StampPage extends StatelessWidget {
  const _StampPage({
    required this.title,
    required this.start,
    required this.visits,
    required this.label,
    this.stamp,
    this.note,
  });

  final String title;
  final int start;
  final List<PassportVisit> visits;
  final String Function(String code) label;
  final String? Function(String code)? stamp;
  final String? note;

  @override
  Widget build(BuildContext context) => _Paper(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: _ink),
        if (note != null || visits.isEmpty)
          Text(
            note ?? tr(context, 'travel.passportEmpty'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _small,
          ),
        const SizedBox(height: SocoTokens.space3),
        for (var row = 0; row < 3; row++)
          Expanded(
            child: Row(
              children: [
                for (var i = row * 2; i < row * 2 + 2; i++)
                  Expanded(
                    child: i < visits.length
                        ? _Stamp(
                            index: start + i,
                            label: label(visits[i].code),
                            stamp: stamp?.call(visits[i].code),
                            date: visits[i].firstVisitedAt,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Stamp extends StatelessWidget {
  const _Stamp({
    required this.index,
    required this.label,
    required this.date,
    this.stamp,
  });

  final int index;
  final String label;

  /// Drawing of a province or country stamp. It already contains the name.
  final String? stamp;
  final DateTime? date;

  static const _inks = [
    SovoHues.blue700,
    SovoHues.rose600,
    SovoHues.emerald700,
    SovoHues.violet700,
  ];
  static const _tilts = [-.1, .06, -.05, .1];

  @override
  Widget build(BuildContext context) {
    final color = _inks[index % 4];
    final round = index % 3 == 1;
    final day = date?.toLocal();
    final dayText = day == null
        ? null
        : FittedBox(
            child: Text(
              tr(context, 'travel.passportDate')
                  .replaceAll('{year}', '${day.year}')
                  .replaceAll('{month}', '${day.month}')
                  .replaceAll('{day}', '${day.day}'),
              style: _small.copyWith(color: color),
            ),
          );
    if (stamp case final stamp?) {
      return Transform.rotate(
        angle: _tilts[index % 4],
        child: Column(
          children: [
            Expanded(
              child: SvgPicture.asset(
                stamp,
                semanticsLabel: label,
                colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
              ),
            ),
            ?dayText,
          ],
        ),
      );
    }
    return Center(
      child: Transform.rotate(
        angle: _tilts[index % 4],
        child: Container(
          width: round ? 98 : 112,
          height: round ? 98 : 88,
          padding: const EdgeInsets.all(SocoTokens.space2),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2),
            shape: round ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: round
                ? null
                : BorderRadius.circular(SocoTokens.radiusSm),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: _ink.copyWith(
                    color: color,
                    height: 1.15,
                    fontSize: label.length < 4
                        ? SocoTokens.display
                        : SocoTokens.body,
                  ),
                ),
              ),
              ?dayText,
            ],
          ),
        ),
      ),
    );
  }
}

/// The name sticker where it sticks out of its page.
class _NameTab extends StatelessWidget {
  const _NameTab({required this.name, this.back = false});

  final String name;
  final bool back;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: back ? -14 : null,
          right: back ? null : -14,
          bottom: 72,
          child: _NameSticker(name: name, back: back),
        ),
      ],
    ),
  );
}

class _NameSticker extends StatelessWidget {
  const _NameSticker({required this.name, required this.back});

  final String name;
  final bool back;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: back ? .12 : -.12,
    child: Container(
      width: 132,
      padding: const EdgeInsets.only(bottom: SocoTokens.space2),
      decoration: BoxDecoration(
        color: back ? SovoHues.surfaceMuted : SovoHues.rose600,
        border: Border.all(color: SovoHues.white, width: 2),
        borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
        boxShadow: const [
          BoxShadow(
            color: SovoHues.shadowMenuA33,
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Visibility.maintain(
        visible: !back,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(SocoTokens.space1),
              child: Text(
                tr(context, 'travel.passportHello'),
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: _small.copyWith(
                  color: SovoHues.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ColoredBox(
              color: SovoHues.white,
              child: Padding(
                padding: const EdgeInsets.all(SocoTokens.space2),
                child: Text(
                  name,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: _ink.copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NextPage extends StatelessWidget {
  const _NextPage({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => _Paper(
    color: SovoHues.blue600,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'travel.passportWhereNext'),
          style: _ink.copyWith(
            color: SovoHues.white,
            fontSize: SocoTokens.titleXxl,
          ),
        ),
        const Spacer(),
        FilledButton(
          key: const ValueKey('passport-book-travel-hub'),
          style: FilledButton.styleFrom(
            backgroundColor: SovoHues.white,
            foregroundColor: SovoHues.blue700,
            minimumSize: const Size(0, 48),
          ),
          onPressed: onOpen,
          child: Text(tr(context, 'travelHub.title')),
        ),
      ],
    ),
  );
}
