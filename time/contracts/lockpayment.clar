;; Time-Locked Payment Protocol with Automated Release
;; Enables scheduled payments with time-based release conditions

(define-constant PROTOCOL_OWNER tx-sender)
(define-constant ERR_OWNER_ONLY (err u400))
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_PAYMENT_NOT_FOUND (err u402))
(define-constant ERR_INSUFFICIENT_FUNDS (err u403))
(define-constant ERR_INVALID_AMOUNT (err u404))
(define-constant ERR_ALREADY_LOCKED (err u405))
(define-constant ERR_NOT_LOCKED (err u406))
(define-constant ERR_NOT_UNLOCKED (err u407))
(define-constant ERR_LOCK_ACTIVE (err u408))
(define-constant ERR_DISPUTE_PENDING (err u409))
(define-constant ERR_NO_DISPUTE (err u410))
(define-constant ERR_INVALID_TIMELOCK (err u411))
(define-constant ERR_INVALID_METADATA (err u412))
(define-constant ERR_PROTOCOL_PAUSED (err u413))
(define-constant ERR_EARLY_UNLOCK (err u414))

;; Payment states
(define-constant PAYMENT_LOCKED u1)
(define-constant PAYMENT_UNLOCKED u2)
(define-constant PAYMENT_CLAIMED u3)
(define-constant PAYMENT_REFUNDED u4)
(define-constant PAYMENT_DISPUTED u5)

;; Configuration
(define-constant MAX_LOCK_DURATION u52560)
(define-constant MIN_LOCK_DURATION u1)
(define-constant DISPUTE_WINDOW u2016)
(define-constant PROTOCOL_FEE_BPS u50)
(define-constant METADATA_MAX_LEN u300)

;; Protocol state
(define-data-var protocol-paused bool false)
(define-data-var next-payment-id uint u1)
(define-data-var total-payments uint u0)
(define-data-var total-locked-value uint u0)
(define-data-var protocol-fees uint u0)
(define-data-var fee-rate uint PROTOCOL_FEE_BPS)

;; Time-locked payment structure
(define-map time-locked-payments
  uint
  {
    sender: principal,
    recipient: principal,
    amount: uint,
    protocol-fee: uint,
    metadata: (string-ascii 300),
    state: uint,
    condition-type: uint,
    created-block: uint,
    unlock-block: uint,
    claimed-block: (optional uint),
    refunded-block: (optional uint),
    dispute-initiated-block: (optional uint),
    dispute-deadline: (optional uint),
    auto-claim-enabled: bool
  }
)

;; Dispute records
(define-map payment-disputes
  uint
  {
    initiated-by: principal,
    dispute-reason: (string-ascii 300),
    claimant-evidence: (optional (string-ascii 500)),
    recipient-evidence: (optional (string-ascii 500)),
    resolution-status: (optional uint),
    resolved-block: (optional uint)
  }
)

;; User payment history
(define-map user-payment-history
  principal
  {
    total-sent: uint,
    total-received: uint,
    payments-count: uint,
    disputes-count: uint
  }
)

;; Security: Check if protocol is paused
(define-private (is-protocol-paused)
  (var-get protocol-paused)
)

;; Security: Verify owner
(define-private (is-owner)
  (is-eq tx-sender PROTOCOL_OWNER)
)

;; Optimization: Calculate protocol fee
(define-private (calculate-protocol-fee (amount uint))
  (/ (* amount (var-get fee-rate)) u10000)
)

;; Enhanced validation: Payment parameters
(define-private (validate-payment-params
  (amount uint)
  (unlock-block uint)
  (metadata (string-ascii 300))
)
  (and
    (> amount u0)
    (<= amount u1000000000000)
    (> unlock-block stacks-block-height)
    (<= (- unlock-block stacks-block-height) MAX_LOCK_DURATION)
    (>= (- unlock-block stacks-block-height) MIN_LOCK_DURATION)
    (>= (len metadata) u1)
    (<= (len metadata) METADATA_MAX_LEN)
  )
)

;; Enhanced validation: Dispute reason
(define-private (validate-dispute-reason (reason (string-ascii 300)))
  (and
    (>= (len reason) u5)
    (<= (len reason) u300)
  )
)

;; Public: Create time-locked payment
(define-public (create-time-locked-payment
  (recipient principal)
  (amount uint)
  (unlock-block uint)
  (metadata (string-ascii 300))
  (auto-claim-enabled bool)
)
  (let (
    (payment-id (var-get next-payment-id))
    (protocol-fee (calculate-protocol-fee amount))
  )
    (begin
      (asserts! (not (is-protocol-paused)) ERR_PROTOCOL_PAUSED)
      (asserts! (validate-payment-params amount unlock-block metadata) ERR_INVALID_AMOUNT)
      (asserts! (not (is-eq tx-sender recipient)) ERR_UNAUTHORIZED)
      
      (map-set time-locked-payments payment-id {
        sender: tx-sender,
        recipient: recipient,
        amount: amount,
        protocol-fee: protocol-fee,
        metadata: metadata,
        state: PAYMENT_LOCKED,
        condition-type: u0,
        created-block: stacks-block-height,
        unlock-block: unlock-block,
        claimed-block: none,
        refunded-block: none,
        dispute-initiated-block: none,
        dispute-deadline: none,
        auto-claim-enabled: auto-claim-enabled
      })
      
      (var-set next-payment-id (+ payment-id u1))
      (var-set total-payments (+ (var-get total-payments) u1))
      
      (print {
        action: "create-time-locked-payment",
        payment-id: payment-id,
        sender: tx-sender,
        recipient: recipient,
        amount: amount,
        unlock-block: unlock-block
      })
      
      (ok payment-id)
    )
  )
)

;; Public: Lock funds
(define-public (lock-funds (payment-id uint))
  (let (
    (payment (unwrap! (map-get? time-locked-payments payment-id) ERR_PAYMENT_NOT_FOUND))
  )
    (begin
      (asserts! (not (is-protocol-paused)) ERR_PROTOCOL_PAUSED)
      (asserts! (is-eq tx-sender (get sender payment)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get state payment) PAYMENT_LOCKED) ERR_ALREADY_LOCKED)
      
      (let (
        (total-amount (+ (get amount payment) (get protocol-fee payment)))
      )
        (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
        
        (var-set total-locked-value (+ (var-get total-locked-value) (get amount payment)))
        
        (print {
          action: "lock-funds",
          payment-id: payment-id,
          amount: (get amount payment),
          protocol-fee: (get protocol-fee payment)
        })
        
        (ok true)
      )
    )
  )
)

;; Public: Claim unlocked payment
(define-public (claim-payment (payment-id uint))
  (let (
    (payment (unwrap! (map-get? time-locked-payments payment-id) ERR_PAYMENT_NOT_FOUND))
  )
    (begin
      (asserts! (not (is-protocol-paused)) ERR_PROTOCOL_PAUSED)
      (asserts! (is-eq tx-sender (get recipient payment)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get state payment) PAYMENT_LOCKED) ERR_NOT_LOCKED)
      (asserts! (> stacks-block-height (get unlock-block payment)) ERR_EARLY_UNLOCK)
      (asserts! (is-none (get dispute-initiated-block payment)) ERR_DISPUTE_PENDING)
      
      (try! (as-contract (stx-transfer? (get amount payment) tx-sender (get recipient payment))))
      (try! (as-contract (stx-transfer? (get protocol-fee payment) tx-sender PROTOCOL_OWNER)))
      (var-set protocol-fees (+ (var-get protocol-fees) (get protocol-fee payment)))
      
      (map-set time-locked-payments payment-id 
        (merge payment {
          state: PAYMENT_CLAIMED,
          claimed-block: (some stacks-block-height)
        }))
      
      (print {
        action: "claim-payment",
        payment-id: payment-id,
        claimed-by: tx-sender,
        amount: (get amount payment)
      })
      
      (ok true)
    )
  )
)

;; Public: Refund locked payment
(define-public (refund-payment (payment-id uint))
  (let (
    (payment (unwrap! (map-get? time-locked-payments payment-id) ERR_PAYMENT_NOT_FOUND))
  )
    (begin
      (asserts! (not (is-protocol-paused)) ERR_PROTOCOL_PAUSED)
      (asserts! (is-eq tx-sender (get sender payment)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get state payment) PAYMENT_LOCKED) ERR_NOT_LOCKED)
      (asserts! (is-none (get dispute-initiated-block payment)) ERR_DISPUTE_PENDING)
      
      (try! (as-contract (stx-transfer? (get amount payment) tx-sender (get sender payment))))
      (try! (as-contract (stx-transfer? (get protocol-fee payment) tx-sender PROTOCOL_OWNER)))
      (var-set protocol-fees (+ (var-get protocol-fees) (get protocol-fee payment)))
      
      (map-set time-locked-payments payment-id 
        (merge payment {
          state: PAYMENT_REFUNDED,
          refunded-block: (some stacks-block-height)
        }))
      
      (print {
        action: "refund-payment",
        payment-id: payment-id,
        refunded-to: (get sender payment)
      })
      
      (ok true)
    )
  )
)

;; Public: Initiate dispute
(define-public (initiate-payment-dispute (payment-id uint) (reason (string-ascii 300)))
  (let (
    (payment (unwrap! (map-get? time-locked-payments payment-id) ERR_PAYMENT_NOT_FOUND))
  )
    (begin
      (asserts! (not (is-protocol-paused)) ERR_PROTOCOL_PAUSED)
      (asserts! (is-eq (get state payment) PAYMENT_LOCKED) ERR_NOT_LOCKED)
      (asserts! (validate-dispute-reason reason) ERR_INVALID_METADATA)
      (asserts! (is-none (get dispute-initiated-block payment)) ERR_DISPUTE_PENDING)
      
      (map-set payment-disputes payment-id {
        initiated-by: tx-sender,
        dispute-reason: reason,
        claimant-evidence: none,
        recipient-evidence: none,
        resolution-status: none,
        resolved-block: none
      })
      
      (map-set time-locked-payments payment-id 
        (merge payment {
          state: PAYMENT_DISPUTED,
          dispute-initiated-block: (some stacks-block-height),
          dispute-deadline: (some (+ stacks-block-height DISPUTE_WINDOW))
        }))
      
      (print {action: "initiate-payment-dispute", payment-id: payment-id})
      (ok true)
    )
  )
)

;; Admin: Pause protocol
(define-public (pause-protocol)
  (begin
    (asserts! (is-owner) ERR_OWNER_ONLY)
    (var-set protocol-paused true)
    (print {action: "pause-protocol"})
    (ok true)
  )
)

;; Admin: Resume protocol
(define-public (resume-protocol)
  (begin
    (asserts! (is-owner) ERR_OWNER_ONLY)
    (var-set protocol-paused false)
    (print {action: "resume-protocol"})
    (ok true)
  )
)

;; Read-only: Get payment
(define-read-only (get-payment (payment-id uint))
  (map-get? time-locked-payments payment-id)
)

;; Read-only: Get dispute
(define-read-only (get-payment-dispute (payment-id uint))
  (map-get? payment-disputes payment-id)
)

;; Read-only: Get protocol stats
(define-read-only (get-protocol-stats)
  {
    total-payments: (var-get total-payments),
    total-locked-value: (var-get total-locked-value),
    protocol-fees: (var-get protocol-fees),
    is-paused: (is-protocol-paused)
  }
)
