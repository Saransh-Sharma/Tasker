import Foundation
import Observation
import SwiftUI

/// The task being dragged towards the canvas. A drop session keeps its payload
/// hidden until the drop, so the ghost reads the task's length from here.
@MainActor
@Observable
final class PlanCanvasDrag {
    struct Carried: Equatable {
        let taskID: UUID
        let title: String
        let duration: TimeInterval
    }

    private(set) var carried: Carried?

    /// Call from `.onDrag`, which runs when the drag starts. A drag that ends
    /// off the canvas is replaced by the next one's.
    func begin(_ task: PlanningTaskSummary) {
        carried = Carried(taskID: task.id, title: task.title, duration: Self.duration(of: task))
    }

    func end() { carried = nil }

    /// What a drop reads back: the task's id, as text.
    static func provider(for task: PlanningTaskSummary, in drag: PlanCanvasDrag?) -> NSItemProvider {
        drag?.begin(task)
        return NSItemProvider(object: task.id.uuidString as NSString)
    }

    /// A drag that did not name its task, and a task without an estimate.
    nonisolated static let unknownDuration: TimeInterval = 30 * 60

    /// The estimate, or half an hour without one; never under the shortest
    /// block the store saves.
    nonisolated static func duration(of task: PlanningTaskSummary) -> TimeInterval {
        max(15 * 60, task.estimatedDuration ?? unknownDuration)
    }
}

/// The block a drop would make, at its real length, gliding between quarter
/// hours so the landing is seen rather than guessed.
struct PlanCanvasDropGhost: View {
    let title: String?
    let start: Date
    let duration: TimeInterval
    let size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text((start..<start.addingTimeInterval(duration)).formatted(date: .omitted, time: .shortened))
                .lifeboardFont(.caption1)
                .fontWeight(.semibold)
                .monospacedDigit()
            if let title {
                Text(title).lifeboardFont(.caption2)
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(SemanticColorTokens.foundationApricotAccent).opacity(0.2), in: shape)
        .background(Color(SemanticColorTokens.foundationSurfaceRecessed), in: shape)
        .clipShape(shape)
        .overlay {
            shape.stroke(
                Color(SemanticColorTokens.foundationApricotInk),
                style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.field, style: .continuous) }
}
