import AppKit
import Foundation

struct Holding: Codable {
    var symbol: String
    var shares: Double

    var normalizedSymbol: String {
        symbol.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct AppConfig: Codable {
    let holdings: [Holding]
    let refreshInterval: TimeInterval
    let scrollSpeed: CGFloat
    let displayInterval: TimeInterval

    var symbols: [String] {
        holdings.map(\.normalizedSymbol).filter { !$0.isEmpty }
    }

    static let fallback = AppConfig(
        holdings: [
            Holding(symbol: "600519", shares: 100),
            Holding(symbol: "300454", shares: 100)
        ],
        refreshInterval: 20,
        scrollSpeed: 42,
        displayInterval: 3
    )

    init(holdings: [Holding], refreshInterval: TimeInterval, scrollSpeed: CGFloat, displayInterval: TimeInterval = 3) {
        self.holdings = holdings
        self.refreshInterval = refreshInterval
        self.scrollSpeed = scrollSpeed
        self.displayInterval = displayInterval
    }

    private enum CodingKeys: String, CodingKey {
        case holdings
        case symbols
        case refreshInterval
        case scrollSpeed
        case displayInterval
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let holdings = try container.decodeIfPresent([Holding].self, forKey: .holdings) {
            self.holdings = holdings
        } else {
            let symbols = try container.decodeIfPresent([String].self, forKey: .symbols) ?? []
            self.holdings = symbols.map { Holding(symbol: $0, shares: 0) }
        }
        self.refreshInterval = try container.decodeIfPresent(TimeInterval.self, forKey: .refreshInterval) ?? 20
        self.scrollSpeed = try container.decodeIfPresent(CGFloat.self, forKey: .scrollSpeed) ?? 42
        self.displayInterval = try container.decodeIfPresent(TimeInterval.self, forKey: .displayInterval) ?? 3
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(holdings, forKey: .holdings)
        try container.encode(refreshInterval, forKey: .refreshInterval)
        try container.encode(scrollSpeed, forKey: .scrollSpeed)
        try container.encode(displayInterval, forKey: .displayInterval)
    }
}

struct TickerSegment {
    let text: String
    let color: NSColor
    let isTotal: Bool

    init(text: String, color: NSColor, isTotal: Bool = false) {
        self.text = text
        self.color = color
        self.isTotal = isTotal
    }
}

struct Quote {
    let symbol: String
    let name: String
    let price: Double
    let change: Double
    let changePercent: Double
    let currency: String
}

final class QuoteService {
    private let session = URLSession.shared

    func fetch(holdings: [Holding], completion: @escaping (Result<[TickerSegment], Error>) -> Void) {
        let activeHoldings = holdings.filter { !$0.normalizedSymbol.isEmpty }
        let symbols = activeHoldings.map(\.normalizedSymbol)
        let querySymbols = symbols.map(Self.tencentSymbol)
        let query = querySymbols.joined(separator: ",")

        guard !query.isEmpty else {
            completion(.success([TickerSegment(text: "No holdings configured", color: .white)]))
            return
        }

        guard let url = URL(string: "https://qt.gtimg.cn/q=\(query)") else {
            completion(.success([TickerSegment(text: "Invalid symbol list", color: .white)]))
            return
        }

        var request = URLRequest(url: url)
        request.setValue("TouchBarStockTicker/1.0", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }

            if let httpResponse = response as? HTTPURLResponse,
               !(200...299).contains(httpResponse.statusCode) {
                completion(.success([TickerSegment(text: "Quote update failed: HTTP \(httpResponse.statusCode)", color: .white)]))
                return
            }

            guard let data else {
                completion(.success([TickerSegment(text: "No quote data", color: .white)]))
                return
            }

            guard let responseText = Self.decodeTencentText(data) else {
                completion(.success([TickerSegment(text: "Quote update failed: response encoding error", color: .white)]))
                return
            }

            let quotesBySymbol = Self.parseTencentQuotes(responseText)
            var totalProfit: Double = 0
            var segments = zip(activeHoldings, querySymbols).map { holding, querySymbol -> TickerSegment in
                guard let quote = quotesBySymbol[querySymbol] else {
                    return TickerSegment(text: "\(holding.normalizedSymbol) --", color: .white)
                }
                let dailyProfit = quote.change * holding.shares
                totalProfit += dailyProfit
                return Self.formatQuote(quote)
            }

            if activeHoldings.contains(where: { $0.shares != 0 }) {
                let totalColor: NSColor = totalProfit > 0 ? .systemRed : (totalProfit < 0 ? .systemGreen : .white)
                segments.insert(
                    TickerSegment(text: String(format: "盈亏%+.2f", totalProfit), color: totalColor, isTotal: true),
                    at: 0
                )
            }

            completion(.success(segments))
        }.resume()
    }

    private static func formatQuote(_ quote: Quote) -> TickerSegment {
        let name = quote.name.isEmpty ? quote.symbol : quote.name
        let text = String(
            format: "%@ %.2f %+.2f%%",
            name,
            quote.price,
            quote.changePercent
        )
        let color: NSColor
        if quote.change > 0 {
            color = .systemRed
        } else if quote.change < 0 {
            color = .systemGreen
        } else {
            color = .white
        }
        return TickerSegment(text: text, color: color)
    }

    private static func tencentSymbol(_ symbol: String) -> String {
        let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()

        if upper.hasPrefix("SH") || upper.hasPrefix("SZ") || upper.hasPrefix("HK") {
            let prefix = String(upper.prefix(2)).lowercased()
            let code = String(upper.dropFirst(2))
            return prefix + code
        }

        if upper.hasPrefix("US") {
            return "us" + String(upper.dropFirst(2))
        }

        if upper.hasSuffix(".SS") || upper.hasSuffix(".SH") {
            return "sh" + String(upper.dropLast(3))
        }

        if upper.hasSuffix(".SZ") {
            return "sz" + String(upper.dropLast(3))
        }

        if upper.hasSuffix(".HK") {
            let rawCode = String(upper.dropLast(3))
            let paddedCode = String(repeating: "0", count: max(0, 5 - rawCode.count)) + rawCode
            return "hk" + paddedCode
        }

        if upper.count == 6, upper.allSatisfy(\.isNumber) {
            return upper.hasPrefix("6") ? "sh\(upper)" : "sz\(upper)"
        }

        return "us" + upper
    }

    private static func decodeTencentText(_ data: Data) -> String? {
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        if let text = String(data: data, encoding: gb18030), text.contains("v_") {
            return text
        }

        return String(data: data, encoding: .utf8)
    }

    private static func parseTencentQuotes(_ text: String) -> [String: Quote] {
        var quotes: [String: Quote] = [:]
        let pattern = #"v_([a-zA-Z0-9]+)="([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return quotes
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches {
            guard match.numberOfRanges == 3 else {
                continue
            }

            let querySymbol = nsText.substring(with: match.range(at: 1))
            let body = nsText.substring(with: match.range(at: 2))
            let fields = body.components(separatedBy: "~")

            guard fields.count > 32,
                  let price = Double(fields[3]),
                  let change = Double(fields[31]),
                  let changePercent = Double(fields[32]) else {
                continue
            }

            let currency: String
            if querySymbol.hasPrefix("us") {
                currency = "USD"
            } else if querySymbol.hasPrefix("hk") {
                currency = "HKD"
            } else {
                currency = "CNY"
            }

            let code = fields.count > 2 && !fields[2].isEmpty ? fields[2] : querySymbol
            let name = fields.count > 1 && !fields[1].isEmpty ? fields[1] : code
            quotes[querySymbol] = Quote(
                symbol: code,
                name: name,
                price: price,
                change: change,
                changePercent: changePercent,
                currency: currency
            )
        }

        return quotes
    }
}

final class ScrollingTickerView: NSView {
    private let totalLabel = NSTextField(labelWithString: "今日总盈亏 --")
    private let quoteLabels = [
        NSTextField(labelWithString: "Loading quotes..."),
        NSTextField(labelWithString: ""),
        NSTextField(labelWithString: "")
    ]
    private var timer: Timer?
    private var displayInterval: TimeInterval = 3
    private var quoteSegments: [TickerSegment] = []
    private var pageIndex = 0
    private let quotesPerPage = 3

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = 5

        ([totalLabel] + quoteLabels).forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
            $0.textColor = .white
            $0.lineBreakMode = .byTruncatingTail
            $0.alignment = .left
            addSubview($0)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(displayInterval: TimeInterval) {
        self.displayInterval = max(1, displayInterval)
        restartTimer()
    }

    func update(text: String) {
        update(segments: [TickerSegment(text: text, color: .white)])
    }

    func update(segments: [TickerSegment]) {
        if let total = segments.first(where: \.isTotal) {
            totalLabel.attributedStringValue = Self.attributedSegment(total.text, color: total.color)
        } else {
            totalLabel.attributedStringValue = Self.attributedSegment("今日总盈亏 --", color: .white)
        }

        let newQuotes = segments.filter { !$0.isTotal }
        quoteSegments = newQuotes.isEmpty ? [TickerSegment(text: "No quotes", color: .white)] : newQuotes
        if pageIndex >= pageCount {
            pageIndex = 0
        }
        showCurrentPage()
        layoutLabels()
    }

    func start() {
        restartTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    override func layout() {
        super.layout()
        layoutLabels()
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: displayInterval, repeats: true) { [weak self] _ in
            self?.showNextQuote()
        }
    }

    private func showNextQuote() {
        guard !quoteSegments.isEmpty else {
            return
        }
        pageIndex = (pageIndex + 1) % pageCount
        showCurrentPage()
    }

    private func showCurrentPage() {
        let startIndex = pageIndex * quotesPerPage
        for index in 0..<quotesPerPage {
            let quoteIndex = startIndex + index
            if quoteIndex < quoteSegments.count {
                let quote = quoteSegments[quoteIndex]
                quoteLabels[index].attributedStringValue = Self.attributedSegment(quote.text, color: quote.color)
            } else {
                quoteLabels[index].attributedStringValue = Self.attributedSegment("", color: .white)
            }
        }
    }

    private func layoutLabels() {
        let padding: CGFloat = 8
        let gap: CGFloat = 8
        let totalWidth: CGFloat = 135
        let y: CGFloat = 5
        let height = max(20, bounds.height - 10)
        totalLabel.frame = NSRect(x: padding, y: y, width: totalWidth, height: height)
        let quoteStartX = padding + totalWidth + gap
        let quoteAreaWidth = max(80, bounds.width - quoteStartX - padding)
        let columnWidth = max(60, (quoteAreaWidth - gap * CGFloat(quotesPerPage - 1)) / CGFloat(quotesPerPage))
        for (index, label) in quoteLabels.enumerated() {
            label.frame = NSRect(
                x: quoteStartX + CGFloat(index) * (columnWidth + gap),
                y: y,
                width: columnWidth,
                height: height
            )
        }
    }

    private var pageCount: Int {
        max(1, Int(ceil(Double(quoteSegments.count) / Double(quotesPerPage))))
    }

    private static func attributedSegment(_ text: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium),
                .foregroundColor: color
            ]
        )
    }
}

final class TickerTouchBarController: NSObject, NSTouchBarDelegate {
    static let tickerIdentifier = NSTouchBarItem.Identifier("local.touchbar.stockticker.item")
    static let systemTrayIdentifier = NSTouchBarItem.Identifier("local.touchbar.stockticker.tray")

    let tickerView = ScrollingTickerView(frame: NSRect(x: 0, y: 0, width: 685, height: 30))
    private var touchBar: NSTouchBar?
    private var systemTrayItem: NSCustomTouchBarItem?

    func makeTouchBar() -> NSTouchBar {
        let touchBar = NSTouchBar()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [Self.tickerIdentifier, .flexibleSpace, .otherItemsProxy]
        touchBar.customizationAllowedItemIdentifiers = [Self.tickerIdentifier, .flexibleSpace, .otherItemsProxy]
        touchBar.customizationIdentifier = NSTouchBar.CustomizationIdentifier("local.touchbar.stockticker")
        self.touchBar = touchBar
        return touchBar
    }

    func installSystemTrayItem() {
        let touchBar = self.touchBar ?? makeTouchBar()
        self.touchBar = touchBar

        let item = NSCustomTouchBarItem(identifier: Self.systemTrayIdentifier)
        item.customizationLabel = "Stock Ticker"
        item.view = NSButton(image: Self.trayImage(), target: self, action: #selector(presentSystemModal))
        systemTrayItem = item

        NSTouchBar.stockTicker_setSystemModalShowsCloseBox(whenFrontMost: false)
        item.stockTicker_addToSystemTray()
        item.stockTicker_setControlStripPresence(true)
    }

    func uninstallSystemTrayItem() {
        touchBar?.stockTicker_dismissSystemModal()
        systemTrayItem?.stockTicker_setControlStripPresence(false)
        systemTrayItem?.stockTicker_removeFromSystemTray()
        systemTrayItem = nil
    }

    @objc private func presentSystemModal() {
        presentFromMenu()
    }

    func presentFromMenu() {
        guard let touchBar, let systemTrayItem else {
            return
        }
        touchBar.stockTicker_presentAsSystemModal(for: systemTrayItem)
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == Self.tickerIdentifier else {
            return nil
        }

        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = tickerView
        item.customizationLabel = "Stock Ticker"
        return item
    }

    static func trayImage() -> NSImage {
        if #available(macOS 11.0, *),
           let image = NSImage(systemSymbolName: "chart.line.uptrend.xyaxis", accessibilityDescription: "Stocks") {
            image.isTemplate = true
            return image
        }

        let image = NSImage(size: NSSize(width: 28, height: 28))
        image.lockFocus()
        NSColor.labelColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 2
        path.move(to: NSPoint(x: 5, y: 8))
        path.line(to: NSPoint(x: 11, y: 13))
        path.line(to: NSPoint(x: 16, y: 10))
        path.line(to: NSPoint(x: 23, y: 20))
        path.stroke()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}

final class TickerWindowController: NSWindowController {
    private let touchBarController: TickerTouchBarController

    init(touchBarController: TickerTouchBarController) {
        self.touchBarController = touchBarController

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 135),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Touch Bar Stock Ticker"
        window.center()
        window.level = .floating

        let label = NSTextField(labelWithString: "Click the stock icon in the Control Strip to show the ticker.")
        label.alignment = .center
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(label)
        window.contentView = content

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            label.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])

        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func makeTouchBar() -> NSTouchBar? {
        touchBarController.makeTouchBar()
    }
}

extension TickerWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }
}

final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let tableView = NSTableView()
    private let refreshField = NSTextField()
    private let displayField = NSTextField()
    private var holdings: [Holding] = []
    private var onSave: ((AppConfig) -> Void)?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Stock Ticker Settings"
        window.center()
        super.init(window: window)
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(config: AppConfig, onSave: @escaping (AppConfig) -> Void) {
        self.onSave = onSave
        holdings = config.holdings.isEmpty ? [Holding(symbol: "", shares: 0)] : config.holdings
        tableView.reloadData()
        refreshField.stringValue = String(format: "%.0f", config.refreshInterval)
        displayField.stringValue = String(format: "%.0f", config.displayInterval)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildContent() {
        guard let content = window?.contentView else {
            return
        }

        let titleLabel = label("Watchlist")
        let hintLabel = label("Enter six-digit A-share codes. 600xxx routes to Shanghai; other six-digit codes route to Shenzhen.")
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor

        let symbolColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("symbol"))
        symbolColumn.title = "Stock Code"
        symbolColumn.width = 220
        let sharesColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shares"))
        sharesColumn.title = "Shares"
        sharesColumn.width = 180
        tableView.addTableColumn(symbolColumn)
        tableView.addTableColumn(sharesColumn)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.headerView = NSTableHeaderView()

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView

        let addButton = NSButton(title: "Add Row", target: self, action: #selector(addRow))
        let removeButton = NSButton(title: "Remove Row", target: self, action: #selector(removeSelectedRow))

        let refreshLabel = label("Refresh interval")
        let displayLabel = label("Line display time")
        configureNumberField(refreshField, placeholder: "20")
        configureNumberField(displayField, placeholder: "3")

        let secondsLabel = label("seconds")
        secondsLabel.textColor = .secondaryLabelColor
        let displaySecondsLabel = label("seconds")
        displaySecondsLabel.textColor = .secondaryLabelColor

        let saveButton = NSButton(title: "Save", target: self, action: #selector(save))
        saveButton.keyEquivalent = "\r"
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))

        [titleLabel, hintLabel, scrollView, addButton, removeButton, refreshLabel, displayLabel, refreshField, displayField, secondsLabel, displaySecondsLabel, saveButton, cancelButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview($0)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),

            hintLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            hintLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            scrollView.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            scrollView.heightAnchor.constraint(equalToConstant: 150),

            addButton.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 10),
            addButton.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            removeButton.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            removeButton.leadingAnchor.constraint(equalTo: addButton.trailingAnchor, constant: 10),

            refreshLabel.topAnchor.constraint(equalTo: addButton.bottomAnchor, constant: 18),
            refreshLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            refreshField.centerYAnchor.constraint(equalTo: refreshLabel.centerYAnchor),
            refreshField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 160),
            refreshField.widthAnchor.constraint(equalToConstant: 72),
            secondsLabel.centerYAnchor.constraint(equalTo: refreshField.centerYAnchor),
            secondsLabel.leadingAnchor.constraint(equalTo: refreshField.trailingAnchor, constant: 8),

            displayLabel.topAnchor.constraint(equalTo: refreshLabel.bottomAnchor, constant: 18),
            displayLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            displayField.centerYAnchor.constraint(equalTo: displayLabel.centerYAnchor),
            displayField.leadingAnchor.constraint(equalTo: refreshField.leadingAnchor),
            displayField.widthAnchor.constraint(equalTo: refreshField.widthAnchor),
            displaySecondsLabel.centerYAnchor.constraint(equalTo: displayField.centerYAnchor),
            displaySecondsLabel.leadingAnchor.constraint(equalTo: displayField.trailingAnchor, constant: 8),

            saveButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            saveButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            cancelButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -10),
            cancelButton.centerYAnchor.constraint(equalTo: saveButton.centerYAnchor)
        ])
    }

    @objc private func save() {
        window?.makeFirstResponder(nil)
        let cleanHoldings = holdings
            .map { Holding(symbol: Self.cleanSymbol($0.symbol), shares: $0.shares) }
            .filter { !$0.symbol.isEmpty }

        guard !cleanHoldings.isEmpty else {
            NSSound.beep()
            return
        }

        let refreshInterval = max(1, refreshField.doubleValue)
        let displayInterval = max(1, displayField.doubleValue)
        onSave?(AppConfig(holdings: cleanHoldings, refreshInterval: refreshInterval, scrollSpeed: 42, displayInterval: displayInterval))
        window?.orderOut(nil)
    }

    @objc private func cancel() {
        window?.orderOut(nil)
    }

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        return label
    }

    private func configureNumberField(_ field: NSTextField, placeholder: String) {
        field.placeholderString = placeholder
        field.alignment = .right
        field.formatter = NumberFormatter()
    }

    @objc private func addRow() {
        holdings.append(Holding(symbol: "", shares: 0))
        tableView.reloadData()
        let row = holdings.count - 1
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.editColumn(0, row: row, with: nil, select: true)
    }

    @objc private func removeSelectedRow() {
        let selectedRow = tableView.selectedRow
        guard selectedRow >= 0, selectedRow < holdings.count else {
            return
        }
        holdings.remove(at: selectedRow)
        if holdings.isEmpty {
            holdings.append(Holding(symbol: "", shares: 0))
        }
        tableView.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        holdings.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < holdings.count, let tableColumn else {
            return nil
        }

        let field = NSTextField()
        field.isBordered = false
        field.backgroundColor = .clear
        field.delegate = self
        field.target = self
        field.action = #selector(tableFieldChanged(_:))
        field.identifier = tableColumn.identifier
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)

        if tableColumn.identifier.rawValue == "shares" {
            field.alignment = .right
            field.stringValue = holdings[row].shares == floor(holdings[row].shares)
                ? String(format: "%.0f", holdings[row].shares)
                : String(format: "%.2f", holdings[row].shares)
        } else {
            field.stringValue = holdings[row].symbol
        }

        return field
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else {
            return
        }
        applyTableEdit(field)
    }

    @objc private func tableFieldChanged(_ sender: NSTextField) {
        applyTableEdit(sender)
    }

    private func applyTableEdit(_ field: NSTextField) {
        let row = tableView.row(for: field)
        guard row >= 0, row < holdings.count else {
            return
        }

        if field.identifier?.rawValue == "shares" {
            holdings[row].shares = max(0, field.doubleValue)
        } else {
            holdings[row].symbol = Self.cleanSymbol(field.stringValue)
        }
    }

    private static func cleanSymbol(_ symbol: String) -> String {
        symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

enum ConfigStore {
    static var userConfigURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("TouchBarStockTicker", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    static func load() -> AppConfig {
        if let url = userConfigURL, let config = read(url: url) {
            return config
        }

        if let url = Bundle.main.url(forResource: "config", withExtension: "json"),
           let config = read(url: url) {
            return config
        }

        return .fallback
    }

    static func save(_ config: AppConfig) throws {
        guard let url = userConfigURL else {
            return
        }

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: url, options: .atomic)
    }

    private static func read(url: URL) -> AppConfig? {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data),
              !config.symbols.isEmpty else {
            return nil
        }
        return config
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let quoteService = QuoteService()
    private let touchBarController = TickerTouchBarController()
    private let settingsWindowController = SettingsWindowController()
    private var statusItem: NSStatusItem?
    private var refreshTimer: Timer?
    private var config = AppConfig.fallback

    func applicationDidFinishLaunching(_ notification: Notification) {
        config = ConfigStore.load()
        setupStatusItem()
        touchBarController.tickerView.configure(displayInterval: config.displayInterval)
        touchBarController.tickerView.start()
        touchBarController.installSystemTrayItem()

        refreshQuotes()
        scheduleRefreshTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        touchBarController.uninstallSystemTrayItem()
        touchBarController.tickerView.stop()
    }

    private func refreshQuotes() {
        quoteService.fetch(holdings: config.holdings) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let segments):
                    self?.touchBarController.tickerView.update(segments: segments)
                case .failure(let error):
                    self?.touchBarController.tickerView.update(text: "Quote update failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = TickerTouchBarController.trayImage()
        item.button?.image?.isTemplate = true
        item.button?.toolTip = "Touch Bar Stock Ticker"

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Show Touch Bar Ticker", action: #selector(showTouchBarTicker), keyEquivalent: "t"))
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: config.refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshQuotes()
        }
    }

    @objc private func showTouchBarTicker() {
        touchBarController.presentFromMenu()
    }

    @objc private func showSettings() {
        settingsWindowController.show(config: config) { [weak self] newConfig in
            guard let self else {
                return
            }

            do {
                try ConfigStore.save(newConfig)
                self.config = newConfig
                self.touchBarController.tickerView.configure(displayInterval: newConfig.displayInterval)
                self.scheduleRefreshTimer()
                self.refreshQuotes()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    @objc private func refreshNow() {
        refreshQuotes()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
