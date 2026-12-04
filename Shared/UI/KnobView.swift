import SwiftUI

public struct KnobView: View {
    public let label: String
    public let value: Float
    public let minVal: Float
    public let maxVal: Float
    public var size: CGFloat = 40
    public var accentColor: Color = DSTheme.impactOrange
    public var isPLocked: Bool = false
    public var isFocused: Bool = false
    public var isDimmed: Bool = false
    public var valueFormatter: ((Float) -> String)? = nil
    public let onChange: (Float) -> Void
    public let onDoubleTap: () -> Void
    public var onEditingChanged: ((Bool) -> Void)? = nil
    public var accessibilityName: String? = nil

    @ObservedObject private var l10n = LocalizationManager.shared
    @GestureState private var gestureActive = false

    @State private var dragStartValue: Float? = nil
    @State private var isDragging: Bool = false
    @State private var isHovered: Bool = false

    private var normalized: Double {
        let span = max(0.0001, maxVal - minVal)
        return Double(max(0, min(1, (value - minVal) / span)))
    }

    private var formattedValue: String {
        if let f = valueFormatter { return f(value) }
        return "\(Int(round(normalized * 100)))%"
    }

    private var activeTint: Color {
        isPLocked ? DSTheme.ledCyanPLock : accentColor
    }

    public var body: some View {
        let totalSize = size + 10
        VStack(spacing: 2) {
            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                let radius = size * 0.5
                let startDeg = 135.0
                let sweepDeg = 270.0
                let activeDeg = startDeg + sweepDeg * normalized

                // 1. Keyboard Focus Ring
                if isFocused {
                    let focusRect = CGRect(x: center.x - radius - 4, y: center.y - radius - 4,
                                           width: (radius + 4) * 2, height: (radius + 4) * 2)
                    ctx.stroke(Path(ellipseIn: focusRect), with: .color(DSTheme.focusGold), lineWidth: 1.8)
                }

                // 2. 11 Radial Hardware Tick Marks (fast GPU line drawing)
                for i in 0...10 {
                    let frac = Double(i) / 10.0
                    let deg = startDeg + sweepDeg * frac
                    let rad = deg * .pi / 180.0
                    let rIn = radius + 0.8
                    let rOut = radius + ((i == 0 || i == 5 || i == 10) ? 4.2 : 2.8)
                    var tickPath = Path()
                    tickPath.move(to: CGPoint(x: center.x + cos(rad) * rIn, y: center.y + sin(rad) * rIn))
                    tickPath.addLine(to: CGPoint(x: center.x + cos(rad) * rOut, y: center.y + sin(rad) * rOut))
                    let lit = frac <= normalized + 0.015
                    ctx.stroke(tickPath,
                               with: .color(lit ? activeTint : Color.white.opacity(i % 5 == 0 ? 0.28 : 0.13)),
                               lineWidth: (i % 5 == 0) ? 1.5 : 1.0)
                }

                // 3. Recessed Background Groove Arc
                var trackArc = Path()
                trackArc.addArc(center: center, radius: radius - 1.5,
                                startAngle: .degrees(startDeg),
                                endAngle: .degrees(startDeg + sweepDeg),
                                clockwise: false)
                ctx.stroke(trackArc, with: .color(Color.black.opacity(0.75)),
                           style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

                // 4. Active Glowing Value Arc
                if normalized > 0.005 {
                    var valArc = Path()
                    valArc.addArc(center: center, radius: radius - 1.5,
                                  startAngle: .degrees(startDeg),
                                  endAngle: .degrees(activeDeg),
                                  clockwise: false)
                    ctx.stroke(valArc, with: .color(activeTint),
                               style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
                }

                // 5. Machined Metallic Encoder Cap
                let capR = radius - 4.8
                let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
                ctx.fill(
                    Path(ellipseIn: capRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: isHovered || isDragging ? 0.30 : 0.25), Color(white: 0.11)]),
                        startPoint: CGPoint(x: center.x, y: center.y - capR),
                        endPoint: CGPoint(x: center.x, y: center.y + capR)
                    )
                )
                ctx.stroke(
                    Path(ellipseIn: capRect),
                    with: .color(isPLocked ? DSTheme.ledCyanPLock : Color.white.opacity(isHovered || isDragging ? 0.36 : 0.18)),
                    lineWidth: isPLocked ? 1.3 : 0.9
                )

                // 6. Inner Concave Dish
                let dishR = capR * 0.68
                let dishRect = CGRect(x: center.x - dishR, y: center.y - dishR, width: dishR * 2, height: dishR * 2)
                ctx.fill(Path(ellipseIn: dishRect), with: .color(Color(white: 0.13)))

                // 7. Illuminated Pointer Notch
                let pRad = activeDeg * .pi / 180.0
                var pointer = Path()
                pointer.move(to: CGPoint(x: center.x + cos(pRad) * (dishR * 0.28),
                                         y: center.y + sin(pRad) * (dishR * 0.28)))
                pointer.addLine(to: CGPoint(x: center.x + cos(pRad) * (capR - 1.4),
                                            y: center.y + sin(pRad) * (capR - 1.4)))
                ctx.stroke(pointer,
                           with: .color(isDragging ? .white : activeTint),
                           style: StrokeStyle(lineWidth: 2.3, lineCap: .round))

                // 8. P-Lock Dot Indicator
                if isPLocked {
                    let dotCenter = CGPoint(x: center.x + radius * 0.78, y: center.y - radius * 0.78)
                    let dotRect = CGRect(x: dotCenter.x - 2.6, y: dotCenter.y - 2.6, width: 5.2, height: 5.2)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(DSTheme.ledCyanPLock))
                }
            }
            .frame(width: totalSize, height: totalSize)
            .opacity(isDimmed ? 0.35 : 1.0)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .updating($gestureActive) { _, active, _ in active = true }
                    .onChanged { gesture in
                        if dragStartValue == nil {
                            dragStartValue = value
                        }
                        let start = dragStartValue ?? value
                        let sensitivity: Float = NSEvent.modifierFlags.contains(.shift) ? 420.0 : 125.0
                        let deltaNorm = Float(-gesture.translation.height) / sensitivity
                        let next = max(minVal, min(maxVal, start + deltaNorm * (maxVal - minVal)))
                        if abs(next - value) > 0.0005 {
                            if !isDragging {
                                isDragging = true
                                onEditingChanged?(true)
                            }
                            onChange(next)
                        }
                    }
                    .onEnded { _ in finishEditing() }
            )
            .onTapGesture(count: 2) {
                onDoubleTap()
            }

            Text((isDragging || isHovered) ? formattedValue : label)
                .font(.system(size: 8.5,
                              weight: (isDragging || isFocused || isPLocked) ? .bold : .medium,
                              design: (isDragging || isHovered) ? .monospaced : .default))
                .foregroundColor(
                    isPLocked ? DSTheme.ledCyanPLock :
                    (isDragging ? .white : (isFocused ? DSTheme.focusGold : DSTheme.textSecondary))
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(width: totalSize + 2)
        .onChange(of: gestureActive) { _, active in
            if !active { finishEditing() }
        }
        .onDisappear { finishEditing() }
        .focusable()
        .onKeyPress(.upArrow) {
            adjust(increasing: true)
            return .handled
        }
        .onKeyPress(.downArrow) {
            adjust(increasing: false)
            return .handled
        }
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { value }, set: onChange),
                in: minVal...maxVal,
                step: adjustmentStep
            ) {
                Text(accessibilityName ?? label)
            }
            .accessibilityValue(isPLocked ? l10n.t("a11y.lockedValue", formattedValue) : formattedValue)
            .accessibilityAction(named: Text(l10n.t(isPLocked ? "a11y.removeLock" : "a11y.resetValue"))) {
                onDoubleTap()
            }
        }
    }

    private var adjustmentStep: Float { (maxVal - minVal) / 50 }

    private func adjust(increasing: Bool) {
        let delta = increasing ? adjustmentStep : -adjustmentStep
        onChange(max(minVal, min(maxVal, value + delta)))
    }

    private func finishEditing() {
        dragStartValue = nil
        guard isDragging else { return }
        isDragging = false
        onEditingChanged?(false)
    }
}
