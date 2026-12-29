<!-- SPECKIT START -->
For additional context about technologies to be used, project structure,
shell commands, and other important information, read the current plan
<!-- SPECKIT END -->
# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Tracko is an expense management application with:
- **`backend/`** — Spring Boot 3.2 REST API (Java 17), H2 dev / PostgreSQL prod
- **`frontend/`** — Flutter cross-platform mobile app
- **`cli/`** — Python CLI for API testing and database seeding

Read the guide for the part you change before you write code: `docs/steering/backend-conventions.md`, `docs/steering/ui-design-principles.md` (Flutter) or `docs/steering/cli-conventions.md`.

## Commands

### Backend (Spring Boot)

```bash
cd backend

# Run in dev mode (H2 database, default profile)
mvn spring-boot:run -P dev

# Build
mvn clean install -P dev

# Run all tests
mvn test

# Run a specific test class
mvn test -Dtest=TransactionIntegrationTest

# Run all integration tests
mvn test -Dtest="*IntegrationTest"

# Run a single test method
mvn test -Dtest="TransactionIntegrationTest#testCreateTransaction"
```

Dev H2 console available at `http://localhost:8080/h2-console` (URL: `jdbc:h2:file:./tracko-dev-db`).
Swagger UI available at `http://localhost:8080/swagger-ui.html`.

### Frontend (Flutter)

```bash
cd frontend

flutter pub get
flutter run

# Run Flutter tests
flutter test

# Check for dead code and mistakes. Has to stay free of warnings.
flutter analyze --no-fatal-infos

# Generate JSON serialization code
flutter pub run build_runner build --delete-conflicting-outputs
```

### Taskfile (Recommended for dev)

```bash
task start           # Start backend + Flutter
task start:backend   # Backend only
task start:flutter   # Flutter only (Chrome)
task stop            # Stop all services
task test            # Run all tests
task clean           # Clean build artifacts
```

### CLI

```bash
cd cli
python -m cli --help
python -m cli auth login --username user@example.com --password password
python seed_database.py   # Seed dev database with sample data
```

## Architecture

### Backend Layer Structure

```
controllers/        HTTP request handling, input validation, auth checks
services/           Business logic
  transactions/     Transaction subsystem (see below)
repositories/       Spring Data JPA repositories
entities/           JPA entities
dtos/               Response DTOs (read projection objects)
models/request/     Inbound request models
models/responses/   Outbound response models
configs/            Spring configuration (security, exception handling)
filters/            JWT auth filter, request logging
```

### Transaction Subsystem (Critical Architecture)

The transaction system has a deliberate read/write split:

- **`TransactionService`** — Read-only queries. All read paths go here.
- **`TransactionWriteService`** — Single write entry point. Acts as a facade that delegates to:
  - `CreditTransactionService` — income transactions
  - `DebitTransactionService` — expense transactions
  - `TransferService` — account-to-account transfers
  - `TransferConversionService` — currency conversion for transfers

**Transfer implementation**: Transfers are stored as two `Transaction` rows (DEBIT + CREDIT) both under a system-created `TRANSFER` category, linked via `linkedTransactionId`. The CREDIT leg has `isCountable=0` so it is excluded from budget/summary calculations. The frontend uses `transactionType=3` (TRANSFER) as a rendering hint — the backend stores only `DEBIT(1)` or `CREDIT(2)` in `TransactionEntryType`.

**Type distinction**:
- `TransactionDbType` (DB enum): `DEBIT(1)`, `CREDIT(2)` — stored in the database
- `TransactionType` (API enum): `DEBIT(1)`, `CREDIT(2)`, `TRANSFER(3)` — used in request/response
- `TransactionDbType.TRANSFER_RENDERING_VALUE = 3` is a virtual value for frontend rendering only
- `Transaction.getRenderedTransactionType()` returns 3 for the debit leg of a transfer

**Write flow**:
- All writes go through `TransactionWriteService`: `createUnifiedTransaction`, `updateTransaction` and `deleteUnifiedTransaction`. They handle regular transactions as well as transfers, and record the change in the history
- Do not use `TransactionWriteService.createTransaction` in new code. It turns a transfer into a plain expense, and skips the validation and the history. Only recurring transactions and older tests still call it
- `TransactionRequest` is the single inbound model for all transaction creates/updates
- `TransactionValidationService` handles ownership checks: `validateAccountOwnership`, `validateCategoryOwnership` — throws `AuthorizationException` on failure
- `AuthorizationException` and `UserNotLoggedInException` are handled globally by `GlobalExceptionHandler` returning 401 — no need for local try-catch in controllers
- Unauthenticated requests to protected endpoints are rejected by `JwtRequestFilter` with 401 before reaching controllers

**Update flow**:
- Convert transfer → regular: requires `categoryId` in the update payload; triggers when a TRANSFER transaction is updated with `transactionType = DEBIT` or `CREDIT`
- Convert regular → transfer: requires `toAccountId`; creates the second (CREDIT) leg and links both via `linkedTransactionId`
- Updating either leg of a transfer by ID will update both linked legs (date, amount, etc.)

### Budget System (ZBB)

Zero-based budgeting is implemented across:
- `BudgetMonth` entity — per-user per-month budget container
- `BudgetCategoryAllocation` entity — per-category allocations within a month
- `BudgetCalculationService` — computes actuals vs. allocations, handles rollover
- Rollover = sum of net totals from all months strictly before the current month

### Multi-Currency

- Each transaction stores `originalCurrency`, `originalAmount`, and `exchangeRate`
- The DB-computed column `amount` = `original_amount * exchange_rate` (base currency)
- `UserCurrency` tracks which currencies a user has configured
- `ExchangeRateService` fetches live rates

### Database Migrations

Liquibase manages schema via `backend/src/main/resources/db/changelog/db.changelog-master.yaml`. Dev profile uses H2 with `MODE=PostgreSQL`.

### Frontend Architecture

- **DI**: `get_it` service locator, configured in `frontend/lib/di/di.dart`
- **HTTP**: `dio` client wrapped in `ApiClient` service
- **API config**: `frontend/lib/config/api_config.dart` — base URL configurable at runtime (stored in `SharedPreferences`); Android emulator uses `10.0.2.2:8080`
- **Repositories**: One repository class per domain entity in `frontend/lib/repositories/`
- **State**: Page-level stateful widgets; no global state manager. Larger pages keep their state and logic in a `ChangeNotifier` in the page's own `controllers/` folder (e.g. `stats_page`, `smart_add_item`), and their parts in `components/`. Keep a `build` method under about 100 lines: move a part that has a name of its own into a widget there
- **Logs**: `AppLog` (`frontend/lib/Utils/AppLog.dart`), not `print`, which also writes in release builds

Use the shared widgets in `frontend/lib/component/` before you write a new one:

| For | Use |
|---|---|
| An amount of money | `AmountText` |
| A dropdown | `AppPillDropdown` (filter bars), `AppInlineDropdown` (inside a row), `AppFormDropdown` (forms), `AppBottomSheetPicker` |
| A page that loads first | `AsyncLoadState`, with `LoadErrorView` in `fallbackWidget` |
| A list of transactions | `SmartTransactionList` (loads by itself), `TransactionListWidget` (shows a given list), `TransactionTile` (one row) |
| A box in the card colour | `AppCard` |
| A circle with initials | `InitialsAvatar` |
| A list with nothing in it | `EmptyView`, or `NoAccountsView` |
| Picking a month | `showMonthPicker` |
| Picking a date range | `showCustomDateRangePicker` |
| A message to the user | `FlushDialog.flash`, with `ErrorUtil.message(e)` for an error |
| A dialog to edit something | `AccountDialog`, `CategoryDialog`, `ContactDialog` |

### Integration Tests

All integration tests extend `BaseIntegrationTest` (`backend/src/test/java/com/trako/integration/BaseIntegrationTest.java`), which:
- Uses `@SpringBootTest` + `@AutoConfigureMockMvc` + `@ActiveProfiles("test")`
- Uses `@Transactional` so each test rolls back automatically
- Provides helpers: `createUniqueUser()`, `generateBearerToken()`, `generateUniquePhone()`
- Uses `TestJwtSecurityConfig` to bypass real JWT secret configuration in tests

### Recurring Transaction Subsystem

- `RecurringTransactionService` handles creation, updates, deletion, and scheduled processing
- **Immediate processing on create**: `create()` calls `processSingleTransaction(saved)` directly (not via proxy) so backfill runs inside the same transaction — user sees generated transactions immediately
- **Catch-up loop**: `processSingleTransaction` loops `while (!nextRunDate.after(now))`, creating one transaction per missed period, each dated to its period. End-date check uses `.after()` (strictly after) — entry exactly on the end date is still created
- **Transaction isolation**: `processDueTransactions()` (scheduler) has no `@Transactional`; it calls `self.processSingleTransaction(rt)` via self-injection so each RT processes in its own `REQUIRES_NEW` transaction — one failure doesn't affect others
- **Self-injection pattern**: `@Autowired private RecurringTransactionService self` is required so `REQUIRES_NEW` is honoured through the Spring proxy. Direct intra-bean calls bypass the proxy
- **Transfer fallback**: `TRANSFER` type with `toAccountId == accountId` (or null) falls back to a regular DEBIT entry
- **Generated column**: `amount = original_amount * exchange_rate` is a DB-generated column (`insertable=false, updatable=false` in JPA), matching the `transactions` table pattern

### Key Config

- JWT secret: `application.properties` → `jwt.secret`
- Metrics: `/actuator/prometheus` on port 8081, without a login, so that port must stay private (see `docs/monitoring.md`)
- Dev DB: file-based H2 at `./tracko-dev-db` (relative to `backend/`)
- Profiles: `dev` (default, H2), `prod` (PostgreSQL — requires env vars `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`)

## Gotchas / Patterns

- **`TransactionType` enum deserialization**: Uses `@JsonValue` (returns int) and `@JsonCreator` (accepts int). Never send `"TRANSFER"` as a string in JSON — always use the enum constant which serializes to its int value (e.g. `TransactionType.TRANSFER` → `3`). String deserialization will fail with 400.
- **`@Valid` on partial update endpoints**: Do not put `@Valid @RequestBody` on update endpoints that accept a partial entity. Required field constraints on the entity will reject partial payloads before the service is called. Only use `@Valid` on create endpoints.
- **`REQUIRES_NEW` + `@Transactional` tests**: Methods with `REQUIRES_NEW` start an independent DB transaction that cannot see uncommitted test data. In integration tests, call the parent `@Transactional` method (e.g. `create()`) instead of the `REQUIRES_NEW` method directly, or save/flush explicitly before calling.
- **Month boundary arithmetic in tests**: `monthsAgo(N) + N monthly advances ≈ now` is not millisecond-precise. Use `assertTrue(count >= N)` for multi-period assertions, or use `yesterday` (1 day ago) when exactly 1 period must fire.
