use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Barrier, RwLock};
use std::thread;
use std::time::Instant;

const N: usize = 2000;
const DIAG_MULT: f64 = 1.25;
const TOL: f64 = 1e-10;
const MAX_ITERS: usize = 500;
const RUNS: usize = 3;

struct System {
    n: usize,
    a: Vec<f64>,
    b: Vec<f64>,
    x_true: Vec<f64>,
}

struct SolveResult {
    x: Vec<f64>,
    iters: usize,
    last_diff: f64,
    converged: bool,
}

fn build_system(n: usize, diag_mult: f64) -> System {
    let mut a = vec![0.0_f64; n * n];
    let mut x_true = vec![0.0_f64; n];

    for i in 0..n {
        x_true[i] = 1.0 + ((i % 10) as f64) * 0.5;
        let row = &mut a[i * n..(i + 1) * n];
        let mut off_sum = 0.0_f64;

        for j in 0..n {
            if j != i {
                let val = (1 + (i * 31 + j * 17) % 10) as f64 * 0.1;
                row[j] = val;
                off_sum += val;
            }
        }
        // Строгое диагональное преобладание гарантирует сходимость метода Якоби
        row[i] = off_sum * diag_mult;
    }

    let mut b = vec![0.0_f64; n];
    for i in 0..n {
        let row = &a[i * n..(i + 1) * n];
        let mut sum = 0.0_f64;
        for j in 0..n {
            sum += row[j] * x_true[j];
        }
        b[i] = sum;
    }

    System { n, a, b, x_true }
}

fn compute_row_range(
    a: &[f64],
    b: &[f64],
    n: usize,
    x_curr: &[f64],
    start: usize,
    end: usize,
    local_next: &mut [f64],
) -> f64 {
    let mut max_diff = 0.0_f64;

    for row in start..end {
        let row_slice = &a[row * n..(row + 1) * n];
        let diag = row_slice[row];
        let mut sum = b[row];

        // Делим цикл вокруг диагонали без if внутри, чтобы компилятор лучше векторизовал
        for col in 0..row {
            sum -= row_slice[col] * x_curr[col];
        }
        for col in (row + 1)..n {
            sum -= row_slice[col] * x_curr[col];
        }

        let new_val = sum / diag;
        let diff = (new_val - x_curr[row]).abs();
        if diff > max_diff {
            max_diff = diff;
        }
        local_next[row - start] = new_val;
    }

    max_diff
}

fn solve_sequential(sys: &System, tol: f64, max_iters: usize) -> SolveResult {
    let n = sys.n;
    let mut x_curr = vec![0.0_f64; n];
    let mut x_next = vec![0.0_f64; n];
    let mut iters = 0;
    let mut last_diff = f64::INFINITY;
    let mut converged = false;

    for iter in 1..=max_iters {
        let diff = compute_row_range(&sys.a, &sys.b, n, &x_curr, 0, n, &mut x_next);
        std::mem::swap(&mut x_curr, &mut x_next);
        iters = iter;
        last_diff = diff;

        if diff < tol {
            converged = true;
            break;
        }
    }

    SolveResult {
        x: x_curr,
        iters,
        last_diff,
        converged,
    }
}

fn solve_parallel(
    sys: &System,
    tol: f64,
    max_iters: usize,
    num_threads: usize,
) -> SolveResult {
    let n = sys.n;
    let workers = num_threads.min(n).max(1);
    let x_shared = RwLock::new(vec![0.0_f64; n]);
    let barrier = Barrier::new(workers);
    let thread_diffs: Vec<AtomicU64> = (0..workers).map(|_| AtomicU64::new(0)).collect();

    let base = n / workers;
    let rem = n % workers;
    let mut summary = (0_usize, f64::INFINITY, false);

    thread::scope(|scope| {
        let mut handles = Vec::with_capacity(workers);
        let mut start = 0;

        for tid in 0..workers {
            let chunk = base + usize::from(tid < rem);
            let end = start + chunk;

            let a = &sys.a;
            let b = &sys.b;
            let x_shared = &x_shared;
            let barrier = &barrier;
            let thread_diffs = &thread_diffs;

            handles.push(scope.spawn(move || {
                let mut local_next = vec![0.0_f64; end - start];
                let mut iters = 0;
                let mut last_diff = f64::INFINITY;
                let mut converged = false;

                for iter in 1..=max_iters {
                    let local_diff = {
                        let x_curr = x_shared.read().unwrap();
                        compute_row_range(a, b, n, x_curr.as_slice(), start, end, &mut local_next)
                    };
                    thread_diffs[tid].store(local_diff.to_bits(), Ordering::Relaxed);

                    // Барьер 1: все потоки дочитали старый вектор x и сохранили локальный максимум
                    barrier.wait();

                    {
                        let mut x_curr = x_shared.write().unwrap();
                        x_curr[start..end].copy_from_slice(&local_next);
                    }

                    let global_diff = thread_diffs
                        .iter()
                        .map(|d| f64::from_bits(d.load(Ordering::Relaxed)))
                        .fold(0.0_f64, f64::max);

                    iters = iter;
                    last_diff = global_diff;

                    if global_diff < tol {
                        converged = true;
                        break;
                    }

                    // Барьер 2: все потоки обновили свой фрагмент x и проверили сходимость
                    barrier.wait();
                }

                (iters, last_diff, converged)
            }));

            start = end;
        }

        for (tid, handle) in handles.into_iter().enumerate() {
            let res = handle.join().unwrap();
            if tid == 0 {
                summary = res;
            }
        }
    });

    SolveResult {
        x: x_shared.into_inner().unwrap(),
        iters: summary.0,
        last_diff: summary.1,
        converged: summary.2,
    }
}

fn max_residual(sys: &System, x: &[f64]) -> f64 {
    let n = sys.n;
    let mut max_res = 0.0_f64;
    for i in 0..n {
        let row = &sys.a[i * n..(i + 1) * n];
        let mut ax = 0.0_f64;
        for j in 0..n {
            ax += row[j] * x[j];
        }
        let r = (ax - sys.b[i]).abs();
        if r > max_res {
            max_res = r;
        }
    }
    max_res
}

fn max_abs_diff(a: &[f64], b: &[f64]) -> f64 {
    a.iter()
        .zip(b.iter())
        .map(|(x, y)| (x - y).abs())
        .fold(0.0_f64, f64::max)
}

fn main() {
    let num_threads = thread::available_parallelism()
        .map(|p| p.get())
        .unwrap_or(1);

    let sys = build_system(N, DIAG_MULT);

    // Прогрев перед замерами
    let _ = solve_sequential(&sys, TOL, MAX_ITERS);
    let _ = solve_parallel(&sys, TOL, MAX_ITERS, num_threads);

    let t1_start = Instant::now();
    let mut seq_res = solve_sequential(&sys, TOL, MAX_ITERS);
    for _ in 1..RUNS {
        seq_res = solve_sequential(&sys, TOL, MAX_ITERS);
    }
    let t1_ms = t1_start.elapsed().as_secs_f64() * 1000.0 / (RUNS as f64);

    let tn_start = Instant::now();
    let mut par_res = solve_parallel(&sys, TOL, MAX_ITERS, num_threads);
    for _ in 1..RUNS {
        par_res = solve_parallel(&sys, TOL, MAX_ITERS, num_threads);
    }
    let tn_ms = tn_start.elapsed().as_secs_f64() * 1000.0 / (RUNS as f64);

    let seq_par_diff = max_abs_diff(&seq_res.x, &par_res.x);
    let err_vs_true = max_abs_diff(&par_res.x, &sys.x_true);
    let residual = max_residual(&sys, &par_res.x);
    let speedup = t1_ms / tn_ms;

    println!(
        "СЛАУ: {}x{} | точность: {:.0e} | макс. итераций: {}",
        sys.n, sys.n, TOL, MAX_ITERS
    );
    println!(
        "Сходимость: {} | итераций: {} | последняя разница: {:.2e}",
        par_res.converged, par_res.iters, par_res.last_diff
    );
    println!(
        "Макс. ошибка |x - x_true|: {:.2e} | макс. невязка |Ax - b|: {:.2e}",
        err_vs_true, residual
    );
    println!();
    println!(
        "Потоков: {} | совпадение версий (< 1e-12): {} (diff = {:.2e})",
        num_threads,
        seq_res.iters == par_res.iters && seq_par_diff < 1e-12,
        seq_par_diff
    );
    println!("Время (1 поток):   {:.2} мс", t1_ms);
    println!("Время ({} потоков): {:.2} мс", num_threads, tn_ms);
    println!("Ускорение: {:.2}x", speedup);
}
