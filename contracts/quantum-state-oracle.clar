;; quantum-state-oracle
;; Real-time monitoring of qubit coherence, gate fidelity, and quantum error rates
;; Provides secure data feeds for parametric insurance calculations

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INVALID-SYSTEM (err u101))
(define-constant ERR-INVALID-METRICS (err u102))
(define-constant ERR-SYSTEM-NOT-FOUND (err u103))
(define-constant ERR-INSUFFICIENT-DATA (err u104))
(define-constant MAX-QUBITS u100)
(define-constant MIN-COHERENCE-TIME u1000) ;; microseconds
(define-constant MAX-ERROR-RATE u1000) ;; basis points (0.01% = 1 bp)

;; Data structures
(define-map quantum-systems
  { system-id: (string-ascii 64) }
  {
    owner: principal,
    qubit-count: uint,
    system-type: (string-ascii 32),
    registration-block: uint,
    active: bool
  }
)

(define-map coherence-metrics
  { system-id: (string-ascii 64), qubit-index: uint }
  {
    t1-time: uint,       ;; T1 relaxation time in microseconds
    t2-time: uint,       ;; T2 dephasing time in microseconds
    last-update: uint,   ;; block height of last measurement
    measurement-count: uint
  }
)

(define-map gate-fidelity-metrics
  { system-id: (string-ascii 64), gate-type: (string-ascii 16) }
  {
    single-qubit-fidelity: uint,  ;; fidelity in basis points
    two-qubit-fidelity: uint,     ;; fidelity in basis points
    gate-time: uint,              ;; gate execution time in nanoseconds
    error-rate: uint,             ;; error rate in basis points
    last-calibration: uint,       ;; block height of last calibration
    measurement-count: uint
  }
)

(define-map error-tracking
  { system-id: (string-ascii 64), error-type: (string-ascii 32) }
  {
    total-errors: uint,
    error-rate: uint,           ;; errors per 1000 operations
    last-error-block: uint,
    consecutive-errors: uint,
    max-consecutive: uint
  }
)

(define-map system-performance
  { system-id: (string-ascii 64) }
  {
    overall-fidelity: uint,     ;; weighted average fidelity
    stability-score: uint,      ;; computed stability metric (0-10000)
    uptime-percentage: uint,    ;; percentage uptime in basis points
    last-health-check: uint,
    total-operations: uint,
    successful-operations: uint
  }
)

;; Authorized data providers
(define-map authorized-providers
  { provider: principal }
  {
    authorized: bool,
    system-count: uint,
    last-update: uint
  }
)

;; Data variables
(define-data-var total-systems uint u0)
(define-data-var total-measurements uint u0)
(define-data-var contract-active bool true)

;; Private functions
(define-private (is-authorized (provider principal))
  (or
    (is-eq provider CONTRACT-OWNER)
    (default-to false (get authorized (map-get? authorized-providers { provider: provider })))
  )
)

(define-private (validate-coherence-metrics (t1 uint) (t2 uint))
  (and
    (>= t1 MIN-COHERENCE-TIME)
    (>= t2 MIN-COHERENCE-TIME)
    (<= t1 (* u1000 u1000))  ;; max 1 second
    (<= t2 (* u1000 u1000))  ;; max 1 second
    (<= t1 (* t2 u10))       ;; T1 should not be much larger than T2
  )
)

(define-private (validate-fidelity (fidelity uint))
  (and
    (>= fidelity u8000)      ;; minimum 80% fidelity
    (<= fidelity u10000)     ;; maximum 100% fidelity
  )
)

;; Public functions

;; Register a new quantum system for monitoring
(define-public (register-quantum-system (system-id (string-ascii 64)) (qubit-count uint) (system-type (string-ascii 32)))
  (begin
    (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? quantum-systems { system-id: system-id })) ERR-INVALID-SYSTEM)
    (asserts! (and (> qubit-count u0) (<= qubit-count MAX-QUBITS)) ERR-INVALID-METRICS)
    
    (map-set quantum-systems
      { system-id: system-id }
      {
        owner: tx-sender,
        qubit-count: qubit-count,
        system-type: system-type,
        registration-block: stacks-block-height,
        active: true
      }
    )
    
    ;; Initialize performance tracking
    (map-set system-performance
      { system-id: system-id }
      {
        overall-fidelity: u9500,  ;; start with 95% assumed fidelity
        stability-score: u8000,   ;; start with 80% stability
        uptime-percentage: u10000, ;; start with 100% uptime
        last-health-check: stacks-block-height,
        total-operations: u0,
        successful-operations: u0
      }
    )
    
    (var-set total-systems (+ (var-get total-systems) u1))
    (ok true)
  )
)

;; Update coherence metrics for a specific qubit
(define-public (update-coherence-metrics (system-id (string-ascii 64)) (qubit-index uint) (t1-time uint) (t2-time uint))
  (let
    (
      (system (unwrap! (map-get? quantum-systems { system-id: system-id }) ERR-SYSTEM-NOT-FOUND))
    )
    (begin
      (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get active system) ERR-INVALID-SYSTEM)
      (asserts! (< qubit-index (get qubit-count system)) ERR-INVALID-METRICS)
      (asserts! (validate-coherence-metrics t1-time t2-time) ERR-INVALID-METRICS)
      
      (map-set coherence-metrics
        { system-id: system-id, qubit-index: qubit-index }
        {
          t1-time: t1-time,
          t2-time: t2-time,
          last-update: stacks-block-height,
          measurement-count: (+ u1 (get measurement-count 
                                   (default-to { t1-time: u0, t2-time: u0, last-update: u0, measurement-count: u0 }
                                              (map-get? coherence-metrics { system-id: system-id, qubit-index: qubit-index }))))
        }
      )
      
      (var-set total-measurements (+ (var-get total-measurements) u1))
      (ok true)
    )
  )
)

;; Update gate fidelity metrics
(define-public (update-gate-fidelity (system-id (string-ascii 64)) (gate-type (string-ascii 16)) 
                                    (single-fidelity uint) (two-fidelity uint) (gate-time uint) (error-rate uint))
  (let
    (
      (system (unwrap! (map-get? quantum-systems { system-id: system-id }) ERR-SYSTEM-NOT-FOUND))
    )
    (begin
      (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get active system) ERR-INVALID-SYSTEM)
      (asserts! (validate-fidelity single-fidelity) ERR-INVALID-METRICS)
      (asserts! (validate-fidelity two-fidelity) ERR-INVALID-METRICS)
      (asserts! (<= error-rate MAX-ERROR-RATE) ERR-INVALID-METRICS)
      
      (map-set gate-fidelity-metrics
        { system-id: system-id, gate-type: gate-type }
        {
          single-qubit-fidelity: single-fidelity,
          two-qubit-fidelity: two-fidelity,
          gate-time: gate-time,
          error-rate: error-rate,
          last-calibration: stacks-block-height,
          measurement-count: (+ u1 (get measurement-count 
                                   (default-to { single-qubit-fidelity: u0, two-qubit-fidelity: u0, gate-time: u0, error-rate: u0, last-calibration: u0, measurement-count: u0 }
                                              (map-get? gate-fidelity-metrics { system-id: system-id, gate-type: gate-type }))))
        }
      )
      
      (var-set total-measurements (+ (var-get total-measurements) u1))
      (ok true)
    )
  )
)

;; Report quantum errors
(define-public (report-quantum-error (system-id (string-ascii 64)) (error-type (string-ascii 32)))
  (let
    (
      (system (unwrap! (map-get? quantum-systems { system-id: system-id }) ERR-SYSTEM-NOT-FOUND))
      (current-errors (default-to 
        { total-errors: u0, error-rate: u0, last-error-block: u0, consecutive-errors: u0, max-consecutive: u0 }
        (map-get? error-tracking { system-id: system-id, error-type: error-type })))
    )
    (begin
      (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get active system) ERR-INVALID-SYSTEM)
      
      (let
        (
          (new-consecutive (if (is-eq (get last-error-block current-errors) (- stacks-block-height u1))
                              (+ (get consecutive-errors current-errors) u1)
                              u1))
        )
        (map-set error-tracking
          { system-id: system-id, error-type: error-type }
          {
            total-errors: (+ (get total-errors current-errors) u1),
            error-rate: (+ (get error-rate current-errors) u1),
            last-error-block: stacks-block-height,
            consecutive-errors: new-consecutive,
            max-consecutive: (if (>= (get max-consecutive current-errors) new-consecutive) 
                               (get max-consecutive current-errors) 
                               new-consecutive)
          }
        )
      )
      
      (ok true)
    )
  )
)

;; Authorize a data provider
(define-public (authorize-provider (provider principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set authorized-providers
      { provider: provider }
      {
        authorized: true,
        system-count: u0,
        last-update: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get quantum system information
(define-read-only (get-quantum-system (system-id (string-ascii 64)))
  (map-get? quantum-systems { system-id: system-id })
)

;; Get coherence metrics for a qubit
(define-read-only (get-coherence-metrics (system-id (string-ascii 64)) (qubit-index uint))
  (map-get? coherence-metrics { system-id: system-id, qubit-index: qubit-index })
)

;; Get gate fidelity metrics
(define-read-only (get-gate-fidelity (system-id (string-ascii 64)) (gate-type (string-ascii 16)))
  (map-get? gate-fidelity-metrics { system-id: system-id, gate-type: gate-type })
)

;; Get error tracking information
(define-read-only (get-error-tracking (system-id (string-ascii 64)) (error-type (string-ascii 32)))
  (map-get? error-tracking { system-id: system-id, error-type: error-type })
)

;; Get system performance metrics
(define-read-only (get-system-performance (system-id (string-ascii 64)))
  (map-get? system-performance { system-id: system-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-systems: (var-get total-systems),
    total-measurements: (var-get total-measurements),
    contract-active: (var-get contract-active)
  }
)

