# 外部第三方 skill 安装

本仓自己写的 skill 源码在 `content/<skill>/`，安装副本在 `.codex/skills/<skill>/`（被 `.gitignore` 排除，只在本机对账）。

另有两类 **外部第三方 skill** 是这套流程实际依赖的，但源码不进本仓：`baoyu-xhs-images`（小红书卡片）和 `huashu-design`（花叔设计）。原因是许可证与体积——`huashu-design` 约 31M，且是 Personal Use Only 许可；把这类第三方源码提交进本仓会把许可证和仓库体积一起带进协作面。

所以约定是：**本仓只记录来源与安装位置，不存源码**。清单见 `scripts/external-skills.json`，安装动作由 `scripts/install-external-skills.sh` 完成。

## 新机器上怎么装

```bash
git clone <本仓地址> && cd yangxingzhi-media-skills

# 1. 先看清单和当前缺什么（只读、不联网）
./scripts/install-external-skills.sh --list
./scripts/install-external-skills.sh --check

# 2. 预览要做什么（dry-run，默认模式）
./scripts/install-external-skills.sh

# 3. 真正安装（需联网访问 github.com）
./scripts/install-external-skills.sh --apply

# 4. 复核
./scripts/install-external-skills.sh --check
```

常用参数：

| 参数 | 作用 |
|---|---|
| `--check` | 只读检查各目标是否已装，不联网、不写入 |
| `--list` | 打印清单里的来源、subpath、目标、许可证 |
| `--apply` | 执行安装；不加则只 dry-run |
| `--only <name>` | 只处理一个 skill |
| `--force` | 覆盖已存在的安装 |
| `--link` | 实装一份（优先 `~/.agents/skills`），其余目标用相对软链，省体积 |

幂等：已存在且含 `SKILL.md` 的目标会跳过，重复执行是安全的。断网时拉取失败会直接退出并打印手动拷贝命令，不会留下半成品目录。

## 装到哪里

| 目标名 | 目录 |
|---|---|
| `workbuddy` | `~/.workbuddy/skills/<name>/` |
| `claude` | `~/.claude/skills/<name>/` |
| `codex` | `~/.codex/skills/<name>/` |
| `agents` | `~/.agents/skills/<name>/` |

哪些 skill 装到哪些运行时由清单里的 `targets` 决定，改清单即可，不用改脚本。当前：`baoyu-xhs-images` → workbuddy、codex；`huashu-design` → agents、claude。

## 和项目偏好文件的关系

项目级的偏好写在 `.baoyu-skills/<name>/EXTEND.md`（例如 macaron 配色、署名水印），这个文件**在本仓里、走 git**，另一台机器克隆后自动生效。安装脚本只写用户级技能目录，不碰 `.baoyu-skills/`，也不会覆盖 `EXTEND.md`。

也就是说：技能本体靠脚本装，项目偏好靠 clone 拿到。两边都不需要手工同步。

## 许可证提醒

- `huashu-design`：Personal Use Only。个人创作、派生可用（派生需在 README 注明来源）；公司或团队集成进工具链、商单交付、付费产品/课程需先取得作者 `alchaincyf`（花叔）书面授权。
- `baoyu-xhs-images`：上游目录内没有 LICENSE 文件，`SKILL.md` 只给了 homepage（`JimLiu/baoyu-skills`）。商单或对外交付前先确认授权。
- 脚本遇到这两类许可会打印 WARN，但不会阻断安装——判断和授权由使用者负责。

## 与既有校验脚本的区别

`scripts/validate_skills.sh` 检查的是本仓 `content/` 下的自有 skill（旧路径引用、成本敏感规则、文件完整性等），排除 `.codex/`，也不联网。

`install-external-skills.sh --check` 只回答“外部依赖装了没有”，不做内容校验。两者互不替代。
