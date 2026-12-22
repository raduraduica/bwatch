# bwatch

A bourse watcher application for mac.

BWatch is a macOS menu-bar app (Flutter) that tracks your stock portfolio and tells you when to buy or sell.

## Features

- **Portfolio** – your holdings with live prices from Yahoo Finance, gain per stock and in total, and a sell alert when a stock reaches the gain you set.
- **Import** – Revolut CSV statements, or screenshots of trades read by Claude; drop the file anywhere on the window.
- **Stocks I'm following** – stocks you watch without owning them, with a month chart and a buy alert when the price drops under your price.
- **Suggested by analysts** – large stocks rated Buy by Wall Street, ranked by the return to their 12-month price target.
- **Research** – search any stock or ETF to see its chart, key figures and analyst view, and get an AI analysis with recent news.
- **AI ideas** – Claude reviews your portfolio and today's market for buy, sell and hold ideas.
- **Menu bar** – total gain in the menu bar; the app keeps watching prices and sends notifications while the window is closed.

AI features need an Anthropic API key, entered in Settings. Nothing here is financial advice.

## Build

Needs Flutter and Xcode (macOS 12 or later, Apple silicon).

```sh
flutter pub get
flutter run -d macos             # run in debug
flutter test                     # unit and golden tests
tool/make_installer.sh           # release build packed into dist/BWatch-<version>.dmg
```

The app is ad-hoc signed and not notarized: on another Mac, right-click it and choose **Open** the first time.

## License

MIT, see [LICENSE](LICENSE).
