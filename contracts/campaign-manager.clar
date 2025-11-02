;; Campaign Manager Contract
;; Define deliverables, lock brand funds, set metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-campaign-active (err u104))
(define-constant err-campaign-not-active (err u105))
(define-constant err-already-completed (err u106))
(define-constant err-insufficient-funds (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var campaign-nonce uint u0)

;; Campaign Status Types
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-cancelled u3)
(define-constant status-failed u4)

;; Data Maps
(define-map campaigns
  { campaign-id: uint }
  {
    brand: principal,
    influencer: principal,
    amount: uint,
    status: uint,
    metric-type: (string-ascii 50),
    target-value: uint,
    deadline: uint,
    created-at: uint,
    completed-at: uint
  }
)

(define-map campaign-funds
  { campaign-id: uint }
  { locked-amount: uint }
)

(define-map user-campaigns
  { user: principal, index: uint }
  { campaign-id: uint }
)

(define-map user-campaign-count
  { user: principal }
  { count: uint }
)

;; Private Functions
(define-private (increment-nonce)
  (let ((current (var-get campaign-nonce)))
    (var-set campaign-nonce (+ current u1))
    current
  )
)

(define-private (get-user-campaign-count (user principal))
  (default-to u0 (get count (map-get? user-campaign-count { user: user })))
)

(define-private (increment-user-campaign (user principal) (campaign-id uint))
  (let ((current-count (get-user-campaign-count user)))
    (map-set user-campaigns { user: user, index: current-count } { campaign-id: campaign-id })
    (map-set user-campaign-count { user: user } { count: (+ current-count u1) })
    true
  )
)

;; Read-only Functions
(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-campaign-funds (campaign-id uint))
  (map-get? campaign-funds { campaign-id: campaign-id })
)

(define-read-only (get-user-campaign (user principal) (index uint))
  (map-get? user-campaigns { user: user, index: index })
)

(define-read-only (get-campaign-count)
  (var-get campaign-nonce)
)

(define-read-only (get-user-total-campaigns (user principal))
  (get-user-campaign-count user)
)

(define-read-only (is-campaign-active (campaign-id uint))
  (match (get-campaign campaign-id)
    campaign (is-eq (get status campaign) status-active)
    false
  )
)

;; Public Functions
(define-public (create-campaign
    (influencer principal)
    (amount uint)
    (metric-type (string-ascii 50))
    (target-value uint)
    (deadline uint)
  )
  (let
    (
      (campaign-id (increment-nonce))
      (brand tx-sender)
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> target-value u0) err-invalid-amount)
    (asserts! (> deadline stacks-block-height) err-invalid-amount)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Create campaign record
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        brand: brand,
        influencer: influencer,
        amount: amount,
        status: status-active,
        metric-type: metric-type,
        target-value: target-value,
        deadline: deadline,
        created-at: stacks-block-height,
        completed-at: u0
      }
    )
    
    ;; Lock funds
    (map-set campaign-funds
      { campaign-id: campaign-id }
      { locked-amount: amount }
    )
    
    ;; Track user campaigns
    (increment-user-campaign brand campaign-id)
    (increment-user-campaign influencer campaign-id)
    
    (ok campaign-id)
  )
)

(define-public (cancel-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (funds (unwrap! (get-campaign-funds campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get brand campaign)) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    (asserts! (< stacks-block-height (get deadline campaign)) err-invalid-status)
    
    ;; Update campaign status
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { status: status-cancelled, completed-at: stacks-block-height })
    )
    
    ;; Refund brand
    (try! (as-contract (stx-transfer? (get locked-amount funds) tx-sender (get brand campaign))))
    
    ;; Clear funds
    (map-delete campaign-funds { campaign-id: campaign-id })
    
    (ok true)
  )
)

(define-public (complete-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (funds (unwrap! (get-campaign-funds campaign-id) err-not-found))
    )
    ;; Only contract owner or authorized validator can complete
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    
    ;; Update campaign status
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { status: status-completed, completed-at: stacks-block-height })
    )
    
    ;; Pay influencer
    (try! (as-contract (stx-transfer? (get locked-amount funds) tx-sender (get influencer campaign))))
    
    ;; Clear funds
    (map-delete campaign-funds { campaign-id: campaign-id })
    
    (ok true)
  )
)

(define-public (fail-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (funds (unwrap! (get-campaign-funds campaign-id) err-not-found))
    )
    ;; Only contract owner can mark as failed
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-active) err-invalid-status)
    (asserts! (>= stacks-block-height (get deadline campaign)) err-invalid-status)
    
    ;; Update campaign status
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { status: status-failed, completed-at: stacks-block-height })
    )
    
    ;; Refund brand
    (try! (as-contract (stx-transfer? (get locked-amount funds) tx-sender (get brand campaign))))
    
    ;; Clear funds
    (map-delete campaign-funds { campaign-id: campaign-id })
    
    (ok true)
  )
)

(define-public (update-campaign-status (campaign-id uint) (new-status uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (or (is-eq new-status status-active)
                  (is-eq new-status status-completed)
                  (is-eq new-status status-cancelled)
                  (is-eq new-status status-failed)) err-invalid-status)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { status: new-status })
    )
    
    (ok true)
  )
)

;; title: campaign-manager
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

