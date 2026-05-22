# From Conda to Pixi

> 一份面向实验室的迁移指南，重点讲清楚 **env-as-code** 与 **共享环境锁定** 两件事。

---

## 目录

- [0. 这份指南要解决什么](#0-这份指南要解决什么)
- [1. Env-as-Code：核心概念](#1-env-as-code核心概念)
- [2. Conda vs Pixi：心智模型与命令对照](#2-conda-vs-pixi心智模型与命令对照)
- [3. Pixi vs uv：什么时候用哪个](#3-pixi-vs-uv什么时候用哪个)
- [4. 从 Conda 迁移到 Pixi 的实操](#4-从-conda-迁移到-pixi-的实操)
- [5. 基于 Pixi 的 Shared 环境锁定方案](#5-基于-pixi-的-shared-环境锁定方案)
- [6. VS Code / Jupyter 集成](#6-vs-code--jupyter-集成)
- [7. 实验室迁移路线图](#7-实验室迁移路线图)
- [8. FAQ](#8-faq)
- [9. 参考资源](#9-参考资源)

---

## 0. 这份指南要解决什么

### 实验室目前的痛点

1. **共享 env 经常被搞坏**：所有人都能往 `/opt/miniforge3/envs/<shared>` 里 `pip install`，互相覆盖、互相破坏。
2. **没有可复现性**：env 是一年内零散 `conda install` 命令积累出来的结果。换一台机器、换一个人，没法重建。
3. **磁盘失控**：shared envs 目录里塞满了个人项目（默认 `envs_dirs` 第一个是 shared 目录，`conda create` 自动往里写）。
4. **升级即破坏**：要升级共享 env 的某个依赖？只能直接改，老用户的脚本可能立刻挂。
5. **新人难 onboarding**：拷别人的 env？没有标准流程。

### 这份指南的目标

- 让每个 lab-shared env 的"真相"存在 git 里（不在某个目录里）
- 让任何人在任何机器、任何时间都能**精确**重建一份 env
- 让 shared env 物理上不可改写，**强制**通过流程升级
- 让用户日常的 `conda activate xxx` / VS Code 选 kernel 体验**完全不变**

---

## 1. Env-as-Code：核心概念

> 这是整份指南的核心。后面所有工具（pixi）、流程（build 脚本）、约定（lockfile 入 git）都是 env-as-code 思想的具体实现。

### 1.1 名词来源

"Env-as-Code" 是 **Infrastructure-as-Code (IaC)** 思想在 Python/Conda 环境上的延伸。

IaC 的核心是：**让服务器的状态由 git 里的代码声明**，而不是由人手动操作的副作用积累出来。Terraform、Ansible、Kubernetes manifests 都是 IaC 的具体实现。

把同一个思想搬到 conda env：

> **Env-as-Code = env 的精确定义（哪些包、哪些版本、哪个 channel）写进 git 里的文件；env 物理目录只是这些文件"被构建"出来的产物，可丢、可重建。**

### 1.2 现状（imperative，"操作的积累"）

```bash
# 某天 shell history:
conda create -n inframe python=3.11
conda install -c conda-forge scanpy numpy=1.26
pip install -e .

# 三个月后某人补丁式装了点东西：
pip install some-fix

# 又过两个月：
conda install pytorch=2.2
```

**问题**：

- 这个 env 是这些命令一年累积的结果
- **没有人记得装了什么**
- **没法在另一台机器精确复刻**
- env 物理目录丢 = 数据丢
- 升级了某个包 = 不知道破坏了什么
- 装错了某个包 = 没法回滚

env 的"真相"只存在于 `envs/inframe/` 这一个目录里。这是脆弱的、不可审计的、不可分享的。

### 1.3 Env-as-Code（declarative，"声明真相"）

git 仓库里有：

```
inframe/
├── pyproject.toml         # 已有：inframe Python 包定义
├── pixi.toml              # 新增：env 的依赖声明（高层）
├── pixi.lock              # 新增：精确锁定（所有传递依赖到 build hash）
└── src/inframe/...
```

**真相 = `pixi.toml` + `pixi.lock` 这两个文件**。env 物理目录变成"用这两个文件构建出来的产物"。

任何人/机器：

```bash
git clone .../inframe.git
cd inframe
git checkout v0.5.6
pixi install
```

→ 得到**完全相同的 env**，包到二进制 build hash 都一致。

env 物理目录丢了？重跑这一行命令，几分钟回来。

### 1.4 三个关键文件的角色

| 文件 | 角色 | 谁写 |
|---|---|---|
| `pixi.toml`（或 `pyproject.toml` 的 `[tool.pixi.*]`） | **高层依赖声明** —— 你 care 的包和版本约束，比如 `python = "3.11.*"`, `scanpy = "1.10.*"` | 人手写 |
| `pixi.lock` | **精确锁文件** —— 200+ 个传递依赖的精确版本、channel URL、build hash | pixi 自动生成 |
| `pyproject.toml` 的 `[project]` 段 | **Python 包本身的元信息** —— 包名、版本、入口点、Python 依赖 | 人手写 |

### 1.5 Env-as-Code 带来的好处

1. **可复现** —— 同一个 lockfile，任意时间、任意机器，环境一致。
2. **可审计** —— `git log pixi.lock` 看历史；`git diff pixi.lock` 看升级了什么。
3. **可回滚** —— `git checkout v0.5.6` 就能拿回旧 env。
4. **可分享** —— 新人 / 合作者 `git clone && pixi install`，没有"拷 wenruiwu 的 env"。
5. **可并存** —— `lab-inframe-0.5.6` 和 `lab-inframe-0.5.7` 同时存在，老用户脚本不被打断。
6. **env 变成"缓存"而非"数据"** —— 物理丢失零损伤（lockfile 还在 git）。
7. **降低 RAID0 / scratch 风险** —— 不怕磁盘坏，几分钟从 lockfile 重建。

### 1.6 Env-as-Code 的代价

1. **写 `pixi.toml` 要花时间** —— 一个 env 30 分钟左右。
2. **升级包要走流程** —— 不能再"直接 `pip install` 改 shared env"，要改 `pixi.toml` → lock → rebuild → tag。
3. **思维转变** —— 从"env 是中央资产"变成"env 是项目附属物"。

但这些代价**只 lab admin 承担**。终端用户日常 `conda activate` 体验不变。

---

## 2. Conda vs Pixi：心智模型与命令对照

### 2.1 心智模型对比

| 维度 | Conda | Pixi |
|---|---|---|
| **核心抽象** | env（环境） | project（项目） |
| **env 在哪** | `/opt/miniforge3/envs/NAME`（全局） | `<project>/.pixi/envs/default`（项目内） |
| **env 怎么定义** | 命令历史 / `environment.yml` | `pixi.toml` 或 `pyproject.toml` |
| **lockfile** | 没有（要 `conda-lock` 后才有） | `pixi.lock`，自动维护 |
| **常态目录** | 任意 cwd | 必须 cd 进 project 目录 |
| **多 env 同项目** | 不支持 | 原生支持（dev / gpu / cpu 等 feature 组合） |
| **任务定义** | 没有 | `[tasks]` 段，类似 npm scripts |

**核心心智转变**：

- conda 的世界里 env 是**第一等公民**，项目代码是 env 的客户。
- pixi 的世界里项目是**第一等公民**，env 是项目的附属。

这个转变和 Python 生态的整体走向一致（参考 npm、cargo、go module —— 都是 project-centric）。

### 2.2 安装工具本身

| 任务 | Conda | Pixi |
|---|---|---|
| 装工具 | 装 miniforge installer | `curl -fsSL https://pixi.sh/install.sh \| bash` |
| 升级工具 | `conda update conda` | `pixi self-update` |

### 2.3 创建 / 进入环境

| 任务 | Conda | Pixi |
|---|---|---|
| 新建一个 env/project | `conda create -n foo python=3.11` | `pixi init foo`（建一个目录含 pixi.toml）|
| 在已有目录初始化 | — | `pixi init`（当前目录变成 pixi project）|
| 从已有 Python 项目改造 | `conda env create -f environment.yml` | `pixi init --pyproject` |
| 进入环境（开 subshell） | `conda activate foo` | `cd foo && pixi shell` |
| 退出 | `conda deactivate` | `exit` |
| 不进环境跑一条命令 | `conda run -n foo python x.py` | `cd foo && pixi run python x.py` |
| 同项目多个 env | 不支持 | `pixi shell -e dev` / `pixi run -e gpu ...` |

### 2.4 包管理

| 任务 | Conda | Pixi |
|---|---|---|
| 加 conda 包 | `conda install scanpy` | `pixi add scanpy` |
| 加 PyPI 包 | `pip install foo`（要先 activate） | `pixi add --pypi foo` |
| 加固定版本 | `conda install scanpy=1.10.1` | `pixi add scanpy=1.10.1` |
| 加 dev-only 包 | 另开一个 env | `pixi add --feature dev pytest` |
| 删包 | `conda remove scanpy` | `pixi remove scanpy` |
| 列已装包 | `conda list` | `pixi list` |
| 搜包 | `conda search scanpy` | `pixi search scanpy` |
| 升级所有包 | `conda update --all` | `pixi update` |
| 升级单个包 | `conda update scanpy` | `pixi update scanpy` |

### 2.5 Channels

| 任务 | Conda | Pixi |
|---|---|---|
| 全局加 channel | `conda config --add channels conda-forge` | 编辑 `~/.config/pixi/config.toml` |
| 项目加 channel | 改 `environment.yml` | 改 `pixi.toml` 的 `channels = [...]` |

### 2.6 Lockfile 与重建

| 任务 | Conda | Pixi |
|---|---|---|
| 生成 lockfile | `conda-lock lock -f environment.yml -p linux-64`（手动） | **自动** —— 任何 `pixi add/remove/update` 都更新 `pixi.lock` |
| 从 lockfile 重建 | `conda-lock install -n foo -f conda-lock.yml` | `pixi install` |
| 跨平台 lock | 多次执行 `-p linux-64 -p osx-arm64` | `pixi.toml` 里声明 `platforms = ["linux-64", "osx-arm64"]`，一次 lock 全有 |

### 2.7 删除与清理

| 任务 | Conda | Pixi |
|---|---|---|
| 删 env | `conda env remove -n foo` | `rm -rf .pixi/`（或 `pixi clean`） |
| 清缓存 | `conda clean -a` | `pixi clean cache` |

### 2.8 任务（Pixi 独有，类似 npm scripts）

`pixi.toml`：

```toml
[tasks]
test = "pytest tests/"
lint = "ruff check ."
notebook = "jupyter lab --no-browser"
```

```bash
pixi run test          # 等同 conda activate && pytest tests/
pixi run notebook
```

Conda 没有对应物，要自己写 Makefile 或 shell alias。

### 2.9 没有 1:1 对应的（重要注意点）

1. **`conda env list` 没对应物**。pixi 的 env 散在各项目目录下，没有全局注册表。
   - 但 lab 用 [build 脚本](scripts/build_lab_env.sh) 把 pixi 产物搬到 `/opt/miniforge3/envs/` 后，依然可以 `conda env list` 看到。

2. **conda 的 base env**。pixi 没有这个概念，每个 project 独立。

3. **conda 的全局 activate**。`conda activate foo` 在任何目录都能跑。pixi 必须先 `cd` 到 project 目录。
   - 但 lab 走 build 脚本之后，shared env 物理位置是 conda envs/，所以 `conda activate lab-foo` 还能正常工作。

---

## 3. Pixi vs uv：什么时候用哪个

最短答案：

> **uv = Python-only（PyPI）。Pixi = Python + conda（conda-forge / bioconda / nvidia / 等所有 channel）。**

### 3.1 决策树

```text
要装的包全是纯 Python + 在 PyPI 上有？
├── 是  → uv（更快、社区在飞）
└── 否  → pixi
```

### 3.2 生信 / 影像 / ML 实验室常见依赖

| 依赖类型 | 例子 | uv 能装？ | pixi 能装？ |
|---|---|---|---|
| 纯 Python（PyPI 上有 wheel） | `requests`, `pandas`, `pydantic` | ✅ | ✅ |
| 科学 Python | `scanpy`, `numpy`, `scipy` | ✅（PyPI 有 wheel） | ✅ |
| PyTorch + CUDA | `pytorch=2.2`, `pytorch-cuda=12.1` | ⚠️（PyPI 有 wheel 但 CUDA runtime 依赖偶尔不全） | ✅（conda 装最稳） |
| 命令行二进制工具 | `samtools`, `salmon`, `bwa`, `deeptools` | ❌ | ✅（bioconda channel） |
| R 和 R 包 | `r-base`, `r-ggplot2`, `r-seurat` | ❌ | ✅ |
| 系统级依赖 | `cmake`, `gcc`, `libgomp` | ❌ | ✅ |

生信 / 影像 lab 几乎所有项目都涉及前面表里至少一个"uv 装不了"的东西。**所以 lab 整体走 pixi。**

### 3.3 什么时候 uv 是更好的选择

如果有一个**纯 Python 的应用或库**项目，所有依赖都在 PyPI（比如一个 FastAPI 服务、一个解析 fastq 的纯 Python CLI），那个项目用 uv 是合适的。但**目前 lab 没这样的项目**，所以全员 pixi。

### 3.4 能不能混着用？

技术上可以（pixi 内可以再跑 uv），但**没必要**。Pixi 自己已经能 `pixi add --pypi some-pkg` 调用类似 uv 的快速 pip 安装。一站式更简单。

---

## 4. 从 Conda 迁移到 Pixi 的实操

### 4.1 安装 pixi

```bash
curl -fsSL https://pixi.sh/install.sh | bash
# 跟着提示把 ~/.pixi/bin 加进 PATH
exec $SHELL
pixi --version
```

### 4.2 场景 A：开始一个全新项目

```bash
pixi init my-analysis
cd my-analysis
pixi add python=3.11 scanpy jupyter
pixi shell                       # 等同 conda activate
# 退出
exit
```

生成的目录：

```text
my-analysis/
├── pixi.toml          # 你的依赖声明
├── pixi.lock          # 自动生成的锁文件
└── .pixi/             # pixi 内部状态（gitignore 掉）
```

`.gitignore` 该加一行：

```text
.pixi/
```

### 4.3 场景 B：把现有 conda env 迁过来

假设你有 `inframe_0.5.6` 这个 conda env，想 env-as-code 化。

**步骤 1：导出高层依赖列表**

```bash
conda activate inframe_0.5.6
conda env export --from-history > /tmp/inframe-deps.yml
```

`--from-history` 只列出你显式装过的包（约 10-20 个），不列传递依赖。这是 lockfile 之前的"高层声明"。

人工 review 一下 `/tmp/inframe-deps.yml`：
- 删掉你不真正 care 的版本约束（让 pixi 后面 resolve）
- 区分 conda 包和 pip 包

**步骤 2：建一个 pixi project**

进入 inframe 的 git 仓库根目录（**不要**在 conda env 目录里）：

```bash
cd ~/projects/inframe
pixi init --pyproject     # 用现有 pyproject.toml，加 [tool.pixi.*] 段
```

或者：

```bash
pixi init                  # 新建 pixi.toml，与 pyproject.toml 并列
```

**步骤 3：把高层依赖手工搬过来**

编辑 `pyproject.toml`（或 `pixi.toml`），把刚才导出的依赖加进 `[tool.pixi.dependencies]`：

```toml
[tool.pixi.workspace]
channels = ["conda-forge", "bioconda", "pytorch", "nvidia", "nodefaults"]
platforms = ["linux-64"]

[tool.pixi.dependencies]
python = "3.11.*"
scanpy = "1.10.*"
numpy = "1.26.*"
pytorch = "2.2.*"
pytorch-cuda = "12.1.*"
pip = "*"

[tool.pixi.pypi-dependencies]
inframe = { path = ".", editable = true }     # 装 inframe 自己
some-pip-only-pkg = "==1.0.0"

[tool.pixi.tasks]
test = "pytest tests/"
notebook = "jupyter lab --no-browser --ip=0.0.0.0"
```

**步骤 4：lock + install**

```bash
pixi install        # 自动 lock，自动建 .pixi/envs/default
```

第一次 lock 会跑 30 秒到几分钟（取决于依赖数量）。看到 `pixi.lock` 文件生成即成功。

**步骤 5：验证**

```bash
pixi run python -c "import inframe; print(inframe.__version__)"
pixi run test
```

**步骤 6：提交**

```bash
git add pyproject.toml pixi.lock .gitignore
git commit -m "Add pixi env definition"
git tag v0.5.6      # 把这个 env 的版本固化
```

### 4.4 场景 C：纯 Python 包发布到 PyPI

如果你的 inframe 之后想发到 PyPI 给外部人用：

- `[project]` 段（标准 `pyproject.toml`）描述发到 PyPI 时的元信息和**最低**依赖
- `[tool.pixi.*]` 段描述 lab 内部开发/使用时的**精确**依赖

外部人 `pip install inframe` 走 `[project]`；lab 内部走 `pixi install`。两套和谐共存。

---

## 5. 基于 Pixi 的 Shared 环境锁定方案

> 这一章是 lab 用 pixi 的关键收益。不是为了让用户学 pixi 命令，是为了让 shared env 真正稳定。

### 5.1 设计目标

| 需求 | 实现方式 |
|---|---|
| Shared env 物理上不可被普通用户修改 | `chmod -R a-w` 锁定权限 |
| Shared env 的"真相"在 git 里 | `pixi.toml + pixi.lock` 入 git |
| Shared env 可以版本并存（v0.5.6 + v0.5.7） | 命名带版本号；每版本独立目录 |
| 用户日常用法不变 | env 物理位置放在 `/opt/miniforge3/envs/`，`conda activate lab-foo` 照常工作 |
| 跨机器一致（darthvader + bobafett） | 同一 lockfile 各机器 build 一份；物理两份，逻辑等价 |
| 升级有显式流程 | 改 pixi.toml → lock → tag → rebuild |
| `/scratch` RAID0 风险可控 | env 丢失 = 重新 build 几分钟 |

### 5.2 整体架构

```text
+---------------------------------------------------------------+
|  Git: inframe 仓库（env 的"真相"）                            |
|                                                               |
|  inframe/                                                     |
|  ├── pyproject.toml         <- [tool.pixi.*] 段为 env 声明     |
|  ├── pixi.lock              <- 精确锁文件，进 git              |
|  └── src/inframe/...                                          |
|                                                               |
|  tags: v0.5.4, v0.5.5, v0.5.6, ...                            |
+----------------------------+----------------------------------+
                             |
                             | git clone & checkout <tag>
                             v
+---------------------------------------------------------------+
|  Build 流程（lab admin 执行，每台机器跑一次）                  |
|                                                               |
|  scripts/build_lab_env.sh <repo> <tag>                        |
|    ├── git clone --branch <tag>                               |
|    ├── pixi install                                           |
|    ├── 移动到 /opt/miniforge3/envs/lab-<repo>-<version>/      |
|    ├── 注册成全局 Jupyter kernel                              |
|    └── chmod -R a-w  (锁定权限，连 owner 也不能改)            |
+----------------------------+----------------------------------+
                             |
                             v
+---------------------------------------------------------------+
|  终端用户的体验（什么都没变）                                  |
|                                                               |
|  $ conda activate lab-inframe-0.5.6                           |
|  $ jupyter lab           # 或 VS Code 选 kernel "inframe 0.5.6"|
+---------------------------------------------------------------+
```

### 5.3 命名约定

| 类型 | 命名 | 示例 |
|---|---|---|
| Lab-curated shared env | `lab-<tool>-<version>` | `lab-inframe-0.5.6`, `lab-cellseg-2024.06` |
| 个人 env | `<user>-<topic>` 或不限 | `wenruiwu-test`, `cosmx_feature` |
| 物理位置 | `/opt/miniforge3/envs/<name>` | 同上 |

只命名 `lab-` 前缀就足够：用户 `conda env list` 一眼能区分哪些是 lab 维护的（不可改）、哪些是个人的（可改）。

### 5.4 权限模型

| 角色 | 能做什么 | 不能做什么 |
|---|---|---|
| 所有 lab 用户 | 读、激活 `lab-*` env；正常用包 | 写 `lab-*` env（被 `chmod -R a-w` 拦） |
| Lab admin（root via sudo） | 跑 `build_lab_env.sh` 新建 / 升级 | （不应直接修改已有 env，应走 rebuild） |
| 普通用户的个人 env | 完全自己控制 | — |

**关键点**：访问控制**不靠 group ownership 信任**（容易出错），靠 **filesystem permission 强制**（`a-w` 任何人都不能写，包括 owner）。要改？显式 `chmod -R u+w` 一次，改完再锁回去 —— 让"修改"变成显式动作。

### 5.5 Build 脚本

参考 [`scripts/build_lab_env.sh`](scripts/build_lab_env.sh)。核心逻辑：

```bash
#!/usr/bin/env bash
set -euo pipefail

REPO_URL=$1                              # git@github.com:JiangLab/inframe.git
TAG=$2                                   # v0.5.6
ENV_BASE=${ENV_BASE:-/opt/miniforge3/envs}

REPO_NAME=$(basename "${REPO_URL%.git}") # inframe
ENV_NAME="lab-${REPO_NAME}-${TAG#v}"     # lab-inframe-0.5.6
ENV_PATH="${ENV_BASE}/${ENV_NAME}"

[[ -e "$ENV_PATH" ]] && { echo "$ENV_PATH already exists"; exit 1; }

WORK=$(mktemp -d)
trap "rm -rf $WORK" EXIT

# 1) 拉对应 tag
git clone --depth 1 --branch "$TAG" "$REPO_URL" "$WORK/src"
cd "$WORK/src"

# 2) 用 pixi 从 lockfile 建 env
pixi install

# 3) 把 pixi 产物移到 lab 标准位置（/opt/miniforge3/envs/）
sudo mv .pixi/envs/default "$ENV_PATH"

# 4) 注册成全局 Jupyter kernel
sudo "$ENV_PATH/bin/python" -m ipykernel install \
    --prefix /opt/miniforge3 \
    --name "$ENV_NAME" \
    --display-name "${REPO_NAME} ${TAG}"

# 5) 强制 immutable
sudo chmod -R a-w "$ENV_PATH"

echo "OK: $ENV_NAME built at $ENV_PATH (read-only)"
```

### 5.6 升级 / 发新版的流程

假设要发 inframe v0.5.7（升级了 scanpy）：

```bash
# 在 inframe 仓库（开发机/Mac/任意地方）
cd ~/projects/inframe

# 改依赖
$EDITOR pyproject.toml          # 改 scanpy = "1.11.*"

# 让 pixi 重新 lock
pixi update scanpy              # 或 pixi install --force

# 验证 env 可用
pixi run test

# 提交 + 打 tag
git add pyproject.toml pixi.lock
git commit -m "Bump scanpy to 1.11"
git tag v0.5.7
git push origin main v0.5.7
```

然后在 darthvader：

```bash
sudo /opt/JiangLabServer/scripts/build_lab_env.sh \
    git@github.com:JiangLab/inframe.git v0.5.7
# 产生 /opt/miniforge3/envs/lab-inframe-0.5.7（与 0.5.6 并存）
```

bobafett 同上。两台机器上 `lab-inframe-0.5.7` 因为来自同一个 lockfile，包级别完全一致。

老用户脚本里 `conda activate lab-inframe-0.5.6` **完全不受影响**，因为 0.5.6 物理 env 还在。

### 5.7 删除老版本（释放磁盘）

```bash
# 确认没人在用
sudo lsof +D /opt/miniforge3/envs/lab-inframe-0.5.4 2>/dev/null
# 删
sudo chmod -R u+w /opt/miniforge3/envs/lab-inframe-0.5.4
sudo rm -rf /opt/miniforge3/envs/lab-inframe-0.5.4
# 删 Jupyter kernel 注册
sudo rm -rf /opt/miniforge3/share/jupyter/kernels/lab-inframe-0.5.4
```

env 丢了无所谓 —— git 里有 `v0.5.4` tag + lockfile，将来想 rebuild 一行命令。

### 5.8 用户 `.condarc` 配套设置

让用户的个人 env 默认进自己 `$HOME`（不再污染 shared）：

```yaml
# ~/.condarc
envs_dirs:
- ~/.conda/envs                  # 默认进这里（个人）
- /opt/miniforge3/envs           # 备选，仅作为 read 来源（shared / lab-*）
pkgs_dirs:
- ~/.conda/pkgs
- /opt/miniforge3/pkgs
channels:
- conda-forge
- nodefaults
```

可以通过 ansible 给所有 lab 用户的 `$HOME/.condarc` 渲染一份初始版本。

---

## 6. VS Code / Jupyter 集成

### 6.1 VS Code Remote SSH + Pixi

Lab 大家最常用的工作方式：在 Mac/笔记本上开 VS Code → SSH 进 darthvader → 开 notebook。

**两种 kernel 发现路径**：

1. **原生 pixi 项目**：开 VS Code 时直接打开 pixi project 目录（含 `pixi.toml`）。Python 扩展会自动发现 `.pixi/envs/default/bin/python`，kernel 选择器里能看到。
2. **全局 Jupyter kernel 注册**：build 脚本里那步 `python -m ipykernel install --prefix /opt/miniforge3` 会把 env 注册成系统级 Jupyter kernel，**任何 notebook 任何目录**都能在 kernel 选择器里看到 `lab-inframe-0.5.6`。

**推荐 lab 走第 2 种**，因为：
- 用户不一定在 inframe 项目目录里写 notebook
- 注册一次终身有效（直到 env 删除）
- 用户体验和 conda env 完全一致

### 6.2 用户视角下的 notebook 体验

```text
打开 notebook → 右上角 kernel selector →
看到列表：
  - Python 3.11 (lab-inframe-0.5.6)
  - Python 3.11 (lab-cellseg-2024.06)
  - Python 3.12 (my-personal-env)
  ...
选哪个就用哪个，和现在体验一样。
```

### 6.3 Shell 视角下

```bash
# 完全和现在一样：
conda activate lab-inframe-0.5.6
jupyter lab
# 或
python my-script.py
```

因为 build 脚本把 pixi 产物搬到了 conda envs 目录，所以**conda 命令照常工作**。

---

## 7. 实验室迁移路线图

### Phase 0 — 准备（不动现状）

- [ ] 这份指南分享给 lab 成员
- [ ] 选一个 pilot env（推荐 `inframe`，因为是你自己开发的，最了解）
- [ ] Lab admin 在自己 Mac 装 pixi 试用一周

### Phase 1 — Pilot：inframe env-as-code 化

- [ ] 在 inframe 仓库 `pyproject.toml` 加 `[tool.pixi.*]` 段
- [ ] `pixi install` 生成 `pixi.lock`
- [ ] 验证 env 可用、tests 通过
- [ ] commit + tag `v0.5.6`（或当前版本号）
- [ ] 写 `scripts/build_lab_env.sh` 进 JiangLabServer 仓库
- [ ] 在 darthvader 上跑一次 build，产出 `/opt/miniforge3/envs/lab-inframe-0.5.6`
- [ ] 邀请 1-2 个 lab 成员试用新 env，反馈

### Phase 2 — 推广

- [ ] 写一份用户向短文档（"如何用 lab-* env"，给非技术成员）
- [ ] 给其它 shared env 逐个做 env-as-code（cellseg, SCVA, salmon, samtools, deeptools, ...）
- [ ] ansible 渲染 `/etc/skel/.condarc`，新用户默认 envs_dirs 顺序正确
- [ ] ansible 渲染所有现有用户 `$HOME/.condarc`（要小心，先 backup）

### Phase 3 — 基础设施清理

- [ ] **前置条件**：所有 lab-shared env 都已 env-as-code 化（lockfile 在 git）
- [ ] 把 `/home/miniforge3` 迁到 `/scratch/miniforge3`（释放 326G）
- [ ] 把 `/home/miniconda3` 同样迁到 `/scratch/miniconda3`（释放 191G）
- [ ] 重做 symlink：`/opt/miniforge3 → /scratch/miniforge3`
- [ ] 删除老的 `/home/miniconda3` `/home/miniforge3`
- [ ] `/home` 占用率应回到 ~5%

### Phase 4 — bobafett

- [ ] bobafett 装 miniforge3 到 `/scratch/miniforge3`（或 `/opt`，看分区情况）
- [ ] 用同一个 build 脚本 build 所有 lab-shared env（同 lockfile 保证一致）
- [ ] 用户在 bobafett 上感觉和 darthvader 一致

### Phase 5 — 持续维护

- [ ] 季度审计：哪些 env 没人用了、可以删
- [ ] 升级流程文档化
- [ ] 把 build 脚本接入 CI，PR 合并自动 build new tag

---

## 8. FAQ

### Q1: 我的现有 conda env 还能用吗？

完全可以。Pixi 不会动你的现有 conda env。lab 推进 env-as-code 是一个**新加的层**，老 env 还在原地。

### Q2: 我要不要把我的个人 env 也迁到 pixi？

不强求。Pixi 只对"想要可复现 / 想要分享 / 想要长期维护"的 env 有价值。你的临时试验 env 用 conda 也很好。

### Q3: 我能不能继续用 `conda activate`？

可以。Lab-shared env 在 `/opt/miniforge3/envs/` 里，`conda activate lab-foo` 和以前一样工作。Pixi 只在 build 时被 admin 用到，对用户透明。

### Q4: VS Code 选 kernel 还正常吗？

正常。Lab-shared env 在 build 时会注册成全局 Jupyter kernel，VS Code Python 扩展能看到。

### Q5: 我能给 lab-shared env 装一个包吗？

**不能直接装**（`chmod -R a-w` 拦着）。两种正确做法：
1. **临时**：在 env 上面建一个个人 env（`pixi init my-foo && pixi add ...`），把 lab-foo 作为依赖。
2. **长期**：给对应 git 仓库提 PR 改 `pyproject.toml`，让 admin merge、build 新 tag。

### Q6: 如果 lockfile 在 git 里冲突了怎么办？

`pixi.lock` 是机器生成的，正常情况你不应该手动改它。冲突时：
1. 解决 `pyproject.toml` 的冲突（人工 merge 依赖声明）。
2. 删除冲突的 `pixi.lock`。
3. 跑 `pixi install`，让 pixi 重新生成。
4. commit。

### Q7: pixi 装的包路径在哪里？

默认在 `<project>/.pixi/envs/default/`。但 lab build 脚本会把它**移动**到 `/opt/miniforge3/envs/lab-<name>-<version>/`，符合 conda 习惯路径。

### Q8: pixi 比 conda 快多少？

Solver 通常快 5-10×。从 lockfile install（不需要 solve）则快几十倍。一个 200 依赖的 env：
- conda solve + install：5-10 分钟
- pixi lock（一次）：30 秒
- pixi install from lock：1-2 分钟

### Q9: pixi 支持私有 conda channel 吗？

支持。`pixi.toml` 的 `channels = [...]` 可以填私有 URL，类似 conda。

### Q10: 我开发的不是 Python 包，是几个分析 notebook，要不要用 pixi？

如果只是几个一次性 notebook，conda 直接装一个 env 用最简单，不需要 pixi。
如果 notebook 会长期维护、想要可复现、想分享给其他 lab 成员跑，那 pixi project + lockfile 是值得的。

### Q11: 那 `conda-lock` 不也能做 env-as-code 吗？为啥选 pixi？

可以做，但 pixi 体验更好：
- lockfile 自动维护（conda-lock 要手动跑）
- 项目-环境绑定（conda-lock 是松耦合）
- 自带 tasks 系统
- 速度更快
- 多平台 lock 一个文件搞定
- 由 mamba 团队（Prefix）维护，社区活跃

但 conda-lock 在"只想给 conda 加 lockfile，其他都不变"的场景下也是合理选择。两种思路都对，pixi 是更彻底的方案。

### Q12: pixi 会替代 conda 吗？

不会"替代"，pixi 和 conda 都是访问 conda channel 的 client，背后的包生态、channel 都是同一个。Pixi 是**新一代 client**，提供更好的 DX。Conda 还会继续维护。

---

## 9. 参考资源

- **Pixi 官方文档**：<https://pixi.sh/latest/>
- **Pixi GitHub**：<https://github.com/prefix-dev/pixi>
- **Conda-forge channel**：<https://conda-forge.org/>
- **Pixi tutorial（官方）**：<https://pixi.sh/latest/tutorials/python/>
- **uv vs pixi 讨论**：<https://pixi.sh/latest/misc/FAQ/>
- **conda-lock**（备选）：<https://github.com/conda/conda-lock>
- **Astral 的 uv**：<https://github.com/astral-sh/uv>

---

*本指南面向 JiangLab 内部使用。问题与建议：在仓库提 issue 或直接在 Slack 找 admin。*
