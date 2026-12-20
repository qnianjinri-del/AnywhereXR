import Foundation
import simd

// A flat open hand, facing the zenith, offers a surface for the tellurion.
// Classification uses wrist and finger joints in global metres. It is independent
// from the pressure and double-pinch recognizers and records no tracking data.
struct ArcPalms {
    private struct Offer {
        var origin=XYZ.zero
        var recorded:Double = -20
        var began:Double = -20
        var eligible=false
        mutating func take(_ center:XYZ?,_ now:Double) {
            guard let point=center,finite3(point),now.isFinite,now>=recorded else{return}
            if now-recorded>0.164 || simd_distance(point,origin)>0.149 {began=now;eligible=false}
            origin=point;recorded=now
            if now-began>=0.335 {eligible=true}
        }
        func stable(_ now:Double)->Bool {eligible && now>=recorded-0.008 && now-recorded<0.168}
    }
    private var left=Offer(),right=Offer()
    mutating func reset() {left=Offer();right=Offer()}
    static func palm(right:Bool,wrist:XYZ,index:XYZ,middle:XYZ,little:XYZ,
                     tip:XYZ,centerTip:XYZ,outerTip:XYZ,thumb:XYZ?)->XYZ? {
        let width=index-little,front=middle-wrist
        guard (0.032...0.116).contains(simd_length(width)),
              (0.046...0.156).contains(simd_length(front)),
              finite3(tip),finite3(centerTip),finite3(outerTip) else{return nil}
        if let thumb,simd_distance(thumb,tip)<0.042 {return nil}
        // The thumb is on the outside when both hands are open and facing up.
        let n=simd_cross(right ? width:-width,front)
        if n.y<0.00075 || n.y<0.57*simd_length(n) {return nil}
        let f=unit(front)
        let mean=0.5*(index+little)
        guard simd_dot(tip-index,f)>0.028,simd_dot(centerTip-middle,f)>0.035,
              simd_dot(outerTip-mean,f)>0.013,simd_length(centerTip-middle)<0.144,
              simd_length(tip-index)<0.146,simd_length(outerTip-little)<0.148 else{return nil}
        return wrist*0.315+middle*0.365+mean*0.32
    }
    mutating func sample(_ point:XYZ?,right:Bool,at now:Double) {
        if right {self.right.take(point,now)}else{left.take(point,now)}
    }
    func best(_ now:Double,eye:XYZ,prefer:Bool?)->(XYZ,Bool)? {
        for r in [prefer ?? true,!(prefer ?? true)] {
            let v=r ? right:left
            if !v.stable(now) {continue}
            let h=v.origin-eye
            let forward=hypot(h.x,h.z)
            if (0.282...1.08).contains(forward) && (-0.73...0.114).contains(h.y) {
                return (v.origin,r)
            }
        }
        return nil
    }
}

struct Tellurion {
    private(set) var manual=false
    private(set) var side:Bool?
    private(set) var amount:Float=0
    private(set) var present=false
    private(set) var twist:Float = -0.264
    private(set) var tilt:Float = -0.083
    private(set) var center=XYZ.zero
    private var old:XYZ?
    private var finger:UInt64=0
    private var neutralAge:Float=0
    private var waitForNeutral=false
    private var wasHeld=false
    private var turned:Float=0
    private var coast:Float=0
    var visible:Bool {amount>0.001}
    var showing:Bool {present || manual}
    var active:Bool {visible || showing || wasHeld}
    var rotating:Bool {turned>0.038}
    var growth:Float {smooth(0,1,amount)}
    var radius:Float {0.078*growth}
    var attitude:simd_quatf {
        simd_quatf(angle:tilt,axis:XYZ(1,0,0))*simd_quatf(angle:twist,axis:up)
    }
    mutating func close() {
        present=false;manual=false;side=nil;waitForNeutral=true;neutralAge=0
        old=nil;finger=0;turned=0;coast=0
    }
    mutating func toggle() {
        if showing {close();return}
        manual=true;waitForNeutral=false
    }
    // Relative points are in the anchored stage frame, not the rotating eye frame.
    // The motion of the other hand rotates the relief. It cannot steer the exterior
    // survey rail until it has released the surface.
    mutating func tick(_ h:ArcGrip,available:Bool,dt:Float,reduced:Bool)->Bool {
        if waitForNeutral {
            // A menu action can reset the sample filter. Keep a deliberate dismiss
            // latched long enough to distinguish this from lowering the hand.
            neutralAge = h.offer==nil ? neutralAge+dt:0
            if neutralAge>0.63 {waitForNeutral=false}
        }
        if !available {
            if active {self=Tellurion()}
            return false
        }
        var next:XYZ?
        var point:XYZ?
        if manual {
            next=XYZ(0,-0.054,-0.497)
            if !h.dual {point=h.focus}
        }else if let p=h.offer,!waitForNeutral {
            let r=h.offeredRight
            if (r ? h.right:h.left) == nil {
                point=r ? h.left:h.right
                if side != r && visible {close()}
                else {side=r;next=p+up*0.149}
            }
        }
        if let p=next {
            if !visible {center=p}
            let delta=p-center
            let length=simd_length(delta)
            if length>0.215 {center=p;amount=0}
            else {center+=delta*min(1-exp(-dt*23.7),dt*1.58/max(0.00001,length))}
            present=true
        }else {present=false;side=nil}
        if reduced {amount=present ? 1:0}
        else {amount=sat(amount+(present ? 2.59:-4.34)*dt)}
        if let p=point,present {
            wasHeld=true;coast=0.42
            if h.tag==finger,let last=old {
                let delta=p-last
                if simd_length(delta)<0.115 {
                    let d=SIMD2(delta.x,delta.y)
                    if simd_length(d)>0.00037 {
                        twist+=delta.x*8.65
                        tilt=max(-1.41,min(1.41,tilt-delta.y*6.81))
                    }
                    turned+=simd_length(d)
                }
            }else{turned=0}
            old=p;finger=h.tag
        }else {
            old=nil;finger=0;turned=0
            if h.focus==nil {wasHeld=false}
            if coast>0 {coast=max(0,coast-dt)}
            if present && !reduced && coast==0 {twist+=dt*0.128}
        }
        twist=twist.truncatingRemainder(dividingBy:tau)
        return active && !h.dual
    }
}
