;; title: safety-rewards
;; version: 1.0.0
;; summary: Reward participation and verify proper medication disposal
;; description: Manages reward points, verification of incineration/destruction, and compliance tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-PARTICIPANT-NOT-FOUND (err u201))
(define-constant ERR-INVALID-INPUT (err u202))
(define-constant ERR-INSUFFICIENT-POINTS (err u203))
(define-constant ERR-VERIFICATION-NOT-FOUND (err u204))
(define-constant ERR-ALREADY-VERIFIED (err u205))
(define-constant ERR-REWARD-NOT-FOUND (err u206))

;; Reward point multipliers
(define-constant POINTS-PER-GRAM u1)
(define-constant BONUS-FIRST-DROP-OFF u100)
(define-constant BONUS-VERIFIED-DISPOSAL u50)
(define-constant POINTS-PER-VERIFICATION u25)

;; Data Variables
(define-data-var verification-id-nonce uint u0)
(define-data-var reward-redemption-id-nonce uint u0)
(define-data-var admin (optional principal) none)
(define-data-var total-points-distributed uint u0)
(define-data-var total-verifications-completed uint u0)

;; Data Maps

;; Participant reward accounts
(define-map participant-accounts
  principal
  {
    total-points: uint,
    points-redeemed: uint,
    drop-off-count: uint,
    verified-drop-offs: uint,
    first-drop-off-bonus-claimed: bool,
    registered-at: uint
  }
)

;; Disposal verification records
(define-map disposal-verifications
  uint
  {
    drop-off-id: uint,
    verifier: principal,
    disposal-method: (string-ascii 50),
    facility-name: (string-ascii 100),
    verification-date: uint,
    incineration-confirmed: bool,
    destruction-confirmed: bool,
    compliance-notes: (string-ascii 200),
    verified: bool
  }
)

;; Map drop-off IDs to verification IDs
(define-map drop-off-verifications uint uint)

;; Reward redemption records
(define-map reward-redemptions
  uint
  {
    participant: principal,
    points-used: uint,
    redemption-type: (string-ascii 50),
    redemption-date: uint,
    status: (string-ascii 20)
  }
)

(define-map participant-redemptions principal (list 50 uint))

;; Verification statistics
(define-map verifier-stats
  principal
  {
    total-verifications: uint,
    successful-verifications: uint
  }
)

;; Private Functions

(define-private (is-admin-or-owner (caller principal))
  (or
    (is-eq caller CONTRACT-OWNER)
    (is-eq (some caller) (var-get admin))
  )
)

(define-private (calculate-drop-off-points (quantity-grams uint) (is-first-drop-off bool))
  (let
    (
      (base-points (* quantity-grams POINTS-PER-GRAM))
      (bonus-points (if is-first-drop-off BONUS-FIRST-DROP-OFF u0))
    )
    (+ base-points bonus-points)
  )
)

;; Public Functions

;; Register participant account
(define-public (register-participant)
  (let
    (
      (existing-account (map-get? participant-accounts tx-sender))
    )
    (asserts! (is-none existing-account) ERR-INVALID-INPUT)
    
    (map-set participant-accounts tx-sender {
      total-points: u0,
      points-redeemed: u0,
      drop-off-count: u0,
      verified-drop-offs: u0,
      first-drop-off-bonus-claimed: false,
      registered-at: stacks-block-height
    })
    (ok true)
  )
)

;; Award points for drop-off
(define-public (award-drop-off-points (participant principal) (quantity-grams uint))
  (let
    (
      (account (default-to 
        { total-points: u0, points-redeemed: u0, drop-off-count: u0, verified-drop-offs: u0, first-drop-off-bonus-claimed: false, registered-at: stacks-block-height } 
        (map-get? participant-accounts participant)
      ))
      (is-first (is-eq (get drop-off-count account) u0))
      (points (calculate-drop-off-points quantity-grams is-first))
    )
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> quantity-grams u0) ERR-INVALID-INPUT)
    
    (map-set participant-accounts participant {
      total-points: (+ (get total-points account) points),
      points-redeemed: (get points-redeemed account),
      drop-off-count: (+ (get drop-off-count account) u1),
      verified-drop-offs: (get verified-drop-offs account),
      first-drop-off-bonus-claimed: (or (get first-drop-off-bonus-claimed account) is-first),
      registered-at: (get registered-at account)
    })
    
    (var-set total-points-distributed (+ (var-get total-points-distributed) points))
    (ok points)
  )
)

;; Create disposal verification record
(define-public (create-verification
  (drop-off-id uint)
  (disposal-method (string-ascii 50))
  (facility-name (string-ascii 100))
  (incineration-confirmed bool)
  (destruction-confirmed bool)
  (compliance-notes (string-ascii 200))
)
  (let
    (
      (verification-id (+ (var-get verification-id-nonce) u1))
    )
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? drop-off-verifications drop-off-id)) ERR-ALREADY-VERIFIED)
    
    (map-set disposal-verifications verification-id {
      drop-off-id: drop-off-id,
      verifier: tx-sender,
      disposal-method: disposal-method,
      facility-name: facility-name,
      verification-date: stacks-block-height,
      incineration-confirmed: incineration-confirmed,
      destruction-confirmed: destruction-confirmed,
      compliance-notes: compliance-notes,
      verified: true
    })
    
    (map-set drop-off-verifications drop-off-id verification-id)
    (var-set verification-id-nonce verification-id)
    (var-set total-verifications-completed (+ (var-get total-verifications-completed) u1))
    
    (ok verification-id)
  )
)

;; Award verification bonus
(define-public (award-verification-bonus (participant principal) (drop-off-id uint))
  (let
    (
      (account (unwrap! (map-get? participant-accounts participant) ERR-PARTICIPANT-NOT-FOUND))
      (verification-id (unwrap! (map-get? drop-off-verifications drop-off-id) ERR-VERIFICATION-NOT-FOUND))
    )
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set participant-accounts participant {
      total-points: (+ (get total-points account) BONUS-VERIFIED-DISPOSAL),
      points-redeemed: (get points-redeemed account),
      drop-off-count: (get drop-off-count account),
      verified-drop-offs: (+ (get verified-drop-offs account) u1),
      first-drop-off-bonus-claimed: (get first-drop-off-bonus-claimed account),
      registered-at: (get registered-at account)
    })
    
    (var-set total-points-distributed (+ (var-get total-points-distributed) BONUS-VERIFIED-DISPOSAL))
    (ok BONUS-VERIFIED-DISPOSAL)
  )
)

;; Update verifier statistics
(define-public (update-verifier-stats (verifier principal) (successful bool))
  (let
    (
      (stats (default-to { total-verifications: u0, successful-verifications: u0 } (map-get? verifier-stats verifier)))
    )
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set verifier-stats verifier {
      total-verifications: (+ (get total-verifications stats) u1),
      successful-verifications: (+ (get successful-verifications stats) (if successful u1 u0))
    })
    (ok true)
  )
)

;; Redeem reward points
(define-public (redeem-points (points-to-redeem uint) (redemption-type (string-ascii 50)))
  (let
    (
      (redemption-id (+ (var-get reward-redemption-id-nonce) u1))
      (account (unwrap! (map-get? participant-accounts tx-sender) ERR-PARTICIPANT-NOT-FOUND))
      (available-points (- (get total-points account) (get points-redeemed account)))
      (participant-redeems (default-to (list) (map-get? participant-redemptions tx-sender)))
    )
    (asserts! (>= available-points points-to-redeem) ERR-INSUFFICIENT-POINTS)
    (asserts! (> points-to-redeem u0) ERR-INVALID-INPUT)
    
    (map-set participant-accounts tx-sender {
      total-points: (get total-points account),
      points-redeemed: (+ (get points-redeemed account) points-to-redeem),
      drop-off-count: (get drop-off-count account),
      verified-drop-offs: (get verified-drop-offs account),
      first-drop-off-bonus-claimed: (get first-drop-off-bonus-claimed account),
      registered-at: (get registered-at account)
    })
    
    (map-set reward-redemptions redemption-id {
      participant: tx-sender,
      points-used: points-to-redeem,
      redemption-type: redemption-type,
      redemption-date: stacks-block-height,
      status: "pending"
    })
    
    (map-set participant-redemptions tx-sender (unwrap-panic (as-max-len? (append participant-redeems redemption-id) u50)))
    (var-set reward-redemption-id-nonce redemption-id)
    (ok redemption-id)
  )
)

;; Update redemption status
(define-public (update-redemption-status (redemption-id uint) (status (string-ascii 20)))
  (let ((redemption (unwrap! (map-get? reward-redemptions redemption-id) ERR-REWARD-NOT-FOUND)))
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (map-set reward-redemptions redemption-id (merge redemption { status: status }))
    (ok true)
  )
)

;; Set admin
(define-public (set-admin (new-admin (optional principal)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set admin new-admin)
    (ok true)
  )
)

;; Read-Only Functions

;; Get participant account
(define-read-only (get-participant-account (participant principal))
  (map-get? participant-accounts participant)
)

;; Get available points
(define-read-only (get-available-points (participant principal))
  (let ((account (map-get? participant-accounts participant)))
    (match account
      acc (ok (- (get total-points acc) (get points-redeemed acc)))
      (err ERR-PARTICIPANT-NOT-FOUND)
    )
  )
)

;; Get verification details
(define-read-only (get-verification (verification-id uint))
  (map-get? disposal-verifications verification-id)
)

;; Get verification by drop-off ID
(define-read-only (get-verification-by-drop-off (drop-off-id uint))
  (map-get? drop-off-verifications drop-off-id)
)

;; Get redemption details
(define-read-only (get-redemption (redemption-id uint))
  (map-get? reward-redemptions redemption-id)
)

;; Get participant redemptions
(define-read-only (get-participant-redemptions (participant principal))
  (map-get? participant-redemptions participant)
)

;; Get verifier statistics
(define-read-only (get-verifier-stats (verifier principal))
  (map-get? verifier-stats verifier)
)

;; Get current admin
(define-read-only (get-admin)
  (var-get admin)
)

;; Get total points distributed
(define-read-only (get-total-points-distributed)
  (var-get total-points-distributed)
)

;; Get total verifications
(define-read-only (get-total-verifications)
  (var-get total-verifications-completed)
)

;; Get total redemptions
(define-read-only (get-total-redemptions)
  (var-get reward-redemption-id-nonce)
)
