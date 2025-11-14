;; Tokenized Employee Performance Bonus Tracker
;; A decentralized system for automating bonus distribution tied to performance metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-not-eligible (err u105))
(define-constant err-already-distributed (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-invalid-period (err u108))
(define-constant err-metric-not-found (err u109))
(define-constant err-calculation-error (err u110))

;; Data Variables
(define-data-var contract-initialized bool false)
(define-data-var total-employees uint u0)
(define-data-var total-metrics uint u0)
(define-data-var current-period uint u0)
(define-data-var total-bonus-pool uint u0)
(define-data-var distributed-bonuses uint u0)
(define-data-var bonus-cap-percentage uint u50)
(define-data-var minimum-performance-threshold uint u60)

;; Data Maps

;; Employee registry with profile information
(define-map employees
  { employee-id: principal }
  {
    name: (string-ascii 50),
    department: (string-ascii 30),
    base-salary: uint,
    bonus-eligible: bool,
    employment-status: (string-ascii 20),
    registered-at: uint,
    last-bonus-period: uint
  }
)

;; Performance metrics definitions
(define-map performance-metrics
  { metric-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    weight: uint,
    baseline-value: uint,
    target-value: uint,
    max-value: uint,
    active: bool,
    created-at: uint
  }
)

;; Employee performance records for each metric and period
(define-map performance-records
  { employee-id: principal, metric-id: uint, period: uint }
  {
    achieved-value: uint,
    achievement-percentage: uint,
    submitted-at: uint,
    submitted-by: principal,
    verified: bool
  }
)

;; Calculated bonus amounts per employee per period
(define-map bonus-calculations
  { employee-id: principal, period: uint }
  {
    total-score: uint,
    weighted-score: uint,
    bonus-amount: uint,
    calculated-at: uint,
    metrics-evaluated: uint
  }
)

;; Bonus distribution records
(define-map bonus-distributions
  { employee-id: principal, period: uint }
  {
    amount: uint,
    distributed-at: uint,
    distributed-by: principal,
    status: (string-ascii 20)
  }
)

;; Manager authorization mapping
(define-map authorized-managers
  { manager-id: principal }
  { authorized: bool, department: (string-ascii 30) }
)

;; Period configuration
(define-map period-config
  { period: uint }
  {
    start-block: uint,
    end-block: uint,
    bonus-pool: uint,
    status: (string-ascii 20)
  }
)

;; Read-only functions

(define-read-only (get-employee (employee-id principal))
  (map-get? employees { employee-id: employee-id })
)

(define-read-only (get-performance-metric (metric-id uint))
  (map-get? performance-metrics { metric-id: metric-id })
)

(define-read-only (get-performance-record (employee-id principal) (metric-id uint) (period uint))
  (map-get? performance-records { employee-id: employee-id, metric-id: metric-id, period: period })
)

(define-read-only (get-bonus-calculation (employee-id principal) (period uint))
  (map-get? bonus-calculations { employee-id: employee-id, period: period })
)

(define-read-only (get-bonus-distribution (employee-id principal) (period uint))
  (map-get? bonus-distributions { employee-id: employee-id, period: period })
)

(define-read-only (get-contract-stats)
  (ok {
    total-employees: (var-get total-employees),
    total-metrics: (var-get total-metrics),
    current-period: (var-get current-period),
    total-bonus-pool: (var-get total-bonus-pool),
    distributed-bonuses: (var-get distributed-bonuses)
  })
)

(define-read-only (is-manager-authorized (manager-id principal))
  (default-to false (get authorized (map-get? authorized-managers { manager-id: manager-id })))
)

(define-read-only (get-period-config (period uint))
  (map-get? period-config { period: period })
)

(define-read-only (is-employee-eligible (employee-id principal))
  (match (map-get? employees { employee-id: employee-id })
    employee (ok (get bonus-eligible employee))
    (err err-not-found)
  )
)

;; Private functions

(define-private (calculate-achievement-percentage (achieved uint) (baseline uint) (target uint))
  (if (>= achieved target)
    u100
    (if (<= achieved baseline)
      u0
      (/ (* (- achieved baseline) u100) (- target baseline))
    )
  )
)

(define-private (apply-bonus-multiplier (base-amount uint) (achievement-percentage uint))
  (if (>= achievement-percentage u100)
    (+ base-amount (/ (* base-amount u25) u100))
    (if (>= achievement-percentage u90)
      (+ base-amount (/ (* base-amount u15) u100))
      (if (>= achievement-percentage u80)
        (+ base-amount (/ (* base-amount u10) u100))
        base-amount
      )
    )
  )
)

(define-private (calculate-weighted-contribution (achievement uint) (weight uint))
  (/ (* achievement weight) u100)
)

(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

;; Public functions

(define-public (initialize-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (var-get contract-initialized)) err-already-exists)
    (var-set contract-initialized true)
    (var-set current-period u1)
    (ok true)
  )
)

(define-public (register-employee
  (employee-id principal)
  (name (string-ascii 50))
  (department (string-ascii 30))
  (base-salary uint)
  (bonus-eligible bool)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? employees { employee-id: employee-id })) err-already-exists)
    (asserts! (> base-salary u0) err-invalid-input)
    (map-set employees
      { employee-id: employee-id }
      {
        name: name,
        department: department,
        base-salary: base-salary,
        bonus-eligible: bonus-eligible,
        employment-status: "active",
        registered-at: stacks-block-height,
        last-bonus-period: u0
      }
    )
    (var-set total-employees (+ (var-get total-employees) u1))
    (ok true)
  )
)

(define-public (update-employee-status
  (employee-id principal)
  (bonus-eligible bool)
  (employment-status (string-ascii 20))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? employees { employee-id: employee-id })
      employee
        (begin
          (map-set employees
            { employee-id: employee-id }
            (merge employee { bonus-eligible: bonus-eligible, employment-status: employment-status })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

(define-public (create-performance-metric
  (name (string-ascii 50))
  (description (string-ascii 200))
  (weight uint)
  (baseline-value uint)
  (target-value uint)
  (max-value uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (> weight u0) (<= weight u100)) err-invalid-input)
    (asserts! (and (< baseline-value target-value) (<= target-value max-value)) err-invalid-input)
    (let
      ((new-metric-id (+ (var-get total-metrics) u1)))
      (map-set performance-metrics
        { metric-id: new-metric-id }
        {
          name: name,
          description: description,
          weight: weight,
          baseline-value: baseline-value,
          target-value: target-value,
          max-value: max-value,
          active: true,
          created-at: stacks-block-height
        }
      )
      (var-set total-metrics new-metric-id)
      (ok new-metric-id)
    )
  )
)

(define-public (update-metric-status (metric-id uint) (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? performance-metrics { metric-id: metric-id })
      metric
        (begin
          (map-set performance-metrics
            { metric-id: metric-id }
            (merge metric { active: active })
          )
          (ok true)
        )
      err-metric-not-found
    )
  )
)

(define-public (authorize-manager (manager-id principal) (department (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-managers
      { manager-id: manager-id }
      { authorized: true, department: department }
    )
    (ok true)
  )
)

(define-public (revoke-manager (manager-id principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-managers
      { manager-id: manager-id }
      { authorized: false, department: "" }
    )
    (ok true)
  )
)

(define-public (submit-performance-data
  (employee-id principal)
  (metric-id uint)
  (period uint)
  (achieved-value uint)
)
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (is-some (map-get? employees { employee-id: employee-id })) err-not-found)
    (asserts! (is-some (map-get? performance-metrics { metric-id: metric-id })) err-metric-not-found)
    (asserts! (is-eq period (var-get current-period)) err-invalid-period)
    
    (let
      (
        (metric (unwrap! (map-get? performance-metrics { metric-id: metric-id }) err-metric-not-found))
        (achievement-pct (calculate-achievement-percentage 
          achieved-value 
          (get baseline-value metric) 
          (get target-value metric)
        ))
      )
      (asserts! (get active metric) err-metric-not-found)
      (map-set performance-records
        { employee-id: employee-id, metric-id: metric-id, period: period }
        {
          achieved-value: achieved-value,
          achievement-percentage: achievement-pct,
          submitted-at: stacks-block-height,
          submitted-by: tx-sender,
          verified: true
        }
      )
      (ok achievement-pct)
    )
  )
)

(define-public (calculate-employee-bonus
  (employee-id principal)
  (period uint)
  (metric-ids (list 10 uint))
)
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    
    (let
      (
        (employee (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
        (base-salary (get base-salary employee))
      )
      (asserts! (get bonus-eligible employee) err-not-eligible)
      (asserts! (is-eq (get employment-status employee) "active") err-not-eligible)
      
      (let
        (
          (total-weighted-score (fold calculate-metric-score metric-ids u0))
          (bonus-percentage (min-uint total-weighted-score (var-get bonus-cap-percentage)))
          (base-bonus (/ (* base-salary bonus-percentage) u100))
          (final-bonus (apply-bonus-multiplier base-bonus total-weighted-score))
        )
        (asserts! (>= total-weighted-score (var-get minimum-performance-threshold)) err-not-eligible)
        (map-set bonus-calculations
          { employee-id: employee-id, period: period }
          {
            total-score: total-weighted-score,
            weighted-score: bonus-percentage,
            bonus-amount: final-bonus,
            calculated-at: stacks-block-height,
            metrics-evaluated: (len metric-ids)
          }
        )
        (ok final-bonus)
      )
    )
  )
)

(define-private (calculate-metric-score (metric-id uint) (accumulated-score uint))
  (match (map-get? performance-records 
    { employee-id: tx-sender, metric-id: metric-id, period: (var-get current-period) })
    record
      (match (map-get? performance-metrics { metric-id: metric-id })
        metric
          (+ accumulated-score (calculate-weighted-contribution 
            (get achievement-percentage record) 
            (get weight metric)
          ))
        accumulated-score
      )
    accumulated-score
  )
)

(define-public (distribute-bonus
  (employee-id principal)
  (period uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? bonus-distributions { employee-id: employee-id, period: period })) 
      err-already-distributed)
    
    (let
      (
        (bonus-calc (unwrap! (map-get? bonus-calculations { employee-id: employee-id, period: period }) 
          err-calculation-error))
        (bonus-amount (get bonus-amount bonus-calc))
      )
      (asserts! (<= (+ (var-get distributed-bonuses) bonus-amount) (var-get total-bonus-pool)) 
        err-insufficient-balance)
      
      (map-set bonus-distributions
        { employee-id: employee-id, period: period }
        {
          amount: bonus-amount,
          distributed-at: stacks-block-height,
          distributed-by: tx-sender,
          status: "completed"
        }
      )
      
      (match (map-get? employees { employee-id: employee-id })
        employee
          (map-set employees
            { employee-id: employee-id }
            (merge employee { last-bonus-period: period })
          )
        false
      )
      
      (var-set distributed-bonuses (+ (var-get distributed-bonuses) bonus-amount))
      (ok bonus-amount)
    )
  )
)

(define-public (set-bonus-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-input)
    (var-set total-bonus-pool amount)
    (ok true)
  )
)

(define-public (set-bonus-cap-percentage (percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (> percentage u0) (<= percentage u100)) err-invalid-input)
    (var-set bonus-cap-percentage percentage)
    (ok true)
  )
)

(define-public (set-minimum-threshold (threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= threshold u0) (<= threshold u100)) err-invalid-input)
    (var-set minimum-performance-threshold threshold)
    (ok true)
  )
)

(define-public (start-new-period (bonus-pool uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let
      ((new-period (+ (var-get current-period) u1)))
      (map-set period-config
        { period: new-period }
        {
          start-block: stacks-block-height,
          end-block: (+ stacks-block-height u4320),
          bonus-pool: bonus-pool,
          status: "active"
        }
      )
      (var-set current-period new-period)
      (var-set total-bonus-pool bonus-pool)
      (var-set distributed-bonuses u0)
      (ok new-period)
    )
  )
)

(define-public (close-period (period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? period-config { period: period })
      config
        (begin
          (map-set period-config
            { period: period }
            (merge config { status: "closed" })
          )
          (ok true)
        )
      err-invalid-period
    )
  )
)

;; title: employee-bonus-tracker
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

