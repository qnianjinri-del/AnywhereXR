import ARKit
import Foundation
import QuartzCore
import simd

/// No camera feed, world mesh, map, hand coordinates or biometrics leave this transient session.
@MainActor final class Attend {
    private var session: ARKitSession?
    private var world: WorldTrackingProvider?
    private var reader: Task<Void,Never>?
    private var left = PinchPair(), right = PinchPair()
    private var holdLeft = Press(), holdRight = Press()
    var garden = GardenHands()
    var pit = PitHands()
    var serviceHands=ServiceHands()
    var inPaddock = false
    var inOrbit=false
    var tips=OrbitTips()
    var palms=ArcPalms()
    var readingVisor = false
    var holdingEmitter = true
    var allowStart = false
    func primed(_ now:Double) -> Bool {
        left.waitingForSecond(at:now) || right.waitingForSecond(at:now)
    }
    private var expire: Double = -1
    private var rightHeld = true
    private var hand: XYZ?
    private(set) var handAccess = false
    private(set) var handFailure = false
    var contact: ((XYZ,Double) -> Void)?

    func begin(useHands: Bool) async {
        guard WorldTrackingProvider.isSupported else { return }
        let ar = ARKitSession()
        let tracking = WorldTrackingProvider()
        session = ar
        world = tracking
        var both: HandTrackingProvider?
        if useHands && HandTrackingProvider.isSupported {
            let rights = await ar.requestAuthorization(for:[.handTracking])
            guard session === ar, !Task.isCancelled else { return }
            if rights[.handTracking] == .allowed { both = HandTrackingProvider() }
            else { handFailure = true }
        }
        do {
            if let both {
                try await ar.run([tracking,both])
                guard session === ar, !Task.isCancelled else { ar.stop(); return }
                handAccess = true
                reader = Task { [weak self] in
                    for await change in both.anchorUpdates {
                        if Task.isCancelled { return }
                        self?.read(change.anchor,visible:change.event != .removed)
                    }
                }
            } else {
                try await ar.run([tracking])
            }
        } catch {
            guard session === ar, !Task.isCancelled else { return }
            ar.stop()
            handAccess = false
            handFailure = useHands
            let second = ARKitSession(), fallback = WorldTrackingProvider()
            session = second; world = fallback
            do { try await second.run([fallback]) }
            catch { world = nil }
        }
    }
    func end() {
        reader?.cancel(); reader = nil
        session?.stop(); session = nil
        world = nil
        handAccess = false; handFailure = false
        hand = nil; expire = -1
        clear()
    }
    #if DEBUG && targetEnvironment(simulator)
    func simLeft() { rightHeld.toggle() }
    #endif
    var isRight: Bool { rightHeld }
    func walking(_ t: Double) -> Bool { holdLeft.held(at:t) || holdRight.held(at:t) }
    func stopTransit() { left.reset(); right.reset(); stopWalk() }
    func clear() { palms.reset();tips.release(); stopTransit(); garden.reset(); pit.reset();serviceHands.release() }
    func stopWalk() { holdLeft.cancel(); holdRight.cancel() }
    private func release(_ r: Bool) {
        tips.update(r,gap:nil,point:nil,now:CACurrentMediaTime())
        garden.update(rightHand:r,gap:nil,at:CACurrentMediaTime(),point:nil)
        serviceHands.sample(right:r,gap:nil,point:nil,at:CACurrentMediaTime())
        // A single missed anchor must not erase the first of two taps.
        // Down/up still has to be observed on the same hand.
        let now=CACurrentMediaTime()
        if r { _=right.update(gap:nil,at:now);holdRight.cancel() }
        else { _=left.update(gap:nil,at:now);holdLeft.cancel() }
    }
    func head(_ time: Double) -> simd_float4x4? {
        guard let world, world.state == .running, let a = world.queryDeviceAnchor(atTimestamp:time), a.isTracked else { return nil }
        return a.originFromAnchorTransform
    }
    func palm(_ t: Double) -> XYZ? { t < expire ? hand : nil }
    private func read(_ anchor: HandAnchor, visible: Bool) {
        let r = anchor.chirality == .right
        let now = CACurrentMediaTime()
        guard visible && anchor.isTracked, let bones = anchor.handSkeleton else {
            if inPaddock { pit.update(right:r,sample:nil,time:now,relative:nil,readingVisor:false) }
            release(r)
            return
        }
        let transform = anchor.originFromAnchorTransform
        func point(_ part: HandSkeleton.JointName) -> XYZ? {
            let bone = bones.joint(part)
            // Closed fingers naturally hide one another. With a tracked
            // hand, use ARKit's inferred joint too. The palm and segment
            // checks below reject a broken skeleton instead of losing a fist.
            let result = (transform * bone.anchorFromJointTransform).point
            return finite3(result) ? result : nil
        }
        if inOrbit && !holdingEmitter {
            if let hand=point(.wrist),let i=point(.indexFingerKnuckle),let m=point(.middleFingerKnuckle),
               let l=point(.littleFingerKnuckle),let a=point(.indexFingerTip),
               let b=point(.middleFingerTip),let c=point(.ringFingerTip) {
                let surface=ArcPalms.palm(right:r,wrist:hand,index:i,middle:m,little:l,
                                     tip:a,centerTip:b,outerTip:c,thumb:point(.thumbTip))
                palms.sample(surface,right:r,at:now)
            }
        }
        var wrap: Float = 1
        if inPaddock && !holdingEmitter {
            func digit(_ a:HandSkeleton.JointName,_ b:HandSkeleton.JointName,
                       _ c:HandSkeleton.JointName,_ d:HandSkeleton.JointName)->DigitArc {
                DigitArc(base:point(a),pip:point(b),dip:point(c),tip:point(d))
            }
            let fingers = [
                digit(.indexFingerKnuckle,.indexFingerIntermediateBase,.indexFingerIntermediateTip,.indexFingerTip),
                digit(.middleFingerKnuckle,.middleFingerIntermediateBase,.middleFingerIntermediateTip,.middleFingerTip),
                digit(.ringFingerKnuckle,.ringFingerIntermediateBase,.ringFingerIntermediateTip,.ringFingerTip),
                digit(.littleFingerKnuckle,.littleFingerIntermediateBase,.littleFingerIntermediateTip,.littleFingerTip)
            ]
            var sample: HandShape?
            var relative: XYZ?
            if let w=point(.wrist), let p=fingers[1].base ?? fingers[2].base ?? fingers[0].base {
                let palm=w*0.36+p*0.64
                sample=HandShape(arcs:fingers,wrist:w,palm:palm)
                if readingVisor, let pose=head(now) {
                    let local=pose.inverse * SIMD4<Float>(palm.x,palm.y,palm.z,1)
                    relative=XYZ(local.x,local.y,local.z)
                }
            }
            // A closed fist often occludes the thumb. Pinch and fist samples
            // expire independently, including on tracking loss.
            let geometry=sample?.shape
            pit.update(right:r,sample:sample,time:now,relative:relative,readingVisor:readingVisor,
                       allowStart:allowStart,geometry:geometry)
            if let curl=geometry?.grip ?? sample?.curl, curl>0.55 {
                if r {right.reset()} else {left.reset()}
                release(r); return
            }
        }
        guard let thumb = point(.thumbTip), let index = point(.indexFingerTip) else { release(r); return }
        let gap = simd_distance(thumb,index)
        guard gap.isFinite, gap<0.195 else {release(r);return}
        if let a=point(.indexFingerKnuckle),let b=point(.littleFingerKnuckle) {
            let width=simd_distance(a,b)
            if width>0.035 && width<0.10 {wrap=max(0.93,min(1.10,width/0.061))}
        }
        contactSample(right:r,gap:gap,width:wrap,midway:(thumb+index)*0.5,
                      knuckle:point(.middleFingerKnuckle),at:now)
    }
    #if DEBUG && targetEnvironment(simulator)
    func simulateTrigger(right r:Bool,at p:XYZ) async {
        // Feed metric finger gaps, never bypass project/enter input gates.
        for gap:Float in [0.046,0.038,0.0238,0.020,0.036,0.037,0.0235,0.042] {
            contactSample(right:r,gap:gap,width:1,midway:p,knuckle:p,at:CACurrentMediaTime())
            try? await Task.sleep(for:.milliseconds(57))
        }
    }
    #endif
    private func contactSample(right r:Bool,gap:Float,width wrap:Float,midway:XYZ,
                               knuckle:XYZ?,at now:Double) {
        let contactDistance=gap/wrap
        if r { holdRight.update(gap,at:now) } else { holdLeft.update(gap,at:now) }
        let completed = r ? right.update(gap:contactDistance,at:now) : left.update(gap:contactDistance,at:now)
        if inOrbit {tips.update(r,gap:contactDistance,point:midway,now:now)}
        else if !inPaddock { garden.update(rightHand:r,gap:gap,at:now,point:midway) }
        else {serviceHands.sample(right:r,gap:gap,point:midway,at:now)}
        let base = knuckle ?? midway
        let p = 0.58*base + 0.42*midway + up*0.007
        if completed || r == rightHeld || now > expire || contactDistance <= 0.0265 {
            rightHeld = r
            hand = p
            expire = now + 0.23
        }
        if completed { contact?(p,now) }
    }
}

@MainActor final class DisplayPulse: NSObject {
    private var link: CADisplayLink?
    private var perform: ((Double) -> Void)?
    func start(_ action: @escaping (Double) -> Void) {
        stop()
        perform = action
        let link = CADisplayLink(target:self,selector:#selector(tick(_:)))
        self.link = link
        link.add(to:.main,forMode:.common)
    }
    @objc private func tick(_ link: CADisplayLink) { perform?(CACurrentMediaTime()) }
    func stop() { link?.invalidate(); link = nil; perform = nil }
}
