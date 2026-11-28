// OXYY — Estado del shell: pestaña activa y colapso de la nav flotante.
import 'package:flutter/cupertino.dart';

class ShellState extends ChangeNotifier {
  ShellState({this.index = 0});

  int index;

  /// `true` cuando la nav está compacta (sólo icono activo + avatar).
  bool collapsed = false;

  /// Última dirección de scroll: 1 abajo, -1 arriba.
  int direction = 0;

  double _accum = 0;

  void select(int i) {
    if (i == index) return;
    index = i;
    notifyListeners();
  }

  /// Alimenta el estado con el delta de scroll. Se colapsa tras ~40 px hacia
  /// abajo y se expande en cuanto el usuario sube.
  void onScrollDelta(double delta) {
    if (delta == 0) return;
    final dir = delta > 0 ? 1 : -1;
    if (dir != direction) {
      direction = dir;
      _accum = 0;
    }
    _accum += delta.abs();
    if (dir > 0 && !collapsed && _accum > 40) {
      collapsed = true;
      notifyListeners();
    } else if (dir < 0 && collapsed && _accum > 24) {
      collapsed = false;
      notifyListeners();
    }
  }

  /// Fuerza la expansión (p. ej. al cambiar de pestaña).
  void expand() {
    _accum = 0;
    direction = -1;
    if (!collapsed) return;
    collapsed = false;
    notifyListeners();
  }
}

class ShellScope extends InheritedNotifier<ShellState> {
  const ShellScope({super.key, required ShellState state, required super.child})
      : super(notifier: state);

  static ShellState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>()!.notifier!;

  static ShellState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>()?.notifier;
}
