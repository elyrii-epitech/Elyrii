import 'package:flutter/material.dart';

@immutable
class MascotTheme {
  final String id;
  final String name;
  final List<Color> paletteColors;
  const MascotTheme({
    required this.id,
    required this.name,
    required this.paletteColors,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MascotTheme &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class MascotThemes {
  MascotThemes._();

  static const MascotTheme nature = MascotTheme(
    id: 'nature',
    name: 'Elyrii Originel',
    paletteColors: [Color(0xFFEBCFAE), Color(0xFFFE9186), Color(0xFF543349)],
  );

  static const MascotTheme halloween = MascotTheme(
    id: 'halloween',
    name: 'Automne Cuivré',
    paletteColors: [Color(0xFFE67E22), Color(0xFFC48668), Color(0xFF23150E)],
  );

  static const MascotTheme panda = MascotTheme(
    id: 'panda',
    name: 'Panda Mystique',
    paletteColors: [Color(0xFFF5F5F7), Color(0xFF263238), Color(0xFF121212)],
  );

  static const MascotTheme noel = MascotTheme(
    id: 'noel',
    name: 'Noël',
    paletteColors: [Color(0xFFC87982), Color(0xFFFE9186), Color(0xFF352B3B)],
  );

  static const MascotTheme cosmic = MascotTheme(
    id: 'cosmic',
    name: 'Astral',
    paletteColors: [Color(0xFF2D3561), Color(0xFFF2CE94), Color(0xFF151833)],
  );

  static const MascotTheme ocean = MascotTheme(
    id: 'ocean',
    name: 'Océan',
    paletteColors: [Color(0xFF78BEBB), Color(0xFFFE9186), Color(0xFF243C43)],
  );

  static const MascotTheme zen = MascotTheme(
    id: 'zen',
    name: 'Esprit Zen',
    paletteColors: [Color(0xFF8AA882), Color(0xFFC8E6C9), Color(0xFF152418)],
  );

  static const MascotTheme sakura = MascotTheme(
    id: 'sakura',
    name: 'Sakura Céleste',
    paletteColors: [Color(0xFFF48FB1), Color(0xFFF8BBD0), Color(0xFF2E1042)],
  );

  static const List<MascotTheme> all = [
    nature,
    cosmic,
    zen,
    sakura,
    halloween,
    panda,
    noel,
    ocean,
  ];

  static Map<String, String> colorsFor(String id) => switch (id) {
    'halloween' => {
      'body': '#E67E22',
      'details': '#FFF8E1',
      'ears': '#C48668',
      'eyes': '#23150E',
    },
    'panda' => {
      'body': '#F5F5F7',
      'details': '#FFFFFF',
      'ears': '#263238',
      'eyes': '#121212',
    },
    'noel' => {'body': '#C87982', 'details': '#EFE9DC', 'eyes': '#352B3B'},
    'cosmic' => {
      'body': '#2D3561',
      'details': '#C5CAE9',
      'ears': '#F2CE94',
      'eyes': '#151833',
    },
    'zen' => {
      'body': '#8AA882',
      'details': '#F1F8E9',
      'ears': '#C8E6C9',
      'eyes': '#152418',
    },
    'sakura' => {
      'body': '#F48FB1',
      'details': '#FFF5F8',
      'ears': '#F8BBD0',
      'eyes': '#2E1042',
    },
    'ocean' => {'body': '#78BEBB', 'details': '#E2F2EE', 'eyes': '#243C43'},
    _ => const {},
  };
}
