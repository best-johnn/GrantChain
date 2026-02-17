;; title: GrantChain
;; version: 1.0.0
;; summary: Decentralized grant platform with application scoring and batched distribution mechanics
;; description: Allows an admin to create funding rounds, applicants to submit grant applications,
;;              reviewers to score applications, and an admin to finalize and distribute grants in batches.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-ROUND-NOT-FOUND         (err u101))
(define-constant ERR-ROUND-NOT-OPEN          (err u102))
(define-constant ERR-APPLICATION-NOT-FOUND   (err u104))
(define-constant ERR-ALREADY-APPLIED         (err u105))
(define-constant ERR-ALREADY-SCORED          (err u106))
(define-constant ERR-ROUND-NOT-CLOSED        (err u107))
(define-constant ERR-ROUND-ALREADY-FINALIZED (err u108))
(define-constant ERR-INSUFFICIENT-FUNDS      (err u109))
(define-constant ERR-INVALID-SCORE           (err u110))
(define-constant ERR-NOT-A-REVIEWER          (err u111))
(define-constant ERR-INVALID-PARAMS          (err u114))

;; Round status values
(define-constant STATUS-OPEN      u1)
(define-constant STATUS-CLOSED    u2)
(define-constant STATUS-FINALIZED u3)

;; Score range: 1 - 100
(define-constant MIN-SCORE u1)
(define-constant MAX-SCORE u100)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var next-round-id       uint u1)
(define-data-var next-application-id uint u1)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Funding rounds
(define-map rounds
  { round-id: uint }
  {
    name:            (string-ascii 64),
    total-funds:     uint,
    remaining-funds: uint,
    status:          uint,
    max-grant:       uint,
    app-count:       uint,
    creator:         principal
  }
)

;; Grant applications
(define-map applications
  { app-id: uint }
  {
    round-id:         uint,
    applicant:        principal,
    title:            (string-ascii 64),
    description:      (string-ascii 256),
    requested-amount: uint,
    total-score:      uint,
    score-count:      uint,
    distributed:      bool
  }
)

;; Reverse index: (round-id, applicant) -> app-id
(define-map applicant-round-index
  { round-id: uint, applicant: principal }
  { app-id: uint }
)

;; Reviewer registry
(define-map reviewers
  { reviewer: principal }
  { active: bool }
)

;; Track whether a reviewer has scored a specific application
(define-map reviewer-scores
  { app-id: uint, reviewer: principal }
  { score: uint }
)

;; Round ordered application list: (round-id, index) -> app-id
(define-map round-application-ids
  { round-id: uint, index: uint }
  { app-id: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-active-reviewer (addr principal))
  (default-to false (get active (map-get? reviewers { reviewer: addr })))
)

(define-private (get-round-or-err (round-id uint))
  (match (map-get? rounds { round-id: round-id })
    round (ok round)
    ERR-ROUND-NOT-FOUND
  )
)

(define-private (get-application-or-err (app-id uint))
  (match (map-get? applications { app-id: app-id })
    app (ok app)
    ERR-APPLICATION-NOT-FOUND
  )
)

;; Distribute STX to a single applicant and mark their application as paid.
;; Returns updated remaining funds.
(define-private (distribute-one
    (app-id    uint)
    (max-grant uint)
    (remaining uint))
  (match (map-get? applications { app-id: app-id })
    app
      (if (or (get distributed app) (is-eq (get score-count app) u0))
        remaining
        (let (
          (award  (if (< (get requested-amount app) max-grant)
                    (get requested-amount app)
                    max-grant))
          (actual (if (<= award remaining) award remaining))
        )
          (if (is-eq actual u0)
            remaining
            (begin
              (map-set applications { app-id: app-id }
                (merge app { distributed: true }))
              (unwrap-panic
                (as-contract (stx-transfer? actual tx-sender (get applicant app))))
              (- remaining actual)
            )
          )
        )
      )
    remaining
  )
)

;; Fold step used inside distribute-batch
(define-private (distribute-batch-step
    (app-id uint)
    (acc    { round-id: uint, max-grant: uint, remaining: uint }))
  (merge acc
    { remaining: (distribute-one app-id (get max-grant acc) (get remaining acc)) })
)

;; ============================================================
;; ADMIN: REVIEWER MANAGEMENT
;; ============================================================

;; Add an active reviewer (owner only)
(define-public (add-reviewer (reviewer principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (map-set reviewers { reviewer: reviewer } { active: true })
    (ok true)
  )
)

;; Deactivate a reviewer (owner only)
(define-public (remove-reviewer (reviewer principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (map-set reviewers { reviewer: reviewer } { active: false })
    (ok true)
  )
)

;; ============================================================
;; ADMIN: ROUND MANAGEMENT
;; ============================================================

;; Create a new funding round. Caller transfers total-funds STX to the contract.
(define-public (create-round
    (name        (string-ascii 64))
    (total-funds uint)
    (max-grant   uint))
  (let (
    (round-id (var-get next-round-id))
  )
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (> total-funds u0)
                   (> max-grant u0)
                   (<= max-grant total-funds))
              ERR-INVALID-PARAMS)
    (try! (stx-transfer? total-funds tx-sender (as-contract tx-sender)))
    (map-set rounds { round-id: round-id }
      {
        name:            name,
        total-funds:     total-funds,
        remaining-funds: total-funds,
        status:          STATUS-OPEN,
        max-grant:       max-grant,
        app-count:       u0,
        creator:         tx-sender
      }
    )
    (var-set next-round-id (+ round-id u1))
    (ok round-id)
  )
)

;; Close a round so no new applications can be submitted.
(define-public (close-round (round-id uint))
  (let (
    (round (try! (get-round-or-err round-id)))
  )
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status round) STATUS-OPEN) ERR-ROUND-NOT-OPEN)
    (map-set rounds { round-id: round-id }
      (merge round { status: STATUS-CLOSED }))
    (ok true)
  )
)

;; ============================================================
;; APPLICANT: SUBMIT APPLICATION
;; ============================================================

(define-public (submit-application
    (round-id         uint)
    (title            (string-ascii 64))
    (description      (string-ascii 256))
    (requested-amount uint))
  (let (
    (round  (try! (get-round-or-err round-id)))
    (app-id (var-get next-application-id))
  )
    (asserts! (is-eq (get status round) STATUS-OPEN) ERR-ROUND-NOT-OPEN)
    (asserts! (is-none (map-get? applicant-round-index
                         { round-id: round-id, applicant: tx-sender }))
              ERR-ALREADY-APPLIED)
    (asserts! (and (> requested-amount u0)
                   (<= requested-amount (get max-grant round)))
              ERR-INVALID-PARAMS)
    (map-set applications { app-id: app-id }
      {
        round-id:         round-id,
        applicant:        tx-sender,
        title:            title,
        description:      description,
        requested-amount: requested-amount,
        total-score:      u0,
        score-count:      u0,
        distributed:      false
      }
    )
    (map-set applicant-round-index
      { round-id: round-id, applicant: tx-sender }
      { app-id: app-id })
    (let ((current-count (get app-count round)))
      (map-set round-application-ids
        { round-id: round-id, index: current-count }
        { app-id: app-id })
      (map-set rounds { round-id: round-id }
        (merge round { app-count: (+ current-count u1) }))
    )
    (var-set next-application-id (+ app-id u1))
    (ok app-id)
  )
)

;; ============================================================
;; REVIEWER: SCORE APPLICATION
;; ============================================================

;; Score an application 1-100. Allowed while the round is open or closed.
(define-public (score-application (app-id uint) (score uint))
  (let (
    (app   (try! (get-application-or-err app-id)))
    (round (try! (get-round-or-err (get round-id app))))
  )
    (asserts! (is-active-reviewer tx-sender) ERR-NOT-A-REVIEWER)
    (asserts! (not (is-eq (get status round) STATUS-FINALIZED))
              ERR-ROUND-ALREADY-FINALIZED)
    (asserts! (and (>= score MIN-SCORE) (<= score MAX-SCORE)) ERR-INVALID-SCORE)
    (asserts! (is-none (map-get? reviewer-scores
                         { app-id: app-id, reviewer: tx-sender }))
              ERR-ALREADY-SCORED)
    (map-set reviewer-scores
      { app-id: app-id, reviewer: tx-sender }
      { score: score })
    (map-set applications { app-id: app-id }
      (merge app {
        total-score: (+ (get total-score app) score),
        score-count: (+ (get score-count app) u1)
      }))
    (ok true)
  )
)

;; ============================================================
;; ADMIN: BATCHED GRANT DISTRIBUTION
;; ============================================================

;; Distribute grants to up to 20 applications in one transaction.
;; Round must be in CLOSED status; it is moved to FINALIZED after this call.
(define-public (distribute-batch (round-id uint) (app-ids (list 20 uint)))
  (let (
    (round (try! (get-round-or-err round-id)))
  )
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status round) STATUS-CLOSED) ERR-ROUND-NOT-CLOSED)
    (let (
      (result
        (fold distribute-batch-step
              app-ids
              { round-id:  round-id,
                max-grant: (get max-grant round),
                remaining: (get remaining-funds round) }))
    )
      (map-set rounds { round-id: round-id }
        (merge round {
          remaining-funds: (get remaining result),
          status:          STATUS-FINALIZED
        }))
      (ok (get remaining result))
    )
  )
)

;; ============================================================
;; ADMIN: RECLAIM UNDISTRIBUTED FUNDS
;; ============================================================

;; After a round is finalized the owner may reclaim any remaining STX.
(define-public (reclaim-funds (round-id uint))
  (let (
    (round (try! (get-round-or-err round-id)))
  )
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status round) STATUS-FINALIZED) ERR-ROUND-NOT-CLOSED)
    (let ((leftover (get remaining-funds round)))
      (asserts! (> leftover u0) ERR-INSUFFICIENT-FUNDS)
      (try! (as-contract (stx-transfer? leftover tx-sender CONTRACT-OWNER)))
      (map-set rounds { round-id: round-id }
        (merge round { remaining-funds: u0 }))
      (ok leftover)
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get full round details
(define-read-only (get-round (round-id uint))
  (map-get? rounds { round-id: round-id })
)

;; Get full application details
(define-read-only (get-application (app-id uint))
  (map-get? applications { app-id: app-id })
)

;; Look up the application ID for an applicant within a round
(define-read-only (get-application-id-by-applicant
    (round-id  uint)
    (applicant principal))
  (map-get? applicant-round-index { round-id: round-id, applicant: applicant })
)

;; Get the application ID at a particular position in the round's list
(define-read-only (get-round-application-at (round-id uint) (index uint))
  (map-get? round-application-ids { round-id: round-id, index: index })
)

;; Get the score a reviewer gave to an application
(define-read-only (get-reviewer-score (app-id uint) (reviewer principal))
  (map-get? reviewer-scores { app-id: app-id, reviewer: reviewer })
)

;; Compute the average score for an application (returns u0 if unscored)
(define-read-only (get-average-score (app-id uint))
  (match (map-get? applications { app-id: app-id })
    app (if (> (get score-count app) u0)
          (/ (get total-score app) (get score-count app))
          u0)
    u0
  )
)

;; Check whether a principal is an active reviewer
(define-read-only (is-reviewer (addr principal))
  (is-active-reviewer addr)
)

;; Current next-round-id counter
(define-read-only (get-next-round-id)
  (var-get next-round-id)
)

;; Current next-application-id counter
(define-read-only (get-next-application-id)
  (var-get next-application-id)
)
