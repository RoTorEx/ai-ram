import AppKit
import SwiftUI

/// A field for several lines. Return saves, Shift-Return starts a new line, Escape cancels.
struct BoardWriter: View {
    let prompt: String
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            WriterText(text: $text, label: prompt, save: { save(text) }, cancel: cancel)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(prompt).font(.system(size: 13)).foregroundStyle(Ink.muted).padding(.horizontal, 10).padding(.vertical, 7).allowsHitTesting(false)
                    }
                }
                .frame(height: 72)
                .background(Ink.page)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.accent, lineWidth: 1.5))
            HStack(spacing: 12) {
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Save") { save(text) }.buttonStyle(SolidButton())
                }
                Button("Cancel", action: cancel).buttonStyle(.plain).foregroundStyle(Ink.muted).frame(height: 28)
            }
        }
    }
}

private struct WriterText: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let save: () -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.font = .systemFont(ofSize: 13)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 5, height: 7)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.setAccessibilityLabel(label)
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.parent = self }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: WriterText
        init(_ parent: WriterText) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            parent.text = (notification.object as? NSTextView)?.string ?? ""
        }

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { view.insertNewlineIgnoringFieldEditor(nil) } else { parent.save() }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.cancel()
                return true
            default: return false
            }
        }
    }
}
