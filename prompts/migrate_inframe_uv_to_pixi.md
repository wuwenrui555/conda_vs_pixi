# Prompt — Migrate `inframe` from uv to pixi (env-as-code)

> 复制下面整段（从 `## Context` 起到文档结尾）粘到 Claude Code（或类似带文件/shell 能力的 AI agent）里，让它帮你做 `inframe` 的 uv → pixi 迁移。
>
> 复用到其它 lab package：把 "inframe" 全文替换为你的包名，其余保留。

---

## Context

I'm migrating my Python package **`inframe`** from **uv** to **pixi**, following the
**env-as-code** philosophy. Read the following local references FIRST before
proposing any changes:

- Full conda-to-pixi guide:
  `~/Workstation/MyGit/conda_vs_pixi/README.md`
  (especially §1 "Env-as-Code: 核心概念", §4 "迁移实操", §5 "Shared 环境锁定")
- Example `pyproject.toml` template for pixi-managed Python packages:
  `~/Workstation/MyGit/conda_vs_pixi/examples/pyproject.toml`
- Lab build script that consumes the resulting pixi project:
  `~/Workstation/MyGit/conda_vs_pixi/scripts/build_lab_env.sh`

### About inframe

- Python package developed in-house for JiangLab (spatial omics /
  multiplexed imaging analysis).
- Currently managed with **uv** (`pyproject.toml` + `uv.lock`).
- Will be deployed on a shared Linux server (Ubuntu 20.04, x86_64, CUDA 12.x GPU).
- Likely uses `scanpy`, `numpy`, `scikit-image`, `pytorch+cuda`, plus possibly
  some bioconda tools — verify by reading the repo, don't assume.
- Lab users will activate via `conda activate lab-inframe-<version>` after
  the lab admin runs `build_lab_env.sh` (see reference). That script expects
  the repo to have `pixi.toml`/`pyproject.toml` + `pixi.lock` at the tagged version.

### Env-as-code constraints I want enforced

- The env's "truth" lives in git (`pyproject.toml` + `pixi.lock`), not in any directory.
- `[project]` stays valid for external `pip install inframe` users — keep
  dependencies LOOSE there.
- `[tool.pixi.dependencies]` is for lab-internal reproducible builds —
  pin TIGHTLY here so `pixi.lock` is deterministic.
- `pixi.lock` is committed and tagged alongside source releases.
- Multiple versions coexist: `git tag v0.5.6`, `v0.5.7`, etc. each carries its
  own lockfile.

## Tasks for you (in order)

### 1. Investigate the current state

Read in this order, summarize findings before proposing changes:

1. `pyproject.toml` — current `[project]` and any `[tool.uv]` section.
2. `uv.lock` (or `requirements.lock`, `requirements.txt`) — current pinned deps.
3. `README.md` — installation / usage instructions users see.
4. `src/inframe/__init__.py` (or wherever `__version__` lives).
5. Any GitHub Actions / CI in `.github/workflows/`.
6. `Makefile` / `tasks.py` / other dev scripts.

Report:

- Current Python version requirement.
- Direct dependencies (split into "conda-friendly" vs "PyPI-only").
- Whether there are dev-only deps (pytest, ruff, etc.).
- Whether CUDA / GPU deps are involved.
- Whether the package depends on any non-Python tools (samtools, R, etc.).
- Any tasks already defined in Makefile/scripts that should become `pixi run` tasks.

### 2. Propose the pixi structure

Output a plan (text, no edits yet) covering:

- What goes in `[project]` (keep, loose deps for external PyPI users).
- What goes in `[tool.pixi.workspace]`:
  - Channels: at minimum `conda-forge`, `bioconda`, `pytorch`, `nvidia`,
    `nodefaults`. Drop any not actually needed.
  - Platforms: `linux-64`. Add `osx-arm64` only if a user develops on Mac and
    needs to `pixi install` locally; if uncertain, ask.
- What goes in `[tool.pixi.dependencies]` (tight pins, conda-side).
  - Include `ipykernel = "*"` for VS Code / Jupyter integration.
- What goes in `[tool.pixi.pypi-dependencies]`:
  - `inframe = { path = ".", editable = true }` so `pixi shell` picks up live edits.
  - Any deps that are genuinely PyPI-only.
- `[tool.pixi.tasks]` — define at least `test`, `lint`, `notebook`, plus
  anything you observed in the existing Makefile/scripts.
- `[tool.pixi.feature.dev.dependencies]` + `[tool.pixi.environments]` if
  there are clear dev-only deps to isolate.

### 3. Show the diff to `pyproject.toml`

Show a unified diff (or before/after blocks) for `pyproject.toml`. Do **not**
apply yet. Wait for my confirmation. Specifically:

- Preserve the existing `[project]` section verbatim unless I approve a
  specific edit.
- Add `[tool.pixi.*]` sections.
- If a `[tool.uv]` section exists: ask whether to remove it (uv-specific
  config like `[tool.uv.sources]` is harmless to keep but adds noise).

### 4. Generate the migration commands

After I approve the diff, produce a copy-pastable command sequence:

```bash
# install pixi (if not present)
curl -fsSL https://pixi.sh/install.sh | bash
exec $SHELL

# in the inframe repo
cd <inframe-repo>

# apply the pyproject.toml edits (you will have shown the diff)
# ...

# materialize env + generate lockfile
pixi install

# smoke test
pixi run python -c "import inframe; print(inframe.__version__)"
pixi run test                # if test task exists

# review what was locked
pixi list | head -30
```

Wait for me to run these and report back before proceeding.

### 5. After successful lock

- Update `.gitignore` to ignore `.pixi/` (keep `pixi.lock` tracked).
- Suggest a commit message (Conventional Commits style preferred, e.g.
  `chore: migrate env management from uv to pixi`).
- Suggest whether `uv.lock` should be deleted (yes if uv is fully replaced).
- Suggest a git tag based on `inframe.__version__`.
- Do **NOT** run `git commit`, `git tag`, or `git push` yourself unless I
  explicitly ask.

### 6. Update README

Propose edits to `README.md` so external / new lab users know how to set up:

- For external PyPI users: `pip install inframe` (unchanged).
- For lab members / contributors: `git clone && pixi install && pixi shell`.
- For lab admin: how to register as a shared env via `build_lab_env.sh`.

## Constraints / non-goals

- Do NOT modify any `src/inframe/` code, tests, or notebooks.
- Do NOT push to any remote.
- Do NOT auto-commit; show me the staged diff first.
- Do NOT add hypothetical dependencies — only mirror what's actually in `uv.lock`
  or `pyproject.toml` today.
- Do NOT use overly loose pins (`*` everywhere) for `[tool.pixi.dependencies]` —
  follow `uv.lock` for current resolved versions as the starting reference,
  and pin to the minor (`x.y.*`) unless I say otherwise.
- If anything is ambiguous (Python version range, GPU vs CPU pytorch, channel
  preference for a borderline package like `numpy` from conda-forge vs pip),
  ASK before deciding.

## Output format I want

For each step above, give me:

- A short summary (2-5 sentences).
- The artifact (diff, command list, file content) in a copy-pastable form.
- Any open questions with my recommended default, so I can just say "yes".

Avoid:

- Long preambles.
- Repeating the guide content back at me.
- Unrelated cleanup of `src/` or docs.

---

Begin with **Step 1: investigate the current state of inframe**. Tell me the
path to the inframe repo if it's not at `~/Workstation/MyGit/inframe` — I'll
correct you and you can re-read.
