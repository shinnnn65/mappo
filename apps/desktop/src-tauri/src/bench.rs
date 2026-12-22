use crate::{files, git, Workspace};
use rayon::prelude::*;
use std::{process::Command, time::Instant};

fn report(label: &str, mut samples: Vec<f64>) {
    if samples.is_empty() {
        println!("{label}: no samples");
        return;
    }
    samples.sort_by(f64::total_cmp);
    let n = samples.len();
    let median = (samples[(n - 1) / 2] + samples[n / 2]) / 2.0;
    let p95 = samples[(95 * n - 1) / 100];
    println!("{label}: n={n}, median={median:.2}ms, p95={p95:.2}ms");
}

#[test]
#[ignore = "uses local workspaces only on explicit request"]
fn workspace_benchmark() -> Result<(), String> {
    let mut roots: Vec<_> = std::env::var_os("MAPPO_BENCH_ROOTS")
        .map(|value| std::env::split_paths(&value).collect())
        .unwrap_or_default();
    if roots.is_empty() && cfg!(target_os = "macos") {
        let mut command = Command::new("python3");
        command.args(["-IB", "../bridge/discover.py"]);
        let (bytes, clipped) = git::output(command, 16 * 1024 * 1024, false)?;
        if clipped {
            return Err("工作区扫描超出上限".into());
        }
        let items: Vec<Workspace> = serde_json::from_slice(&bytes).map_err(|_| "无法解析工作区")?;
        roots = items
            .into_iter()
            .max_by_key(|item| item.roots.len())
            .ok_or("没有工作区")?
            .roots;
    }
    if roots.is_empty() {
        return Err("请设置 MAPPO_BENCH_ROOTS".into());
    }
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(3)
        .build()
        .unwrap();
    let mut listings = Vec::new();
    let mut scans = Vec::new();
    let mut patches = Vec::new();
    let mut incomplete = 0;
    for turn in 0..32 {
        let start = Instant::now();
        pool.install(|| {
            roots
                .par_iter()
                .try_for_each(|root| files::list(root, "").map(drop))
        })?;
        let listing = start.elapsed();
        let start = Instant::now();
        let trees = git::scan(&roots, &pool);
        let scan = start.elapsed();
        let missing = trees
            .iter()
            .filter(|t| t.linked && !t.error.is_empty() && !t.root.exists())
            .count();
        incomplete += trees
            .iter()
            .filter(|t| t.partial || !t.error.is_empty())
            .count()
            - missing;
        let tracked: Vec<_> = trees
            .iter()
            .flat_map(|tree| {
                tree.changes
                    .iter()
                    .filter(|change| change.group != "未跟踪")
                    .map(move |change| (tree, change))
            })
            .collect();
        if turn == 0 {
            println!(
                "roots={}, trees={}, missing={}, tracked={}",
                roots.len(),
                trees.len(),
                missing,
                tracked.len()
            );
        }
        if turn >= 2 {
            listings.push(listing.as_secs_f64() * 1000.0);
            scans.push(scan.as_secs_f64() * 1000.0);
        }
        if !tracked.is_empty() {
            let (tree, change) = tracked[turn % tracked.len()];
            let start = Instant::now();
            let patch = git::diff(tree, change)?;
            let elapsed = start.elapsed();
            if patch.is_empty() || patch.len() > git::TEXT_LIMIT {
                incomplete += 1;
            }
            if turn >= 2 {
                patches.push(elapsed.as_secs_f64() * 1000.0);
            }
        }
    }
    report("list", listings);
    report("status", scans);
    report("tracked diff", patches);
    if incomplete > 0 {
        return Err(format!("{incomplete} 次读取异常或截断"));
    }
    Ok(())
}
