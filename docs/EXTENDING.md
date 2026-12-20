# 增加第四站

练习时建议先加一件能被握住、松开、归位的物体。确认它在开门前、过门中、进入后、退出重进时的位置，再加入复杂模型。现有目的地以 Swift 枚举和场景类型接入。增加一个文件夹不会自动注册新世界。

## 代码走向

| 位置 | 工作 |
| --- | --- |
| [NavigationMode.swift](../app/Core/NavigationMode.swift) | 用户在开始页选择的模式。随机探索从上一站之外的目的地中选择。 |
| [PitRun.swift](../app/Core/PitRun.swift) | `PortOfCall` 是实际加载的目的地。这里也定义维修间的预设视点。 |
| [WaterGate.swift](../app/App/WaterGate.swift) | `Guide` 的封面和入口、`VisitorNotes` 的说明、各场景的控制栏。 |
| [Visit.swift](../app/App/Visit.swift) | 切换请求、加载、门的状态、进入和退出、手势路由、逐帧更新。 |
| [Stage.swift](../app/App/Stage.swift) | 为门、手持物和门内世界建立实体。在 `load(_:report:)` 中按目的地构建当前站。 |
| [OrbitStage.swift](../app/App/OrbitStage.swift) · [PitStage.swift](../app/App/PitStage.swift) · [Orchestra.swift](../app/App/Orchestra.swift) | 三个场景的实体、材质、声音或刚体装配。 |
| [Hands.swift](../app/Core/Hands.swift) · [DriverInput.swift](../app/Core/DriverInput.swift) · [Selene.swift](../app/Core/Selene.swift) | 手部输入、握拳驾驶与掌心托月。核心逻辑可用合成关节数据在 Mac 上回放。 |

## 例子，做一座天文台

1. 在 `PortOfCall` 和 `NavigationMode` 分别添加 `observatory`，设置唯一名称和编号。在 `choose(after:)` 处理直达路由。检查 `PortOfCall.code` 及所有三元表达式，避免新场景继承大水法的编号或封面。随机模式使用 `allCases`。
2. 在 `app/Core` 里用一个结构体保存镜筒角度、当前握持手、抓取起点和累计位移。输入为时间与手指采样，输出为实体姿态和事件。让松手、暂停、短暂丢失追踪和左右手切换各有明确结果。
3. 在 `app/App` 新建 `@MainActor` 场景类，可参照 `OrbitStage.load(into:report:)`。给 `Stage` 增加对应场景引用，把新加载分支放在现有大水法兜底分支之前。实体挂到门内的 `courtyard`，门与手持物继续由公共逻辑管理。新资源通过 `Art.file` 从应用包读取。
4. 在 `Visit` 的准备、进入、每帧更新和退出路径接入场景状态。在 `WaterGate.swift` 补齐标题、预览图、简短提示和可点按替代操作。也检查 `destination == .garden` 等布尔判断。建议用 `git grep -n -E 'PortOfCall|NavigationMode|\.orbit|\.paddock|\.garden' -- app` 逐项核对。
5. 增加或移动 Swift 文件后运行 `python3 app/Tools/project.py`。用模拟器检查直达、随机、反复切换和资源释放，再用头显检查视差、手指遮挡与舒适距离。切换目的地时不应保留前一站的实体、声音或握持状态。
6. 资源先放在自己的 `app/Art/Observatory/` 中测试。项目把整个 Art 文件夹复制进应用，多余的本地照片不要放在这里。资源包通过 Release 交付，新场景请一并说明版本、许可、来源与校验值。先用小样讨论，再由维护者更新发行清单。

## 取出几何体研究

安装完整资源后，Python 标准库就可以列出具名部件或导出 Wavefront OBJ。输出文件必须是新文件，脚本不会覆盖已有模型。

```sh
mkdir -p .build/models
python3 tools/export_obj.py orbit
python3 tools/export_obj.py orbit --part 'Kite*' -o .build/models/shuttle.obj
python3 tools/export_obj.py racing --family Crankset
python3 tools/export_obj.py racing --part PistonL1 --local -o .build/models/piston.obj
python3 tools/export_obj.py garden --part Basin -o .build/models/basin.obj
```

用 Blender 的 **File → Import → Wavefront (.obj)** 打开。OBJ 保留几何、UV、分组和材质名称。有顶点法线的档案同时输出法线。默认加上每组的枢轴平移。`--local` 保留局部坐标，适合研究单个零件。没有包含动画、着色图、装配变换、完整材质或运行中的镜头。赛车模型导出后仍受 [CC BY-NC 4.0](../LICENSES/CC-BY-NC-4.0.txt) 约束。

### 文件格式

- `app/Art/Orbit` 和 `app/Art/Pit` 都用 `Pit.json`、`Pit.bin`、`Basis.bin` 和 `Exposure.bin`。命名源于最先采用这套档案结构的维修间。详见 [PitArchive.swift](../app/Core/PitArchive.swift)。每组有名称、枢轴和材质区间，32 字节顶点依次存储小端 Float32 的 XYZ、法线 XYZ、UV，紧跟 UInt32 索引。材质区间以索引个数计量，`at` 使用字节偏移。
- `app/Art/*.wtr` 是 WR3D v1 网格。40 字节头部之后是 20 字节顶点 XYZUV 和 UInt32 三角形索引。动态复原另有 `Return.wrg`，喷泉由代码生成。导出工具只读静态网格，格式定义见 [Surface.swift](../app/Core/Surface.swift)。
- `app/Art/Orbit/Strata.msl` 是 Git 跟踪的着色器源码。地表、城市灯光和云图独立取样，见 [Firmament.swift](../app/App/Firmament.swift)。月球另有地形数据与光照路径，见 [Lunation.swift](../app/App/Lunation.swift)。
- `app/Art/Pit/BadgeLayout.json` 储存归一化涂装矩形，`Plain/` 为不含默认图案的底图。`BadgeRaster` 负责合成。动态后视镜使用独立的 8×8 图集，格子 12、30、31 对应赛道标牌和左右引擎盖。修改布局后请运行 `zsh tools/check.zsh badge`。
- 仓库和发行包提供能编译的应用源码、测试工具及运行所需的成品数据。个人开发证书、原始涂装、工作站服务、离线渲染缓存和完整建模生产环境均不随版本分发。

## 资源发布约定

`assets.json` 固定发行版本、包名、包体大小、SHA-256 和逐文件索引。仓库里的准备脚本只访问配置的 GitHub Release，先检查整包再逐文件校验。下载器不会执行归档里的程序。不要在已发布的同名版本里原地换文件。下一轮资源更新使用新版本和匹配的清单。要复现实验，请同时记录 Git 提交、素材版本、设备类型和系统版本。
