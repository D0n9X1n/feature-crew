# CI changes

Loaded, and pasted to the reviewer, only when the diff touches CI workflow files.

- **Moved steps keep their setup.** Compare the shell, environment variables, machine type, architecture, working directory, and conditions of every moved step. Each difference is deliberate and written down.
- **Failures still show.** A merged job does not hide a later failure, and no condition skips a check silently.
- **Proof is a hosted run.** Local tests of a workflow file prove nothing about the hosted run; wait for one. Claim a speedup only from the time and cost of real runs before and after.
