;; title: drop-off-tracker
;; version: 1.0.0
;; summary: Track medication drop-offs with location, quantity, and disposal details
;; description: Manages medication disposal records including type, quantity, location, and timestamps for audit trails

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-DROP-OFF-NOT-FOUND (err u101))
(define-constant ERR-INVALID-INPUT (err u102))
(define-constant ERR-LOCATION-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-PROCESSED (err u104))
(define-constant ERR-NOT-VERIFIED (err u105))

;; Data Variables
(define-data-var drop-off-id-nonce uint u0)
(define-data-var location-id-nonce uint u0)
(define-data-var admin (optional principal) none)

;; Data Maps

;; Disposal locations (authorized facilities)
(define-map disposal-locations
  uint
  {
    facility-name: (string-ascii 100),
    address: (string-ascii 200),
    latitude: int,
    longitude: int,
    authorized: bool,
    registered-at: uint,
    registered-by: principal
  }
)

(define-map location-by-name (string-ascii 100) uint)

;; Drop-off records
(define-map drop-offs
  uint
  {
    participant: principal,
    location-id: uint,
    medication-type: (string-ascii 100),
    medication-form: (string-ascii 50),
    quantity-grams: uint,
    drop-off-date: uint,
    processed: bool,
    verified: bool,
    notes: (string-ascii 200)
  }
)

;; Participant drop-off history
(define-map participant-drop-offs principal (list 100 uint))

;; Location drop-off history
(define-map location-drop-offs uint (list 200 uint))

;; Medication type statistics
(define-map medication-stats
  (string-ascii 100)
  {
    total-quantity: uint,
    drop-off-count: uint
  }
)

;; Private Functions

(define-private (is-admin-or-owner (caller principal))
  (or
    (is-eq caller CONTRACT-OWNER)
    (is-eq (some caller) (var-get admin))
  )
)

(define-private (is-location-authorized (location-id uint))
  (let ((location (unwrap! (map-get? disposal-locations location-id) false)))
    (get authorized location)
  )
)

;; Public Functions

;; Register a disposal location
(define-public (register-location 
  (facility-name (string-ascii 100))
  (address (string-ascii 200))
  (latitude int)
  (longitude int)
)
  (let
    (
      (location-id (+ (var-get location-id-nonce) u1))
    )
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? location-by-name facility-name)) ERR-INVALID-INPUT)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-INPUT)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-INPUT)
    
    (map-set disposal-locations location-id {
      facility-name: facility-name,
      address: address,
      latitude: latitude,
      longitude: longitude,
      authorized: true,
      registered-at: stacks-block-height,
      registered-by: tx-sender
    })
    
    (map-set location-by-name facility-name location-id)
    (var-set location-id-nonce location-id)
    (ok location-id)
  )
)

;; Update location authorization status
(define-public (update-location-authorization (location-id uint) (authorized bool))
  (let ((location (unwrap! (map-get? disposal-locations location-id) ERR-LOCATION-NOT-FOUND)))
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (map-set disposal-locations location-id (merge location { authorized: authorized }))
    (ok true)
  )
)

;; Record a medication drop-off
(define-public (record-drop-off
  (location-id uint)
  (medication-type (string-ascii 100))
  (medication-form (string-ascii 50))
  (quantity-grams uint)
  (notes (string-ascii 200))
)
  (let
    (
      (drop-off-id (+ (var-get drop-off-id-nonce) u1))
      (participant-drops (default-to (list) (map-get? participant-drop-offs tx-sender)))
      (location-drops (default-to (list) (map-get? location-drop-offs location-id)))
      (med-stats (default-to { total-quantity: u0, drop-off-count: u0 } (map-get? medication-stats medication-type)))
    )
    (asserts! (is-location-authorized location-id) ERR-LOCATION-NOT-FOUND)
    (asserts! (> quantity-grams u0) ERR-INVALID-INPUT)
    
    (map-set drop-offs drop-off-id {
      participant: tx-sender,
      location-id: location-id,
      medication-type: medication-type,
      medication-form: medication-form,
      quantity-grams: quantity-grams,
      drop-off-date: stacks-block-height,
      processed: false,
      verified: false,
      notes: notes
    })
    
    (map-set participant-drop-offs tx-sender (unwrap-panic (as-max-len? (append participant-drops drop-off-id) u100)))
    (map-set location-drop-offs location-id (unwrap-panic (as-max-len? (append location-drops drop-off-id) u200)))
    
    (map-set medication-stats medication-type {
      total-quantity: (+ (get total-quantity med-stats) quantity-grams),
      drop-off-count: (+ (get drop-off-count med-stats) u1)
    })
    
    (var-set drop-off-id-nonce drop-off-id)
    (ok drop-off-id)
  )
)

;; Mark drop-off as processed
(define-public (mark-as-processed (drop-off-id uint))
  (let ((drop-off (unwrap! (map-get? drop-offs drop-off-id) ERR-DROP-OFF-NOT-FOUND)))
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get processed drop-off)) ERR-ALREADY-PROCESSED)
    (map-set drop-offs drop-off-id (merge drop-off { processed: true }))
    (ok true)
  )
)

;; Mark drop-off as verified
(define-public (mark-as-verified (drop-off-id uint))
  (let ((drop-off (unwrap! (map-get? drop-offs drop-off-id) ERR-DROP-OFF-NOT-FOUND)))
    (asserts! (is-admin-or-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get processed drop-off) ERR-NOT-VERIFIED)
    (map-set drop-offs drop-off-id (merge drop-off { verified: true }))
    (ok true)
  )
)

;; Update drop-off notes
(define-public (update-drop-off-notes (drop-off-id uint) (notes (string-ascii 200)))
  (let ((drop-off (unwrap! (map-get? drop-offs drop-off-id) ERR-DROP-OFF-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender (get participant drop-off)) (is-admin-or-owner tx-sender)) ERR-NOT-AUTHORIZED)
    (map-set drop-offs drop-off-id (merge drop-off { notes: notes }))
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

;; Get disposal location details
(define-read-only (get-location (location-id uint))
  (map-get? disposal-locations location-id)
)

;; Get location ID by name
(define-read-only (get-location-by-name (facility-name (string-ascii 100)))
  (map-get? location-by-name facility-name)
)

;; Get drop-off details
(define-read-only (get-drop-off (drop-off-id uint))
  (map-get? drop-offs drop-off-id)
)

;; Get participant's drop-off history
(define-read-only (get-participant-drop-offs (participant principal))
  (map-get? participant-drop-offs participant)
)

;; Get location's drop-off history
(define-read-only (get-location-drop-offs (location-id uint))
  (map-get? location-drop-offs location-id)
)

;; Get medication statistics
(define-read-only (get-medication-stats (medication-type (string-ascii 100)))
  (map-get? medication-stats medication-type)
)

;; Get current admin
(define-read-only (get-admin)
  (var-get admin)
)

;; Get total drop-offs
(define-read-only (get-total-drop-offs)
  (var-get drop-off-id-nonce)
)

;; Get total locations
(define-read-only (get-total-locations)
  (var-get location-id-nonce)
)
