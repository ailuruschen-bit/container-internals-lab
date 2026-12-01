# 番外：我对 GitHub Actions 的理解

开始学 CI/CD 时，我把 GitHub Actions 理解成一套按事件运行任务的机制。仓库把流程写在 `.github/workflows/` 下的 YAML 文件里，每份文件定义一个 Workflow。比如有代码推送或 PR 更新时，让 GitHub 自动跑一遍检查。

## 从事件到执行

- **Event** 决定何时启动 Workflow，写在 `on` 里。常见的有 `push` 和 `pull_request`。
- **Job** 是调度单位，**Runner** 是执行 Job 的环境。`runs-on: ubuntu-latest` 选择 GitHub 托管的 Ubuntu Runner，也可以用 `self-hosted` 选择自己管理的 Runner。每个 Job 单独调度，无依赖的 Job 可以并行，有依赖就用 `needs`，例如 `needs: check` 让当前 Job 等待 `check` 成功。
- **Step** 是 Job 里按顺序执行的一步。用 `run` 执行 Shell 命令，用 `uses` 调用现成的 **Action**。Action 像一个可复用的函数，可以用 JavaScript、Docker 容器或由多个步骤组成的 Composite Action 实现。用 `with` 给它传入参数。

我接触的第一个 Action 是 `actions/checkout`。它把与当前事件关联的代码检出到 Runner 的工作目录，后续步骤就能读取源码。

## 同一个 Job 中，什么能跨 Step？

每个 `run` Step 都启动自己的 Shell。前一个 Shell 里定义或 `export` 的变量不会传到下一个 Shell，不过写到工作目录里的文件可以继续使用。要给同一 Job 后续的 Step 设置变量，可以写入 `$GITHUB_ENV`。如果值在运行前就知道，也可以直接写在 Job 的 `env` 下。

下面这份 Workflow 先检出代码，再生成一个文件。最后一个 Step 同时读取这个文件和通过 `$GITHUB_ENV` 传下来的变量。

```yaml
name: Learn GitHub Actions
on: [push, pull_request]

permissions:
  contents: read

jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false

      - name: Prepare a file and a variable
        run: |
          export STEP_ONLY=local
          git rev-parse --short HEAD > revision.txt
          printf '%s\n' 'CHECK_MODE=demo' >> "$GITHUB_ENV"

      - name: Read the result
        run: |
          cat revision.txt
          printf 'CHECK_MODE=%s\n' "$CHECK_MODE"
          printf 'STEP_ONLY=%s\n' "${STEP_ONLY:-unset}"
```

最后一步会输出提交的短 SHA、`CHECK_MODE=demo` 和 `STEP_ONLY=unset`。这个例子和之前记的 Linux 环境变量是同一个道理。Shell 可以把变量传给自己的子进程，Runner 则是在步骤结束后读取 `$GITHUB_ENV`，再给后续步骤设置环境变量。

如果把最后一步拆成另一个 Job，`needs` 负责执行顺序。要把文件传过去，需要显式上传和下载 Artifact。
