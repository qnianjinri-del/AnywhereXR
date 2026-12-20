#if DEBUG && targetEnvironment(simulator)
import Foundation
import RealityKit
import simd
/// Repeatable camera paths, only inside the test simulator. The headset
/// never drives the visitor's head or gaze. Everything here is 3D scene motion.
struct PitCamera {
    var start:Double
    var path:String
    @MainActor func at(_ now:Double,base:ViewBase,room:Entity) {
        let t=Float(now-start)
        func glide(_ a:XYZ,_ b:XYZ,_ u:Float)->XYZ {a+(b-a)*u}
        var eye=PitView.arrival.eye,aim=PitView.arrival.aim
        switch path {
        case "frontthree":
            let u=smooth(-0.75,4.33,t)
            eye=glide(XYZ(-1.361,0.746,-4.822),XYZ(-3.212,1.114,-3.125),u)
            aim=glide(XYZ(-0.02,0.452,-1.062),XYZ(-0.412,0.504,-0.447),u)
        case "stud":
            let u=smooth(-0.36,3.03,t)
            eye=glide(XYZ(-1.181,0.684,-2.208),XYZ(-1.154,0.483,-1.959),u)
            aim=glide(XYZ(-0.997,0.416,-1.645),XYZ(-1.023,0.378,-1.651),u)
        case "wheel19":
            let u=smooth(0.03,3.63,t)
            eye=glide(XYZ(-2.533,0.793,-2.782),XYZ(-1.818,0.55,-1.513),u)
            aim=glide(XYZ(-1.284,0.462,-1.661),XYZ(-0.98,0.389,-1.717),u)
        case "livery":
            let u=smooth(-0.74,4.224,t)
            eye=glide(XYZ(-2.39,0.772,-1.315),XYZ(-2.41,0.942,1.136),u)
            aim=glide(XYZ(-0.447,0.507,-0.134),XYZ(-0.229,0.559,0.761),u)
        case "spread19":
            // Reveal the rear transmission by continuing around the left side.
            let u=smooth(-0.38,9.17,t),a=0.482+1.696*u,r=4.816-0.31*u
            eye=XYZ(-r*sin(a),0.853+1.49*u,-r*cos(a)-0.18)
            aim=XYZ(-0.119,0.455+0.465*smooth(1.24,5.84,t),-0.355+0.619*u)
        case "gear19":
            let u=smooth(-1.081,3.766,t)
            eye=glide(XYZ(-2.358,1.092,3.37),XYZ(-1.953,1.486,1.941),u)
            aim=glide(XYZ(-0.126,0.767,1.596),XYZ(0.049,0.864,1.299),u)
        case "heart19":
            let u=smooth(-0.513,3.861,t)
            eye=glide(XYZ(-0.432,1.758,0.102),XYZ(-0.864,1.427,0.547),u)
            aim=glide(XYZ(0.098,0.801,0.813),XYZ(0.047,0.801,0.914),u)
        case "bank19":
            let u=smooth(-1.426,5.848,t)
            eye=glide(XYZ(1.873,2.041,2.472),XYZ(2.583,1.467,0.361),u)
            aim=glide(XYZ(-0.092,0.917,1.142),XYZ(0.065,0.912,1.163),u)
        case "fire19":
            let u=smooth(-0.436,5.979,t)
            eye=glide(XYZ(2.582,1.467,0.361),XYZ(1.076,1.618,0.645),u)
            aim=glide(XYZ(0.065,0.912,1.163),XYZ(0.141,0.967,1.072),u)
        case "throw19":
            let u=smooth(-0.658,4.071,t)
            eye=glide(XYZ(-0.921,0.675,1.704),XYZ(-1.204,0.919,0.618),u)
            aim=glide(XYZ(-0.092,0.865,1.31),XYZ(0.017,0.95,1.095),u)
        case "pin19":
            let u=smooth(-0.704,5.649,t)
            eye=glide(XYZ(1.784,1.326,0.767),XYZ(2.513,1.683,1.788),u)
            aim=XYZ(0,0.939,1.14)
        case "restore19":
            let u=smooth(0.284,8.014,t)
            let a=1.052+1.452*u
            let d=2.31+2.432*smooth(1.523,6.34,t)
            eye=XYZ(d*sin(a),1.674-0.458*u,d*cos(a)+1.14*(1-u))
            aim=XYZ(0.051,0.943-0.412*u,1.081-1.405*smooth(2.276,6.9,t))
        case "carbon19":
            let u=smooth(-0.602,4.244,t)
            eye=glide(XYZ(2.582,1.352,3.711),XYZ(1.168,0.758,4.099),u)
            aim=glide(XYZ(0.166,0.587,0.548),XYZ(0.055,0.569,1.735),u)
        case "badge19":
            let u=smooth(-0.843,4.344,t)
            eye=glide(XYZ(-2.884,1.232,-4.294),XYZ(-2.373,0.724,-4.139),u)
            aim=glide(XYZ(0.116,0.611,-0.472),XYZ(-0.011,0.517,-0.683),u)
        case "seat19":
            let u=smooth(0.019,1.428,t),v=smooth(3.374,4.782,t)
            eye=PitView.cockpit.eye+XYZ(-0.018*u,0.001*u,-0.008*u)
            aim=eye+XYZ(-0.017*u,-tan((4.9+7.7*u-10.95*v)*Float.pi/180),-1)
        case "wall":
            eye=XYZ(-4.16,1.63,-0.546);aim=XYZ(-6.397,1.58,-0.546)
        case "rim":
            let k=smooth(0,6.85,t)
            eye=glide(XYZ(-2.75,0.676,-2.62),XYZ(-2.075,0.478,-1.817),k)
            aim=glide(XYZ(-1.438,0.614,-1.70),XYZ(-0.842,0.368,-1.695),k)
        case "brake":
            let k=smooth(0,2.32,t)
            eye=glide(XYZ(-1.044,0.617,-2.182),XYZ(-1.081,0.502,-2.013),k)
            aim=glide(XYZ(-0.831,0.393,-1.671),XYZ(-0.865,0.371,-1.668),k)
        case "hub":
            let k=smooth(0,3.03,t)
            eye=glide(XYZ(-2.334,0.568,-2.165),XYZ(-2.021,0.455,-2.048),k)
            aim=glide(XYZ(-1.209,0.504,-1.703),XYZ(-0.86,0.359,-1.68),k)
        case "lift":
            let k=smooth(0,7.58,t)
            eye=glide(XYZ(-3.95,1.32,-3.412),XYZ(-2.364,0.863,-4.323),k)
            aim=glide(XYZ(-0.259,0.551,-0.485),XYZ(-0.11,0.439,-0.683),k)
        case "motor":
            let k=smooth(0,3.45,t)
            eye=glide(XYZ(-1.12,1.082,1.553),XYZ(-0.789,1.145,1.422),k)
            aim=glide(XYZ(-0.051,0.723,1.027),XYZ(-0.109,0.762,1.171),k)
        case "inspect":
            let k=smooth(0,5.16,t)
            eye=glide(XYZ(2.566,1.49,1.433),XYZ(1.993,1.816,0.684),k)
            aim=glide(XYZ(0.113,0.792,1.013),XYZ(0.023,0.759,1.002),k)
        case "relock":
            let k=smooth(0,5.02,t)
            eye=glide(XYZ(2.238,1.475,0.445),XYZ(3.529,1.26,-2.136),k)
            aim=glide(XYZ(0.009,0.745,1.095),XYZ(0,0.536,-0.236),k)
        case "roll":
            let k=smooth(0,4.16,t)
            eye=glide(XYZ(2.378,0.842,4.507),XYZ(2.87,1.058,3.57),k)
            aim=glide(XYZ(0.051,0.531,0.279),XYZ(0.085,0.526,0.167),k)
        case "dash":
            let k=smooth(0,1.18,t),j=smooth(4.47,5.36,t)
            eye=PitView.cockpit.eye+XYZ(-0.029*k,0.004*k,-0.013*k)
            aim=eye+XYZ(0,-tan((17.4*k-12.6*j)*Float.pi/180),-1)
        case "night":
            let k=smooth(0,3.28,t)
            eye=glide(XYZ(-1.24,1.271,-5.98),XYZ(0.395,1.17,-6.924),k)
            aim=glide(XYZ(0.294,1.518,-19.42),XYZ(-0.08,2.12,-19.62),k)
        case "finish":
            let k=smooth(0,3.63,t)
            eye=glide(XYZ(-3.112,0.805,-4.139),XYZ(-3.812,1.192,-4.216),k)
            aim=glide(XYZ(-0.224,0.508,-0.378),XYZ(-0.151,0.597,-0.373),k)
        default:return
        }
        let d=eye-aim
        let pitch=atan2(d.y,sqrt(d.x*d.x+d.z*d.z))
        let q=base.yaw * simd_quatf(angle:pitch,axis:XYZ(1,0,0)) * simd_quatf(angle:-atan2(d.x,d.z),axis:up)
        room.orientation=q
        room.position=base.foot+up*base.eyeHeight-q.act(eye)
    }
}
#endif
