# 单机 CI/CD 实操：从 PR 到 Compose 部署

我用前面的 Spring Boot + PostgreSQL 实验把交付流程串起来。开发者提交 PR，GitHub Actions 验证应用。合并后把镜像发布到 GitHub Container Registry（GHCR），部署服务器再用一条命令拉取指定版本、替换应用容器。

## 1. PR 测试，合并后发布

| 发生了什么 | 执行什么 |
|---|---|
| 向 `deploy` 分支提 PR 或更新 PR | Actions 构建镜像，用 Compose 启动应用和数据库，验证 `/messages` 可以写入并读回一条记录 |
| PR 合并到 `deploy` | 分支收到 `push`，Actions 重跑测试。测试通过后，发布 Job 从该提交构建镜像，用完整提交 SHA 打 Tag，再执行 `docker push` |
| 要更新部署服务器 | 脚本读取目标环境的配置文件，执行 `docker compose pull app`，再用 `up -d` 应用新版本 |

这里我把两个动作分开记。CI 用 **push** 上传镜像，服务器用 **pull** 下载镜像。示例的发布条件是部署分支收到推送，因此实际使用时应给 `deploy` 配置分支保护，要求通过 PR 合并，且 `test` 检查通过。

## 2. 案例文件

| 文件 | 在流程中的用途 |
|---|---|
| [Dockerfile](../../labs/docker-image-lab/04-java/springboot/Dockerfile) | 复用 Java 实验的多阶段构建。Maven 阶段打包 JAR，JRE 阶段用非 root 用户运行 |
| [compose.yaml](../../labs/docker-image-lab/06-single-host-cicd/compose.yaml) | 用 `APP_IMAGE` 指定应用版本。PostgreSQL 使用命名卷保存数据，数据库密码从 Secret 文件读取 |
| [GitHub Workflow](../../labs/docker-image-lab/06-single-host-cicd/github-workflow.yml) | 定义 `test` 和 `publish` 两个 Job，通过 `needs: test` 控制发布顺序。只有发布 Job 获得 `packages: write` |
| [环境配置模板](../../labs/docker-image-lab/06-single-host-cicd/.env.example) · [deploy.sh](../../labs/docker-image-lab/06-single-host-cicd/deploy.sh) | 服务器按目标环境选配置文件，脚本负责校验配置、拉取、启动和验证 |

要启用示例，在自己的实验仓库把 Workflow 模板放到 `.github/workflows/single-host.yml`，并保留上述构建目录。发布完成后，从 Actions 的 Job Summary 复制镜像引用。SHA Tag 便于对照源码，`@sha256:...` 引用可精确锁定推送的镜像。模板使用 GitHub 的 Ubuntu Runner，发布镜像面向 Linux amd64 服务器。

## 3. 在部署机用一条命令更新

部署机放好 `compose.yaml`、`deploy.sh` 和目标环境的配置文件。以 `.env.example` 为模板准备 `/etc/spring-single-host/prod.env`，填写端口、数据库名、用户名和密码文件的绝对路径。真实密码文件在服务器上单独准备，内容只写密码本身。运行应用的容器用户 UID 为 `10001`，要确保它可以读取挂载的 Secret，同时限制宿主机上谁能访问存放该文件的目录。私有 GHCR 镜像需要先用有读取权限的凭据登录。

把 `<release-image-ref>` 换成 Actions 输出的镜像引用，然后在部署机执行：

```bash
bash deploy.sh '<release-image-ref>' /etc/spring-single-host/prod.env
```

如果团队把目标环境文件存在私有对象存储，可由部署机先用自己的身份拉取对应文件，再交给同一个脚本。比如用 S3：

```bash
umask 077
env_file="$(mktemp)"
trap 'rm -f -- "$env_file"' EXIT
aws s3 cp s3://your-config-bucket/spring/prod.env "$env_file" &&
  bash deploy.sh '<release-image-ref>' "$env_file"
```

脚本先用 `--env-file` 解析配置，再拉取应用镜像。Compose 根据变更重建应用容器，数据库继续复用同一命名卷。脚本最后请求一次 `/messages`，能读到数据库才报部署成功。

如果要回滚应用，用上一版镜像引用再跑一次脚本即可。它沿用同一个数据库卷，所以涉及表结构变化时，回滚还得考虑旧代码能否兼容现有数据。单机只有一个应用副本，替换期间也会有短暂的不可用窗口。
