# WubiKit（五笔一键配置）— 1.0.0

一个命令把“五笔·拼音”混输配置好：默认用 Rime（中州韵），GNOME（IBus）与其他桌面（Fcitx5）共用同一套设置；四码不自动上屏、输入法顺序/默认、环境变量、自启动——以后在任何 Linux 上一条命令装好。

One command sets up Wubi “Pinyin” mixed input: Rime (Midsummer Rime) by default, shared by GNOME/IBus and other desktops (Fcitx5); four codes no longer auto-commit, input method order/default, GTK/Qt environment variables, and autostart.

- 项目：`WubiKit`，命令：`wubikit`（小写，便于输入）
- 版本：1.0.0（首个公开版本）
- 许可证：MIT

---

## 安装 / Install

### 一条命令 / One command

```bash
curl -fsSL https://raw.githubusercontent.com/ShallowWaterLab/WubiKit/main/install.sh | bash
wubikit install
```

`install.sh` 把 `wubikit` 装到 `~/.local/bin/`（无需管理员权限，不改系统文件）。如果 `~/.local/bin` 不在 `PATH`，安装脚本会提示如何添加。安装依赖需要 `sudo`：工具会先说明再调用；非交互环境（如 `curl | bash`）无法输入密码时会提示改为在终端运行，配置仍会写入用户目录。

### 从源码 / From source

```bash
git clone https://github.com/ShallowWaterLab/WubiKit.git
cd WubiKit
./install.sh          # 把本地 wubikit 装到 ~/.local/bin
wubikit install
```

### 配置 / Configuration

```bash
wubikit install                     # 默认：Rime 五笔·拼音，框架自动（GNOME->IBus，其他->Fcitx5）
wubikit install --engine table      # 旧行为：fcitx5 内置五笔（仅非 GNOME；GNOME 会拒绝）
wubikit install --framework both    # 两个 Rime 目录都写（保证一致）
wubikit install --no-gnome-source   # 只配置输入法，不改 GNOME 输入源
wubikit status                      # 查看状态
wubikit uninstall                   # 恢复备份并删除本工具写入的文件
```

安装依赖时需要 `sudo`：工具会先说明再调用；非交互环境无法输入密码时会提示改为在终端运行。

---

## 选项 / Options

| 选项 / Option | 说明 / Description |
|---|---|
| `wubikit install` | 默认：Rime“五笔·拼音” + 自动框架（GNOME→IBus/ibus-rime，其他→Fcitx5/fcitx5-rime），写 Rime 配置、按需写 fcitx5 profile/环境变量/自启动，GNOME 时默认只保留 `('ibus','rime')` 与 `('xkb',...)`（rime 首位，移除其他 IBus 输入源），重启并在线核验 |
| `--engine rime\|table` | `rime`：Rime“五笔·拼音”（默认）；`table`：fcitx5 内置五笔（v1 行为，仅非 GNOME；GNOME 拒绝） |
| `--framework auto\|ibus\|fcitx5\|both` | 自动/覆盖框架。GNOME 上 rime 始终配 IBus 侧（GNOME 输入源用 ibus-rime），再按此选项配 fcitx5；`both` 写两个 Rime 目录 |
| `--no-gnome-source` | 不修改 GNOME 输入源（默认只保留 `('ibus','rime')` 与 `('xkb',...)`，移除其他 IBus 输入源） |
| `--keep-gnome-sources` | 保留其他 GNOME 输入源（`('ibus','rime')` 仍置第一位）；默认移除其他 IBus 输入源 |
| `--autoselect` | 保留四码自动上屏：rime 写 `speller/auto_select: true`；table 不写 wbx 覆盖（若之前有则移除） |
| `--no-env` | 不写 `~/.config/environment.d/fcitx5.conf` |
| `--no-autostart` | 不写 `~/.config/autostart/org.fcitx.Fcitx5.desktop` |
| `--xfce-only` | 自启动加 `OnlyShowIn=XFCE;`，只在 XFCE 自动启动（GNOME+both 也写，仅限 XFCE；env 仍按规则） |
| `wubikit status [--live]` | 显示引擎/当前框架、两个 Rime 目录的方案列表与 `auto_select` 实际值、GNOME 输入源、各文件是否配置；`--live` 额外显示 fcitx5 运行状态 |
| `wubikit uninstall` | 恢复备份并删除本工具写入的文件（含 GNOME 输入源备份），删除状态文件 |
| `--help` / `--version` | 帮助 / 版本（1.0.0） |

幂等：重复运行不会出错、不重复备份、不堆积配置（内容已是最新时跳过）。

---

## 它改了什么 / What it changes

### 1. 依赖 / Dependencies

按发行版用 `apt` / `dnf` / `pacman` / `zypper` 安装：

- Rime 引擎：`rime-data-wubi`、`rime-data-pinyin-simp`（“五笔·拼音”依赖拼音词典，**必须**装），以及所选框架的 `ibus-rime` / `fcitx5-rime`，守护进程 `ibus` / `fcitx5`；用 fcitx5 时一并装 GTK/Qt 前端（缺失不致命）。
- table 引擎：`fcitx5`、`fcitx5-chinese-addons`（含 `wbx`/拼音）。
- 其他发行版给出对应包名；识别不了就明确提示需要哪些包并跳过安装步骤。

### 2. Rime 配置（只写 `*.custom.yaml`，不改发行版自带文件）

写入 IBus 的 `~/.config/ibus/rime/` 和/或 Fcitx5 的 `~/.local/share/fcitx5/rime/`：

`default.custom.yaml`：
```yaml
patch:
  schema_list:
    - schema: wubi_pinyin
  menu/page_size: 5
```

`wubi_pinyin.custom.yaml`：
```yaml
patch:
  speller/auto_select: false
```

`--autoselect` 时把 `wubi_pinyin.custom.yaml` 写成 `speller/auto_select: true`。只打补丁，不修改发行版自带文件；不内置、不下载任何第三方码表（如极点）。你可以自己把码表/方案放进 Rime 用户目录，并在 `default.custom.yaml` 的 `schema_list` 里追加（写入前有备份，`uninstall` 可恢复）。

### 3. fcitx5 输入法列表（rime 模式）

`~/.config/fcitx5/profile` 只留 `keyboard-us`（`Layout=us`，即 Default Layout=us）和 `rime`，`DefaultIM=rime`。table 模式保留 v1：`keyboard-us → wbx → pinyin`，`DefaultIM=wbx`，并写 `~/.local/share/fcitx5/inputmethod/wbx.conf`（把系统 `wbx.conf` 整份复制后把 `AutoSelect=True` 改成 `False`）。

### 4. GNOME 输入源（默认就改，`--no-gnome-source` 跳过）

先把 `org.gnome.desktop.input-sources sources` 的原值备份到 `~/.local/state/wubikit/gnome-sources.bak`。默认只保留 `('ibus','rime')` 并把它放在第一位，同时保留 `('xkb',...)` 输入源（保持原序）；其他 IBus 输入源被移除。`--keep-gnome-sources` 改为保留其他输入源，只把 `('ibus','rime')` 挪到第一位。`--no-gnome-source` 完全不修改。

示例（默认 trim）：

```
[('ibus','table:wubi-jidian86'), ('ibus','table:wubi-haifeng86')]
  -> [('ibus','rime')]

[('ibus','table:a'), ('xkb','us'), ('ibus','table:b'), ('xkb','ru'), ('ibus','rime')]
  -> [('ibus','rime'), ('xkb','us'), ('xkb','ru')]
```

`--keep-gnome-sources` 示例：

```
[('ibus','table:a'), ('ibus','rime'), ('xkb','us')]
  -> [('ibus','rime'), ('ibus','table:a'), ('xkb','us')]
```

已有 rime 就只挪到第一位、不重复添加；已是目标顺序且内容一致时跳过（不备份、不写）。`uninstall` 时恢复备份的原值（含被移除的输入源）并删除备份文件。

### 5. 环境变量与自启动

`~/.config/environment.d/fcitx5.conf`（`GTK_IM_MODULE`/`QT_IM_MODULE`=`fcitx`、`XMODIFIERS=@im=fcitx`）和 `~/.config/autostart/org.fcitx.Fcitx5.desktop`（`Exec=fcitx5 -d`；`--xfce-only` 加 `OnlyShowIn=XFCE;`，GNOME+both 也会写这个 XFCE 限定自启动，环境变量仍按规则跳过）。自启动文件用发行版同名 `org.fcitx.Fcitx5.desktop`，覆盖系统那份；从 v1 升级时，旧 `fcitx5.desktop` 内容相同会自动移除（避免重复自启动），被修改过则保留并提示。

GNOME 规则（避免全局切到 fcitx）：

- 自动模式：GNOME 只用 IBus，**不写** environment.d/自启动，也不全局切 fcitx5。
- GNOME + 显式 `--framework fcitx5`：写入 fcitx5 全部（含环境变量/自启动）并警告（用户明确要求）。
- GNOME + `--framework both`：写两个 Rime 目录与 fcitx5 profile，但跳过环境变量/自启动并警告（GNOME 不能全局使用 fcitx5）；加 `--xfce-only` 时只写 `OnlyShowIn=XFCE;` 的自启动，仍跳过环境变量。
- `--engine table` 在 GNOME 上拒绝（exit 1，提示改用 `--engine rime`），不写任何文件（table 依赖 fcitx5 全局切换）。

### 6. 部署与在线核验

- fcitx5：运行中则 `fcitx5 -r -d`；未运行则说明下次启动（含自启动）生效。
- IBus：`ibus restart`；失败则提示“注销重新登录”。
- 核验：fcitx5 profile 含 `rime` 且 `DefaultIM=rime`；Rime 的 `build/default.yaml` 若存在，`schema_list` 应只有 `wubi_pinyin`（有其他方案只警告，提示重启/重建；不存在则提示“尚未构建”，wubikit 不自建）。
- table 模式：用 busctl 查询 `fcitx://config/inputmethod/wbx` 确认 `"AutoSelect" s "False"`（v1 方式）。

### 7. 备份 / 幂等 / 卸载

写入前备份 `*.bak-wubikit-<时间戳>`；内容相同则跳过（不备份、不重写）。`uninstall` 优先恢复最近一次备份并删除该备份（保留旧备份并提示）；无备份且内容与生成内容一致则删除；被你修改过且没有备份的文件保留并提示。GNOME 输入源备份单独存 `~/.local/state/wubikit/gnome-sources.bak`，保存修改前的完整列表（含被默认 trim 移除的输入源），卸载时恢复并删除。

---

## 本地 GNOME + 远程桌面 XFCE（--xfce-only）

- 本机 GNOME：默认自动模式只配 IBus/ibus-rime，不写 fcitx5 环境变量/自启动；GNOME 输入源默认只留 `('ibus','rime')` 与 `('xkb',...)`（rime 首位，移除其他 IBus 输入源）。若要两个 Rime 目录与 fcitx5 profile，但仍不让 GNOME 全局使用 fcitx5，用 `--framework both`：写两个 Rime 目录与 profile，跳过环境变量/自启动。
- 远程 XFCE 桌面：在 XFCE 会话所在的机器上运行 `wubikit install --framework fcitx5 --xfce-only`（或在已有 fcitx5 配置上运行），自启动带 `OnlyShowIn=XFCE;`，只在 XFCE 自动启动；环境变量照常写入（需重新登录会话）。在 GNOME 会话里不会自动启动。
- 同一套配置同时服务 GNOME 与 XFCE 会话：`--framework both --xfce-only` 在 GNOME 上写两个 Rime 目录、fcitx5 profile 与带 `OnlyShowIn=XFCE;` 的自启动，但不写环境变量（GNOME 不能全局使用 fcitx5）；需要 fcitx5 环境变量请在 XFCE 侧单独配置，或用显式 `--framework fcitx5`（后者会让 GNOME 全局切 fcitx5，需你确认）。
- `OnlyShowIn=XFCE;` 只限制自启动的桌面环境，不改变输入源顺序/默认，也不改变已运行 fcitx5 的行为；已打开的应用可能需要重启，环境变量需重新登录。

---

## 安全 / Safety

- 只写 `$HOME`/XDG 下的文件；不修改任何系统级文件。GNOME 输入源通过 `gsettings` 改 `org.gnome.desktop.input-sources sources`，改前备份，卸载恢复。
- 写入任何已有文件前，先备份为 `*.bak-wubikit-<时间戳>`；GNOME 输入源备份只写一次、保留首次。
- `wubikit uninstall` 优先恢复最近一次备份；没有备份且内容与生成内容相同时删除；被修改过且没有备份的文件保留并提示。
- 测试设置 `WUBIKIT_TEST_ROOT` 时，任何写到该目录之外的路径都会直接报错退出（仅测试/高级使用）。
- 不内置、不下载第三方码表；README 说明可自己放进 Rime 用户目录。

---

## 切换键 / Switch key

fcitx5 默认的输入法切换键是 **Ctrl+Space**；IBus 默认是 **Super+Space**。如果你的桌面或用户配置改过，请在对应输入法设置里检查/重设。

The default fcitx5 switch key is **Ctrl+Space**; IBus uses **Super+Space**. Check/fix it in the input method settings if your desktop or config changed it.

---

## 为什么四码不上屏 / Why four codes no longer auto-select

开启自动上屏（`AutoSelect=True`）后，输入到一定长度（如四码）时，五笔会自动选中最佳候选并上屏：手速快很方便，但改字、选错候选时不直观，四字后还在继续打的场景也容易误上。设为 `AutoSelect=False`（Rime: `speller/auto_select: false`；fcitx5: `wbx.conf` 的 `AutoSelect=False`）后不再自动选中/上屏，你可以用方向键/数字选择或确认输入，候选始终在你控制之下。

With auto-select on, Wubi commits the best match automatically once the input is long enough (e.g. four codes): fast, but harder to correct and easy to trigger accidentally. With it off you choose/confirm explicitly; the candidate stays under your control.

---

## 核验 / Verify

```bash
wubikit status
```

status 会显示：引擎、当前框架、两个 Rime 目录的 `default.custom.yaml` 与 `build/default.yaml` 方案、`auto_select` 实际值、GNOME 输入源、各文件是否配置。手动核验（rime 模式）：检查 `~/.local/share/fcitx5/rime/build/default.yaml`（或 IBus 对应目录）的 `schema_list` 只有 `wubi_pinyin`；若还包含其他方案，重启/重建 Rime 配置后再看。table 模式可用 v1 的 busctl 命令确认 `AutoSelect=False`。

Expected: `schema_list` contains only `wubi_pinyin` (or `AutoSelect=False` for the table engine).

---

## 卸载 / Uninstall

```bash
wubikit uninstall
```

会恢复最近一次备份（包括 GNOME 输入源原值），删除本工具写入的 Rime custom 文件、fcitx5 profile/环境变量/自启动（table 模式还有 wbx 覆盖），并删除状态文件；旧备份会保留并提示数量。环境变量需重新登录会话后才全局失效，已打开的应用可能需要重启。没有备份且文件被你修改过时会保留并提示。

Restores the newest backups (including the original GNOME input sources), removes the files this tool wrote, and deletes the state file; old backups are kept and counted. Environment variables only take effect after a re-login; running apps may need a restart.

---

## 常见问题 / FAQ

**GNOME 里能用 fcitx5 吗？为什么默认不全局切？**
GNOME 默认用 IBus，全局切 fcitx5 可能与 IBus/桌面集成冲突。自动模式下 GNOME 只配 IBus/ibus-rime，不写 fcitx5 环境变量/自启动。你可以显式 `--framework fcitx5`（会写 fcitx5 全部并警告）或 `--framework both`（写两个 Rime 目录 + profile，跳过环境变量/自启动）；`--engine table` 在 GNOME 上会拒绝，请用 `--engine rime`。

**为什么有 `*.bak-wubikit-*` 文件？**
写入前的备份，方便撤销/对比。`wubikit uninstall` 恢复并删除最近那一个，旧备份会保留（提示数量），可自行清理。GNOME 输入源备份在 `~/.local/state/wubikit/gnome-sources.bak`。

**wubikit 会自己构建 Rime 吗？**
不会。它只写 `*.custom.yaml`；Rime 在重启/重新构建时生成 `build/default.yaml`。build 里若还有其他方案，`status`/安装会提示重启/重建（不视为致命失败）。

**我想加自己的码表/方案怎么办？**
自己把码表放进 Rime 用户目录（`~/.local/share/fcitx5/rime/` 或 `~/.config/ibus/rime/`），并在 `default.custom.yaml` 的 `schema_list` 里追加；wubikit 写入前有备份，`uninstall` 可恢复。工具不内置/不下载任何第三方码表。

**找不到包/发行版不支持？**
工具会打印需要的 Ubuntu/Debian 包名（`ibus-rime`/`fcitx5-rime`、`rime-data-wubi`、`rime-data-pinyin-simp` 等），你手动安装后重跑。识别不了发行版时会提示并跳过安装，仍会写入用户配置（需你自行安装依赖）。

**应用要重启才连上输入法，是什么意思？**
已运行的应用没有重新读取输入法配置/环境变量。关掉再打开该应用即可；`environment.d` 里的环境变量对**新登录的会话**才全局生效（需要重新登录或重启会话）。IBus 建议 `ibus restart` 或重新登录。

**支持哪些发行版？**
`apt`（Debian/Ubuntu 系列）、`dnf`（Fedora/RHEL 系列）、`pacman`（Arch 系列）、`zypper`（openSUSE 系列）。其他发行版会提示需要的包并跳过安装。

**Wayland 呢？**
fcitx5 在 Wayland 下由 compositor/frontend 支持；本工具只配置 fcitx5 自身与环境变量，不改变 compositor 输入法设置。GNOME 用 IBus，沿用 GNOME 的输入源/桌面集成。若某应用无法使用输入法，优先检查该应用是否启动时继承了正确的 `GTK_IM_MODULE`/`QT_IM_MODULE`（需重启应用/会话）。

**只配置当前用户？**
是的，只配置当前用户；不处理多用户/系统级 fcitx5，也不修改桌面环境设置（GNOME 输入源是用户级 `gsettings`，并有备份/恢复）。

---

## 从源码运行与测试 / From source & testing

```bash
bash tests/run_tests.sh
```

测试 311 项断言，覆盖：rime+ibus / rime+fcitx5 / both / table 引擎；GNOME 输入源默认 trim（移除其他 IBus 源、保留 xkb 且 rime 首位）、`--keep-gnome-sources` 保留其他源、`--no-gnome-source`、uninstall 恢复完整原输入源（含 xkb/其他 IBus）；幂等（trim/keep 重复运行哈希不变/不新增备份/不重复 set）；备份与 uninstall 恢复（Rime 文件 + profile + env + autostart + wbx + GNOME 源）；GNOME+both+`--xfce-only` 写 `OnlyShowIn=XFCE;` 自启动且不写 env，uninstall 清理；被修改且无备份时保留；`WUBIKIT_TEST_ROOT` 隔离（外层 XDG 无效、显式 XDG 隔离、越界写入被拦截）；gsettings/ibus/fcitx5/pgrep 全部 stub（绝不真实调用 dconf/ibus/fcitx5）；重启成功/失败/未运行；install.sh 本地与 pipe 安装；精确文件内容/`--autoselect`/`--no-env`/`--no-autostart`/build 警告。

测试在**两种环境**都跑：普通环境，以及外层设置 `XDG_CONFIG_HOME=<另一个目录>` 的环境（测试开头 `unset` 所有 XDG_*，每次调用 wubikit 都显式传入指向临时 HOME 的 XDG 变量并设置 `WUBIKIT_TEST_ROOT`，所有写都在测试根下）。套件开始/结束对真实配置目录（`~/.config/fcitx5`、`~/.local/share/fcitx5`、`~/.config/ibus`、`~/.config/autostart`、`~/.config/environment.d`、`~/.config/dconf/user`）拍快照并比对，任何配置文件变化判失败；Rime 运行时文件（user.yaml/userdb/sync/log）由守护进程写入，作为环境噪音排除，配置文件仍严格比对。

测试用环境变量（仅测试/高级）：

- `WUBIKIT_SKIP_INSTALL=1`：跳过依赖安装
- `WUBIKIT_SKIP_RESTART=1`：跳过重启与在线核验
- `WUBIKIT_SYSTEM_CONF=...`：指定系统 wbx.conf 路径（table 测试用）
- `WUBIKIT_TEST_ROOT=...`：写路径必须在此目录下，否则退出 1 且不写（测试隔离）

代码检查：`shellcheck -s bash wubikit install.sh tests/run_tests.sh`（目标：无告警）。

### 仓库结构 / Layout

- `wubikit` — 单文件 Bash 工具（install/uninstall/status，Rime/table、IBus/Fcitx5、GNOME 输入源）
- `install.sh` — 安装器（本地运行或 `curl | bash`，装到 `~/.local/bin/wubikit`）
- `tests/run_tests.sh` — 测试套件（临时 HOME + 显式 XDG + `WUBIKIT_TEST_ROOT` + 真实配置守卫）
- `README.md`、`CHANGELOG.md`、`LICENSE`（MIT）、`DEVLOG.md`（开发记录）

---

## 许可证 / License

MIT。见 `LICENSE`。