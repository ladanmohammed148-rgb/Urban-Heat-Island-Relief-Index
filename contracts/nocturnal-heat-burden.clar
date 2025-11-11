;; Nocturnal Heat Burden Contract
;; Computes consecutive nights above wet-bulb thresholds and tracks population exposure

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-zone-not-found (err u203))
(define-constant err-event-not-found (err u204))
(define-constant err-event-active (err u205))
(define-constant err-insufficient-nights (err u206))

;; Wet-bulb temperature thresholds (in tenths of degrees Celsius)
(define-constant threshold-moderate u260)  ;; 26.0C - moderate heat stress
(define-constant threshold-severe u280)    ;; 28.0C - severe heat stress
(define-constant threshold-extreme u300)   ;; 30.0C - extreme heat stress

;; Severity levels
(define-constant severity-normal u0)
(define-constant severity-moderate u1)
(define-constant severity-severe u2)
(define-constant severity-extreme u3)

;; Minimum consecutive nights to trigger alert
(define-constant min-consecutive-nights u3)

;; Data Variables
(define-data-var total-heat-events uint u0)
(define-data-var alert-threshold-nights uint u3)
(define-data-var burden-calculation-enabled bool true)

;; Data Maps

;; Zone configurations with population data
(define-map zone-configs
  uint  ;; zone-id
  {
    zone-name: (string-ascii 64),
    population: uint,
    vulnerable-population: uint,  ;; Elderly, children, etc.
    baseline-wetbulb: uint,
    is-monitored: bool
  }
)

;; Daily nocturnal readings per zone
(define-map daily-nocturnal-data
  { zone-id: uint, day: uint }
  {
    avg-wetbulb-temp: uint,
    max-wetbulb-temp: uint,
    min-wetbulb-temp: uint,
    severity-level: uint,
    readings-count: uint,
    recorded-at: uint
  }
)

;; Consecutive heat night tracking
(define-map consecutive-nights-tracker
  uint  ;; zone-id
  {
    current-streak: uint,
    max-streak-season: uint,
    last-hot-night: uint,
    total-hot-nights: uint,
    current-severity: uint
  }
)

;; Heat events (periods of consecutive hot nights)
(define-map heat-events
  uint  ;; event-id
  {
    zone-id: uint,
    start-day: uint,
    end-day: uint,
    total-nights: uint,
    peak-severity: uint,
    peak-temperature: uint,
    population-exposed: uint,
    burden-score: uint,
    is-active: bool
  }
)

;; Population exposure tracking
(define-map exposure-records
  { zone-id: uint, event-id: uint }
  {
    total-population: uint,
    vulnerable-population: uint,
    exposure-nights: uint,
    cumulative-burden: uint,
    health-risk-score: uint
  }
)

;; Cumulative burden by zone
(define-map zone-burden-totals
  uint  ;; zone-id
  {
    total-events: uint,
    total-exposure-nights: uint,
    cumulative-burden-score: uint,
    population-night-hours: uint,  ;; Population x night-hours
    last-updated: uint
  }
)

;; Read-only functions

(define-read-only (get-zone-config (zone-id uint))
  (map-get? zone-configs zone-id)
)

(define-read-only (get-daily-data (zone-id uint) (day uint))
  (map-get? daily-nocturnal-data { zone-id: zone-id, day: day })
)

(define-read-only (get-consecutive-nights (zone-id uint))
  (map-get? consecutive-nights-tracker zone-id)
)

(define-read-only (get-heat-event (event-id uint))
  (map-get? heat-events event-id)
)

(define-read-only (get-exposure-record (zone-id uint) (event-id uint))
  (map-get? exposure-records { zone-id: zone-id, event-id: event-id })
)

(define-read-only (get-zone-burden (zone-id uint))
  (map-get? zone-burden-totals zone-id)
)

(define-read-only (get-alert-threshold)
  (ok (var-get alert-threshold-nights))
)

(define-read-only (calculate-severity (wetbulb-temp uint))
  (if (>= wetbulb-temp threshold-extreme)
    (ok severity-extreme)
    (if (>= wetbulb-temp threshold-severe)
      (ok severity-severe)
      (if (>= wetbulb-temp threshold-moderate)
        (ok severity-moderate)
        (ok severity-normal)
      )
    )
  )
)

(define-read-only (calculate-burden-score (population uint) (nights uint) (severity uint))
  (let (
    (base-burden (* population nights))
    (severity-multiplier (+ u1 severity))
  )
    (ok (* base-burden severity-multiplier))
  )
)

(define-read-only (is-alert-triggered (zone-id uint))
  (match (map-get? consecutive-nights-tracker zone-id)
    tracker (ok (>= (get current-streak tracker) (var-get alert-threshold-nights)))
    (ok false)
  )
)

;; Public functions

;; Owner functions

(define-public (register-zone (zone-id uint) (zone-name (string-ascii 64)) (population uint) (vulnerable-pop uint) (baseline-wetbulb uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> population u0) err-invalid-data)
    (asserts! (<= vulnerable-pop population) err-invalid-data)
    (map-set zone-configs zone-id {
      zone-name: zone-name,
      population: population,
      vulnerable-population: vulnerable-pop,
      baseline-wetbulb: baseline-wetbulb,
      is-monitored: true
    })
    (map-set consecutive-nights-tracker zone-id {
      current-streak: u0,
      max-streak-season: u0,
      last-hot-night: u0,
      total-hot-nights: u0,
      current-severity: severity-normal
    })
    (map-set zone-burden-totals zone-id {
      total-events: u0,
      total-exposure-nights: u0,
      cumulative-burden-score: u0,
      population-night-hours: u0,
      last-updated: stacks-block-height
    })
    (ok true)
  )
)

(define-public (update-alert-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= new-threshold u2) err-invalid-data)
    (var-set alert-threshold-nights new-threshold)
    (ok true)
  )
)

;; Data recording functions

(define-public (record-nocturnal-data (zone-id uint) (day uint) (avg-wetbulb uint) (max-wetbulb uint) (readings-count uint))
  (let (
    (zone-config (unwrap! (map-get? zone-configs zone-id) err-zone-not-found))
    (severity (unwrap-panic (calculate-severity max-wetbulb)))
    (tracker (unwrap! (map-get? consecutive-nights-tracker zone-id) err-zone-not-found))
    (is-hot-night (>= max-wetbulb threshold-moderate))
    (new-streak (if is-hot-night (+ (get current-streak tracker) u1) u0))
    (should-create-event (and is-hot-night (>= new-streak (var-get alert-threshold-nights))))
  )
    (asserts! (get is-monitored zone-config) err-unauthorized)
    (asserts! (> readings-count u0) err-invalid-data)
    
    ;; Store daily data
    (map-set daily-nocturnal-data
      { zone-id: zone-id, day: day }
      {
        avg-wetbulb-temp: avg-wetbulb,
        max-wetbulb-temp: max-wetbulb,
        min-wetbulb-temp: avg-wetbulb,  ;; Simplified for this implementation
        severity-level: severity,
        readings-count: readings-count,
        recorded-at: stacks-block-height
      }
    )
    
    ;; Update consecutive nights tracker
    (map-set consecutive-nights-tracker zone-id {
      current-streak: new-streak,
      max-streak-season: (if (> new-streak (get max-streak-season tracker)) new-streak (get max-streak-season tracker)),
      last-hot-night: (if is-hot-night day (get last-hot-night tracker)),
      total-hot-nights: (if is-hot-night (+ (get total-hot-nights tracker) u1) (get total-hot-nights tracker)),
      current-severity: severity
    })
    
    ;; Create heat event if threshold reached
    (if should-create-event
      (begin
        (try! (create-heat-event zone-id day new-streak severity max-wetbulb))
        (ok new-streak)
      )
      (ok new-streak)
    )
  )
)

(define-private (create-heat-event (zone-id uint) (current-day uint) (nights uint) (severity uint) (peak-temp uint))
  (let (
    (event-id (+ (var-get total-heat-events) u1))
    (zone-config (unwrap! (map-get? zone-configs zone-id) err-zone-not-found))
    (population (get population zone-config))
    (vulnerable-pop (get vulnerable-population zone-config))
    (burden-score (unwrap-panic (calculate-burden-score population nights severity)))
    (start-day (- current-day (- nights u1)))
  )
    (map-set heat-events event-id {
      zone-id: zone-id,
      start-day: start-day,
      end-day: current-day,
      total-nights: nights,
      peak-severity: severity,
      peak-temperature: peak-temp,
      population-exposed: population,
      burden-score: burden-score,
      is-active: true
    })
    
    ;; Record exposure
    (map-set exposure-records
      { zone-id: zone-id, event-id: event-id }
      {
        total-population: population,
        vulnerable-population: vulnerable-pop,
        exposure-nights: nights,
        cumulative-burden: burden-score,
        health-risk-score: (* severity nights)
      }
    )
    
    ;; Update zone burden totals
    (let (
      (burden-totals (unwrap! (map-get? zone-burden-totals zone-id) err-zone-not-found))
    )
      (map-set zone-burden-totals zone-id {
        total-events: (+ (get total-events burden-totals) u1),
        total-exposure-nights: (+ (get total-exposure-nights burden-totals) nights),
        cumulative-burden-score: (+ (get cumulative-burden-score burden-totals) burden-score),
        population-night-hours: (+ (get population-night-hours burden-totals) (* population nights)),
        last-updated: stacks-block-height
      })
    )
    
    (var-set total-heat-events event-id)
    (ok event-id)
  )
)

(define-public (close-heat-event (event-id uint))
  (let (
    (event (unwrap! (map-get? heat-events event-id) err-event-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active event) err-event-not-found)
    (map-set heat-events event-id (merge event { is-active: false }))
    (ok true)
  )
)


