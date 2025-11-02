;; SLO Credit Engine Contract
;; Calculate and disburse credits on SLO miss with weather normalization

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-unauthorized (err u301))
(define-constant err-agreement-not-found (err u302))
(define-constant err-already-exists (err u303))
(define-constant err-invalid-threshold (err u304))
(define-constant err-insufficient-balance (err u305))
(define-constant err-transfer-failed (err u306))
(define-constant err-invalid-period (err u307))
(define-constant err-agreement-inactive (err u308))
(define-constant err-credit-limit-exceeded (err u309))

;; Basis points for percentage calculations (10000 = 100%)
(define-constant basis-points u10000)
(define-constant min-threshold u9000)  ;; 90% minimum uptime
(define-constant max-credit-per-period u1000000)  ;; 1M microSTX

;; Data Variables
(define-data-var agreement-count uint u0)
(define-data-var total-credits-disbursed uint u0)
(define-data-var credit-pool-balance uint u0)
(define-data-var evaluation-enabled bool true)

;; Data Maps

;; SLA Agreements
(define-map sla-agreements
  uint  ;; agreement-id
  {
    customer: principal,
    provider: principal,
    device-id: (string-ascii 64),
    threshold: uint,  ;; basis points (9900 = 99%)
    credit-rate: uint,  ;; microSTX per percentage point below threshold
    period-length: uint,  ;; blocks per evaluation period
    active: bool,
    created-at: uint,
    last-evaluation: uint
  }
)

;; Customer agreement index
(define-map customer-agreements
  { customer: principal, index: uint }
  { agreement-id: uint }
)

;; Provider agreement index
(define-map provider-agreements
  { provider: principal, index: uint }
  { agreement-id: uint }
)

;; Credit history
(define-map credit-records
  { agreement-id: uint, period-start: uint }
  {
    actual-uptime: uint,
    required-uptime: uint,
    credit-amount: uint,
    disbursed: bool,
    disbursed-at: uint,
    weather-factor: uint
  }
)

;; Agreement statistics
(define-map agreement-stats
  uint  ;; agreement-id
  {
    total-periods: uint,
    total-credits: uint,
    average-uptime: uint,
    compliance-rate: uint
  }
)

;; Public Functions

;; Create new SLA agreement
(define-public (create-agreement
    (customer principal)
    (device-id (string-ascii 64))
    (threshold uint)
    (credit-rate uint)
    (period-length uint)
  )
  (let ((agreement-id (var-get agreement-count)))
    ;; Validations
    (asserts! (>= threshold min-threshold) err-invalid-threshold)
    (asserts! (<= threshold basis-points) err-invalid-threshold)
    (asserts! (> period-length u0) err-invalid-period)
    
    ;; Create agreement
    (map-set sla-agreements agreement-id {
      customer: customer,
      provider: tx-sender,
      device-id: device-id,
      threshold: threshold,
      credit-rate: credit-rate,
      period-length: period-length,
      active: true,
      created-at: stacks-block-height,
      last-evaluation: stacks-block-height
    })
    
    ;; Add to customer index
    (let ((customer-count (get-customer-agreement-count customer)))
      (map-set customer-agreements
        { customer: customer, index: customer-count }
        { agreement-id: agreement-id }
      )
    )
    
    ;; Add to provider index
    (let ((provider-count (get-provider-agreement-count tx-sender)))
      (map-set provider-agreements
        { provider: tx-sender, index: provider-count }
        { agreement-id: agreement-id }
      )
    )
    
    ;; Initialize stats
    (map-set agreement-stats agreement-id {
      total-periods: u0,
      total-credits: u0,
      average-uptime: u0,
      compliance-rate: u0
    })
    
    (var-set agreement-count (+ agreement-id u1))
    (ok agreement-id)
  )
)

;; Evaluate SLO compliance and calculate credits
(define-public (evaluate-period
    (agreement-id uint)
    (period-start uint)
    (actual-uptime uint)
    (weather-factor uint)  ;; basis points adjustment
  )
  (let (
    (agreement (unwrap! (map-get? sla-agreements agreement-id) err-agreement-not-found))
    (normalized-uptime (normalize-uptime actual-uptime weather-factor))
    (threshold (get threshold agreement))
  )
    ;; Validations
    (asserts! (get active agreement) err-agreement-inactive)
    (asserts! (or 
      (is-eq tx-sender (get provider agreement))
      (is-eq tx-sender contract-owner)
    ) err-unauthorized)
    (asserts! (var-get evaluation-enabled) err-unauthorized)
    
    ;; Check if SLO was missed
    (if (< normalized-uptime threshold)
      (let (
        (shortfall (- threshold normalized-uptime))  ;; basis points below threshold
        (credit-amount (calculate-credit shortfall (get credit-rate agreement)))
      )
        ;; Enforce credit limit
        (asserts! (<= credit-amount max-credit-per-period) err-credit-limit-exceeded)
        
        ;; Record credit
        (map-set credit-records
          { agreement-id: agreement-id, period-start: period-start }
          {
            actual-uptime: actual-uptime,
            required-uptime: threshold,
            credit-amount: credit-amount,
            disbursed: false,
            disbursed-at: u0,
            weather-factor: weather-factor
          }
        )
        
        ;; Disburse credit
        (try! (disburse-credit agreement-id period-start credit-amount (get customer agreement)))
        
        ;; Update stats
        (try! (update-agreement-stats agreement-id normalized-uptime credit-amount false))
        
        (ok { compliant: false, credit: credit-amount })
      )
      (begin
        ;; SLO met - no credit needed
        (map-set credit-records
          { agreement-id: agreement-id, period-start: period-start }
          {
            actual-uptime: actual-uptime,
            required-uptime: threshold,
            credit-amount: u0,
            disbursed: false,
            disbursed-at: u0,
            weather-factor: weather-factor
          }
        )
        
        ;; Update stats
        (try! (update-agreement-stats agreement-id normalized-uptime u0 true))
        
        (ok { compliant: true, credit: u0 })
      )
    )
  )
)

;; Deactivate agreement
(define-public (deactivate-agreement (agreement-id uint))
  (let ((agreement (unwrap! (map-get? sla-agreements agreement-id) err-agreement-not-found)))
    (asserts! (or
      (is-eq tx-sender (get provider agreement))
      (is-eq tx-sender contract-owner)
    ) err-unauthorized)
    
    (map-set sla-agreements agreement-id
      (merge agreement { active: false })
    )
    (ok true)
  )
)

;; Reactivate agreement
(define-public (reactivate-agreement (agreement-id uint))
  (let ((agreement (unwrap! (map-get? sla-agreements agreement-id) err-agreement-not-found)))
    (asserts! (is-eq tx-sender (get provider agreement)) err-unauthorized)
    
    (map-set sla-agreements agreement-id
      (merge agreement { active: true })
    )
    (ok true)
  )
)

;; Fund credit pool
(define-public (fund-credit-pool (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set credit-pool-balance (+ (var-get credit-pool-balance) amount))
    (ok true)
  )
)

;; Private Functions

;; Normalize uptime based on weather conditions
(define-private (normalize-uptime (actual-uptime uint) (weather-factor uint))
  ;; Adjust uptime based on weather impact (weather-factor in basis points)
  ;; If weather was poor (factor < 10000), we give credit
  (let (
    (adjusted (* actual-uptime basis-points))
    (normalized (/ adjusted weather-factor))
  )
    (if (> normalized basis-points) basis-points normalized)
  )
)

;; Calculate credit amount
(define-private (calculate-credit (shortfall uint) (rate uint))
  ;; shortfall in basis points, rate is microSTX per basis point
  (/ (* shortfall rate) u100)  ;; Convert from basis points
)

;; Disburse credit to customer
(define-private (disburse-credit 
    (agreement-id uint) 
    (period-start uint) 
    (amount uint) 
    (customer principal)
  )
  (begin
    ;; Transfer from contract to customer
    (try! (as-contract (stx-transfer? amount tx-sender customer)))
    
    ;; Update record
    (let ((record (unwrap! (map-get? credit-records { agreement-id: agreement-id, period-start: period-start }) err-agreement-not-found)))
      (map-set credit-records
        { agreement-id: agreement-id, period-start: period-start }
        (merge record {
          disbursed: true,
          disbursed-at: stacks-block-height
        })
      )
    )
    
    ;; Update totals
    (var-set total-credits-disbursed (+ (var-get total-credits-disbursed) amount))
    (var-set credit-pool-balance (- (var-get credit-pool-balance) amount))
    
    (ok true)
  )
)

;; Update agreement statistics
(define-private (update-agreement-stats 
    (agreement-id uint) 
    (uptime uint) 
    (credit uint) 
    (compliant bool)
  )
  (let ((stats (unwrap! (map-get? agreement-stats agreement-id) err-agreement-not-found)))
    (let (
      (new-period-count (+ (get total-periods stats) u1))
      (new-total-credits (+ (get total-credits stats) credit))
      (old-avg-uptime (* (get average-uptime stats) (get total-periods stats)))
      (new-avg-uptime (/ (+ old-avg-uptime uptime) new-period-count))
      (old-compliance (* (get compliance-rate stats) (get total-periods stats)))
      (new-compliance (/ (+ old-compliance (if compliant u10000 u0)) new-period-count))
    )
      (map-set agreement-stats agreement-id {
        total-periods: new-period-count,
        total-credits: new-total-credits,
        average-uptime: new-avg-uptime,
        compliance-rate: new-compliance
      })
      (ok true)
    )
  )
)

;; Helper functions
(define-private (get-customer-agreement-count (customer principal))
  (fold check-customer-agreement (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9) u0)
)

(define-private (check-customer-agreement (index uint) (count uint))
  (if (is-some (map-get? customer-agreements { customer: tx-sender, index: index }))
    (+ count u1)
    count
  )
)

(define-private (get-provider-agreement-count (provider principal))
  (fold check-provider-agreement (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9) u0)
)

(define-private (check-provider-agreement (index uint) (count uint))
  (if (is-some (map-get? provider-agreements { provider: tx-sender, index: index }))
    (+ count u1)
    count
  )
)

;; Read-only Functions

;; Get agreement details
(define-read-only (get-agreement (agreement-id uint))
  (map-get? sla-agreements agreement-id)
)

;; Get credit record
(define-read-only (get-credit-record (agreement-id uint) (period-start uint))
  (map-get? credit-records { agreement-id: agreement-id, period-start: period-start })
)

;; Get agreement statistics
(define-read-only (get-agreement-stats (agreement-id uint))
  (map-get? agreement-stats agreement-id)
)

;; Get customer agreement by index
(define-read-only (get-customer-agreement (customer principal) (index uint))
  (map-get? customer-agreements { customer: customer, index: index })
)

;; Get provider agreement by index
(define-read-only (get-provider-agreement (provider principal) (index uint))
  (map-get? provider-agreements { provider: provider, index: index })
)

;; Get total agreements count
(define-read-only (get-agreement-count)
  (ok (var-get agreement-count))
)

;; Get total credits disbursed
(define-read-only (get-total-credits-disbursed)
  (ok (var-get total-credits-disbursed))
)

;; Get credit pool balance
(define-read-only (get-credit-pool-balance)
  (ok (var-get credit-pool-balance))
)

;; Administrative Functions

;; Toggle evaluation
(define-public (set-evaluation-enabled (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set evaluation-enabled enabled)
    (ok true)
  )
)

;; title: slo-credit-engine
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

