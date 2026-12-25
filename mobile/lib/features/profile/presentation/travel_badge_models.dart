import 'package:flutter/material.dart';
import '../../../core/theme/sovo_hues.dart';

/// Page 07b (BD-01, COMP-02, LAYERS-01): Travel badge rarity & 5-level system.
enum TravelBadgeRarity {
  common(color: SovoHues.slate500, level: 1, labelKey: 'travel.rarity.common'),
  rare(color: SovoHues.blue600, level: 2, labelKey: 'travel.rarity.rare'),
  epic(color: Color(0xFF7C3AED), level: 3, labelKey: 'travel.rarity.epic'),
  legendary(
    color: Color(0xFFD97706),
    level: 4,
    labelKey: 'travel.rarity.legendary',
  ),
  mythic(color: SovoHues.pink600, level: 5, labelKey: 'travel.rarity.mythic');

  const TravelBadgeRarity({
    required this.color,
    required this.level,
    required this.labelKey,
  });

  final Color color;
  final int level;
  final String labelKey;
}

class TravelBadgeMeta {
  const TravelBadgeMeta({
    required this.id,
    required this.art,
    required this.rarity,
    required this.xpTarget,
  });

  final String id;
  final String art;
  final TravelBadgeRarity rarity;
  final int xpTarget;
}

const travelBadgeCatalog = <String, TravelBadgeMeta>{
  'first_checkin': TravelBadgeMeta(
    id: 'first_checkin',
    art: 'departure',
    rarity: TravelBadgeRarity.common,
    xpTarget: 100,
  ),
  'ten_provinces': TravelBadgeMeta(
    id: 'ten_provinces',
    art: 'vietnam',
    rarity: TravelBadgeRarity.rare,
    xpTarget: 300,
  ),
  'all_vietnam': TravelBadgeMeta(
    id: 'all_vietnam',
    art: 'global',
    rarity: TravelBadgeRarity.legendary,
    xpTarget: 1000,
  ),
  'three_countries': TravelBadgeMeta(
    id: 'three_countries',
    art: 'world',
    rarity: TravelBadgeRarity.rare,
    xpTarget: 350,
  ),
  'five_shared_trips': TravelBadgeMeta(
    id: 'five_shared_trips',
    art: 'departure',
    rarity: TravelBadgeRarity.epic,
    xpTarget: 500,
  ),
  'east_asia': TravelBadgeMeta(
    id: 'east_asia',
    art: 'east',
    rarity: TravelBadgeRarity.epic,
    xpTarget: 600,
  ),
  'ten_countries': TravelBadgeMeta(
    id: 'ten_countries',
    art: 'world',
    rarity: TravelBadgeRarity.legendary,
    xpTarget: 1200,
  ),
  'food': TravelBadgeMeta(
    id: 'food',
    art: 'food',
    rarity: TravelBadgeRarity.rare,
    xpTarget: 250,
  ),
  'global': TravelBadgeMeta(
    id: 'global',
    art: 'global',
    rarity: TravelBadgeRarity.mythic,
    xpTarget: 2000,
  ),
};

/// Five visual layers toggled in FigCraft BG-02.
class TravelBadgeLayers {
  const TravelBadgeLayers({
    this.backdrop = true,
    this.emblem = true,
    this.frame = true,
    this.aura = true,
    this.sparkles = true,
  });

  final bool backdrop;
  final bool emblem;
  final bool frame;
  final bool aura;
  final bool sparkles;

  TravelBadgeLayers copyWith({
    bool? backdrop,
    bool? emblem,
    bool? frame,
    bool? aura,
    bool? sparkles,
  }) => TravelBadgeLayers(
    backdrop: backdrop ?? this.backdrop,
    emblem: emblem ?? this.emblem,
    frame: frame ?? this.frame,
    aura: aura ?? this.aura,
    sparkles: sparkles ?? this.sparkles,
  );
}
