import SwiftUI
import AppKit

struct NativeLogConsole: NSViewRepresentable {
    let text: String
    let isPlaceholder: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let view = NSTextView(frame: scroll.contentView.bounds)

        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = false
        view.drawsBackground = false

        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isContinuousSpellCheckingEnabled = false

        view.font = .monospacedSystemFont(
            ofSize: 12.5,
            weight: .regular
        )

        view.textContainerInset = NSSize(width: 10, height: 10)
        view.textContainer?.lineFragmentPadding = 0

        view.minSize = NSSize(width: 0, height: 0)
        view.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )

        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]

        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(
            width: scroll.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        scroll.documentView = view

        return scroll
    }

    func updateNSView(
        _ scroll: NSScrollView,
        context: Context
    ) {
        guard let view = scroll.documentView as? NSTextView
        else { return }

        let color = isPlaceholder
            ? NSColor(
                calibratedRed: 142.0 / 255,
                green: 142.0 / 255,
                blue: 150.0 / 255,
                alpha: 0.65
            )
            : NSColor(
                calibratedRed: 224.0 / 255,
                green: 224.0 / 255,
                blue: 232.0 / 255,
                alpha: 1
            )

        if view.textColor != color {
            view.textColor = color
        }

        guard view.string != text else { return }

        let selection = view.selectedRange()
        let selecting = selection.length > 0

        let visible = scroll.documentVisibleRect
        let nearBottom = view.bounds.maxY - visible.maxY < 40
        let wasEmpty = view.string.isEmpty

        if text.hasPrefix(view.string),
           let storage = view.textStorage {

            let suffix = String(text.dropFirst(view.string.count))

            storage.append(
                NSAttributedString(
                    string: suffix,
                    attributes: [
                        .font: NSFont.monospacedSystemFont(
                            ofSize: 12.5,
                            weight: .regular
                        ),
                        .foregroundColor: color
                    ]
                )
            )

        } else {
            view.string = text
        }

        let length = (view.string as NSString).length

        if selecting,
           selection.location <= length,
           selection.length <= length - selection.location {

            view.setSelectedRange(selection)

        } else if !selecting && (nearBottom || wasEmpty) {

            view.scrollRangeToVisible(
                NSRange(location: length, length: 0)
            )
        }
    }
}
