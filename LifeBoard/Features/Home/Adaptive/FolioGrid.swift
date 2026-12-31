import SwiftUI
import LifeBoardDomain
import LifeBoardTokens

struct FolioGrid: View {
    @ObservedObject var pins: FolioPins
    let context: String
    @Binding var editing: Bool
    @Binding var scope: String
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.dynamicTypeSize) private var dynamic
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    private var still: Bool { MotionOverride.resolve(systemMotion) }
    @Binding var gallery:Bool
    @Binding var layouts:Bool
    let open: (FolioTile) -> Void
    @State private var picked: FolioTile?
    @State private var dragged: String?
    @State private var hover: String?
    @GestureState private var translation = CGSize.zero
    @State private var draft: FolioTile?
    @State private var wiggle = false
    @State private var width: CGFloat = 360
    @Namespace private var grid
    private let gap: CGFloat = 12
    private var row: CGFloat { dynamic.isAccessibilitySize ? 205 : 120 }
    private var columns: Int {
        if voiceOver || dynamic > .large { return 1 }
        return width >= 690 ? 4 : width >= 490 ? 3 : 2
    }
    private var cell: CGFloat { max(1,(width + gap) / CGFloat(columns) - gap) }
    private var target: String { editing ? scope : context }
    private var animation: Animation? { still ? nil : .snappy(duration: 0.26) }
    private var tiles: [FolioTile] { pins.visible(target) }
    private var placements: [FolioPlacement] {
        FolioPlacement.pack(tiles.map { item in
            if let draft, draft.id == item.id { return draft }
            return item
        }, columns: columns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if editing {
                    Menu {
                        Button("Shared Home") { scope = FolioPins.base }
                        ForEach(FolioCatalog.contexts.keys.sorted(), id: \.self) { key in
                            Button(FolioCatalog.contexts[key] ?? key) { scope = key }
                        }
                    } label: {
                        Label(FolioCatalog.contexts[scope] ?? "Shared Home", systemImage: "chevron.down")
                    }
                    Spacer()
                    Button { gallery = true } label: { Image(systemName: "plus").frame(width: 40,height: 40) }
                        .accessibilityLabel("Add widget")
                    Button("Done") { endEditing() }.fontWeight(.semibold)
                } else {
                    Text("Signals").padding(.horizontal, 11).padding(.vertical, 7).background(.regularMaterial, in: Capsule()).font(.system(.title3, design: .serif, weight: .semibold))
                    Spacer()
                    Button { scope = FolioPins.base; gallery = true } label: {
                        Label("Widgets",systemImage:"square.grid.2x2").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 13).frame(minHeight: 40)
                            .background(.regularMaterial, in: Capsule())
                    }.accessibilityIdentifier("folio.gallery")
                    Button { edit() } label: { Image(systemName:"slider.horizontal.3").frame(width: 44,height: 44) }
                        .background(.regularMaterial, in: Circle())
                        .accessibilityLabel("Edit widgets")
                }
            }.buttonStyle(.plain)
            .padding(.horizontal, editing ? 14 : 0)
            .padding(.vertical, editing ? 5 : 0)
            .background { if editing { RoundedRectangle(cornerRadius: 20).fill(.regularMaterial) } }
            if editing {
                HStack {
                    if target == "H06" {
                        Text("Focus stays first")
                    } else {
                        Button(pins.stackFirst(target) ? "Move above stack" : "Move below stack") { pins.toggleStack(target) }
                    }
                    Spacer()
                    Button("Reset") { pins.reset(target,geometryOnly:target == FolioPins.base) }
                }.font(.subheadline).buttonStyle(.bordered)
                .padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
            if let receipt = pins.receipt {
                HStack {
                    Text(receipt).font(.subheadline)
                    Spacer()
                    Button("Undo") { pins.restore() }
                    Button { pins.dismiss() } label: { Image(systemName:"xmark").frame(width:44,height:44).contentShape(Rectangle()) }
                        .hoverEffect(.highlight)
                        .help("Dismiss")
                        .accessibilityLabel("Dismiss")
                }.padding(.horizontal,12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
            }
            if !tiles.isEmpty {
                let seats = placements
                ZStack(alignment: .topLeading) {
                    ForEach(seats,id: \.tile.id) { place in
                        widget(place, seats: seats)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment:.topLeading)
                .frame(height: CGFloat(seats.map { $0.y + $0.h }.max() ?? 1) * (row + gap) - gap, alignment:.topLeading)
                .coordinateSpace(name:grid)
                .animation(animation,value:seats)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
        }
        .padding(.bottom, 18)
        .sheet(isPresented:$gallery) { FolioGallery(pins:pins,context:context,scope:$scope,section:layouts ? 1 : 0) }
        .onChange(of:gallery) { _,visible in if !visible { layouts = false } }
        .sheet(item:$picked) { tile in FolioTileEditor(pins:pins,scope:target,tile:tile) }
        .onChange(of: editing,initial:true) { _,on in
            if on && !still { withAnimation(.easeInOut(duration:0.14).repeatForever(autoreverses:true)) { wiggle = true } }
            else { wiggle = false }
        }
        .onChange(of: translation) { _,offset in
            if offset == .zero { dragged = nil; hover = nil; draft = nil }
        }
    }

    private func edit() { scope = FolioPins.base; editing = true }
    private func endEditing() {
        editing = false; dragged = nil; draft = nil; hover = nil
    }

    private func seat(at point: CGPoint, seats:[FolioPlacement]) -> String? {
        let x = Int(floor(point.x / (cell + gap))), y = Int(floor(point.y / (row + gap)))
        return seats.first { ($0.x..<($0.x+$0.w)).contains(x) && ($0.y..<($0.y+$0.h)).contains(y) }?.tile.id
    }
    private func moveGesture(_ item:FolioTile, _ seats:[FolioPlacement]) -> some Gesture {
        DragGesture(minimumDistance:8,coordinateSpace:.named(grid))
            .updating($translation) { value, offset, _ in offset = value.translation }
            .onChanged { value in
                dragged = item.id
                hover = seat(at:value.location,seats:seats)
            }
            .onEnded { value in
                if let dest = seat(at:value.location,seats:seats), let index = tiles.firstIndex(where: { $0.id == dest }) {
                    pins.move(item.id,to:index,in:target)
                }
                dragged = nil; hover = nil
            }
    }
    private func tug(_ item:FolioTile, horizontal:Bool, vertical:Bool) -> some Gesture {
        DragGesture(minimumDistance:4,coordinateSpace:.named(grid))
            .updating($translation) { value, offset,_ in offset = value.translation }
            .onChanged { value in
                guard var live = tiles.first(where: { $0.id == item.id }) else { return }
                let dx = horizontal ? value.translation.width : 0
                let dy = vertical ? value.translation.height : 0
                let wide = abs(dx) > min(48,cell*0.32) ? dx > 0 : ["large","wide"].contains(live.size)
                let tall = abs(dy) > 37 ? dy > 0 : ["large","tile"].contains(live.size)
                live.size = wide ? (tall ? "large":"wide") : (tall ? "tile":"small")
                draft = live
            }
            .onEnded { _ in
                if let draft { pins.resize(item.id, to:draft.size, in:target) }
                draft = nil
            }
    }

    @ViewBuilder private func widget(_ p:FolioPlacement, seats:[FolioPlacement]) -> some View {
        let item = p.tile
        let moving = dragged == item.id
        let index = tiles.firstIndex(where: { $0.id == item.id }) ?? 0
        let angle = editing && !still && !moving && draft == nil ? (wiggle == index.isMultiple(of:2) ? 0.7 : -0.7) : 0
        controls(item,p:p,seats:seats)
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if editing { picked = item } else { open(item) } }
        .accessibilityActions {
            if editing {
                Button("Change size or chart") { picked = item }
                if index > 0 { Button("Move earlier") { pins.move(item.id, to:index-1, in:target) } }
                if index + 1 < tiles.count { Button("Move later") { pins.move(item.id, to:index+1, in:target) } }
                Button("Remove widget") { pins.remove(item.id, in:target) }
            } else {
                Button("Edit widgets") { edit() }
            }
        }
        .accessibilityIdentifier("folio.tile."+item.id)
        .rotationEffect(.degrees(angle))
        .scaleEffect(moving ? 1.045:1)
        .offset(x:CGFloat(p.x)*(cell+gap)+(moving ? translation.width:0),y:CGFloat(p.y)*(row+gap)+(moving ? translation.height:0))
        .zIndex(moving ? 2:1)
    }
    private func controls(_ item:FolioTile,p:FolioPlacement,seats:[FolioPlacement]) -> some View {
        panel(item,p:p)
        .onTapGesture { if editing { picked = item } else { open(item) } }
        .onLongPressGesture(minimumDuration:0.45) { if !editing { edit() } }
        .gesture(moveGesture(item,seats),isEnabled:editing)
        .overlay(alignment:.topLeading) {
            if editing {
                Button { pins.remove(item.id,in:target) } label: {
                    Image(systemName:"minus").font(.caption.bold()).frame(width:26,height:26)
                        .background(.thickMaterial,in:Circle()).frame(width:44,height:44)
                }.buttonStyle(.plain).offset(x:-13,y:-13).accessibilityLabel("Remove \(item.label)")
            }
        }
        .overlay(alignment:.trailing) {
            if editing { Capsule().frame(width:4,height:22).frame(width:23,height:47).contentShape(Rectangle())
                .gesture(tug(item,horizontal:true,vertical:false)).accessibilityHidden(true) }
        }
        .overlay(alignment:.bottomTrailing) {
            if editing { Image(systemName:"arrow.down.right").font(.caption.bold()).frame(width:36,height:36)
                .contentShape(Rectangle()).gesture(tug(item,horizontal:true,vertical:true)).accessibilityHidden(true) }
        }
        .overlay(alignment:.bottom) {
            if editing { Capsule().frame(width:22,height:4).frame(width:47,height:23).contentShape(Rectangle())
                .gesture(tug(item,horizontal:false,vertical:true)).accessibilityHidden(true) }
        }
    }
    private func panel(_ item:FolioTile,p:FolioPlacement) -> some View {
        let moving = dragged == item.id
        let shape = RoundedRectangle(cornerRadius:25,style:.continuous)
        let tint = TrackSignalDefinition.find(item.id).tint
        let length:CGFloat = p.h > 1 ? 116 : 60
        let expression:String = context == "H06" ? "sleeping" : "idle"
        let title:String = item.form == "chat" ? FolioSidekickIdentity.current.name : (FolioCatalog.styles[item.form] ?? item.label)
        return Group {
            if item.id == "sidekick" {
                VStack(spacing:2) {
                    FolioSidekick(size:length,state:expression)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                TrackSignalContent(id:item.id,size:item.size,form:item.form,days:item.days)
            }
        }
        .padding(14)
        .frame(width: CGFloat(p.w) * (cell+gap)-gap, height:CGFloat(p.h)*(row+gap)-gap)
        .background(tint.opacity(0.065), in:shape)
        .lifeBoardWidgetGlass(cornerRadius:25,homeTile:true)
        .clipShape(shape)
        .overlay(shape.stroke(.linearGradient(colors:[.white.opacity(0.85),.white.opacity(0.1),tint.opacity(0.27)],startPoint:.topLeading,endPoint:.bottomTrailing)))
        .overlay(shape.stroke(tint,lineWidth:hover == item.id || draft?.id == item.id ? 2.5:0))
        .shadow(color:.black.opacity(moving ? 0.20:0.055),radius:moving ? 18:7,y:5)
        .contentShape(shape)
    }
}
