;; Dispute Arbitration Protocol - Core Contract
;; A decentralized conflict resolution system with token-powered juror voting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-invalid-dispute (err u101))
(define-constant err-insufficient-stake (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-voting-closed (err u104))
(define-constant err-case-not-found (err u105))
(define-constant err-juror-not-assigned (err u106))
(define-constant err-case-not-finalized (err u107))
(define-constant err-already-finalized (err u108))
(define-constant err-insufficient-jurors (err u109))
(define-constant err-already-registered (err u110))
(define-constant err-invalid-vote (err u111))
(define-constant err-case-not-active (err u112))
(define-constant err-insufficient-fee (err u113))
(define-constant err-juror-not-found (err u114))
(define-constant err-stake-locked (err u115))
(define-constant err-appeal-period-expired (err u116))
(define-constant err-already-appealed (err u117))

;; Configuration constants
(define-constant min-juror-stake u1000)
(define-constant arbitration-fee u100)
(define-constant voting-period-blocks u144)
(define-constant jurors-per-case u5)
(define-constant appeal-period-blocks u72)
(define-constant min-reputation u0)
(define-constant penalty-percentage u20)

;; Data Variables
(define-data-var dispute-counter uint u0)
(define-data-var juror-counter uint u0)
(define-data-var total-cases-resolved uint u0)
(define-data-var total-fees-collected uint u0)

;; Dispute status enumeration
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-voting u2)
(define-constant status-finalized u3)
(define-constant status-appealed u4)

;; Vote options
(define-constant vote-plaintiff u1)
(define-constant vote-defendant u2)

;; Data Maps

;; Dispute storage
(define-map disputes
  { dispute-id: uint }
  {
    plaintiff: principal,
    defendant: principal,
    case-description: (string-utf8 500),
    arbitration-amount: uint,
    status: uint,
    submission-block: uint,
    voting-end-block: uint,
    plaintiff-votes: uint,
    defendant-votes: uint,
    total-votes: uint,
    winning-side: uint,
    appeal-count: uint
  }
)

;; Juror registration and tracking
(define-map jurors
  { juror: principal }
  {
    stake-amount: uint,
    reputation-score: uint,
    total-cases: uint,
    correct-votes: uint,
    registration-block: uint,
    active-cases: uint,
    is-active: bool
  }
)

;; Juror assignments to cases
(define-map case-jurors
  { dispute-id: uint, juror: principal }
  {
    assigned-block: uint,
    has-voted: bool,
    vote-choice: uint,
    stake-locked: uint
  }
)

;; Track jurors assigned to each dispute
(define-map dispute-juror-list
  { dispute-id: uint, index: uint }
  { juror: principal }
)

;; Vote tracking
(define-map votes
  { dispute-id: uint, voter: principal }
  {
    vote: uint,
    vote-weight: uint,
    timestamp: uint
  }
)

;; Case results and rewards
(define-map case-results
  { dispute-id: uint }
  {
    winner: principal,
    total-reward-pool: uint,
    winning-jurors: uint,
    finalized-block: uint
  }
)

;; Appeal tracking
(define-map appeals
  { dispute-id: uint, appeal-number: uint }
  {
    appellant: principal,
    appeal-reason: (string-utf8 300),
    appeal-block: uint,
    appeal-fee: uint
  }
)

;; Read-only functions

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-juror (juror principal))
  (map-get? jurors { juror: juror })
)

(define-read-only (get-case-juror (dispute-id uint) (juror principal))
  (map-get? case-jurors { dispute-id: dispute-id, juror: juror })
)

(define-read-only (get-vote (dispute-id uint) (voter principal))
  (map-get? votes { dispute-id: dispute-id, voter: voter })
)

(define-read-only (get-case-result (dispute-id uint))
  (map-get? case-results { dispute-id: dispute-id })
)

(define-read-only (get-dispute-count)
  (var-get dispute-counter)
)

(define-read-only (get-juror-count)
  (var-get juror-counter)
)

(define-read-only (get-total-cases-resolved)
  (var-get total-cases-resolved)
)

(define-read-only (get-min-stake)
  min-juror-stake
)

(define-read-only (get-arbitration-fee)
  arbitration-fee
)

(define-read-only (is-voting-open (dispute-id uint) (current-block uint))
  (match (get-dispute dispute-id)
    dispute-data
      (and
        (is-eq (get status dispute-data) status-voting)
        (< current-block (get voting-end-block dispute-data))
      )
    false
  )
)

(define-read-only (can-finalize (dispute-id uint) (current-block uint))
  (match (get-dispute dispute-id)
    dispute-data
      (and
        (is-eq (get status dispute-data) status-voting)
        (>= current-block (get voting-end-block dispute-data))
      )
    false
  )
)

;; Public functions

;; Submit a new dispute for arbitration
(define-public (submit-dispute (defendant principal) (case-description (string-utf8 500)) (arbitration-amount uint))
  (let
    (
      (dispute-id (+ (var-get dispute-counter) u1))
      (plaintiff tx-sender)
    )
    (asserts! (>= arbitration-amount arbitration-fee) err-insufficient-fee)
    (asserts! (not (is-eq plaintiff defendant)) err-invalid-dispute)
    
    (map-set disputes
      { dispute-id: dispute-id }
      {
        plaintiff: plaintiff,
        defendant: defendant,
        case-description: case-description,
        arbitration-amount: arbitration-amount,
        status: status-pending,
        submission-block: stacks-block-height,
        voting-end-block: u0,
        plaintiff-votes: u0,
        defendant-votes: u0,
        total-votes: u0,
        winning-side: u0,
        appeal-count: u0
      }
    )
    
    (var-set dispute-counter dispute-id)
    (var-set total-fees-collected (+ (var-get total-fees-collected) arbitration-fee))
    
    (ok dispute-id)
  )
)

;; Register as a juror with required stake
(define-public (register-juror (stake-amount uint))
  (let
    (
      (juror tx-sender)
      (existing-juror (get-juror juror))
    )
    (asserts! (>= stake-amount min-juror-stake) err-insufficient-stake)
    (asserts! (is-none existing-juror) err-already-registered)
    
    (map-set jurors
      { juror: juror }
      {
        stake-amount: stake-amount,
        reputation-score: u100,
        total-cases: u0,
        correct-votes: u0,
        registration-block: stacks-block-height,
        active-cases: u0,
        is-active: true
      }
    )
    
    (var-set juror-counter (+ (var-get juror-counter) u1))
    (ok true)
  )
)

;; Assign jurors to a pending dispute
(define-public (assign-jurors-to-case (dispute-id uint) (juror-list (list 5 principal)))
  (let
    (
      (dispute-data (unwrap! (get-dispute dispute-id) err-case-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (is-eq (get status dispute-data) status-pending) err-case-not-active)
    (asserts! (>= (len juror-list) jurors-per-case) err-insufficient-jurors)
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute-data {
        status: status-voting,
        voting-end-block: (+ stacks-block-height voting-period-blocks)
      })
    )
    
    (fold assign-single-juror juror-list { dispute-id: dispute-id, index: u0 })
    (ok true)
  )
)

;; Helper function to assign a single juror
(define-private (assign-single-juror (juror principal) (context { dispute-id: uint, index: uint }))
  (let
    (
      (dispute-id (get dispute-id context))
      (index (get index context))
      (juror-data (unwrap-panic (get-juror juror)))
    )
    (map-set case-jurors
      { dispute-id: dispute-id, juror: juror }
      {
        assigned-block: stacks-block-height,
        has-voted: false,
        vote-choice: u0,
        stake-locked: (get stake-amount juror-data)
      }
    )
    
    (map-set dispute-juror-list
      { dispute-id: dispute-id, index: index }
      { juror: juror }
    )
    
    (map-set jurors
      { juror: juror }
      (merge juror-data {
        active-cases: (+ (get active-cases juror-data) u1)
      })
    )
    
    { dispute-id: dispute-id, index: (+ index u1) }
  )
)

;; Cast a vote on an assigned case
(define-public (cast-vote (dispute-id uint) (vote uint))
  (let
    (
      (voter tx-sender)
      (dispute-data (unwrap! (get-dispute dispute-id) err-case-not-found))
      (case-juror-data (unwrap! (get-case-juror dispute-id voter) err-juror-not-assigned))
      (juror-data (unwrap! (get-juror voter) err-juror-not-found))
    )
    (asserts! (is-voting-open dispute-id stacks-block-height) err-voting-closed)
    (asserts! (not (get has-voted case-juror-data)) err-already-voted)
    (asserts! (or (is-eq vote vote-plaintiff) (is-eq vote vote-defendant)) err-invalid-vote)
    
    (map-set case-jurors
      { dispute-id: dispute-id, juror: voter }
      (merge case-juror-data {
        has-voted: true,
        vote-choice: vote
      })
    )
    
    (map-set votes
      { dispute-id: dispute-id, voter: voter }
      {
        vote: vote,
        vote-weight: (get stake-amount juror-data),
        timestamp: stacks-block-height
      }
    )
    
    (let
      (
        (new-plaintiff-votes (if (is-eq vote vote-plaintiff)
          (+ (get plaintiff-votes dispute-data) u1)
          (get plaintiff-votes dispute-data)
        ))
        (new-defendant-votes (if (is-eq vote vote-defendant)
          (+ (get defendant-votes dispute-data) u1)
          (get defendant-votes dispute-data)
        ))
      )
      (map-set disputes
        { dispute-id: dispute-id }
        (merge dispute-data {
          plaintiff-votes: new-plaintiff-votes,
          defendant-votes: new-defendant-votes,
          total-votes: (+ (get total-votes dispute-data) u1)
        })
      )
    )
    
    (ok true)
  )
)

;; Helper function to update juror rewards and reputation
(define-private (update-single-juror-reward (dispute-id uint) (juror principal) (winning-side uint))
  (let
    (
      (case-juror-data (unwrap-panic (get-case-juror dispute-id juror)))
      (juror-data (unwrap-panic (get-juror juror)))
    )
    (if (is-eq (get vote-choice case-juror-data) winning-side)
      (map-set jurors
        { juror: juror }
        (merge juror-data {
          reputation-score: (+ (get reputation-score juror-data) u10),
          correct-votes: (+ (get correct-votes juror-data) u1),
          total-cases: (+ (get total-cases juror-data) u1),
          active-cases: (- (get active-cases juror-data) u1)
        })
      )
      (let
        (
          (penalty (/ (* (get stake-amount juror-data) penalty-percentage) u100))
        )
        (map-set jurors
          { juror: juror }
          (merge juror-data {
            stake-amount: (- (get stake-amount juror-data) penalty),
            total-cases: (+ (get total-cases juror-data) u1),
            active-cases: (- (get active-cases juror-data) u1)
          })
        )
      )
    )
    true
  )
)

;; Finalize a case after voting period ends
(define-public (finalize-case (dispute-id uint))
  (let
    (
      (dispute-data (unwrap! (get-dispute dispute-id) err-case-not-found))
      (plaintiff-votes (get plaintiff-votes dispute-data))
      (defendant-votes (get defendant-votes dispute-data))
      (winning-side (if (> plaintiff-votes defendant-votes) vote-plaintiff vote-defendant))
      (winner (if (> plaintiff-votes defendant-votes) 
        (get plaintiff dispute-data) 
        (get defendant dispute-data)
      ))
      (winning-vote-count (if (> plaintiff-votes defendant-votes) plaintiff-votes defendant-votes))
      (total-reward (get arbitration-amount dispute-data))
    )
    (asserts! (can-finalize dispute-id stacks-block-height) err-case-not-active)
    (asserts! (not (is-eq (get status dispute-data) status-finalized)) err-already-finalized)
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute-data {
        status: status-finalized,
        winning-side: winning-side
      })
    )
    
    (map-set case-results
      { dispute-id: dispute-id }
      {
        winner: winner,
        total-reward-pool: total-reward,
        winning-jurors: winning-vote-count,
        finalized-block: stacks-block-height
      }
    )
    
    (var-set total-cases-resolved (+ (var-get total-cases-resolved) u1))
    
    (ok true)
  )
)

;; Distribute rewards to a specific juror after case finalization
(define-public (claim-juror-reward (dispute-id uint))
  (let
    (
      (juror tx-sender)
      (dispute-data (unwrap! (get-dispute dispute-id) err-case-not-found))
      (case-juror-data (unwrap! (get-case-juror dispute-id juror) err-juror-not-assigned))
    )
    (asserts! (is-eq (get status dispute-data) status-finalized) err-case-not-finalized)
    (asserts! (get has-voted case-juror-data) err-invalid-vote)
    
    (update-single-juror-reward dispute-id juror (get winning-side dispute-data))
    (ok true)
  )
)

;; Appeal a finalized case
(define-public (appeal-case (dispute-id uint) (appeal-reason (string-utf8 300)))
  (let
    (
      (dispute-data (unwrap! (get-dispute dispute-id) err-case-not-found))
      (appellant tx-sender)
      (appeal-number (+ (get appeal-count dispute-data) u1))
    )
    (asserts! (is-eq (get status dispute-data) status-finalized) err-case-not-finalized)
    (asserts! (<= (- stacks-block-height (get finalized-block (unwrap! (map-get? case-results { dispute-id: dispute-id }) err-case-not-finalized))) appeal-period-blocks) err-appeal-period-expired)
    (asserts! (or (is-eq appellant (get plaintiff dispute-data)) (is-eq appellant (get defendant dispute-data))) err-not-authorized)
    
    (map-set appeals
      { dispute-id: dispute-id, appeal-number: appeal-number }
      {
        appellant: appellant,
        appeal-reason: appeal-reason,
        appeal-block: stacks-block-height,
        appeal-fee: arbitration-fee
      }
    )
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute-data {
        status: status-appealed,
        appeal-count: appeal-number
      })
    )
    
    (ok true)
  )
)

;; Withdraw stake when not assigned to active cases
(define-public (withdraw-stake)
  (let
    (
      (juror tx-sender)
      (juror-data (unwrap! (get-juror juror) err-juror-not-found))
    )
    (asserts! (is-eq (get active-cases juror-data) u0) err-stake-locked)
    (asserts! (get is-active juror-data) err-not-authorized)
    
    (map-set jurors
      { juror: juror }
      (merge juror-data {
        is-active: false
      })
    )
    
    (ok (get stake-amount juror-data))
  )
)

;; Increase juror stake
(define-public (increase-stake (additional-amount uint))
  (let
    (
      (juror tx-sender)
      (juror-data (unwrap! (get-juror juror) err-juror-not-found))
    )
    (map-set jurors
      { juror: juror }
      (merge juror-data {
        stake-amount: (+ (get stake-amount juror-data) additional-amount)
      })
    )
    
    (ok (+ (get stake-amount juror-data) additional-amount))
  )
)

;; title: arbitration-core
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

