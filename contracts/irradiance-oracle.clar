;; Irradiance Oracle Contract
;; GHI/DNI data integration for weather-based uptime SLA calculations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-not-found (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-timestamp (err u105))

;; Data Variables
(define-data-var oracle-count uint u0)
(define-data-var record-count uint u0)
(define-data-var minimum-irradiance uint u0)
(define-data-var maximum-irradiance uint u2000)

;; Data Maps
;; Track authorized oracle sources
(define-map authorized-oracles
  principal
  {
    active: bool,
    location: (string-ascii 50),
    registered-at: uint,
    submission-count: uint
  }
)

;; Store irradiance records by timestamp
(define-map irradiance-records
  uint  ;; timestamp
  {
    ghi: uint,
    dni: uint,
    location: (string-ascii 50),
    oracle: principal,
    submitted-at: uint,
    verified: bool
  }
)

;; Index records by oracle for tracking
(define-map oracle-submissions
  { oracle: principal, index: uint }
  { timestamp: uint }
)

;; Store daily aggregates for efficiency
(define-map daily-averages
  { date: uint, location: (string-ascii 50) }
  {
    avg-ghi: uint,
    avg-dni: uint,
    sample-count: uint,
    last-updated: uint
  }
)

;; Public Functions

;; Register a new oracle source
(define-public (register-oracle (oracle principal) (location (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? authorized-oracles oracle)) err-already-exists)
    (map-set authorized-oracles oracle {
      active: true,
      location: location,
      registered-at: stacks-block-height,
      submission-count: u0
    })
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (ok true)
  )
)

;; Deactivate an oracle
(define-public (deactivate-oracle (oracle principal))
  (let ((oracle-data (unwrap! (map-get? authorized-oracles oracle) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles oracle
      (merge oracle-data { active: false })
    )
    (ok true)
  )
)

;; Submit irradiance data
(define-public (submit-irradiance-data 
    (timestamp uint) 
    (ghi uint) 
    (dni uint) 
    (location (string-ascii 50))
  )
  (let (
    (oracle-data (unwrap! (map-get? authorized-oracles tx-sender) err-unauthorized))
    (current-count (get submission-count oracle-data))
  )
    ;; Validations
    (asserts! (get active oracle-data) err-unauthorized)
    (asserts! (> timestamp u0) err-invalid-timestamp)
    (asserts! (is-none (map-get? irradiance-records timestamp)) err-already-exists)
    (asserts! (<= ghi (var-get maximum-irradiance)) err-invalid-data)
    (asserts! (<= dni (var-get maximum-irradiance)) err-invalid-data)
    
    ;; Store record
    (map-set irradiance-records timestamp {
      ghi: ghi,
      dni: dni,
      location: location,
      oracle: tx-sender,
      submitted-at: stacks-block-height,
      verified: true
    })
    
    ;; Update oracle submission index
    (map-set oracle-submissions 
      { oracle: tx-sender, index: current-count }
      { timestamp: timestamp }
    )
    
    ;; Update oracle stats
    (map-set authorized-oracles tx-sender
      (merge oracle-data { submission-count: (+ current-count u1) })
    )
    
    ;; Update counters
    (var-set record-count (+ (var-get record-count) u1))
    
    ;; Update daily aggregate
    (unwrap! (update-daily-aggregate timestamp ghi dni location) err-invalid-data)
    
    (ok true)
  )
)

;; Update daily aggregate calculations
(define-private (update-daily-aggregate 
    (timestamp uint) 
    (ghi uint) 
    (dni uint) 
    (location (string-ascii 50))
  )
  (let (
    (day (/ timestamp u86400))  ;; Convert to day number
    (existing (map-get? daily-averages { date: day, location: location }))
  )
    (match existing
      aggregate
      (let (
        (old-count (get sample-count aggregate))
        (new-count (+ old-count u1))
        (old-ghi-total (* (get avg-ghi aggregate) old-count))
        (old-dni-total (* (get avg-dni aggregate) old-count))
        (new-avg-ghi (/ (+ old-ghi-total ghi) new-count))
        (new-avg-dni (/ (+ old-dni-total dni) new-count))
      )
        (begin
          (map-set daily-averages { date: day, location: location } {
            avg-ghi: new-avg-ghi,
            avg-dni: new-avg-dni,
            sample-count: new-count,
            last-updated: stacks-block-height
          })
          (ok true)
        )
      )
      ;; First record for this day
      (begin
        (map-set daily-averages { date: day, location: location } {
          avg-ghi: ghi,
          avg-dni: dni,
          sample-count: u1,
          last-updated: stacks-block-height
        })
        (ok true)
      )
    )
  )
)

;; Read-only Functions

;; Get irradiance data for a specific timestamp
(define-read-only (get-irradiance-data (timestamp uint))
  (map-get? irradiance-records timestamp)
)

;; Get oracle information
(define-read-only (get-oracle-info (oracle principal))
  (map-get? authorized-oracles oracle)
)

;; Get daily average for a specific date and location
(define-read-only (get-daily-average (date uint) (location (string-ascii 50)))
  (map-get? daily-averages { date: date, location: location })
)

;; Get oracle submission by index
(define-read-only (get-oracle-submission (oracle principal) (index uint))
  (map-get? oracle-submissions { oracle: oracle, index: index })
)

;; Check if oracle is authorized and active
(define-read-only (is-oracle-active (oracle principal))
  (match (map-get? authorized-oracles oracle)
    oracle-data (ok (get active oracle-data))
    (ok false)
  )
)

;; Get total number of authorized oracles
(define-read-only (get-oracle-count)
  (ok (var-get oracle-count))
)

;; Get total number of records
(define-read-only (get-record-count)
  (ok (var-get record-count))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; Get irradiance range limits
(define-read-only (get-irradiance-limits)
  (ok {
    minimum: (var-get minimum-irradiance),
    maximum: (var-get maximum-irradiance)
  })
)

;; Administrative Functions

;; Update irradiance limits
(define-public (set-irradiance-limits (min-value uint) (max-value uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< min-value max-value) err-invalid-data)
    (var-set minimum-irradiance min-value)
    (var-set maximum-irradiance max-value)
    (ok true)
  )
)

;; title: irradiance-oracle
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

