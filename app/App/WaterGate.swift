import SwiftUI
import RealityKit

@main struct AnywhereApp: App {
    @State private var visit = Visit()
    var body: some SwiftUI.Scene {
        WindowGroup(id:"welcome") {
            Guide(visit:visit)
                .frame(width:924,height:548)
        }
        .defaultLaunchBehavior(.presented)
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .defaultSize(width:924,height:548)

        ImmersiveSpace(id:"garden") {
            GardenExperience(visit:visit)
        }
        .immersionStyle(selection:.constant(.mixed),in:.mixed)
        .upperLimbVisibility(.visible)
    }
}

private let ivory = Color(red:0.98,green:0.97,blue:0.92)
private let jade = Color(red:0.45,green:0.96,blue:0.86)
private let ink = Color(red:0.035,green:0.069,blue:0.092)
private let signal = Color(red:1,green:0.42,blue:0.18)
private let sea = Color(red:0.052,green:0.103,blue:0.137)

struct Guide: View {
    @Bindable var visit: Visit
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissWindow) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cover:UIImage?
    @State private var info=false
    @State private var paint=false

    private var title:String {
        switch visit.route {
        case .orbit:return "天弧 · 空间站"
        case .paddock:return "一号车 · 维修间"
        case .garden:return "圆明园 · 大水法"
        case .explore:return "下一站，未知"
        }
    }
    private var line:String {
        switch visit.route {
        case .orbit:return "ARC 07     /     FIRST LIGHT"
        case .paddock:return "RB19     /     ALPENRING"
        case .garden:return "Y–01     /     WHEN THE WATER RETURNS"
        case .explore:return "00     /     SURPRISE ME"
        }
    }
    private func artwork(_ r:NavigationMode) {
        let file = r == .orbit ? "Orbit/Voyage.png" : r == .paddock ? "Pit/Assemble.png":(r == .garden ? "Cover.jpg":"Unknown.jpg")
        cover=UIImage(contentsOfFile:Art.file(file).path)
    }
    private func launch() async {
        guard visit.ready, !visit.visible, !visit.pending else {return}
        visit.pending=true
        visit.message=nil
        visit.reduceMotion=reduceMotion
        visit.trace("calling immersive")
        switch await openSpace(id:"garden") {
        case .opened: visit.trace("immersive"); dismiss(id:"welcome")
        case .userCancelled:visit.trace("declined")
        case .error:
            visit.trace("immersive error")
            visit.message="请先退出其他沉浸空间，再试一次。"
        @unknown default:visit.message="未能打开沉浸空间，请重试。"
        }
        visit.pending=false
    }
    private func load() async {
        #if DEBUG && targetEnvironment(simulator)
        if visit.bench {
            if CommandLine.arguments.contains("--qa-surprise") {visit.route = .explore}
            else if CommandLine.arguments.contains("--qa-garden") {visit.route = .garden}
            else if CommandLine.arguments.contains("--qa-orbit") {visit.route = .orbit}
            else if CommandLine.arguments.contains("--qa-pit") {visit.route = .paddock}
        }
        #endif
        artwork(visit.route)
        if !visit.headSupported { visit.mode = .seated }
        await visit.prepare()
        if visit.bench && visit.ready && !CommandLine.arguments.contains("--qa-home") {
            try? await Task.sleep(for:.seconds(0.55))
            if !Task.isCancelled {await launch()}
        }
    }
    var body: some View {
        VStack(spacing:0) {
            ZStack(alignment:.bottomLeading) {
                if let cover {
                    Image(uiImage:cover).resizable().scaledToFill()
                        .frame(width:924,height:454).clipped().accessibilityHidden(true)
                }
                LinearGradient(stops:[
                    .init(color:ink.opacity(0.7),location:0),.init(color:ink.opacity(0.06),location:0.22),
                    .init(color:ink.opacity(0.015),location:0.52),.init(color:ink.opacity(0.70),location:0.856),
                    .init(color:ink,location:1)
                ],startPoint:.top,endPoint:.bottom)
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:13) {
                        HStack(spacing:12) {
                            Image(systemName:"circle.dotted").font(.system(size:22,weight:.bold)).foregroundStyle(jade)
                        Text("任意门").font(.system(size:22,weight:.semibold)).tracking(2.8)
                        Text("ANYWHERE").tracking(3.4).font(.system(size:12,weight:.semibold)).foregroundStyle(ivory.opacity(0.78))
                        }.padding(.horizontal,17).padding(.vertical,10).background(ink.opacity(0.76),in:Capsule())
                        Spacer()
                        if visit.route == .paddock {
                            Button {paint=true} label:{Label("本地图案", systemImage:"paintbrush.pointed")}
                                .disabled(visit.preparing || visit.pending || visit.visible)
                        }
                        Button {info=true} label:{Image(systemName:"info.circle").font(.title2)}
                            .buttonBorderShape(.circle).accessibilityLabel("操作与设置")
                    }
                    Spacer()
                    Text(line).font(.system(size:14,weight:.semibold,design:.monospaced)).tracking(1.75).foregroundStyle(jade)
                    HStack(alignment:.center) {
                        Text(title).font(.system(size:46,weight:.semibold,design:visit.route == .garden ? .serif:.rounded)).tracking(2.8)
                        Spacer()
                        if let message=visit.message {
                            Text(message).lineLimit(2).frame(maxWidth:360,alignment:.trailing).foregroundStyle(ivory).font(.footnote)
                        } else {
                            Label(visit.mode == .enter ? "可步入":"原地体验",systemImage:visit.mode == .enter ? "figure.walk":"chair")
                                .font(.callout.weight(.medium)).foregroundStyle(ivory.opacity(0.86))
                        }
                    }
                }.padding(.horizontal,40).padding(.top,24).padding(.bottom,17)
            }.frame(width:924,height:454)
            HStack(spacing:10) {
                ForEach(NavigationMode.allCases) { route in
                    Button {
                        guard !visit.pending,!visit.preparing,!visit.visible else {return}
                        artwork(route)
                        Task {await visit.choose(route)}
                    } label:{
                        Label(route.rawValue, systemImage: route == .orbit ? "globe.asia.australia" : route == .paddock ? "flag.checkered" : (route == .garden ? "water.waves":"shuffle"))
                            .font(.body.weight(.medium))
                            .foregroundStyle(visit.route == route ? jade:.white)
                            .frame(minWidth:78,minHeight:41)
                    }.tint(visit.route == route ? jade.opacity(0.28):.clear)
                        .disabled(visit.preparing || visit.visible || visit.pending)
                }
                Spacer()
                if !visit.ready && visit.message==nil {
                    ProgressView(value:visit.progress).frame(width:164).tint(jade)
                } else {
                    Button {
                        Task {
                            if visit.ready {await launch()}
                            else {await load()}
                        }
                    } label: {
                        HStack(spacing:17) {
                            Text(visit.ready ? "拿起传送器":"重新加载").font(.body.weight(.semibold))
                            Image(systemName:visit.ready ? "arrow.up.right":"arrow.clockwise")
                        }.foregroundStyle(ink).frame(width:177,height:47)
                    }.buttonStyle(.borderedProminent).tint(jade).disabled(visit.pending || visit.visible)
                }
            }.padding(.horizontal,33).frame(height:94)
        }
        .background(ink).clipShape(RoundedRectangle(cornerRadius:44,style:.continuous))
        .overlay { RoundedRectangle(cornerRadius:44,style:.continuous).strokeBorder(.white.opacity(0.21),lineWidth:1) }
        .sheet(isPresented:$info){VisitorNotes(visit:visit)}
        .sheet(isPresented:$paint){
            BadgeWorkbench {
                Task {await visit.choose(.paddock, reload:true)}
            }
        }
        .task { visit.trace("welcome"); await load() }
    }
}

struct VisitorNotes:View {
    @Bindable var visit:Visit
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text("传送器").font(.title)
                Spacer()
                Button {dismiss()} label:{Image(systemName:"xmark")}.buttonBorderShape(.circle).accessibilityLabel("关闭")
            }
            if visit.fingersSupported {Toggle("手部追踪",isOn:$visit.useHands)}
            if visit.headSupported {
                Toggle("允许实际走过门",isOn:Binding(get:{ visit.mode == .enter },set:{visit.mode = $0 ? .enter:.seated}))
            }
            Text("双捏开门，再双捏进入。左下角可点按操作。")
            switch visit.route {
            case .orbit:
                Text("把两手放在胸前，各捏住指尖，慢慢向两侧拉开星窗。也可单手捏住往上提。")
                Text("双捏出舱，再双捏前往对接台。移动中双捏可悬停。舱外双手拉开或合拢，可拨动昼夜。")
                Text("单手捏住，把飞船对准中心停一下。展翼后双捏去外环，或捏住前推让它离泊。外环捏住可绕行和推拉远近，松手就停。")
                Text("在外环试试掌心向上。另一只手捏住拖动可旋转月球。")
                Text("地球与星图来自 NASA 和 NASA/Goddard Space Flight Center Scientific Visualization Studio。云图由 Matt Eason 整理。Contains modified EUMETSAT data. 月面 LRO / LOLA、LROC WAC，NASA / GSFC。").font(.caption).foregroundStyle(.secondary)
            case .paddock:
                Text("任一只手握拳保持，装上前轮。双手捏住向两侧拉，或点「拆整车」。")
                Text("展开后选「动力舱」，可以看活塞运转。近看时，单手捏住拖动可翻转，两手捏住拉开或合拢可拆装。返回后握拳装车。")
                Text("入座后从胸前张手下拉面罩。绿灯亮后握拳加速，松手刹车。单手像握住轮圈一样转腕，或双手一起转。也可点「自动驾驶」。")
                Text("非官方车迷作品。原创赛车美术仅限非商业使用，按 CC BY-NC 4.0 授权。商标权归各权利人。").font(.caption).foregroundStyle(.secondary)
            case .garden:
                Text("捏住上提初石，双手捏住向两边拉。松手暂停。开泉后到「初石」观察石雕。")
            case .explore:
                Text("从天弧、维修间和大水法里选一站。再次出发会避开上一站。")
            }
            Text("原地即可体验。应用无法检测现实障碍物，请勿倚靠或坐向虚拟物体。手部数据只在本次体验中处理。").font(.callout).foregroundStyle(.secondary)
        }.lineSpacing(4).padding(39).frame(width:646)
    }
}

struct GardenExperience: View {
    var visit: Visit
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var active
    @Environment(\.dismissImmersiveSpace) private var leave
    @State private var leaving = false
    @GestureState private var touching = false
    var body: some View {
        RealityView { content, attachments in
            visit.attach(&content,panel:attachments.entity(for:"settings"))
        } attachments: {
            Attachment(id:"settings") {
                ControlBar(visit:visit) {
                    if !leaving {
                        leaving = true
                        Task { await leave() }
                    }
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance:0,coordinateSpace:.local)
                .targetedToAnyEntity()
                .updating($touching) { _,state,_ in state=true }
                .onChanged { v in
                    let offset:SIMD3<Float>=v.convert(v.translation3D,from:.local,to:.scene)
                    visit.pick(v.entity,displacement:offset,ended:false)
                }
                .onEnded { v in
                    let offset:SIMD3<Float>=v.convert(v.translation3D,from:.local,to:.scene)
                    visit.pick(v.entity,displacement:offset,ended:true)
                }
        )
        .onChange(of:touching) { _,current in if !current { visit.cancelPick() } }
        .task { await visit.begin() }
        .onChange(of:active) { _,new in
            visit.suspend(new != .active)
        }
        .onDisappear {
            visit.finish()
            openWindow(id:"welcome")
        }
    }
}

struct GardenBar: View {
    @Bindable var visit: Visit
    var leave: () -> Void
    private var cue:String? {
        guard visit.phase == .inside && visit.compact else { return nil }
        if visit.automaticStep { return "暂停" }
        switch visit.beat {
        case .fallen:return visit.gesturing ? "捏住上提" : "托起初石"
        case .latched:return visit.gesturing ? "双手拉开" : "复原"
        case .assembling:return visit.gesturing ? "继续拉开" : "继续"
        case .returningColor:return nil
        case .fountain:return visit.point == .pier ? (visit.apart ? "归位":"取下") : nil
        }
    }
    var body: some View {
        HStack(spacing:8) {
            if let cue {
                Button { visit.alternate() } label: {
                    Text(cue).font(.body.weight(.medium))
                }.tint(jade.opacity(0.36))
            }
            if visit.phase == .inside && visit.point == .quarry && visit.compact && visit.beat != .fallen {
                Button { visit.move(to:.axis) } label: {
                    Image(systemName:"arrow.up.left.and.arrow.down.right")
                }.accessibilityLabel("回中轴看全景")
            }
            if !visit.gesturing || !visit.compact {
                switch visit.phase {
                case .ready:
                    Button { visit.project() } label: {
                        Image(systemName:"sparkles")
                    }.accessibilityLabel("开门").tint(jade).foregroundStyle(ink).buttonStyle(.borderedProminent)
                case .beyond:
                    Button { visit.enterHere() } label: {
                        Image(systemName:"arrow.up")
                    }.accessibilityLabel("原地入园").tint(jade).foregroundStyle(ink).buttonStyle(.borderedProminent)
                default: EmptyView()
                }
            }
            if !visit.compact {
                if visit.phase == .inside {
                    ForEach(Vantage.allCases.filter { visit.beat == .fountain ? $0 != .quarry : $0 != .pier }) { v in
                        Button(v.rawValue) { visit.move(to:v) }.tint(visit.point == v ? jade.opacity(0.43) : Color.clear)
                    }
                    if visit.beat == .fountain {
                        Button { visit.replay(); visit.controls() } label: {
                            Image(systemName:"water.waves").symbolEffect(.pulse,isActive:visit.reflowing)
                        }.accessibilityLabel("重放喷泉").disabled(visit.reflowing)
                    }
                    if visit.beat != .fallen {
                        Button { visit.newGarden() } label: { Image(systemName:"clock.arrow.circlepath") }
                        .accessibilityLabel("回到遗址")
                    }
                    Button { visit.keepFinder.toggle(); visit.controls() } label: {
                        Image(systemName:visit.keepFinder ? "hand.raised.slash" : "hand.raised")
                    }.accessibilityLabel(visit.keepFinder ? "收起传送器" : "拿起传送器")
                }
                if visit.phase == .inside || visit.phase == .beyond {
                    Button { visit.clearDoor() } label: { Image(systemName:"arrow.uturn.backward") }
                        .accessibilityLabel("回房间")
                }
                Button { visit.toggleSound() } label: {
                    Image(systemName:visit.audible ? "speaker.wave.2" : "speaker.slash")
                }.accessibilityLabel("切换声音")
                Button(action:leave) { Image(systemName:"xmark") }.accessibilityLabel("结束游园")
            }
            Button { visit.controls() } label: {
                Image(systemName:visit.compact ? "ellipsis" : "chevron.down")
            }.accessibilityLabel(visit.compact ? "展开菜单" : "收起菜单")
        }
        .buttonBorderShape(.capsule)
        .fixedSize().padding(visit.compact ? 3 : 10).glassBackgroundEffect(in:Capsule())
    }
}

struct ControlBar:View {
    @Bindable var visit:Visit
    var leave:()->Void
    var body:some View {
        if visit.isOrbit {OrbitBar(visit:visit,leave:leave)}
        else if visit.isPit {PitBar(visit:visit,leave:leave)}
        else {GardenBar(visit:visit,leave:leave)}
    }
}

private struct PitBar:View {
    @Bindable var visit:Visit
    var leave:()->Void
    var action:String {
        switch visit.job {
        case .wheel:return visit.autoOn || visit.engaged ? "暂停" : (visit.gesturing ? "握拳装轮":"装前轮")
        case .car:return visit.autoOn || visit.engaged ? "暂停":(visit.openingBay ? "继续拆开":visit.gesturing ? "再握拳":"装整车")
        case .complete:return "入座"
        case .helmet:return visit.gesturing ? "胸前下拉":"拉下面罩"
        case .ignition:return visit.autoOn ? "制动":"自动驾驶"
        }
    }
    var icon:String {
        switch visit.job {
        case .wheel,.car:return visit.autoOn ? "pause.fill":"hand.raised.fill"
        case .complete:return "steeringwheel"
        case .helmet:return "arrow.down"
        case .ignition:return visit.autoOn ? "pause.fill":"gauge.with.dots.needle.67percent"
        }
    }
    var body:some View {
        VStack(spacing:9) {
            if visit.phase == .inside && !visit.compact {
                HStack(spacing:6) {
                    ForEach(PitView.allCases.filter{($0 != .chase || visit.chaseAvailable) && ($0 != .apron || visit.pitOpen) && ($0 != .cockpit || visit.job == .complete || visit.seated)}) { stop in
                        Button(stop.rawValue){visit.lookAt(stop)}
                            .tint(visit.currentView == stop ? jade.opacity(0.38):.clear)
                            .disabled(stop == .cockpit && visit.currentView == .cockpit)
                    }
                }.fixedSize().padding(7).glassBackgroundEffect(in:Capsule())
            }
            HStack(spacing:7) {
                if visit.compact && visit.phase == .inside,let unit=visit.closeUnit {
                    Button {visit.finishDetail()} label:{Image(systemName:"arrow.uturn.backward")}
                        .accessibilityLabel("回到动力舱")
                    Button {visit.stepUnit(-1)} label:{Image(systemName:"chevron.left")}
                        .accessibilityLabel("上一件")
                    Menu {
                        ForEach(DetailGroup.allCases) { part in
                            Button {visit.examineUnit(part)} label:{
                                if part==unit {Label(part.rawValue,systemImage:"checkmark")} else {Text(part.rawValue)}
                            }
                        }
                    } label:{Text(unit.rawValue).frame(minWidth:112)}
                    Button {visit.stepUnit(1)} label:{Image(systemName:"chevron.right")}
                        .accessibilityLabel("下一件")
                    Button {visit.separateUnit()} label:{
                        Label(visit.detailOpen ? "合拢":"展开",systemImage:visit.detailOpen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right")
                    }.tint(jade.opacity(0.32))
                } else if visit.compact && visit.phase == .inside {
                    if visit.job == .complete {
                        Button { visit.serviceBay() } label: {
                            Label(visit.currentView == .engine ? "拆发动机":"拆整车",systemImage:"wrench.and.screwdriver")
                        }.tint(signal.opacity(0.33))
                    }
                    if visit.job == .ignition {
                        Button {visit.lookAt(visit.currentView == .chase ? .cockpit:.chase)} label:{
                            Image(systemName:visit.currentView == .chase ? "steeringwheel":"car.rear")
                        }.accessibilityLabel(visit.currentView == .chase ? "回到座舱":"车尾跟拍")
                        .disabled(!visit.chaseAvailable)
                    }
                    if (visit.canStudy || visit.job == .complete) && visit.currentView != .engine {
                        Button {visit.lookAt(visit.currentView == .display ? .arrival:.display)} label:{
                            Image(systemName:visit.currentView == .display ? "door.garage.open":"rotate.3d")
                        }.accessibilityLabel(visit.currentView == .display ? "回到车房":"展车转台")
                    }
                    if visit.canStudy {
                        if visit.currentView == .engine {
                            Button {visit.examineUnit(.piston)} label:{
                                Label("近看",systemImage:"plus.magnifyingglass")
                            }.tint(jade.opacity(0.26))
                            Button {visit.cutawayMode()} label:{
                                Label(visit.cutaway ? "零件全景":"看活塞运转",systemImage:"engine.combustion")
                            }.tint(signal.opacity(0.33))
                        } else {
                            Button {visit.lookAt(.engine)} label:{
                                Label("动力舱",systemImage:"engine.combustion")
                            }.tint(signal.opacity(0.33))
                        }
                    }
                    Button { visit.operate() } label: {
                        HStack(spacing:8) {
                            ZStack {
                                Image(systemName:icon)
                                    .opacity(visit.engaged && (visit.job == .wheel || visit.job == .car) ? 0:1)
                                Image(systemName:"pause.fill")
                                    .opacity(visit.engaged && (visit.job == .wheel || visit.job == .car) ? 1:0)
                            }.frame(width:31,height:28)
                            if !visit.gesturing || visit.tipVisible || visit.autoOn ||
                                visit.job == .complete || visit.nearSeat {
                                Text(action).font(.body.weight(.medium)).frame(minWidth:90)
                            }
                        }
                    }.tint(visit.job == .complete ? jade.opacity(0.5):jade.opacity(0.24)).accessibilityLabel(action)
                }
                if !visit.gesturing || !visit.compact {
                    if visit.phase == .ready {
                        Button { visit.project() } label:{ Image(systemName:"sparkles") }
                            .accessibilityLabel("开门").tint(jade).foregroundStyle(ink).buttonStyle(.borderedProminent)
                    } else if visit.phase == .beyond {
                        Button { visit.enterHere() } label:{Image(systemName:"arrow.up")}
                            .accessibilityLabel("原地进入").tint(jade).foregroundStyle(ink).buttonStyle(.borderedProminent)
                    }
                }
                if !visit.compact {
                    if visit.phase == .inside {
                        Button { visit.restartPit() } label:{Image(systemName:"arrow.counterclockwise")}
                            .accessibilityLabel("重新装车")
                    }
                    if visit.phase == .beyond || visit.phase == .inside {
                        Button { visit.clearDoor() } label:{Image(systemName:"arrow.uturn.backward")}.accessibilityLabel("回房间")
                    }
                    Button { visit.toggleSound() } label:{Image(systemName:visit.audible ? "speaker.wave.2":"speaker.slash")}
                        .accessibilityLabel("切换声音")
                    Button(action:leave){Image(systemName:"xmark")}.accessibilityLabel("结束探索")
                }
                Button { visit.controls() } label:{Image(systemName:visit.compact ? "ellipsis":"chevron.down")}
                    .accessibilityLabel(visit.compact ? "展开菜单":"收起菜单")
            }.fixedSize().padding(visit.compact ? 3:8).glassBackgroundEffect(in:Capsule())
        }.buttonBorderShape(.capsule)
        // The glass shrinks with its content. Keep the backing surface
        // allocated when a changing action label would otherwise recreate it.
        .frame(minWidth:visit.compact ? 644:802,minHeight:visit.compact ? 84:162,alignment:.bottom)
    }
}
