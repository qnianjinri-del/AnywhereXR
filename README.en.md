<div align="center">

<img src="docs/media/arc.png" width="86" alt="AnywhereXR orbit logo">

# AnywhereXR · 任意门

**One portal. Three places to visit with your hands.**

[Watch the 114-second simulator recording](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-Arc07-Simulator-1080p.mp4) · [Complete Xcode project](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-3.0.0-Xcode.zip) · [中文](README.md)

![Looking through the iris of the ARC 07 bridge at sunrise](docs/media/bridge.jpg)

<sub>ARC 07 · Offline concept render. The linked video shows the app running in the visionOS Simulator.</sub>
</div>

AnywhereXR is a Swift, RealityKit, ARKit and Metal project for Apple Vision Pro. Its interface is in Chinese. Explore the geometry in real time, or choose 随机探索 to pick a different destination on each visit. The three scenes run offline.

| Destination | Try this |
| --- | --- |
| 天弧 · ARC 07 | Pull the iris open. Bring a shuttle into alignment at the docking station. Fly to the outer ring, draw your hands together to turn day into night, then offer an open palm to hold the Moon. |
| 圆明园 · Garden | Raise the first stone in a ruined garden. Pull your hands apart to seat the rest of the architecture. Release halfway to suspend the stones. Finish the restoration to restart the fountains. |
| 一号车 · Workshop | Hold a fist to fit the front wheel. Pull the car apart, inspect the engine and assemble it. Lower the visor with a downward swipe, grip to accelerate, turn your wrists to steer and release to brake. |

| ![Shuttle deploying its wings in the simulator](docs/media/chargeup.jpg) | ![Moon in front of the station at night in the simulator](docs/media/nightFar.jpg) |
| --- | --- |
| ![Fountains at the restored garden](docs/media/garden.jpg) | ![Workshop with the public racing livery](docs/media/racing.jpg) |

The first row shows the simulator. The second row shows rendered scene artwork. The station is a fictional design, the garden an artistic reconstruction and the car an independent fan project. The simulator recording uses synthetic input through the interaction code and an event-based audio mix. It includes short frame holds near 00:59 and 01:34. It does not measure device frame rate or hand tracking.

## Run it

Use a Mac with Xcode and the visionOS SDK. The deployment target is visionOS 26.0. Development used Xcode 27.3 and Swift 6.

**Quickest path.** Download the [complete Xcode ZIP](https://github.com/qnianjinri-del/AnywhereXR/releases/download/v3.0.0/AnywhereXR-3.0.0-Xcode.zip), unzip it and open `app/Anywhere.xcodeproj`. Select the **Anywhere** scheme and a Vision Pro simulator. Press **⌘R**. For a physical device, choose your team in **Signing & Capabilities**, set a unique bundle identifier and run on your paired headset. No signing keys or personal profiles are distributed.

**For contributors.** A Git checkout or GitHub's automatic source ZIP requires the assets. Python 3.9+ and curl are sufficient.

```sh
git clone https://github.com/qnianjinri-del/AnywhereXR.git
cd AnywhereXR
python3 tools/assets.py
open app/Anywhere.xcodeproj
```

For offline setup, place all three versioned ZIP files (Worlds, Arc07 and Racing) from [Releases](https://github.com/qnianjinri-del/AnywhereXR/releases/tag/v3.0.0) in a folder. Run `python3 tools/assets.py --from /path/to/folder`. Use `--verify` alone to check installed files without a network. After `git pull --ff-only`, run setup again. If files differ, the installer stops so you can back them up. Only use `--replace` when you intend to restore the release copy. Rebuild to update the installed app.

## First visit

Pick a destination. Wait for the scene to load, then choose 拿起传送器. Pinch twice with the same hand, releasing between pinches. When the portal opens, double pinch again to cross. You can stay seated. Use the visible control bar if hand tracking is unavailable. Leave room for your hands and keep your weight on real furniture.

In 维修间 → 本地图案, choose an image you have rights to, preview it, and tap 应用涂装. Transparent horizontal PNGs work best. JPEG and HEIC still images also work, up to 32 MB and 48 megapixels. The app stores only a normalized copy locally and uploads neither the file nor hand data. The dynamic mirrors use the local artwork. The static cover and baked environment reflections keep the default artwork. Select 恢复默认 and apply to remove your custom design.

## Licensing and contributing

**Original racing visuals are restricted to noncommercial use under [CC BY-NC 4.0](LICENSES/CC-BY-NC-4.0.txt).** [MIT](LICENSE) covers code, including racing logic. [CC BY 4.0](LICENSES/CC-BY-4.0.txt) covers other original art and all original audio. The public livery uses original streaks in place of paired bull artwork. Third-party materials, trademarks and names remain subject to separate rights. [Credits and full boundaries](THIRD_PARTY.md).

Earth data from NASA Earth Observatory. Moon and star data from NASA/GSFC Scientific Visualization Studio. Cloud maps prepared by Matt Eason. Contains modified EUMETSAT data.

Fork, create a branch and open a pull request against main. Include reproducible steps and indicate which checks ran on the simulator or device. See [contributing](CONTRIBUTING.md) and the [scene guide](docs/EXTENDING.md). Bug reports in English and Chinese are welcome.
