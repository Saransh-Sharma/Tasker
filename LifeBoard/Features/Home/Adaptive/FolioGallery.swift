import SwiftUI

struct FolioGallery: View {
    @ObservedObject var pins:FolioPins
    let context:String
    @Binding var scope:String
    @Environment(\.dismiss) private var dismiss
    @State var section = 0
    @State private var selected:FolioTile?
    @State private var layout:FolioPreset?
    @State private var query = ""
    private var current:[FolioTile] { pins.visible(scope) }
    private var recommended:[FolioPreset] {
        FolioCatalog.suggestions(context:context,pins:Set(current.map(\.id)),interests:pins.interests,
                                 unavailable:Set(TrackSignalDefinition.unlinked.map(\.id)))
    }
    private func summary(_ preset: FolioPreset) -> String {
        let existing = pins.visible(scope)
        var added = 0, moved = 0, changed = 0
        for (index, tile) in preset.tiles.enumerated() {
            if let original = existing.firstIndex(where: { $0.id == tile.id }) {
                if original != index { moved += 1 }
                if existing[original] != tile { changed += 1 }
            } else { added += 1 }
        }
        let kept = existing.count + added - preset.tiles.count
        return String(localized: "\(added) new · \(moved) moved · \(changed) updated · \(kept) kept below")
    }

    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    Picker("Editing",selection:$scope) {
                        Text("Shared Home").tag(FolioPins.base)
                        ForEach(FolioCatalog.contexts.keys.sorted(),id:\.self) { key in
                            Text(FolioCatalog.contexts[key] ?? key).tag(key)
                        }
                    }.pickerStyle(.menu).accessibilityIdentifier("folio.scope")
                    Picker("Collection",selection:$section) {
                        Text("Widgets").tag(0)
                        Text("Layouts").tag(1)
                    }.pickerStyle(.segmented)
                    if scope != FolioPins.base {
                        Text("Changes here follow Shared Home unless you override them.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if section == 0 { widgets } else { layouts }
                }.padding()
            }.navigationTitle("Home widgets")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item:$selected) { tile in FolioTileEditor(pins:pins,scope:scope,tile:tile) }
            .sheet(item:$layout) { preview in
                NavigationStack {
                    ScrollView {
                        VStack(alignment:.leading,spacing:14) {
                            Text(preview.title).font(.system(.largeTitle,design:.serif))
                            Text(scope == "H06" ? "Focus stays first" : (preview.stackFirst ? "Stack first" : "Signals first")).foregroundStyle(.secondary)
                            FolioSketch(preset:preview,unit:68)
                            ForEach(preview.tiles) { widget in
                                HStack {
                                    Text(widget.label)
                                    Spacer()
                                    Text(widget.size.capitalized).foregroundStyle(.secondary)
                                }
                            }
                            Text(summary(preview)).font(.footnote)
                            Text("Placement stays on this device.").font(.footnote).foregroundStyle(.secondary)
                            Button { pins.apply(preview,to:scope); layout = nil } label: {
                                Text("Apply to " + (FolioCatalog.contexts[scope] ?? "Shared Home")).frame(maxWidth:.infinity)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                        }.padding()
                    }.toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { layout = nil } } }
                }
            }
        }
    }
    private var galleryIDs: [String] {
        let first = ["sidekick"] + current.map(\.id).filter { $0 != "sidekick" && FolioCatalog.labels[$0] != nil }
        let rest = FolioCatalog.labels.keys.filter { !first.contains($0) }.sorted {
            (FolioCatalog.labels[$0] ?? $0) < (FolioCatalog.labels[$1] ?? $1)
        }
        return first + rest
    }

    private var widgets:some View {
        VStack(spacing:12) {
            TextField("Find a widget",text:$query).textFieldStyle(.roundedBorder)
            LazyVGrid(columns:[.init(.adaptive(minimum:144),spacing:12)],spacing:12) {
                ForEach(galleryIDs.filter { id in
                    query.isEmpty || (FolioCatalog.labels[id] ?? id).localizedCaseInsensitiveContains(query)
                },id:\.self) { id in
                    let existing = current.first { $0.id == id }
                    let tile = existing ?? FolioTile(id:id,size:TrackSignalDefinition.find(id).size,form:FolioCatalog.forms[id]?.first ?? "line")
                    Button { selected = tile } label: {
                        VStack(alignment:.leading,spacing:8) {
                            if id == "sidekick" {
                                FolioSidekick(size:74).frame(maxWidth:.infinity,minHeight:106)
                            } else {
                                TrackSignalContent(id:id,size:"tile",form:tile.form,days:tile.days).frame(height:106)
                            }
                            HStack {
                                Text(id == "sidekick" ? tile.label : FolioCatalog.styles[tile.form] ?? tile.form.capitalized).font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName:existing == nil ? "plus.circle":"pin.fill").font(.footnote)
                            }
                        }.padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:22))
                    }.buttonStyle(.plain).accessibilityIdentifier("folio.pick."+id)
                }
            }
        }
    }
    private var layouts:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("For you").font(.system(.title2,design:.serif))
            ForEach(recommended) { item in
                Button { layout = item } label: {
                    HStack {
                        Text(item.title).fontWeight(.semibold)
                        Spacer()
                        Text(FolioCatalog.contexts[item.context] ?? "").foregroundStyle(.secondary)
                        Image(systemName:"chevron.right")
                    }.padding(.vertical,10)
                }.buttonStyle(.plain)
            }
            Text("All layouts").font(.system(.title2,design:.serif))
            LazyVGrid(columns:[.init(.adaptive(minimum:145),spacing:12)],alignment:.leading,spacing:20) {
                ForEach(FolioCatalog.presets) { preset in
                    Button { layout = preset } label: {
                        VStack(alignment:.leading,spacing:10) {
                            FolioSketch(preset:preset,unit:24)
                            Text(preset.title).font(.headline)
                        }.padding(10).background(.thinMaterial,in:RoundedRectangle(cornerRadius:18))
                    }.buttonStyle(.plain).accessibilityIdentifier("folio.layout."+preset.id)
                }
            }
        }
    }
}

private struct FolioSketch:View {
    let preset:FolioPreset
    let unit:CGFloat
    private var stack:some View {
        Label("Now",systemImage:"square.stack").font(.caption.bold()).frame(maxWidth:.infinity,minHeight:unit)
            .background(Color.primary.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
    }
    var body:some View {
        let seats = FolioPlacement.pack(preset.tiles,columns:2)
        VStack(spacing:5) {
            if preset.stackFirst { stack }
            GeometryReader { frame in
                let width = (frame.size.width+5)/2
                ForEach(seats,id:\.tile.id) { p in
                    let signal = TrackSignalDefinition.find(p.tile.id)
                    Group {
                        if p.tile.id == "sidekick" && unit > 30 { FolioSidekick(size:unit-8) }
                        else { Image(systemName:p.tile.id == "sidekick" ? "face.smiling":signal.symbol).font(.footnote) }
                    }
                    .frame(width:width*CGFloat(p.w)-5,height:(unit+5)*CGFloat(p.h)-5)
                    .background(signal.tint.opacity(0.15),in:RoundedRectangle(cornerRadius:9))
                    .offset(x:width*CGFloat(p.x),y:(unit+5)*CGFloat(p.y))
                }
            }.frame(height:CGFloat(seats.map { $0.y+$0.h }.max() ?? 1)*(unit+5)-5)
            if !preset.stackFirst { stack }
        }.accessibilityHidden(true)
    }
}

struct FolioTileEditor:View {
    @ObservedObject var pins:FolioPins
    let scope:String
    @State var tile:FolioTile
    @Environment(\.dismiss) private var dismiss
    private var exists:Bool { pins.visible(scope).contains { $0.id == tile.id } }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:20) {
                    Group {
                        if tile.id == "sidekick" { FolioSidekick(size:85,state:"happy") }
                        else { TrackSignalContent(id:tile.id,size:tile.size,form:tile.form,days:tile.days) }
                    }
                    .padding(12)
                    .frame(width:["small","tile"].contains(tile.size) ? 148:nil,height:["tile","large"].contains(tile.size) ? 230:120)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:24))
                    Picker("Size",selection:$tile.size) {
                        ForEach(FolioCatalog.sizes,id:\.self) { key in Text(key.capitalized).tag(key) }
                    }.pickerStyle(.segmented)
                    ForEach(FolioCatalog.forms[tile.id] ?? TrackSignalDefinition.find(tile.id).forms,id:\.self) { form in
                        Button { tile.form = form } label: {
                            HStack {
                                Text(FolioCatalog.styles[form] ?? form.capitalized)
                                Spacer()
                                if tile.form == form { Image(systemName:"checkmark") }
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    if tile.form == "calendar" {
                        Text("28 days").foregroundStyle(.secondary)
                    } else if tile.id != "sidekick" {
                        Picker("History",selection:$tile.days) {
                            ForEach([7,14,28],id:\.self) { days in Text("\(days) days").tag(days) }
                        }.pickerStyle(.segmented)
                        TrackSignalLinkPicker(id: tile.id)
                    }
                    if exists { Button("Remove widget",role:.destructive) { pins.remove(tile.id,in:scope);dismiss() } }
                }.padding()
            }.navigationTitle(tile.label)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(exists ? "Save":"Pin") { pins.update(tile,in:scope);dismiss() }
                }
            }
        }
    }
}
