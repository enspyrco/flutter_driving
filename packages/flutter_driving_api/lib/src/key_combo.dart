/// A modifier held while a key is pressed.
enum ComboModifier { meta, control, alt, shift }

/// A key with a name rather than a character.
enum SpecialKey {
  enter,
  escape,
  tab,
  backspace,
  delete,
  space,
  arrowUp,
  arrowDown,
  arrowLeft,
  arrowRight,
  home,
  end,
  pageUp,
  pageDown,
  f1,
  f2,
  f3,
  f4,
  f5,
  f6,
  f7,
  f8,
  f9,
  f10,
  f11,
  f12,
}

/// The key a combo presses after its modifiers.
sealed class ComboKey {
  const ComboKey();
}

/// A key that types one character, such as `f` or `/`.
final class CharacterKey extends ComboKey {
  const CharacterKey._(this.character);

  /// The key for [character], which is one character and not a space.
  static CharacterKey? parse(String character) =>
      character.runes.length == 1 && character.trim().isNotEmpty
      ? CharacterKey._(character.toLowerCase())
      : null;

  final String character;

  @override
  bool operator ==(Object other) =>
      other is CharacterKey && other.character == character;

  @override
  int get hashCode => character.hashCode;

  @override
  String toString() => character;
}

/// A [SpecialKey] as the key of a combo.
final class NamedKey extends ComboKey {
  const NamedKey(this.key);

  final SpecialKey key;

  @override
  bool operator ==(Object other) => other is NamedKey && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => key.name;
}

/// Modifiers held while one key is pressed, written `meta+shift+f`.
final class KeyCombo {
  const KeyCombo._(this.modifiers, this.key);

  factory KeyCombo.of(
    ComboKey key, [
    Set<ComboModifier> modifiers = const {},
  ]) => KeyCombo._(Set.unmodifiable(modifiers), key);

  /// The combo [text] spells, `+`-separated with the key last, or null.
  ///
  /// Modifier aliases: `cmd` for meta, `ctrl` for control, `option` and `opt`
  /// for alt. Named keys are case-insensitive: `Enter`, `arrowLeft`, `esc`.
  static KeyCombo? parse(String text) {
    final parts = text.split('+');
    if (parts.any((p) => p.isEmpty)) {
      // `meta++` presses plus.
      if (text.endsWith('++')) {
        parts
          ..removeWhere((p) => p.isEmpty)
          ..add('+');
      } else {
        return null;
      }
    }
    final modifiers = <ComboModifier>{};
    for (final part in parts.take(parts.length - 1)) {
      final modifier = _modifier(part.toLowerCase());
      if (modifier == null || !modifiers.add(modifier)) return null;
    }
    final key = _key(parts.last);
    return key == null ? null : KeyCombo._(Set.unmodifiable(modifiers), key);
  }

  final Set<ComboModifier> modifiers;
  final ComboKey key;

  static const _modifierNames = {
    'meta': ComboModifier.meta,
    'cmd': ComboModifier.meta,
    'command': ComboModifier.meta,
    'super': ComboModifier.meta,
    'control': ComboModifier.control,
    'ctrl': ComboModifier.control,
    'alt': ComboModifier.alt,
    'option': ComboModifier.alt,
    'opt': ComboModifier.alt,
    'shift': ComboModifier.shift,
  };

  static const _specialKeyAliases = {
    'esc': SpecialKey.escape,
    'return': SpecialKey.enter,
    'up': SpecialKey.arrowUp,
    'down': SpecialKey.arrowDown,
    'left': SpecialKey.arrowLeft,
    'right': SpecialKey.arrowRight,
  };

  static ComboModifier? _modifier(String name) => _modifierNames[name];

  static ComboKey? _key(String name) {
    final lower = name.toLowerCase();
    for (final key in SpecialKey.values) {
      if (key.name.toLowerCase() == lower) return NamedKey(key);
    }
    if (_specialKeyAliases[lower] case final SpecialKey key) {
      return NamedKey(key);
    }
    return CharacterKey.parse(name);
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key == key &&
      other.modifiers.length == modifiers.length &&
      other.modifiers.containsAll(modifiers);

  @override
  int get hashCode => Object.hash(key, Object.hashAllUnordered(modifiers));

  @override
  String toString() => [
    for (final m in ComboModifier.values)
      if (modifiers.contains(m)) m.name,
    key.toString(),
  ].join('+');
}
