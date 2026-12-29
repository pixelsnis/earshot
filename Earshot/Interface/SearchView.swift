import SwiftUI

struct SearchView: View {
    @ObservedObject var tuner: Tuner
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(quiet)
                TextField("Search headphones", text: $tuner.query).textFieldStyle(.plain).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .focused($focused).autocorrectionDisabled()
                IconButton(symbol: "xmark", label: "Cancel") { tuner.cancel() }.padding(.trailing, -6)
            }
            .frame(height: 28).inset()
            VStack(spacing: 2) {
                ForEach(Array(tuner.results.enumerated()), id: \.element.id) { i, h in
                    Button { tuner.choose(h) } label: {
                        HStack(spacing: 12) {
                            Text(h.name).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            Text(h.byEar ? "By ear" : h.source).font(.system(size: 12)).foregroundStyle(quiet).lineLimit(1).fixedSize()
                        }
                        .inset().frame(height: 38)
                        .background(Color(white: i == tuner.choice ? 0.17 : 0), in: Shape.rect(Shape.box)).contentShape(Rectangle())
                    }
                    .buttonStyle(Press()).onHover { if $0 { tuner.choice = i } }
                    .accessibilityLabel(h.byEar ? "\(h.name), by ear" : "\(h.name), measured by \(h.source)")
                }
            }
            .padding(.top, 10)
            if tuner.results.isEmpty {
                Text(tuner.query.isEmpty ? "\(tuner.library.headphones.count.formatted()) headphones and earphones" : "Not in the library")
                    .font(.system(size: 13)).foregroundStyle(quiet).inset()
            }
            Spacer(minLength: 0)
            BoxButton(title: "Mine isn’t listed", color: .white, filled: false) { tuner.chooseUnlisted() }
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
