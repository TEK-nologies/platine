import XCTest
@testable import Platine

/// Mise en place des mots en constellations : pas de recouvrement, tout dans la zone, toujours pareil.
final class ConstellationLayoutTests: XCTestCase {
    private let verses = [
        "Oh", "Adieu", "Sous la lune", "Reviens-moi", "La mer efface nos pas",
        "Je marche seul dans la nuit claire", "Il reste un peu de feu sous la cendre froide",
        "a a a a a a a a a a a a", "Anticonstitutionnellement, extraordinairement", String(repeating: "W", count: 80),
        "On a tout donné, tout perdu, tout recommencé sans jamais se retourner vers ceux qui nous attendaient au bord du quai",
        Array(repeating: "encore", count: 60).joined(separator: " "),
        "君の名前を 星に書いた",
    ]
    /// Grand écran, petit écran, paroles du bureau, très petit cadre.
    private let screens: [(area: CGSize, font: CGFloat)] = [
        (CGSize(width: 1094, height: 414), 33), (CGSize(width: 1946, height: 662), 52),
        (CGSize(width: 730, height: 276), 22), (CGSize(width: 536, height: 80), 12.4),
        (CGSize(width: 356, height: 43), 6.6), (CGSize(width: 200, height: 300), 30),
    ]

    private func figure(_ text: String, id: Int, _ screen: (area: CGSize, font: CGFloat)) -> ConstellationFigure {
        ConstellationLayout.make(
            labels: ConstellationLayout.labelSizes(text.split(separator: " ").map(String.init), fontSize: screen.font),
            starRadius: max(2, screen.font * 0.15), area: screen.area,
            seed: ConstellationLayout.seed(id: id, text: text), line: id)
    }

    private func eachCase(_ check: (ConstellationFigure, Int, CGSize, String) -> Void) {
        for screen in screens {
            for (n, text) in verses.enumerated() {
                for id in [n, n + 7, n + 30] {
                    check(figure(text, id: id, screen), text.split(separator: " ").count, screen.area,
                          "\(screen.area) n°\(id) « \(text.prefix(30)) »")
                }
            }
        }
    }

    func testEveryWordIsPlacedInsideTheArea() {
        eachCase { f, count, area, name in
            XCTAssertEqual(f.nodes.count, count, name)
            let bounds = CGRect(origin: .zero, size: area).insetBy(dx: -0.5, dy: -0.5)
            XCTAssertTrue(bounds.contains(f.bounds), "\(name) déborde : \(f.bounds)")
        }
    }

    func testWordsNeverOverlap() {
        eachCase { f, _, _, name in
            for i in f.nodes.indices {
                for j in f.nodes.indices where j > i {
                    let a = f.nodes[i].label, b = f.nodes[j].label
                    XCTAssertFalse(a.insetBy(dx: 0.1, dy: 0.1).intersects(b), "\(name) : mots \(i) et \(j)")
                    XCTAssertFalse(a.intersects(f.starRect(j).insetBy(dx: 0.1, dy: 0.1)), "\(name) : mot \(i), étoile \(j)")
                    XCTAssertFalse(b.intersects(f.starRect(i).insetBy(dx: 0.1, dy: 0.1)), "\(name) : mot \(j), étoile \(i)")
                }
            }
            for o in f.ornaments {
                XCTAssertFalse(f.nodes.contains { $0.label.contains(o.point) }, "\(name) : étoile compagne sur un mot")
            }
        }
    }

    /// De gauche à droite dans une rangée, et la rangée suivante est en dessous.
    func testReadingOrder() {
        eachCase { f, _, _, name in
            for (a, b) in zip(f.nodes, f.nodes.dropFirst()) {
                if a.row == b.row {
                    XCTAssertGreaterThan(b.label.minX, a.label.maxX - 0.1, name)
                } else {
                    XCTAssertEqual(b.row, a.row + 1, name)
                }
            }
            for a in f.nodes {
                for b in f.nodes where b.row > a.row && b.label.minX < a.label.maxX && b.label.maxX > a.label.minX {
                    XCTAssertGreaterThanOrEqual(b.label.minY, a.label.maxY - 0.1, name)
                }
            }
        }
    }

    func testSameVerseSameFigure() {
        for screen in screens {
            for (n, text) in verses.enumerated() {
                let a = figure(text, id: n, screen), b = figure(text, id: n, screen)
                XCTAssertEqual(a.nodes.map(\.star), b.nodes.map(\.star))
                XCTAssertEqual(a.nodes.map(\.label), b.nodes.map(\.label))
                XCTAssertEqual(a.ornaments.map(\.point), b.ornaments.map(\.point))
            }
        }
    }

    /// Une figure, pas une ligne : sur grand écran les étoiles s'écartent nettement d'une droite.
    func testFiguresAreTwoDimensional() {
        let screen = screens[0]
        for id in 0..<ConstellationLayout.shapeCount {
            let f = figure("Je marche seul dans la nuit claire", id: id, screen)
            XCTAssertGreaterThan(spread(f.nodes.map(\.star)), 18, "figure \(id) trop droite")
        }
        for id in 0..<ConstellationLayout.shapeCount {
            XCTAssertGreaterThanOrEqual(figure("Oh", id: id, screen).ornaments.count, 2)
        }
    }

    /// Écart moyen à la droite la plus proche des points.
    private func spread(_ p: [CGPoint]) -> CGFloat {
        let n = CGFloat(p.count)
        let mx = p.reduce(0) { $0 + $1.x } / n, my = p.reduce(0) { $0 + $1.y } / n
        let sxx = p.reduce(0) { $0 + ($1.x - mx) * ($1.x - mx) }, sxy = p.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) }
        let slope = sxx > 0 ? sxy / sxx : 0
        return p.reduce(0) { $0 + abs($1.y - my - slope * ($1.x - mx)) } / n
    }

    func testEmptyVerse() {
        let f = ConstellationLayout.make(labels: [], starRadius: 4, area: CGSize(width: 500, height: 200), seed: 1, line: 0)
        XCTAssertTrue(f.nodes.isEmpty)
    }
}
