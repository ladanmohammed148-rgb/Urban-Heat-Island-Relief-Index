;; Resilience Payouts Contract
;; Pays per capita to fund cooling centers during severe heat nights

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-unauthorized (err u301))
(define-constant err-invalid-amount (err u302))
(define-constant err-insufficient-funds (err u303))
(define-constant err-zone-not-registered (err u304))
(define-constant err-payout-exists (err u305))
(define-constant err-payout-not-found (err u306))
(define-constant err-already-claimed (err u307))
(define-constant err-not-eligible (err u308))
(define-constant err-event-not-severe (err u309))

;; Payout parameters (in microSTX)
(define-constant base-payout-per-capita u1000000)  ;; 1 STX per person
(define-constant moderate-multiplier u1)
(define-constant severe-multiplier u2)
(define-constant extreme-multiplier u3)

;; Minimum thresholds for payout eligibility
(define-constant min-consecutive-nights-payout u3)
(define-constant min-severity-for-payout u1)  ;; At least moderate severity

;; Data Variables
(define-data-var total-payouts uint u0)
(define-data-var total-disbursed uint u0)
(define-data-var fund-balance uint u0)
(define-data-var per-capita-rate uint base-payout-per-capita)
(define-data-var payout-enabled bool true)

;; Data Maps

;; Registered jurisdictions eligible for payouts
(define-map registered-zones
  uint  ;; zone-id
  {
    jurisdiction-name: (string-ascii 64),
    recipient-principal: principal,
    population: uint,
    vulnerable-population: uint,
    is-active: bool,
    total-received: uint
  }
)

;; Payout records
(define-map payouts
  uint  ;; payout-id
  {
    zone-id: uint,
    event-id: uint,
    amount: uint,
    per-capita-amount: uint,
    severity-level: uint,
    nights-count: uint,
    population-covered: uint,
    recipient: principal,
    created-at: uint,
    claimed-at: (optional uint),
    is-claimed: bool
  }
)

;; Payout triggers based on heat events
(define-map event-payouts
  { zone-id: uint, event-id: uint }
  {
    payout-id: uint,
    triggered-at: uint,
    is-processed: bool
  }
)

;; Zone payout history
(define-map zone-payout-history
  uint  ;; zone-id
  {
    total-payouts: uint,
    total-amount-received: uint,
    last-payout-date: uint,
    events-funded: uint
  }
)

;; Fund contributors
(define-map fund-contributors
  principal
  {
    total-contributed: uint,
    contribution-count: uint,
    last-contribution: uint
  }
)

;; Annual statistics
(define-map annual-statistics
  uint  ;; year
  {
    total-events: uint,
    total-payouts: uint,
    total-disbursed: uint,
    zones-served: uint,
    population-protected: uint
  }
)

;; Read-only functions

(define-read-only (get-zone-registration (zone-id uint))
  (map-get? registered-zones zone-id)
)

(define-read-only (get-payout (payout-id uint))
  (map-get? payouts payout-id)
)

(define-read-only (get-event-payout (zone-id uint) (event-id uint))
  (map-get? event-payouts { zone-id: zone-id, event-id: event-id })
)

(define-read-only (get-zone-history (zone-id uint))
  (map-get? zone-payout-history zone-id)
)

(define-read-only (get-fund-balance)
  (ok (var-get fund-balance))
)

(define-read-only (get-per-capita-rate)
  (ok (var-get per-capita-rate))
)

(define-read-only (get-total-disbursed)
  (ok (var-get total-disbursed))
)

(define-read-only (calculate-payout-amount (population uint) (nights uint) (severity uint))
  (let (
    (base-amount (* population (var-get per-capita-rate)))
    (severity-multiplier (if (is-eq severity u3)
                           extreme-multiplier
                           (if (is-eq severity u2)
                             severe-multiplier
                             moderate-multiplier)))
    (nights-factor (if (> nights u5) u2 u1))
  )
    (ok (* (* base-amount severity-multiplier) nights-factor))
  )
)

(define-read-only (is-eligible-for-payout (nights uint) (severity uint))
  (and
    (>= nights min-consecutive-nights-payout)
    (>= severity min-severity-for-payout)
  )
)

(define-read-only (get-contributor-info (contributor principal))
  (map-get? fund-contributors contributor)
)

;; Public functions

;; Owner functions

(define-public (register-zone (zone-id uint) (jurisdiction-name (string-ascii 64)) (recipient principal) (population uint) (vulnerable-pop uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> population u0) err-invalid-amount)
    (asserts! (is-none (map-get? registered-zones zone-id)) err-payout-exists)
    (map-set registered-zones zone-id {
      jurisdiction-name: jurisdiction-name,
      recipient-principal: recipient,
      population: population,
      vulnerable-population: vulnerable-pop,
      is-active: true,
      total-received: u0
    })
    (map-set zone-payout-history zone-id {
      total-payouts: u0,
      total-amount-received: u0,
      last-payout-date: u0,
      events-funded: u0
    })
    (ok true)
  )
)

(define-public (update-per-capita-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-rate u0) err-invalid-amount)
    (var-set per-capita-rate new-rate)
    (ok true)
  )
)

(define-public (toggle-payouts (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set payout-enabled enabled)
    (ok true)
  )
)

;; Fund management

(define-public (contribute-to-fund (amount uint))
  (let (
    (contributor-info (default-to 
      { total-contributed: u0, contribution-count: u0, last-contribution: u0 }
      (map-get? fund-contributors tx-sender)
    ))
  )
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set fund-balance (+ (var-get fund-balance) amount))
    (map-set fund-contributors tx-sender {
      total-contributed: (+ (get total-contributed contributor-info) amount),
      contribution-count: (+ (get contribution-count contributor-info) u1),
      last-contribution: stacks-block-height
    })
    (ok true)
  )
)

;; Payout triggering and claiming

(define-public (trigger-payout (zone-id uint) (event-id uint) (nights uint) (severity uint) (population uint))
  (let (
    (zone-info (unwrap! (map-get? registered-zones zone-id) err-zone-not-registered))
    (payout-amount (unwrap-panic (calculate-payout-amount population nights severity)))
    (payout-id (+ (var-get total-payouts) u1))
    (history (unwrap! (map-get? zone-payout-history zone-id) err-zone-not-registered))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get payout-enabled) err-not-eligible)
    (asserts! (get is-active zone-info) err-zone-not-registered)
    (asserts! (is-eligible-for-payout nights severity) err-not-eligible)
    (asserts! (>= (var-get fund-balance) payout-amount) err-insufficient-funds)
    (asserts! (is-none (map-get? event-payouts { zone-id: zone-id, event-id: event-id })) err-payout-exists)
    
    ;; Create payout record
    (map-set payouts payout-id {
      zone-id: zone-id,
      event-id: event-id,
      amount: payout-amount,
      per-capita-amount: (var-get per-capita-rate),
      severity-level: severity,
      nights-count: nights,
      population-covered: population,
      recipient: (get recipient-principal zone-info),
      created-at: stacks-block-height,
      claimed-at: none,
      is-claimed: false
    })
    
    ;; Link event to payout
    (map-set event-payouts
      { zone-id: zone-id, event-id: event-id }
      {
        payout-id: payout-id,
        triggered-at: stacks-block-height,
        is-processed: false
      }
    )
    
    ;; Update history
    (map-set zone-payout-history zone-id (merge history {
      total-payouts: (+ (get total-payouts history) u1),
      events-funded: (+ (get events-funded history) u1),
      last-payout-date: stacks-block-height
    }))
    
    (var-set total-payouts payout-id)
    (ok payout-id)
  )
)

(define-public (claim-payout (payout-id uint))
  (let (
    (payout-info (unwrap! (map-get? payouts payout-id) err-payout-not-found))
    (zone-id (get zone-id payout-info))
    (zone-info (unwrap! (map-get? registered-zones zone-id) err-zone-not-registered))
    (recipient (get recipient-principal zone-info))
    (amount (get amount payout-info))
    (history (unwrap! (map-get? zone-payout-history zone-id) err-zone-not-registered))
  )
    (asserts! (is-eq tx-sender recipient) err-unauthorized)
    (asserts! (not (get is-claimed payout-info)) err-already-claimed)
    (asserts! (>= (var-get fund-balance) amount) err-insufficient-funds)
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    ;; Update balances
    (var-set fund-balance (- (var-get fund-balance) amount))
    (var-set total-disbursed (+ (var-get total-disbursed) amount))
    
    ;; Mark as claimed
    (map-set payouts payout-id (merge payout-info {
      claimed-at: (some stacks-block-height),
      is-claimed: true
    }))
    
    ;; Update zone totals
    (map-set registered-zones zone-id (merge zone-info {
      total-received: (+ (get total-received zone-info) amount)
    }))
    
    (map-set zone-payout-history zone-id (merge history {
      total-amount-received: (+ (get total-amount-received history) amount)
    }))
    
    (ok amount)
  )
)

;; Emergency withdrawal (owner only)
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get fund-balance)) err-insufficient-funds)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set fund-balance (- (var-get fund-balance) amount))
    (ok true)
  )
)

;; title: resilience-payouts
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

