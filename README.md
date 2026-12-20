<div align="center">

<img src="docs/media/arc.png" alt="任意门的蓝色轨道图标" width="88">

# 任意门 · AnywhereXR

**捏两下，打开一扇门。门后是地球的晨昏线、一座还没响起水声的园子，或一台等你装上前轮的赛车。**

[看 1 分 54 秒实录](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Arc07-Simulator-1080p.mp4)　·　[完整 Xcode 工程](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-3.0.0-Xcode.zip)　·　[所有下载](https://github.com/qnianjinri-del/AnywhereXR/releases/tag/v3.0.0)　·　[English](README.en.md)

[![从天弧的星窗望出去，双环站转过地球晨光](docs/media/bridge.jpg)](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Arc07-Simulator-1080p.mp4)

<sub>天弧 · ARC 07　｜　离线渲染设定图。点击下载 visionOS 模拟器实录。</sub>

</div>

在 Apple Vision Pro 上，从你的房间出发。选择一站，或者点 **随机探索**，让下一站避开刚去过的地方。三个世界都用三维模型实时绘制，装好后可以离线游玩。

> **许可速览**　代码用 [MIT](LICENSE)。原创赛车美术仅限非商业使用，采用 [CC BY-NC 4.0](LICENSES/CC-BY-NC-4.0.txt)。其他原创美术与全部原创声音采用 [CC BY 4.0](LICENSES/CC-BY-4.0.txt)。第三方素材和商标另见[署名与许可](THIRD_PARTY.md)。

## 第一扇门开在哪里

<table>
<tr>
<td width="50%"><img width="100%" src="docs/media/chargeup.jpg" alt="接驳艇展翼，电弧连上外环"></td>
<td width="50%"><img width="100%" src="docs/media/nightFar.jpg" alt="掌上月球与地球夜景"></td>
</tr>
<tr><td><b>天弧 · 拉开星窗</b><br>双手一拉，金属叶片退入舷壁。到对接台后，捏住接驳艇，让准星在中心停一会儿。</td>
<td><b>外环 · 试试抬起手掌</b><br>双手合拢，地球亮起城市灯光。等外环停稳，翻开掌心，再用另一只手转动月球。</td></tr>
<tr>
<td><img width="100%" src="docs/media/garden.jpg" alt="复原完成的大水法和正在喷水的水池"></td>
<td><img width="100%" src="docs/media/racing.jpg" alt="红黄速度线涂装的一号车和维修间"></td>
</tr>
<tr><td><b>圆明园 · 大水法</b><br>从遗址出发。捏住第一块石雕向上提，等它归位，再向两侧拉开双手。松开手，让石块悬在半空。</td>
<td><b>一号车 · 维修间</b><br>握拳装轮，拉开双手拆解整车。看看动力舱里的活塞，再装回去，入座、拉下面罩。握拳加速，转腕转向，松手刹车。</td></tr>
</table>

上排为模拟器内的实时画面，下排为三维场景展示图。天弧是原创科幻空间站，大水法是艺术复原，赛车是独立车迷作品。演示录制时由调试程序提供手势，声音按实际事件重新混音。视频不能反映头显的双目立体感、佩戴舒适度或真机帧率。

<details>
<summary><b>按时间跳看天弧，留几个彩蛋给自己发现</b></summary>

| 时间 | 发生了什么 |
| --- | --- |
| 00:00 | 房间里举起传送器，双捏开启漩涡 |
| 00:05 | 两手向外拉，星窗开启 |
| 00:14 | 经过外舱，飞向对接台 |
| 00:28 | 牵引接驳艇，锁定后展开双翼 |
| 00:42 | 贴近旋转外环飞行 |
| 01:05 | 用双手拨动地球昼夜 |
| 01:12 | 摊开手掌，旋转月球 |
| 01:26 | 回到舰桥，关上星窗 |

实录约 131 MB，包含可选的中文手势字幕和章节。用支持字幕的本地播放器打开即可。一次连续模拟器录制，画面在约 00:59 和 01:34 有短暂停顿。
</details>

## 在自己的设备上运行

需要一台 Mac、带 visionOS SDK 的 Xcode 和 **visionOS 26 或更新版本**。开发时使用 Xcode 27.3、Swift 6。可先选择 Apple Vision Pro 模拟器。资源是本地文件，无需另装渲染器或连接渲染电脑。

### 第一次用 GitHub

1. 下载 [AnywhereXR-3.0.0-Xcode.zip](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-3.0.0-Xcode.zip)，解压后直接打开 `app/Anywhere.xcodeproj`。这个包已经带齐三站素材。
2. 在 Xcode 顶部选 **Anywhere** 和一个 Vision Pro 模拟器，按 **⌘R**。模拟器里可用控制栏直接操作，真机可以追踪手指关节。
3. 要装到自己的头显，在 Xcode 左侧选蓝色工程图标，打开 **TARGETS → Anywhere → Signing & Capabilities**。选择自己的 Team，换一个唯一的 Bundle Identifier，再选已配对的头显运行。工程不包含任何个人签名或证书。

在开始页选目的地，等加载结束，点「拿起传送器」。同一只手连续捏合两次开门，等漩涡展开后再双捏进入。可以坐着完成全程。需要帮助时点右上角 ⓘ 或舱内「…」。请在现实中留出安全空间，避免倚靠虚拟物体。

### 想看代码、更新或改造

```sh
git clone https://github.com/qnianjinri-del/AnywhereXR.git
cd AnywhereXR
python3 tools/assets.py
open app/Anywhere.xcodeproj
```

Git 仓库和 GitHub 自动生成的 **Source code** 压缩包只带代码和小型预览。用 Python 3.9+ 运行上面的准备命令，它会核对 SHA-256，只下载缺少的资源包。也可在 Mac 上运行 `zsh Prepare.command`。已有素材时，`python3 tools/assets.py --verify` 可完全离线检查。

<details>
<summary><b>网络较慢、离线安装或同步下一版</b></summary>

三份 ZIP 对应同一个版本。将它们放进同一文件夹，保持原文件名和压缩状态。在仓库根目录执行 `python3 tools/assets.py --from "/素材包所在文件夹"`。

| 文件 | 内容 |
| --- | --- |
| [Worlds](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Worlds-v3.0.0.zip) | 传送器、大水法、通用资源和赛车音效 |
| [Arc07](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Arc07-v3.0.0.zip) | 天弧、地球、月球、接驳艇和舱内音效 |
| [Racing · BY-NC](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Racing-BY-NC-v3.0.0.zip) | 一号车、动力舱、赛道和车库的视觉资源，仅限非商业用途 |

日后在未修改的克隆目录里运行 `git pull --ff-only`，再执行 `python3 tools/assets.py`。脚本遇到与清单不同的本地素材会停下。请先备份改过的文件，确认要恢复发行版内容后才能使用 `--replace`。更新代码后还要重新编译运行，头显里的版本不会被 GitHub 自动更新。
</details>

## 给赛车换上自己的图案

选 **维修间 → 本地图案 → 选择图片**。建议使用横向透明 PNG，也支持 JPEG 和 HEIC 静态图。可先预览左侧引擎盖，再点「应用涂装」。想换回来，点「恢复默认」后应用即可。

发行版保留车身配色和品牌文字，双牛位置使用自制速度线。可导入自己有权使用的图案。应用只在本机保留处理后的像素，不上传图片和手部追踪数据。实时车身、头盔、墙面和行驶时的后视镜会使用导入图案。开始页封面和烘焙反射保留默认设计。详见[操作与隐私](docs/PLAY.md)。

## 一起来做第四扇门

欢迎把项目 Fork 到自己的账号，做一个新动作、一项无障碍改进，或者一整个目的地。用 Pull Request 发回修改，维护者审核合并后就能让大家一起更新。发现手势偶尔失效，也可以[提交问题](https://github.com/qnianjinri-del/AnywhereXR/issues)。

- [贡献指南与本地验证](CONTRIBUTING.md)
- [如何添加场景，以及把模型导出到 Blender](docs/EXTENDING.md)
- [许可范围、署名示例与资料来源](THIRD_PARTY.md)

地表与夜景来自 NASA Earth Observatory，月面与星图来自 NASA/GSFC SVS。云图由 Matt Eason 整理。Contains modified EUMETSAT data.
