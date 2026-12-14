// A time limit for a save. The save itself can't be called back, so when it
// finishes after the limit, `onLate` hears how it went, and the page can
// correct the "Not saved" it already showed.

/**
 * Settles like `work` if it settles within `ms`. Otherwise rejects with
 * Error('timeout') at `ms`, then calls onLate(true, value) or onLate(false)
 * once `work` settles. onLate is never called when `work` is in time.
 */
export function withDeadline(work, ms, onLate) {
  return new Promise((resolve, reject) => {
    let late = false;
    const timer = setTimeout(() => {
      late = true;
      reject(new Error('timeout'));
    }, ms);
    work.then(
      (value) => {
        if (late) onLate?.(true, value);
        else { clearTimeout(timer); resolve(value); }
      },
      (err) => {
        if (late) onLate?.(false);
        else { clearTimeout(timer); reject(err); }
      },
    );
  });
}
