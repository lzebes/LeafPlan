import AppKit
import SwiftUI

extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(rgb: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }

    init(hex: String) {
        self.init(nsColor: NSColor(rgb: UInt32(hex, radix: 16) ?? 0x3F8F57))
    }

    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "3F8F57" }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

enum Theme {
    static let page = Color(light: 0xF8FAF5, dark: 0x131A15)
    static let raised = Color(light: 0xFFFFFF, dark: 0x1C261F)
    static let line = Color(light: 0xDFE7DA, dark: 0x2A372D)
    static let ink = Color(light: 0x1A2B1F, dark: 0xE5EEE3)
    static let muted = Color(light: 0x62745F, dark: 0x93A692)
    /// Main green for text, icons and filled buttons.
    static let leaf = Color(light: 0x2F7A48, dark: 0x7CC488)
    static let onLeaf = Color(light: 0xFFFFFF, dark: 0x10200F)
    /// Lighter green for the filled part of a timer leaf.
    static let sprout = Color(light: 0x74B96B, dark: 0x4E9A5B)
    /// Leaf veins, over the filled and the empty part of a timer leaf.
    static let vein = Color(light: 0xE2F3D9, dark: 0xA6D9A8)
    static let faintVein = Color(light: 0xC9DEC1, dark: 0x3B5342)
    /// Halfway between the stem and a vein, kept fresh: a plain mix of the two turns gray.
    static let youngStem = Color(light: 0x8FD07F, dark: 0x91CF95)
    static let faintStem = Color(light: 0x86BF86, dark: 0x58895F)
    static let soft = Color(light: 0xE4F0DF, dark: 0x25352A)
    static let alert = Color(light: 0xB4472E, dark: 0xE58A70)
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .foregroundStyle(Theme.onLeaf)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.leaf))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
    }
}

struct SoftButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(Theme.ink)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.soft))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

/// Small borderless icon button with a comfortable hit area.
struct IconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// − value + control for a length of time. Steps grow with the value, so long lengths stay quick to reach.
/// Clicking the value lets you type any number of minutes.
struct LengthControl: View {
    var label: String
    @Binding var minutes: Int
    var range: ClosedRange<Int>
    @State private var text = ""
    @FocusState private var editing: Bool

    private func step(at m: Int) -> Int {
        m < 5 ? 1 : m < 60 ? 5 : m < 240 ? 15 : m < 1440 ? 60 : 1440
    }

    private func change(up: Bool) {
        editing = false
        let size = step(at: up ? minutes : minutes - 1)
        let next = up ? (minutes / size + 1) * size : (minutes - 1) / size * size
        minutes = min(max(next, range.lowerBound), range.upperBound)
    }

    private func button(_ symbol: String, up: Bool) -> some View {
        Button { change(up: up) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Theme.soft))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.leaf)
        .disabled(up ? minutes >= range.upperBound : minutes <= range.lowerBound)
        .accessibilityLabel(label + (up ? ", longer" : ", shorter"))
    }

    private var span: String { Fmt.span(Double(minutes * 60)) }

    private var field: some View {
        // The field itself must not change when editing begins, or it loses focus.
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .focused($editing)
            .onSubmit { editing = false }
            .onExitCommand { editing = false }
            .accessibilityLabel(label + " in minutes")
            .overlay(alignment: .trailing) {
                Text("min").font(.callout).foregroundStyle(Theme.muted).opacity(editing ? 1 : 0).accessibilityHidden(true)
            }
        .font(.title3.weight(.medium).monospacedDigit())
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 8)
        .frame(width: 124, height: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(editing ? Theme.leaf : Theme.line))
        .onAppear { text = span }
        .onChange(of: minutes) { _ in if !editing { text = span } }
        .onChange(of: editing) { text = $0 ? String(minutes) : span }
        .onChange(of: text) { new in
            guard editing else { return }
            var digits = String(new.filter { ("0"..."9").contains($0) }.prefix(String(range.upperBound).count))
            if let n = Int(digits), n > range.upperBound { digits = String(range.upperBound) }
            if digits != new { text = digits }
            // An empty box or a zero keeps the last good length.
            if let n = Int(digits), range.contains(n) { minutes = n }
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            button("minus", up: false)
            field
            button("plus", up: true)
        }
    }
}

extension View {
    /// Keeps a text field to one line of at most `limit` characters.
    func limited(_ text: Binding<String>, to limit: Int) -> some View {
        onChange(of: text.wrappedValue) { value in
            let clean = String(value.filter { !$0.isNewline }.prefix(limit))
            if clean != value { text.wrappedValue = clean }
        }
    }
}

/// Ends text editing when the user clicks anywhere outside the box. macOS leaves the box selected otherwise.
@MainActor
enum ClickAway {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let window = event.window, let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
               let field = editor.delegate as? NSView {
                // The drawn box is a little larger than the field inside it.
                let box = field.convert(field.bounds, to: nil).insetBy(dx: -10, dy: -8)
                if !box.contains(event.locationInWindow) { window.makeFirstResponder(nil) }
            }
            return event
        }
    }
}

/// A whole-number field. Anything but digits is refused as it is typed,
/// and the number is brought into range when editing ends.
struct NumberField: View {
    var label: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .focused($focused)
            .accessibilityLabel(label)
            .onAppear { text = Fmt.number(value) }
            .onChange(of: text) { new in
                guard focused else { return }
                let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(String(range.upperBound).count))
                if digits != new { text = digits }
                if let n = Int(digits), range.contains(n) { value = n }
            }
            .onChange(of: focused) { editing in
                if editing {
                    text = String(value)
                } else {
                    if let n = Int(text) { value = min(max(n, range.lowerBound), range.upperBound) }
                    text = Fmt.number(value)
                }
            }
            .onSubmit { focused = false }
    }
}

/// The leaf, filled from the stem up to `fraction`.
struct LeafGauge: View {
    var fraction: Double

    private func drawVeins(in context: GraphicsContext, _ rect: CGRect, _ color: Color, blend: Color) {
        context.stroke(Leaf.veins(in: rect), with: .color(color.opacity(0.65)),
                       style: StrokeStyle(lineWidth: rect.width * 0.006, lineCap: .round))
        // One line from stem to tip; the stem's green eases into the vein's as it enters the leaf.
        context.fill(Leaf.midrib(in: rect, width: 0.03),
                     with: .linearGradient(Gradient(colors: [Theme.leaf, blend, color]),
                                           startPoint: Leaf.spinePoint(-0.25, in: rect), endPoint: Leaf.spinePoint(0.3, in: rect)))
    }

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
            let blade = Leaf.blade(in: rect)
            context.fill(blade, with: .color(Theme.soft))
            drawVeins(in: context, rect, Theme.faintVein, blend: Theme.faintStem)

            var filled = context
            let box = blade.boundingRect
            let height = box.height * min(max(fraction, 0), 1)
            filled.clip(to: Path(CGRect(x: box.minX, y: box.maxY - height, width: box.width, height: height)))
            filled.fill(blade, with: .color(Theme.sprout))
            filled.fill(Leaf.shadedHalf(in: rect), with: .color(Theme.leaf.opacity(0.55)))
            drawVeins(in: filled, rect, Theme.vein, blend: Theme.youngStem)
        }
        .accessibilityHidden(true)
    }
}
