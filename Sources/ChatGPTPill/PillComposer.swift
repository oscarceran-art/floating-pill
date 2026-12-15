import AppKit
import SwiftUI

/// A single scrolling line for both the initial prompt and follow-ups.
struct PillComposer: NSViewRepresentable {
    let model: PillModel
    let prompt: String
    let autoFocus: Bool

    func makeNSView(context: Context) -> ComposerField {
        let field = ComposerField(frame: .zero)
        field.model = model
        field.autoFocus = autoFocus
        return field
    }

    func updateNSView(_ field: ComposerField, context: Context) {
        field.setPrompt(prompt)
        if field.stringValue != model.input && field.editor?.hasMarkedText() != true {
            field.stringValue = model.input
            field.updateFade()
        }
    }

    static func dismantleNSView(_ field: ComposerField, coordinator: ()) {
        field.model = nil
        field.stopObserving()
    }
}

final class ComposerField: NSTextField, NSTextFieldDelegate {
    weak var model: PillModel?
    var autoFocus = false
    var editor: NSTextView? { currentEditor() as? NSTextView }
    private let fade = CAGradientLayer()
    private weak var clip: NSClipView?
    private weak var observedEditor: NSTextView?
    private(set) var fadeWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        // Single-line mode forces the system control baseline on unbordered
        // cells. Limit the line count instead so the cell and editor use Inter.
        maximumNumberOfLines = 1
        cell?.wraps = false
        cell?.isScrollable = true
        lineBreakMode = .byClipping
        font = PillTypography.inter()
        textColor = NSColor(white: 0.88, alpha: 1)
        delegate = self
        wantsLayer = true
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    static func singleLine(_ text: String) -> String {
        String(text.map { $0.isNewline ? " " : $0 })
    }

    func setPrompt(_ prompt: String) {
        guard placeholderAttributedString?.string != prompt else { return }
        placeholderAttributedString = NSAttributedString(string: prompt, attributes: [
            .font: PillTypography.inter(), .foregroundColor: NSColor(white: 0.54, alpha: 1)
        ])
        setAccessibilityLabel(prompt)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            stopObserving()
            return
        }
        if autoFocus {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, self.model?.mode.hasField == true else { return }
                window.makeFirstResponder(self)
                self.editor?.setSelectedRange(NSRange(location: self.stringValue.utf16.count, length: 0))
                self.observeEditor()
            }
        }
    }

    override func becomeFirstResponder() -> Bool {
        let success = super.becomeFirstResponder()
        if success { observeEditor() }
        return success
    }

    override func layout() {
        super.layout()
        updateFade()
    }

    func controlTextDidBeginEditing(_ obj: Notification) { observeEditor() }

    func controlTextDidChange(_ obj: Notification) {
        if model?.mode.hasField == true { model?.input = stringValue }
        observeEditor()
    }

    func controlTextDidEndEditing(_ obj: Notification) { stopObserving() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() else { return false }
        model?.send()
        return true
    }

    private func observeEditor() {
        guard let editor else { return }
        let viewport = editor.superview as? NSClipView
        if editor !== observedEditor || viewport !== clip {
            stopObserving()
            observedEditor = editor
            clip = viewport
            let center = NotificationCenter.default
            if let viewport {
                viewport.postsBoundsChangedNotifications = true
                center.addObserver(self, selector: #selector(updateFade),
                                   name: NSView.boundsDidChangeNotification, object: viewport)
            }
            center.addObserver(self, selector: #selector(updateFade),
                               name: NSTextView.didChangeSelectionNotification, object: editor)
        }
        updateFade()
    }

    func stopObserving() {
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
        center.removeObserver(self, name: NSTextView.didChangeSelectionNotification, object: observedEditor)
        observedEditor = nil
        clip = nil
        setFade(width: 0)
    }

    @objc func updateFade() {
        guard let editor = observedEditor, !editor.string.isEmpty, bounds.width > 0 else {
            setFade(width: 0)
            return
        }
        let hidden = max(0, editor.visibleRect.minX - editor.bounds.minX)
        var width = min(14, hidden)
        // Leave a clear margin around the insertion point when navigating back.
        if width > 0, editor.selectedRange().length == 0, let window {
            let caret = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil)
            if !caret.isEmpty || caret.height > 0 {
                let x = convert(window.convertFromScreen(caret), from: nil).minX
                width = min(width, max(0, x - 2))
            }
        }
        setFade(width: width)
    }

    private func setFade(width: CGFloat) {
        guard fadeWidth != width || (width > 0 && fade.frame != bounds) else { return }
        fadeWidth = width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if width > 0 {
            fade.frame = bounds
            fade.locations = [0, NSNumber(value: Double(width / max(1, bounds.width)))]
            layer?.mask = fade
        } else {
            layer?.mask = nil
        }
        CATransaction.commit()
    }
}
