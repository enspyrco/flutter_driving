/// What a semantics node is.
enum NodeRole {
  button,
  link,
  textField,
  header,
  image,
  slider,
  checkbox,
  radio,
  toggle,
  tab,
  menuItem,
  liveRegion,
  scrollable,
}

/// What is true of a semantics node now.
enum NodeState {
  checked,
  mixed,
  on,
  selected,
  focused,
  disabled,
  expanded,
  collapsed,
  obscured,
  readOnly,
  multiline,
  hidden,
}

/// The one of [values] named [name], or null.
T? byName<T extends Enum>(List<T> values, String name) =>
    values.where((v) => v.name == name).firstOrNull;
