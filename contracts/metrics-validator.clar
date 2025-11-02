;; Metrics Validator Contract
;; Verify engagement via oracle, release payment, prevent fraud

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-value (err u203))
(define-constant err-already-validated (err u204))
(define-constant err-validation-failed (err u205))
(define-constant err-oracle-not-authorized (err u206))
(define-constant err-duplicate-validation (err u207))
(define-constant err-threshold-not-met (err u208))

;; Data Variables
(define-data-var validation-nonce uint u0)
(define-data-var min-oracle-confirmations uint u1)

;; Validation Status
(define-constant validation-pending u0)
(define-constant validation-approved u1)
(define-constant validation-rejected u2)
(define-constant validation-completed u3)

;; Data Maps
(define-map authorized-oracles
  { oracle: principal }
  { is-authorized: bool, added-at: uint }
)

(define-map campaign-validations
  { campaign-id: uint }
  {
    status: uint,
    metric-value: uint,
    validated-at: uint,
    validator: principal,
    confirmations: uint
  }
)

(define-map oracle-submissions
  { campaign-id: uint, oracle: principal }
  {
    metric-value: uint,
    submitted-at: uint,
    is-valid: bool
  }
)

(define-map validation-history
  { validation-id: uint }
  {
    campaign-id: uint,
    metric-value: uint,
    oracle: principal,
    timestamp: uint,
    status: uint
  }
)

(define-map fraud-reports
  { campaign-id: uint }
  {
    reported-by: principal,
    reason: (string-ascii 200),
    reported-at: uint,
    is-resolved: bool
  }
)

;; Private Functions
(define-private (increment-validation-nonce)
  (let ((current (var-get validation-nonce)))
    (var-set validation-nonce (+ current u1))
    current
  )
)

(define-private (is-oracle-authorized (oracle principal))
  (default-to false
    (get is-authorized (map-get? authorized-oracles { oracle: oracle }))
  )
)

(define-private (calculate-fraud-score (campaign-id uint) (reported-value uint) (actual-value uint))
  (if (> reported-value actual-value)
    (let ((difference (- reported-value actual-value)))
      (/ (* difference u100) reported-value)
    )
    u0
  )
)

;; Read-only Functions
(define-read-only (get-validation (campaign-id uint))
  (map-get? campaign-validations { campaign-id: campaign-id })
)

(define-read-only (get-oracle-submission (campaign-id uint) (oracle principal))
  (map-get? oracle-submissions { campaign-id: campaign-id, oracle: oracle })
)

(define-read-only (get-validation-history (validation-id uint))
  (map-get? validation-history { validation-id: validation-id })
)

(define-read-only (get-fraud-report (campaign-id uint))
  (map-get? fraud-reports { campaign-id: campaign-id })
)

(define-read-only (is-authorized-oracle (oracle principal))
  (is-oracle-authorized oracle)
)

(define-read-only (get-validation-count)
  (var-get validation-nonce)
)

(define-read-only (get-min-confirmations)
  (var-get min-oracle-confirmations)
)

(define-read-only (is-validation-complete (campaign-id uint))
  (match (get-validation campaign-id)
    validation (is-eq (get status validation) validation-completed)
    false
  )
)

;; Public Functions
(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle: oracle }
      { is-authorized: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (revoke-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles
      { oracle: oracle }
      { is-authorized: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (submit-metrics
    (campaign-id uint)
    (metric-value uint)
  )
  (let
    (
      (oracle tx-sender)
      (existing-submission (get-oracle-submission campaign-id oracle))
    )
    (asserts! (is-oracle-authorized oracle) err-oracle-not-authorized)
    (asserts! (is-none existing-submission) err-duplicate-validation)
    (asserts! (> metric-value u0) err-invalid-value)
    
    ;; Record oracle submission
    (map-set oracle-submissions
      { campaign-id: campaign-id, oracle: oracle }
      {
        metric-value: metric-value,
        submitted-at: stacks-block-height,
        is-valid: true
      }
    )
    
    ;; Update or create validation record
    (match (get-validation campaign-id)
      existing-validation
        (map-set campaign-validations
          { campaign-id: campaign-id }
          (merge existing-validation {
            confirmations: (+ (get confirmations existing-validation) u1)
          })
        )
      (map-set campaign-validations
        { campaign-id: campaign-id }
        {
          status: validation-pending,
          metric-value: metric-value,
          validated-at: stacks-block-height,
          validator: oracle,
          confirmations: u1
        }
      )
    )
    
    (ok true)
  )
)

(define-public (validate-campaign
    (campaign-id uint)
    (metric-value uint)
    (target-value uint)
  )
  (let
    (
      (validation (unwrap! (get-validation campaign-id) err-not-found))
      (validation-id (increment-validation-nonce))
    )
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (>= (get confirmations validation) (var-get min-oracle-confirmations)) err-threshold-not-met)
    
    ;; Check if metrics meet target
    (let ((is-approved (>= metric-value target-value)))
      ;; Update validation status
      (map-set campaign-validations
        { campaign-id: campaign-id }
        (merge validation {
          status: (if is-approved validation-approved validation-rejected),
          metric-value: metric-value,
          validated-at: stacks-block-height
        })
      )
      
      ;; Record validation history
      (map-set validation-history
        { validation-id: validation-id }
        {
          campaign-id: campaign-id,
          metric-value: metric-value,
          oracle: (get validator validation),
          timestamp: stacks-block-height,
          status: (if is-approved validation-approved validation-rejected)
        }
      )
      
      (ok is-approved)
    )
  )
)

(define-public (mark-validation-complete (campaign-id uint))
  (let
    (
      (validation (unwrap! (get-validation campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (is-eq (get status validation) validation-approved) err-validation-failed)
    
    (map-set campaign-validations
      { campaign-id: campaign-id }
      (merge validation { status: validation-completed })
    )
    
    (ok true)
  )
)

(define-public (report-fraud
    (campaign-id uint)
    (reason (string-ascii 200))
  )
  (begin
    (asserts! (is-none (get-fraud-report campaign-id)) err-duplicate-validation)
    
    (map-set fraud-reports
      { campaign-id: campaign-id }
      {
        reported-by: tx-sender,
        reason: reason,
        reported-at: stacks-block-height,
        is-resolved: false
      }
    )
    
    (ok true)
  )
)

(define-public (resolve-fraud-report (campaign-id uint) (is-fraudulent bool))
  (let
    (
      (report (unwrap! (get-fraud-report campaign-id) err-not-found))
      (validation (get-validation campaign-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (not (get is-resolved report)) err-already-validated)
    
    ;; Mark report as resolved
    (map-set fraud-reports
      { campaign-id: campaign-id }
      (merge report { is-resolved: true })
    )
    
    ;; If fraudulent, update validation status
    (if is-fraudulent
      (match validation
        val (map-set campaign-validations
              { campaign-id: campaign-id }
              (merge val { status: validation-rejected })
            )
        true
      )
      true
    )
    
    (ok true)
  )
)

(define-public (set-min-confirmations (new-min uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-min u0) err-invalid-value)
    (var-set min-oracle-confirmations new-min)
    (ok true)
  )
)

;; title: metrics-validator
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

