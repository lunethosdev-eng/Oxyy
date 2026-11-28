// ══════════════════════════════════════════════════════════════════════════════
// OXYY ENGINE · Desofuscación JavaScript nativa en Dart
// ══════════════════════════════════════════════════════════════════════════════
//
// Muchos reproductores web no entregan la URL del flujo en el HTML: la generan
// en tiempo de ejecución combinando fragmentos de cadena y llamadas a métodos
// (substring/substr/slice/split/reverse/join) o empaquetando todo el script con
// el "p.a.c.k.e.r." de Dean Edwards (`eval(function(p,a,c,k,e,d){…})`).
//
// Este módulo implementa, sin WebView ni motor JS embebido:
//   1. `JsPacker`      → desempaqueta capas sucesivas de p.a.c.k.e.r.
//   2. `JsExpression`  → lexer + parser descendente recursivo que evalúa el
//                        subconjunto de JavaScript usado para construir URLs.
//   3. `JsObfuscation` → orquesta: extrae <script>, desempaqueta, evalúa
//                        asignaciones y ensambla tokens en URLs reproducibles.
//
// Todo es código puro: se puede ejecutar en un isolate (`compute`) sin tocar
// la plataforma.

import 'dart:convert';

// ─────────────────────────────────────────────────────────────────────────────
// 1. Desempaquetador Dean Edwards (p.a.c.k.e.r.)
// ─────────────────────────────────────────────────────────────────────────────

class JsUnpackResult {
  const JsUnpackResult({
    required this.code,
    required this.layers,
    required this.wasPacked,
  });

  final String code;
  final int layers;
  final bool wasPacked;
}

class JsPacker {
  JsPacker._();

  static final RegExp _signature = RegExp(
    r'eval\s*\(\s*function\s*\(\s*p\s*,\s*a\s*,\s*c\s*,\s*k\s*,\s*e\s*,\s*[dr]\s*\)',
  );

  /// Cuerpo + argumentos del packer. El grupo 1 es el payload, 2 la base,
  /// 3 el número de palabras y 4 el diccionario separado por `|`.
  static final RegExp _args = RegExp(
    r"""}\s*\(\s*'((?:[^'\\]|\\.)*)'\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*'((?:[^'\\]|\\.)*)'\s*\.split\(\s*'\|'\s*\)""",
    dotAll: true,
  );

  static bool looksPacked(String source) =>
      _signature.hasMatch(source) && _args.hasMatch(source);

  /// Desempaqueta hasta [maxLayers] capas. Si no está empaquetado devuelve el
  /// código intacto.
  static JsUnpackResult unpack(String source, {int maxLayers = 4}) {
    var current = source;
    var layers = 0;
    while (layers < maxLayers) {
      final next = _unpackOnce(current);
      if (next == null) break;
      current = next;
      layers++;
    }
    return JsUnpackResult(code: current, layers: layers, wasPacked: layers > 0);
  }

  static String? _unpackOnce(String source) {
    final m = _args.firstMatch(source);
    if (m == null) return null;
    final payload = unescapeJsString(m.group(1)!);
    final base = int.tryParse(m.group(2)!) ?? 62;
    final count = int.tryParse(m.group(3)!) ?? 0;
    final words = unescapeJsString(m.group(4)!).split('|');
    if (count <= 0 || words.isEmpty) return null;

    var output = payload;
    for (var c = count - 1; c >= 0; c--) {
      final word = c < words.length ? words[c] : '';
      if (word.isEmpty) continue;
      final token = encodeToken(c, base);
      if (token.isEmpty) continue;
      output = output.replaceAll(RegExp('\\b${RegExp.escape(token)}\\b'), word);
    }
    return output;
  }

  /// Equivalente a la función `e(c)` del packer:
  ///   `(c < a ? '' : e(parseInt(c/a))) + (c % a > 35 ? chr(c%a+29) : (c%a).toString(36))`
  static String encodeToken(int c, int a) {
    if (a <= 0) return '';
    final prefix = c < a ? '' : encodeToken(c ~/ a, a);
    final digit = c % a;
    final symbol =
        digit > 35 ? String.fromCharCode(digit + 29) : digit.toRadixString(36);
    return '$prefix$symbol';
  }

  /// Convierte los escapes de un literal JS (`\'`, `\\`, `\n`, `\xNN`, `\uNNNN`).
  static String unescapeJsString(String raw) {
    final out = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch != r'\' || i == raw.length - 1) {
        out.write(ch);
        continue;
      }
      final n = raw[++i];
      switch (n) {
        case 'n':
          out.write('\n');
        case 'r':
          out.write('\r');
        case 't':
          out.write('\t');
        case 'b':
          out.write('\b');
        case 'f':
          out.write('\f');
        case 'v':
          out.write('\v');
        case '0':
          out.write('\x00');
        case 'x':
          if (i + 2 < raw.length) {
            final code = int.tryParse(raw.substring(i + 1, i + 3), radix: 16);
            if (code != null) {
              out.writeCharCode(code);
              i += 2;
            } else {
              out.write('x');
            }
          } else {
            out.write('x');
          }
        case 'u':
          if (i + 4 < raw.length) {
            final code = int.tryParse(raw.substring(i + 1, i + 5), radix: 16);
            if (code != null) {
              out.writeCharCode(code);
              i += 4;
            } else {
              out.write('u');
            }
          } else {
            out.write('u');
          }
        default:
          out.write(n);
      }
    }
    return out.toString();
  }

  /// Aplica los escapes típicos de JSON/JS embebido en HTML (`\/`, `\u002F`).
  static String normalizeEscapes(String source) {
    var s = source.replaceAll(r'\/', '/');
    s = s.replaceAllMapped(
      RegExp(r'\\u([0-9a-fA-F]{4})'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    );
    s = s.replaceAllMapped(
      RegExp(r'\\x([0-9a-fA-F]{2})'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    );
    return s;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 2. Evaluador de expresiones JavaScript (subconjunto)
// ─────────────────────────────────────────────────────────────────────────────

class JsEvaluationException implements Exception {
  JsEvaluationException(this.message);
  final String message;
  @override
  String toString() => 'JsEvaluationException: $message';
}

enum _Tk { string, number, ident, punct, eof }

class _Token {
  const _Token(this.type, this.value, [this.raw = '']);
  final _Tk type;
  final Object? value;
  final String raw;
}

class _Lexer {
  _Lexer(this.src);
  final String src;
  int _i = 0;

  static const _puncts = [
    '===', '!==', '>>>',
    '==', '!=', '<=', '>=', '&&', '||', '<<', '>>', '**',
    '+', '-', '*', '/', '%', '(', ')', '[', ']', '.', ',', '?', ':', '!', '~',
    '&', '|', '^', '<', '>', '=',
  ];

  List<_Token> tokenize() {
    final out = <_Token>[];
    while (true) {
      _skipSpace();
      if (_i >= src.length) {
        out.add(const _Token(_Tk.eof, null));
        return out;
      }
      final ch = src[_i];
      if (ch == '"' || ch == "'" || ch == '`') {
        out.add(_string(ch));
        continue;
      }
      if (_isDigit(ch) ||
          (ch == '.' && _i + 1 < src.length && _isDigit(src[_i + 1]))) {
        out.add(_number());
        continue;
      }
      if (_isIdentStart(ch)) {
        out.add(_ident());
        continue;
      }
      final p = _puncts.firstWhere(
        (p) => src.startsWith(p, _i),
        orElse: () => '',
      );
      if (p.isEmpty) {
        _i++; // Carácter desconocido: lo consumimos para no bloquear el lexer.
        continue;
      }
      out.add(_Token(_Tk.punct, p, p));
      _i += p.length;
    }
  }

  bool _isDigit(String c) {
    final u = c.codeUnitAt(0);
    return u >= 48 && u <= 57;
  }

  bool _isIdentStart(String c) {
    final u = c.codeUnitAt(0);
    return (u >= 65 && u <= 90) ||
        (u >= 97 && u <= 122) ||
        c == '_' ||
        c == r'$' ||
        u > 127;
  }

  bool _isIdentPart(String c) => _isIdentStart(c) || _isDigit(c);

  void _skipSpace() {
    while (_i < src.length) {
      final c = src[_i];
      if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
        _i++;
      } else if (src.startsWith('//', _i)) {
        final nl = src.indexOf('\n', _i);
        _i = nl == -1 ? src.length : nl + 1;
      } else if (src.startsWith('/*', _i)) {
        final end = src.indexOf('*/', _i + 2);
        _i = end == -1 ? src.length : end + 2;
      } else {
        return;
      }
    }
  }

  _Token _string(String quote) {
    _i++; // comilla inicial
    final buf = StringBuffer();
    while (_i < src.length) {
      final c = src[_i];
      if (c == r'\') {
        if (_i + 1 >= src.length) break;
        buf
          ..write(c)
          ..write(src[_i + 1]);
        _i += 2;
        continue;
      }
      if (c == quote) {
        _i++;
        break;
      }
      buf.write(c);
      _i++;
    }
    return _Token(_Tk.string, JsPacker.unescapeJsString(buf.toString()), '');
  }

  _Token _number() {
    final start = _i;
    if (src.startsWith('0x', _i) || src.startsWith('0X', _i)) {
      _i += 2;
      while (_i < src.length && RegExp(r'[0-9a-fA-F]').hasMatch(src[_i])) {
        _i++;
      }
      final raw = src.substring(start, _i);
      return _Token(
          _Tk.number, int.tryParse(raw.substring(2), radix: 16) ?? 0, raw);
    }
    while (_i < src.length) {
      final c = src[_i];
      final isDigit = _isDigit(c);
      final isDot = c == '.';
      final isExp = c == 'e' || c == 'E';
      final isSign = (c == '+' || c == '-') &&
          _i > start &&
          (src[_i - 1] == 'e' || src[_i - 1] == 'E');
      if (!isDigit && !isDot && !isExp && !isSign) break;
      _i++;
    }
    final raw = src.substring(start, _i);
    return _Token(_Tk.number, num.tryParse(raw) ?? 0, raw);
  }

  _Token _ident() {
    final start = _i;
    while (_i < src.length && _isIdentPart(src[_i])) {
      _i++;
    }
    final raw = src.substring(start, _i);
    return _Token(_Tk.ident, raw, raw);
  }
}

/// Parser descendente recursivo para el subconjunto de JS que aparece en la
/// construcción de URLs: literales, concatenación, métodos de cadena, ternarios
/// y llamadas a funciones globales.
class JsExpression {
  JsExpression(this.source, {Map<String, Object?> variables = const {}})
      : _vars = variables;

  final String source;
  final Map<String, Object?> _vars;

  List<_Token> _t = const [];
  int _p = 0;

  /// Evalúa la expresión completa. Lanza [JsEvaluationException] si no encaja.
  Object? evaluate() {
    _t = _Lexer(source).tokenize();
    _p = 0;
    final v = _ternary();
    if (_peek.type != _Tk.eof) {
      throw JsEvaluationException('Tokens sobrantes en "$source"');
    }
    return v;
  }

  /// Igual que [evaluate] pero devuelve `null` en lugar de lanzar.
  static Object? tryEvaluate(String source,
      {Map<String, Object?> variables = const {}}) {
    try {
      return JsExpression(source, variables: variables).evaluate();
    } catch (_) {
      return null;
    }
  }

  _Token get _peek => _t[_p];

  _Token _next() => _t[_p++];

  bool _accept(String punct) {
    if (_peek.type == _Tk.punct && _peek.value == punct) {
      _p++;
      return true;
    }
    return false;
  }

  void _expect(String punct) {
    if (!_accept(punct)) {
      throw JsEvaluationException('Se esperaba "$punct" en "$source"');
    }
  }

  Object? _ternary() {
    final cond = _binary(0);
    if (_accept('?')) {
      final a = _ternary();
      _expect(':');
      final b = _ternary();
      return _truthy(cond) ? a : b;
    }
    return cond;
  }

  static const _levels = [
    ['||'],
    ['&&'],
    ['|'],
    ['^'],
    ['&'],
    ['==', '!=', '===', '!=='],
    ['<', '>', '<=', '>='],
    ['<<', '>>', '>>>'],
    ['+', '-'],
    ['*', '/', '%'],
  ];

  Object? _binary(int level) {
    if (level >= _levels.length) return _unary();
    var left = _binary(level + 1);
    while (true) {
      final op = _peek;
      if (op.type != _Tk.punct || !_levels[level].contains(op.value)) break;
      _p++;
      final right = _binary(level + 1);
      left = _applyBinary(op.value as String, left, right);
    }
    return left;
  }

  Object? _unary() {
    if (_accept('!')) return !_truthy(_unary());
    if (_accept('-')) return -_toNum(_unary());
    if (_accept('+')) return _toNum(_unary());
    if (_accept('~')) return ~_toNum(_unary()).toInt();
    return _postfix();
  }

  Object? _postfix() {
    var value = _primary();
    while (true) {
      if (_accept('.')) {
        final name = _next();
        if (name.type != _Tk.ident) {
          throw JsEvaluationException('Propiedad inválida en "$source"');
        }
        final prop = name.value as String;
        if (_accept('(')) {
          value = _callMethod(value, prop, _arguments());
        } else {
          value = _readProperty(value, prop);
        }
      } else if (_accept('[')) {
        final index = _ternary();
        _expect(']');
        value = _readIndex(value, index);
      } else if (_accept('(')) {
        value = _callGlobal('$value', _arguments());
      } else {
        break;
      }
    }
    return value;
  }

  List<Object?> _arguments() {
    final args = <Object?>[];
    if (_accept(')')) return args;
    do {
      args.add(_ternary());
    } while (_accept(','));
    _expect(')');
    return args;
  }

  Object? _primary() {
    final tk = _peek;
    switch (tk.type) {
      case _Tk.string:
        _p++;
        return tk.value;
      case _Tk.number:
        _p++;
        return tk.value;
      case _Tk.ident:
        _p++;
        final name = tk.value as String;
        if (name == 'true') return true;
        if (name == 'false') return false;
        if (name == 'null' || name == 'undefined') return null;
        if (_vars.containsKey(name)) return _vars[name];
        // Identificador desconocido: se devuelve su nombre para permitir
        // `String.fromCharCode` y llamadas globales.
        return name;
      case _Tk.punct:
        if (tk.value == '(') {
          _p++;
          final v = _ternary();
          _expect(')');
          return v;
        }
        if (tk.value == '[') {
          _p++;
          final list = <Object?>[];
          if (!_accept(']')) {
            do {
              list.add(_ternary());
            } while (_accept(','));
            _expect(']');
          }
          return list;
        }
        break;
      case _Tk.eof:
        break;
    }
    throw JsEvaluationException('Token inesperado "${tk.raw}" en "$source"');
  }

  // ── Semántica ──────────────────────────────────────────────────────────────

  static bool _truthy(Object? v) {
    if (v == null) return false;
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v.isNotEmpty;
    if (v is List) return v.isNotEmpty;
    return true;
  }

  static num _toNum(Object? v) {
    if (v is num) return v;
    if (v is bool) return v ? 1 : 0;
    if (v == null) return 0;
    return num.tryParse('$v') ?? 0;
  }

  static String _toStr(Object? v) {
    if (v == null) return '';
    if (v is List) return v.map(_toStr).join(',');
    if (v is num && v == v.roundToDouble()) return v.toInt().toString();
    return '$v';
  }

  Object? _applyBinary(String op, Object? l, Object? r) {
    switch (op) {
      case '+':
        if (l is String || r is String) return _toStr(l) + _toStr(r);
        return _toNum(l) + _toNum(r);
      case '-':
        return _toNum(l) - _toNum(r);
      case '*':
        return _toNum(l) * _toNum(r);
      case '/':
        final d = _toNum(r);
        return d == 0 ? 0 : _toNum(l) / d;
      case '%':
        final d = _toNum(r);
        return d == 0 ? 0 : _toNum(l) % d;
      case '==':
      case '===':
        return _toStr(l) == _toStr(r);
      case '!=':
      case '!==':
        return _toStr(l) != _toStr(r);
      case '<':
        return _toNum(l) < _toNum(r);
      case '>':
        return _toNum(l) > _toNum(r);
      case '<=':
        return _toNum(l) <= _toNum(r);
      case '>=':
        return _toNum(l) >= _toNum(r);
      case '&&':
        return _truthy(l) ? r : l;
      case '||':
        return _truthy(l) ? l : r;
      case '&':
        return _toNum(l).toInt() & _toNum(r).toInt();
      case '|':
        return _toNum(l).toInt() | _toNum(r).toInt();
      case '^':
        return _toNum(l).toInt() ^ _toNum(r).toInt();
      case '<<':
        return _toNum(l).toInt() << _toNum(r).toInt();
      case '>>':
        return _toNum(l).toInt() >> _toNum(r).toInt();
      case '>>>':
        return _toNum(l).toInt() >>> _toNum(r).toInt();
    }
    return null;
  }

  Object? _readProperty(Object? target, String prop) {
    if (prop == 'length') {
      if (target is String) return target.length;
      if (target is List) return target.length;
    }
    return null;
  }

  Object? _readIndex(Object? target, Object? index) {
    final i = _toNum(index).toInt();
    if (target is String) {
      if (i < 0 || i >= target.length) return null;
      return target[i];
    }
    if (target is List) {
      if (i < 0 || i >= target.length) return null;
      return target[i];
    }
    return null;
  }

  Object? _callMethod(Object? target, String method, List<Object?> args) {
    final s = target is String ? target : _toStr(target);
    int argInt(int i, [int fallback = 0]) =>
        i < args.length ? _toNum(args[i]).toInt() : fallback;

    switch (method) {
      case 'substring':
      case 'slice':
        final start = argInt(0).clamp(0, s.length);
        final end = args.length > 1 ? argInt(1).clamp(0, s.length) : s.length;
        if (method == 'substring') {
          final a = start < end ? start : end;
          final b = start < end ? end : start;
          return s.substring(a, b);
        }
        if (start >= s.length) return '';
        return s.substring(start, end < start ? s.length : end);
      case 'substr':
        final start = argInt(0).clamp(0, s.length);
        final len = args.length > 1 ? argInt(1) : s.length - start;
        final end = (start + len).clamp(start, s.length);
        return s.substring(start, end);
      case 'charAt':
        final i = argInt(0);
        return (i < 0 || i >= s.length) ? '' : s[i];
      case 'charCodeAt':
        final i = argInt(0);
        return (i < 0 || i >= s.length) ? 0 : s.codeUnitAt(i);
      case 'indexOf':
        return s.indexOf(args.isEmpty ? '' : _toStr(args[0]));
      case 'lastIndexOf':
        return s.lastIndexOf(args.isEmpty ? '' : _toStr(args[0]));
      case 'toUpperCase':
        return s.toUpperCase();
      case 'toLowerCase':
        return s.toLowerCase();
      case 'trim':
        return s.trim();
      case 'concat':
        return s + args.map(_toStr).join();
      case 'repeat':
        return s * argInt(0).clamp(0, 64);
      case 'replace':
        if (args.length < 2) return s;
        return s.replaceFirst(_toStr(args[0]), _toStr(args[1]));
      case 'replaceAll':
        if (args.length < 2) return s;
        return s.replaceAll(_toStr(args[0]), _toStr(args[1]));
      case 'split':
        if (args.isEmpty || args[0] == null || _toStr(args[0]).isEmpty) {
          return s.split('');
        }
        return s.split(_toStr(args[0]));
      case 'startsWith':
        return s.startsWith(args.isEmpty ? '' : _toStr(args[0]));
      case 'endsWith':
        return s.endsWith(args.isEmpty ? '' : _toStr(args[0]));
      case 'includes':
        return s.contains(args.isEmpty ? '' : _toStr(args[0]));
      case 'toString':
      case 'valueOf':
        return s;
      case 'reverse':
        if (target is List) return target.reversed.toList();
        return s.split('').reversed.toList();
      case 'join':
        if (target is List) {
          return target.map(_toStr).join(args.isEmpty ? ',' : _toStr(args[0]));
        }
        return s;
      case 'push':
        if (target is List) {
          target.addAll(args);
          return target.length;
        }
        return 0;
      case 'pop':
        if (target is List && target.isNotEmpty) return target.removeLast();
        return null;
      case 'shift':
        if (target is List && target.isNotEmpty) return target.removeAt(0);
        return null;
      case 'unshift':
        if (target is List) {
          target.insertAll(0, args);
          return target.length;
        }
        return 0;
      case 'padStart':
        final width = argInt(0);
        final pad = args.length > 1 ? _toStr(args[1]) : ' ';
        if (pad.isEmpty || s.length >= width) return s;
        return s.padLeft(width, pad[0]);
      case 'padEnd':
        final width = argInt(0);
        final pad = args.length > 1 ? _toStr(args[1]) : ' ';
        if (pad.isEmpty || s.length >= width) return s;
        return s.padRight(width, pad[0]);
    }
    return null;
  }

  Object? _callGlobal(String name, List<Object?> args) {
    switch (name) {
      case 'parseInt':
        final raw = args.isEmpty ? '' : _toStr(args[0]).trim();
        final radix = args.length > 1 ? _toNum(args[1]).toInt() : 10;
        return int.tryParse(raw, radix: radix == 0 ? 10 : radix) ??
            double.tryParse(raw)?.toInt() ??
            0;
      case 'parseFloat':
        return double.tryParse(args.isEmpty ? '' : _toStr(args[0])) ?? 0;
      case 'Number':
        return _toNum(args.isEmpty ? null : args[0]);
      case 'String':
        return _toStr(args.isEmpty ? null : args[0]);
      case 'Boolean':
        return _truthy(args.isEmpty ? null : args[0]);
      case 'decodeURIComponent':
      case 'unescape':
        return _safeUriDecode(args.isEmpty ? '' : _toStr(args[0]));
      case 'encodeURIComponent':
      case 'escape':
        return Uri.encodeComponent(args.isEmpty ? '' : _toStr(args[0]));
      case 'atob':
        return _base64Decode(args.isEmpty ? '' : _toStr(args[0]));
      case 'btoa':
        return base64Encode(utf8.encode(args.isEmpty ? '' : _toStr(args[0])));
      case 'isNaN':
        return num.tryParse(args.isEmpty ? '' : _toStr(args[0])) == null;
      case 'String.fromCharCode':
      case 'String.fromCodePoint':
        return String.fromCharCodes(args.map((a) => _toNum(a).toInt()));
      case 'Math.floor':
        return _toNum(args.isEmpty ? 0 : args[0]).floor();
      case 'Math.ceil':
        return _toNum(args.isEmpty ? 0 : args[0]).ceil();
      case 'Math.round':
        return _toNum(args.isEmpty ? 0 : args[0]).round();
      case 'Math.abs':
        return _toNum(args.isEmpty ? 0 : args[0]).abs();
      case 'Math.min':
        return args.map(_toNum).reduce((a, b) => a < b ? a : b);
      case 'Math.max':
        return args.map(_toNum).reduce((a, b) => a > b ? a : b);
    }
    return null;
  }

  static String _base64Decode(String input) {
    var s = input.trim().replaceAll('-', '+').replaceAll('_', '/');
    while (s.length % 4 != 0) {
      s += '=';
    }
    try {
      return utf8.decode(const Base64Decoder().convert(s), allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  static String _safeUriDecode(String s) {
    try {
      return Uri.decodeComponent(s);
    } catch (_) {
      return s;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3. Orquestador de desofuscación
// ─────────────────────────────────────────────────────────────────────────────

class UnpackedScripts {
  const UnpackedScripts({
    required this.combined,
    required this.urls,
    required this.packedLayers,
  });

  final String combined;
  final Set<String> urls;
  final int packedLayers;
}

class JsObfuscation {
  JsObfuscation._();

  static final RegExp _scriptBlock = RegExp(
    r'<script\b[^>]*>([\s\S]*?)</script>',
    caseSensitive: false,
  );

  static final RegExp _mediaUrl = RegExp(
    r'''(?:https?:)?//[^\s"'<>\\]+?\.(?:m3u8|mp4|mpd|m4s|ts)(?:\?[^\s"'<>\\]*)?''',
    caseSensitive: false,
  );

  static final RegExp _relativeMedia = RegExp(
    r'''["'](/(?:[^\s"'<>\\]*?)(?:get_video|stream|playlist|manifest|master|index)[^\s"'<>\\]*)["']''',
    caseSensitive: false,
  );

  /// Asignaciones del tipo `obj.innerHTML = 'a' + ('b').substring(2)`.
  static final RegExp _assignment = RegExp(
    r'''(?:innerHTML|outerHTML|src|href|url|file|link|source|stream)\s*=\s*([^;\n]{4,600});''',
    caseSensitive: false,
  );

  /// Concatenación con recorte: `'…' + ('…').substring(n[, m])`.
  static final RegExp _concatSlice = RegExp(
    r"""(['"])((?:\\.|(?!\1)[\s\S])*?)\1\s*\+\s*\(?\s*(['"])((?:\\.|(?!\3)[\s\S])*?)\3\s*\)?\s*\.\s*(?:substring|substr|slice)\s*\(\s*(\d+)\s*(?:,\s*(\d+)\s*)?\)""",
  );

  /// Procesa un HTML completo: extrae scripts, desempaqueta y devuelve el
  /// código normalizado junto con todas las URLs de medios detectadas.
  static UnpackedScripts processHtml(String html) {
    final normalized = JsPacker.normalizeEscapes(html);
    final buffer = StringBuffer();
    var layers = 0;

    final inline = <String>[];
    for (final m in _scriptBlock.allMatches(normalized)) {
      final body = m.group(1);
      if (body != null && body.trim().isNotEmpty) inline.add(body);
    }
    // Los scripts con src se descargan aparte en el resolver de hosts.
    for (final script in inline) {
      final unpacked = JsPacker.unpack(script);
      layers += unpacked.layers;
      buffer
        ..writeln(unpacked.code)
        ..writeln(';');
    }
    // También procesamos el documento completo: hay sitios que inyectan el
    // packer fuera de <script> (atributos onload, JSON embebido…).
    final whole = JsPacker.unpack(normalized);
    layers += whole.layers;
    buffer.writeln(whole.code);

    final combined = buffer.toString();
    return UnpackedScripts(
      combined: combined,
      urls: extractUrls(combined),
      packedLayers: layers,
    );
  }

  /// Extrae URLs absolutas y relativas candidatas del código.
  static Set<String> extractUrls(String code) {
    final out = <String>{};
    for (final m in _mediaUrl.allMatches(code)) {
      out.add(_cleanUrl(m.group(0)!));
    }
    for (final m in _relativeMedia.allMatches(code)) {
      out.add(m.group(1)!);
    }
    out.addAll(assembleConcatenated(code));
    return out;
  }

  /// Ensambla todos los patrones `'a' + ('b').substring(n)` del código.
  static Set<String> assembleConcatenated(String code) {
    final out = <String>{};
    for (final m in _concatSlice.allMatches(code)) {
      final head = JsPacker.unescapeJsString(m.group(2)!);
      final tail = JsPacker.unescapeJsString(m.group(4)!);
      final start = int.tryParse(m.group(5)!) ?? 0;
      final end = m.group(6) == null ? null : int.tryParse(m.group(6)!);
      final candidate = head + _slice(tail, start, end);
      if (_looksLikeStream(candidate)) out.add(_cleanUrl(candidate));
    }
    return out;
  }

  /// Evalúa asignaciones de expresiones complejas usando variables conocidas.
  static Set<String> evaluateAssignments(
    String code, {
    Map<String, Object?> variables = const {},
  }) {
    final out = <String>{};
    for (final m in _assignment.allMatches(code)) {
      final expr = m.group(1)!.trim();
      if (!expr.contains('+') && !expr.contains('(')) continue;
      final value = JsExpression.tryEvaluate(expr, variables: variables);
      if (value is String && _looksLikeStream(value)) {
        out.add(_cleanUrl(value));
      }
    }
    return out;
  }

  /// Extrae variables simples (`var host = "https://…"`) para alimentar al
  /// evaluador de expresiones.
  static Map<String, Object?> collectVariables(String code) {
    final vars = <String, Object?>{};
    final re = RegExp(
      r'''(?:var|let|const)\s+([A-Za-z_$][\w$]*)\s*=\s*('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\d+|true|false)''',
    );
    for (final m in re.allMatches(code)) {
      final name = m.group(1)!;
      final raw = m.group(2)!;
      if (raw.startsWith("'") || raw.startsWith('"')) {
        vars[name] = JsPacker.unescapeJsString(raw.substring(1, raw.length - 1));
      } else if (raw == 'true' || raw == 'false') {
        vars[name] = raw == 'true';
      } else {
        vars[name] = num.tryParse(raw);
      }
    }
    return vars;
  }

  /// Devuelve todas las URLs de medios de un documento, combinando
  /// desempaquetado, ensamblado de concatenaciones y evaluación de variables.
  static Set<String> extractAllMediaUrls(String html) {
    final processed = processHtml(html);
    final vars = collectVariables(processed.combined);
    return <String>{
      ...processed.urls,
      ...evaluateAssignments(processed.combined, variables: vars),
    };
  }

  static String _cleanUrl(String url) {
    var u = url.trim();
    if (u.startsWith('//')) u = 'https:$u';
    u = u.replaceAll(r'\/', '/');
    u = u.replaceAll('&amp;', '&');
    return u;
  }

  static bool _looksLikeStream(String s) {
    final t = s.toLowerCase();
    return t.contains('.m3u8') ||
        t.contains('.mp4') ||
        t.contains('.mpd') ||
        t.contains('get_video') ||
        t.contains('/stream') ||
        t.contains('playlist') ||
        t.contains('manifest');
  }

  static String _slice(String s, int start, int? end) {
    final a = start.clamp(0, s.length);
    final b = (end ?? s.length).clamp(a, s.length);
    return s.substring(a, b);
  }
}
