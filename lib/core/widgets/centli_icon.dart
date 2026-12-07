import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../icons/centli_icon_catalog.dart';
import '../icons/centli_icon_defaults.dart';
import 'category_visuals.dart';

/// Soft circle/rounded chip showing a local icon asset, hanzi fallback, or auto.
///
/// Storage conventions for [iconKey]:
/// - catalog or legacy alias (e.g. `wechat`, `cat_dining_tableware`)
/// - `hanzi:餐` / `hanzi:餐饮` → 1–2 Chinese characters
/// - null / empty → heuristics from [name] / [kind]
class CentliIconChip extends StatelessWidget {
  const CentliIconChip({
    super.key,
    required this.name,
    this.kind,
    this.iconKey,
    this.size = 44,
    this.roundedSquare = false,
  });

  final String name;
  final String? kind;
  final String? iconKey;
  final double size;
  final bool roundedSquare;

  @override
  Widget build(BuildContext context) {
    final visual = resolveCentliVisual(
      name: name,
      kind: kind,
      iconKey: iconKey,
      brightness: Theme.of(context).brightness,
    );
    final radius = roundedSquare ? BorderRadius.circular(size * 0.28) : null;

    Widget child;
    if (visual.hanzi != null) {
      child = Text(
        visual.hanzi!,
        textAlign: TextAlign.center,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: visual.fg,
          fontWeight: FontWeight.w700,
          fontSize: size * (visual.hanzi!.runes.length >= 2 ? 0.32 : 0.42),
          height: 1.05,
        ),
      );
    } else if (visual.asset != null) {
      final asset = visual.asset!;
      final isRaster =
          asset.endsWith('.png') ||
          asset.endsWith('.jpg') ||
          asset.endsWith('.webp');
      child = isRaster
          ? ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.2),
              child: Image.asset(
                asset,
                width: size * 0.86,
                height: size * 0.86,
                fit: BoxFit.contain,
              ),
            )
          : SvgPicture.asset(
              asset,
              width: visual.keepColors ? size * 0.72 : size * 0.52,
              height: visual.keepColors ? size * 0.72 : size * 0.52,
              colorFilter: visual.keepColors
                  ? null
                  : ColorFilter.mode(visual.fg, BlendMode.srcIn),
              colorMapper: visual.colorMapper,
              fit: BoxFit.contain,
            );
    } else {
      child = Icon(visual.icon, size: size * 0.48, color: visual.fg);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: visual.bg,
        shape: roundedSquare ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: radius,
        border: Border.all(
          color: visual.borderColor ?? const Color(0xFFE8E8E8),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// Resolved paint data for a category / account chip.
class CentliVisual {
  const CentliVisual({
    required this.bg,
    required this.fg,
    this.icon = Icons.category_rounded,
    this.hanzi,
    this.asset,
    this.keepColors = false,
    this.colorMapper,
    this.borderColor,
  });

  final Color bg;
  final Color fg;
  final IconData icon;
  final String? hanzi;
  final String? asset;

  /// Category art and brand marks use several colors instead of a flat tint.
  final bool keepColors;
  final ColorMapper? colorMapper;
  final Color? borderColor;
}

/// Resolve SVG / hanzi / colors for any entity with [iconKey].
///
/// Priority:
/// 1. Free-text `hanzi:…`
/// 2. Catalog SVG asset
/// 3. Approved default artwork for automatic categories
/// 4. Name / kind heuristics for other entities
CentliVisual resolveCentliVisual({
  required String name,
  String? kind,
  String? iconKey,
  Brightness brightness = Brightness.light,
}) {
  final key = (iconKey ?? '').trim();

  // 1) Explicit free-text hanzi icon.
  final hanzi = parseCentliHanzi(key);
  if (hanzi != null) {
    final colors = colorsForName(hanzi.isNotEmpty ? hanzi : name);
    return CentliVisual(bg: colors.$1, fg: colors.$2, hanzi: hanzi);
  }

  final resolved = resolveCentliIconKey(
    key,
    categoryName: name,
    categoryKind: kind,
  );
  final entry =
      centliIconByKey[resolved] ??
      centliIconByKey[_automaticCategoryArtwork(name, kind)];
  if (entry != null) {
    final tone = entry.tone;
    if (tone != null) {
      final dark = brightness == Brightness.dark;
      final background = dark ? tone.darkTile : tone.lightTile;
      final ink = dark ? tone.darkInk : tone.lightInk;
      return CentliVisual(
        asset: entry.asset,
        bg: background,
        fg: ink,
        keepColors: true,
        colorMapper: dark ? _DarkCategoryColors(tone) : null,
        borderColor: Color.alphaBlend(ink.withValues(alpha: 0.1), background),
      );
    }

    // Keep official brand marks and the neutral plate they were shown on.
    final colors = colorsForName(name.isNotEmpty ? name : resolved);
    return CentliVisual(
      asset: entry.asset,
      bg: const Color(0xFFF4F6F8),
      fg: entry.fg ?? colors.$2,
      keepColors: true,
    );
  }

  final legacy = categoryVisual(name: name, kind: kind);
  return CentliVisual(icon: legacy.icon, bg: legacy.bg, fg: legacy.fg);
}

String? _automaticCategoryArtwork(String name, String? kind) {
  final direction = kind?.trim();
  if (direction == 'transfer') {
    return defaultIconKeyForCategoryName('转账', kind: direction);
  }
  if (direction != 'in' && direction != 'out') return null;
  final exact = defaultIconKeyForCategoryName(name, kind: direction);
  if (exact != null) return exact;

  // Keep the familiar name heuristics, but show an approved drawing even for
  // imported or custom categories that are set to automatic.
  final guessed = switch (categoryVisual(name: name, kind: direction).icon) {
    Icons.restaurant_rounded => '餐饮',
    Icons.card_giftcard_rounded => '红包',
    Icons.directions_car_filled_rounded => '交通',
    Icons.shopping_bag_rounded => '日用',
    Icons.home_rounded => '居住',
    Icons.album_rounded || Icons.sports_esports_rounded => '娱乐',
    Icons.local_hospital_rounded => '医疗',
    Icons.menu_book_rounded => '教育',
    Icons.payments_rounded => '工资',
    Icons.trending_up_rounded => '理财',
    Icons.swap_horiz_rounded => '转账',
    _ => '其他',
  };
  return defaultIconKeyForCategoryName(guessed, kind: direction);
}

class _DarkCategoryColors extends ColorMapper {
  const _DarkCategoryColors(this.tone);

  final CentliCategoryTone tone;

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    if (color == tone.lightInk) return tone.darkInk;
    if (color == tone.lightAccent) return tone.darkAccent;
    if (color == tone.lightWash) return tone.darkWash;
    return color;
  }

  @override
  bool operator ==(Object other) =>
      other is _DarkCategoryColors && other.tone == tone;

  @override
  int get hashCode => tone.hashCode;
}

/// 1–2 character initials from [name] (for “用名称首字” in the picker).
String initialsFromName(String name, {int max = 2}) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  final chars = trimmed.runes.map(String.fromCharCode).toList();
  if (chars.length <= max) return chars.join();
  return chars.take(max).join();
}
