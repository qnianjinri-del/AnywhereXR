# 给任意门加一站 · Contributing

第一次参与也可以从一个可复现的问题开始。写下进入哪一站、当时的手势、期望发生什么、实际发生什么，比只写「没反应」更容易找到原因。欢迎中文或英文。

## 第一次提交修改

1. 在 GitHub 仓库右上角点 **Fork**，把项目复制到自己的账号下。克隆这份副本，给原仓库加一个名为 `upstream` 的远端。
2. 从最新的 `upstream/main` 建一个分支。按 [README](README.md) 准备素材。
3. 尽量一次只改一个行为或一个场景。运行对应测试，记录设备或模拟器、操作步骤和结果。
4. 提交到自己的分支。在 GitHub 点 **Compare & pull request**，目标选择 `qnianjinri-del/AnywhereXR` 的 `main`。维护者可以讨论、请求修改或合并。任何人都可以改自己的副本，提交 PR 不会直接改掉上游项目。

```sh
# 将 YOUR_ACCOUNT 换成自己的 GitHub 用户名
git clone https://github.com/YOUR_ACCOUNT/AnywhereXR.git
cd AnywhereXR
git remote add upstream https://github.com/qnianjinri-del/AnywhereXR.git
git fetch upstream
git switch -c feature/my-portal upstream/main
python3 tools/assets.py
open app/Anywhere.xcodeproj
```

编辑后先检查修改清单。只添加自己要提交的文件。请将下面的示例路径换成实际修改的路径。

```sh
git status --short
git add app/Core/NavigationMode.swift
git diff --cached
git commit -m "Describe the change and its purpose"
git push -u origin feature/my-portal
```

后续同步时，在没有未保存改动的分支执行 `git fetch upstream` 及 `git merge upstream/main`。如清单有变化，重新运行准备脚本。头显上的应用需要再次用 Xcode 编译、签名和运行。

## 本地验证

```sh
python3 tools/assets.py --verify
zsh tools/check.zsh arc badge
zsh tools/check.zsh core driver grip service detail motor lap charts shower
```

直接运行 `zsh tools/check.zsh` 可执行默认套件。结果放在仓库的 `.build/check`，可用环境变量 `ANYWHERE_CHECK_DIR` 改位置。检查脚本使用 Mac 的 Swift 编译器。模拟器和真机仍需分别验收。

| 测试名 | 覆盖内容 |
| --- | --- |
| `assets` | 测试下载与恢复流程，再只读校验已安装素材与版本清单，不访问网络 |
| `arc` | 星窗暂停、月球、轨道、靠泊和视点路径 |
| `badge` | 涂装方向、后视镜格子、异常图片和元数据移除 |
| `core` | 大水法部件、手势回放、复原、喷泉和几何一致性 |
| `driver`、`grip`、`service` | 双捏、握拳、驾驶、短暂遮挡、松手、面罩和维修手势 |
| `detail`、`motor` | 动力舱检查、近眼距离和机械传动 |
| `lap`、`charts`、`shower` | 赛道、仪表和雨水 |
| `fit` | 可选。头盔与赛车部件间距检查，需要 NumPy 和 SciPy。请先在自己的 Python 环境中安装这两个包。 |

增加 Swift 文件后，请用 `python3 app/Tools/project.py` 重建共享工程并检查 Git 差异。此脚本根据 `app/Core`、`app/App` 中的源文件生成工程，可能覆盖个人签名设置。先另存自己的配置。不要提交开发团队 ID、私有 Bundle ID、签名、描述文件、设备序列号或本地工程路径。

## 素材和反馈

- 源代码按 MIT 提交。自己的美术或音效请注明作者与许可。已有原创内容的许可边界见 [THIRD_PARTY.md](THIRD_PARTY.md)。第三方资料要提供来源网址、允许再分发的依据和修改说明。
- 大型素材在 Releases 分发，避免把整份资源包、构建目录或私有涂装加入 Git 历史。提交新世界时先给出能复核的小样、资源规格和来源。
- 对于手部追踪问题，提供手势顺序、左手或右手、是否启用了原地模式。分享截图前检查是否含房间、其他窗口、账号或未经授权图案。
- 请把模拟器注入输入和真实佩戴反馈分开描述。对实际没测过的设备注明未测即可。

## English

Fork the repository, branch from upstream main, test the change and open a pull request. Describe the expected and observed behavior, reproduction steps, the target (host, simulator or headset), and checks run. Keep device identifiers, signing data, private decals, build output and third-party assets without redistribution rights out of commits. Code contributions use MIT. Document provenance and licence terms for contributed media. See [the rights table](THIRD_PARTY.md).
