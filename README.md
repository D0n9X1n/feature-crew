# <img src=".claude-plugin/icon.png" width="48" height="48" alt=""> Feature-Crew

[![Release](https://img.shields.io/github/v/release/D0n9X1n/feature-crew?sort=semver)](https://github.com/D0n9X1n/feature-crew/releases/latest) [![CI](https://github.com/D0n9X1n/feature-crew/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/D0n9X1n/feature-crew/actions/workflows/test.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE) [![Docs](https://img.shields.io/badge/docs-wiki-blue)](https://github.com/D0n9X1n/feature-crew/wiki) [![Claude Code](https://img.shields.io/badge/Claude%20Code-%E2%89%A52.1.251-D97757)](https://code.claude.com/docs) [![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-lightgrey)](https://github.com/D0n9X1n/feature-crew/wiki/Usage)

**A need-based agent team for Claude Code and GitHub Copilot CLI.** Describe what you need in plain words; it finds facts, settles decisions, then builds with right-sized TDD, hard gates, and cross-family review. MIT licensed.

**[Documentation](https://github.com/D0n9X1n/feature-crew/wiki)** · [Usage](https://github.com/D0n9X1n/feature-crew/wiki/Usage) · [Architecture](https://github.com/D0n9X1n/feature-crew/wiki/Architecture) · [简体中文](https://github.com/D0n9X1n/feature-crew/wiki/Home-zh-CN) · [Releases](https://github.com/D0n9X1n/feature-crew/releases)

## Quick start

Requires [Claude Code](https://code.claude.com/docs) 2.1.251 or later, or GitHub Copilot CLI 1.0.97 or later.

```bash
claude plugin marketplace add D0n9X1n/feature-crew
claude plugin install feature-crew@feature-crew
copilot plugin marketplace add D0n9X1n/feature-crew
copilot plugin install feature-crew@feature-crew
```

Then describe the change you want in plain words; Feature-Crew picks the skill and the track. To update later, run `/fc-update`. Details are in [Usage](https://github.com/D0n9X1n/feature-crew/wiki/Usage).

## Features

- **Need-based routing:** each gap (evidence, decision, approach, confidence, unexplained failure) goes to one skill, and a session hook points every session at that flow.
- **Right-sized tracks:** Just Do It, Light, Standard, and Complex, each with TDD and proof.
- **Cross-family review:** every hard-gate artifact is reviewed by a model from another family, picked from what your CLI and provider offer; if one is unavailable, the next takes over, and a script checks the session record for which model answered.
- **Think first:** Standard and Complex changes research, compare three approaches, and ask you before the spec; say "skip the research" to skip that. In `/goal`, Copilot autopilot, or after "you handle all", the agent decides alone.
- **Verified shipping:** `/fc-ship` watches CI in the background, retries jobs that never got a runner, and merges only the verified head by the repository's own method.
- **Clean finish:** once the goal is achieved, `/fc-clean` removes only the leftovers the task can prove it created and asks once about the rest.
- **Smallest change:** writers take the first option that fully works (reuse, the standard library, an installed dependency, then new code) without cutting tests, validation, or security, and mark deliberate shortcuts. Adapted from [Ponytail](https://github.com/DietrichGebert/ponytail).
- **Seen before built:** a visible change shows you its real rendered output before approval; a new screen also gets a design brief and preview, adapted from [Impeccable](https://github.com/pbakaus/impeccable); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Explained projects:** `/fc-explain` draws evidence-tied diagrams.
- **Split by cost:** searches and low-risk, fully planned developer tasks can use cheaper models, while every hard gate keeps its cross-family reviewer.
- **One plugin, two CLIs:** the same `feature-crew` plugin installs in Claude Code and GitHub Copilot CLI, for you or for a whole repository.
