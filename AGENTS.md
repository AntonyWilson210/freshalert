# FreshAlert Project — Master Architecture & Rebuild Rules

## Critical Context Rules
- **NEVER read `products.json` or `products_fetched.json` in full** (67k+ tokens). Only inspect schemas (`head -n 30`) if needed. Note: `products.json` has a double-bracket `[[` syntax issue to fix when touching the seed script.
- **Work one step at a time.** Do not rewrite the whole app in one shot. Stop after each step and explain how to test it.
- **Keep existing Firestore paths working until Step 10** so the legacy HTML app and new Flutter app share live data during migration.

## Current System & Known Bugs to Fix
- **Legacy Web (`legacy_web/`):** `scanner_ai.html`, `billing.html`, `dashboard3.html`, `login2.html`, `signup.html`, `firestoretest.html` (active working version).
- **Flutter App (`app/`):** Currently only the default counter app—needs full build.
- **Bugs in legacy code (do not copy these into Flutter):**
  - OpenCV & ZXing barcode code is broken/leaking memory -> Use Flutter's official `camera` + `google_mlkit_barcode_scanning` image-stream pipeline instead (native portrait, no rotation hacks).
  - Expiry calculation wrongly adds `expiryDays` to `today` -> Use printed expiry date when available, falling back to `manufactureDate + expiryDays`.
  - Manual entries lack `createdAt` and items without expiry default to "today" -> Always set `createdAt` server timestamp and handle `null` expiry cleanly.
  - Billing doesn't reduce stock or allow scanning the same barcode twice -> Increment quantity on duplicate scans and decrement inventory stock in a Firestore transaction.
  - Profile document isn't created on signup -> Create `users/{uid}` document immediately upon registration.
  - Cloud Functions (`functions/index.js`) use ESM `import` in a CommonJS package, deprecated `functions.config()`, and lack CORS/auth checks -> Upgrade to Node 22+, Firebase Secrets, and verify `context.auth` / ID tokens.

## Target Layered Architecture (`app/lib/`)
```text
freshalert/
├── app/
│   ├── lib/
│   │   ├── main.dart
│   │   ├── models/         # Product, InventoryItem, Bill, Profile
│   │   ├── services/       # Firebase Auth, camera + ML Kit scanner, email API
│   │   ├── repositories/   # ONLY layer that knows Firestore paths
│   │   ├── state/          # ChangeNotifier + Provider (ScanState, InventoryState, BillingState)
│   │   ├── ui/             # auth, dashboard, scanner, billing, profile, widgets
│   │   └── utils/          # Single shared expiry calculator
│   └── test/
├── functions/              # Node 22+ Cloud Functions
├── tools/seed/             # seedProducts_full.cjs + products.json
├── legacy_web/             # Old HTML files kept working until Step 10
├── firestore.rules
└── firebase.json
