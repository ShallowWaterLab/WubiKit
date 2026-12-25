# CHANGELOG

## 1.0.0 — 2026-12-25

首个公开版本。

### 新增
- 默认 Rime（中州韵）“五笔·拼音”：写入 IBus/Fcitx5 的 Rime 目录 `*.custom.yaml`，不修改发行版自带文件。
- fcitx5 profile 默认只保留 `keyboard-us`（`Layout=us`）与 `rime`，`DefaultIM=rime`；table 模式保留 `keyboard-us → wbx → pinyin` 并写 wbx 覆盖（仅非 GNOME）。
- GNOME 输入源：默认只保留 `('ibus','rime')` 并保留 `('xkb',...)` 在其后（rime 首位），移除其他 IBus 输入源；备份到 `~/.local/state/wubikit/gnome-sources.bak`，`uninstall` 恢复。新增 `--keep-gnome-sources` 保留其他输入源（rime 仍第一位）；`--no-gnome-source` 完全不修改。
- `--xfce-only` 为 fcitx5 自启动写入 `OnlyShowIn=XFCE;`；GNOME + `--framework both` 也会写该 XFCE 限定自启动，环境变量仍按规则跳过。
- `uninstall` 恢复最近备份并删除本工具写入的文件；状态文件记录自启动模式，确保 XFCE 限定自启动也能被清理。
- 幂等：内容已是最新时跳过，不重复备份。
- 测试覆盖默认替换、xkb 保留、`--keep-gnome-sources`、幂等、uninstall 恢复、GNOME+both+`--xfce-only` 等。

### 说明
- 仅配置当前用户，所有写入在 `$HOME`/XDG 下；不修改系统级文件。
- 应用需重启/重新登录后完全生效。

---

# CHANGELOG (English)

## 1.0.0 — 2026-12-25

First public release.

### Added
- Default Rime "Wubi Pinyin": writes `*.custom.yaml` in the IBus/Fcitx5 Rime dirs without modifying distro files.
- fcitx5 profile keeps only `keyboard-us` (`Layout=us`) and `rime`, `DefaultIM=rime`; table mode keeps `keyboard-us → wbx → pinyin` and writes the wbx override (non-GNOME only).
- GNOME input sources: default keeps only `('ibus','rime')` plus `('xkb', ...)` after it (rime first), removing other IBus sources; backed up to `~/.local/state/wubikit/gnome-sources.bak` and restored by `uninstall`. New `--keep-gnome-sources` preserves other sources (rime still first); `--no-gnome-source` changes nothing.
- `--xfce-only` writes `OnlyShowIn=XFCE;` in the fcitx5 autostart; GNOME + `--framework both` also writes this XFCE-limited autostart, while environment variables still follow the skip rule.
- `uninstall` restores the newest backup and removes files written by the tool; the state file records the autostart mode so the XFCE-limited autostart can be cleaned up.
- Idempotent: when content is already latest, it skips and does not create backups.
- Tests cover default replacement, xkb retention, `--keep-gnome-sources`, idempotence, uninstall restoration, and GNOME+both+`--xfce-only`.

### Notes
- Configures only the current user; all writes are under `$HOME`/XDG; no system-level files.
- Applications may need a restart/re-login for full effect.