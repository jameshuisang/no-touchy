import AppKit

/// The building blocks of the Settings panes: grouped cards of rows, each row a
/// title (with an optional line of detail) on the left and its control on the right.
enum SettingsLayout {
    static let sidebarWidth: CGFloat = 224
    static let contentWidth: CGFloat = 510
    static let margin: CGFloat = 24
    static let rowInset: CGFloat = 14
    /// Space above the panes: the title bar strip that holds the pane's name.
    static let headerHeight: CGFloat = 62
    static var windowWidth: CGFloat { sidebarWidth + margin + contentWidth + margin }

    // MARK: Text

    /// Small secondary text under a row's title.
    /// `width` is where it wraps: as wide as the row's control leaves room for.
    static func caption(_ text: String, width: CGFloat = 250) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        return label
    }

    /// Small secondary text under a card: a hint, or the reason an entry was rejected.
    static func footer() -> NSTextField {
        let label = caption("")
        label.preferredMaxLayoutWidth = contentWidth - rowInset * 2
        return label
    }

    /// A standalone line of advice with a symbol in front.
    static func note(symbol: String, _ text: String) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = caption(text)
        label.preferredMaxLayoutWidth = contentWidth - rowInset * 2 - 24
        let stack = NSStackView(views: [icon, label])
        stack.alignment = .firstBaseline
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: rowInset, bottom: 0, right: rowInset)
        return stack
    }

    // MARK: Rows and cards

    static func row(_ title: String, detail: NSTextField? = nil, _ controls: [NSView]) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let text = NSStackView(views: [titleLabel] + (detail.map { [$0] } ?? []))
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2

        let trailing = NSStackView(views: controls)
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = 8
        trailing.setHuggingPriority(.required, for: .horizontal)

        let row = NSView()
        for view in [text, trailing] {
            view.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(view)
        }
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 38),
            text.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: rowInset),
            text.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 9),
            text.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -9),
            trailing.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -rowInset),
            trailing.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            trailing.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 7),
            trailing.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -7),
            trailing.leadingAnchor.constraint(greaterThanOrEqualTo: text.trailingAnchor, constant: 12),
        ])
        return row
    }

    /// A card of rows, with an optional heading above and footer below.
    static func section(_ title: String? = nil, caption captionText: String? = nil,
                        rows: [NSView], footer: NSTextField? = nil) -> NSView {
        let card = CardView()
        let rowStack = NSStackView()
        rowStack.orientation = .vertical
        rowStack.alignment = .leading
        rowStack.spacing = 0
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rowStack)
        NSLayoutConstraint.activate([
            rowStack.topAnchor.constraint(equalTo: card.topAnchor),
            rowStack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            rowStack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            rowStack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let line = RowSeparator()
                rowStack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: rowStack.widthAnchor).isActive = true
            }
            rowStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowStack.widthAnchor).isActive = true
        }

        var views: [NSView] = []
        if let title {
            let heading = NSTextField(labelWithString: title)
            heading.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
            var lines: [NSView] = [heading]
            if let captionText {
                let detail = caption(captionText)
                detail.preferredMaxLayoutWidth = contentWidth - rowInset * 2
                lines.append(detail)
            }
            let header = NSStackView(views: lines)
            header.orientation = .vertical
            header.alignment = .leading
            header.spacing = 1
            header.edgeInsets = NSEdgeInsets(top: 0, left: rowInset, bottom: 3, right: rowInset)
            views.append(header)
        }
        views.append(card)
        if let footer {
            let holder = NSStackView(views: [footer])
            holder.edgeInsets = NSEdgeInsets(top: 0, left: rowInset, bottom: 0, right: rowInset)
            views.append(holder)
        }

        let section = NSStackView(views: views)
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 6
        card.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    /// One tab's content: sections stacked top to bottom at the pane's fixed width.
    static func pane(_ sections: [NSView]) -> NSView {
        let stack = NSStackView(views: sections)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 22
        stack.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        for section in sections where section is NSStackView {
            section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        enlargeButtons(in: stack)
        return stack
    }

    /// Push buttons take the large size, so they stand as tall as the text fields beside them.
    private static func enlargeButtons(in view: NSView) {
        for subview in view.subviews {
            if let button = subview as? NSButton, button.isBordered {
                button.controlSize = .large
            }
            enlargeButtons(in: subview)
        }
    }
}

/// The window's own colours, each with a light and a dark value.
enum SettingsPalette {
    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    /// Behind the panes.
    static let content = dynamic(light: NSColor(white: 1, alpha: 1), dark: NSColor(white: 0.12, alpha: 1))
    /// The sidebar: a step away from the content, darker in light mode and lighter in dark.
    static let sidebar = dynamic(light: NSColor(white: 0.93, alpha: 1), dark: NSColor(white: 0.17, alpha: 1))
    /// A card of rows: a soft tint of the content colour, with no outline.
    static let card = dynamic(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.06))
    /// The selected sidebar item.
    static let selection = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.12))
    static let hairline = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.10))
}

/// The rounded, softly tinted box a group of rows sits in.
final class CardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        SettingsPalette.card.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

/// The hairline between two rows of a card, inset both sides to line up with the row content.
final class RowSeparator: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        SettingsPalette.hairline.setFill()
        NSRect(x: SettingsLayout.rowInset, y: 0, width: bounds.width - SettingsLayout.rowInset * 2, height: 1).fill()
    }
}

/// A view that is just one of the palette colours.
final class FillView: NSView {
    private let color: NSColor

    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
    }
}

/// One entry in the sidebar: a coloured icon tile and a name, highlighted when its pane is showing.
final class SidebarItem: NSButton {
    static let height: CGFloat = 36
    /// How far the icon tile sits in from the item's own left edge.
    static let tileInset: CGFloat = 6

    var isSelected = false {
        didSet {
            needsDisplay = true
            setAccessibilityValue(isSelected ? "selected" : nil)
        }
    }

    private let symbol: String
    private let tint: NSColor
    /// The glyph as pixels for one screen scale, with the box its shape fills.
    private var glyph: (scale: CGFloat, image: NSImage, pixels: NSSize, ink: NSRect)?

    init(title: String, symbol: String, tint: NSColor) {
        self.symbol = symbol
        self.tint = tint
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryChange)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: SidebarItem.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            SettingsPalette.selection.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        }

        // The tile: the tint, a little lighter at the top than the bottom.
        let tile = NSRect(x: SidebarItem.tileInset, y: (bounds.height - 24) / 2, width: 24, height: 24)
        let lighter = tint.blended(withFraction: 0.18, of: .white) ?? tint
        let darker = tint.blended(withFraction: 0.12, of: .black) ?? tint
        NSGradient(starting: lighter, ending: darker)?
            .draw(in: NSBezierPath(roundedRect: tile, xRadius: 6.5, yRadius: 6.5), angle: isFlipped ? 90 : -90)

        let scale = window?.backingScaleFactor ?? 2
        if glyph?.scale != scale { glyph = SidebarItem.renderGlyph(symbol, scale: scale) }
        if let glyph {
            // Place the glyph's own shape, pixel for pixel, with the same gap on every side.
            let left = ((tile.width * scale - glyph.ink.width) / 2).rounded(.down) - glyph.ink.minX
            let top = ((tile.height * scale - glyph.ink.height) / 2).rounded(.down) - glyph.ink.minY
            let size = NSSize(width: glyph.pixels.width / scale, height: glyph.pixels.height / scale)
            let y = isFlipped ? tile.minY + top / scale : tile.maxY - top / scale - size.height
            glyph.image.draw(in: NSRect(x: tile.minX + left / scale, y: y, width: size.width, height: size.height),
                             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }

        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor,
        ])
        let textSize = text.size()
        text.draw(at: NSPoint(x: tile.maxX + 9, y: (bounds.height - textSize.height) / 2))
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }

    /// Draws the symbol in white at the screen's own pixel scale and measures the box its
    /// shape fills (in pixels, from the top-left). A shape an odd number of pixels wide can't
    /// sit dead centre in an even-sized tile, so nearby sizes are tried until one comes out even.
    private static func renderGlyph(_ symbol: String, scale: CGFloat) -> (scale: CGFloat, image: NSImage, pixels: NSSize, ink: NSRect)? {
        var fallback: (scale: CGFloat, image: NSImage, pixels: NSSize, ink: NSRect)?
        for pointSize: CGFloat in [12.5, 12.75, 12.25, 13, 12, 13.25, 11.75, 13.5, 11.5] {
            let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return nil }
            let width = Int((image.size.width * scale).rounded(.up))
            let height = Int((image.size.height * scale).rounded(.up))
            guard width > 0, height > 0,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)
            else { return nil }
            // Sized in points, so the symbol is drawn exactly as it would be on this screen.
            rep.size = NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()

            guard let data = rep.bitmapData else { return nil }
            var minX = width, maxX = -1, minRow = height, maxRow = -1
            for row in 0..<height {
                // More than half covered counts as part of the shape.
                for column in 0..<width where data[row * rep.bytesPerRow + column * 4 + 3] > 127 {
                    minX = min(minX, column)
                    maxX = max(maxX, column)
                    minRow = min(minRow, row)
                    maxRow = max(maxRow, row)
                }
            }
            guard maxX >= 0 else { continue }
            let ink = NSRect(x: minX, y: minRow, width: maxX - minX + 1, height: maxRow - minRow + 1)
            let bitmap = NSImage(size: rep.size)
            bitmap.addRepresentation(rep)
            let result = (scale, bitmap, NSSize(width: width, height: height), ink)
            let evenWidth = Int(ink.width) % 2 == 0, evenHeight = Int(ink.height) % 2 == 0
            if evenWidth && evenHeight { return result }
            // Failing a perfect fit, left-to-right balance is the one the eye catches first.
            if fallback == nil || (evenWidth && Int(fallback!.ink.width) % 2 != 0) { fallback = result }
        }
        return fallback
    }
}

/// The whole Settings window: a sidebar that picks a pane, and the pane beside it
/// under its name. The window stays one size; panes are top-aligned inside it.
final class SettingsRootView: NSView {
    struct Pane {
        var title: String
        var symbol: String
        var tint: NSColor
        var view: NSView
        /// Sits at the foot of the sidebar instead of in the main list.
        var atBottom = false
    }

    private let panes: [Pane]
    private var items: [SidebarItem] = []
    private let titleLabel = NSTextField(labelWithString: "")
    private(set) var selectedIndex = 0

    /// `contentLeft` is where the window's close button starts: the app icon and the
    /// icon tiles line up under it, and the selection highlight reaches a little further out.
    /// `titleCentre` is how far below the top of the window the close button's middle is.
    init(panes: [Pane], appName: String, detail: String, contentLeft: CGFloat, titleCentre: CGFloat) {
        self.panes = panes
        let listInset = contentLeft - SidebarItem.tileInset
        let tallest = panes.map { $0.view.fittingSize.height }.max() ?? 300
        // Room below the tallest pane for a hint to grow into a two-line explanation.
        let height = SettingsLayout.headerHeight + tallest + SettingsLayout.margin + 20
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsLayout.windowWidth, height: height))

        let sidebar = FillView(SettingsPalette.sidebar)
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sidebar)

        // Who the settings belong to: the app, where an account would otherwise go.
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: appName)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let detailLabel = NSTextField(labelWithString: detail)
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailLabel.textColor = .secondaryLabelColor
        let nameStack = NSStackView(views: [name, detailLabel])
        nameStack.orientation = .vertical
        nameStack.alignment = .leading
        nameStack.spacing = 1
        let identity = NSStackView(views: [icon, nameStack])
        identity.spacing = 6
        let iconSize: CGFloat = 46
        identity.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(identity)

        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        list.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(list)

        for (index, pane) in panes.enumerated() {
            let item = SidebarItem(title: pane.title, symbol: pane.symbol, tint: pane.tint)
            item.tag = index
            item.target = self
            item.action = #selector(itemClicked(_:))
            items.append(item)
            if pane.atBottom {
                sidebar.addSubview(item)
                NSLayoutConstraint.activate([
                    item.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: listInset),
                    item.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -listInset),
                    item.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -listInset),
                ])
            } else {
                list.addArrangedSubview(item)
                item.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            }

            pane.view.translatesAutoresizingMaskIntoConstraints = false
            pane.view.isHidden = true
            addSubview(pane.view)
            NSLayoutConstraint.activate([
                pane.view.topAnchor.constraint(equalTo: topAnchor, constant: SettingsLayout.headerHeight),
                pane.view.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: SettingsLayout.margin),
            ])
        }

        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: SettingsLayout.sidebarWidth),

            // Below the window's close button.
            identity.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: titleCentre + 34),
            // App icons carry a clear margin (about a tenth of their width) round the artwork;
            // pull the image left by that much so the artwork itself sits on the shared edge.
            identity.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor,
                                              constant: contentLeft - (iconSize * 100 / 1024).rounded()),
            identity.trailingAnchor.constraint(lessThanOrEqualTo: sidebar.trailingAnchor, constant: -12),
            icon.widthAnchor.constraint(equalToConstant: iconSize),
            icon.heightAnchor.constraint(equalToConstant: iconSize),

            list.topAnchor.constraint(equalTo: identity.bottomAnchor, constant: 16),
            list.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: listInset),
            list.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -listInset),

            // Level with the close button, the way a window title would be.
            titleLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: titleCentre),
            titleLabel.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor,
                                                constant: SettingsLayout.margin + SettingsLayout.rowInset),
        ])
        select(0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var paneCount: Int { panes.count }

    override func draw(_ dirtyRect: NSRect) {
        SettingsPalette.content.setFill()
        bounds.fill()
    }

    @objc private func itemClicked(_ sender: SidebarItem) {
        // Finish any edit first, so its value is saved (or rejected) while its pane still shows.
        window?.makeFirstResponder(nil)
        select(sender.tag)
    }

    func select(_ index: Int) {
        guard panes.indices.contains(index) else { return }
        selectedIndex = index
        for (position, pane) in panes.enumerated() {
            pane.view.isHidden = position != index
            items[position].isSelected = position == index
        }
        titleLabel.stringValue = panes[index].title
    }
}
