import Foundation
enum NavigationMode:String,CaseIterable,Identifiable {
    case orbit="天弧",paddock="维修间",garden="大水法",explore="随机探索"
    var id:String {rawValue}
    func choose(after last:PortOfCall?)->PortOfCall {
        switch self {
        case .orbit: return .orbit
        case .paddock: return .paddock
        case .garden: return .garden
        case .explore:
            let candidates=PortOfCall.allCases.filter{ $0 != last }
            return candidates.randomElement() ?? .paddock
        }
    }
}
