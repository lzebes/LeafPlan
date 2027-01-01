import AppKit
import SwiftUI

/// A round color button that opens LeafPlan's own color wheel.
struct ColorButton: View {
    var label: String
    @Binding var hex: String
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Circle().fill(Color(hex: hex)).frame(width: 22, height: 22).padding(3).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .popover(isPresented: $open, arrowEdge: .leading) { ColorWheel(hex: $hex) }
    }
}

/// Hue runs around the wheel and strength outward from its middle; the bar sets brightness.
struct ColorWheel: View {
    @Binding var hex: String
    @State private var hue: Double
    @State private var saturation: Double
    @State private var brightness: Double
    @State private var typed: String
    @FocusState private var typing: Bool

    static let swatches = ["3F8F57", "2F9C95", "3C7FB8", "9A62B5", "C9504A", "D9822B", "C7A12C", "7A8577"]
    private let size: CGFloat = 176

    init(hex: Binding<String>) {
        _hex = hex
        let (h, s, b) = Self.parts(hex.wrappedValue)
        _hue = State(initialValue: h)
        _saturation = State(initialValue: s)
        _brightness = State(initialValue: b)
        _typed = State(initialValue: hex.wrappedValue)
    }

    private static func parts(_ hex: String) -> (Double, Double, Double) {
        let c = NSColor(rgb: UInt32(hex, radix: 16) ?? 0x3F8F57)
        return (c.hueComponent, c.saturationComponent, c.brightnessComponent)
    }

    private func color(_ h: Double, _ s: Double, _ b: Double) -> Color {
        Color(nsColor: NSColor(colorSpace: .sRGB, hue: h, saturation: s, brightness: b, alpha: 1))
    }

    private func picked() {
        typing = false
        hex = color(hue, saturation, brightness).hex
        typed = hex
    }

    private func use(_ new: String) {
        (hue, saturation, brightness) = Self.parts(new)
        hex = new
        typed = new
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                wheel
                VStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { row in
                        HStack(spacing: 8) { swatch(Self.swatches[row]); swatch(Self.swatches[row + 4]) }
                    }
                }
            }
            HStack(spacing: 16) {
                bar
                HStack(spacing: 2) {
                    Text("#").foregroundStyle(Theme.muted)
                    TextField("", text: $typed)
                        .textFieldStyle(.plain)
                        .focused($typing)
                        .accessibilityLabel("Color code")
                        .onChange(of: typed) { new in
                            let clean = String(new.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(6))
                            if clean != new { typed = clean }
                            if clean.count == 6, clean != color(hue, saturation, brightness).hex { use(clean) }
                        }
                        .onChange(of: typing) { if !$0 { typed = hex } }
                }
                .font(.callout.monospaced())
                .padding(.horizontal, 8)
                .frame(width: 80, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
            }
        }
        .padding(18)
        .frame(width: 290)
        .background(Theme.page.padding(-20))
        .foregroundStyle(Theme.ink)
        .tint(Theme.leaf)
    }

    private func knob(_ fill: Color) -> some View {
        Circle().fill(fill)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .frame(width: 20, height: 20)
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }

    private var wheel: some View {
        let angle = hue * 2 * .pi, reach = saturation * size / 2
        return ZStack {
            Circle().fill(AngularGradient(colors: (0...12).map { color(Double($0) / 12, 1, brightness) }, center: .center))
            Circle().fill(RadialGradient(colors: [color(0, 0, brightness), color(0, 0, brightness).opacity(0)],
                                         center: .center, startRadius: 0, endRadius: size / 2))
            knob(color(hue, saturation, brightness)).offset(x: cos(angle) * reach, y: sin(angle) * reach)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let x = v.location.x - size / 2, y = v.location.y - size / 2
            let turn = atan2(y, x) / (2 * .pi)
            hue = turn < 0 ? turn + 1 : turn
            saturation = min(hypot(x, y) / (size / 2), 1)
            picked()
        })
        .accessibilityElement()
        .accessibilityLabel("Hue")
        .accessibilityValue("\(Int(hue * 360)) degrees")
        .accessibilityAdjustableAction {
            hue = (hue + ($0 == .increment ? 1 : -1) / 36.0 + 1).truncatingRemainder(dividingBy: 1)
            picked()
        }
    }

    /// Brightness stops short of black, which would make a task unreadable.
    private var bar: some View {
        GeometryReader { geo in
            let travel = geo.size.width - 20
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [color(hue, saturation, 0.3), color(hue, saturation, 1)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 12)
                knob(color(hue, saturation, brightness)).offset(x: max(0, (brightness - 0.3) / 0.7) * travel)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                brightness = 0.3 + 0.7 * min(max((v.location.x - 10) / travel, 0), 1)
                picked()
            })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("Brightness")
        .accessibilityValue("\(Int(brightness * 100)) percent")
        .accessibilityAdjustableAction {
            brightness = min(max(brightness + ($0 == .increment ? 0.05 : -0.05), 0.3), 1)
            picked()
        }
    }

    private func swatch(_ value: String) -> some View {
        Button { use(value) } label: {
            Circle().fill(Color(hex: value))
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(Theme.ink.opacity(hex == value ? 1 : 0), lineWidth: 2).padding(-3))
                .padding(3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Color \(value)")
    }
}
