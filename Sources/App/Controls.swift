import SwiftUI

struct GlassSelector<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String, String?)]
    var compact = false
    var segmentWidth: CGFloat = 36
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title, symbol in
                let selected = value == selection
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { selection = value }
                } label: {
                    Label {
                        Text(title)
                    } icon: {
                        if let symbol { Image(systemName: symbol) }
                    }
                    .labelStyle(.titleAndIcon)
                    .font((compact || options.count > 3 ? Font.caption : .callout).weight(.semibold))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(width: compact ? segmentWidth : nil)
                    .frame(maxWidth: compact ? nil : .infinity)
                    .padding(.vertical, compact ? 4 : 7)
                    .contentShape(.capsule)
                    .background {
                        if selected {
                            Capsule()
                                .fill(.clear)
                                .glassEffect(.regular.tint(.accentColor.opacity(0.28)).interactive(), in: .capsule)
                                .matchedGeometryEffect(id: "thumb", in: ns)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3).background(.black.opacity(0.22), in: .capsule)
    }
}
extension View {
    func module() -> some View {
        self.padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

struct ModelPicker: View {
    @Binding var detailed: Bool
    var body: some View {
        Picker("3D model", selection: $detailed) {
            Text("Abstract").tag(false)
            Text("Logitech Detailed").tag(true)
        }.labelsHidden().fixedSize().help("Detailed models require a separate download with ./fetch-models.sh")
    }
}
