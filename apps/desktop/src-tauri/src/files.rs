use crate::git::TEXT_LIMIT;
use cap_std::{ambient_authority, fs::Dir};
use serde::Serialize;
use std::io::Read;
use std::path::{Component, Path};

#[derive(Serialize)]
pub struct Entry {
    name: String,
    directory: bool,
}

fn directory(root: &Path, relative: &Path) -> Result<Dir, String> {
    let mut dir = Dir::open_ambient_dir(root, ambient_authority()).map_err(|_| "目录不可用")?;
    for component in relative.components() {
        let Component::Normal(name) = component else {
            return Err("无效目录".into());
        };
        if !dir
            .symlink_metadata(name)
            .map_err(|_| "目录不可读")?
            .is_dir()
        {
            return Err("仅支持普通目录".into());
        }
        dir = dir.open_dir(name).map_err(|_| "目录不可读")?;
    }
    Ok(dir)
}

pub fn list(root: &Path, relative: &str) -> Result<Vec<Entry>, String> {
    let dir = directory(root, Path::new(relative))?;
    let mut entries = Vec::new();
    for item in dir.entries().map_err(|_| "目录不可读")? {
        let item = item.map_err(|_| "无法枚举文件")?;
        let Ok(name) = item.file_name().into_string() else {
            continue;
        };
        if name == ".git" || name == ".DS_Store" {
            continue;
        }
        let kind = item.file_type().map_err(|_| "无法判断文件类型")?;
        if kind.is_dir() || kind.is_file() {
            entries.push(Entry {
                name,
                directory: kind.is_dir(),
            });
        }
    }
    entries.sort_by_cached_key(|e| (!e.directory, e.name.to_lowercase()));
    Ok(entries)
}

fn parent<'a>(root: &Path, relative: &'a str) -> Result<(Dir, &'a std::ffi::OsStr), String> {
    let path = Path::new(relative);
    let name = path.file_name().ok_or("无效文件名")?;
    let dir = directory(root, path.parent().ok_or("无效路径")?)?;
    if !dir
        .symlink_metadata(name)
        .map_err(|_| "文件不可用")?
        .is_file()
    {
        return Err("仅支持普通文件".into());
    }
    Ok((dir, name))
}

pub fn target(root: &Path, relative: &str) -> Result<std::path::PathBuf, String> {
    parent(root, relative)?;
    Ok(root.join(relative))
}

pub fn read(root: &Path, relative: &str) -> Result<(String, bool), String> {
    let (dir, name) = parent(root, relative)?;
    let file = dir.open(name).map_err(|_| "文件不可读")?;
    let mut bytes = Vec::new();
    file.take(TEXT_LIMIT as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "文件读取失败")?;
    let clipped = bytes.len() > TEXT_LIMIT;
    bytes.truncate(TEXT_LIMIT);
    if bytes.contains(&0) {
        return Err("二进制文件无法预览".into());
    }
    if let Err(error) = std::str::from_utf8(&bytes) {
        if !clipped || error.error_len().is_some() {
            return Err("仅支持 UTF-8 文本".into());
        }
        bytes.truncate(error.valid_up_to());
    }
    Ok((String::from_utf8(bytes).map_err(|_| "编码异常")?, clipped))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_parent_and_absolute_paths() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let file = root.join("example.md");
        std::fs::write(&file, "a".repeat(TEXT_LIMIT - 1) + "文").unwrap();
        assert!(read(root, "../example.md").is_err());
        assert!(read(root, file.to_str().unwrap()).is_err());
        let (text, clipped) = read(root, "example.md").unwrap();
        assert!(clipped);
        assert_eq!(text.len(), TEXT_LIMIT - 1);
        std::fs::write(&file, b"a\0b").unwrap();
        assert!(read(root, "example.md").is_err());
    }
}
