// OXYY — Registro de packs de assets (avatares y banners) por anime.
//
// ¿Cómo agregar un anime nuevo?
//   1. Copia tus imágenes a `assets/avatars/` y `assets/banners/`.
//   2. Agrega un `AssetPack` a `kAssetPacks` con las rutas exactas.
//   3. Listo. No hay que tocar ninguna pantalla: `kAvatars` y `kBanners` se
//      derivan de esta lista y se usan en onboarding, perfil, Home, nav,
//      Match y Watch Party.
//
// El orden importa: los índices (avatarIndex / bannerIndex) se guardan en
// `SharedPreferences`, así que **agrega packs al final** para no cambiar el
// avatar/banner que el usuario ya tenía elegido.

/// Un conjunto de avatares + banners pertenecientes a un mismo anime.
class AssetPack {
  const AssetPack({
    required this.id,
    required this.anime,
    required this.avatars,
    required this.banners,
  });

  /// Identificador corto y estable (sin espacios), usado para depurar.
  final String id;

  /// Nombre legible del anime, mostrado como crédito en el selector.
  final String anime;

  /// Rutas de avatar, cuadradas y recortadas en círculo por la interfaz.
  final List<String> avatars;

  /// Rutas de banner, horizontales (se recortan con `BoxFit.cover`).
  final List<String> banners;
}

/// Packs empaquetados. El primero es el set de Iruma-kun que ya viene incluido;
/// los siguientes se agregan manualmente conforme subas más anime.
const List<AssetPack> kAssetPacks = <AssetPack>[
  AssetPack(
    id: 'iruma',
    anime: 'Mairimashita! Iruma-kun',
    avatars: <String>[
      'assets/avatars/avatar1.jpg',
      'assets/avatars/avatar2.jpg',
      'assets/avatars/avatar3.jpg',
      'assets/avatars/avatar4.jpg',
      'assets/avatars/avatar5.jpg',
      'assets/avatars/avatar6.jpg',
      'assets/avatars/avatar7.jpg',
    ],
    banners: <String>[
      'assets/banners/banner1.jpg',
      'assets/banners/banner2.jpg',
      'assets/banners/banner3.jpg',
      'assets/banners/banner4.jpg',
      'assets/banners/banner5.jpg',
      'assets/banners/banner6.jpg',
      'assets/banners/banner7.jpg',
      'assets/banners/banner8.jpg',
      'assets/banners/banner9.jpg',
    ],
  ),
];

/// Todos los avatares, aplanados en el orden de [kAssetPacks].
final List<String> kAvatars = <String>[
  for (final pack in kAssetPacks) ...pack.avatars,
];

/// Todos los banners, aplanados en el orden de [kAssetPacks].
final List<String> kBanners = <String>[
  for (final pack in kAssetPacks) ...pack.banners,
];

/// Devuelve el pack al que pertenece un asset (o `null` si no está registrado).
AssetPack? assetPackOf(String asset) {
  for (final pack in kAssetPacks) {
    if (pack.avatars.contains(asset) || pack.banners.contains(asset)) {
      return pack;
    }
  }
  return null;
}

/// Nombre del anime al que pertenece un índice de avatar, para mostrarlo
/// como crédito en el selector de perfil.
String avatarPackLabel(int index) {
  if (kAvatars.isEmpty) return '';
  final asset = kAvatars[index % kAvatars.length];
  return assetPackOf(asset)?.anime ?? '';
}
