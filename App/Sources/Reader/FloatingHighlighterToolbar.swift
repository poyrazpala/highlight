import HighlightCore
import SwiftUI

/// Edge-docked, vertically draggable, collapsible floating highlighter toolbar
/// designed for one-handed reading and painting on iPhone and iPad.
struct FloatingHighlighterToolbar: View {
    @Binding var activeColor: HighlightColor
    @Binding var isPaintingEnabled: Bool
    let vocabularyCount: Int
    let currentPage: Int
    let pageCount: Int
    var onToggleVocabulary: () -> Void
    var onCloseOverlay: (() -> Void)? = nil

    @State private var isCollapsed = false
    @State private var dockedTrailing = true
    @State private var verticalOffset: CGFloat = 0
    @GestureState private var dragTranslation: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let maxOffset = max((proxy.size.height - 280) / 2, 40)
            let clampedY = min(
                max(verticalOffset + dragTranslation.height, -maxOffset),
                maxOffset
            )

            HStack(spacing: 0) {
                if dockedTrailing {
                    Spacer(minLength: 0)
                }

                Group {
                    if isCollapsed {
                        collapsedTab
                    } else {
                        expandedRail
                    }
                }
                .offset(y: clampedY)
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .updating($dragTranslation) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            verticalOffset = min(
                                max(verticalOffset + value.translation.height, -maxOffset),
                                maxOffset
                            )
                            if abs(value.translation.width) > 90 {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    dockedTrailing = value.translation.width > 0
                                }
                            }
                        }
                )

                if !dockedTrailing {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, isCollapsed ? 0 : 10)
        }
        .allowsHitTesting(true)
    }

    // MARK: - Collapsed Edge Tab

    private var collapsedTab: some View {
        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                isCollapsed = false
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: isPaintingEnabled ? "highlighter" : "hand.point.up.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isPaintingEnabled ? .black : .primary)

                Circle()
                    .fill(activeColor.displayColor)
                    .frame(width: 10, height: 10)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 9)
            .background(
                isPaintingEnabled
                    ? AnyShapeStyle(activeColor.displayColor.opacity(0.92))
                    : AnyShapeStyle(.regularMaterial)
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: dockedTrailing ? 14 : 0,
                    bottomLeadingRadius: dockedTrailing ? 14 : 0,
                    bottomTrailingRadius: dockedTrailing ? 0 : 14,
                    topTrailingRadius: dockedTrailing ? 0 : 14,
                    style: .continuous
                )
            )
            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Highlight Araç Çubuğunu Aç")
    }

    // MARK: - Expanded Vertical Floating Toolbar

    private var expandedRail: some View {
        VStack(spacing: 10) {
            if let onCloseOverlay {
                Button(action: onCloseOverlay) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(.quaternary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Katmanı Kapat")
            }

            // Paint / Scroll mode button
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    isPaintingEnabled.toggle()
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: isPaintingEnabled ? "highlighter" : "hand.draw")
                        .font(.system(size: 17, weight: .semibold))
                    Text(isPaintingEnabled ? "Boya" : "Gezin")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(isPaintingEnabled ? Color.black.opacity(0.85) : Color.primary)
                .frame(width: 42, height: 42)
                .background(
                    isPaintingEnabled
                        ? AnyShapeStyle(activeColor.displayColor)
                        : AnyShapeStyle(.quaternary),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPaintingEnabled ? "Boyama Modu Açık" : "Gezinme Modu")

            Divider()
                .frame(width: 26)

            // Color dots
            VStack(spacing: 8) {
                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Button {
                        activeColor = color
                        if !isPaintingEnabled {
                            isPaintingEnabled = true
                        }
                    } label: {
                        Circle()
                            .fill(color.displayColor)
                            .frame(width: 24, height: 24)
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        Color.primary,
                                        lineWidth: activeColor == color ? 2.2 : 0
                                    )
                            }
                            .scaleEffect(activeColor == color ? 1.08 : 0.94)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.localizedLabel)
                }
            }

            Divider()
                .frame(width: 26)

            // Vocabulary drawer button with badge
            Button(action: onToggleVocabulary) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 36, height: 36)
                        .background(.quaternary, in: Circle())

                    if vocabularyCount > 0 {
                        Text("\(min(vocabularyCount, 99))")
                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color.accentColor, in: Capsule())
                            .offset(x: 4, y: -3)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kelime Defteri (\(vocabularyCount))")

            if pageCount > 0 {
                Text("\(currentPage + 1)/\(pageCount)")
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            // Collapse to edge tab
            Button {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    isCollapsed = true
                }
            } label: {
                Image(systemName: dockedTrailing ? "chevron.compact.right" : "chevron.compact.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Araç Çubuğunu Kenara Gizle")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 7)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}
