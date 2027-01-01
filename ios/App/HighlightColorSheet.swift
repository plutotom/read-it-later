import ReadingCore
import SwiftUI
import UIKit

extension HighlightColor {
    var pattern: (name: String, style: NSUnderlineStyle) {
        switch self {
        case .yellow: ("solid", .single)
        case .green: ("double solid", .double)
        case .blue: ("dotted", [.single, .patternDot])
        case .pink: ("dashed", [.single, .patternDash])
        case .purple: ("double dotted", [.double, .patternDot])
        case .orange: ("double dashed", [.double, .patternDash])
        case .red: ("dot-dash", [.single, .patternDashDot])
        case .gray: ("double dot-dash", [.double, .patternDashDot])
        }
    }
}

struct HighlightColorSheet: View {
    let color: HighlightColor
    @Binding var defaultColor: HighlightColor
    @Binding var patterns: Bool
    let select: (HighlightColor) -> Void
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric private var swatchWidth = 68.0
    @ScaledMetric private var swatchHeight = 36.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Toggle("Underline patterns", isOn: $patterns)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: swatchWidth))], spacing: 14) {
                        ForEach(HighlightColor.allCases, id: \.self) { option in
                            Button {
                                if option != color { select(option) }
                            } label: {
                                VStack {
                                    PatternSample(color: option, patterns: patterns)
                                        .frame(height: swatchHeight)
                                        .frame(maxWidth: .infinity)
                                        .background(Color(uiColor: option.uiColor).opacity(0.3), in: Capsule())
                                        .overlay {
                                            if option == color { Capsule().strokeBorder(.primary, lineWidth: 2) }
                                        }
                                    Text(option.rawValue.capitalized).font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(patterns
                                ? "\(option.rawValue.capitalized), \(option.pattern.name) underline"
                                : option.rawValue.capitalized)
                            .accessibilityIdentifier("highlightColor-\(option.rawValue)")
                            .accessibilityAddTraits(option == color ? .isSelected : [])
                        }
                    }
                    Button(defaultColor == color ? "Default color" : "Use as default") { defaultColor = color }
                        .buttonStyle(.bordered)
                        .disabled(defaultColor == color)
                }
                .padding()
            }
            .navigationTitle("Highlight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct PatternSample: UIViewRepresentable {
    let color: HighlightColor
    let patterns: Bool

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.textAlignment = .center
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.attributedText = NSAttributedString(string: "Aa", attributes: [
            .foregroundColor: UIColor.label, .font: UIFont.preferredFont(forTextStyle: .body),
            .underlineStyle: patterns ? color.pattern.style.rawValue : 0
        ])
    }
}
