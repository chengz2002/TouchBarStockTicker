# TouchBarStockTicker

A tiny native macOS app that scrolls your watchlist quotes on the Touch Bar.

## Requirements

- A Mac with a Touch Bar
- macOS with Swift/AppKit available
- Internet access for quote updates

## Configure

Use the menu bar stock icon and choose `Settings...` to edit your watchlist.
The app saves your personal settings to:

```text
~/Library/Application Support/TouchBarStockTicker/config.json
```

`config.json` in this project is only the default config copied into the app:

```json
{
  "holdings": [
    { "symbol": "600519", "shares": 100 },
    { "symbol": "300454", "shares": 100 }
  ],
  "refreshInterval": 20,
  "scrollSpeed": 42,
  "displayInterval": 3
}
```

`refreshInterval` is measured in seconds. The settings window accepts values as
low as `1`, but very frequent refreshes may be rate-limited by the quote source.
`displayInterval` controls how many seconds each stock line stays visible before
switching to the next one.

Stock code examples:

- Shanghai A-shares: `600519`
- Shenzhen A-shares: `000001`, `300454`
- Prefixed forms still work: `sh600519`, `sz000001`, `600519.SS`, `000001.SZ`

## Build And Run

```sh
./build.sh
open build/TouchBarStockTicker.app
```

The app runs as a menu bar utility and does not keep a main window open. It adds
a small stock icon to the right side of the Touch Bar Control Strip. Click that
Touch Bar icon, or choose `Show Touch Bar Ticker` from the menu bar icon, to show
the scrolling ticker while you are using other apps.

Rising symbols are shown in red, falling symbols are shown in green. The Touch
Bar keeps total intraday P/L fixed on the left and cycles through three stock
lines at a time on the right. Total intraday P/L is based on
`price change x shares`.

This global Touch Bar mode follows the same general approach as LyricsX and uses
macOS private Touch Bar APIs. It is intended for personal use, may break after a
macOS update, and is not suitable for Mac App Store distribution.
