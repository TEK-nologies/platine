/// Anti-vidéo : un geste est tiré au sort à chaque tentative. Une vidéo préparée ne sait pas lequel
/// sera demandé, et le mauvais sens de rotation fait échouer la tentative.
/// Cela gêne une vidéo enregistrée, pas une imitation en direct : ce n'est toujours pas Face ID.
struct LivenessChallenge {
    enum Gesture: CaseIterable {
        case turnLeft, turnRight, blink
        var instruction: String {
            switch self {
            case .turnLeft: return String(localized: "Tournez la tête vers votre gauche")
            case .turnRight: return String(localized: "Tournez la tête vers votre droite")
            case .blink: return String(localized: "Clignez des yeux")
            }
        }
    }

    enum Result: Equatable { case pending, passed, failed }

    let gesture: Gesture
    private(set) var result: Result = .pending
    /// Position du nez de face : le geste ne compte que s'il part de là.
    private var baseline: Double?
    private var eyesWereOpen = false

    init(gesture: Gesture = Gesture.allCases.randomElement()!) { self.gesture = gesture }

    /// - turn: décalage du nez dans le visage, sur une image non retournée : positif quand la
    ///   personne tourne la tête vers SA gauche, négatif vers sa droite.
    /// - eyes: ouverture des yeux (hauteur / largeur).
    @discardableResult
    mutating func update(turn: Double, eyes: Double?) -> Result {
        guard result == .pending else { return result }
        if baseline == nil, abs(turn) < 0.06 { baseline = turn }
        guard let baseline else { return result }
        let moved = turn - baseline
        if abs(moved) > 0.085 {
            let seen: Gesture = moved > 0 ? .turnLeft : .turnRight
            if gesture == seen { result = .passed } else if gesture != .blink { result = .failed }
        }
        if gesture == .blink, let eyes, abs(moved) < 0.06 {
            if eyes > 0.22 { eyesWereOpen = true }
            if eyesWereOpen && eyes < 0.12 { result = .passed }
        }
        return result
    }
}
