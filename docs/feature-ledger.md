# 功能点台账（每个功能一个独立提交，可按需单独回滚）

开发约定：一个功能点 = 一个提交。回滚某个功能时只回滚它，不需要动其它功能。
提交哈希以 `git log --oneline` 为准；本文件在每次加功能时追加一行。

| 编号 | 功能点 | 提交 | 主要涉及文件 | 回滚注意 |
| --- | --- | --- | --- | --- |
| F1 | 方向盘长按「下一首」= 收藏当前歌曲 | `cf6c40f` **已回滚（`bd3100c`）** | `lib/base/audio_handler.dart`、`lib/l10n/app_{en,zh}.arb`、`lib/l10n/generated/*` | 车机可能对一次按压上报多条 skip 命令，快速连按会被误判成长按→收藏，因此该功能已整体回滚，不再保留 |
| F2 | 车机协议自检页（设置 → 帮助和反馈） | `5ccef1e` | `lib/base/services/car_protocol_diagnostics.dart`（新）、`lib/base/widgets/car_protocol_check_page.dart`（新）、`audio_handler.dart`、`media_broadcast.dart`、`logger.dart`、`settings_list.dart`、l10n | 页面只读 + 两个按钮（复制诊断 / 重新绑定会话），不改播放行为；回滚后 `audio_handler` 里的诊断 getter 一并移除，需与 l10n 同步回滚 |

## 怎么回滚一个功能

```bash
cd /vol1/1000/Data/codes/lain
git revert --no-commit <提交哈希>
# 若只有 l10n arb 冲突：保留另一个功能新增的 key，然后重新生成
flutter gen-l10n
git commit -m "revert: <功能名>"
```

只回滚某个文件里的某个功能时，也可以 `git show <提交哈希> -- <文件>` 查看该功能最小 diff，手工反向应用。

## 与 bug 修复提交的关系

- `ecc2049 fix(car): bind the head unit to the session and publish local tracks on time`
  是修复（车机 `not provided`、本地源实时性），不属于功能点，但同样可以单独 revert。

## 当前未打包

本次两个功能只提交源码，没有重新出包：手机上已装版本（versionCode 951217，
`CN=Sylvakru Test` 签名）与 NAS 测试签名（`CN=Lain Build Test`）不一致，覆盖安装会报签名冲突。
出包前需要先解决签名（提供旧 keystore / 卸载重装 / 打并行 Beta 包三选一）。
