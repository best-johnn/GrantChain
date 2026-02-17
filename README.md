# GrantChain

GrantChain is a decentralized grant platform built on the Stacks blockchain using the Clarity smart contract language. It provides a trustless, transparent mechanism for administering funding rounds, collecting and scoring grant applications from the community, and distributing funds to recipients in batches — all enforced on-chain without intermediaries.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Project Structure](#project-structure)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Admin: Reviewer Management](#admin-reviewer-management)
  - [Admin: Round Management](#admin-round-management)
  - [Admin: Batched Grant Distribution](#admin-batched-grant-distribution)
  - [Admin: Reclaim Undistributed Funds](#admin-reclaim-undistributed-funds)
  - [Applicant: Submit Application](#applicant-submit-application)
  - [Reviewer: Score Application](#reviewer-score-application)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Round Lifecycle](#round-lifecycle)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **On-chain funding rounds** — The contract owner creates named funding rounds and locks STX directly into the contract at creation time, ensuring funds are available before any applications are accepted.
- **Per-round application cap via max-grant** — Each round enforces a maximum grant size, preventing any single applicant from claiming a disproportionate share of the pool.
- **One application per applicant per round** — A reverse index prevents duplicate submissions, enforced at the contract level with no off-chain coordination required.
- **Permissioned reviewer registry** — The owner designates trusted reviewers on-chain. Only active reviewers may score applications.
- **Scored applications (1–100)** — Reviewers assign integer scores in the range of 1 to 100. Each reviewer may score a given application only once. Cumulative totals and score counts are stored for average computation.
- **Average score computation** — A read-only function derives the average score for any application directly from on-chain data.
- **Batched distribution** — Grants are distributed to up to 20 applicants in a single transaction using a fold-based batch mechanism, reducing the number of transactions required to pay out a round.
- **Round status lifecycle** — Rounds move through three explicit states: OPEN, CLOSED, and FINALIZED. State transitions are enforced by the contract and are irreversible.
- **Reclaim of unspent funds** — After a round is finalized, the owner can reclaim any STX that was not distributed (e.g., due to applications receiving no scores or funds running out mid-batch).
- **Idempotent distribution** — The `distributed` flag on each application ensures that no application is paid twice even if it appears in multiple batch calls.

---

## Technical Specifications

| Property              | Value                                      |
|-----------------------|--------------------------------------------|
| Blockchain            | Stacks                                     |
| Smart contract language | Clarity 3                               |
| Native token          | STX (micro-STX units)                      |
| Clarity version       | 3                                          |
| Epoch                 | Latest                                     |
| Max batch size        | 20 applications per `distribute-batch` call |
| Score range           | 1 – 100 (inclusive)                        |
| Max round name length | 64 ASCII characters                        |
| Max application title | 64 ASCII characters                        |
| Max application description | 256 ASCII characters               |
| Access control model  | Owner-only admin functions; open applicant submission; permissioned reviewer scoring |
| Test framework        | Vitest with `vitest-environment-clarinet`  |
| Clarinet SDK          | `@hirosystems/clarinet-sdk` v3.6+          |

---

## Project Structure

```
GrantChain/
├── README.md
├── .gitignore
└── GrantChain_contract/
    ├── Clarinet.toml                  # Project configuration
    ├── package.json                   # Node dependencies for testing
    ├── vitest.config.js               # Vitest configuration
    ├── tsconfig.json                  # TypeScript configuration
    ├── contracts/
    │   └── GrantChain.clar            # Main smart contract
    ├── tests/
    │   └── GrantChain.test.ts         # Test suite
    └── settings/
        ├── Devnet.toml                # Local development network settings
        ├── Testnet.toml               # Stacks testnet settings
        └── Mainnet.toml               # Stacks mainnet settings
```

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) v18 or higher
- [Clarinet](https://docs.hiro.so/clarinet/getting-started) v2 or higher

Install Clarinet via the official installer or Homebrew:

```bash
# macOS via Homebrew
brew install clarinet

# or using the Hiro installer script
curl -L https://install.hiro.so/clarinet | sh
```

### Clone the repository

```bash
git clone https://github.com/your-org/GrantChain.git
cd GrantChain/GrantChain_contract
```

### Install Node dependencies (for testing)

```bash
npm install
```

### Verify the contract

```bash
clarinet check
```

A successful check will produce no errors or warnings.

---

## Usage Examples

All examples use the Clarinet console (`clarinet console`) or the Clarinet JS SDK in tests. STX amounts are expressed in micro-STX (1 STX = 1,000,000 micro-STX).

### 1. Create a funding round

The contract owner creates a round named "Q1 2026 Grants" with a total pool of 10,000 STX and a maximum individual grant of 2,000 STX. The funds are transferred from the owner's wallet to the contract at this point.

```clarity
(contract-call? .GrantChain create-round
  "Q1 2026 Grants"
  u10000000000
  u2000000000)
;; Returns: (ok u1)  -- round-id 1 was created
```

### 2. Add a reviewer

```clarity
(contract-call? .GrantChain add-reviewer 'ST1REVIEWER000000000000000000000000000000)
;; Returns: (ok true)
```

### 3. Submit a grant application

Any principal may submit one application per round while the round is OPEN.

```clarity
(contract-call? .GrantChain submit-application
  u1
  "Open Source Tooling"
  "Building developer tooling to improve Stacks DX."
  u500000000)
;; Returns: (ok u1)  -- app-id 1 was assigned
```

### 4. Score an application

A registered reviewer scores application 1 with a score of 85.

```clarity
(contract-call? .GrantChain score-application u1 u85)
;; Returns: (ok true)
```

### 5. Close the round

Once the submission period ends, the owner closes the round to halt new applications.

```clarity
(contract-call? .GrantChain close-round u1)
;; Returns: (ok true)
```

### 6. Distribute grants in a batch

The owner supplies a list of up to 20 application IDs. Each eligible application receives its requested amount (capped by `max-grant` and available remaining funds). The round is moved to FINALIZED status.

```clarity
(contract-call? .GrantChain distribute-batch u1 (list u1 u2 u3))
;; Returns: (ok u<remaining-funds>)
```

### 7. Reclaim unspent funds

After finalization, the owner retrieves any STX that was not distributed.

```clarity
(contract-call? .GrantChain reclaim-funds u1)
;; Returns: (ok u<amount-reclaimed>)
```

### 8. Query round details

```clarity
(contract-call? .GrantChain get-round u1)
;; Returns: (some { name: "Q1 2026 Grants", total-funds: u10000000000, ... })
```

### 9. Query average score for an application

```clarity
(contract-call? .GrantChain get-average-score u1)
;; Returns: u85
```

---

## Contract Functions

### Admin: Reviewer Management

#### `add-reviewer`

Registers a principal as an active reviewer. Only the contract owner may call this function.

```clarity
(define-public (add-reviewer (reviewer principal)) ...)
```

| Parameter  | Type      | Description                        |
|------------|-----------|------------------------------------|
| `reviewer` | principal | The Stacks address to register     |

Returns `(ok true)` on success. Errors: `ERR-NOT-AUTHORIZED`.

---

#### `remove-reviewer`

Deactivates a previously registered reviewer. The reviewer record is retained but flagged as inactive. Only the contract owner may call this function.

```clarity
(define-public (remove-reviewer (reviewer principal)) ...)
```

| Parameter  | Type      | Description                            |
|------------|-----------|-----------------------------------------|
| `reviewer` | principal | The Stacks address to deactivate        |

Returns `(ok true)` on success. Errors: `ERR-NOT-AUTHORIZED`.

---

### Admin: Round Management

#### `create-round`

Creates a new funding round and transfers `total-funds` STX from the caller to the contract. The round is immediately placed in OPEN status. Only the contract owner may call this function.

```clarity
(define-public (create-round
    (name        (string-ascii 64))
    (total-funds uint)
    (max-grant   uint)) ...)
```

| Parameter     | Type              | Description                                                    |
|---------------|-------------------|----------------------------------------------------------------|
| `name`        | string-ascii (64) | Human-readable label for the round                             |
| `total-funds` | uint              | Total STX pool in micro-STX; transferred to contract on call   |
| `max-grant`   | uint              | Maximum amount any single application may receive              |

Constraints: `total-funds > 0`, `max-grant > 0`, `max-grant <= total-funds`.

Returns `(ok <round-id>)`. Errors: `ERR-NOT-AUTHORIZED`, `ERR-INVALID-PARAMS`.

---

#### `close-round`

Transitions a round from OPEN to CLOSED, halting new application submissions. Scoring may continue after closing. Only the contract owner may call this function.

```clarity
(define-public (close-round (round-id uint)) ...)
```

| Parameter  | Type | Description                          |
|------------|------|--------------------------------------|
| `round-id` | uint | The identifier of the round to close |

Returns `(ok true)`. Errors: `ERR-NOT-AUTHORIZED`, `ERR-ROUND-NOT-FOUND`, `ERR-ROUND-NOT-OPEN`.

---

### Admin: Batched Grant Distribution

#### `distribute-batch`

Distributes STX grants to a list of up to 20 application IDs in a single transaction. The round must be in CLOSED status. After this call the round is moved to FINALIZED status regardless of how many applications were processed.

For each application in the list:
- Applications already marked as `distributed` are skipped.
- Applications with a `score-count` of zero (unscored) are skipped.
- The award is the lesser of `requested-amount` and `max-grant`, further capped by the current `remaining-funds`.
- On a successful transfer the application is marked `distributed: true`.

Only the contract owner may call this function.

```clarity
(define-public (distribute-batch (round-id uint) (app-ids (list 20 uint))) ...)
```

| Parameter  | Type            | Description                                           |
|------------|-----------------|-------------------------------------------------------|
| `round-id` | uint            | The identifier of the round to finalize               |
| `app-ids`  | list (max 20) of uint | Ordered list of application IDs to pay out    |

Returns `(ok <remaining-funds>)` — the amount of STX left in the round after distribution. Errors: `ERR-NOT-AUTHORIZED`, `ERR-ROUND-NOT-FOUND`, `ERR-ROUND-NOT-CLOSED`.

---

### Admin: Reclaim Undistributed Funds

#### `reclaim-funds`

Transfers any remaining STX in a FINALIZED round back to the contract owner. Useful when some applications were unscored, the batch list was incomplete, or funds ran out before all eligible applications were paid.

```clarity
(define-public (reclaim-funds (round-id uint)) ...)
```

| Parameter  | Type | Description                                         |
|------------|------|-----------------------------------------------------|
| `round-id` | uint | The identifier of the finalized round to reclaim from |

Returns `(ok <amount-reclaimed>)`. Errors: `ERR-NOT-AUTHORIZED`, `ERR-ROUND-NOT-FOUND`, `ERR-ROUND-NOT-CLOSED` (used for finalized check), `ERR-INSUFFICIENT-FUNDS`.

---

### Applicant: Submit Application

#### `submit-application`

Allows any principal to submit a grant application to an OPEN round. Each principal may submit at most one application per round.

```clarity
(define-public (submit-application
    (round-id         uint)
    (title            (string-ascii 64))
    (description      (string-ascii 256))
    (requested-amount uint)) ...)
```

| Parameter          | Type               | Description                                                    |
|--------------------|--------------------|----------------------------------------------------------------|
| `round-id`         | uint               | The round to apply to                                          |
| `title`            | string-ascii (64)  | Short descriptive title for the project                        |
| `description`      | string-ascii (256) | Extended description of the proposed work                      |
| `requested-amount` | uint               | Requested grant in micro-STX; must be > 0 and <= `max-grant`  |

Returns `(ok <app-id>)`. Errors: `ERR-ROUND-NOT-FOUND`, `ERR-ROUND-NOT-OPEN`, `ERR-ALREADY-APPLIED`, `ERR-INVALID-PARAMS`.

---

### Reviewer: Score Application

#### `score-application`

Assigns a score between 1 and 100 (inclusive) to an application. The reviewer must be active in the reviewer registry. Scoring is permitted while the round is OPEN or CLOSED, but not after FINALIZED. Each reviewer may score a given application only once.

```clarity
(define-public (score-application (app-id uint) (score uint)) ...)
```

| Parameter | Type | Description                                        |
|-----------|------|----------------------------------------------------|
| `app-id`  | uint | The application to score                           |
| `score`   | uint | Integer score in range [1, 100]                    |

Returns `(ok true)`. Errors: `ERR-APPLICATION-NOT-FOUND`, `ERR-ROUND-NOT-FOUND`, `ERR-NOT-A-REVIEWER`, `ERR-ROUND-ALREADY-FINALIZED`, `ERR-INVALID-SCORE`, `ERR-ALREADY-SCORED`.

---

### Read-Only Functions

#### `get-round`

Returns the full data tuple for a round, or `none` if the round does not exist.

```clarity
(define-read-only (get-round (round-id uint)) ...)
```

Returned fields: `name`, `total-funds`, `remaining-funds`, `status`, `max-grant`, `app-count`, `creator`.

---

#### `get-application`

Returns the full data tuple for an application, or `none` if it does not exist.

```clarity
(define-read-only (get-application (app-id uint)) ...)
```

Returned fields: `round-id`, `applicant`, `title`, `description`, `requested-amount`, `total-score`, `score-count`, `distributed`.

---

#### `get-application-id-by-applicant`

Looks up the application ID submitted by a specific principal within a specific round.

```clarity
(define-read-only (get-application-id-by-applicant
    (round-id  uint)
    (applicant principal)) ...)
```

Returns `(some { app-id: uint })` or `none`.

---

#### `get-round-application-at`

Returns the application ID stored at a given index position in a round's ordered application list.

```clarity
(define-read-only (get-round-application-at (round-id uint) (index uint)) ...)
```

Returns `(some { app-id: uint })` or `none`. Use `app-count` from `get-round` to determine the valid index range `[0, app-count - 1]`.

---

#### `get-reviewer-score`

Returns the score a specific reviewer submitted for a specific application.

```clarity
(define-read-only (get-reviewer-score (app-id uint) (reviewer principal)) ...)
```

Returns `(some { score: uint })` or `none` if the reviewer has not scored the application.

---

#### `get-average-score`

Computes the integer average score for an application. Returns `u0` if the application has not been scored by anyone.

```clarity
(define-read-only (get-average-score (app-id uint)) ...)
```

Returns `uint`.

---

#### `is-reviewer`

Returns `true` if the given principal is registered as an active reviewer.

```clarity
(define-read-only (is-reviewer (addr principal)) ...)
```

Returns `bool`.

---

#### `get-next-round-id`

Returns the next round ID that will be assigned, which is also the total number of rounds created plus one.

```clarity
(define-read-only (get-next-round-id)) ...)
```

Returns `uint`.

---

#### `get-next-application-id`

Returns the next application ID that will be assigned.

```clarity
(define-read-only (get-next-application-id)) ...)
```

Returns `uint`.

---

## Error Codes

| Constant                      | Code   | Meaning                                                                 |
|-------------------------------|--------|-------------------------------------------------------------------------|
| `ERR-NOT-AUTHORIZED`          | u100   | Caller is not the contract owner                                        |
| `ERR-ROUND-NOT-FOUND`         | u101   | No round exists for the given round-id                                  |
| `ERR-ROUND-NOT-OPEN`          | u102   | Operation requires the round to be in OPEN status                       |
| `ERR-APPLICATION-NOT-FOUND`   | u104   | No application exists for the given app-id                              |
| `ERR-ALREADY-APPLIED`         | u105   | The caller has already submitted an application in this round           |
| `ERR-ALREADY-SCORED`          | u106   | The reviewer has already scored this application                        |
| `ERR-ROUND-NOT-CLOSED`        | u107   | Operation requires the round to be in CLOSED (or FINALIZED) status      |
| `ERR-ROUND-ALREADY-FINALIZED` | u108   | Operation is not permitted once the round has been finalized            |
| `ERR-INSUFFICIENT-FUNDS`      | u109   | Remaining funds are zero; nothing to reclaim                            |
| `ERR-INVALID-SCORE`           | u110   | Score is outside the permitted range of 1–100                           |
| `ERR-NOT-A-REVIEWER`          | u111   | Caller is not registered as an active reviewer                          |
| `ERR-INVALID-PARAMS`          | u114   | One or more input parameters failed validation                          |

---

## Round Lifecycle

A round progresses through three states. Each transition is irreversible.

```
create-round
     |
     v
  [OPEN]  <-- applications accepted; scoring permitted
     |
  close-round
     |
     v
 [CLOSED]  <-- no new applications; scoring still permitted
     |
  distribute-batch
     |
     v
[FINALIZED]  <-- grants paid; owner may reclaim remaining funds
```

Scoring is permitted in both OPEN and CLOSED states, giving reviewers time to evaluate applications after the submission window ends. Once a round is FINALIZED no further mutations are possible except reclaiming leftover funds.

---

## Deployment Guide

### Local development (Devnet)

Start a local Stacks node via Clarinet:

```bash
cd GrantChain_contract
clarinet integrate
```

This spins up a local Devnet with funded test wallets. Use the Clarinet console to interact with the contract:

```bash
clarinet console
```

### Run tests

```bash
npm test
```

To run tests with coverage and cost reports:

```bash
npm run test:report
```

To run tests in watch mode (re-runs on file changes):

```bash
npm run test:watch
```

### Deploy to Testnet

1. Configure your deployer wallet in `settings/Testnet.toml`.
2. Ensure the wallet holds enough STX for deployment fees.
3. Deploy using Clarinet:

```bash
clarinet deployments apply --testnet
```

You can also deploy through the [Hiro Platform](https://platform.hiro.so/) or broadcast a signed deployment transaction using the Stacks CLI.

### Deploy to Mainnet

1. Configure your deployer wallet in `settings/Mainnet.toml`.
2. Audit the contract thoroughly before mainnet deployment (see Security Notes).
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

The contract owner is set to `tx-sender` at deployment time. Use a hardware wallet or multisig wallet for the deployer address on mainnet.

---

## Security Notes

### Contract ownership is immutable

The `CONTRACT-OWNER` constant is set once at deployment to `tx-sender`. There is no ownership transfer mechanism. If the deployment key is lost or compromised, admin functions (`create-round`, `close-round`, `distribute-batch`, `reclaim-funds`, `add-reviewer`, `remove-reviewer`) become inaccessible or exploitable respectively. Use a secure, well-backed key for deployment.

### Funds are locked at round creation

Calling `create-round` immediately transfers `total-funds` STX from the owner to the contract. There is no way to withdraw these funds until the round is finalized and `reclaim-funds` is called. Ensure the correct amount is specified before creating a round.

### Batched distribution ordering

`distribute-batch` processes applications in the order provided by the caller. Applications with lower IDs are not automatically prioritized. High-scoring applications should be explicitly placed earlier in the `app-ids` list to ensure they are funded before the pool is exhausted. There is no on-chain sorting; ranking must be done off-chain before constructing the batch call.

### Unscored applications are skipped

Applications that have received zero scores are not paid out during distribution. Reviewers should score all applications before the owner calls `distribute-batch`, or unscored applicants will be passed over and funds may be reclaimed by the owner.

### Single application per address per round

Applicants cannot update or withdraw a submitted application. The title, description, and requested amount are fixed at submission time.

### Score averaging uses integer division

Average score computation (`get-average-score`) uses integer division, truncating any fractional remainder. This is consistent with Clarity's arithmetic model and should be accounted for when ranking applications off-chain.

### No reentrancy risk

Clarity does not permit recursive contract calls or dynamic dispatch patterns that would enable traditional reentrancy. The `distribute-one` private function updates state (`distributed: true`) before executing the STX transfer via `as-contract`, following a checks-effects-interactions ordering appropriate for Clarity.

### Reviewer key compromise

A compromised reviewer key can submit fraudulent scores. The contract owner should monitor reviewer behavior and call `remove-reviewer` promptly if a reviewer key is suspected to be compromised. Previously submitted scores from a deactivated reviewer are not retroactively removed from application totals.

### Static analysis

The project is configured with Clarinet's `check_checker` pass. Before deployment, run `clarinet check` to verify there are no taint or type errors. Consider enabling stricter `check_checker` settings (`strict = true`, `trusted_sender = false`) during audit.
