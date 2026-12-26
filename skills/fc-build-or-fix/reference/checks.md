# Failing and generated checks

Loaded through [run-discipline.md](run-discipline.md) when a test fails or generated cases are your evidence.

## The suite already fails

When the suite fails, run the failing tests on the base commit in a separate worktree. The comparison counts only if both sides built and report how many tests ran; otherwise it proves nothing and blocks. Compare each failure's name and reason. Repeat a test that fails on one side only on both sides, over many seeds where it takes them, before you call it new or old. New failures block. List the old ones in the PR and the final report and offer to file them; never call the suite green, and required CI checks still have to pass.

## A failure that comes and goes

A pass in another run is not an explanation. First search earlier failed runs for the same signature and read the code path it shows. Without a cause, say "unexplained", never "flake", and offer to file it. It blocks the merge if the change could have caused it; otherwise name it in the report.

## Generated cases

A fuzzer, or a comparison with a reference, is evidence only with three facts: the number of distinct cases, not iterations; proof that the check fails on a known or planted bug; and one line on what the generator cannot produce. A generator that repeats itself backs no done claim. When a review finds a shape the generator missed, extend the generator until it reproduces the bug, then fix it.
