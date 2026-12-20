# 素材与署名 · Credits and rights

**请区分源代码和美术。** 代码可按 [MIT](LICENSE) 许可使用。项目的原创赛车美术仅供非商业使用，分享时请注明作者、来源、许可证和你的修改。这个限制只针对下表里的赛车美术。作者只对有权许可的内容授权。

| 内容 | 许可范围 |
| --- | --- |
| Swift、Metal 着色器源码、测试、构建脚本、命令行工具，含驾驶和维修间逻辑 | [MIT](LICENSE) · 保留版权与许可声明 |
| 一号车、头盔、维修间、赛道的原创模型、装配布局、材质、涂装、贴花、光照、预渲染赛车画面与本项目的赛车宣传图 | [CC BY-NC 4.0](LICENSES/CC-BY-NC-4.0.txt) · 署名、限非商业使用 |
| 空间站与大水法的原创美术、通用传送器、图标、项目原创说明和**所有原创音效与音乐**，含赛车声音 | [CC BY 4.0](LICENSES/CC-BY-4.0.txt) · 署名、可商用 |
| 第三方数据、基础纹理、商标、名称和个人自行导入的内容 | 权利由原权利人保留，另见下方来源 |

文件边界为 `app/Art/Pit/` 中的原创视觉资源及相关数据和 `docs/media/racing.jpg`。其中的 `.wav` 声音按 CC BY 4.0 许可。单独下载时，`AnywhereXR-Racing-BY-NC` 是赛车美术包，声音在 `AnywhereXR-Worlds` 中。其他场景的画面和演示里的原创部分按 CC BY 4.0 分享。随包提供的许可证与第三方资料各依自身条款。分发包含赛车美术的完整体验时，请遵守其中的非商业限制。计划商业使用代码或其他原创内容时，可另配有权使用的赛车素材或移除该场景。

建议署名方式，可按使用内容删减，改作时请写明改动。

> 任意门 AnywhereXR © 2026 qnianjinri-del 与 AnywhereXR 贡献者 · https://github.com/qnianjinri-del/AnywhereXR
>
> 原创素材 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，原创赛车美术 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/)。第三方来源请保留下列适用署名。

**English.** Code, scripts and shader source are MIT. Original racing visuals and their model data (including the car, track, workshop, helmet, decals, baked lighting and racing illustrations) are CC BY-NC 4.0. Original audio throughout the app, including race audio, and the other original art are CC BY 4.0. When sharing adapted artwork, credit the authors, identify the licence, retain applicable notices and indicate changes. No trademark, publicity right, third-party licence or endorsement is granted by this project. Uploaded personal artwork is outside this grant.

## 天弧 · ARC 07

- 地表取自 NASA Earth Observatory 的 [Blue Marble Next Generation with Topography](https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-topography/) 2004 年 8 月数据，重新投影并添加大气散射与海面光照。城市灯光来自 [Black Marble 2016](https://science.nasa.gov/earth/earth-observatory/earth-at-night/maps/)。
- 云图来自 Matt Eason 整理的 [Live Cloud Maps](https://github.com/matteason/live-cloud-maps)。裁切和重映射后离线使用，加上独立明暗和运动。**Contains modified EUMETSAT data.**
- 星空和月面由 NASA/Goddard Space Flight Center Scientific Visualization Studio 提供，Ernie Wright 制作。使用 [Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851/) 与 [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720/) 中的 LRO/LOLA 数字高程、LROC WAC 反射率数据。项目提取星点、构建月面三维网格并重新计算光照。
- [NASA 影像使用指引](https://www.nasa.gov/nasa-brand-center/images-and-media/)。空间站为独立科幻设计，场景不代表 NASA 或航天机构的立场。演示片来自 visionOS 模拟器，开场为系统提供的模拟环境。平台界面等权利归各自所有者。

## 一号车 · Workshop

本项目是非官方车迷作品，与车队、赞助商、车手、赛事及设备厂商没有隶属、合作或代言关系。文字与颜色用来表现参考车辆，车体和机械结构为本项目建模。商标、队名、车手姓名和号码相关权利由各权利人保留。素材授权不包含品牌授权。请另行评估你所在地区和用途所需的权利。

- 排版所用文字标志参考 Wikimedia Commons 的 [Red Bull 字标](https://commons.wikimedia.org/wiki/File:Logo_of_Red_bull.svg)、[Oracle](https://commons.wikimedia.org/wiki/File:Oracle_logo.svg)、[Honda](https://commons.wikimedia.org/wiki/File:Honda_logo.svg)、[Pirelli](https://commons.wikimedia.org/wiki/File:Pirelli_-_logo_full_\(Italy,_1997\).svg)。来源页的版权说明与商标权是两件事。
- 发行版用自制红黄速度线。未附带 Red Bull 双牛图案，未集成外部图案下载。仅在有权使用时才导入自己的图案。请勿将私有涂装、未经许可的标志或含有这些内容的截图提交到仓库。
- 外形参考 [车队 RB19 图库](https://www.redbullracing.com/int-en/galleries/rb19)、[Honda 2023 技术资料](https://global.honda/en/F1/machine/2023_RedBullRB19/)、[动力单元资料](https://global.honda/en/POWEREDbyHONDA/2023_Honda_rbpth001/)、[方向盘外观](https://www.amalgamcollection.com/products/red-bull-rb19-steering-wheel-1-4-scale) 和[头盔参考](https://news.verstappen.com/en/article/5014)。未附这些页面的照片。发动机及装配为交互展示设计，不代表厂商工程数据。
- 道路、草地、植被等基础素材来自 Poly Haven 的 [asphalt_track](https://polyhaven.com/a/asphalt_track)、[asphalt_pit_lane](https://polyhaven.com/a/asphalt_pit_lane)、[alps_field](https://polyhaven.com/a/alps_field)、[fir_tree_01](https://polyhaven.com/a/fir_tree_01)。原始素材依 [CC0](https://polyhaven.com/license) 提供。

## 大水法 · Garden

- 形制参考故宫博物院[《圆明园铜版画》册](https://www.dpm.org.cn/collection/paint/228650.html)、[《圆明园长春园图》](https://www.dpm.org.cn/ancient/yuanmingqing/160017.html) 与[圆明园遗址公园大水法资料](https://www.yuanmingyuanpark.cn/cgll/zyjd/ccy/201101/t20110105_231505.html)。建筑与雕塑为本项目的艺术推演，未附原始图录。
- 天空与石材基础纹理来自 [Poly Haven · CC0](https://polyhaven.com/license)。[belfast_sunset_puresky](https://polyhaven.com/a/belfast_sunset_puresky) · [concrete_moss](https://polyhaven.com/a/concrete_moss) · [cracked_concrete_wall](https://polyhaven.com/a/cracked_concrete_wall) · [kloofendal_misty_morning_puresky](https://polyhaven.com/a/kloofendal_misty_morning_puresky) · [lakeside_dawn](https://polyhaven.com/a/lakeside_dawn) · [marble_01](https://polyhaven.com/a/marble_01) · [marble_rock_01](https://polyhaven.com/a/marble_rock_01) · [misty_dawn](https://polyhaven.com/a/misty_dawn) · [old_sandstone_02](https://polyhaven.com/a/old_sandstone_02) · [rock_pitted_mossy](https://polyhaven.com/a/rock_pitted_mossy) · [sandstone_cracks](https://polyhaven.com/a/sandstone_cracks)。

