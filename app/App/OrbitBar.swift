import SwiftUI

struct OrbitBar:View {
    @Bindable var visit:Visit
    let leave:()->Void
    private var accent:Color {Color(red:0.49,green:0.91,blue:1)}
    private var icon:String {
        if visit.arcMoving {return "pause.fill"}
        if visit.arcPaused {return "play.fill"}
        if visit.arcMoon {return "moon.fill"}
        switch visit.arcStop {
        case .bridge:return visit.arcReady ? "arrow.up.forward":"sunrise.fill"
        case .rail:return "scope"
        case .lock:return visit.arcMoored ? "globe.asia.australia":"dot.scope"
        case .apex:return "arrow.uturn.left"
        }
    }
    var body:some View {
        VStack(spacing:10) {
            if !visit.compact && visit.phase == .inside {
                HStack(spacing:9) {
                    ForEach(ArcStop.allCases,id:\.self) {loc in
                        Button(loc.rawValue) {visit.arcTravel(loc)}
                            .disabled(!visit.arcReady && loc != .bridge)
                            .tint(visit.arcStop == loc ? accent.opacity(0.32):.clear)
                    }
                    Button {visit.arcCenter()} label:{Image(systemName:"scope")}
                        .accessibilityLabel("以当前位置和朝向为中心")
                }.padding(8).glassBackgroundEffect(in:Capsule())
            }
            HStack(spacing:5) {
                if visit.phase == .inside {
                    if visit.compact {
                        Button {visit.arcAdvance()} label:{
                            Label(visit.arcHint,systemImage:icon)
                                .font(.body.weight(.medium)).frame(minWidth:96)
                        }.tint(accent.opacity(0.18)).foregroundStyle(accent)
                    }else{
                        if visit.arcStop == .apex && !visit.arcPaused {
                            Button {visit.arcGlobe()} label:{Image(systemName:visit.arcMoon ? "moon.fill":"moon")}.accessibilityLabel(visit.arcMoon ? "收起月球":"唤出月球")
                        }
                        if visit.arcStop == .apex && !visit.arcPaused && !visit.arcMoon {
                            Button {visit.arcStep(-5.65,0)} label:{Image(systemName:"arrow.left")}.accessibilityLabel("沿环左移")
                            Button {visit.arcStep(0,-5.13)} label:{Image(systemName:"minus.magnifyingglass")}.accessibilityLabel("拉远环面")
                            Button {visit.arcStep(0,5.13)} label:{Image(systemName:"plus.magnifyingglass")}.accessibilityLabel("靠近环面")
                            Button {visit.arcStep(5.65,0)} label:{Image(systemName:"arrow.right")}.accessibilityLabel("沿环右移")
                        }
                        if visit.arcStop == .bridge && !visit.arcPaused {
                            Button(visit.arcCanClose ? "关闭星窗":"开启星窗") {visit.arcShutter()}
                        }
                        if visit.arcStop == .lock && visit.arcMoored {
                            Button("解除对接"){visit.arcDeparture()}
                        }
                        Button(visit.arcLight ? "入夜":"日出"){visit.arcDay()}
                    }
                } else if !visit.gesturing || !visit.compact {
                    if visit.phase == .ready {
                        Button {visit.project()} label:{Image(systemName:"sparkles")}
                            .accessibilityLabel("开门").tint(accent.opacity(0.4))
                    }else if visit.phase == .beyond {
                        Button {visit.enterHere()} label:{Image(systemName:"arrow.up")}
                            .accessibilityLabel("原地进入").tint(accent.opacity(0.4))
                    }
                }
                if !visit.compact {
                    if visit.phase == .beyond || visit.phase == .inside {
                        Button {visit.clearDoor()} label:{Image(systemName:"arrow.uturn.backward")}
                            .accessibilityLabel("回到房间")
                    }
                    Button {visit.toggleSound()} label:{Image(systemName:visit.audible ? "speaker.wave.2":"speaker.slash")}
                        .accessibilityLabel("切换声音")
                    Button(action:leave){Image(systemName:"xmark")}.accessibilityLabel("结束探索")
                }
                Button {visit.controls()} label:{ Image(systemName:visit.compact ? "ellipsis":"chevron.down") }
                    .accessibilityLabel(visit.compact ? "更多操作":"收起")
            }.padding(visit.compact ? 3:8).glassBackgroundEffect(in:Capsule())
        }.buttonBorderShape(.capsule)
            .frame(minWidth:visit.compact ? 340:669,minHeight:visit.compact ? 76:160,alignment:.bottom)
    }
}
