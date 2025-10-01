;; computation-accuracy-tracker
;; Continuous assessment of quantum algorithm performance and error correction effectiveness
;; Triggers compensation events when thresholds are breached

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-INVALID-ALGORITHM (err u201))
(define-constant ERR-INVALID-METRICS (err u202))
(define-constant ERR-ALGORITHM-NOT-FOUND (err u203))
(define-constant ERR-INSUFFICIENT-DATA (err u204))
(define-constant ERR-THRESHOLD-BREACH (err u205))
(define-constant MIN-ACCURACY-THRESHOLD u9000) ;; 90% minimum accuracy
(define-constant MAX-ERROR-CORRECTION-OVERHEAD u2000) ;; 20% maximum overhead
(define-constant COMPENSATION-RATE u100) ;; compensation per accuracy point below threshold

;; Data structures
(define-map quantum-algorithms
  { algorithm-id: (string-ascii 64) }
  {
    owner: principal,
    algorithm-type: (string-ascii 32),
    expected-accuracy: uint,
    error-correction-enabled: bool,
    registration-block: uint,
    active: bool
  }
)

(define-map algorithm-performance
  { algorithm-id: (string-ascii 64) }
  {
    current-accuracy: uint,        ;; accuracy in basis points
    average-accuracy: uint,        ;; rolling average accuracy
    execution-count: uint,
    successful-executions: uint,
    last-execution-block: uint,
    total-runtime: uint           ;; cumulative runtime in milliseconds
  }
)

(define-map error-correction-metrics
  { algorithm-id: (string-ascii 64) }
  {
    correction-overhead: uint,     ;; percentage overhead for error correction
    logical-error-rate: uint,      ;; logical error rate in basis points
    physical-error-rate: uint,     ;; physical error rate in basis points
    correction-success-rate: uint, ;; percentage of successful corrections
    syndrome-detection-time: uint, ;; time to detect error syndromes (ns)
    last-correction-block: uint
  }
)

(define-map computation-results
  { algorithm-id: (string-ascii 64), execution-id: uint }
  {
    expected-result: (buff 32),    ;; hash of expected result
    actual-result: (buff 32),      ;; hash of actual result
    accuracy-score: uint,          ;; computed accuracy score
    execution-time: uint,          ;; execution time in milliseconds
    error-occurred: bool,
    correction-applied: bool,
    execution-block: uint
  }
)

(define-map threshold-breaches
  { algorithm-id: (string-ascii 64), breach-type: (string-ascii 32) }
  {
    breach-count: uint,
    last-breach-block: uint,
    severity-level: uint,          ;; 1=minor, 2=moderate, 3=severe
    compensation-triggered: bool,
    total-compensation: uint
  }
)

(define-map insurance-policies
  { algorithm-id: (string-ascii 64) }
  {
    policy-holder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    accuracy-threshold: uint,
    compensation-rate: uint,
    policy-active: bool,
    policy-expiry: uint
  }
)

;; Authorized assessors
(define-map authorized-assessors
  { assessor: principal }
  {
    authorized: bool,
    algorithm-count: uint,
    total-assessments: uint
  }
)

;; Data variables
(define-data-var total-algorithms uint u0)
(define-data-var total-executions uint u0)
(define-data-var total-compensation-paid uint u0)
(define-data-var contract-paused bool false)

;; Private functions
(define-private (is-authorized (assessor principal))
  (or
    (is-eq assessor CONTRACT-OWNER)
    (default-to false (get authorized (map-get? authorized-assessors { assessor: assessor })))
  )
)

(define-private (validate-accuracy (accuracy uint))
  (and
    (>= accuracy u0)
    (<= accuracy u10000)  ;; accuracy in basis points (0-100%)
  )
)

(define-private (calculate-compensation (algorithm-id (string-ascii 64)) (accuracy-deficit uint))
  (let
    (
      (policy (unwrap-panic (map-get? insurance-policies { algorithm-id: algorithm-id })))
      (base-compensation (* accuracy-deficit (get compensation-rate policy)))
    )
    (if (<= base-compensation (get coverage-amount policy)) 
        base-compensation 
        (get coverage-amount policy))
  )
)

(define-private (check-threshold-breach (algorithm-id (string-ascii 64)) (current-accuracy uint))
  (let
    (
      (policy (map-get? insurance-policies { algorithm-id: algorithm-id }))
      (threshold (if (is-some policy) 
                    (get accuracy-threshold (unwrap-panic policy))
                    MIN-ACCURACY-THRESHOLD))
    )
    (< current-accuracy threshold)
  )
)

(define-private (update-rolling-average (current uint) (new uint) (count uint))
  (if (is-eq count u0)
      new
      (/ (+ (* current count) new) (+ count u1))
  )
)

;; Public functions

;; Register a quantum algorithm for monitoring
(define-public (register-algorithm (algorithm-id (string-ascii 64)) (algorithm-type (string-ascii 32)) 
                                  (expected-accuracy uint) (error-correction-enabled bool))
  (begin
    (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? quantum-algorithms { algorithm-id: algorithm-id })) ERR-INVALID-ALGORITHM)
    (asserts! (validate-accuracy expected-accuracy) ERR-INVALID-METRICS)
    
    (map-set quantum-algorithms
      { algorithm-id: algorithm-id }
      {
        owner: tx-sender,
        algorithm-type: algorithm-type,
        expected-accuracy: expected-accuracy,
        error-correction-enabled: error-correction-enabled,
        registration-block: stacks-block-height,
        active: true
      }
    )
    
    ;; Initialize performance tracking
    (map-set algorithm-performance
      { algorithm-id: algorithm-id }
      {
        current-accuracy: expected-accuracy,
        average-accuracy: expected-accuracy,
        execution-count: u0,
        successful-executions: u0,
        last-execution-block: u0,
        total-runtime: u0
      }
    )
    
    (var-set total-algorithms (+ (var-get total-algorithms) u1))
    (ok true)
  )
)

;; Record computation result and assess accuracy
(define-public (record-computation-result (algorithm-id (string-ascii 64)) (execution-id uint)
                                         (expected-result (buff 32)) (actual-result (buff 32))
                                         (execution-time uint) (error-occurred bool) (correction-applied bool))
  (let
    (
      (algorithm (unwrap! (map-get? quantum-algorithms { algorithm-id: algorithm-id }) ERR-ALGORITHM-NOT-FOUND))
      (performance (unwrap! (map-get? algorithm-performance { algorithm-id: algorithm-id }) ERR-ALGORITHM-NOT-FOUND))
      (accuracy-score (if (is-eq expected-result actual-result) u10000 u0))
    )
    (begin
      (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get active algorithm) ERR-INVALID-ALGORITHM)
      (asserts! (not (var-get contract-paused)) ERR-INVALID-ALGORITHM)
      
      ;; Record the computation result
      (map-set computation-results
        { algorithm-id: algorithm-id, execution-id: execution-id }
        {
          expected-result: expected-result,
          actual-result: actual-result,
          accuracy-score: accuracy-score,
          execution-time: execution-time,
          error-occurred: error-occurred,
          correction-applied: correction-applied,
          execution-block: stacks-block-height
        }
      )
      
      ;; Update performance metrics
      (begin
        (map-set algorithm-performance
          { algorithm-id: algorithm-id }
          {
            current-accuracy: accuracy-score,
            average-accuracy: (update-rolling-average (get average-accuracy performance) 
                                                    accuracy-score 
                                                    (get execution-count performance)),
            execution-count: (+ (get execution-count performance) u1),
            successful-executions: (+ (get successful-executions performance) 
                                     (if (> accuracy-score u9000) u1 u0)),
            last-execution-block: stacks-block-height,
            total-runtime: (+ (get total-runtime performance) execution-time)
          }
        )
        
        ;; Check for threshold breach and update execution count
        (var-set total-executions (+ (var-get total-executions) u1))
        
        (if (check-threshold-breach algorithm-id accuracy-score)
            (handle-threshold-breach algorithm-id "accuracy" accuracy-score)
            (ok true)
        )
      )
    )
  )
)

;; Update error correction metrics
(define-public (update-error-correction-metrics (algorithm-id (string-ascii 64)) 
                                               (correction-overhead uint) (logical-error-rate uint)
                                               (physical-error-rate uint) (correction-success-rate uint)
                                               (syndrome-detection-time uint))
  (let
    (
      (algorithm (unwrap! (map-get? quantum-algorithms { algorithm-id: algorithm-id }) ERR-ALGORITHM-NOT-FOUND))
    )
    (begin
      (asserts! (is-authorized tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get active algorithm) ERR-INVALID-ALGORITHM)
      (asserts! (get error-correction-enabled algorithm) ERR-INVALID-METRICS)
      (asserts! (<= correction-overhead MAX-ERROR-CORRECTION-OVERHEAD) ERR-INVALID-METRICS)
      
      (map-set error-correction-metrics
        { algorithm-id: algorithm-id }
        {
          correction-overhead: correction-overhead,
          logical-error-rate: logical-error-rate,
          physical-error-rate: physical-error-rate,
          correction-success-rate: correction-success-rate,
          syndrome-detection-time: syndrome-detection-time,
          last-correction-block: stacks-block-height
        }
      )
      
      (ok true)
    )
  )
)

;; Handle threshold breach and trigger compensation
(define-private (handle-threshold-breach (algorithm-id (string-ascii 64)) (breach-type (string-ascii 32)) (current-value uint))
  (let
    (
      (policy (map-get? insurance-policies { algorithm-id: algorithm-id }))
      (current-breach (default-to 
        { breach-count: u0, last-breach-block: u0, severity-level: u1, compensation-triggered: false, total-compensation: u0 }
        (map-get? threshold-breaches { algorithm-id: algorithm-id, breach-type: breach-type })))
    )
    (begin
      (if (is-some policy)
          (let
            (
              (unwrapped-policy (unwrap-panic policy))
              (threshold (get accuracy-threshold unwrapped-policy))
              (deficit (if (< current-value threshold) (- threshold current-value) u0))
              (compensation (calculate-compensation algorithm-id deficit))
            )
            (begin
              ;; Update breach record
              (map-set threshold-breaches
                { algorithm-id: algorithm-id, breach-type: breach-type }
                {
                  breach-count: (+ (get breach-count current-breach) u1),
                  last-breach-block: stacks-block-height,
                  severity-level: (if (< current-value (/ threshold u2)) u3 u2),
                  compensation-triggered: true,
                  total-compensation: (+ (get total-compensation current-breach) compensation)
                }
              )
              
              (var-set total-compensation-paid (+ (var-get total-compensation-paid) compensation))
              (ok true)
            )
          )
          (ok true) ;; No policy, just record breach
      )
    )
  )
)

;; Create insurance policy for algorithm
(define-public (create-insurance-policy (algorithm-id (string-ascii 64)) (coverage-amount uint)
                                       (accuracy-threshold uint) (compensation-rate uint) (policy-duration uint))
  (let
    (
      (algorithm (unwrap! (map-get? quantum-algorithms { algorithm-id: algorithm-id }) ERR-ALGORITHM-NOT-FOUND))
    )
    (begin
      (asserts! (is-eq tx-sender (get owner algorithm)) ERR-UNAUTHORIZED)
      (asserts! (>= accuracy-threshold MIN-ACCURACY-THRESHOLD) ERR-INVALID-METRICS)
      (asserts! (validate-accuracy accuracy-threshold) ERR-INVALID-METRICS)
      
      (map-set insurance-policies
        { algorithm-id: algorithm-id }
        {
          policy-holder: tx-sender,
          coverage-amount: coverage-amount,
          premium-paid: (/ (* coverage-amount u5) u100), ;; 5% premium
          accuracy-threshold: accuracy-threshold,
          compensation-rate: compensation-rate,
          policy-active: true,
          policy-expiry: (+ stacks-block-height policy-duration)
        }
      )
      
      (ok true)
    )
  )
)

;; Authorize an assessor
(define-public (authorize-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set authorized-assessors
      { assessor: assessor }
      {
        authorized: true,
        algorithm-count: u0,
        total-assessments: u0
      }
    )
    
    (ok true)
  )
)

;; Emergency pause contract
(define-public (pause-contract (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Read-only functions

;; Get algorithm information
(define-read-only (get-algorithm (algorithm-id (string-ascii 64)))
  (map-get? quantum-algorithms { algorithm-id: algorithm-id })
)

;; Get algorithm performance metrics
(define-read-only (get-algorithm-performance (algorithm-id (string-ascii 64)))
  (map-get? algorithm-performance { algorithm-id: algorithm-id })
)

;; Get error correction metrics
(define-read-only (get-error-correction-metrics (algorithm-id (string-ascii 64)))
  (map-get? error-correction-metrics { algorithm-id: algorithm-id })
)

;; Get computation result
(define-read-only (get-computation-result (algorithm-id (string-ascii 64)) (execution-id uint))
  (map-get? computation-results { algorithm-id: algorithm-id, execution-id: execution-id })
)

;; Get threshold breach information
(define-read-only (get-threshold-breach (algorithm-id (string-ascii 64)) (breach-type (string-ascii 32)))
  (map-get? threshold-breaches { algorithm-id: algorithm-id, breach-type: breach-type })
)

;; Get insurance policy
(define-read-only (get-insurance-policy (algorithm-id (string-ascii 64)))
  (map-get? insurance-policies { algorithm-id: algorithm-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-algorithms: (var-get total-algorithms),
    total-executions: (var-get total-executions),
    total-compensation-paid: (var-get total-compensation-paid),
    contract-paused: (var-get contract-paused)
  }
)

