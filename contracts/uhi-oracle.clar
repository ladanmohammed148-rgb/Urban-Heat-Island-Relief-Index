;; UHI Oracle Contract
;; Derives Urban Heat Island metrics from thermal IR satellites, weather stations, and reanalysis data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-data-too-old (err u103))
(define-constant err-source-exists (err u104))
(define-constant err-source-not-found (err u105))
(define-constant err-zone-not-found (err u106))

;; Data source types
(define-constant source-satellite u1)
(define-constant source-station u2)
(define-constant source-reanalysis u3)

;; Temperature is stored in tenths of degrees Celsius (e.g., 285 = 28.5C)
(define-constant max-temperature u600)  ;; 60.0C
(define-constant min-temperature u100)  ;; -10.0C
(define-constant max-data-age-blocks u144) ;; ~24 hours at 10 min/block

;; Data Variables
(define-data-var total-zones uint u0)
(define-data-var total-sources uint u0)
(define-data-var data-quality-threshold uint u80) ;; 80% quality minimum

;; Data Maps

;; Authorized data sources
(define-map authorized-sources
  principal
  {
    source-type: uint,
    source-name: (string-ascii 64),
    is-active: bool,
    data-submissions: uint,
    last-submission-block: uint
  }
)

;; Geographic zones for heat monitoring
(define-map heat-zones
  uint  ;; zone-id
  {
    zone-name: (string-ascii 64),
    population: uint,
    baseline-temp: uint,  ;; Historical average nighttime temp
    is-active: bool
  }
)

;; Heat intensity readings per zone
(define-map heat-readings
  { zone-id: uint, block-height: uint }
  {
    temperature: uint,  ;; In tenths of degrees
    heat-intensity: uint,  ;; Temperature above baseline
    data-source: principal,
    source-type: uint,
    quality-score: uint,  ;; 0-100
    timestamp: uint
  }
)

;; Latest reading per zone (for quick access)
(define-map latest-zone-reading
  uint  ;; zone-id
  {
    temperature: uint,
    heat-intensity: uint,
    block-height: uint,
    data-source: principal,
    quality-score: uint
  }
)

;; Aggregated statistics per zone
(define-map zone-statistics
  uint  ;; zone-id
  {
    total-readings: uint,
    avg-heat-intensity: uint,
    max-heat-intensity: uint,
    high-heat-days: uint,  ;; Days above threshold
    last-updated: uint
  }
)

;; Read-only functions

(define-read-only (get-zone-info (zone-id uint))
  (map-get? heat-zones zone-id)
)

(define-read-only (get-latest-reading (zone-id uint))
  (map-get? latest-zone-reading zone-id)
)

(define-read-only (get-zone-statistics (zone-id uint))
  (map-get? zone-statistics zone-id)
)

(define-read-only (get-heat-reading (zone-id uint) (reading-block uint))
  (map-get? heat-readings { zone-id: zone-id, block-height: reading-block })
)

(define-read-only (is-authorized-source (source principal))
  (match (map-get? authorized-sources source)
    source-info (get is-active source-info)
    false
  )
)

(define-read-only (get-source-info (source principal))
  (map-get? authorized-sources source)
)

(define-read-only (get-total-zones)
  (ok (var-get total-zones))
)

(define-read-only (get-data-quality-threshold)
  (ok (var-get data-quality-threshold))
)

(define-read-only (calculate-heat-intensity (current-temp uint) (baseline-temp uint))
  (if (> current-temp baseline-temp)
    (ok (- current-temp baseline-temp))
    (ok u0)
  )
)

;; Public functions

;; Owner functions

(define-public (add-authorized-source (source principal) (source-type uint) (source-name (string-ascii 64)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? authorized-sources source)) err-source-exists)
    (asserts! (or (is-eq source-type source-satellite)
                  (is-eq source-type source-station)
                  (is-eq source-type source-reanalysis)) err-invalid-data)
    (map-set authorized-sources source {
      source-type: source-type,
      source-name: source-name,
      is-active: true,
      data-submissions: u0,
      last-submission-block: u0
    })
    (var-set total-sources (+ (var-get total-sources) u1))
    (ok true)
  )
)

(define-public (deactivate-source (source principal))
  (let (
    (source-info (unwrap! (map-get? authorized-sources source) err-source-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-sources source (merge source-info { is-active: false }))
    (ok true)
  )
)

(define-public (create-heat-zone (zone-name (string-ascii 64)) (population uint) (baseline-temp uint))
  (let (
    (zone-id (+ (var-get total-zones) u1))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= baseline-temp min-temperature) (<= baseline-temp max-temperature)) err-invalid-data)
    (map-set heat-zones zone-id {
      zone-name: zone-name,
      population: population,
      baseline-temp: baseline-temp,
      is-active: true
    })
    (map-set zone-statistics zone-id {
      total-readings: u0,
      avg-heat-intensity: u0,
      max-heat-intensity: u0,
      high-heat-days: u0,
      last-updated: stacks-block-height
    })
    (var-set total-zones zone-id)
    (ok zone-id)
  )
)

(define-public (update-quality-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-threshold u100) err-invalid-data)
    (var-set data-quality-threshold new-threshold)
    (ok true)
  )
)

;; Data submission function

(define-public (submit-heat-data (zone-id uint) (temperature uint) (quality-score uint))
  (let (
    (source-info (unwrap! (map-get? authorized-sources tx-sender) err-unauthorized))
    (zone-info (unwrap! (map-get? heat-zones zone-id) err-zone-not-found))
    (baseline-temp (get baseline-temp zone-info))
    (heat-intensity (if (> temperature baseline-temp) (- temperature baseline-temp) u0))
    (stats (unwrap! (map-get? zone-statistics zone-id) err-zone-not-found))
    (new-total (+ (get total-readings stats) u1))
    (new-max (if (> heat-intensity (get max-heat-intensity stats)) heat-intensity (get max-heat-intensity stats)))
  )
    (asserts! (get is-active source-info) err-unauthorized)
    (asserts! (get is-active zone-info) err-zone-not-found)
    (asserts! (and (>= temperature min-temperature) (<= temperature max-temperature)) err-invalid-data)
    (asserts! (<= quality-score u100) err-invalid-data)
    (asserts! (>= quality-score (var-get data-quality-threshold)) err-invalid-data)
    
    ;; Store the reading
    (map-set heat-readings
      { zone-id: zone-id, block-height: stacks-block-height }
      {
        temperature: temperature,
        heat-intensity: heat-intensity,
        data-source: tx-sender,
        source-type: (get source-type source-info),
        quality-score: quality-score,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update latest reading
    (map-set latest-zone-reading zone-id {
      temperature: temperature,
      heat-intensity: heat-intensity,
      block-height: stacks-block-height,
      data-source: tx-sender,
      quality-score: quality-score
    })
    
    ;; Update statistics
    (map-set zone-statistics zone-id (merge stats {
      total-readings: new-total,
      max-heat-intensity: new-max,
      last-updated: stacks-block-height
    }))
    
    ;; Update source info
    (map-set authorized-sources tx-sender (merge source-info {
      data-submissions: (+ (get data-submissions source-info) u1),
      last-submission-block: stacks-block-height
    }))
    
    (ok heat-intensity)
  )
)


