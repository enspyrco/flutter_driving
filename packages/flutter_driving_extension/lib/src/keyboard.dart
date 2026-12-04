import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driving_api/flutter_driving_api.dart';

import 'pointer_injector.dart';

/// Presses key combos through the door the engine's own key events come in
/// by, [ui.PlatformDispatcher.onKeyData]. The framework passes a synthesized
/// event straight on to [HardwareKeyboard] (which tracks what is held) and
/// to the focus tree, where `Shortcuts` and `Focus.onKeyEvent` see it.
class Keyboard {
  Keyboard({
    this._now = monotonicNow,
    this._delay = realDelay,
    bool Function(ui.KeyData)? send,
  }) : _sendToEngineDoor = send ?? _engineDoor;

  final Duration Function() _now;
  final Future<void> Function(Duration) _delay;
  final bool Function(ui.KeyData) _sendToEngineDoor;

  static bool _engineDoor(ui.KeyData data) =>
      WidgetsBinding.instance.platformDispatcher.onKeyData?.call(data) ?? false;

  /// Presses each modifier, then the key, then releases them in reverse.
  Future<void> press(KeyCombo combo) async {
    final keys = [
      for (final modifier in ComboModifier.values)
        if (combo.modifiers.contains(modifier)) _modifierKey(modifier),
      _comboKey(combo.key),
    ];
    final typesCharacter =
        !combo.modifiers.contains(ComboModifier.meta) &&
        !combo.modifiers.contains(ComboModifier.control);
    for (final (index, key) in keys.indexed) {
      final isLast = index == keys.length - 1;
      _send(
        ui.KeyEventType.down,
        key,
        isLast && typesCharacter ? _character(combo) : null,
      );
    }
    await _delay(const Duration(milliseconds: 30));
    for (final key in keys.reversed) {
      _send(ui.KeyEventType.up, key, null);
    }
  }

  void _send(ui.KeyEventType type, _Key key, String? character) =>
      _sendToEngineDoor(
        ui.KeyData(
          timeStamp: _now(),
          type: type,
          physical: key.physical.usbHidUsage,
          logical: key.logical.keyId,
          character: character,
          synthesized: true,
        ),
      );
}

typedef _Key = ({PhysicalKeyboardKey physical, LogicalKeyboardKey logical});

_Key _modifierKey(ComboModifier modifier) => switch (modifier) {
  ComboModifier.meta => (
    physical: PhysicalKeyboardKey.metaLeft,
    logical: LogicalKeyboardKey.metaLeft,
  ),
  ComboModifier.control => (
    physical: PhysicalKeyboardKey.controlLeft,
    logical: LogicalKeyboardKey.controlLeft,
  ),
  ComboModifier.alt => (
    physical: PhysicalKeyboardKey.altLeft,
    logical: LogicalKeyboardKey.altLeft,
  ),
  ComboModifier.shift => (
    physical: PhysicalKeyboardKey.shiftLeft,
    logical: LogicalKeyboardKey.shiftLeft,
  ),
};

_Key _comboKey(ComboKey key) => switch (key) {
  NamedKey(:final key) => _specialKey(key),
  CharacterKey(:final character) => _characterKey(character),
};

String? _character(KeyCombo combo) => switch (combo.key) {
  CharacterKey(:final character) =>
    combo.modifiers.contains(ComboModifier.shift)
        ? character.toUpperCase()
        : character,
  NamedKey(key: SpecialKey.space) => ' ',
  NamedKey(key: SpecialKey.enter) => '\r',
  NamedKey(key: SpecialKey.tab) => '\t',
  NamedKey() => null,
};

const _letters = [
  PhysicalKeyboardKey.keyA,
  PhysicalKeyboardKey.keyB,
  PhysicalKeyboardKey.keyC,
  PhysicalKeyboardKey.keyD,
  PhysicalKeyboardKey.keyE,
  PhysicalKeyboardKey.keyF,
  PhysicalKeyboardKey.keyG,
  PhysicalKeyboardKey.keyH,
  PhysicalKeyboardKey.keyI,
  PhysicalKeyboardKey.keyJ,
  PhysicalKeyboardKey.keyK,
  PhysicalKeyboardKey.keyL,
  PhysicalKeyboardKey.keyM,
  PhysicalKeyboardKey.keyN,
  PhysicalKeyboardKey.keyO,
  PhysicalKeyboardKey.keyP,
  PhysicalKeyboardKey.keyQ,
  PhysicalKeyboardKey.keyR,
  PhysicalKeyboardKey.keyS,
  PhysicalKeyboardKey.keyT,
  PhysicalKeyboardKey.keyU,
  PhysicalKeyboardKey.keyV,
  PhysicalKeyboardKey.keyW,
  PhysicalKeyboardKey.keyX,
  PhysicalKeyboardKey.keyY,
  PhysicalKeyboardKey.keyZ,
];

const _digits = [
  PhysicalKeyboardKey.digit0,
  PhysicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9,
];

const _punctuation = {
  '-': PhysicalKeyboardKey.minus,
  '=': PhysicalKeyboardKey.equal,
  '[': PhysicalKeyboardKey.bracketLeft,
  ']': PhysicalKeyboardKey.bracketRight,
  r'\': PhysicalKeyboardKey.backslash,
  ';': PhysicalKeyboardKey.semicolon,
  "'": PhysicalKeyboardKey.quote,
  '`': PhysicalKeyboardKey.backquote,
  ',': PhysicalKeyboardKey.comma,
  '.': PhysicalKeyboardKey.period,
  '/': PhysicalKeyboardKey.slash,
};

/// A character key: logical keys for printable characters are their code
/// point. Characters with no key of their own on a US layout get a physical
/// key in a private range, so pressed-key tracking still pairs down with up.
_Key _characterKey(String character) {
  final code = character.runes.single;
  final physical = switch (code) {
    >= 0x61 && <= 0x7a => _letters[code - 0x61],
    >= 0x30 && <= 0x39 => _digits[code - 0x30],
    _ => _punctuation[character] ?? PhysicalKeyboardKey(0x1f00000000 + code),
  };
  return (physical: physical, logical: LogicalKeyboardKey(code));
}

_Key _specialKey(SpecialKey key) => switch (key) {
  SpecialKey.enter => (
    physical: PhysicalKeyboardKey.enter,
    logical: LogicalKeyboardKey.enter,
  ),
  SpecialKey.escape => (
    physical: PhysicalKeyboardKey.escape,
    logical: LogicalKeyboardKey.escape,
  ),
  SpecialKey.tab => (
    physical: PhysicalKeyboardKey.tab,
    logical: LogicalKeyboardKey.tab,
  ),
  SpecialKey.backspace => (
    physical: PhysicalKeyboardKey.backspace,
    logical: LogicalKeyboardKey.backspace,
  ),
  SpecialKey.delete => (
    physical: PhysicalKeyboardKey.delete,
    logical: LogicalKeyboardKey.delete,
  ),
  SpecialKey.space => (
    physical: PhysicalKeyboardKey.space,
    logical: LogicalKeyboardKey.space,
  ),
  SpecialKey.arrowUp => (
    physical: PhysicalKeyboardKey.arrowUp,
    logical: LogicalKeyboardKey.arrowUp,
  ),
  SpecialKey.arrowDown => (
    physical: PhysicalKeyboardKey.arrowDown,
    logical: LogicalKeyboardKey.arrowDown,
  ),
  SpecialKey.arrowLeft => (
    physical: PhysicalKeyboardKey.arrowLeft,
    logical: LogicalKeyboardKey.arrowLeft,
  ),
  SpecialKey.arrowRight => (
    physical: PhysicalKeyboardKey.arrowRight,
    logical: LogicalKeyboardKey.arrowRight,
  ),
  SpecialKey.home => (
    physical: PhysicalKeyboardKey.home,
    logical: LogicalKeyboardKey.home,
  ),
  SpecialKey.end => (
    physical: PhysicalKeyboardKey.end,
    logical: LogicalKeyboardKey.end,
  ),
  SpecialKey.pageUp => (
    physical: PhysicalKeyboardKey.pageUp,
    logical: LogicalKeyboardKey.pageUp,
  ),
  SpecialKey.pageDown => (
    physical: PhysicalKeyboardKey.pageDown,
    logical: LogicalKeyboardKey.pageDown,
  ),
  SpecialKey.f1 => (
    physical: PhysicalKeyboardKey.f1,
    logical: LogicalKeyboardKey.f1,
  ),
  SpecialKey.f2 => (
    physical: PhysicalKeyboardKey.f2,
    logical: LogicalKeyboardKey.f2,
  ),
  SpecialKey.f3 => (
    physical: PhysicalKeyboardKey.f3,
    logical: LogicalKeyboardKey.f3,
  ),
  SpecialKey.f4 => (
    physical: PhysicalKeyboardKey.f4,
    logical: LogicalKeyboardKey.f4,
  ),
  SpecialKey.f5 => (
    physical: PhysicalKeyboardKey.f5,
    logical: LogicalKeyboardKey.f5,
  ),
  SpecialKey.f6 => (
    physical: PhysicalKeyboardKey.f6,
    logical: LogicalKeyboardKey.f6,
  ),
  SpecialKey.f7 => (
    physical: PhysicalKeyboardKey.f7,
    logical: LogicalKeyboardKey.f7,
  ),
  SpecialKey.f8 => (
    physical: PhysicalKeyboardKey.f8,
    logical: LogicalKeyboardKey.f8,
  ),
  SpecialKey.f9 => (
    physical: PhysicalKeyboardKey.f9,
    logical: LogicalKeyboardKey.f9,
  ),
  SpecialKey.f10 => (
    physical: PhysicalKeyboardKey.f10,
    logical: LogicalKeyboardKey.f10,
  ),
  SpecialKey.f11 => (
    physical: PhysicalKeyboardKey.f11,
    logical: LogicalKeyboardKey.f11,
  ),
  SpecialKey.f12 => (
    physical: PhysicalKeyboardKey.f12,
    logical: LogicalKeyboardKey.f12,
  ),
};

/// Text typed into whatever text field has focus.
class TextTyper {
  /// The focused field, or null when no text field has focus.
  EditableTextState? focusedField() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return null;
    if (context case StatefulElement(state: final EditableTextState state)) {
      return state;
    }
    return context.findAncestorStateOfType<EditableTextState>();
  }

  /// Puts [text] in place of the field's selection, or of all its text when
  /// [replace], as typing would, and sends its action when [submit].
  String type(
    EditableTextState field,
    String text, {
    required bool replace,
    required bool submit,
  }) {
    final value = field.textEditingValue;
    final updated = replace
        ? TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          )
        : value.replaced(
            value.selection.isValid
                ? value.selection
                : TextRange.collapsed(value.text.length),
            text,
          );
    field.userUpdateTextEditingValue(updated, SelectionChangedCause.keyboard);
    if (submit) {
      field.performAction(field.widget.textInputAction ?? TextInputAction.done);
    }
    return 'typed ${text.length} characters; the field now reads '
        '"${field.textEditingValue.text}"';
  }
}
