//! Input state shared by the platform layer and Luau API.
//!
//! Mouse and touch are unified as pointers (mouse id 0, touch ids 1+). Keys
//! combine physical input with virtual keys injected by Lua touch controls.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Down,
    Move,
    Up,
    Cancel,
}

impl Phase {
    pub fn as_str(self) -> &'static str {
        match self {
            Phase::Down => "down",
            Phase::Move => "move",
            Phase::Up => "up",
            Phase::Cancel => "cancel",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Pointer {
    pub id: u64,
    pub x: f32,
    pub y: f32,
    /// Normalized contact pressure (0..1). Mouse pointers use 1.
    pub pressure: f32,
}

#[derive(Clone, Copy, Debug)]
pub enum InputEvent {
    Pointer { phase: Phase, id: u64, x: f32, y: f32 },
    Key { name: &'static str, down: bool },
}

#[derive(Default, Debug)]
pub struct InputState {
    pub pointers: Vec<Pointer>,
    /// Most recent pointer-down this frame, kept for backwards compatibility.
    pub pressed_pointer: Option<Pointer>,
    /// Every pointer-down edge this frame (important for simultaneous touches).
    pub pressed_pointers: Vec<Pointer>,
    /// Every pointer-up/cancel edge this frame.
    pub released_pointers: Vec<Pointer>,
    /// Combined physical + virtual key state.
    pub keys: Vec<&'static str>,
    physical_keys: Vec<&'static str>,
    virtual_keys: Vec<&'static str>,
    pub keys_pressed: Vec<&'static str>,
    pub keys_released: Vec<&'static str>,
    pub events: Vec<InputEvent>,
    /// Last known mouse position (game coordinates), even when no button is down.
    pub mouse: (f32, f32),
    /// Scroll accumulated this frame.
    pub wheel: (f32, f32),
    /// Whether the native text input method should be shown/receive IME events.
    pub text_active: bool,
    /// Committed text collected by the native input method.
    pub text_value: String,
    /// Current IME composition/pre-edit text, not yet committed.
    pub text_preedit: String,
}

impl InputState {
    pub fn pointer_event(&mut self, phase: Phase, id: u64, x: f32, y: f32) {
        self.pointer_event_with_pressure(phase, id, x, y, 1.0);
    }

    pub fn pointer_event_with_pressure(&mut self, phase: Phase, id: u64, x: f32, y: f32, pressure: f32) {
        let p = Pointer { id, x, y, pressure: pressure.clamp(0.0, 1.0) };
        match phase {
            Phase::Down => {
                let is_new = !self.pointers.iter().any(|p| p.id == id);
                match self.pointers.iter_mut().find(|p| p.id == id) {
                    Some(slot) => *slot = p,
                    None => self.pointers.push(p),
                }
                self.pressed_pointer = Some(p);
                if is_new {
                    self.pressed_pointers.push(p);
                }
            }
            Phase::Move => {
                if let Some(slot) = self.pointers.iter_mut().find(|p| p.id == id) {
                    *slot = p;
                } else {
                    // Moves for pointers that are not down (hover) are ignored.
                    return;
                }
            }
            Phase::Up | Phase::Cancel => {
                if let Some(old) = self.pointers.iter().find(|p| p.id == id).copied() {
                    self.released_pointers.push(Pointer { pressure: old.pressure, ..p });
                }
                self.pointers.retain(|p| p.id != id);
            }
        }
        self.events.push(InputEvent::Pointer { phase, id, x, y });
    }

    /// Updates the physical-key source. A key is released only when neither
    /// the physical keyboard nor a virtual control still holds it.
    pub fn key_event(&mut self, name: &'static str, down: bool) {
        self.key_source_event(name, down, false);
    }

    /// Updates the Lua/mobile virtual-key source. Returns false for unknown names.
    pub fn virtual_key_event(&mut self, name: &str, down: bool) -> bool {
        let Some(name) = key_name(name) else { return false };
        self.key_source_event(name, down, true);
        true
    }

    fn key_source_event(&mut self, name: &'static str, down: bool, virtual_source: bool) {
        let was_held = self.key_held(name);
        let source = if virtual_source { &mut self.virtual_keys } else { &mut self.physical_keys };
        if down {
            if !source.contains(&name) {
                source.push(name);
            }
        } else {
            source.retain(|key| *key != name);
        }
        let is_held = self.physical_keys.contains(&name) || self.virtual_keys.contains(&name);
        if was_held == is_held {
            return;
        }
        if is_held {
            self.keys.push(name);
            self.keys_pressed.push(name);
        } else {
            self.keys.retain(|key| *key != name);
            self.keys_released.push(name);
        }
        self.events.push(InputEvent::Key { name, down: is_held });
    }

    /// Release all currently held inputs. Called on focus loss so a key or
    /// touch cannot remain stuck when the app is backgrounded.
    pub fn release_all(&mut self) {
        let pointers = self.pointers.clone();
        for p in pointers {
            self.pointer_event(Phase::Cancel, p.id, p.x, p.y);
        }
        let keys = self.keys.clone();
        self.physical_keys.clear();
        self.virtual_keys.clear();
        self.keys.clear();
        for name in keys {
            self.keys_released.push(name);
            self.events.push(InputEvent::Key { name, down: false });
        }
    }

    pub fn start_text_input(&mut self, initial: &str) {
        self.text_value.clear();
        self.text_value.push_str(initial);
        self.text_preedit.clear();
        self.text_active = true;
    }

    pub fn stop_text_input(&mut self) {
        self.text_active = false;
        self.text_preedit.clear();
    }

    pub fn commit_text(&mut self, text: &str) {
        if self.text_active {
            self.text_value.push_str(text);
            self.text_preedit.clear();
        }
    }

    pub fn set_text_preedit(&mut self, text: &str) {
        if self.text_active {
            self.text_preedit.clear();
            self.text_preedit.push_str(text);
        }
    }

    pub fn set_text_value(&mut self, value: &str) {
        self.text_value.clear();
        self.text_value.push_str(value);
        self.text_preedit.clear();
    }

    pub fn text_backspace(&mut self) {
        self.text_value.pop();
    }

    /// Clears per-frame edge state. Called by the engine at the end of a frame.
    pub fn end_frame(&mut self) {
        self.pressed_pointer = None;
        self.pressed_pointers.clear();
        self.released_pointers.clear();
        self.keys_pressed.clear();
        self.keys_released.clear();
        self.wheel = (0.0, 0.0);
    }

    pub fn key_held(&self, name: &str) -> bool {
        self.keys.iter().any(|k| *k == name)
    }

    pub fn key_just_pressed(&self, name: &str) -> bool {
        self.keys_pressed.iter().any(|k| *k == name)
    }

    pub fn key_just_released(&self, name: &str) -> bool {
        self.keys_released.iter().any(|k| *k == name)
    }

    pub fn pointer_just_pressed(&self, id: u64) -> bool {
        self.pressed_pointers.iter().any(|p| p.id == id)
    }

    pub fn pointer_just_released(&self, id: u64) -> bool {
        self.released_pointers.iter().any(|p| p.id == id)
    }

    pub fn release_virtual_keys(&mut self) {
        let keys = self.virtual_keys.clone();
        for name in keys {
            self.key_source_event(name, false, true);
        }
    }
}

/// Canonical, platform-independent key names accepted by `input.virtual_key`.
pub fn key_name(name: &str) -> Option<&'static str> {
    match name {
        "a" => Some("a"), "b" => Some("b"), "c" => Some("c"), "d" => Some("d"),
        "e" => Some("e"), "f" => Some("f"), "g" => Some("g"), "h" => Some("h"),
        "i" => Some("i"), "j" => Some("j"), "k" => Some("k"), "l" => Some("l"),
        "m" => Some("m"), "n" => Some("n"), "o" => Some("o"), "p" => Some("p"),
        "q" => Some("q"), "r" => Some("r"), "s" => Some("s"), "t" => Some("t"),
        "u" => Some("u"), "v" => Some("v"), "w" => Some("w"), "x" => Some("x"),
        "y" => Some("y"), "z" => Some("z"),
        "0" => Some("0"), "1" => Some("1"), "2" => Some("2"), "3" => Some("3"),
        "4" => Some("4"), "5" => Some("5"), "6" => Some("6"), "7" => Some("7"),
        "8" => Some("8"), "9" => Some("9"),
        "left" | "arrowleft" => Some("left"), "right" | "arrowright" => Some("right"),
        "up" | "arrowup" => Some("up"), "down" | "arrowdown" => Some("down"),
        "space" | " " => Some("space"), "enter" | "return" => Some("enter"),
        "escape" | "esc" => Some("escape"), "tab" => Some("tab"),
        "backspace" => Some("backspace"), "shift" => Some("shift"),
        "ctrl" | "control" => Some("ctrl"), "alt" => Some("alt"),
        "home" => Some("home"), "end" => Some("end"),
        "pageup" | "page_up" => Some("pageup"), "pagedown" | "page_down" => Some("pagedown"),
        "insert" => Some("insert"), "delete" => Some("delete"),
        "f1" => Some("f1"), "f2" => Some("f2"), "f3" => Some("f3"), "f4" => Some("f4"),
        "f5" => Some("f5"), "f6" => Some("f6"), "f7" => Some("f7"), "f8" => Some("f8"),
        "f9" => Some("f9"), "f10" => Some("f10"), "f11" => Some("f11"), "f12" => Some("f12"),
        "-" | "minus" => Some("minus"), "=" | "equal" => Some("equal"),
        "[" | "bracketleft" => Some("bracketleft"), "]" | "bracketright" => Some("bracketright"),
        ";" | "semicolon" => Some("semicolon"), "'" | "apostrophe" => Some("apostrophe"),
        "," | "comma" => Some("comma"), "." | "period" => Some("period"),
        "/" | "slash" => Some("slash"), "\\" | "backslash" => Some("backslash"),
        "`" | "backquote" => Some("backquote"),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pointer_lifecycle_and_edges() {
        let mut i = InputState::default();
        i.pointer_event(Phase::Move, 1, 5.0, 5.0); // hover ignored
        assert!(i.events.is_empty());
        i.pointer_event(Phase::Down, 1, 10.0, 20.0);
        i.pointer_event(Phase::Down, 2, 30.0, 40.0);
        i.pointer_event_with_pressure(Phase::Move, 1, 11.0, 21.0, 0.4);
        assert_eq!(i.pointers.len(), 2);
        assert_eq!(i.pointers[0].x, 11.0);
        assert_eq!(i.pointers[0].pressure, 0.4);
        assert!(i.pressed_pointer.is_some());
        assert_eq!(i.pressed_pointers.len(), 2);
        i.end_frame();
        assert!(i.pressed_pointer.is_none());
        i.pointer_event(Phase::Up, 1, 11.0, 21.0);
        assert!(i.pointer_just_released(1));
        assert_eq!(i.released_pointers[0].x, 11.0);
        assert_eq!(i.pointers.len(), 1);
    }

    #[test]
    fn physical_and_virtual_keys_share_edges_without_sticking() {
        let mut i = InputState::default();
        i.key_event("a", true);
        assert!(i.virtual_key_event("a", true));
        assert_eq!(i.events.len(), 1);
        i.key_event("a", false);
        assert!(i.key_held("a"));
        assert!(!i.key_just_released("a"));
        i.virtual_key_event("a", false);
        assert!(!i.key_held("a") && i.key_just_released("a"));
        assert!(!i.virtual_key_event("not-a-key", true));
    }

    #[test]
    fn text_input_collects_unicode_and_backspaces_a_character() {
        let mut i = InputState::default();
        i.start_text_input("hi");
        i.set_text_preedit("é");
        i.commit_text("é🙂");
        assert_eq!(i.text_value, "hié🙂");
        assert!(i.text_preedit.is_empty());
        i.text_backspace();
        assert_eq!(i.text_value, "hié");
        i.stop_text_input();
        i.commit_text("ignored");
        assert_eq!(i.text_value, "hié");
    }

    #[test]
    fn release_all_cancels_touches_and_keys() {
        let mut i = InputState::default();
        i.pointer_event(Phase::Down, 4, 1.0, 2.0);
        i.key_event("space", true);
        i.virtual_key_event("a", true);
        i.release_all();
        assert!(i.pointers.is_empty());
        assert!(!i.key_held("space") && !i.key_held("a"));
        assert!(i.pointer_just_released(4));
        assert!(i.key_just_released("space") && i.key_just_released("a"));
    }
}
