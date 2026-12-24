use rayon::prelude::*;
use serde::Serialize;
use std::{
    collections::{HashMap, HashSet},
    env,
    io::Read,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::Duration,
};
use wait_timeout::ChildExt;

const STATUS_LIMIT: usize = 8 * 1024 * 1024;
const CHANGE_LIMIT: usize = 5000;
pub const TEXT_LIMIT: usize = 192 * 1024;

#[derive(Clone, Serialize, Debug)]
pub struct Change {
    pub path: String,
    pub group: &'static str,
    status: String,
    original: Option<String>,
}

#[derive(Clone, Serialize, Default)]
pub struct Tree {
    pub root: PathBuf,
    pub repo: PathBuf,
    pub branch: String,
    pub linked: bool,
    pub missing: bool,
    pub changes: Vec<Change>,
    pub partial: bool,
    pub error: String,
}

pub fn output(
    mut command: Command,
    limit: usize,
    empty_ok: bool,
) -> Result<(Vec<u8>, bool), String> {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000);
    }
    let mut child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "无法启动本机工具，请检查 Git 和 Python")?;
    let stdout = child.stdout.take().ok_or("无法读取输出")?;
    let reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        stdout
            .take(limit as u64 + 1)
            .read_to_end(&mut bytes)
            .map(|_| bytes)
    });
    let timeout = if limit > STATUS_LIMIT { 45 } else { 5 };
    let status = match child.wait_timeout(Duration::from_secs(timeout)) {
        Ok(Some(status)) => status,
        _ => {
            let _ = child.kill();
            let _ = child.wait();
            return Err("读取超时".into());
        }
    };
    let mut bytes = reader
        .join()
        .map_err(|_| "读取中断")?
        .map_err(|_| "读取失败")?;
    let clipped = bytes.len() > limit;
    if !status.success() && !clipped && !(empty_ok && status.code() == Some(1) && bytes.is_empty())
    {
        return Err("读取失败，请检查目录和工具版本".into());
    }
    bytes.truncate(limit);
    Ok((bytes, clipped))
}

fn command(root: &Path) -> Command {
    let mut git = Command::new("git");
    for (key, _) in env::vars_os() {
        if key
            .to_string_lossy()
            .to_ascii_uppercase()
            .starts_with("GIT_")
        {
            git.env_remove(key);
        }
    }
    git.env("GIT_ALLOW_PROTOCOL", "")
        .env("GIT_NO_LAZY_FETCH", "1")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("LC_ALL", "C")
        .args([
            "--no-pager",
            "--literal-pathspecs",
            "--no-optional-locks",
            "-C",
        ])
        .arg(root)
        .args(["-c", "core.fsmonitor=false"]);
    git
}

fn safe_command(root: &Path) -> Result<Command, String> {
    let mut config = command(root);
    config.args([
        "config",
        "--null",
        "--name-only",
        "--get-regexp",
        r"^filter\..*\.(clean|process|required)$",
    ]);
    let (keys, partial) = output(config, STATUS_LIMIT, true)?;
    if partial {
        return Err("过滤器配置超限".into());
    }
    let mut git = command(root);
    for key in std::str::from_utf8(&keys)
        .map_err(|_| "配置编码异常")?
        .split_terminator('\0')
    {
        let value = if key.ends_with(".required") {
            "false"
        } else {
            ""
        };
        git.arg("-c").arg(format!("{key}={value}"));
    }
    Ok(git)
}

fn parse(tree: &mut Tree, bytes: &[u8]) {
    let mut fields = bytes
        .split_inclusive(|b| *b == 0)
        .filter_map(|f| f.strip_suffix(&[0]));
    while let Some(field) = fields.next() {
        if let Some(branch) = field.strip_prefix(b"## ") {
            let label = String::from_utf8_lossy(branch);
            let name = label.split("...").next().unwrap_or_default();
            tree.branch = if name.starts_with("HEAD (") {
                "分离 HEAD".into()
            } else if let Some(new) = name.strip_prefix("No commits yet on ") {
                format!("{new} · 尚无提交")
            } else {
                name.into()
            };
            continue;
        }
        if field.len() < 4 {
            tree.partial = true;
            continue;
        }
        let status = &field[..2];
        let renamed = status.iter().any(|&c| matches!(c, b'R' | b'C'));
        let original = if renamed {
            let Some(old) = fields.next().and_then(|s| std::str::from_utf8(s).ok()) else {
                tree.partial = true;
                continue;
            };
            Some(old.to_owned())
        } else {
            None
        };
        let Ok(path) = std::str::from_utf8(&field[3..]) else {
            tree.partial = true;
            continue;
        };
        let mut add = |group: &'static str, code: u8| {
            if tree.changes.len() >= CHANGE_LIMIT {
                tree.partial = true;
                return;
            }
            tree.changes.push(Change {
                path: path.to_owned(),
                group,
                status: char::from(code).to_string(),
                original: if matches!(code, b'R' | b'C') {
                    original.clone()
                } else {
                    None
                },
            });
        };
        match status {
            b"??" => add("未跟踪", b'?'),
            b"DD" | b"AU" | b"UD" | b"UA" | b"DU" | b"AA" | b"UU" => add("冲突", b'U'),
            _ => {
                if status[1] != b' ' {
                    add("未暂存", status[1]);
                }
                if status[0] != b' ' {
                    add("已暂存", status[0]);
                }
            }
        }
    }
    tree.changes.sort_by_key(|c| match c.group {
        "冲突" => 0,
        "未暂存" => 1,
        "已暂存" => 2,
        _ => 3,
    });
}

pub fn common_dir(root: &Path) -> Result<PathBuf, String> {
    let git = root.join(".git");
    if git.is_dir() {
        return git.canonicalize().map_err(|_| "仓库不可读".into());
    }
    if !git.is_file() {
        return Err("工作树已失联".into());
    }
    let mut rev = command(root);
    rev.args(["rev-parse", "--path-format=absolute", "--git-common-dir"]);
    let (data, clipped) = output(rev, 16384, false)?;
    if clipped {
        return Err("路径过长".into());
    }
    let path = std::str::from_utf8(&data).map_err(|_| "路径编码异常")?;
    Path::new(path.trim_end_matches(['\r', '\n']))
        .canonicalize()
        .map_err(|_| "工作树已失联".into())
}

fn inspect(tree: &mut Tree) -> Result<(), String> {
    tree.missing = tree.linked
        && tree
            .root
            .symlink_metadata()
            .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound);
    if tree.linked && common_dir(&tree.root)? != tree.repo {
        return Err("工作树登记已变化".into());
    }
    let mut cmd = safe_command(&tree.root)?;
    cmd.args([
        "status",
        "--porcelain=v1",
        "-z",
        "--branch",
        "--untracked-files=all",
        "--ignore-submodules=all",
        "--find-renames",
    ]);
    let (data, partial) = output(cmd, STATUS_LIMIT, false)?;
    tree.partial |= partial;
    parse(tree, &data);
    if tree.branch == "分离 HEAD" {
        let mut rev = command(&tree.root);
        rev.args(["rev-parse", "--short", "HEAD"]);
        let (sha, _) = output(rev, 128, false)?;
        tree.branch
            .push_str(&format!(" · {}", String::from_utf8_lossy(&sha).trim()));
    }
    Ok(())
}

fn linked(tree: &mut Tree) -> Vec<Tree> {
    let mut list = command(&tree.root);
    list.args(["worktree", "list", "--porcelain", "-z"]);
    let Ok((bytes, clipped)) = output(list, STATUS_LIMIT, false) else {
        tree.partial = true;
        return vec![];
    };
    tree.partial |= clipped;
    let mut result = Vec::new();
    for field in bytes.split_inclusive(|b| *b == 0) {
        let Some(path) = field
            .strip_prefix(b"worktree ")
            .and_then(|s| s.strip_suffix(&[0]))
        else {
            continue;
        };
        let Ok(path) = std::str::from_utf8(path) else {
            tree.partial = true;
            continue;
        };
        let root = PathBuf::from(path);
        if !root.is_absolute() {
            tree.partial = true;
            continue;
        }
        result.push(Tree {
            root: root.canonicalize().unwrap_or(root),
            repo: tree.repo.clone(),
            linked: true,
            ..Tree::default()
        });
    }
    result
}

pub fn scan(paths: &[PathBuf], pool: &rayon::ThreadPool) -> Vec<Tree> {
    let mut trees = Vec::new();
    let mut seen = HashSet::new();
    let mut repos = HashMap::new();
    let mut first = Vec::new();
    for path in paths {
        let path = path.canonicalize().unwrap_or_else(|_| path.clone());
        let root = if path.is_dir() {
            path.ancestors().find(|p| p.join(".git").exists())
        } else {
            None
        };
        let root = root.unwrap_or(&path).to_path_buf();
        if !seen.insert(root.clone()) {
            continue;
        }
        let mut tree = Tree {
            root: root.clone(),
            ..Tree::default()
        };
        if !root.is_dir() {
            tree.error = "目录不可用".into();
        } else if root.join(".git").exists() {
            match common_dir(&root) {
                Ok(repo) => {
                    tree.repo = repo.clone();
                    if !repos.contains_key(&repo) {
                        repos.insert(repo, trees.len());
                        first.push(trees.len());
                    }
                }
                Err(error) => tree.error = error,
            }
        }
        trees.push(tree);
    }
    let extra = pool.install(|| {
        trees
            .par_iter_mut()
            .enumerate()
            .map(|(index, tree)| {
                if tree.repo.as_os_str().is_empty() {
                    return Vec::new();
                }
                if let Err(error) = inspect(tree) {
                    tree.error = error;
                }
                if first.contains(&index) {
                    linked(tree)
                } else {
                    Vec::new()
                }
            })
            .collect::<Vec<_>>()
    });
    let mut others: Vec<_> = extra
        .into_iter()
        .flatten()
        .filter(|t| seen.insert(t.root.clone()))
        .collect();
    pool.install(|| {
        others.par_iter_mut().for_each(|tree| {
            if let Err(error) = inspect(tree) {
                tree.error = error;
            }
        })
    });
    trees.extend(others);
    trees.sort_by_key(|t| repos.get(&t.repo).copied().unwrap_or(usize::MAX));
    trees
}

// Ordinary edits only invalidate their containing trees. Changes to Git metadata
// can add or detach worktrees, so rediscover the complete topology in that case.
pub fn refresh(
    paths: &[PathBuf],
    previous: &[Tree],
    events: &[PathBuf],
    pool: &rayon::ThreadPool,
) -> Vec<Tree> {
    if events.is_empty()
        || previous.is_empty()
        || events.iter().any(|path| {
            path.components().any(|part| part.as_os_str() == ".git")
                || previous.iter().any(|t| {
                    path == &t.root || (!t.repo.as_os_str().is_empty() && path.starts_with(&t.repo))
                })
        })
    {
        return scan(paths, pool);
    }
    let mut trees = previous.to_vec();
    pool.install(|| {
        trees.par_iter_mut().for_each(|tree| {
            if tree.repo.as_os_str().is_empty() || !events.iter().any(|p| p.starts_with(&tree.root))
            {
                return;
            }
            tree.changes.clear();
            tree.error.clear();
            tree.partial = false;
            if let Err(error) = inspect(tree) {
                tree.error = error;
            }
        })
    });
    trees
}

pub fn remove_missing(trees: &[Tree], path: &Path) -> Result<(), String> {
    let tree = trees
        .iter()
        .find(|t| t.root == path && t.linked && t.missing)
        .ok_or("请刷新工作树")?;
    let mut member = trees
        .iter()
        .find(|t| !t.linked && t.repo == tree.repo && t.error.is_empty())
        .ok_or("主仓库不可用")?
        .clone();
    if common_dir(&member.root)? != tree.repo
        || !linked(&mut member).iter().any(|t| t.root == path)
        || !path
            .symlink_metadata()
            .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
    {
        return Err("工作树已变化，请刷新".into());
    }
    let mut cmd = command(&member.root);
    cmd.args(["worktree", "remove", "--"]).arg(path);
    output(cmd, 65536, false).map_err(|_| "无法移除失联登记，请检查 Git 锁定状态")?;
    Ok(())
}

pub fn diff(tree: &Tree, change: &Change) -> Result<String, String> {
    if common_dir(&tree.root)? != tree.repo {
        return Err("仓库已变化，请刷新".into());
    }
    if change.group == "未跟踪" {
        let (text, clipped) = crate::files::read(&tree.root, &change.path)?;
        let mut patch: String = text.lines().map(|line| format!("+{line}\n")).collect();
        if clipped {
            patch.push_str("… 差异已截断");
        }
        return Ok(patch);
    }
    let mut cmd = safe_command(&tree.root)?;
    cmd.args([
        "diff",
        "--no-color",
        "--no-ext-diff",
        "--no-textconv",
        "--ignore-submodules=all",
        "--find-renames",
        "--unified=3",
    ]);
    match change.group {
        "已暂存" => {
            cmd.arg("--cached");
        }
        "冲突" => {
            cmd.arg("--cc");
        }
        _ => {}
    }
    cmd.arg("--");
    if let Some(old) = &change.original {
        cmd.arg(old);
    }
    cmd.arg(&change.path);
    let (bytes, clipped) = output(cmd, TEXT_LIMIT, false)?;
    let mut text = String::from_utf8_lossy(&bytes).into_owned();
    if clipped {
        text.push_str("\n… 差异已截断");
    }
    Ok(text)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn watch_updates_and_missing_worktree_removal() {
        let fixture = tempfile::tempdir().unwrap();
        let base = fixture.path().canonicalize().unwrap();
        let root = base.join("sample");
        let linked = base.join("other");
        let missing = base.join("missing");
        fs::create_dir(&root).unwrap();
        let run = |args: &[&str]| {
            let mut cmd = command(&root);
            cmd.args([
                "-c",
                "user.name=Test",
                "-c",
                "user.email=test@example.invalid",
                "-c",
                "commit.gpgsign=false",
                "-c",
                "core.hooksPath=disabled",
            ])
            .args(args);
            output(cmd, 65536, false).unwrap();
        };
        run(&["init", "-b", "main"]);
        fs::write(root.join("notes.md"), "first").unwrap();
        run(&["add", "notes.md"]);
        run(&["commit", "-m", "initial"]);
        run(&["worktree", "add", "--detach", linked.to_str().unwrap()]);
        run(&["worktree", "add", "--detach", missing.to_str().unwrap()]);
        fs::rename(&missing, base.join("moved")).unwrap();
        let pool = rayon::ThreadPoolBuilder::new()
            .num_threads(2)
            .build()
            .unwrap();
        let paths = [root.clone()];
        let trees = scan(&paths, &pool);
        assert_eq!(trees.len(), 3);
        assert!(trees.iter().any(|t| t.missing && t.root == missing));
        assert!(remove_missing(&trees, &linked).is_err());
        fs::create_dir(&missing).unwrap();
        assert!(remove_missing(&trees, &missing).is_err());
        fs::rename(&missing, base.join("restored")).unwrap();
        remove_missing(&trees, &missing).unwrap();
        let trees = refresh(&paths, &trees, &[root.join(".git/worktrees")], &pool);
        assert_eq!(trees.len(), 2);
        let path = linked.join("notes.md");
        fs::write(&path, "second").unwrap();
        let updated = refresh(&paths, &trees, &[path], &pool);
        assert!(updated[0].changes.is_empty());
        assert!(updated[1].linked);
        assert!(diff(&updated[1], &updated[1].changes[0])
            .unwrap()
            .contains("+second"));
    }

    #[test]
    fn groups_renames_and_conflicts() {
        let mut tree = Tree::default();
        parse(
            &mut tree,
            b"## topic...origin/topic [ahead 1]\0RM new name\0old name\0UU file\0?? two\nlines\0",
        );
        assert_eq!(tree.branch, "topic");
        assert_eq!(tree.changes.len(), 4);
        assert_eq!(tree.changes[0].group, "冲突");
        assert_eq!(tree.changes[1].original, None);
        assert_eq!(tree.changes[2].original.as_deref(), Some("old name"));
        assert_eq!(tree.changes[3].path, "two\nlines");
        assert!(!tree.partial);
    }

    #[test]
    fn incomplete_rename_and_overflow_mark_status_partial() {
        let mut tree = Tree::default();
        parse(&mut tree, b" M a\0R  new\0unfinished");
        assert!(tree.partial);
        assert_eq!(tree.changes.len(), 1);
        assert_eq!(tree.changes[0].path, "a");

        let mut tree = Tree::default();
        parse(&mut tree, &b"MM item\0".repeat(300));
        assert!(!tree.partial);
        assert_eq!(tree.changes.len(), 600);

        let mut tree = Tree::default();
        parse(&mut tree, &b"MM item\0".repeat(2501));
        assert!(tree.partial);
        assert_eq!(tree.changes.len(), 5000);
    }
}
