import SwiftUI
import LifeBoardTokens

/// Horizontal paging only. A preview never resolves a task or writes to the repository.
struct FolioDeck<Content:View>: View {
    let now: HomeNow
    let pager: HomeStackPager?
    @ViewBuilder let content:()->Content
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    private var reduce:Bool { MotionOverride.resolve(systemMotion) }
    @State private var captured:HomeNow?
    @State private var direction = 0
    @GestureState private var dx:CGFloat = 0
    @State private var width:CGFloat = 340
    private var neighbor:HomeNowID? {
        guard let start = captured, start.pageID == now.pageID, start.pages == now.pages,
              let index = start.pages.firstIndex(of:start.pageID), direction != 0 else { return nil }
        let id = start.pages[(index + direction + start.pages.count) % start.pages.count]
        return now.neighbors[id] == nil ? nil : id
    }
    var body:some View {
        let progress = min(abs(dx)/max(1,width),0.74)
        content()
            .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { width = $0 }
            .offset(x:neighbor == nil || reduce ? 0 : -CGFloat(direction)*progress*width)
            .background {
                if let neighbor, let title = now.neighbors[neighbor] {
                    VStack(alignment:.leading,spacing:5) {
                        Text(direction > 0 ? "Next" : "Previous").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text(title).font(.system(.headline,design:.serif)).lineLimit(2)
                    }.padding(.horizontal,14)
                    .frame(width:max(74,progress*width),alignment:.leading)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:direction > 0 ? .trailing:.leading)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:22))
                    .opacity(reduce ? 0:min(progress*6,1))
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius:22))
            .simultaneousGesture(pull,isEnabled:pager != nil && now.pages.count > 1)
            .onChange(of:dx) { _,value in if value == 0 { release() } }
            .onDisappear { release() }
    }
    private var pull:some Gesture {
        DragGesture(minimumDistance:14)
            .updating($dx) { value, offset, _ in offset = value.translation.width }
            .onChanged { value in
                if captured == nil {
                    guard abs(value.translation.width) > abs(value.translation.height)*1.5,
                          pager?.stacks.isPaging == false else { return }
                    captured = now
                    pager?.stacks.isPaging = true
                }
                direction = value.translation.width < 0 ? 1 : -1
            }
            .onEnded { value in
                defer { release() }
                guard neighbor != nil, abs(value.translation.width) > max(48,width*0.24),
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                pager?.turn(direction)
            }
    }
    private func release() {
        if captured != nil { pager?.stacks.isPaging = false }
        captured = nil; direction = 0
    }
}
