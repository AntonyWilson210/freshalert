# 10-Step Flutter Rebuild Plan (Layered Architecture)

1. **Project Scaffolding & Configuration**: Initialize Flutter project with Firebase Core, Auth, and Firestore packages, setting up environment configs and clean folder structure (`models`, `services`, `repositories`, `state`, `ui`, `utils`).
2. **Data Models & Serialization**: Implement robust Dart immutable data models with JSON serialization for Products, User profiles, Inventory Items, and Billing transactions.
3. **Firebase Services Layer**: Build core service wrappers for Firebase Authentication, Firestore database operations, and local storage caching.
4. **Repositories Layer**: Implement repository abstractions separating data fetching and caching logic from services and UI state.
5. **State Management**: Set up state management (Riverpod/Provider/Bloc) handling authentication state, product catalog streams, and user inventory state.
6. **Authentication & Onboarding UI**: Build clean login, signup, and splash screens with validation and error handling.
7. **Product Catalog & Scanner UI**: Develop barcode scanner integration and product catalog browsing/search UI.
8. **Inventory & Billing UI**: Build user item management, expiry tracking dashboard, and billing/checkout workflow screens.
9. **Security & Validation**: Enforce Firestore security rules, client-side input validation, and secure error handling.
10. **Testing & Deployment**: Write unit and widget tests, verify offline persistence, and prepare production builds for web/mobile.

---

## CRITICAL RULE
- **Never read the full `products.json` file.** Due to its large size (~8,800+ records), always inspect or query via pagination or read a maximum of the first 30 lines when debugging.
