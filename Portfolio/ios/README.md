# Portfolio for iPhone

A native SwiftUI version of the Android Portfolio app (iOS 16 or later). It uses the same data
format and price sources as Android, so a backup from either app restores on the other.

## What's in version 1.0

- **Dashboard:** card stack (all investments, each type, cash & deposits, other assets, loans, platforms) with today's change, invested amount and gain; performance chart (1M to All); today's movers.
- **Portfolio:** holdings by type or by platform; holding detail with price chart, stats, holdings on each platform and transactions.
- **Adding holdings:** stocks and ETFs on any exchange (Yahoo Finance), mutual funds (AMFI via mfapi.in), SBI Life ULIP funds (with an online Yahoo listing for NAVs), fixed and recurring deposits, PPF/EPF, gold, property and loans.
- **Markets:** indexes and your watchlist; add any index.
- **Refreshing prices:** pull down, or tap ↻ (its ring fills as prices arrive); also refreshes automatically when you open the app after 15 minutes.
- **Family and currency:** profiles for family members, each with their own currency (no conversion).
- **Privacy:** the eye button hides amounts; optional Face ID lock.
- **Backup:** restore from the Android app's "Share backup" text or its password-protected `.ppbk` file; share a backup back the same way.
- **Look:** light/dark theme, floating menu, and the same colours and logo as Android.
- **Credit:** "Developed by Dinesh Kumar" on the welcome and lock screens; More shows the installed version with what's new, and a Support & contact section (1.0.3).

## Not yet on iPhone (from Android)

Analytics (forecast and suggestions), alerts and notifications, CAS/broker statement import,
editing transactions and SIPs, web-page ULIP NAV links, the home-screen widget and the watch app.
SIP instalments added in the Android app come across in the backup, but iPhone doesn't add new
ones automatically yet.

## Install on your iPhone (free Apple ID)

1. On a Mac, install **Xcode** from the App Store (version 15 or later).
2. Download this repository (GitHub › Code › Download ZIP) and open `Portfolio/ios/Portfolio.xcodeproj`.
3. Xcode › Settings › Accounts: add your Apple ID.
4. Click the blue **Portfolio** project at the top left, select the **Portfolio** target, then open **Signing & Capabilities**:
   - **Team:** choose your name (Personal Team).
   - **Bundle Identifier:** change it to something unique, e.g. `com.yourname.portfolio`.
5. Connect the iPhone with a cable, unlock it and tap **Trust**. On the iPhone, turn on Settings › Privacy & Security › **Developer Mode** (the phone restarts).
6. At the top of Xcode, pick your iPhone as the run destination and press **Run** (⌘R).
7. The first time, the iPhone will refuse to open the app. Go to Settings › General › VPN & Device Management, tap your Apple ID, then **Trust**.

With a free Apple ID the app stops opening after **7 days**. Connect the phone and press Run again; your data stays.
A paid Apple Developer account ($99 a year) removes this limit and allows TestFlight.

## Move your data from Android

1. In the Android app: More › **Share backup**, then send it to yourself (email, WhatsApp or Notes) or save it to Google Drive or Files.
   You can also use the automatic `portfolio-backup.ppbk` file together with its password.
2. On the iPhone, either copy the backup text and use More › **Restore from clipboard**, or save the file to Files and use More › **Restore from a file**.

## Files

| File | What it does |
|---|---|
| `RootView.swift` | App entry, floating menu, welcome screen, Face ID lock |
| `DashboardView.swift` | Card stack, performance chart, today's movers, profile picker |
| `PortfolioView.swift` | Holdings grouped by type or platform |
| `DetailView.swift` | Holding detail, edit, and linking a ULIP fund to Yahoo Finance |
| `AddView.swift` | Add stocks, mutual funds, ULIP funds, deposits and other assets, and loans |
| `MarketsView.swift` | Indexes and watchlist |
| `MoreView.swift` | Name, theme, privacy, lock, currency per person, backup and restore |
| `Model.swift` | Holdings, transactions (FIFO), deposit and RD maths, dates |
| `Store.swift` | Saving and loading (Android-compatible JSON), family/currency filters, totals and history |
| `Net.swift` | Yahoo Finance and mfapi.in, and refreshing all prices |
| `Backup.swift` | Password-protected `.ppbk` backups (PBKDF2 + AES-GCM, the same as Android) |
| `Format.swift`, `Theme.swift`, `Components.swift`, `Settings.swift` | Money formatting, colours, shared views and preferences |
