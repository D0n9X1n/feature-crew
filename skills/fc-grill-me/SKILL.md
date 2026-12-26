---
name: fc-grill-me
description: A relentless interview that pins down every user-owned requirement or decision before work starts, then returns the result to its originating flow. Use when the user says "grill me" or a flow needs the user's choices surfaced one at a time. Do NOT use for gathering facts (look up one fact or use /fc-research), generating solution approaches (use /fc-brainstorm), or judging existing work (use /fc-review or /fc-second-opinion).
---

# fc-grill-me

Interview the user about each user-owned decision this work depends on until you reach a shared understanding. Walk down each branch of the decision tree, resolving dependencies between decisions one by one.

Four rules:

1. **One question at a time.** Wait for the answer before asking the next.
2. **Every question ships with your recommended answer** and a one-line reason. The user confirms or overrides.
3. **Facts you look up; decisions you ask.** Never ask the user something you could have read.
4. **Do not act until the user confirms shared understanding.** No code, no files, no implementation. This skill only produces agreement. In an autonomous session (*Think first* in `/fc-build-or-fix`), ask nothing: answer each question with your recommendation, record it as your call, and report it.

Order questions by dependency: resolve what constrains other choices first. Say when a decision is reversible.

Stop when the user confirms, or when only implementation can answer the rest; say which.

## Output

When grilling ends, restate the shared understanding as a numbered list of settled decisions, each with its rationale in a few words. If another flow invoked this skill, return that result to the originator; do not invoke another skill yourself. If the user invoked it directly, offer the appropriate next flow:

- **Build it** → `/fc-build-or-fix`
- **Explore alternatives first** → `/fc-brainstorm`
- **Pressure-test the conclusion** → `/fc-second-opinion`

Credit: mechanic adapted from `mattpocock/skills` (`grill-me` → `grilling`).
