//! `game/project.toml`: the game's identity and startup settings.
//!
//! The file is read through the [`Vfs`], so it is embedded on Android/release
//! builds and read live from disk with `--game <dir>`. A missing file means
//! defaults; a broken file is logged and also means defaults (the game still
//! starts). The same file drives packaging via `tools/project.py sync`.

use crate::vfs::Vfs;

pub const FILE: &str = "project.toml";

#[derive(Clone, Debug, PartialEq)]
pub struct Project {
    /// Display name: default window title.
    pub name: String,
    /// Machine id (`[a-z0-9_]`): save folder name.
    pub id: String,
    pub version: String,
    pub company: String,
    pub description: String,
    pub width: u32,
    pub height: u32,
    pub vsync: bool,
    pub resolution: Option<(u32, u32)>,
    pub scale_mode: Option<String>,
    /// `[permissions] network`: when false every `net.*` call raises an error.
    pub network: bool,
    /// `[permissions] audio`: when false the audio device is never opened
    /// (the `audio.*` API still works, silently).
    pub audio: bool,
}

impl Default for Project {
    fn default() -> Self {
        Self {
            name: "tiny-engine".into(),
            id: "game".into(),
            version: "0.0.0".into(),
            company: String::new(),
            description: String::new(),
            width: 960,
            height: 540,
            vsync: true,
            resolution: None,
            scale_mode: None,
            // Same default as tools/project.py: network is opt-in.
            network: false,
            audio: true,
        }
    }
}

fn section<'a>(root: &'a toml::Table, name: &str) -> Option<&'a toml::Table> {
    root.get(name).and_then(|v| v.as_table())
}

fn string(t: Option<&toml::Table>, key: &str) -> Option<String> {
    t?.get(key)?.as_str().map(str::to_owned)
}

fn boolean(t: Option<&toml::Table>, key: &str) -> Option<bool> {
    t?.get(key)?.as_bool()
}

fn dimension(t: Option<&toml::Table>, key: &str) -> Option<u32> {
    let n = t?.get(key)?.as_integer()?;
    u32::try_from(n).ok().map(|n| n.clamp(64, 16384))
}

impl Project {
    pub fn parse(src: &str) -> Result<Project, String> {
        let root: toml::Table = src.parse().map_err(|e| format!("{FILE}: {e}"))?;
        let mut p = Project::default();
        let (app, window, perms) = (section(&root, "app"), section(&root, "window"), section(&root, "permissions"));

        if let Some(v) = string(app, "name").filter(|v| !v.trim().is_empty()) {
            p.name = v;
        }
        if let Some(v) = string(app, "id").filter(|v| !v.is_empty()) {
            p.id = v;
        }
        if let Some(v) = string(app, "version") {
            p.version = v;
        }
        if let Some(v) = string(app, "company") {
            p.company = v;
        }
        if let Some(v) = string(app, "description") {
            p.description = v;
        }
        if let Some(v) = dimension(window, "width") {
            p.width = v;
        }
        if let Some(v) = dimension(window, "height") {
            p.height = v;
        }
        if let Some(v) = boolean(window, "vsync") {
            p.vsync = v;
        }
        if let Some(arr) = window.and_then(|w| w.get("resolution")).and_then(|v| v.as_array()) {
            let n: Vec<u32> = arr.iter().filter_map(|v| v.as_integer()).filter_map(|n| u32::try_from(n).ok()).collect();
            if n.len() == 2 && n[0] > 0 && n[1] > 0 {
                p.resolution = Some((n[0], n[1]));
            } else {
                return Err(format!("{FILE}: [window] resolution must look like [320, 180]"));
            }
        }
        p.scale_mode = string(window, "scale_mode");
        if let Some(v) = boolean(perms, "network") {
            p.network = v;
        }
        if let Some(v) = boolean(perms, "audio") {
            p.audio = v;
        }
        Ok(p)
    }

    /// Loads `project.toml` from the game files. Never fails.
    pub fn load(vfs: &Vfs) -> Project {
        let Some(bytes) = vfs.read(FILE) else {
            return Project::default();
        };
        match std::str::from_utf8(&bytes).map_err(|e| e.to_string()).and_then(Project::parse) {
            Ok(p) => p,
            Err(e) => {
                log::warn!("ignoring {FILE}: {e}");
                Project::default()
            }
        }
    }

    /// Folder name for desktop save files: `<company>/<id>` (company is
    /// optional), sanitised to be a safe path component.
    pub fn save_path(&self) -> std::path::PathBuf {
        fn safe(s: &str) -> String {
            let s: String = s.chars().map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' }).collect();
            s.trim_matches('_').to_string()
        }
        let mut path = std::path::PathBuf::new();
        let company = safe(&self.company);
        // Games without a company keep the historical `tiny-engine/<id>` location.
        path.push(if company.is_empty() { "tiny-engine".to_string() } else { company });
        let id = safe(&self.id);
        path.push(if id.is_empty() { "game".to_string() } else { id });
        path
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_full_file() {
        let p = Project::parse(
            r#"
            [app]
            name = "My Game"
            id = "my_game"
            version = "1.2.3"
            company = "Acme Co."
            [window]
            width = 1280
            height = 720
            vsync = false
            resolution = [320, 180]
            scale_mode = "integer"
            [permissions]
            network = true
            audio = false
            "#,
        )
        .unwrap();
        assert_eq!((p.name.as_str(), p.id.as_str(), p.version.as_str()), ("My Game", "my_game", "1.2.3"));
        assert_eq!((p.width, p.height, p.vsync), (1280, 720, false));
        assert_eq!(p.resolution, Some((320, 180)));
        assert_eq!(p.scale_mode.as_deref(), Some("integer"));
        assert!(p.network && !p.audio);
        assert_eq!(p.save_path(), std::path::PathBuf::from("Acme_Co").join("my_game"));
    }

    #[test]
    fn missing_sections_use_defaults() {
        let p = Project::parse("[app]\nname = \"x\"").unwrap();
        assert_eq!(p.name, "x");
        assert_eq!((p.width, p.height), (960, 540));
        assert!(!p.network && p.audio);
    }

    #[test]
    fn bad_input_is_an_error_and_load_falls_back() {
        assert!(Project::parse("[app").is_err());
        assert!(Project::parse("[window]\nresolution = [1]").is_err());
        let v = Vfs::memory([("project.toml", "not = [valid")]);
        assert_eq!(Project::load(&v), Project::default());
        assert_eq!(Project::load(&Vfs::memory([("x", "y")])), Project::default());
    }

    #[test]
    fn window_size_is_clamped() {
        let p = Project::parse("[window]\nwidth = 5\nheight = 999999").unwrap();
        assert_eq!((p.width, p.height), (64, 16384));
    }
}
