;; IoT Uptime Proof Contract
;; Signed device logs and attestations for verifiable uptime tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-signature (err u202))
(define-constant err-device-not-found (err u203))
(define-constant err-already-registered (err u204))
(define-constant err-invalid-timestamp (err u205))
(define-constant err-device-inactive (err u206))
(define-constant err-duplicate-log (err u207))

;; Data Variables
(define-data-var device-count uint u0)
(define-data-var total-logs uint u0)
(define-data-var verification-enabled bool true)

;; Data Maps

;; Device registry
(define-map registered-devices
  (string-ascii 64)  ;; device-id
  {
    operator: principal,
    public-key: (buff 33),
    location: (string-ascii 50),
    device-type: (string-ascii 30),
    registered-at: uint,
    active: bool,
    total-logs: uint,
    last-report: uint
  }
)

;; Uptime logs indexed by device and timestamp
(define-map uptime-logs
  { device-id: (string-ascii 64), timestamp: uint }
  {
    status: bool,
    signature: (buff 65),
    operator: principal,
    submitted-at: uint,
    verified: bool,
    metadata: (string-ascii 100)
  }
)

;; Device log index for iteration
(define-map device-log-index
  { device-id: (string-ascii 64), index: uint }
  { timestamp: uint }
)

;; Operator device mapping
(define-map operator-devices
  { operator: principal, index: uint }
  { device-id: (string-ascii 64) }
)

;; Device uptime statistics
(define-map device-stats
  (string-ascii 64)
  {
    total-uptime: uint,
    total-downtime: uint,
    uptime-percentage: uint,
    last-calculated: uint
  }
)

;; Public Functions

;; Register a new IoT device
(define-public (register-device 
    (device-id (string-ascii 64))
    (public-key (buff 33))
    (location (string-ascii 50))
    (device-type (string-ascii 30))
  )
  (begin
    (asserts! (is-none (map-get? registered-devices device-id)) err-already-registered)
    
    (map-set registered-devices device-id {
      operator: tx-sender,
      public-key: public-key,
      location: location,
      device-type: device-type,
      registered-at: stacks-block-height,
      active: true,
      total-logs: u0,
      last-report: u0
    })
    
    ;; Add to operator's device list
    (let ((operator-device-count (get-operator-device-count tx-sender)))
      (map-set operator-devices
        { operator: tx-sender, index: operator-device-count }
        { device-id: device-id }
      )
    )
    
    (var-set device-count (+ (var-get device-count) u1))
    (ok device-id)
  )
)

;; Submit uptime log with signature
(define-public (submit-uptime-log
    (device-id (string-ascii 64))
    (timestamp uint)
    (status bool)
    (signature (buff 65))
    (metadata (string-ascii 100))
  )
  (let (
    (device (unwrap! (map-get? registered-devices device-id) err-device-not-found))
    (log-count (get total-logs device))
  )
    ;; Validations
    (asserts! (get active device) err-device-inactive)
    (asserts! (is-eq tx-sender (get operator device)) err-unauthorized)
    (asserts! (> timestamp u0) err-invalid-timestamp)
    (asserts! (is-none (map-get? uptime-logs { device-id: device-id, timestamp: timestamp })) err-duplicate-log)
    
    ;; Verify signature if enabled
    (if (var-get verification-enabled)
      (asserts! (verify-log-signature device-id timestamp status signature (get public-key device)) err-invalid-signature)
      true
    )
    
    ;; Store log
    (map-set uptime-logs
      { device-id: device-id, timestamp: timestamp }
      {
        status: status,
        signature: signature,
        operator: tx-sender,
        submitted-at: stacks-block-height,
        verified: true,
        metadata: metadata
      }
    )
    
    ;; Update device log index
    (map-set device-log-index
      { device-id: device-id, index: log-count }
      { timestamp: timestamp }
    )
    
    ;; Update device stats
    (map-set registered-devices device-id
      (merge device {
        total-logs: (+ log-count u1),
        last-report: timestamp
      })
    )
    
    ;; Update statistics
    (unwrap! (update-device-stats device-id status) err-device-not-found)
    
    (var-set total-logs (+ (var-get total-logs) u1))
    (ok true)
  )
)

;; Deactivate a device
(define-public (deactivate-device (device-id (string-ascii 64)))
  (let ((device (unwrap! (map-get? registered-devices device-id) err-device-not-found)))
    (asserts! (or 
      (is-eq tx-sender contract-owner)
      (is-eq tx-sender (get operator device))
    ) err-unauthorized)
    
    (map-set registered-devices device-id
      (merge device { active: false })
    )
    (ok true)
  )
)

;; Reactivate a device
(define-public (reactivate-device (device-id (string-ascii 64)))
  (let ((device (unwrap! (map-get? registered-devices device-id) err-device-not-found)))
    (asserts! (is-eq tx-sender (get operator device)) err-unauthorized)
    
    (map-set registered-devices device-id
      (merge device { active: true })
    )
    (ok true)
  )
)

;; Private Functions

;; Verify log signature (simplified - real implementation would use secp256k1-verify)
(define-private (verify-log-signature 
    (device-id (string-ascii 64))
    (timestamp uint)
    (status bool)
    (signature (buff 65))
    (public-key (buff 33))
  )
  ;; In production, this would verify the signature using secp256k1-verify
  ;; For now, we accept valid-length signatures
  (> (len signature) u0)
)

;; Update device statistics
(define-private (update-device-stats (device-id (string-ascii 64)) (status bool))
  (let ((existing-stats (map-get? device-stats device-id)))
    (match existing-stats
      stats
      (let (
        (new-uptime (if status (+ (get total-uptime stats) u1) (get total-uptime stats)))
        (new-downtime (if status (get total-downtime stats) (+ (get total-downtime stats) u1)))
        (total-records (+ new-uptime new-downtime))
        (uptime-pct (if (> total-records u0) (/ (* new-uptime u10000) total-records) u0))
      )
        (begin
          (map-set device-stats device-id {
            total-uptime: new-uptime,
            total-downtime: new-downtime,
            uptime-percentage: uptime-pct,
            last-calculated: stacks-block-height
          })
          (ok true)
        )
      )
      ;; First stat entry
      (begin
        (map-set device-stats device-id {
          total-uptime: (if status u1 u0),
          total-downtime: (if status u0 u1),
          uptime-percentage: (if status u10000 u0),
          last-calculated: stacks-block-height
        })
        (ok true)
      )
    )
  )
)

;; Get operator device count helper
(define-private (get-operator-device-count (operator principal))
  (let ((count u0))
    (fold check-operator-device (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9) count)
  )
)

(define-private (check-operator-device (index uint) (count uint))
  (if (is-some (map-get? operator-devices { operator: tx-sender, index: index }))
    (+ count u1)
    count
  )
)

;; Read-only Functions

;; Get device information
(define-read-only (get-device-info (device-id (string-ascii 64)))
  (map-get? registered-devices device-id)
)

;; Get uptime log
(define-read-only (get-uptime-log (device-id (string-ascii 64)) (timestamp uint))
  (map-get? uptime-logs { device-id: device-id, timestamp: timestamp })
)

;; Get device statistics
(define-read-only (get-device-stats (device-id (string-ascii 64)))
  (map-get? device-stats device-id)
)

;; Get device log by index
(define-read-only (get-device-log-by-index (device-id (string-ascii 64)) (index uint))
  (map-get? device-log-index { device-id: device-id, index: index })
)

;; Get operator device by index
(define-read-only (get-operator-device (operator principal) (index uint))
  (map-get? operator-devices { operator: operator, index: index })
)

;; Get total device count
(define-read-only (get-device-count)
  (ok (var-get device-count))
)

;; Get total logs count
(define-read-only (get-total-logs)
  (ok (var-get total-logs))
)

;; Check if device is active
(define-read-only (is-device-active (device-id (string-ascii 64)))
  (match (map-get? registered-devices device-id)
    device (ok (get active device))
    (ok false)
  )
)

;; Administrative Functions

;; Toggle signature verification
(define-public (set-verification-enabled (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set verification-enabled enabled)
    (ok true)
  )
)

;; title: iot-uptime-proof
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

