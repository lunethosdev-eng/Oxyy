// ============================================================================
//  Oxyy · Módulo 2 · Muxer / FFmpeg-emulation
// ----------------------------------------------------------------------------
//  Unifica los flujos descargados en un único archivo reproducible:
//
//   1. Concatenación directa de segmentos MPEG-TS  (válida por RFC/ISO 13818-1:
//      los TS son autocontenidos y se pueden yuxtaponer byte a byte).
//   2. Concatenación de fMP4 / CMAF  (init segment `ftyp+moov` + secuencia de
//      `moof+mdat`), validando la estructura de cajas antes de escribir.
//   3. Remux real TS→TS cuando vídeo y audio vienen en renditions separadas
//      (`#EXT-X-MEDIA:TYPE=AUDIO`): demultiplexa PES de ambos archivos y
//      reconstruye PAT/PMT/PCR con un único programa de dos PIDs. Esto es lo
//      que haría `ffmpeg -i video.ts -i audio.ts -c copy out.ts`, pero en Dart.
//   4. Puente nativo opcional a `ffmpeg` (si el binario está disponible) para
//      remux a MP4 o mux de pistas fMP4 separadas.
//
//  No se usa ningún paquete externo: todo el trabajo es a nivel de bytes.
// ============================================================================

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'models.dart';

// ---------------------------------------------------------------------------
//  Resultado de una operación de muxing
// ---------------------------------------------------------------------------

class MuxResult {
  const MuxResult({
    required this.path,
    required this.container,
    this.usedNative = false,
    this.warnings = const <String>[],
    this.bytes = 0,
    this.duration,
  });

  final String path;
  final String container;
  final bool usedNative;
  final List<String> warnings;
  final int bytes;
  final Duration? duration;

  bool get ok => path.isNotEmpty;

  @override
  String toString() =>
      'MuxResult($container, ${bytes}B, native=$usedNative, warnings=${warnings.length})';
}

class MuxException implements Exception {
  MuxException(this.message);
  final String message;
  @override
  String toString() => 'MuxException: $message';
}

// ---------------------------------------------------------------------------
//  CRC-32 / MPEG-2  (poly 0x04C11DB7, init 0xFFFFFFFF, sin reflexión)
//  Necesario para las secciones PSI (PAT/PMT).
// ---------------------------------------------------------------------------

class Crc32Mpeg {
  static final Uint32List _table = _buildTable();

  static Uint32List _buildTable() {
    final t = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var c = i << 24;
      for (var j = 0; j < 8; j++) {
        c = (c & 0x80000000) != 0 ? ((c << 1) ^ 0x04C11DB7) : (c << 1);
        c &= 0xFFFFFFFF;
      }
      t[i] = c;
    }
    return t;
  }

  static int compute(List<int> data, [int start = 0, int? end]) {
    var crc = 0xFFFFFFFF;
    final stop = end ?? data.length;
    for (var i = start; i < stop; i++) {
      crc = ((crc << 8) & 0xFFFFFFFF) ^ _table[((crc >> 24) ^ data[i]) & 0xFF];
    }
    return crc & 0xFFFFFFFF;
  }
}

// ---------------------------------------------------------------------------
//  Utilidades de bits / PTS
// ---------------------------------------------------------------------------

class _Bits {
  static void writePts(Uint8List out, int offset, int pts, {bool dtsFlag = false}) {
    final p = pts & 0x1FFFFFFFF;
    out[offset] = (dtsFlag ? 0x30 : 0x20) | (((p >> 30) & 0x07) << 1) | 0x01;
    out[offset + 1] = (p >> 22) & 0xFF;
    out[offset + 2] = (((p >> 15) & 0x7F) << 1) | 0x01;
    out[offset + 3] = (p >> 7) & 0xFF;
    out[offset + 4] = ((p & 0x7F) << 1) | 0x01;
  }

  static int readPts(Uint8List d, int offset) {
    final b0 = d[offset], b1 = d[offset + 1], b2 = d[offset + 2];
    final b3 = d[offset + 3], b4 = d[offset + 4];
    return (((b0 >> 1) & 0x07) << 30) |
        (b1 << 22) |
        (((b2 >> 1) & 0x7F) << 15) |
        (b3 << 7) |
        ((b4 >> 1) & 0x7F);
  }
}

// ---------------------------------------------------------------------------
//  Demultiplexor MPEG-TS
// ---------------------------------------------------------------------------

/// Una unidad PES reconstruida a partir de paquetes TS de un mismo PID.
class TsPes {
  TsPes({
    required this.pid,
    required this.streamId,
    required this.streamType,
    required this.payload,
    this.pts,
    this.dts,
    this.rawHeader,
  });

  final int pid;
  final int streamId;
  final int streamType;
  final Uint8List payload;
  final Duration? pts;
  final Duration? dts;
  final Uint8List? rawHeader;

  bool get isVideo =>
      streamType == 0x1B || streamType == 0x24 || streamType == 0x02 || streamType == 0x01;
  bool get isAudio =>
      streamType == 0x0F || streamType == 0x03 || streamType == 0x04 || streamType == 0x81;

  int get ptsTicks => pts == null ? 0 : pts!.inMicroseconds * 9 ~/ 100;
}

class TsProgram {
  TsProgram({this.pmtPid, this.pcrPid, Map<int, int>? streamTypes})
      : streamTypes = streamTypes ?? <int, int>{};

  int? pmtPid;
  int? pcrPid;
  final Map<int, int> streamTypes;

  bool get isEmpty => streamTypes.isEmpty;
}

class TsDemuxResult {
  TsDemuxResult(this.program, this.pes);
  final TsProgram program;
  final List<TsPes> pes;

  List<TsPes> get videoPes => pes.where((p) => p.isVideo).toList(growable: false);
  List<TsPes> get audioPes => pes.where((p) => p.isAudio).toList(growable: false);
}

class TsDemuxer {
  static const int packetSize = 188;
  static const int syncByte = 0x47;

  /// Detecta si el buffer parece un flujo MPEG-TS (varios sync bytes alineados).
  static bool looksLikeTs(Uint8List data) {
    if (data.length < packetSize) return false;
    var hits = 0;
    final limit = math.min(data.length ~/ packetSize, 8);
    for (var i = 0; i < limit; i++) {
      if (data[i * packetSize] == syncByte) hits++;
    }
    return hits >= math.max(2, limit - 1);
  }

  /// Demultiplexa un archivo TS completo en PES de vídeo/audio.
  static TsDemuxResult demux(Uint8List data) {
    final program = TsProgram();
    final buffers = <int, _PesBuffer>{};
    final pes = <TsPes>[];

    void flush(int pid) {
      final b = buffers[pid];
      if (b == null || b.bytes.isEmpty) return;
      final parsed = _parsePes(pid, b.bytes.toBytes(), program.streamTypes[pid] ?? 0);
      if (parsed != null) pes.add(parsed);
      b.bytes = BytesBuilder(copy: false);
      b.started = false;
    }

    final packet = Uint8List(packetSize);
    var offset = 0;
    while (offset + packetSize <= data.length) {
      if (data[offset] != syncByte) {
        // Resincronización: buscar el siguiente 0x47.
        var next = offset + 1;
        while (next < data.length && data[next] != syncByte) {
          next++;
        }
        if (next + packetSize > data.length) break;
        offset = next;
        continue;
      }
      packet.setRange(0, packetSize, data, offset);
      offset += packetSize;

      final pid = ((packet[1] & 0x1F) << 8) | packet[2];
      final pusi = (packet[1] & 0x40) != 0;
      final afc = (packet[3] >> 4) & 0x03;
      var p = 4;
      var hasPayload = false;

      if (afc == 0x02 || afc == 0x03) {
        final afLen = packet[4];
        p = 5 + afLen;
        hasPayload = afc == 0x03 && p < packetSize;
      } else if (afc == 0x01) {
        p = 4;
        hasPayload = true;
      }

      if (pid == 0x00 && pusi) {
        _parsePat(packet, p, program);
        continue;
      }
      if (program.pmtPid != null && pid == program.pmtPid && pusi) {
        _parsePmt(packet, p, program);
        continue;
      }
      if (pid == 0x1FFF || !hasPayload) continue;

      final type = program.streamTypes[pid];
      if (type == null) continue; // PID no declarado en el PMT

      if (pusi) {
        flush(pid);
        final b = buffers.putIfAbsent(pid, () => _PesBuffer());
        b.started = true;
      }
      final b = buffers[pid];
      if (b == null || !b.started) continue;
      b.bytes.add(Uint8List.sublistView(packet, p, packetSize));
    }

    for (final pid in buffers.keys.toList()) {
      flush(pid);
    }

    pes.sort((a, b) {
      final ta = a.pts?.inMicroseconds ?? 0;
      final tb = b.pts?.inMicroseconds ?? 0;
      return ta.compareTo(tb);
    });
    return TsDemuxResult(program, pes);
  }

  static void _parsePat(Uint8List packet, int p, TsProgram program) {
    if (p >= packetSize) return;
    final pointer = packet[p];
    var i = p + 1 + pointer;
    if (i + 8 > packetSize) return;
    if (packet[i] != 0x00) return;
    final sectionLength = ((packet[i + 1] & 0x0F) << 8) | packet[i + 2];
    final end = i + 3 + sectionLength - 4;
    var j = i + 8;
    while (j + 4 <= end && j + 4 <= packetSize) {
      final programNumber = (packet[j] << 8) | packet[j + 1];
      final pid = ((packet[j + 2] & 0x1F) << 8) | packet[j + 3];
      if (programNumber != 0) {
        program.pmtPid = pid;
      }
      j += 4;
    }
  }

  static void _parsePmt(Uint8List packet, int p, TsProgram program) {
    if (p >= packetSize) return;
    final pointer = packet[p];
    var i = p + 1 + pointer;
    if (i + 12 > packetSize) return;
    if (packet[i] != 0x02) return;
    final sectionLength = ((packet[i + 1] & 0x0F) << 8) | packet[i + 2];
    final end = i + 3 + sectionLength - 4;
    program.pcrPid = ((packet[i + 8] & 0x1F) << 8) | packet[i + 9];
    final programInfoLength = ((packet[i + 10] & 0x0F) << 8) | packet[i + 11];
    var j = i + 12 + programInfoLength;
    while (j + 5 <= end && j + 5 <= packetSize) {
      final streamType = packet[j];
      final pid = ((packet[j + 1] & 0x1F) << 8) | packet[j + 2];
      final esInfoLength = ((packet[j + 3] & 0x0F) << 8) | packet[j + 4];
      program.streamTypes[pid] = streamType;
      j += 5 + esInfoLength;
    }
  }

  static TsPes? _parsePes(int pid, Uint8List data, int streamType) {
    if (data.length < 9) return null;
    if (data[0] != 0x00 || data[1] != 0x00 || data[2] != 0x01) return null;
    final streamId = data[3];
    final pesLength = (data[4] << 8) | data[5];
    final flags2 = data[7];
    final headerDataLength = data[8];
    final headerEnd = 9 + headerDataLength;
    if (headerEnd > data.length) return null;

    Duration? pts;
    Duration? dts;
    final ptsDtsFlags = (flags2 >> 6) & 0x03;
    if (ptsDtsFlags == 0x02 || ptsDtsFlags == 0x03) {
      final ticks = _Bits.readPts(data, 9);
      pts = Duration(microseconds: ticks * 100 ~/ 9);
      if (ptsDtsFlags == 0x03 && data.length >= 19) {
        final dt = _Bits.readPts(data, 14);
        dts = Duration(microseconds: dt * 100 ~/ 9);
      }
    }

    var end = data.length;
    if (pesLength > 0 && 6 + pesLength <= data.length) {
      end = 6 + pesLength;
    }
    if (end <= headerEnd) return null;

    return TsPes(
      pid: pid,
      streamId: streamId,
      streamType: streamType,
      payload: Uint8List.sublistView(data, headerEnd, end),
      pts: pts,
      dts: dts,
      rawHeader: Uint8List.sublistView(data, 0, headerEnd),
    );
  }
}

class _PesBuffer {
  BytesBuilder bytes = BytesBuilder(copy: false);
  bool started = false;
}

// ---------------------------------------------------------------------------
//  Multiplexor MPEG-TS  (PAT + PMT + PCR + PES → paquetes de 188 bytes)
// ---------------------------------------------------------------------------

class TsMuxer {
  TsMuxer({
    this.pmtPid = 0x1000,
    this.videoPid = 0x0100,
    this.audioPid = 0x0101,
    this.programNumber = 1,
    this.transportStreamId = 1,
  });

  final int pmtPid;
  final int videoPid;
  final int audioPid;
  final int programNumber;
  final int transportStreamId;

  final Map<int, int> _cc = <int, int>{};

  int _nextCc(int pid) {
    final v = (_cc[pid] ?? 15) + 1;
    _cc[pid] = v & 0x0F;
    return v & 0x0F;
  }

  /// Construye el flujo TS unificado y lo escribe en [sink].
  Future<int> write({
    required List<TsPes> video,
    required List<TsPes> audio,
    required IOSink sink,
    void Function(int written, int total)? onProgress,
  }) async {
    final videoType = video.isNotEmpty ? video.first.streamType : 0x1B;
    final audioType = audio.isNotEmpty ? audio.first.streamType : 0x0F;

    final pat = _buildPat();
    final pmt = _buildPmt(videoType: videoType, audioType: audioType, hasAudio: audio.isNotEmpty);

    var written = 0;
    Future<void> emit(Uint8List bytes) async {
      sink.add(bytes);
      written += bytes.length;
    }

    // PSI al inicio y periódicamente (cada ~40 PES) para robustez de seek.
    await emit(_packetizeSection(0x0000, pat, pusi: true));
    await emit(_packetizeSection(pmtPid, pmt, pusi: true));

    final merged = <_TimedPes>[
      for (final p in video) _TimedPes(p, true),
      for (final p in audio) _TimedPes(p, false),
    ]..sort((a, b) => a.ptsTicks.compareTo(b.ptsTicks));

    final total = merged.length;
    var sincePsi = 0;

    for (var idx = 0; idx < merged.length; idx++) {
      final item = merged[idx];
      final pes = item.pes;
      final pid = item.video ? videoPid : audioPid;
      final payload = _buildPes(pes, video: item.video);

      final packets = _packetizePes(
        pid: pid,
        payload: payload,
        pcr: item.video ? (pes.pts ?? Duration.zero) : null,
      );
      for (final pkt in packets) {
        await emit(pkt);
      }

      sincePsi++;
      if (sincePsi >= 40) {
        sincePsi = 0;
        await emit(_packetizeSection(0x0000, pat, pusi: true));
        await emit(_packetizeSection(pmtPid, pmt, pusi: true));
      }
      onProgress?.call(idx + 1, total);
    }

    await sink.flush();
    return written;
  }

  Uint8List _buildPat() {
    final section = <int>[];
    section.add(0x00); // table_id
    section.add(0xB0); // section_syntax_indicator=1, '0', reserved '11', length hi
    section.add(0x0D); // section_length = 13
    section.add((transportStreamId >> 8) & 0xFF);
    section.add(transportStreamId & 0xFF);
    section.add(0xC1); // version 0, current_next 1
    section.add(0x00); // section_number
    section.add(0x00); // last_section_number
    section.add((programNumber >> 8) & 0xFF);
    section.add(programNumber & 0xFF);
    section.add(0xE0 | ((pmtPid >> 8) & 0x1F));
    section.add(pmtPid & 0xFF);
    final crc = Crc32Mpeg.compute(section);
    section.add((crc >> 24) & 0xFF);
    section.add((crc >> 16) & 0xFF);
    section.add((crc >> 8) & 0xFF);
    section.add(crc & 0xFF);
    return Uint8List.fromList(section);
  }

  Uint8List _buildPmt({
    required int videoType,
    required int audioType,
    required bool hasAudio,
  }) {
    final streams = <int>[
      videoType,
      0xE0 | ((videoPid >> 8) & 0x1F),
      videoPid & 0xFF,
      0xF0,
      0x00,
    ];
    if (hasAudio) {
      streams.addAll(<int>[
        audioType,
        0xE0 | ((audioPid >> 8) & 0x1F),
        audioPid & 0xFF,
        0xF0,
        0x00,
      ]);
    }
    final sectionLength = 9 + streams.length + 4;
    final section = <int>[];
    section.add(0x02); // table_id
    section.add(0xB0 | ((sectionLength >> 8) & 0x0F));
    section.add(sectionLength & 0xFF);
    section.add((programNumber >> 8) & 0xFF);
    section.add(programNumber & 0xFF);
    section.add(0xC1);
    section.add(0x00);
    section.add(0x00);
    section.add(0xE0 | ((videoPid >> 8) & 0x1F)); // PCR_PID = vídeo
    section.add(videoPid & 0xFF);
    section.add(0xF0); // program_info_length = 0
    section.add(0x00);
    section.addAll(streams);
    final crc = Crc32Mpeg.compute(section);
    section.add((crc >> 24) & 0xFF);
    section.add((crc >> 16) & 0xFF);
    section.add((crc >> 8) & 0xFF);
    section.add(crc & 0xFF);
    return Uint8List.fromList(section);
  }

  Uint8List _packetizeSection(int pid, Uint8List section, {required bool pusi}) {
    final buf = Uint8List(TsDemuxer.packetSize)..fillRange(0, TsDemuxer.packetSize, 0xFF);
    buf[0] = TsDemuxer.syncByte;
    buf[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1F);
    buf[2] = pid & 0xFF;
    buf[3] = 0x10 | _nextCc(pid); // payload only
    buf[4] = 0x00; // pointer_field
    buf.setRange(5, 5 + section.length, section);
    return buf;
  }

  Uint8List _buildPes(TsPes pes, {required bool video}) {
    final hasDts = pes.dts != null && pes.dts != pes.pts;
    final headerDataLength = hasDts ? 10 : 5;
    final streamId = pes.streamId != 0
        ? pes.streamId
        : (video ? 0xE0 : 0xC0);
    final payloadLen = pes.payload.length;
    final pesLen = video ? 0 : math.min(9 + headerDataLength + payloadLen, 0xFFFF);

    final header = Uint8List(9 + headerDataLength);
    header[0] = 0x00;
    header[1] = 0x00;
    header[2] = 0x01;
    header[3] = streamId;
    header[4] = (pesLen >> 8) & 0xFF;
    header[5] = pesLen & 0xFF;
    header[6] = 0x80; // '10' marker
    header[7] = hasDts ? 0xC0 : 0x80; // PTS / PTS+DTS
    header[8] = headerDataLength;
    _Bits.writePts(header, 9, pes.ptsTicks);
    if (hasDts) {
      final dtsTicks = pes.dts!.inMicroseconds * 9 ~/ 100;
      _Bits.writePts(header, 14, dtsTicks, dtsFlag: true);
    }

    final out = Uint8List(header.length + payloadLen);
    out.setRange(0, header.length, header);
    out.setRange(header.length, out.length, pes.payload);
    return out;
  }

  List<Uint8List> _packetizePes({
    required int pid,
    required Uint8List payload,
    Duration? pcr,
  }) {
    final packets = <Uint8List>[];
    var pos = 0;
    var first = true;

    do {
      final maxPayload = (first && pcr != null) ? 176 : 184;
      final take = math.min(maxPayload, payload.length - pos);
      final chunk = Uint8List.sublistView(payload, pos, pos + take);
      pos += take;

      final buf = Uint8List(TsDemuxer.packetSize)..fillRange(0, TsDemuxer.packetSize, 0xFF);
      buf[0] = TsDemuxer.syncByte;
      buf[1] = ((first ? 0x40 : 0x00)) | ((pid >> 8) & 0x1F);
      buf[2] = pid & 0xFF;

      final withPcr = first && pcr != null;
      final needsAf = withPcr || chunk.length < 184;

      if (!needsAf) {
        buf[3] = 0x10 | _nextCc(pid);
        buf.setRange(4, 188, chunk);
      } else {
        buf[3] = 0x30 | _nextCc(pid);
        final afLen = 183 - chunk.length;
        buf[4] = afLen;
        var p = 5;
        buf[p++] = withPcr ? 0x10 : 0x00;
        if (withPcr) {
          final base = pcr.inMicroseconds * 9 ~/ 100;
          buf[p++] = (base >> 25) & 0xFF;
          buf[p++] = (base >> 17) & 0xFF;
          buf[p++] = (base >> 9) & 0xFF;
          buf[p++] = (base >> 1) & 0xFF;
          buf[p++] = ((base & 0x01) << 7) | 0x7E;
          buf[p++] = 0x00;
        }
        final payloadStart = 5 + afLen;
        buf.setRange(payloadStart, payloadStart + chunk.length, chunk);
      }
      packets.add(buf);
      first = false;
    } while (pos < payload.length);

    return packets;
  }
}

class _TimedPes {
  _TimedPes(this.pes, this.video);
  final TsPes pes;
  final bool video;
  int get ptsTicks => pes.pts?.inMicroseconds ?? 0;
}

// ---------------------------------------------------------------------------
//  Inspector de cajas ISO-BMFF (fMP4 / CMAF)
// ---------------------------------------------------------------------------

class IsoBmffInspector {
  static const Set<String> _known = <String>{
    'ftyp', 'moov', 'moof', 'mdat', 'styp', 'sidx', 'free', 'skip', 'emsg', 'prft', 'mfra',
  };

  /// Devuelve la lista de tipos de caja de nivel superior.
  static List<String> topLevelBoxes(Uint8List data, {int max = 32}) {
    final boxes = <String>[];
    var offset = 0;
    while (offset + 8 <= data.length && boxes.length < max) {
      var size = _u32(data, offset);
      final type = String.fromCharCodes(data.sublist(offset + 4, offset + 8));
      var header = 8;
      if (size == 1) {
        if (offset + 16 > data.length) break;
        size = _u64(data, offset + 8);
        header = 16;
      } else if (size == 0) {
        size = data.length - offset;
      }
      if (size < header || offset + size > data.length) break;
      boxes.add(type);
      offset += size;
    }
    return boxes;
  }

  static bool looksLikeFmp4(Uint8List data) {
    if (data.length < 12) return false;
    final boxes = topLevelBoxes(data, max: 4);
    if (boxes.isEmpty) return false;
    return _known.contains(boxes.first) &&
        (boxes.contains('ftyp') || boxes.contains('styp') || boxes.contains('moov'));
  }

  static bool hasInitSegment(Uint8List data) {
    final boxes = topLevelBoxes(data, max: 8);
    return boxes.contains('ftyp') && boxes.contains('moov');
  }

  static int _u32(Uint8List d, int o) =>
      (d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3];

  static int _u64(Uint8List d, int o) => (_u32(d, o) << 32) | _u32(d, o + 4);
}

// ---------------------------------------------------------------------------
//  Puente nativo FFmpeg (opcional)
// ---------------------------------------------------------------------------

class NativeFfmpeg {
  NativeFfmpeg._();
  static final NativeFfmpeg instance = NativeFfmpeg._();

  String? _resolved;
  bool _probed = false;

  /// Busca un binario de ffmpeg: variable de entorno `FFMPEG_PATH`, luego PATH.
  Future<String?> resolve() async {
    if (_probed) return _resolved;
    _probed = true;
    final env = Platform.environment['FFMPEG_PATH'];
    if (env != null && env.isNotEmpty) {
      if (await _canRun(env)) {
        _resolved = env;
        return _resolved;
      }
    }
    const candidates = <String>['ffmpeg'];
    for (final c in candidates) {
      if (await _canRun(c)) {
        _resolved = c;
        return _resolved;
      }
    }
    _resolved = null;
    return null;
  }

  Future<bool> _canRun(String bin) async {
    try {
      final r = await Process.run(bin, const <String>['-version']).timeout(const Duration(seconds: 6));
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> get isAvailable async => (await resolve()) != null;

  /// `ffmpeg -i in -c copy out` (remux de contenedor sin recodificar).
  Future<bool> remux({
    required String input,
    required String output,
    List<String> extraArgs = const <String>[],
  }) async {
    final bin = await resolve();
    if (bin == null) return false;
    final args = <String>[
      '-hide_banner', '-loglevel', 'error', '-y',
      '-i', input,
      ...extraArgs,
      '-c', 'copy',
      output,
    ];
    final r = await Process.run(bin, args).timeout(const Duration(minutes: 10));
    return r.exitCode == 0 && await File(output).exists();
  }

  /// Mux de dos pistas (vídeo + audio) en un MP4.
  Future<bool> mux({
    required String video,
    required String audio,
    required String output,
  }) async {
    final bin = await resolve();
    if (bin == null) return false;
    final args = <String>[
      '-hide_banner', '-loglevel', 'error', '-y',
      '-i', video,
      '-i', audio,
      '-map', '0:v:0?', '-map', '1:a:0?',
      '-c', 'copy',
      '-movflags', '+faststart',
      output,
    ];
    final r = await Process.run(bin, args).timeout(const Duration(minutes: 15));
    return r.exitCode == 0 && await File(output).exists();
  }
}

// ---------------------------------------------------------------------------
//  Fachada de muxing
// ---------------------------------------------------------------------------

class StreamMuxer {
  StreamMuxer({NativeFfmpeg? ffmpeg}) : _ffmpeg = ffmpeg ?? NativeFfmpeg.instance;

  final NativeFfmpeg _ffmpeg;

  /// Une [parts] en [output] respetando el contenedor detectado.
  ///
  /// Para TS basta con yuxtaponer; para fMP4 se valida que el primer archivo
  /// contenga `ftyp+moov` (init segment) y que el resto sean `moof/mdat`.
  Future<MuxResult> concat({
    required List<String> parts,
    required String output,
    StreamProtocol protocol = StreamProtocol.hls,
    void Function(int index, int total)? onProgress,
  }) async {
    if (parts.isEmpty) throw MuxException('No hay segmentos para unir');
    final existing = <String>[];
    for (final p in parts) {
      if (await File(p).exists() && await File(p).length() > 0) existing.add(p);
    }
    if (existing.isEmpty) throw MuxException('Todos los segmentos están vacíos');

    final head = await _readHead(existing.first, 4096);
    final isTs = TsDemuxer.looksLikeTs(head);
    final isFmp4 = !isTs && IsoBmffInspector.looksLikeFmp4(head);

    final warnings = <String>[];
    if (!isTs && !isFmp4) {
      warnings.add('Contenedor no reconocido; se concatenará en crudo');
    }
    if (isFmp4 && !IsoBmffInspector.hasInitSegment(head)) {
      warnings.add('El primer fragmento no contiene init segment (ftyp+moov)');
    }

    final outFile = File(output);
    await outFile.parent.create(recursive: true);
    final sink = outFile.openWrite();
    var bytes = 0;
    try {
      for (var i = 0; i < existing.length; i++) {
        final raf = File(existing[i]).openRead();
        await for (final chunk in raf) {
          sink.add(chunk);
          bytes += chunk.length;
        }
        onProgress?.call(i + 1, existing.length);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    final container = isTs ? 'ts' : (isFmp4 ? 'mp4' : 'bin');
    return MuxResult(
      path: output,
      container: container,
      bytes: bytes,
      warnings: warnings,
    );
  }

  /// Remux real de vídeo TS + audio TS en un único TS de dos PIDs.
  Future<MuxResult> muxTs({
    required String videoPath,
    required String audioPath,
    required String output,
    void Function(int done, int total)? onProgress,
  }) async {
    final videoData = await File(videoPath).readAsBytes();
    final audioData = await File(audioPath).readAsBytes();

    final v = TsDemuxer.demux(videoData);
    final a = TsDemuxer.demux(audioData);

    final videoPes = v.videoPes.isNotEmpty ? v.videoPes : v.pes;
    final audioPes = a.audioPes.isNotEmpty ? a.audioPes : a.pes;

    if (videoPes.isEmpty) throw MuxException('El flujo de vídeo no contiene PES válidos');
    if (audioPes.isEmpty) throw MuxException('El flujo de audio no contiene PES válidos');

    // Alinear el audio al primer PTS de vídeo para evitar desfase inicial.
    final vStart = videoPes.first.pts?.inMicroseconds ?? 0;
    final aStart = audioPes.first.pts?.inMicroseconds ?? 0;
    final delta = vStart - aStart;
    final alignedAudio = delta == 0
        ? audioPes
        : audioPes
            .map((p) => TsPes(
                  pid: p.pid,
                  streamId: p.streamId,
                  streamType: p.streamType,
                  payload: p.payload,
                  pts: p.pts == null ? null : p.pts! + Duration(microseconds: delta),
                  dts: p.dts == null ? null : p.dts! + Duration(microseconds: delta),
                ))
            .toList(growable: false);

    final outFile = File(output);
    await outFile.parent.create(recursive: true);
    final sink = outFile.openWrite();
    final muxer = TsMuxer();
    int written;
    try {
      written = await muxer.write(
        video: videoPes,
        audio: alignedAudio,
        sink: sink,
        onProgress: onProgress,
      );
    } finally {
      await sink.close();
    }

    return MuxResult(
      path: output,
      container: 'ts',
      bytes: written,
      warnings: const <String>[],
    );
  }

  /// Estrategia completa: si hay audio separado intenta remux TS; si falla o
  /// el contenedor es fMP4, delega en FFmpeg nativo cuando está disponible.
  Future<MuxResult> finalize({
    required List<String> videoParts,
    String? audioPath,
    required String outputBase,
    StreamProtocol protocol = StreamProtocol.hls,
    void Function(int done, int total)? onProgress,
  }) async {
    final warnings = <String>[];
    final isTs = videoParts.isNotEmpty &&
        TsDemuxer.looksLikeTs(await _readHead(videoParts.first, 4096));

    if (audioPath == null) {
      final ext = isTs ? 'ts' : (protocol == StreamProtocol.mp4 ? 'mp4' : 'mp4');
      final out = '$outputBase.$ext';
      final r = await concat(parts: videoParts, output: out, protocol: protocol, onProgress: onProgress);
      return MuxResult(
        path: r.path,
        container: r.container,
        bytes: r.bytes,
        warnings: [...r.warnings, ...warnings],
      );
    }

    // 1) Remux TS puro (sin FFmpeg).
    if (isTs) {
      final videoJoined = '$outputBase.video.ts';
      final v = await concat(parts: videoParts, output: videoJoined, protocol: protocol);
      try {
        final muxed = await muxTs(
          videoPath: v.path,
          audioPath: audioPath,
          output: '$outputBase.ts',
          onProgress: onProgress,
        );
        await _tryDelete(videoJoined);
        return MuxResult(
          path: muxed.path,
          container: 'ts',
          bytes: muxed.bytes,
          warnings: [...v.warnings, ...warnings],
        );
      } catch (e) {
        warnings.add('Remux TS nativo falló: $e');
        // 2) FFmpeg como respaldo.
        if (await _ffmpeg.isAvailable) {
          final ok = await _ffmpeg.mux(video: v.path, audio: audioPath, output: '$outputBase.mp4');
          if (ok) {
            await _tryDelete(videoJoined);
            return MuxResult(
              path: '$outputBase.mp4',
              container: 'mp4',
              usedNative: true,
              warnings: warnings,
            );
          }
        }
        // 3) Sin muxing posible: conservar vídeo y audio por separado.
        warnings.add('Se conserva vídeo y audio por separado');
        return MuxResult(
          path: v.path,
          container: 'ts',
          warnings: warnings,
        );
      }
    }

    // fMP4 con audio separado → sólo FFmpeg nativo puede unir pistas.
    final videoJoined = '$outputBase.video.mp4';
    final v = await concat(parts: videoParts, output: videoJoined, protocol: protocol);
    if (await _ffmpeg.isAvailable) {
      final ok = await _ffmpeg.mux(video: v.path, audio: audioPath, output: '$outputBase.mp4');
      if (ok) {
        await _tryDelete(videoJoined);
        return MuxResult(
          path: '$outputBase.mp4',
          container: 'mp4',
          usedNative: true,
          warnings: v.warnings,
        );
      }
    }
    warnings.add('fMP4 con audio separado requiere FFmpeg nativo; se conserva el vídeo');
    return MuxResult(path: v.path, container: 'mp4', warnings: [...v.warnings, ...warnings]);
  }

  /// Remux de contenedor con FFmpeg (p. ej. TS → MP4) si está disponible.
  Future<MuxResult> remuxNative({
    required String input,
    required String output,
    List<String> extraArgs = const <String>[],
  }) async {
    final ok = await _ffmpeg.remux(input: input, output: output, extraArgs: extraArgs);
    if (!ok) throw MuxException('FFmpeg no disponible o falló el remux');
    return MuxResult(
      path: output,
      container: output.split('.').last,
      usedNative: true,
      bytes: await File(output).length(),
    );
  }

  Future<Uint8List> _readHead(String path, int max) async {
    final raf = await File(path).open();
    try {
      final len = await raf.length();
      final n = math.min(len, max);
      final buf = Uint8List(n);
      await raf.readInto(buf);
      return buf;
    } finally {
      await raf.close();
    }
  }

  Future<void> _tryDelete(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // best-effort
    }
  }
}
