# DEVLOG — WubiKit

记录 WubiKit 的设计决策与验证，供使用者和贡献者参考。版本与发布记录以 CHANGELOG.md 为准。

## 2026-12-24 立项与事实确认

- 目标：把已配置好的 fcitx5 五笔输入做成单工具，方便在 Linux 上一键配置。
- 已确认的事实：
  1. 依赖 fcitx5、fcitx5-chinese-addons（含 wbx/拼音）及 GTK/Qt 前端。
  2. fcitx5 profile 可配置输入法顺序与 DefaultIM。
  3. 关闭四码自动上屏：复制系统 wbx.conf 到用户覆盖路径，将 AutoSelect=True 改为 False；写入 conf/table/wbx.conf 无效，故使用用户覆盖路径。
  4. 重启 fcitx5（fcitx5 -r -d）后可用 busctl 查询 fcitx://config/inputmethod/wbx 确认 AutoSelect=False。
  5. 自启动文件可用 ~/.config/autostart/org.fcitx.Fcitx5.desktop，Exec=fcitx5 -d。
  6. 环境变量 GTK_IM_MODULE/QT_IM_MODULE=fcitx、XMODIFIERS=@im=fcitx 可写入 ~/.config/environment.d/fcitx5.conf（无需管理员权限）。

## 2026-12-24 设计决策

- 单文件 Bash 工具 + install.sh 安装到 ~/.local/bin，支持本地运行与管道安装。
- 所有路径由 $HOME/XDG 推导，测试可用临时 HOME；不写系统级文件。
- 写入前备份 *.bak-wubikit-<时间戳>；内容相同则跳过，不重复备份。
- --autoselect：不写 wbx 覆盖；若已有与生成内容一致的覆盖则移除，恢复自动上屏；用户自定义内容则不触碰并提示。
- uninstall：优先恢复最近备份并删除该备份（保留旧备份并提示）；无备份且内容与生成内容一致则删除；被修改且无备份则保留并提示。
- status：默认读配置文件；--live 额外查询运行中的 fcitx5。
- GNOME：自动模式不全局切 fcitx5，不写 environment.d/自启动；显式 --framework fcitx5 写全量并警告；--framework both 写两个 Rime 目录与 profile，跳过 env/自启动（--xfce-only 仅写 XFCE 限定自启动）。
- GNOME 输入源：默认只保留 ('ibus','rime') 与 ('xkb',...)，rime 首位，移除其他 IBus 输入源；--keep-gnome-sources 保留其他源（rime 首位）；--no-gnome-source 完全不改。备份与 uninstall 恢复。
- 测试开关：WUBIKIT_SKIP_INSTALL、WUBIKIT_SKIP_RESTART、WUBIKIT_SYSTEM_CONF、WUBIKIT_TEST_ROOT（仅测试/高级用）。
- 健壮性：gsettings/ibus/fcitx5/pgrep 在测试中用 stub，避免真实调用；重启与核验用 stub 覆盖成功/失败/未运行。

## 2026-12-25 1.0.0 实现与文件清单

- wubikit（1.0.0，单文件 Bash）：engine/frameworks 解析、GNOME 检测、Rime 两 home 配置、fcitx5 profile（rime/table）、wbx 覆盖（table）、env/autostart（含 OnlyShowIn=XFCE; 与旧名迁移）、GNOME 输入源 trim/keep/备份/恢复、WUBIKIT_TEST_ROOT 预检与写入守护、重启/在线核验、status、uninstall 恢复、状态文件（含 autostart 模式）。
- install.sh：本地副本优先；管道安装时下载 wubikit；语法检查后安装到 ~/.local/bin；提示 PATH 与下一步。
- tests/run_tests.sh：断言覆盖默认/各选项/幂等/备份与恢复/全新卸载/修改文件保留/status/GNOME 输入源 trim/keep/--xfce-only/隔离/参数错误/stub 核验/install.sh 本地与 pipe 安装，并以真实配置哈希守卫开始与结束比对。
- README.md：中英双语（介绍、安装、选项、改了什么、切换键、四码不上屏、核验、卸载、FAQ、测试与结构、MIT）。
- CHANGELOG.md：1.0.0 发布说明。
- LICENSE：MIT。
- .gitignore：忽略 *.bak-wubikit-*、*.tar.gz、*.log。

## 2026-12-25 验证（真实输出）

- bash tests/run_tests.sh：311 通过 / 0 失败（普通环境）；XDG_CONFIG_HOME=<临时目录> 环境同样 311/0。
- shellcheck -s bash wubikit install.sh tests/run_tests.sh：无告警（如可用）。
- 场景：默认 trim 移除其他 IBus 源并保留 xkb；--keep-gnome-sources 保留其他源且 rime 首位；幂等不新增备份/不重复 set；uninstall 恢复完整原输入源（含 xkb/其他 IBus）；GNOME+both+--xfce-only 写 OnlyShowIn=XFCE; 自启动且不写 env，uninstall 清理；--autoselect/--no-env/--no-autostart 行为；build 含其他方案只警告；install.sh 本地/pipe 可用；旧 autostart 内容相同时迁移/移除，修改过的保留。
- 真实配置守卫：fcitx5/ibus/autostart/environment.d/dconf/user 前后一致；Rime 运行时文件（user.yaml/userdb/sync/log）作为环境噪音排除，配置文件严格比对。

## 已知限制 / 不确定（未编造）

1. 未在真实 fcitx5/ibus 运行会话执行重启+在线核验；用 stub 验证，真实环境首次用请用 status/手动复核。
2. 发行版包名只实现 apt/dnf/pacman/zypper 调用逻辑，未逐一实测（无免密管理员权限、测试跳过装依赖）。
3. 测试不真实调用 gsettings/dconf/ibus/fcitx5（一律 stub），故不覆盖真实 dconf 写入路径；GNOME 输入源逻辑用 stub 验证。
4. wubikit 不执行 rime-deploy/构建，只写 custom.yaml；build/default.yaml 需重启/重建后出现。
5. 旧 autostart 迁移只处理内容相同的旧名；被修改的旧名保留提示，需用户手动处理；旧备份仍保留（不在 uninstall 自动恢复）。
6. 只配置当前用户；不处理多用户/系统级。
7. 1.0.0 为首个公开版本；此前未发布的 fcitx5 自带五笔版不计入版本历史。