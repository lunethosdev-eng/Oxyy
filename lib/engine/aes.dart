// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · AES-128-CBC para segmentos HLS (`#EXT-X-KEY:METHOD=AES-128`)
// ══════════════════════════════════════════════════════════════════════════════
//
// HLS permite cifrar cada segmento con AES-128 en modo CBC y relleno PKCS#7.
// La clave se descarga de la URI declarada en el manifiesto y el IV, si no se
// especifica, es el número de secuencia del segmento en 16 bytes big-endian.
// Esto es transporte estándar del protocolo, no un DRM: sin este paso el
// archivo descargado sería ilegible.

import 'dart:typed_data';

import 'package:pointycastle/export.dart';

class AesCbc {
  AesCbc._();

  /// Descifra [data] con [key] (16 bytes) e [iv] (16 bytes).
  static Uint8List decrypt({
    required List<int> key,
    required List<int> iv,
    required List<int> data,
  }) {
    if (key.length != 16) {
      throw ArgumentError('AES-128 requiere una clave de 16 bytes');
    }
    final effectiveIv = iv.length == 16
        ? Uint8List.fromList(iv)
        : ivSequence(iv.isNotEmpty ? iv.first : 0);
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    );
    cipher.init(
      false,
      PaddedBlockCipherParameters<CipherParameters, CipherParameters>(
        ParametersWithIV<KeyParameter>(
          KeyParameter(Uint8List.fromList(key)),
          effectiveIv,
        ),
        null,
      ),
    );
    return cipher.process(Uint8List.fromList(data));
  }

  /// IV por defecto de HLS: número de secuencia como entero de 128 bits BE.
  static Uint8List ivSequence(int sequence) {
    final iv = Uint8List(16);
    var value = sequence;
    for (var i = 15; i >= 0 && value > 0; i--) {
      iv[i] = value & 0xFF;
      value >>= 8;
    }
    return iv;
  }

  /// Convierte el atributo `IV=0x…` del manifiesto en bytes.
  static Uint8List parseIv(String raw) {
    var hex = raw.trim();
    if (hex.toLowerCase().startsWith('0x')) hex = hex.substring(2);
    if (hex.length % 2 != 0) hex = '0$hex';
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
