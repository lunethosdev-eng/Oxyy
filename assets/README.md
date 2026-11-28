# Assets de OXYY — avatares y banners por anime

Esta carpeta contiene las imágenes **empaquetadas dentro del APK**. Ahora mismo
incluye el set de **Mairimashita! Iruma-kun** (7 avatares + 9 banners). La idea
es que puedas ir agregando más anime a mano sin tocar código de interfaz.

```
assets/
  avatars/   avatar1.jpg … avatar7.jpg   (cuadradas, se recortan en círculo)
  banners/   banner1.jpg … banner9.jpg   (horizontales, se recortan con cover)
```

## Agregar un anime nuevo (3 pasos)

1. **Copia las imágenes** a `assets/avatars/` y `assets/banners/`. Usa nombres
   que no choquen con los existentes, por ejemplo `naruto-avatar1.jpg`,
   `naruto-banner1.jpg`.
2. **Registra el pack** en `lib/data/asset_packs.dart`:

   ```dart
   AssetPack(
     id: 'naruto',
     anime: 'Naruto Shippuden',
     avatars: <String>[
       'assets/avatars/naruto-avatar1.jpg',
       'assets/avatars/naruto-avatar2.jpg',
     ],
     banners: <String>[
       'assets/banners/naruto-banner1.jpg',
       'assets/banners/naruto-banner2.jpg',
     ],
   ),
   ```

3. **Nada más.** `kAvatars` y `kBanners` se aplanan solos a partir de
   `kAssetPacks`, y se usan en onboarding, perfil, Home, el avatar del nav,
   Match y Watch Party. El selector de perfil agrupa los avatares por anime
   automáticamente.

## Reglas para no romper nada

- **Agrega packs al final de la lista.** El avatar y el banner elegidos se
  guardan como índice en `SharedPreferences`; insertar un pack en medio
  cambiaría la selección de los usuarios existentes.
- **No borres rutas** que ya estén registradas: si falta un asset, Flutter
  lanza un error de carga en tiempo de ejecución.
- Si agregas una **carpeta** nueva (por ejemplo `assets/characters/`), declárala
  en `pubspec.yaml` dentro de `flutter: assets:`.
- Formatos soportados por Flutter: `.jpg`, `.png`, `.webp`. Para fotos usa JPG
  de 500–1000 px; para avatares conviene que ya vengan recortados en cuadrado.
- Los banners se muestran con `BoxFit.cover` en un área de 232 px de alto en el
  perfil y 430 px en el hero de Home, así que lo importante debe quedar en el
  centro de la imagen.
